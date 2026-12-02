"""CGU - transferencias federais para o Acre na area de educacao (PNAE, PDDE, PNATE,
complementacao da Uniao ao Fundeb, salario-educacao, Proinfancia, Caminho da Escola...).

Fonte: download em lote do Portal da Transparencia, um ZIP por mes desde 2014:
  https://portaldatransparencia.gov.br/download-de-dados/transferencias/AAAAMM
(nao precisa de chave). Filtro: UF = AC e (funcao 12 - Educacao OU orgao MEC/FNDE).
O PDDE vem por escola (favorecido = conselho escolar / unidade executora).

Incremental: meses ja carregados nao sao baixados de novo, exceto os 3 ultimos
disponiveis (o portal corrige meses recentes).
"""
from __future__ import annotations

import csv
import io
import os
import re
import tempfile
import time
import unicodedata
import zipfile
from pathlib import Path

import httpx
import pandas as pd
from sqlalchemy import inspect, text

from .base import Coletor

PAGINA = "https://portaldatransparencia.gov.br/download-de-dados/transferencias"
ANO_INICIAL = int(os.getenv("CGU_TRANSF_ANO_INICIAL", "2014"))
ORGAOS_EDUCACAO = {"26000", "26298"}       # MEC, FNDE
# colunas guardadas (nomes normalizados); arquivos antigos podem nao ter todas
COLUNAS = ["ano_mes", "tipo_transferencia", "tipo_favorecido", "uf", "codigo_municipio_siafi",
           "nome_municipio", "codigo_orgao_siafi", "nome_orgao", "codigo_unidade_gestora",
           "nome_unidade_gestora", "codigo_funcao", "nome_funcao", "codigo_subfuncao",
           "nome_subfuncao", "codigo_programa", "nome_programa", "acao", "nome_acao",
           "linguagem_cidada", "codigo_grupo_despesa", "nome_grupo_despesa",
           "codigo_elemento_despesa", "nome_elemento_despesa", "codigo_favorecido",
           "nome_favorecido", "valor_transferido"]


def _col(nome: str) -> str:
    s = unicodedata.normalize("NFKD", nome)
    s = "".join(c for c in s if not unicodedata.combining(c)).lower()
    return re.sub(r"[^a-z0-9]+", "_", s).strip("_")


def _valor(v: str) -> float | None:
    v = (v or "").strip()
    return float(v.replace(".", "").replace(",", ".")) if v else None


class ColetorCGUTransferenciasEducacao(Coletor):
    nome = "cgu_transferencias_educacao"

    def verificar(self) -> str | None:
        html = self.get(PAGINA).text
        meses = sorted({f"{a}{m}" for a, m in re.findall(
            r'"ano"\s*:\s*"(\d{4})"\s*,\s*"mes"\s*:\s*"(\d{2})"', html) if int(a) >= ANO_INICIAL})
        if not meses:
            raise ValueError("lista de meses nao encontrada na pagina de download")
        carregados = set()
        if inspect(self.engine).has_table("cgu_transferencias_educacao", schema="raw"):
            with self.engine.connect() as c:
                carregados = {r[0] for r in c.execute(text(
                    "SELECT DISTINCT competencia FROM raw.cgu_transferencias_educacao"))}
        recentes = set(meses[-3:])
        self._pendentes = [m for m in meses if m not in carregados or m in recentes]
        print(f"{self.nome}: {len(self._pendentes)} meses a baixar ({meses[0]}..{meses[-1]})",
              flush=True)
        return None

    def _baixar_mes(self, mes: str, destino: Path) -> Path:
        # o servidor de download da CGU recusa rajadas de pedidos com 403/405/429
        # (o mesmo arquivo baixa normalmente minutos depois): espera e repete
        for tentativa in range(6):
            try:
                return self.baixar_arquivo(f"{PAGINA}/{mes}", destino)
            except httpx.HTTPStatusError as exc:
                if exc.response.status_code not in (403, 405, 429) or tentativa == 5:
                    raise
                print(f"{self.nome}: {mes} recusado ({exc.response.status_code}), "
                      f"nova tentativa em {60 * (tentativa + 1)}s", flush=True)
                time.sleep(60 * (tentativa + 1))
        raise RuntimeError("inalcancavel")

    def baixar(self):
        for mes in self._pendentes:
            time.sleep(5)
            with tempfile.TemporaryDirectory() as tmp:
                zp = self._baixar_mes(mes, Path(tmp) / f"{mes}.zip")
                with zipfile.ZipFile(zp) as z:
                    nome = [n for n in z.namelist() if n.lower().endswith(".csv")][0]
                    texto = z.read(nome).decode("latin-1")
            linhas = [r for r in csv.DictReader(io.StringIO(texto), delimiter=";")
                      if r.get("UF") == "AC" and (r.get("CÓDIGO FUNÇÃO") == "12"
                                                  or r.get("CÓDIGO ÓRGÃO SIAFI") in ORGAOS_EDUCACAO)]
            yield mes, linhas

    def carregar(self, dados) -> int:
        total = 0
        for mes, linhas in dados:
            df = pd.DataFrame([{_col(k): v for k, v in r.items() if k} for r in linhas])
            df = df.reindex(columns=COLUNAS)
            df["valor_transferido"] = df["valor_transferido"].map(_valor)
            df["competencia"] = mes
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                if inspect(c).has_table("cgu_transferencias_educacao", schema="raw"):
                    c.execute(text("DELETE FROM raw.cgu_transferencias_educacao "
                                   "WHERE competencia = :m"), {"m": mes})
                if len(linhas):
                    df.to_sql("cgu_transferencias_educacao", c, schema="raw",
                              if_exists="append", index=False)
            total += len(linhas)
            print(f"{self.nome}: {mes} -> {len(linhas)} linhas do Acre", flush=True)
        return total

    def validar(self, linhas: int) -> None:
        if self._pendentes and linhas <= 0:
            raise ValueError("nenhuma transferencia de educacao para o Acre")
