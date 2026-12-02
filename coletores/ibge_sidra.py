"""IBGE SIDRA - contexto demografico e economico do Acre e municipios.

Tabelas (API https://apisidra.ibge.gov.br):
  6579  Populacao residente estimada, 2001 em diante (anual)
  1378  Censo 2010: populacao residente por idade (idade simples e grupos)
  9514  Censo 2022: populacao residente por idade (idade simples e grupos)
  5938  PIB a precos correntes, 2002 em diante (anual)
Niveis: estado do Acre (N3 = 12) e seus 22 municipios (N6).
A populacao por idade serve para taxas de atendimento escolar (matriculas / populacao
na faixa etaria): o SQL analitico monta as faixas 0-3, 4-5, 6-10, 11-14, 15-17, 18-24.
"""
from __future__ import annotations

import json

import pandas as pd

from .base import Coletor

API = "https://apisidra.ibge.gov.br/values"
TERRITORIO = "n3/12/n6/in%20n3%2012"          # estado + municipios do Acre
CONSULTAS = {
    # nome: (tabela, variavel, periodos, classificacoes)
    "populacao_estimada": ("6579", "9324", "all", ""),
    "populacao_idade_2010": ("1378", "93", "all", "/c1/0/c2/0/c287/all/c455/0"),
    "populacao_idade_2022": ("9514", "93", "all", "/c2/6794/c287/all/c286/113635"),
    "pib": ("5938", "37", "all", ""),
}


class ColetorIBGESidra(Coletor):
    nome = "ibge_sidra"

    def verificar(self) -> str | None:
        # O SIDRA nao informa data de atualizacao; as respostas sao pequenas: baixa e
        # usa o hash como assinatura (sem mudanca -> nao regrava)
        self._respostas = {}
        for nome, (tab, var, per, cls) in CONSULTAS.items():
            url = f"{API}/t/{tab}/{TERRITORIO}/v/{var}/p/{per}{cls}"
            self._respostas[nome] = self.get(url, timeout=180).content
        return self.hash_bytes(b"".join(self._respostas[n] for n in sorted(self._respostas)))

    def baixar(self) -> dict[str, tuple[dict, list[dict]]]:
        dados = {}
        for nome, conteudo in self._respostas.items():
            self.salvar_raw(f"{nome}.json", conteudo)
            linhas = json.loads(conteudo)
            dados[nome] = (linhas[0], linhas[1:])   # 1a linha: cabecalho (nome de cada dimensao)
        return dados

    def carregar(self, dados: dict[str, tuple[dict, list[dict]]]) -> int:
        registros = []
        for consulta, (cab, linhas) in dados.items():
            # coluna da classificacao "Idade" pelo cabecalho (D4N, D5N... variam por tabela)
            col_idade = next((k for k, v in cab.items() if v == "Idade" and k.endswith("N")), None)
            for r in linhas:
                idade = r.get(col_idade) if col_idade else None
                valor = r.get("V")
                registros.append({
                    "consulta": consulta,
                    "cod_ibge": int(r["D1C"]),
                    "nivel": r.get("NN"),
                    "territorio": r.get("D1N"),
                    "periodo": int(r["D3C"]),
                    "idade": idade,
                    "unidade": r.get("MN"),
                    "valor": float(valor) if valor not in (None, "", "-", "...", "X") else None,
                })
        df = pd.DataFrame(registros)
        df["data_coleta"] = self.data_coleta
        df.to_sql("ibge_sidra", self.engine, schema="raw", if_exists="replace", index=False)
        return len(df)
