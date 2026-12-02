"""Portal da Transparencia (CGU): convenios do MEC no Acre e emendas parlamentares do Acre.

Chave: CGU_API_KEY no .env (header chave-api-dados).
Periodo: CGU_ANO_INICIAL (padrao 2010) ate o ano corrente. O recorte final do periodo
e feito no SQL do schema analitico.

- Convenios: a API filtra por UF e orgao. Baixa todos os convenios do MEC (26000,
  inclui FNDE) com convenente no Acre: ~700 registros, ~50 requisicoes.
- Emendas: a API NAO filtra por UF e so tem dados a partir de 2014. Percorre o
  Brasil inteiro ano a ano (~470 paginas/ano) e guarda so o que tem localidade
  no Acre. Primeira carga ~50 min; depois so ano atual e anterior sao refeitos.
"""
from __future__ import annotations

import json
import os
import time
from datetime import date
from typing import Iterator

import pandas as pd
from sqlalchemy import inspect, text

from .base import Coletor

API = "https://api.portaldatransparencia.gov.br/api-de-dados"
PAUSA = 0.2                      # limite da CGU: 400 req/min das 06h as 24h
ANO_INICIAL = int(os.getenv("CGU_ANO_INICIAL", "2010"))
PRIMEIRO_ANO_EMENDAS = 2014      # antes disso a API devolve lista vazia


def _num_br(valor) -> float | None:
    """'1.234,56' -> 1234.56 (emendas vem como texto no formato brasileiro)."""
    if valor in (None, ""):
        return None
    if isinstance(valor, (int, float)):
        return float(valor)
    return float(str(valor).replace(".", "").replace(",", "."))


def _g(d: dict | None, *chaves):
    for k in chaves:
        d = (d or {}).get(k)
    return d


class ColetorCGU(Coletor):
    def __init__(self) -> None:
        super().__init__()
        self.http.headers["chave-api-dados"] = os.getenv("CGU_API_KEY", "")
        self.http.headers["Accept"] = "application/json"

    def verificar(self) -> str | None:
        if not self.http.headers.get("chave-api-dados"):
            raise RuntimeError("CGU_API_KEY vazia no .env")
        return None  # a API nao informa data de atualizacao: sempre baixa

    def paginas(self, recurso: str, **params) -> Iterator[list[dict]]:
        pagina = 1
        while True:
            lote = self.get(f"{API}/{recurso}", params={**params, "pagina": pagina}).json()
            if not lote:
                return
            yield lote
            pagina += 1
            time.sleep(PAUSA)


class ColetorCGUConvenios(ColetorCGU):
    nome = "cgu_convenios"

    def baixar(self) -> list[dict]:
        dados = [r for lote in self.paginas("convenios", uf="AC", codigoOrgao="26000")
                 for r in lote]
        conteudo = json.dumps(sorted(dados, key=lambda c: str(c.get("id"))),
                              ensure_ascii=False, sort_keys=True).encode("utf-8")
        self.salvar_raw("convenios_AC_26000.json", conteudo)
        self.conteudo_igual(conteudo)   # igual a ultima carga: nao grava (sem_mudanca)
        return dados

    def carregar(self, dados: list[dict]) -> int:
        df = pd.DataFrame([{
            "id": c.get("id"),
            "numero": _g(c, "dimConvenio", "numero"),
            "codigo": _g(c, "dimConvenio", "codigo"),
            "objeto": _g(c, "dimConvenio", "objeto"),
            "situacao": c.get("situacao"),
            "tipo_instrumento": _g(c, "tipoInstrumento", "descricao"),
            "data_referencia": c.get("dataReferencia"),
            "data_inicio_vigencia": c.get("dataInicioVigencia"),
            "data_final_vigencia": c.get("dataFinalVigencia"),
            "data_publicacao": c.get("dataPublicacao"),
            "data_ultima_liberacao": c.get("dataUltimaLiberacao"),
            "data_conclusao": c.get("dataConclusao"),
            "convenente_nome": _g(c, "convenente", "nome"),
            "convenente_cnpj": _g(c, "convenente", "cnpjFormatado"),
            "convenente_tipo": _g(c, "convenente", "tipo"),
            "esfera": _g(c, "localidadePessoa", "descricao"),
            "cod_ibge": _g(c, "municipioConvenente", "codigoIBGE"),
            "municipio": _g(c, "municipioConvenente", "nomeIBGE"),
            # a API troca sigla/nome da UF ("sigla": "ACRE", "nome": "AC")
            "uf": _g(c, "municipioConvenente", "uf", "nome"),
            "orgao_siafi": _g(c, "orgao", "codigoSIAFI"),
            "orgao_sigla": _g(c, "orgao", "sigla"),
            "orgao_nome": _g(c, "orgao", "nome"),
            "orgao_superior": _g(c, "orgao", "orgaoMaximo", "sigla"),
            "unidade_gestora": _g(c, "unidadeGestora", "nome"),
            "funcao": _g(c, "subfuncao", "funcao", "descricaoFuncao"),
            "subfuncao": _g(c, "subfuncao", "descricaoSubfuncap"),
            "numero_processo": c.get("numeroProcesso"),
            "valor": _num_br(c.get("valor")),
            "valor_liberado": _num_br(c.get("valorLiberado")),
            "valor_contrapartida": _num_br(c.get("valorContrapartida")),
            "valor_ultima_liberacao": _num_br(c.get("valorDaUltimaLiberacao")),
        } for c in dados])
        # datas ficam como texto (AAAA-MM-DD, como vieram); a tipagem e feita no SQL
        df["fonte"] = "CGU API convenios (uf=AC, codigoOrgao=26000)"
        df["data_coleta"] = self.data_coleta
        df.to_sql("cgu_convenios", self.engine, schema="raw", if_exists="replace", index=False)
        return len(df)


class ColetorCGUEmendas(ColetorCGU):
    nome = "cgu_emendas"

    @staticmethod
    def do_acre(localidade: str | None) -> bool:
        loc = (localidade or "").strip()
        return loc == "ACRE (UF)" or loc.endswith(" - AC")

    def anos(self) -> list[int]:
        """Primeira carga: todos os anos. Depois: anos faltantes + ano atual e anterior."""
        atual = date.today().year
        todos = range(max(ANO_INICIAL, PRIMEIRO_ANO_EMENDAS), atual + 1)
        carregados: set[int] = set()
        if inspect(self.engine).has_table("cgu_emendas", schema="raw"):
            with self.engine.connect() as c:
                carregados = {r[0] for r in c.execute(
                    text("SELECT DISTINCT ano FROM raw.cgu_emendas"))}
        return [a for a in todos if a not in carregados or a >= atual - 1]

    def baixar(self) -> Iterator[tuple[int, list[dict]]]:
        # Gerador: cada ano e baixado e gravado antes do proximo, para que uma
        # queda no meio da primeira carga nao perca os anos ja concluidos.
        for ano in self.anos():
            registros = [r for lote in self.paginas("emendas", ano=ano)
                         for r in lote if self.do_acre(r.get("localidadeDoGasto"))]
            self.salvar_raw(f"emendas_AC_{ano}.json",
                            json.dumps(registros, ensure_ascii=False).encode("utf-8"))
            yield ano, registros

    def carregar(self, dados: Iterator[tuple[int, list[dict]]]) -> int:
        total = 0
        for ano, registros in dados:
            df = pd.DataFrame([{
                "codigo_emenda": e.get("codigoEmenda"),
                "ano": int(e.get("ano") or ano),
                "tipo_emenda": e.get("tipoEmenda"),
                "autor": e.get("nomeAutor") or e.get("autor"),
                "numero_emenda": e.get("numeroEmenda"),
                "localidade_gasto": e.get("localidadeDoGasto"),
                "funcao": e.get("funcao"),
                "subfuncao": e.get("subfuncao"),
                "valor_empenhado": _num_br(e.get("valorEmpenhado")),
                "valor_liquidado": _num_br(e.get("valorLiquidado")),
                "valor_pago": _num_br(e.get("valorPago")),
                "valor_resto_inscrito": _num_br(e.get("valorRestoInscrito")),
                "valor_resto_cancelado": _num_br(e.get("valorRestoCancelado")),
                "valor_resto_pago": _num_br(e.get("valorRestoPago")),
            } for e in registros])
            with self.engine.begin() as c:
                if inspect(c).has_table("cgu_emendas", schema="raw"):
                    c.execute(text("DELETE FROM raw.cgu_emendas WHERE ano = :a"), {"a": ano})
                if not df.empty:
                    df["fonte"] = "CGU API emendas (filtro localidade AC)"
                    df["data_coleta"] = self.data_coleta
                    df.to_sql("cgu_emendas", c, schema="raw", if_exists="append", index=False)
            total += len(df)
            print(f"cgu_emendas: {ano} -> {len(df)} emendas do Acre", flush=True)
        return total
