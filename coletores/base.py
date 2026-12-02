"""Contrato comum de todos os coletores.

Fluxo: verificar() -> (se mudou) baixar() -> carregar() -> validar()
Cada execucao fica registrada em controle.execucao.

Formas de nao baixar/gravar o que nao mudou (incremental):
  1. verificar() devolve uma assinatura da fonte (data de atualizacao, ETag, tamanho): se for
     igual a da ultima carga boa, termina como `sem_mudanca` sem baixar nada.
  2. Fonte sem data de atualizacao: baixar() chama self.conteudo_igual(bytes) com o que veio;
     se o hash for igual ao da ultima carga boa, termina como `sem_mudanca` sem gravar no banco.
  3. intervalo_minimo_dias: fonte de atualizacao mensal/semanal que nao informa data; o
     coletor so roda de novo depois de N dias da ultima carga ok.
"""
from __future__ import annotations

import hashlib
import logging
from abc import ABC, abstractmethod
from datetime import datetime
from pathlib import Path
from typing import Any

import httpx
from sqlalchemy import text
from tenacity import retry, retry_if_exception, stop_after_attempt, wait_exponential

from .db import engine

log = logging.getLogger("coletor")


def erro_temporario(exc: BaseException) -> bool:
    """Vale tentar de novo: falha de rede, 429 ou 5xx. 4xx (404, 403...) nao."""
    if isinstance(exc, httpx.HTTPStatusError):
        return exc.response.status_code == 429 or exc.response.status_code >= 500
    return isinstance(exc, httpx.TransportError)


class Coletor(ABC):
    nome: str = "base"
    intervalo_minimo_dias: int = 0      # > 0: so coleta de novo N dias depois da ultima carga ok

    def __init__(self) -> None:
        self.engine = engine()
        self.data_coleta = datetime.now()
        self.pasta_raw = Path("dados/raw") / self.nome / self.data_coleta.strftime("%Y-%m-%d")
        self.http = httpx.Client(timeout=60, follow_redirects=True,
                                 headers={"User-Agent": "dados-educacao-acre/1.0"})
        self.nada_mudou = False              # baixar() liga quando o conteudo e o mesmo
        self.assinatura_conteudo: str | None = None

    # ---------- contrato ----------
    @abstractmethod
    def verificar(self) -> str | None:
        """Retorna uma assinatura da origem (hash, ETag, data). None = sempre baixar."""

    @abstractmethod
    def baixar(self) -> Any:
        """Obtem o dado original e salva em dados/raw quando fizer sentido."""

    @abstractmethod
    def carregar(self, dados: Any) -> int:
        """Grava no schema raw e retorna o numero de linhas."""

    def validar(self, linhas: int) -> None:
        if linhas <= 0:
            raise ValueError("carga sem linhas")

    # ---------- utilitarios ----------
    @retry(stop=stop_after_attempt(5),
           wait=wait_exponential(multiplier=2, max=60),
           retry=retry_if_exception(erro_temporario), reraise=True)
    def get(self, url: str, **kwargs) -> httpx.Response:
        resp = self.http.get(url, **kwargs)
        resp.raise_for_status()
        return resp

    @retry(stop=stop_after_attempt(5),
           wait=wait_exponential(multiplier=2, max=60),
           retry=retry_if_exception(erro_temporario), reraise=True)
    def baixar_arquivo(self, url: str, destino: Path) -> Path:
        """Download em streaming para disco (arquivos grandes). Refaz do zero se cair."""
        destino.parent.mkdir(parents=True, exist_ok=True)
        with self.http.stream("GET", url) as resp:
            resp.raise_for_status()
            with destino.open("wb") as f:
                for bloco in resp.iter_bytes(1 << 20):
                    f.write(bloco)
            # com gzip o content-length e do corpo comprimido: so confere sem compressao
            esperado = (None if resp.headers.get("content-encoding")
                        else resp.headers.get("content-length"))
        if esperado and destino.stat().st_size != int(esperado):
            raise httpx.TransportError(f"download incompleto: {destino.stat().st_size} de {esperado} bytes")
        return destino

    def salvar_raw(self, nome_arquivo: str, conteudo: bytes) -> Path:
        self.pasta_raw.mkdir(parents=True, exist_ok=True)
        caminho = self.pasta_raw / nome_arquivo
        caminho.write_bytes(conteudo)
        return caminho

    @staticmethod
    def hash_bytes(conteudo: bytes) -> str:
        return hashlib.sha256(conteudo).hexdigest()

    def conteudo_igual(self, conteudo: bytes) -> bool:
        """Para fonte sem data de atualizacao: guarda o hash do conteudo baixado como assinatura
        e liga nada_mudou se for igual ao da ultima carga boa (o executar nao grava nada)."""
        self.assinatura_conteudo = self.hash_bytes(conteudo)
        self.nada_mudou = self.assinatura_conteudo == self._ultima_assinatura()
        return self.nada_mudou

    def _ultimo_ok(self) -> datetime | None:
        with self.engine.connect() as c:
            return c.execute(text(
                "SELECT max(inicio) FROM controle.execucao WHERE coletor = :c AND status = 'ok'"),
                {"c": self.nome}).scalar()

    def _ultima_assinatura(self) -> str | None:
        with self.engine.connect() as c:
            return c.execute(text("""
                SELECT assinatura FROM controle.execucao
                WHERE coletor = :c AND status IN ('ok', 'sem_mudanca')
                ORDER BY inicio DESC LIMIT 1"""), {"c": self.nome}).scalar()

    def _registrar(self, exec_id: int | None, **campos) -> int:
        with self.engine.begin() as c:
            if exec_id is None:
                return c.execute(text(
                    "INSERT INTO controle.execucao (coletor) VALUES (:c) RETURNING id"),
                    {"c": self.nome}).scalar_one()
            sets = ", ".join(f"{k} = :{k}" for k in campos)
            c.execute(text(f"UPDATE controle.execucao SET {sets}, fim = now() WHERE id = :id"),
                      {**campos, "id": exec_id})
            return exec_id

    # ---------- execucao ----------
    def executar(self) -> str:
        exec_id = self._registrar(None)
        try:
            if self.intervalo_minimo_dias:
                ultimo = self._ultimo_ok()
                if ultimo and (datetime.now(ultimo.tzinfo) - ultimo).days < self.intervalo_minimo_dias:
                    self._registrar(exec_id, status="sem_mudanca", assinatura=self._ultima_assinatura(),
                                    linhas=0, mensagem=f"intervalo de {self.intervalo_minimo_dias} dias "
                                    f"desde a ultima carga ({ultimo:%d/%m})")
                    log.info("%s: dentro do intervalo de %s dias", self.nome, self.intervalo_minimo_dias)
                    return "sem_mudanca"
            assinatura = self.verificar()
            if assinatura and assinatura == self._ultima_assinatura():
                self._registrar(exec_id, status="sem_mudanca", assinatura=assinatura, linhas=0)
                log.info("%s: sem mudanca na origem", self.nome)
                return "sem_mudanca"
            dados = self.baixar()
            assinatura = self.assinatura_conteudo or assinatura
            if self.nada_mudou:
                self._registrar(exec_id, status="sem_mudanca", assinatura=assinatura, linhas=0)
                log.info("%s: nada novo desde a ultima carga", self.nome)
                return "sem_mudanca"
            linhas = self.carregar(dados)
            self.validar(linhas)
            self._registrar(exec_id, status="ok", assinatura=assinatura, linhas=linhas)
            log.info("%s: ok (%s linhas)", self.nome, linhas)
            return "ok"
        except Exception as exc:  # noqa: BLE001 - registra e segue para o proximo coletor
            self._registrar(exec_id, status="erro", mensagem=str(exc)[:2000])
            log.exception("%s: erro", self.nome)
            return "erro"
        finally:
            self.http.close()
