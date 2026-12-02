"""IBGE - municipios do Acre (UF 12). Primeiro coletor: valida o padrao."""
from __future__ import annotations

import json

import pandas as pd

from .base import Coletor

URL = "https://servicodados.ibge.gov.br/api/v1/localidades/estados/12/municipios"


class ColetorIBGEMunicipios(Coletor):
    nome = "ibge_municipios"

    def verificar(self) -> str | None:
        # A resposta e pequena: baixa logo e usa o hash como assinatura.
        self._conteudo = self.get(URL).content
        return self.hash_bytes(self._conteudo)

    def baixar(self) -> list[dict]:
        self.salvar_raw("municipios.json", self._conteudo)
        return json.loads(self._conteudo)

    def carregar(self, dados: list[dict]) -> int:
        def nome(d, *chaves):
            for k in chaves:
                d = (d or {}).get(k)
            return d

        df = pd.DataFrame([{
            "cod_ibge": m["id"],
            "nome": m["nome"],
            "microrregiao": nome(m, "microrregiao", "nome"),
            "mesorregiao": nome(m, "microrregiao", "mesorregiao", "nome"),
            "regiao_imediata": nome(m, "regiao-imediata", "nome"),
            "regiao_intermediaria": nome(m, "regiao-imediata", "regiao-intermediaria", "nome"),
        } for m in dados])
        df["fonte"] = "IBGE API localidades"
        df["data_coleta"] = self.data_coleta

        df.to_sql("ibge_municipios", self.engine, schema="raw",
                  if_exists="replace", index=False)
        return len(df)

    def validar(self, linhas: int) -> None:
        if linhas != 22:
            raise ValueError(f"esperados 22 municipios do Acre, vieram {linhas}")
