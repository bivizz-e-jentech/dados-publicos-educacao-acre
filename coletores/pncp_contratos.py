"""PNCP - contratos das unidades de educacao do Acre (SEE, IEPTEC, IFAC, SEME Rio Branco...).

Fonte: API de consulta do Portal Nacional de Contratacoes Publicas
  https://pncp.gov.br/api/consulta/v1/contratos              (por data de publicacao)
  https://pncp.gov.br/api/consulta/v1/contratos/atualizacao  (por data de atualizacao)
filtradas por orgao (cnpjOrgao) e unidade (codigoUnidadeAdministrativa).

Quais unidades: as unidades de educacao que ja publicaram compras no PNCP (criterio 'unidade'
em raw.pncp_contratacoes_educacao, coletores/pncp.py). A lista e lida a cada execucao: uma
unidade nova entra sozinha. Contratos de compras de educacao de prefeituras publicadas como
"Prefeitura Municipal" (criterio 'objeto') nao entram: exigiriam varrer todos os contratos de
cada prefeitura.

A API e lenta (30 a 70 s por pagina) e uma janela de um ano estoura o tempo (504), mesmo por
unidade: as consultas sao mensais, com pagina de 100. Se um mes ainda der 504, a janela e
dividida ao meio.

Dado pessoal: quando o fornecedor e pessoa fisica, o CPF e gravado mascarado
(***.456.789-**, padrao do Portal da Transparencia), na coluna e no JSON.

Incremental:
  - cada (orgao, unidade, ano) e varrido por inteiro UMA vez e fica em
    controle.pncp_contrato_varrido; o ano corrente e o anterior sao varridos de novo aos domingos;
  - nas demais execucoes so vem o que foi publicado ou alterado desde a ultima execucao ok
    (rota /atualizacao, folga de 7 dias). Cada contrato e substituido pelo numeroControlePNCP.
"""
from __future__ import annotations

import os
import re
import time
from datetime import date, timedelta

import httpx
import pandas as pd
from sqlalchemy import inspect, text
from sqlalchemy.dialects.postgresql import JSONB

from .base import Coletor

API = "https://pncp.gov.br/api/consulta/v1/contratos"
ANO_INICIAL = max(2021, int(os.getenv("PNCP_ANO_INICIAL", "2021")))
TAMANHO = 100
PAUSA = 2.0
FOLGA_DIAS = 7
TABELA = "pncp_contratos_educacao"
CNPJ_ESTADO = "63606479000124"
NUMERICOS = ["valor_inicial", "valor_global", "valor_acumulado", "valor_parcela"]
INTEIROS = ["ano_consulta", "ano_contrato", "sequencial_contrato", "numero_parcelas", "numero_retificacao"]


def mascara_cpf(doc: str | None) -> str | None:
    d = re.sub(r"\D", "", doc or "")
    if len(d) != 11:
        return doc
    return f"***.{d[3:6]}.{d[6:9]}-**"


def _meses(ano: int):
    hoje = date.today()
    for m in range(1, 13):
        ini = date(ano, m, 1)
        if ini > hoje:
            return
        fim = (date(ano + (m == 12), m % 12 + 1, 1) - timedelta(days=1))
        yield ini, min(fim, hoje)


class ColetorPNCPContratos(Coletor):
    nome = "pncp_contratos_educacao"

    def __init__(self) -> None:
        super().__init__()
        self.http.timeout = httpx.Timeout(180, connect=30)

    def verificar(self) -> str | None:
        hoje = date.today()
        with self.engine.begin() as c:
            c.execute(text("CREATE TABLE IF NOT EXISTS controle.pncp_contrato_varrido "
                           "(orgao_cnpj text, unidade_codigo text, ano int, varrido_em timestamp DEFAULT now(), "
                           "PRIMARY KEY (orgao_cnpj, unidade_codigo, ano))"))
            self._unidades = c.execute(text(
                "SELECT orgao_cnpj, unidade_codigo, min(unidade_nome) FROM raw.pncp_contratacoes_educacao "
                "WHERE criterio = 'unidade' AND orgao_cnpj IS NOT NULL AND unidade_codigo IS NOT NULL "
                "GROUP BY 1, 2 ORDER BY (orgao_cnpj = :estado AND min(unidade_nome) ILIKE 'SECRETARIA%') DESC, "
                "(orgao_cnpj = :estado) DESC, count(*) DESC, 1, 2"),
                {"estado": CNPJ_ESTADO}).all()   # Estado do Acre (SEE) primeiro
            if hoje.weekday() == 6:   # domingo: revarre o ano corrente e o anterior
                c.execute(text("DELETE FROM controle.pncp_contrato_varrido WHERE ano >= :a"),
                          {"a": hoje.year - 1})
            varridos = {(r[0], r[1], r[2]) for r in c.execute(text(
                "SELECT orgao_cnpj, unidade_codigo, ano FROM controle.pncp_contrato_varrido"))}
            ultima_ok = c.execute(text(
                "SELECT max(inicio)::date FROM controle.execucao WHERE coletor = :n AND status = 'ok'"),
                {"n": self.nome}).scalar()
        self._pendentes = [(cnpj, uni, nome, ano) for cnpj, uni, nome in self._unidades
                           for ano in range(ANO_INICIAL, hoje.year + 1) if (cnpj, uni, ano) not in varridos]
        inicio = (ultima_ok - timedelta(days=FOLGA_DIAS)) if ultima_ok else hoje - timedelta(days=30)
        self._janela = (max(inicio, date(ANO_INICIAL, 1, 1)), hoje)
        print(f"{self.nome}: {len(self._unidades)} unidades; {len(self._pendentes)} (unidade, ano) a varrer; "
              f"atualizacoes de {self._janela[0]:%d/%m/%Y} a {self._janela[1]:%d/%m/%Y}", flush=True)
        return None

    def _pagina(self, rota: str, params: dict) -> httpx.Response:
        """Ate 3 tentativas em erro temporario (429, 5xx, rede); 504 persistente sobe."""
        for tentativa in range(3):
            try:
                r = self.http.get(rota, params=params)
                time.sleep(PAUSA)
                if r.status_code == 429 or r.status_code >= 500:
                    raise httpx.HTTPStatusError(str(r.status_code), request=r.request, response=r)
                return r
            except (httpx.HTTPStatusError, httpx.TransportError):
                if tentativa == 2:
                    raise
                time.sleep(15 * (tentativa + 1))
        raise RuntimeError("inalcancavel")

    def consultar(self, rota: str, cnpj: str, unidade: str, inicio: date, fim: date) -> list[dict]:
        itens, pagina = [], 1
        while True:
            params = {"dataInicial": f"{inicio:%Y%m%d}", "dataFinal": f"{fim:%Y%m%d}", "cnpjOrgao": cnpj,
                      "codigoUnidadeAdministrativa": unidade, "pagina": pagina, "tamanhoPagina": TAMANHO}
            try:
                r = self._pagina(rota, params)
            except (httpx.HTTPStatusError, httpx.TransportError):
                if pagina == 1 and (fim - inicio).days >= 4:   # janela grande demais: divide ao meio
                    meio = inicio + (fim - inicio) // 2
                    return (self.consultar(rota, cnpj, unidade, inicio, meio)
                            + self.consultar(rota, cnpj, unidade, meio + timedelta(days=1), fim))
                raise
            if r.status_code == 204 or not r.content:
                return itens
            if 400 <= r.status_code < 500:
                raise httpx.HTTPStatusError(f"{r.status_code}: {r.text[:200]}", request=r.request, response=r)
            js = r.json()
            itens += js.get("data") or []
            if pagina >= (js.get("totalPaginas") or 1):
                return itens
            pagina += 1

    def baixar(self):
        for cnpj, uni, nome, ano in self._pendentes:
            itens = [c for ini, fim in _meses(ano) for c in self.consultar(API, cnpj, uni, ini, fim)]
            print(f"{self.nome}: {nome} ({cnpj}/{uni}) {ano} -> {len(itens)} contratos", flush=True)
            yield "ano", (cnpj, uni, ano), itens
        atual = []
        for cnpj, uni, nome in self._unidades:
            atual += self.consultar(f"{API}/atualizacao", cnpj, uni, *self._janela)
        print(f"{self.nome}: atualizacoes -> {len(atual)} contratos publicados ou alterados", flush=True)
        yield "atualizacao", None, atual

    @staticmethod
    def _linha(c: dict, consulta: tuple | None) -> dict:
        if (c.get("tipoPessoa") or "").upper() == "PF":
            c = dict(c, niFornecedor=mascara_cpf(c.get("niFornecedor")))
        org, uni = c.get("orgaoEntidade") or {}, c.get("unidadeOrgao") or {}
        nome = lambda x: (x or {}).get("nome") if isinstance(x, dict) else x  # noqa: E731
        return {
            "numero_controle_pncp": c.get("numeroControlePNCP"),
            "numero_controle_pncp_compra": c.get("numeroControlePncpCompra"),
            "numero_controle_pncp_ata": c.get("numeroControlePncpAta"),
            "ano_consulta": consulta[2] if consulta else int((c.get("dataPublicacaoPncp") or "0")[:4]) or None,
            "orgao_cnpj": org.get("cnpj"),
            "orgao_nome": org.get("razaoSocial"),
            "orgao_esfera": org.get("esferaId"),
            "unidade_codigo": uni.get("codigoUnidade"),
            "unidade_nome": uni.get("nomeUnidade"),
            "municipio": uni.get("municipioNome"),
            "cod_ibge": uni.get("codigoIbge"),
            "ano_contrato": c.get("anoContrato"),
            "sequencial_contrato": c.get("sequencialContrato"),
            "numero_contrato": c.get("numeroContratoEmpenho"),
            "processo": c.get("processo"),
            "tipo_contrato": nome(c.get("tipoContrato")),
            "categoria": nome(c.get("categoriaProcesso")),
            "objeto": c.get("objetoContrato"),
            "informacao_complementar": c.get("informacaoComplementar"),
            "fornecedor_ni": c.get("niFornecedor"),
            "fornecedor_nome": c.get("nomeRazaoSocialFornecedor"),
            "fornecedor_tipo": c.get("tipoPessoa"),
            "valor_inicial": c.get("valorInicial"),
            "valor_global": c.get("valorGlobal"),
            "valor_acumulado": c.get("valorAcumulado"),
            "valor_parcela": c.get("valorParcela"),
            "numero_parcelas": c.get("numeroParcelas"),
            "data_assinatura": c.get("dataAssinatura"),
            "data_vigencia_inicio": c.get("dataVigenciaInicio"),
            "data_vigencia_fim": c.get("dataVigenciaFim"),
            "data_publicacao": c.get("dataPublicacaoPncp"),
            "data_atualizacao": c.get("dataAtualizacaoGlobal") or c.get("dataAtualizacao"),
            "numero_retificacao": c.get("numeroRetificacao"),
            "dados": c,
        }

    def carregar(self, dados) -> int:
        total = 0
        for modo, consulta, itens in dados:
            df = pd.DataFrame([self._linha(c, consulta) for c in itens])
            if not df.empty:
                df = df.drop_duplicates("numero_controle_pncp", keep="last")
                # tipos fixos: um lote em que um campo vem todo vazio nao pode virar texto
                # (a tabela ja existe com o campo numerico)
                for col in NUMERICOS:
                    df[col] = pd.to_numeric(df[col], errors="coerce").astype("float64")
                for col in INTEIROS:
                    df[col] = pd.to_numeric(df[col], errors="coerce").astype("Int64")
                for col in df.columns.difference([*NUMERICOS, *INTEIROS, "dados"]):
                    df[col] = df[col].map(lambda v: None if v is None else str(v)).astype(object)
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as cx:
                if inspect(cx).has_table(TABELA, schema="raw"):
                    if modo == "ano":
                        cx.execute(text(f"DELETE FROM raw.{TABELA} WHERE orgao_cnpj = :c AND unidade_codigo = :u "
                                        "AND ano_consulta = :a"),
                                   {"c": consulta[0], "u": consulta[1], "a": consulta[2]})
                    if not df.empty:
                        cx.execute(text(f"DELETE FROM raw.{TABELA} WHERE numero_controle_pncp = ANY(:ids)"),
                                   {"ids": df["numero_controle_pncp"].dropna().tolist()})
                if not df.empty:
                    df.to_sql(TABELA, cx, schema="raw", if_exists="append", index=False, dtype={"dados": JSONB})
                if modo == "ano":
                    cx.execute(text("INSERT INTO controle.pncp_contrato_varrido (orgao_cnpj, unidade_codigo, ano) "
                                    "VALUES (:c, :u, :a) ON CONFLICT (orgao_cnpj, unidade_codigo, ano) "
                                    "DO UPDATE SET varrido_em = now()"),
                               {"c": consulta[0], "u": consulta[1], "a": consulta[2]})
            total += len(df)
        return total

    def validar(self, linhas: int) -> None:
        with self.engine.connect() as c:
            if not inspect(c).has_table(TABELA, schema="raw") or \
                    not c.execute(text(f"SELECT EXISTS (SELECT 1 FROM raw.{TABELA})")).scalar():
                raise ValueError("nenhum contrato de educacao do Acre no PNCP")
