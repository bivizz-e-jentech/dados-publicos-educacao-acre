"""MEC - Estrategia Nacional de Escolas Conectadas: Indicador Escolas Conectadas (Inec) por
escola, escolas do Acre.

Fonte: painel de monitoramento do MEC, que publica a base detalhada por escola (xlsx, aba
"Microdados", ~138 mil escolas publicas) e o dicionario de dados:
  https://www.gov.br/mec/pt-br/escolas-conectadas/painel-de-monitoramento
Atualizacao mensal. Para cada escola: nivel Inec (0 a 5; 4 e 5 = conectada adequadamente),
situacao da energia, da velocidade da internet (medidor do NIC.br + relatorios) e do Wi-Fi,
tecnologia de conexao (terrestre/satelite), equipamentos, e o andamento das politicas de
conectividade federais (Aprender Conectado, FUST...), estadual (Lei 14.172) e da escola (PIEC).
Metodologia: Nota Tecnica no 182/2025/DAGE/SEB/SE (publicada na mesma pagina).

O gov.br recusa HEAD (403) e limita rajadas (429): a assinatura e o hash do arquivo baixado.
Como a base e substituida a cada mes, o historico (historico.versao) guarda a evolucao.
"""
from __future__ import annotations

import io
import re
import time

import pandas as pd

from .base import Coletor

PAGINA = "https://www.gov.br/mec/pt-br/escolas-conectadas/painel-de-monitoramento"
TABELA = "mec_escolas_conectadas"


class ColetorMECEscolasConectadas(Coletor):
    nome = "mec_escolas_conectadas"

    def verificar(self) -> str | None:
        html = self.get(PAGINA).text
        links = re.findall(r'href="(https://www\.gov\.br/mec/[^"]+\.xlsx)"', html)
        self._base = next((u for u in links if re.search(r"base", u, re.I)), None)
        self._dic = next((u for u in links if re.search(r"dicion", u, re.I)), None)
        if not self._base:
            raise ValueError("link da base de dados nao encontrado na pagina do painel")
        time.sleep(5)                          # o gov.br limita rajadas de pedidos
        self._bruto = self.get(self._base, timeout=900).content
        return self.hash_bytes(self._bruto)

    def baixar(self) -> pd.DataFrame:
        self.salvar_raw(self._base.rsplit("/", 1)[-1], self._bruto)
        if self._dic:
            time.sleep(5)
            self.salvar_raw(self._dic.rsplit("/", 1)[-1], self.get(self._dic, timeout=300).content)
        abas = pd.read_excel(io.BytesIO(self._bruto), sheet_name=None, dtype=str)
        df = abas.get("Microdados", next(iter(abas.values())))
        df.columns = [str(c).strip().lower() for c in df.columns]
        df = df[df["sg_uf"].str.strip() == "AC"].copy()
        df = df.apply(lambda s: s.str.strip() if s.dtype == object else s)
        df["arquivo"] = self._base.rsplit("/", 1)[-1]
        print(f"{self.nome}: {len(df)} escolas do Acre", flush=True)
        return df

    def carregar(self, df: pd.DataFrame) -> int:
        df["data_coleta"] = self.data_coleta
        df.to_sql(TABELA, self.engine, schema="raw", if_exists="replace", index=False)
        return len(df)

    def validar(self, linhas: int) -> None:
        if linhas < 1000:
            raise ValueError(f"poucas escolas do Acre na base do Escolas Conectadas: {linhas}")
