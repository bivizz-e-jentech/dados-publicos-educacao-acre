"""Anatel - densidade de banda larga fixa e de telefonia movel por municipio do Acre, por mes.

A Anatel publica um zip nacional por servico (banda larga fixa ~1 GB; telefonia movel menor)
com os acessos ano a ano e uma tabela de densidade por municipio. So a tabela de densidade
e lida, por HTTP Range direto dentro do zip (~20 MB transferidos, sem baixar o zip todo).

Densidade = acessos por 100 habitantes/domicilios, conforme a metodologia da Anatel (o PDF
"Densidades.pdf" que vem no zip e salvo em dados/raw). Linhas: Brasil, UF e municipio; aqui
ficam as do Acre (UF e municipios).
Atencao: a serie publicada tem meses com valores claramente errados (ex.: AC com 0,2 em
fev/2026 contra ~18 nos meses vizinhos); o SQL analitico marca esses pontos.
"""
from __future__ import annotations

import io
import zipfile

import pandas as pd

from .base import Coletor

BASE = "https://www.anatel.gov.br/dadosabertos/paineis_de_dados/acessos/"
SERVICOS = {"banda_larga_fixa": ("acessos_banda_larga_fixa.zip", "Densidade_Banda_Larga_Fixa.csv"),
            "telefonia_movel": ("acessos_telefonia_movel.zip", "Densidade_Telefonia_Movel.csv")}


class _ArquivoRemoto(io.RawIOBase):
    """Arquivo remoto lido sob demanda por HTTP Range (permite abrir um zip sem baixa-lo)."""

    def __init__(self, coletor: Coletor, url: str) -> None:
        self.c, self.url, self.pos = coletor, url, 0
        self.tam = int(coletor.http.head(url).headers["content-length"])

    def seekable(self) -> bool:
        return True

    def readable(self) -> bool:
        return True

    def tell(self) -> int:
        return self.pos

    def seek(self, off: int, whence: int = 0) -> int:
        self.pos = {0: off, 1: self.pos + off, 2: self.tam + off}[whence]
        return self.pos

    def readinto(self, b) -> int:
        if self.pos >= self.tam:
            return 0
        fim = min(self.pos + len(b), self.tam) - 1
        dados = self.c.get(self.url, headers={"Range": f"bytes={self.pos}-{fim}"}).content
        b[:len(dados)] = dados
        self.pos += len(dados)
        return len(dados)


class ColetorAnatelDensidade(Coletor):
    nome = "anatel_densidade"

    def verificar(self) -> str | None:
        return "|".join(f"{s}={self.http.head(BASE + z).headers.get('last-modified')}"
                        for s, (z, _) in SERVICOS.items())

    def baixar(self) -> pd.DataFrame:
        partes = []
        for servico, (arq_zip, membro) in SERVICOS.items():
            z = zipfile.ZipFile(io.BufferedReader(_ArquivoRemoto(self, BASE + arq_zip), 1 << 20))
            if "Densidades.pdf" in z.namelist():
                self.salvar_raw(f"{servico}_Densidades.pdf", z.read("Densidades.pdf"))
            df = pd.read_csv(io.BytesIO(z.read(membro)), sep=";", dtype=str, encoding="utf-8-sig")
            df.columns = ["ano", "mes", "uf", "municipio", "cod_ibge", "densidade", "nivel"]
            df = df[df["uf"] == "AC"].copy()
            df["servico"] = servico
            partes.append(df)
            print(f"{self.nome}: {servico} -> {len(df)} linhas do Acre", flush=True)
        return pd.concat(partes, ignore_index=True)

    def carregar(self, df: pd.DataFrame) -> int:
        df["ano"] = pd.to_numeric(df["ano"]).astype(int)
        df["mes"] = pd.to_numeric(df["mes"]).astype(int)
        df["cod_ibge"] = pd.to_numeric(df["cod_ibge"]).astype(int)
        df["densidade"] = pd.to_numeric(df["densidade"].str.replace(",", "."), errors="coerce")
        df["data_coleta"] = self.data_coleta
        df.to_sql("anatel_densidade", self.engine, schema="raw", if_exists="replace", index=False)
        return len(df)
