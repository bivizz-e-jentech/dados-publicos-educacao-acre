"""Tesouro Nacional - transferencias constitucionais (FPM, FPE, Fundeb, ITR, CIDE...)
para os municipios do Acre e para o estado do Acre.

Fonte: portal de dados abertos Tesouro Transparente (CKAN), datasets
"transferencias-constitucionais-para-municipios" e "...-para-estados".
Arquivos CSV (latin-1, ';'): anuais ate 2015 (~57 MB), mensais desde 2016 (~8 MB).
O nome do arquivo mensal e o mes de publicacao (ex.: _202610 traz setembro):
ano e mes saem do conteudo, nao do nome.

Incremental: cada arquivo (resource do CKAN) e baixado de novo so se o
last_modified mudou. Arquivos que se sobrepoem sao resolvidos no SQL analitico.
"""
from __future__ import annotations

import csv
import io
import os
import re
import tempfile
import unicodedata
from pathlib import Path

import pandas as pd
from sqlalchemy import inspect, text

from .base import Coletor

CKAN = "https://www.tesourotransparente.gov.br/ckan/api/3/action/package_show"
DATASETS = {
    "municipio": "transferencias-constitucionais-para-municipios",
    "estado": "transferencias-constitucionais-para-estados",
}
ANO_INICIAL = int(os.getenv("TESOURO_ANO_INICIAL", "2010"))


def _norm(s: str) -> str:
    s = unicodedata.normalize("NFKD", s or "")
    return re.sub(r"[^a-z0-9]", "", "".join(c for c in s if not unicodedata.combining(c)).lower())


def _num(v: str | None) -> float | None:
    v = (v or "").strip()
    if v in ("", "-", "--"):
        return None
    if "," in v:                      # formato brasileiro 1.234,56
        v = v.replace(".", "").replace(",", ".")
    return float(v)


class ColetorTesouroTransferencias(Coletor):
    nome = "tesouro_transferencias"

    def verificar(self) -> str | None:
        self._recursos = []
        modificados = []
        for esfera, ds in DATASETS.items():
            pkg = self.get(CKAN, params={"id": ds}).json()["result"]
            modificados.append(f"{esfera}:{pkg['metadata_modified']}")
            for r in pkg["resources"]:
                if (r.get("format") or "").upper() != "CSV":
                    continue
                anos = [int(a) for a in re.findall(r"(?:19|20)\d{2}", r.get("name") or "")]
                if anos and max(anos) < ANO_INICIAL:
                    continue
                self._recursos.append({"esfera": esfera, "id": r["id"], "nome": r.get("name"),
                                       "url": r["url"],
                                       "modificado": r.get("last_modified") or r.get("created")})
        return "|".join(modificados)

    def carregados(self) -> set[tuple[str, str]]:
        if not inspect(self.engine).has_table("tesouro_transferencias", schema="raw"):
            return set()
        with self.engine.connect() as c:
            return {(i, m) for i, m in c.execute(text(
                "SELECT DISTINCT recurso_id, recurso_modificado FROM raw.tesouro_transferencias"))}

    def baixar(self):
        ja = self.carregados()
        pendentes = [r for r in self._recursos if (r["id"], r["modificado"]) not in ja]
        print(f"tesouro_transferencias: {len(pendentes)} de {len(self._recursos)} arquivos a baixar",
              flush=True)
        for r in pendentes:
            with tempfile.TemporaryDirectory() as tmp:
                caminho = self.baixar_arquivo(r["url"], Path(tmp) / "arquivo.csv")
                bruto = caminho.read_bytes()
            try:
                texto = bruto.decode("utf-8")
            except UnicodeDecodeError:
                texto = bruto.decode("latin-1")
            yield r, self.linhas_do_acre(texto, r)

    @staticmethod
    def linhas_do_acre(texto: str, r: dict) -> list[dict]:
        leitor = csv.reader(io.StringIO(texto), delimiter=";")
        cab = [_norm(h) for h in next(leitor)]

        def idx(pred, obrigatorio=True):
            for i, h in enumerate(cab):
                if pred(h):
                    return i
            if obrigatorio:
                raise ValueError(f"{r['nome']}: coluna nao encontrada no cabecalho {cab}")
            return None

        i_mun = idx(lambda h: h == "municipio", obrigatorio=(r["esfera"] == "municipio"))
        i_uf, i_ano, i_mes = idx(lambda h: h == "uf"), idx(lambda h: h == "ano"), idx(lambda h: h == "mes")
        i_d = [idx(lambda h, n=n: h.startswith(n) and "decendio" in h) for n in "123"]
        i_item = idx(lambda h: h.startswith("item"))
        # alguns arquivos (ex.: 201805) nao tem a coluna "Transferencia": usa o item
        i_transf = idx(lambda h: h == "transferencia", obrigatorio=False)
        if i_transf is None:
            i_transf = i_item

        saida = []
        for lin in leitor:
            if len(lin) <= max(i_uf, i_ano, i_transf) or lin[i_uf].strip() != "AC":
                continue
            ano = int(lin[i_ano])
            if ano < ANO_INICIAL:
                continue
            saida.append({
                "esfera": r["esfera"],
                "municipio": lin[i_mun].strip() if i_mun is not None else None,
                "uf": "AC",
                "ano": ano,
                "mes": int(lin[i_mes]),
                "decendio_1": _num(lin[i_d[0]]),
                "decendio_2": _num(lin[i_d[1]]),
                "decendio_3": _num(lin[i_d[2]]),
                "item_transferencia": lin[i_item].strip(),
                "transferencia": lin[i_transf].strip(),
            })
        return saida

    def carregar(self, dados) -> int:
        total = 0
        for r, linhas in dados:
            df = pd.DataFrame(linhas, columns=[
                "esfera", "municipio", "uf", "ano", "mes", "decendio_1", "decendio_2",
                "decendio_3", "item_transferencia", "transferencia"])
            df["recurso_id"] = r["id"]
            df["recurso_nome"] = r["nome"]
            df["recurso_modificado"] = r["modificado"]
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                if inspect(c).has_table("tesouro_transferencias", schema="raw"):
                    c.execute(text("DELETE FROM raw.tesouro_transferencias WHERE recurso_id = :i"),
                              {"i": r["id"]})
                if df.empty:  # sem linhas do Acre: nao cria a tabela com tipos errados
                    continue
                df.to_sql("tesouro_transferencias", c, schema="raw", if_exists="append", index=False)
            total += len(df)
            print(f"tesouro_transferencias: {r['nome']} -> {len(df)} linhas do Acre", flush=True)

        # arquivos removidos do portal saem do raw
        ids = [r["id"] for r in self._recursos]
        if ids and inspect(self.engine).has_table("tesouro_transferencias", schema="raw"):
            with self.engine.begin() as c:
                c.execute(text("DELETE FROM raw.tesouro_transferencias "
                               "WHERE NOT (recurso_id = ANY(:ids))"), {"ids": ids})
        return total

    def validar(self, linhas: int) -> None:
        # numa execucao incremental sem arquivo novo, 0 linhas e normal
        with self.engine.connect() as c:
            if not c.execute(text("SELECT EXISTS (SELECT 1 FROM raw.tesouro_transferencias)")).scalar():
                raise ValueError("raw.tesouro_transferencias vazia")
