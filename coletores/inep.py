"""Inep - microdados do Censo Escolar (educacao basica), escolas do Acre.

Um ZIP nacional por ano (~30 MB; 2025 ~540 MB) com um CSV de uma linha por escola
(370-430 colunas, variam por ano). Guarda em raw.inep_censo_escola so as escolas do
Acre, com a linha completa em JSONB; as colunas usadas no BI sao extraidas no SQL.

Certificado: download.inep.gov.br nao envia o certificado intermediario da cadeia
(RNP ICPEdu GR46 OV TLS CA 2025, emitido pela GlobalSign Root R46). O intermediario
vai junto em coletores/rnp_icpedu_gr46_ov_tls_ca_2025.pem e e somado ao certifi:
a verificacao TLS continua ligada. Valido ate 2030-11-19.
"""
from __future__ import annotations

import csv
import io
import os
import re
import ssl
import tempfile
import time
import zipfile
from pathlib import Path

import certifi
import httpx
import pandas as pd
from sqlalchemy import inspect, text
from sqlalchemy.dialects.postgresql import JSONB
from tenacity import retry, retry_if_exception, stop_after_attempt, wait_exponential

from .base import Coletor, erro_temporario

PAGINA = ("https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/"
          "microdados/censo-escolar")
# o nome nem sempre segue o padrao (2025 saiu como ..._2025_.zip): le os links da pagina
RE_ZIP = re.compile(r"https://download\.inep\.gov\.br/dados_abertos/"
                    r"microdados_censo_escolar_(\d{4})[^\"'\s<>]*\.zip")
RE_CSV = re.compile(r"microdados_ed_basica_(\d{4})\.csv$", re.IGNORECASE)
# 2025+: uma tabela por tema, todas com uma linha por escola (Gestor e Curso_Tecnico ficam
# de fora: tem varias linhas por escola)
TABELAS_ESCOLA_2025 = ("Escola", "Matricula", "Docente", "Turma")
CERT_INTERMEDIARIO = Path(__file__).with_name("rnp_icpedu_gr46_ov_tls_ca_2025.pem")
ANO_INICIAL = int(os.getenv("INEP_ANO_INICIAL", "2010"))


def _contexto_tls() -> ssl.SSLContext:
    ctx = ssl.create_default_context(cafile=certifi.where())
    ctx.load_verify_locations(cafile=str(CERT_INTERMEDIARIO))
    return ctx


class InepBase(Coletor):
    """Base dos coletores do Inep: cliente com a cadeia TLS completa e utilitarios
    para ler as paginas do gov.br (que carregam as abas por ano em <pagina>/<aba>)."""

    def __init__(self) -> None:
        super().__init__()
        self.http.close()
        self.http = httpx.Client(timeout=httpx.Timeout(60, read=300), follow_redirects=True,
                                 verify=_contexto_tls(),
                                 headers={"User-Agent": "dados-educacao-acre/1.0"})

    def abas(self, pagina: str) -> list[str]:
        """Rotulos das abas da pagina (ex.: '2024', '2005 | 2025')."""
        return list(dict.fromkeys(re.findall(r'data-id="([^"]+)"', self.get(pagina).text)))

    def links_download(self, url: str) -> list[str]:
        html = self.get(url).text
        return sorted(set(re.findall(r'href="(https?://download\.inep\.gov\.br/[^"]+)"', html)))

    # download.inep.gov.br reseta conexoes com frequencia: tenta de novo com espera crescente
    @retry(stop=stop_after_attempt(6),
           wait=wait_exponential(multiplier=3, max=90),
           retry=retry_if_exception(erro_temporario), reraise=True)
    def assinatura_remota(self, url: str) -> str:
        time.sleep(1)
        cab = self.http.head(url).headers
        if not any(cab.get(h) for h in ("etag", "last-modified", "content-length")):
            # alguns arquivos nao respondem HEAD direito: pega so os cabecalhos do GET
            with self.http.stream("GET", url) as r:
                r.raise_for_status()
                cab = r.headers
        return "|".join(cab.get(h, "") for h in ("etag", "last-modified", "content-length"))


class ColetorInepCensoEscolar(InepBase):
    nome = "inep_censo_escolar"

    def links(self) -> dict[int, str]:
        html = self.get(PAGINA).text
        return {int(m.group(1)): m.group(0) for m in RE_ZIP.finditer(html)
                if int(m.group(1)) >= ANO_INICIAL}

    def assinaturas_carregadas(self) -> dict[int, str]:
        if not inspect(self.engine).has_table("inep_censo_escola", schema="raw"):
            return {}
        with self.engine.connect() as c:
            return {a: s for a, s in c.execute(text(
                "SELECT DISTINCT ano, assinatura_arquivo FROM raw.inep_censo_escola"))}

    def verificar(self) -> str | None:
        """Monta a lista de anos novos ou alterados (ETag/Last-Modified/tamanho)."""
        carregadas = self.assinaturas_carregadas()
        self._pendentes = []
        for ano, url in sorted(self.links().items()):
            sig = self.assinatura_remota(url)
            if carregadas.get(ano) != sig:
                self._pendentes.append((ano, url, sig))
        if not self._pendentes:
            return "|".join(f"{a}:{s}" for a, s in sorted(carregadas.items()))
        return None

    # ---------- coleta ----------
    @staticmethod
    def _csv_acre(z: zipfile.ZipFile, membro: str) -> tuple[list[str], list[list[str]]]:
        for enc in ("utf-8", "latin-1"):
            try:
                with z.open(membro) as f:
                    leitor = csv.reader(io.TextIOWrapper(f, encoding=enc, newline=""),
                                        delimiter=";")
                    cab = next(leitor)
                    i_uf = cab.index("SG_UF")
                    return cab, [lin for lin in leitor if lin[i_uf] == "AC"]
            except UnicodeDecodeError:
                continue
        raise ValueError(f"{membro}: codificacao do CSV nao reconhecida")

    def escolas_do_acre(self, zip_path: Path, ano: int) -> tuple[list[str], list[list[str]]]:
        with zipfile.ZipFile(zip_path) as z:
            unico = [n for n in z.namelist() if RE_CSV.search(n)]
            if unico:
                return self._csv_acre(z, unico[0])
            # A partir de 2025 o Inep divide a linha da escola em varias tabelas (uma linha
            # por escola em cada). Junta por CO_ENTIDADE para manter o formato dos outros anos.
            partes = [n for parte in TABELAS_ESCOLA_2025 for n in z.namelist()
                      if re.search(rf"Tabela_{parte}_\d{{4}}[^/]*\.csv$", n, re.IGNORECASE)]
            if not partes:
                raise ValueError(f"{ano}: nem microdados_ed_basica nem Tabela_Escola no ZIP")
            cab: list[str] = []
            escolas: dict[str, dict] = {}
            for membro in partes:
                c, linhas = self._csv_acre(z, membro)
                cab += [col for col in c if col not in cab]
                i_ent = c.index("CO_ENTIDADE")
                for lin in linhas:
                    escolas.setdefault(lin[i_ent], {}).update(zip(c, lin))
            return cab, [[e.get(col, "") for col in cab] for e in escolas.values()]

    def baixar(self):
        # Gerador: cada ano e gravado antes do proximo (uma queda nao perde o que ja foi)
        for ano, url, sig in self._pendentes:
            with tempfile.TemporaryDirectory() as tmp:
                zip_path = self.baixar_arquivo(url, Path(tmp) / f"censo_{ano}.zip")
                cab, linhas = self.escolas_do_acre(zip_path, ano)
            buf = io.StringIO()
            csv.writer(buf, delimiter=";").writerows([cab, *linhas])
            self.salvar_raw(f"censo_escolar_AC_{ano}.csv", buf.getvalue().encode("utf-8"))
            yield ano, sig, cab, linhas

    def carregar(self, dados) -> int:
        total = 0
        for ano, sig, cab, linhas in dados:
            registros = [{k: (v if v != "" else None) for k, v in zip(cab, lin)} for lin in linhas]
            df = pd.DataFrame({
                "ano": ano,
                "co_entidade": [int(r["CO_ENTIDADE"]) for r in registros],
                "no_entidade": [r.get("NO_ENTIDADE") for r in registros],
                "co_municipio": [int(r["CO_MUNICIPIO"]) for r in registros],
                "dados": registros,
            })
            df["assinatura_arquivo"] = sig
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                if inspect(c).has_table("inep_censo_escola", schema="raw"):
                    c.execute(text("DELETE FROM raw.inep_censo_escola WHERE ano = :a"), {"a": ano})
                df.to_sql("inep_censo_escola", c, schema="raw", if_exists="append",
                          index=False, dtype={"dados": JSONB})
            total += len(df)
            print(f"inep_censo_escolar: {ano} -> {len(df)} escolas do Acre", flush=True)
        return total

    def validar(self, linhas: int) -> None:
        # sem anos pendentes, 0 linhas e o esperado (nada mudou na origem)
        if self._pendentes and linhas <= 0:
            raise ValueError("nenhuma escola do Acre carregada")
