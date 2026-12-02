"""ObrasGov.br - projetos de investimento (obras) federais no Acre.

Fonte: API publica do Cadastro Integrado de Projetos de Investimento (Ministerio da Gestao)
  https://api-publica.obrasgov.gestao.gov.br/obras/projeto-investimento?uf_principal=AC
  documentacao: https://api-publica.obrasgov.gestao.gov.br/obras/docs
Guarda todos os projetos do Acre (~1.700); o SQL analitico separa os de educacao (tipo
"Educacao" ou repassador MEC/FNDE). Campos aninhados (repassadores, tomadores, executores,
eixos e tipos, investimentos previstos, coordenadas...) ficam em JSONB.

Incremental: a API informa quando a base foi atualizada (/data-atualizacao, em geral uma
vez por semana). Essa data e a assinatura: se nao mudou, nada e baixado. Quando muda, os
projetos do Acre vem em poucas paginas de 200 (~30 segundos).

Troca de API (11/2026): a API antiga (api.obrasgov.gestao.gov.br/obrasgov/api, campos em
camelCase) saiu do ar. A ultima carga dela continua em raw.obrasgov_projetos (congelada) e
no historico; esta grava raw.obrasgov_projeto_investimento. O identificador da obra e o
mesmo nas duas (idUnico = id_projeto_investimento).
"""
from __future__ import annotations

import json
import time

import pandas as pd
from sqlalchemy import inspect, text
from sqlalchemy.dialects.postgresql import JSONB

from .base import Coletor

API = "https://api-publica.obrasgov.gestao.gov.br/obras"
TABELA = "obrasgov_projeto_investimento"
TAMANHO_PAGINA = 200          # maximo aceito pela API
MAX_PAGINAS = 100


class ColetorObrasGov(Coletor):
    nome = "obrasgov_projetos"

    def verificar(self) -> str | None:
        return self.get(f"{API}/data-atualizacao", timeout=60).json()["data_ultima_atualizacao"]

    def baixar(self) -> list[dict]:
        projetos, pagina, total_paginas = [], 1, 1
        self._total_informado = None
        while pagina <= min(total_paginas, MAX_PAGINAS):
            js = self.get(f"{API}/projeto-investimento",
                          params={"uf_principal": "AC", "pagina": pagina,
                                  "tamanho_da_pagina": TAMANHO_PAGINA}, timeout=180).json()
            projetos += js.get("data") or []
            total_paginas = js.get("total_pages") or 1
            self._total_informado = js.get("total_items")
            pagina += 1
            time.sleep(1)
        projetos = list({p["id_projeto_investimento"]: p for p in projetos}.values())
        print(f"{self.nome}: {len(projetos)} projetos do Acre em {pagina - 1} paginas "
              f"(a API informa {self._total_informado})", flush=True)
        self.salvar_raw("projetos_AC.json", json.dumps(projetos, ensure_ascii=False).encode("utf-8"))
        return projetos

    def carregar(self, dados: list[dict]) -> int:
        aninhados = sorted({k for p in dados for k, v in p.items() if isinstance(v, (list, dict))})
        df = pd.DataFrame([{k: ([] if v is None and k in aninhados else v) for k, v in p.items()}
                           for p in dados])
        df["data_coleta"] = self.data_coleta
        df.to_sql(TABELA, self.engine, schema="raw", if_exists="replace", index=False,
                  dtype={k: JSONB for k in aninhados})
        return len(df)

    def validar(self, linhas: int) -> None:
        informado = getattr(self, "_total_informado", None)
        if informado and linhas < 0.95 * informado:
            raise ValueError(f"so {linhas} de {informado} projetos informados pela API")
        anterior = 0
        with self.engine.connect() as c:
            if inspect(c).has_table("obrasgov_projetos", schema="raw"):
                anterior = c.execute(text("SELECT count(*) FROM raw.obrasgov_projetos")).scalar()
        if linhas < 0.5 * anterior:
            raise ValueError(f"so {linhas} projetos (antes: {anterior}): a API mudou?")
