"""Tesouro SICONFI - RREO Anexo 2 (despesa por funcao/subfuncao), funcao Educacao,
do estado do Acre e dos 22 municipios.

Fonte: API do datalake do Tesouro (apidatalake.tesouro.gov.br/ords/siconfi/tt/rreo).
A API so tem RREO a partir de 2015. O Anexo 8 (MDE) NAO esta na API: e gerado pelo SIOPE.

Por ano guarda o ultimo bimestre publicado (6 = fechamento do ano). A API nao informa data
de atualizacao; o incremental e por ente x ano:
  - ano nunca carregado: procura o ultimo bimestre publicado (6, 5, ... 1); se for um ano
    antigo que o ente nunca publicou, so tenta de novo aos domingos;
  - ano ja fechado (bimestre 6) e anos anteriores ao anterior: nao pede de novo;
  - ano aberto: so pergunta se saiu o bimestre seguinte ao guardado (1 pedido por ente);
  - aos domingos, refaz o ano atual e o anterior inteiros (retificacoes do ente).
Se nada mudou em nenhum ente, a execucao termina como sem_mudanca.
"""
from __future__ import annotations

import os
import time
from datetime import date

import pandas as pd
from sqlalchemy import inspect, text

from .base import Coletor

API = "https://apidatalake.tesouro.gov.br/ords/siconfi/tt/rreo"
ANO_INICIAL = max(2015, int(os.getenv("SICONFI_ANO_INICIAL", "2015")))
UF_ACRE = 12
# Subfuncoes 361-368 + "Demais subfuncoes" da funcao 12 (Educacao) no Anexo 2
CONTAS_EDUCACAO = {
    "Educação", "Ensino Fundamental", "Ensino Médio", "Ensino Profissional", "Ensino Superior",
    "Educação Infantil", "Educação de Jovens e Adultos", "Educação Especial", "Educação Básica",
    "FU12 - Demais Subfunções",
}


class ColetorSiconfiEducacao(Coletor):
    nome = "siconfi_rreo_educacao"

    def verificar(self) -> str | None:
        return None  # a API nao informa data de atualizacao

    def entes(self) -> list[int]:
        with self.engine.connect() as c:
            municipios = [r[0] for r in c.execute(text(
                "SELECT cod_ibge FROM raw.ibge_municipios ORDER BY cod_ibge"))]
        return [UF_ACRE, *municipios]


    def consultar(self, ente: int, ano: int, periodo: int) -> list[dict]:
        itens, offset = [], 0
        while True:
            r = self.get(API, params={"an_exercicio": ano, "nr_periodo": periodo,
                                      "co_tipo_demonstrativo": "RREO", "no_anexo": "RREO-Anexo 02",
                                      "id_ente": ente, "offset": offset}).json()
            itens += r.get("items", [])
            time.sleep(0.3)
            if not r.get("hasMore"):
                return itens
            offset += len(r.get("items", []))

    def baixar(self) -> list[tuple]:
        carregados: dict[tuple[int, int], int] = {}
        if inspect(self.engine).has_table("siconfi_rreo_educacao", schema="raw"):
            with self.engine.connect() as c:
                carregados = {(e, a): p for e, a, p in c.execute(text(
                    "SELECT cod_ibge, exercicio, max(periodo) FROM raw.siconfi_rreo_educacao "
                    "GROUP BY 1, 2"))}
        atual = date.today().year
        revisao = date.today().weekday() == 6          # domingo: refaz os anos abertos
        saida, pedidos = [], 0
        for ente in self.entes():
            for ano in range(ANO_INICIAL, atual + 1):
                guardado = carregados.get((ente, ano))
                if guardado is None:
                    if ano < atual - 1 and not revisao:
                        continue        # ano antigo que o ente nunca publicou: so tenta aos domingos
                    periodos = range(6, 0, -1)                      # procura o ultimo publicado
                elif ano < atual - 1 or (guardado >= 6 and not revisao):
                    continue                                        # fechado
                elif revisao:
                    periodos = range(6, 0, -1)
                else:
                    periodos = [guardado + 1]                       # so o bimestre seguinte
                itens, periodo = [], None
                for p in periodos:
                    pedidos += 1
                    itens = self.consultar(ente, ano, p)
                    if itens:
                        periodo = p
                        break
                if not itens:
                    continue                                        # nada novo para o ente/ano
                edu = [i for i in itens if (i.get("conta") or "").strip() in CONTAS_EDUCACAO]
                saida.append((ente, ano, periodo, edu))
        print(f"siconfi: {pedidos} consultas; {len(saida)} ente x ano com bimestre novo"
              f"{' (revisao de domingo)' if revisao else ''}", flush=True)
        self.nada_mudou = not saida
        return saida

    def carregar(self, dados) -> int:
        total = 0
        for ente, ano, periodo, itens in dados:
            df = pd.DataFrame([{
                "exercicio": int(i["exercicio"]),
                "periodo": int(i["periodo"]),
                "cod_ibge": int(i["cod_ibge"]),
                "instituicao": i.get("instituicao"),
                "populacao": i.get("populacao"),
                "rotulo": i.get("rotulo"),
                "conta": (i.get("conta") or "").strip(),
                "coluna": i.get("coluna"),
                "valor": i.get("valor"),
            } for i in itens])
            if df.empty:   # bimestre sem contas de educacao: mantem o que ja estava guardado
                print(f"siconfi: ente {ente} {ano} bimestre {periodo}: sem contas de educacao", flush=True)
                continue
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                if inspect(c).has_table("siconfi_rreo_educacao", schema="raw"):
                    c.execute(text("DELETE FROM raw.siconfi_rreo_educacao "
                                   "WHERE cod_ibge = :e AND exercicio = :a"), {"e": ente, "a": ano})
                df.to_sql("siconfi_rreo_educacao", c, schema="raw", if_exists="append", index=False)
            total += len(df)
        return total

    def validar(self, linhas: int) -> None:
        pass   # bimestre novo sem contas de educacao nao e erro: o guardado foi mantido
