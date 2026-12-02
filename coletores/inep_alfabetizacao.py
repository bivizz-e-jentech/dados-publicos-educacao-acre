"""Inep - Indicador Crianca Alfabetizada (Compromisso Nacional Crianca Alfabetizada, CNCA),
municipios do Acre e o estado.

Fonte: pagina de resultados da Avaliacao da Alfabetizacao, uma por ano:
  https://www.gov.br/inep/pt-br/areas-de-atuacao/avaliacao-e-exames-educacionais/
  avaliacao-da-alfabetizacao/resultados/<ano>
Cada ano tem:
  - microdados (zip): TS_MUNICIPIO e TS_ESTADO com % de alunos alfabetizados no 2o ano do EF,
    proficiencia media em Lingua Portuguesa (escala Saeb) e % de alunos em cada nivel (0 a 8),
    por rede (ID_TIPO_REDE);
  - planilha de resultados e metas por municipio (meta de cada ano ate 2030 e nivel).
O resultado vem das avaliacoes estaduais equalizadas com o Saeb. O Acre nao participou em 2023
(sem linhas do AC nos arquivos desse ano). Os microdados de aluno identificam a escola so por
um codigo anonimo (ID_ESCOLA): nao ha resultado por escola ligavel ao codigo Inep.
"""
from __future__ import annotations

import io
import re
import zipfile
from datetime import date

import pandas as pd

from .inep import InepBase

PAGINA = ("https://www.gov.br/inep/pt-br/areas-de-atuacao/avaliacao-e-exames-educacionais/"
          "avaliacao-da-alfabetizacao/resultados/{ano}")
ANO_INICIAL = 2023
TABELA = "inep_alfabetizacao"
TABELA_METAS = "inep_alfabetizacao_metas"


class ColetorInepAlfabetizacao(InepBase):
    nome = "inep_alfabetizacao"

    def verificar(self) -> str | None:
        self._arquivos = {}
        for ano in range(ANO_INICIAL, date.today().year + 1):
            try:
                html = self.get(PAGINA.format(ano=ano)).text
            except Exception:  # noqa: BLE001 - pagina do ano ainda nao publicada
                continue
            links = set(re.findall(r'https?://download\.inep\.gov\.br/[^"\'<> ]+\.(?:zip|xlsx)', html))
            micro = sorted(u for u in links if u.lower().endswith(".zip") and "microdados" in u.lower())
            metas = sorted(u for u in links if re.search(r"resultados_e_metas_municipios", u, re.I))
            if micro:
                self._arquivos[ano] = (micro[-1], metas[-1] if metas else None)
        if not self._arquivos:
            raise ValueError("nenhum arquivo da Avaliacao da Alfabetizacao encontrado")
        print(f"{self.nome}: anos {sorted(self._arquivos)}", flush=True)
        return "|".join(f"{a}={self.assinatura_remota(m)};{self.assinatura_remota(t) if t else ''}"
                        for a, (m, t) in sorted(self._arquivos.items()))

    def _microdados(self, ano: int, url: str) -> pd.DataFrame:
        destino = self.pasta_raw / url.rsplit("/", 1)[-1]
        self.baixar_arquivo(url, destino)
        z = zipfile.ZipFile(destino)
        partes = []
        for nivel, arquivo in (("municipio", "TS_MUNICIPIO"), ("estado", "TS_ESTADO")):
            membro = next(n for n in z.namelist()
                          if arquivo in n.upper() and n.lower().endswith(".csv"))
            df = pd.read_csv(z.open(membro), sep=";", dtype=str, encoding="latin-1")
            df = df[df["CO_UF"].str.strip() == "12"].copy()
            df.columns = [c.strip().lower() for c in df.columns]
            df.insert(0, "nivel", nivel)
            partes.append(df)
        out = pd.concat(partes, ignore_index=True)
        out = out.apply(lambda s: s.str.strip() if s.dtype == object else s)
        out["ano_arquivo"] = ano
        out["arquivo"] = url.rsplit("/", 1)[-1]
        return out

    def _metas(self, ano: int, url: str) -> pd.DataFrame:
        bruto = self.get(url, timeout=300).content
        (self.pasta_raw / url.rsplit("/", 1)[-1]).write_bytes(bruto)
        planilha = pd.read_excel(io.BytesIO(bruto), sheet_name=0, header=None, dtype=str)
        # 1a linha: rotulos; 2a linha: nomes das variaveis (ANO, CO_UF, SG_UF...)
        i = next(i for i, lin in planilha.iterrows() if "CO_MUNICIPIO" in set(lin.dropna().str.strip()))
        df = planilha.iloc[i + 1:].copy()
        df.columns = [str(c).strip().lower() for c in planilha.iloc[i]]
        df = df[df["sg_uf"].str.strip() == "AC"].copy()
        df["ano_arquivo"] = ano
        df["arquivo"] = url.rsplit("/", 1)[-1]
        return df

    def baixar(self) -> tuple[pd.DataFrame, pd.DataFrame]:
        res, metas = [], []
        for ano, (micro, meta) in sorted(self._arquivos.items()):
            res.append(self._microdados(ano, micro))
            if meta:
                metas.append(self._metas(ano, meta))
            print(f"{self.nome}: {ano} -> {len(res[-1])} linhas de resultado, "
                  f"{len(metas[-1]) if meta else 0} de metas do Acre", flush=True)
        return (pd.concat(res, ignore_index=True),
                pd.concat(metas, ignore_index=True) if metas else pd.DataFrame())

    def carregar(self, dados) -> int:
        res, metas = dados
        res["data_coleta"] = self.data_coleta
        res.to_sql(TABELA, self.engine, schema="raw", if_exists="replace", index=False)
        if not metas.empty:
            metas["data_coleta"] = self.data_coleta
            metas.to_sql(TABELA_METAS, self.engine, schema="raw", if_exists="replace", index=False)
        return len(res)

    def validar(self, linhas: int) -> None:
        if linhas < 20:
            raise ValueError(f"poucas linhas do Acre na Avaliacao da Alfabetizacao: {linhas}")
