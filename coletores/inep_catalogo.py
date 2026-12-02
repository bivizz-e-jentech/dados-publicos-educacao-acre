"""Inep - Catalogo de Escolas do Acre (endereco, telefone, porte, etapas, coordenadas).

Fonte MANUAL: o Catalogo e um painel Oracle BI (anonymousdata.inep.gov.br), sem API nem
arquivo para download direto. Uma vez por ano (depois do Censo Escolar):
  1. abrir o Catalogo de Escolas, filtrar UF = AC, Aplicar, Exportar;
  2. copiar o CSV para dados/manual/inep_catalogo_escolas/ no servidor (qualquer nome .csv).
O coletor carrega o arquivo mais recente da pasta e so regrava se o arquivo mudou.
Obs.: no Acre so ~1/3 das escolas tem latitude/longitude no Catalogo (quase nenhuma em
terra indigena); as demais ficam ligadas so ao municipio.
"""
from __future__ import annotations

import io
import re
import unicodedata
from datetime import datetime
from pathlib import Path

import pandas as pd

from .base import Coletor

PASTA = Path("dados/manual/inep_catalogo_escolas")


def _col(nome: str) -> str:
    s = unicodedata.normalize("NFKD", nome)
    s = "".join(c for c in s if not unicodedata.combining(c)).lower()
    return re.sub(r"[^a-z0-9]+", "_", s).strip("_")


def _coord(v) -> float | None:
    v = str(v or "").strip().replace(",", ".")
    try:
        return float(v) if v else None
    except ValueError:
        return None


class ColetorInepCatalogoEscolas(Coletor):
    nome = "inep_catalogo_escolas"

    def verificar(self) -> str | None:
        arquivos = sorted(PASTA.glob("*.csv"), key=lambda p: p.stat().st_mtime)
        self._arquivo = arquivos[-1] if arquivos else None
        if self._arquivo is None:
            print(f"{self.nome}: nenhum CSV em {PASTA} (exportacao manual do Catalogo)", flush=True)
            return "sem arquivo"
        return self.hash_bytes(self._arquivo.read_bytes())

    def baixar(self) -> pd.DataFrame | None:
        if self._arquivo is None:
            return None
        bruto = self._arquivo.read_bytes()
        for enc in ("utf-8-sig", "latin-1"):
            try:
                texto = bruto.decode(enc)
                break
            except UnicodeDecodeError:
                continue
        df = pd.read_csv(io.StringIO(texto), dtype=str, keep_default_na=False)
        df.columns = [_col(c) for c in df.columns]
        return df

    def carregar(self, df: pd.DataFrame | None) -> int:
        if df is None:
            return 0
        df["co_entidade"] = pd.to_numeric(df["codigo_inep"], errors="coerce").astype("Int64")
        df["latitude"] = df["latitude"].map(_coord)
        df["longitude"] = df["longitude"].map(_coord)
        df["arquivo"] = self._arquivo.name
        df["data_arquivo"] = datetime.fromtimestamp(self._arquivo.stat().st_mtime)
        df["data_coleta"] = self.data_coleta
        df.to_sql("inep_catalogo_escolas", self.engine, schema="raw", if_exists="replace",
                  index=False)
        return len(df)

    def validar(self, linhas: int) -> None:
        if self._arquivo is not None and linhas <= 0:
            raise ValueError("CSV do Catalogo sem linhas")
