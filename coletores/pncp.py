"""PNCP - contratacoes (compras) publicadas por unidades de educacao no Acre.

Fonte: API de consulta do Portal Nacional de Contratacoes Publicas
  https://pncp.gov.br/api/consulta/v1/contratacoes/publicacao   (uf=AC, por modalidade)
  https://pncp.gov.br/api/consulta/v1/contratacoes/atualizacao  (idem, por data de atualizacao)
O PNCP e obrigatorio a partir da Lei 14.133/2021: dados de 2021 em diante.
Filtro (coluna "criterio"): unidade de educacao ("EDUC" no orgao/unidade: SEE,
secretarias/fundos municipais, IEPTEC, IFAC; sem socioeducativo nem conselho de educacao
fisica) OU objeto de educacao (escola, creche, merenda, transporte escolar, material
didatico...), que pega as compras de prefeituras publicadas como "Prefeitura Municipal".

A API tem limite de requisicoes baixo (429 depois de ~15 seguidas): pausa entre
consultas e nova tentativa automatica.

Incremental:
  - cada ano e varrido por inteiro UMA vez (rota /publicacao) e fica registrado em
    controle.pncp_ano_varrido, mesmo sem nenhuma compra de educacao (ex.: 2021);
  - nas execucoes seguintes so vem o que foi publicado OU alterado desde a ultima execucao
    ok (rota /atualizacao, por dataAtualizacaoGlobal), com 7 dias de folga. Cada compra e
    substituida pelo numeroControlePNCP (pega homologacao, mudanca de situacao e valores).
"""
from __future__ import annotations

import os
import re
import time
import unicodedata
from datetime import date, timedelta

import httpx
import pandas as pd
from sqlalchemy import inspect, text
from sqlalchemy.dialects.postgresql import JSONB

from .base import Coletor

API = "https://pncp.gov.br/api/consulta/v1/contratacoes"
ANO_INICIAL = max(2021, int(os.getenv("PNCP_ANO_INICIAL", "2021")))
MODALIDADES = range(1, 14)      # 1 leilao eletronico ... 6 pregao eletronico ... 13
PAUSA = 2.0
FOLGA_DIAS = 7
TABELA = "pncp_contratacoes_educacao"


def _sem_acento(t: str) -> str:
    t = unicodedata.normalize("NFKD", t or "")
    return "".join(ch for ch in t if not unicodedata.combining(ch)).upper()


# unidade de educacao (exclui sistema socioeducativo e conselho de educacao fisica)
RE_UNIDADE = re.compile(r"EDUC")
RE_UNIDADE_FORA = re.compile(r"SOCIO-? ?EDUC|EDUCACAO FISICA|CONSELHO REG")
# objeto de educacao (pega compras de prefeituras publicadas como "Prefeitura Municipal")
RE_OBJETO = re.compile(r"ESCOLA|ESCOLAR|CRECHE|ALUNOS?\b|EDUCACAO (INFANTIL|BASICA)|ENSINO "
                       r"(FUNDAMENTAL|MEDIO)|MERENDA|MATERIAL DIDATICO|PNAE|PDDE|FUNDEB")


def criterio_educacao(c: dict) -> str | None:
    """'unidade' se a compra e de uma unidade de educacao; 'objeto' se o objeto e de
    educacao; None se nao for de educacao."""
    nome = _sem_acento((c.get("orgaoEntidade") or {}).get("razaoSocial", "") + " / " +
                       (c.get("unidadeOrgao") or {}).get("nomeUnidade", ""))
    if RE_UNIDADE.search(nome) and not RE_UNIDADE_FORA.search(nome):
        return "unidade"
    if RE_OBJETO.search(_sem_acento(c.get("objetoCompra") or "")) and not RE_UNIDADE_FORA.search(nome):
        return "objeto"
    return None


class ColetorPNCPEducacao(Coletor):
    nome = "pncp_contratacoes_educacao"

    def verificar(self) -> str | None:
        hoje = date.today()
        with self.engine.begin() as c:
            c.execute(text("CREATE TABLE IF NOT EXISTS controle.pncp_ano_varrido "
                           "(ano int PRIMARY KEY, varrido_em timestamp DEFAULT now())"))
            tem_raw = inspect(c).has_table(TABELA, schema="raw")
            vazio = not c.execute(text("SELECT EXISTS (SELECT 1 FROM controle.pncp_ano_varrido)")).scalar()
            if vazio and tem_raw:
                # migracao: a carga antiga ja tinha varrido todos os anos ate o atual
                c.execute(text("INSERT INTO controle.pncp_ano_varrido (ano) "
                               "SELECT generate_series(CAST(:a AS int), CAST(:b AS int)) "
                               "ON CONFLICT DO NOTHING"),
                          {"a": ANO_INICIAL, "b": hoje.year})
            varridos = {r[0] for r in c.execute(text("SELECT ano FROM controle.pncp_ano_varrido"))}
            ultima_ok = c.execute(text(
                "SELECT max(inicio)::date FROM controle.execucao "
                "WHERE coletor = :n AND status = 'ok'"), {"n": self.nome}).scalar()
        self._anos = [a for a in range(ANO_INICIAL, hoje.year + 1) if a not in varridos]
        self._janela = None
        if varridos:
            inicio = (ultima_ok - timedelta(days=FOLGA_DIAS)) if ultima_ok else hoje - timedelta(days=30)
            self._janela = (max(inicio, date(ANO_INICIAL, 1, 1)), hoje)
        janela = (f"; atualizacoes de {self._janela[0]:%d/%m/%Y} a {self._janela[1]:%d/%m/%Y}"
                  if self._janela else "")
        print(f"{self.nome}: anos a varrer {self._anos or 'nenhum'}{janela}", flush=True)
        return None

    def consultar(self, rota: str, inicio: date, fim: date, modalidade: int) -> list[dict]:
        """rota = 'publicacao' (por data de publicacao) ou 'atualizacao' (por data de
        atualizacao global). Percorre todas as paginas."""
        itens, pagina = [], 1
        while True:
            try:
                r = self.get(f"{API}/{rota}", params={"dataInicial": f"{inicio:%Y%m%d}",
                                                      "dataFinal": f"{fim:%Y%m%d}",
                                                      "codigoModalidadeContratacao": modalidade,
                                                      "uf": "AC", "pagina": pagina,
                                                      "tamanhoPagina": 50})
            except httpx.HTTPStatusError as exc:
                # 4xx (exceto 429, que ja e repetido pelo get): modalidade sem consulta
                if 400 <= exc.response.status_code < 500:
                    return itens
                raise
            finally:
                time.sleep(PAUSA)
            if r.status_code == 204 or not r.content:
                return itens
            js = r.json()
            itens += js.get("data") or []
            if pagina >= (js.get("totalPaginas") or 1):
                return itens
            pagina += 1

    def baixar(self):
        for ano in self._anos:
            fim = min(date(ano, 12, 31), date.today())
            todos = [c for mod in MODALIDADES
                     for c in self.consultar("publicacao", date(ano, 1, 1), fim, mod)]
            edu = [dict(c, _criterio=crit) for c in todos if (crit := criterio_educacao(c))]
            print(f"{self.nome}: {ano} -> {len(todos)} contratacoes no AC, {len(edu)} de educacao",
                  flush=True)
            yield "ano", ano, edu
        if self._janela:
            todos = [c for mod in MODALIDADES
                     for c in self.consultar("atualizacao", *self._janela, mod)]
            edu = [dict(c, _criterio=crit) for c in todos if (crit := criterio_educacao(c))]
            print(f"{self.nome}: atualizacoes -> {len(todos)} contratacoes do AC novas/alteradas, "
                  f"{len(edu)} de educacao", flush=True)
            yield "atualizacao", None, edu

    def carregar(self, dados) -> int:
        total = 0
        for modo, ano, itens in dados:
            df = pd.DataFrame([{
                "numero_controle_pncp": c.get("numeroControlePNCP"),
                "criterio": c.get("_criterio"),
                "ano_consulta": ano or int((c.get("dataPublicacaoPncp") or "0")[:4]) or None,
                "ano_compra": c.get("anoCompra"),
                "orgao_cnpj": (c.get("orgaoEntidade") or {}).get("cnpj"),
                "orgao_nome": (c.get("orgaoEntidade") or {}).get("razaoSocial"),
                "orgao_esfera": (c.get("orgaoEntidade") or {}).get("esferaId"),
                "unidade_codigo": (c.get("unidadeOrgao") or {}).get("codigoUnidade"),
                "unidade_nome": (c.get("unidadeOrgao") or {}).get("nomeUnidade"),
                "municipio": (c.get("unidadeOrgao") or {}).get("municipioNome"),
                "cod_ibge": (c.get("unidadeOrgao") or {}).get("codigoIbge"),
                "modalidade": c.get("modalidadeNome"),
                "situacao": c.get("situacaoCompraNome"),
                "objeto": c.get("objetoCompra"),
                "processo": c.get("processo"),
                "srp": c.get("srp"),
                "valor_estimado": c.get("valorTotalEstimado"),
                "valor_homologado": c.get("valorTotalHomologado"),
                "data_publicacao": c.get("dataPublicacaoPncp"),
                "data_abertura_proposta": c.get("dataAberturaProposta"),
                "link_sistema_origem": c.get("linkSistemaOrigem"),
                "dados": c,
            } for c in itens])
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as cx:
                if inspect(cx).has_table(TABELA, schema="raw"):
                    if modo == "ano":
                        cx.execute(text(f"DELETE FROM raw.{TABELA} WHERE ano_consulta = :a"), {"a": ano})
                    elif not df.empty:
                        cx.execute(text(f"DELETE FROM raw.{TABELA} WHERE numero_controle_pncp = ANY(:ids)"),
                                   {"ids": df["numero_controle_pncp"].dropna().tolist()})
                if modo == "ano":
                    cx.execute(text("INSERT INTO controle.pncp_ano_varrido (ano) VALUES (:a) "
                                    "ON CONFLICT (ano) DO UPDATE SET varrido_em = now()"), {"a": ano})
                if not df.empty:
                    df.to_sql(TABELA, cx, schema="raw", if_exists="append",
                              index=False, dtype={"dados": JSONB})
            total += len(df)
        return total

    def validar(self, linhas: int) -> None:
        with self.engine.connect() as c:
            if not c.execute(text(f"SELECT EXISTS (SELECT 1 FROM raw.{TABELA})")).scalar():
                raise ValueError("nenhuma contratacao de educacao do Acre no PNCP")
