"""Transferegov.br - transferencias da Uniao para o Estado do Acre e os 22 municipios.

Fonte: API publica de dados abertos do Transferegov (MGI), https://api-publica.transferegov.gestao.gov.br
(documentacao: /especiais/docs, /fundoafundo/docs). O endereco antigo (api.transferegov...)
bloqueia o IP do servidor; este responde normalmente.

O que entra (todas as areas; a educacao e marcada no tratamento):
  - Transferencias especiais (emendas parlamentares "PIX"): beneficiarios do Acre
    (/especiais/beneficiarios-especiais?uf_beneficiario=AC) e os planos de acao de cada um
    (/especiais/planos-acao-especiais), com area de politica publica (ex.: "12-Educacao /
    368-Educacao Basica"), parlamentar, ano e valores de custeio e investimento. Para os planos
    de educacao, tambem os executores (/especiais/executores-especiais): quem executa e o objeto.
  - Fundo a fundo: planos de acao com ente recebedor no Acre (/fundoafundo/planos-acao) e o
    programa de cada um (/fundoafundo/programas).
Convenios e contratos de repasse (modulo Discricionarias e Legais) continuam vindo pela CGU
(coletores/cgu.py, fato_cgu_convenio), que publica a mesma origem.

Dados bancarios (banco, agencia, conta) e e-mail da camara nao sao gravados.

Incremental: verificar() le a data da ultima atualizacao de cada modulo (/data-atualizacao);
se nenhuma mudou desde a ultima carga, nao baixa nada. A carga e pequena (~1.000 planos):
quando muda, as tres tabelas sao regravadas inteiras e o historico guarda o que mudou.
"""
from __future__ import annotations

import time

import pandas as pd
from sqlalchemy.dialects.postgresql import JSONB

from .base import Coletor

API = "https://api-publica.transferegov.gestao.gov.br"
PAUSA = 0.3
# campos fora da carga: conta bancaria do beneficiario/executor e e-mail
FORA = ("banco", "agencia", "conta", "email")


def _limpa(reg: dict) -> dict:
    return {k: v for k, v in reg.items() if not any(f in k for f in FORA)}


def _educacao(plano: dict) -> bool:
    return "12-Educa" in (plano.get("codigo_descricao_areas_politicas_publicas_plano_acao") or "")


class ColetorTransferegov(Coletor):
    nome = "transferegov_acre"

    def __init__(self) -> None:
        super().__init__()
        self.http.timeout = 120

    def verificar(self) -> str | None:
        datas = [self.get(f"{API}/{m}/data-atualizacao").json().get("data_ultima_atualizacao", "")
                 for m in ("especiais", "fundoafundo")]
        return "especiais " + datas[0] + " | fundoafundo " + datas[1]

    def paginar(self, rota: str, params: dict, tamanho: int) -> list[dict]:
        itens, pagina = [], 1
        while True:
            r = self.get(f"{API}{rota}", params={**params, "pagina": pagina, "tamanho_da_pagina": tamanho})
            time.sleep(PAUSA)
            js = r.json()
            itens += js.get("data") or []
            if pagina >= (js.get("total_pages") or 1):
                return itens
            pagina += 1

    def baixar(self):
        benef = self.paginar("/especiais/beneficiarios-especiais", {"uf_beneficiario": "AC"}, 200)
        if not benef:
            raise ValueError("nenhum beneficiario do Acre nas transferencias especiais")
        por_id = {b["id_beneficiario"]: b for b in benef}
        planos = []
        for b in benef:
            for p in self.paginar("/especiais/planos-acao-especiais",
                                  {"id_beneficiario": b["id_beneficiario"]}, 200):
                planos.append(dict(_limpa(p), nome_beneficiario=b.get("nome_beneficiario"),
                                   cnpj_beneficiario=b.get("cnpj_beneficiario"),
                                   uf_beneficiario=b.get("uf_beneficiario")))
        executores = []
        for p in planos:
            if _educacao(p):
                executores += [_limpa(e) for e in self.paginar(
                    "/especiais/executores-especiais", {"id_plano_acao": p["id_plano_acao"]}, 200)]
        faf = [_limpa(p) for p in self.paginar("/fundoafundo/planos-acao",
                                               {"uf_ente_recebedor_plano_acao": "AC"}, 1000)]
        programas = {}
        for pid in sorted({p.get("id_programa") for p in faf if p.get("id_programa") is not None}):
            achado = self.paginar("/fundoafundo/programas", {"id_programa": pid}, 10)
            if achado:
                programas[pid] = achado[0]
        for p in faf:
            prog = programas.get(p.get("id_programa")) or {}
            p["nome_programa"] = prog.get("nome_programa")
            p["ano_programa"] = prog.get("ano_programa")
            p["sigla_orgao_superior_programa"] = prog.get("sigla_orgao_superior_programa")
            p["nome_orgao_superior_programa"] = prog.get("nome_orgao_superior_programa")
        print(f"{self.nome}: {len(por_id)} beneficiarios, {len(planos)} planos especiais "
              f"({sum(map(_educacao, planos))} de educacao, {len(executores)} executores), "
              f"{len(faf)} planos fundo a fundo", flush=True)
        return planos, executores, faf

    def carregar(self, dados) -> int:
        planos, executores, faf = dados
        total = 0
        with self.engine.begin() as cx:
            for tabela, regs in (("transferegov_especiais_plano", planos),
                                 ("transferegov_especiais_executor", executores),
                                 ("transferegov_fundoafundo_plano", faf)):
                df = pd.DataFrame([{**{k: (None if v is None else str(v)) for k, v in r.items()},
                                    "dados": r} for r in regs])
                if df.empty:
                    df = pd.DataFrame({"dados": pd.Series(dtype=object)})
                df["data_coleta"] = self.data_coleta
                df.to_sql(tabela, cx, schema="raw", if_exists="replace", index=False,
                          dtype={"dados": JSONB})
                total += len(regs)
        return total

    def validar(self, linhas: int) -> None:
        if linhas < 100:
            raise ValueError(f"so {linhas} registros do Transferegov para o Acre")
