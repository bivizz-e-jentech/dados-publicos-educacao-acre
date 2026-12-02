"""FNDE - SIOPE: indicadores de financiamento da educacao do estado do Acre e municipios.

Fonte: ftp://ftp2.fnde.gov.br/dadosabertos/SIOPE/INDICADORES_*.CSV (latin-1, ';').
ATENCAO: os dados abertos do SIOPE em arquivo vao so ate 2019 (2008-2016 num arquivo
e 2017, 2018, 2019 separados). De 2020 em diante nao ha arquivo publico no FTP.

Indicadores por bimestre: % aplicado em MDE (minimo 25%), % do Fundeb no magisterio
(minimo 60%/70%), investimento por aluno por etapa, composicao da despesa etc.
"""
from __future__ import annotations

import csv
import ftplib
import io
import os
import tempfile
from pathlib import Path

import pandas as pd
from sqlalchemy import inspect, text
from tenacity import retry, retry_if_exception_type, stop_after_attempt, wait_exponential

from .base import Coletor

HOST = "ftp2.fnde.gov.br"
PASTA = "/dadosabertos/SIOPE"
ANO_INICIAL = int(os.getenv("SIOPE_ANO_INICIAL", "2010"))
ERROS_FTP = (ftplib.Error, OSError, EOFError)


def _num(v: str) -> float | None:
    v = (v or "").strip()
    if not v:
        return None
    try:
        return float(v.replace(".", "").replace(",", "."))
    except ValueError:
        return None


class ColetorSiopeIndicadores(Coletor):
    nome = "siope_indicadores"

    def _ftp(self) -> ftplib.FTP:
        ftp = ftplib.FTP(HOST, timeout=120, encoding="latin-1")
        ftp.login()
        ftp.cwd(PASTA)
        return ftp

    @retry(stop=stop_after_attempt(4), wait=wait_exponential(multiplier=5, max=120),
           retry=retry_if_exception_type(ERROS_FTP), reraise=True)
    def verificar(self) -> str | None:
        ftp = self._ftp()
        try:
            arquivos = sorted(n for n in ftp.nlst() if n.upper().startswith("INDICADORES_"))
            self._arquivos = {}
            for n in arquivos:
                mdtm = ftp.sendcmd(f"MDTM {n}").split()[-1]
                self._arquivos[n] = f"{mdtm}|{ftp.size(n)}"
        finally:
            ftp.close()
        return "|".join(f"{n}:{s}" for n, s in self._arquivos.items())

    @retry(stop=stop_after_attempt(4), wait=wait_exponential(multiplier=5, max=120),
           retry=retry_if_exception_type(ERROS_FTP), reraise=True)
    def _baixar_ftp(self, nome: str, destino: Path) -> None:
        ftp = self._ftp()
        try:
            with destino.open("wb") as f:
                ftp.retrbinary(f"RETR {nome}", f.write, blocksize=1 << 20)
        finally:
            ftp.close()

    def baixar(self):
        carregados = {}
        if inspect(self.engine).has_table("siope_indicadores", schema="raw"):
            with self.engine.connect() as c:
                carregados = dict(c.execute(text(
                    "SELECT DISTINCT arquivo, assinatura_arquivo FROM raw.siope_indicadores")).all())
        for nome, sig in self._arquivos.items():
            if carregados.get(nome) == sig:
                continue
            with tempfile.TemporaryDirectory() as tmp:
                caminho = Path(tmp) / nome
                self._baixar_ftp(nome, caminho)
                linhas = []
                with caminho.open(encoding="latin-1", newline="") as f:
                    for r in csv.DictReader(f, delimiter=";"):
                        if (r.get("CO_UF") or "").strip() != "12":
                            continue
                        if int(r["AN_EXERCICIO"]) < ANO_INICIAL:
                            continue
                        linhas.append(r)
            yield nome, sig, linhas

    def carregar(self, dados) -> int:
        total = 0
        for nome, sig, linhas in dados:
            df = pd.DataFrame([{
                "ano": int(r["AN_EXERCICIO"]),
                "tipo_periodo": r.get("TP_PERIODO"),
                "periodo": int(r["NU_PERIODO"]) if (r.get("NU_PERIODO") or "").isdigit() else None,
                "esfera": r.get("NO_ESFERA_ADM"),
                "co_municipio": r.get("CO_MUNICIPIO"),
                "municipio": r.get("NO_MUNICIPIO"),
                "co_indicador": r.get("CO_INDICADOR"),
                "indicador": r.get("NO_INDICADOR"),
                "valor": _num(r.get("VL_DECLARADO")),
            } for r in linhas])
            df["arquivo"] = nome
            df["assinatura_arquivo"] = sig
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                if inspect(c).has_table("siope_indicadores", schema="raw"):
                    c.execute(text("DELETE FROM raw.siope_indicadores WHERE arquivo = :a"),
                              {"a": nome})
                if not df.empty:
                    df.to_sql("siope_indicadores", c, schema="raw", if_exists="append", index=False)
            total += len(df)
            print(f"siope_indicadores: {nome} -> {len(df)} linhas do Acre", flush=True)
        return total

    def validar(self, linhas: int) -> None:
        with self.engine.connect() as c:
            if not c.execute(text("SELECT EXISTS (SELECT 1 FROM raw.siope_indicadores)")).scalar():
                raise ValueError("raw.siope_indicadores vazia")
