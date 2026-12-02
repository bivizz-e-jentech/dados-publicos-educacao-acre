"""DATASUS - SINASC: nascidos vivos de maes residentes no Acre (um registro por nascimento).

FTP publico do DATASUS, um arquivo DBC por UF e ano (~1 MB para o Acre):
  ftp.datasus.gov.br/dissemin/publicos/SINASC/1996_/Dados/DNRES/DNACaaaa.dbc  (consolidado)
  ftp.datasus.gov.br/dissemin/publicos/SINASC/PRELIM/DNRES/DNACaaaa.dbc       (preliminar)
DBC = DBF comprimido: pyreaddbc descomprime, dbfread le.

Guarda so as colunas usadas (municipio de residencia, idade e escolaridade da mae, pre-natal,
peso, semanas de gestacao...). Nao ha nome nem documento no arquivo publico.
Anos preliminares sao substituidos quando o consolidado sai.
"""
from __future__ import annotations

import ftplib
import os
import re
import tempfile
from pathlib import Path

import pandas as pd
import pyreaddbc
from dbfread import DBF
from sqlalchemy import inspect, text

from .base import Coletor

HOST = "ftp.datasus.gov.br"
PASTAS = {"consolidado": "/dissemin/publicos/SINASC/1996_/Dados/DNRES",
          "preliminar": "/dissemin/publicos/SINASC/PRELIM/DNRES"}
ANO_INICIAL = int(os.getenv("SINASC_ANO_INICIAL", "2010"))
COLUNAS = ["CODMUNRES", "CODMUNNASC", "LOCNASC", "IDADEMAE", "ESCMAE", "ESCMAE2010",
           "RACACORMAE", "QTDFILVIVO", "GESTACAO", "SEMAGESTAC", "GRAVIDEZ", "PARTO",
           "CONSULTAS", "CONSPRENAT", "MESPRENAT", "DTNASC", "SEXO", "PESO", "APGAR5",
           "IDANOMAL"]
TABELA = "sinasc_nascido_vivo"


class ColetorSINASC(Coletor):
    nome = "sinasc_nascidos_vivos"

    def _ftp(self) -> ftplib.FTP:
        f = ftplib.FTP(HOST, timeout=180)
        f.login()
        return f

    def verificar(self) -> str | None:
        arquivos = {}
        f = self._ftp()
        for situacao, pasta in PASTAS.items():
            f.cwd(pasta)
            for nome in f.nlst():
                m = re.fullmatch(r"DNAC(\d{4})\.dbc", nome, re.I)
                if m and int(m.group(1)) >= ANO_INICIAL:
                    ano = int(m.group(1))
                    # consolidado vale mais que preliminar do mesmo ano
                    if ano in arquivos and arquivos[ano][0] == "consolidado":
                        continue
                    try:
                        mdtm = f.voidcmd(f"MDTM {nome}")[4:].strip()
                    except ftplib.error_perm:
                        mdtm = ""
                    arquivos[ano] = (situacao, f"{pasta}/{nome}", f"{f.size(nome)}-{mdtm}")
        f.quit()
        carregados = {}
        if inspect(self.engine).has_table(TABELA, schema="raw"):
            with self.engine.connect() as c:
                carregados = {a: s for a, s in c.execute(text(
                    f"SELECT DISTINCT ano, assinatura_arquivo FROM raw.{TABELA}"))}
        self._pendentes = {a: v for a, v in arquivos.items() if carregados.get(a) != v[2]}
        print(f"{self.nome}: {len(arquivos)} anos no FTP, {len(self._pendentes)} a carregar "
              f"{sorted(self._pendentes)}", flush=True)
        return "|".join(f"{a}:{v[2]}" for a, v in sorted(arquivos.items()))

    def baixar(self):
        for ano, (situacao, caminho, assinatura) in sorted(self._pendentes.items()):
            with tempfile.TemporaryDirectory() as tmp:
                dbc, dbf = Path(tmp) / "a.dbc", Path(tmp) / "a.dbf"
                f = self._ftp()
                with dbc.open("wb") as fh:
                    f.retrbinary(f"RETR {caminho}", fh.write)
                f.quit()
                pyreaddbc.dbc2dbf(str(dbc), str(dbf))
                registros = [{k: r.get(k) for k in COLUNAS}
                             for r in DBF(str(dbf), encoding="latin-1", char_decode_errors="replace")]
            df = pd.DataFrame(registros, columns=COLUNAS)
            df.columns = [c.lower() for c in df.columns]
            df["ano"] = ano
            df["situacao"] = situacao
            df["assinatura_arquivo"] = assinatura
            yield ano, df

    def carregar(self, dados) -> int:
        total = 0
        for ano, df in dados:
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                if inspect(c).has_table(TABELA, schema="raw"):
                    c.execute(text(f"DELETE FROM raw.{TABELA} WHERE ano = :a"), {"a": ano})
                df.astype({c: "string" for c in df.columns
                           if c not in ("ano", "data_coleta")}).to_sql(
                    TABELA, c, schema="raw", if_exists="append", index=False)
            total += len(df)
            print(f"{self.nome}: {ano} ({df['situacao'].iat[0]}) -> {len(df)} nascimentos", flush=True)
        return total

    def validar(self, linhas: int) -> None:
        if self._pendentes and linhas <= 0:
            raise ValueError("SINASC sem registros")
