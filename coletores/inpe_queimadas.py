"""INPE - BDQueimadas: focos de calor no Acre (um registro por foco, com coordenadas).

Duas origens no servidor de dados do INPE (sem chave):
  - anual por UF, satelite de referencia (AQUA_M-T), um zip por ano, fechado:
      .../focos/csv/anual/EstadosBr_sat_ref/AC/focos_br_ac_ref_AAAA.zip
  - mensal, Brasil, TODOS os satelites (~130 MB por mes), para os anos ainda sem o anual:
      .../focos/csv/mensal/Brasil/focos_mensal_br_AAAAMM.csv
    daqui so ficam as linhas do Acre.
Para serie historica comparavel use so o satelite de referencia (`referencia = true`): os
demais satelites detectam o mesmo fogo varias vezes. O SQL analitico ja filtra.

Incremental: arquivo anual carregado nao e baixado de novo; dos mensais, so os meses novos
e os 2 ultimos (o INPE completa o mes corrente). Quando sai o anual de um ano, os mensais
desse ano sao apagados.
"""
from __future__ import annotations

import csv
import io
import os
import re
import zipfile

import pandas as pd
from sqlalchemy import inspect, text

from .base import Coletor

BASE = "https://dataserver-coids.inpe.br/queimadas/queimadas/focos/csv"
ANUAL = f"{BASE}/anual/EstadosBr_sat_ref/AC/"
MENSAL = f"{BASE}/mensal/Brasil/"
SATELITE_REF = "AQUA_M-T"
ANO_INICIAL = int(os.getenv("INPE_ANO_INICIAL", "2010"))
TABELA = "inpe_foco_queimada"
COLUNAS = ["foco_id", "lat", "lon", "data_hora", "satelite", "referencia", "municipio",
           "cod_ibge", "bioma", "numero_dias_sem_chuva", "precipitacao", "risco_fogo", "frp",
           "arquivo"]


def _linhas_texto(blocos):
    """Bytes em streaming -> linhas de texto (utf-8; latin-1 se a linha nao for utf-8)."""
    resto = b""
    for bloco in blocos:
        resto += bloco
        *linhas, resto = resto.split(b"\n")
        for lin in linhas:
            try:
                yield lin.decode("utf-8").rstrip("\r")
            except UnicodeDecodeError:
                yield lin.decode("latin-1").rstrip("\r")
    if resto:
        yield resto.decode("utf-8", errors="replace").rstrip("\r")


class ColetorINPEQueimadas(Coletor):
    nome = "inpe_queimadas"

    def verificar(self) -> str | None:
        anuais = {int(a): ANUAL + n for n, a in
                  re.findall(r'href="(focos_br_ac_ref_(\d{4})\.zip)"', self.get(ANUAL).text)
                  if int(a) >= ANO_INICIAL}
        mensais = {m: MENSAL + n for n, m in
                   re.findall(r'href="(focos_mensal_br_(\d{6})\.csv)"', self.get(MENSAL).text)
                   if int(m[:4]) not in anuais and int(m[:4]) >= ANO_INICIAL}
        carregados = set()
        if inspect(self.engine).has_table(TABELA, schema="raw"):
            with self.engine.connect() as c:
                carregados = {r[0] for r in c.execute(text(f"SELECT DISTINCT arquivo FROM raw.{TABELA}"))}
        recentes = set(sorted(mensais)[-2:])
        self._anuais = {a: u for a, u in anuais.items() if u.rsplit("/", 1)[-1] not in carregados}
        self._mensais = {m: u for m, u in mensais.items()
                         if u.rsplit("/", 1)[-1] not in carregados or m in recentes}
        print(f"{self.nome}: {len(self._anuais)} anuais e {len(self._mensais)} mensais a carregar",
              flush=True)
        return None

    def _anual(self, url: str) -> pd.DataFrame:
        z = zipfile.ZipFile(io.BytesIO(self.get(url).content))
        df = pd.read_csv(z.open(z.namelist()[0]), dtype=str)
        return pd.DataFrame({
            "foco_id": df["foco_id"], "lat": df["lat"], "lon": df["lon"],
            "data_hora": df["data_pas"], "satelite": SATELITE_REF, "referencia": True,
            "municipio": df["municipio"], "cod_ibge": None, "bioma": df["bioma"],
            "numero_dias_sem_chuva": None, "precipitacao": None, "risco_fogo": None, "frp": None,
        })

    def _mensal(self, url: str) -> pd.DataFrame:
        linhas = []
        with self.http.stream("GET", url, timeout=600) as r:
            r.raise_for_status()
            leitor = csv.DictReader(_linhas_texto(r.iter_bytes(1 << 20)))
            for lin in leitor:
                if (lin.get("estado_id") or "").strip() == "12":
                    linhas.append(lin)
        df = pd.DataFrame(linhas, columns=leitor.fieldnames)
        return pd.DataFrame({
            "foco_id": df["id"], "lat": df["lat"].str.strip(), "lon": df["lon"].str.strip(),
            "data_hora": df["data_hora_gmt"], "satelite": df["satelite"],
            "referencia": df["satelite"] == SATELITE_REF, "municipio": df["municipio"],
            "cod_ibge": df["municipio_id"], "bioma": df["bioma"],
            "numero_dias_sem_chuva": df["numero_dias_sem_chuva"], "precipitacao": df["precipitacao"],
            "risco_fogo": df["risco_fogo"], "frp": df["frp"],
        })

    def baixar(self):
        for ano, url in sorted(self._anuais.items()):
            yield url.rsplit("/", 1)[-1], ano, self._anual(url)
        for mes, url in sorted(self._mensais.items()):
            yield url.rsplit("/", 1)[-1], None, self._mensal(url)

    def carregar(self, dados) -> int:
        total = 0
        for arquivo, ano_anual, df in dados:
            df["arquivo"] = arquivo
            df = df.reindex(columns=COLUNAS)
            for c in ("lat", "lon", "numero_dias_sem_chuva", "precipitacao", "risco_fogo", "frp"):
                df[c] = pd.to_numeric(df[c], errors="coerce")
            df["cod_ibge"] = pd.to_numeric(df["cod_ibge"], errors="coerce").astype("Int64")
            df["data_hora"] = pd.to_datetime(df["data_hora"], errors="coerce")
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                if inspect(c).has_table(TABELA, schema="raw"):
                    c.execute(text(f"DELETE FROM raw.{TABELA} WHERE arquivo = :a"), {"a": arquivo})
                    if ano_anual:   # o anual substitui os mensais do mesmo ano
                        c.execute(text(f"DELETE FROM raw.{TABELA} WHERE arquivo LIKE :p"),
                                  {"p": f"focos_mensal_br_{ano_anual}%"})
                df.to_sql(TABELA, c, schema="raw", if_exists="append", index=False)
            total += len(df)
            print(f"{self.nome}: {arquivo} -> {len(df)} focos no Acre", flush=True)
        return total

    def validar(self, linhas: int) -> None:
        if (self._anuais or self._mensais) and linhas <= 0:
            raise ValueError("nenhum foco carregado")
