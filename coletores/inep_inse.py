"""Inep - Indicador de Nivel Socioeconomico (INSE) por escola, escolas do Acre.

Pagina com uma aba por edicao (2023, 2021, 2019, 2015, 2011-2013); cada aba tem o arquivo
de escolas (xlsx, ou zip com xlsx). O INSE e calculado a partir do questionario do Saeb
respondido pelos alunos: so tem INSE a escola que participou do Saeb.

Metodologia: 2019, 2021 e 2023 usam a mesma escala (media ~3 a 7, niveis I a VIII, com o %
de alunos em cada nivel). 2015 e 2011-2013 usam outra escala (valor ~30 a 80, "Grupo 1..6")
e nao sao comparaveis com as edicoes novas: ficam marcadas em `metodologia`.
"""
from __future__ import annotations

import io
import re
import zipfile

import pandas as pd

from .inep import InepBase

PAGINA = ("https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/"
          "indicadores-educacionais/nivel-socioeconomico")
TABELA = "inep_inse_escola"


def _norm(c) -> str:
    return re.sub(r"[^A-Z0-9]+", "_", str(c).upper()).strip("_")


def _achar(colunas: list[str], *padroes: str) -> str | None:
    for p in padroes:
        for c in colunas:
            if re.fullmatch(p, c):
                return c
    return None


class ColetorInepINSE(InepBase):
    nome = "inep_inse"

    def verificar(self) -> str | None:
        self._arquivos = {}
        for aba in self.abas(PAGINA):
            if not re.match(r"\d{4}", aba):
                continue
            for u in self.links_download(f"{PAGINA}/{aba}"):
                nome = u.rsplit("/", 1)[-1].lower()
                if "escola" in nome or (nome.endswith(".zip") and "inse" in nome):
                    self._arquivos[aba] = u
        if not self._arquivos:
            raise ValueError("nenhum arquivo de INSE por escola na pagina")
        print(f"{self.nome}: edicoes {sorted(self._arquivos)}", flush=True)
        return "|".join(f"{a}={self.assinatura_remota(u)}" for a, u in sorted(self._arquivos.items()))

    def _ler(self, edicao: str, url: str) -> pd.DataFrame:
        destino = self.pasta_raw / url.rsplit("/", 1)[-1]
        self.baixar_arquivo(url, destino)
        bruto = destino.read_bytes()
        if url.lower().endswith(".zip"):
            z = zipfile.ZipFile(io.BytesIO(bruto))
            nome = [n for n in z.namelist() if n.lower().endswith((".xlsx", ".xls"))][0]
            bruto = z.read(nome)
        planilha = pd.read_excel(io.BytesIO(bruto), sheet_name=0, header=None, dtype=str)
        # cabecalho: primeira linha com a coluna do codigo da escola
        i = next(i for i, lin in planilha.iterrows()
                 if any(re.fullmatch(r"(CO|COD|ID)_ESCOLA", _norm(v)) for v in lin if pd.notna(v)))
        df = planilha.iloc[i + 1:].copy()
        df.columns = [_norm(c) for c in planilha.iloc[i]]
        cols = list(df.columns)
        uf = _achar(cols, r"CO_UF", r"COD_ESTADO")
        df = df[df[uf].astype(str).str.strip().str.replace(r"\.0$", "", regex=True) == "12"]
        mapa = {
            "co_entidade": _achar(cols, r"(CO|COD|ID)_ESCOLA"),
            "no_escola": _achar(cols, r"(NO|NOME)_ESCOLA"),
            "cod_ibge": _achar(cols, r"(CO|COD)_MUNICIPIO"),
            "qtd_alunos_inse": _achar(cols, r"QTD_ALUNOS_INSE"),
            "inse_valor": _achar(cols, r"MEDIA_INSE", r"INSE_VALOR_ABSOLUTO"),
            "inse_classificacao": _achar(cols, r"INSE_CLASSIFICACAO", r"INSE_CLASSIFICA.*"),
        }
        for n in range(1, 9):
            mapa[f"pc_nivel_{n}"] = _achar(cols, fr"PC_NIVEL_{n}")
        saida = pd.DataFrame({k: (df[v].values if v else None) for k, v in mapa.items()})
        saida["edicao"] = edicao
        saida["ano"] = int(edicao[-4:])
        saida["metodologia"] = "2019+" if int(edicao[:4]) >= 2019 else "anterior a 2019"
        print(f"{self.nome}: {edicao} -> {len(saida)} escolas do Acre", flush=True)
        return saida

    def baixar(self) -> pd.DataFrame:
        return pd.concat([self._ler(a, u) for a, u in sorted(self._arquivos.items())],
                         ignore_index=True)

    def carregar(self, df: pd.DataFrame) -> int:
        for c in ["co_entidade", "cod_ibge", "qtd_alunos_inse"]:
            df[c] = pd.to_numeric(df[c], errors="coerce").astype("Int64")
        for c in ["inse_valor"] + [f"pc_nivel_{n}" for n in range(1, 9)]:
            df[c] = pd.to_numeric(df[c], errors="coerce")
        df["data_coleta"] = self.data_coleta
        df.to_sql(TABELA, self.engine, schema="raw", if_exists="replace", index=False)
        return len(df)
