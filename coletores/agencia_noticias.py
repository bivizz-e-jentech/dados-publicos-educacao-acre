"""Agencia de Noticias do Acre (agencia.ac.gov.br) - noticias da categoria Educacao.

Fonte: API REST publica do WordPress da Agencia:
  https://agencia.ac.gov.br/wp-json/wp/v2/posts?categories=19   (19 = categoria "Educacao")
O site da SEE (coletores/see_noticias.py) quase nao publica mais: as noticias da educacao
do governo saem pela Agencia. No analitico, as duas fontes ficam na mesma tabela
(fato_noticia_see), com a coluna `portal` dizendo de onde veio cada noticia.

Incremental: a primeira carga traz todo o historico da categoria (~9 mil noticias, 100 por
pagina). Depois, so o que foi publicado ou editado desde a ultima noticia guardada
(parametro modified_after, com 1 dia de folga). Noticia editada substitui a anterior no raw;
a versao antiga fica no historico.
"""
from __future__ import annotations

import html
import time
from datetime import timedelta

import httpx
import pandas as pd
from sqlalchemy import inspect, text

from .base import Coletor
from .see_noticias import _texto

API = "https://agencia.ac.gov.br/wp-json/wp/v2"
CATEGORIA_EDUCACAO = 19
TABELA = "agencia_noticias"
CAMPOS = "id,date,date_gmt,modified,modified_gmt,link,title,excerpt,content,author,categories,tags"
POR_PAGINA = 100


class ColetorAgenciaNoticias(Coletor):
    nome = "agencia_noticias_educacao"

    def verificar(self) -> str | None:
        return None   # o incremental e feito pelo modified_after (baixar)

    def ultima_modificacao(self) -> str | None:
        if not inspect(self.engine).has_table(TABELA, schema="raw"):
            return None
        with self.engine.connect() as c:
            ultima = c.execute(text(f"SELECT max(modificado_em) FROM raw.{TABELA}")).scalar()
        return (ultima - timedelta(days=1)).strftime("%Y-%m-%dT%H:%M:%S") if ultima else None

    def nomes(self, recurso: str, ids: set[int]) -> dict[int, str]:
        """Nome das categorias/tags usadas (a API devolve so os ids)."""
        saida, lista = {}, sorted(ids)
        for i in range(0, len(lista), 100):
            lote = lista[i:i + 100]
            for item in self.get(f"{API}/{recurso}", params={
                    "include": ",".join(map(str, lote)), "per_page": 100, "_fields": "id,name"}).json():
                saida[item["id"]] = html.unescape(item["name"])
            time.sleep(0.5)
        return saida

    def baixar(self) -> list[dict]:
        desde = self.ultima_modificacao()
        params = {"categories": CATEGORIA_EDUCACAO, "per_page": POR_PAGINA, "orderby": "modified",
                  "order": "asc", "_fields": CAMPOS}
        if desde:
            params["modified_after"] = desde
        posts, pagina, total_paginas = [], 1, 1
        while pagina <= total_paginas:
            try:
                r = self.get(f"{API}/posts", params={**params, "page": pagina}, timeout=120)
            except httpx.HTTPStatusError as exc:
                if exc.response.status_code == 400 and pagina > 1:   # passou da ultima pagina
                    break
                raise
            posts += r.json()
            total_paginas = int(r.headers.get("X-WP-TotalPages", "1") or 1)
            pagina += 1
            time.sleep(1)
        print(f"{self.nome}: {len(posts)} noticias "
              f"{'desde ' + desde if desde else '(carga completa)'}", flush=True)
        if not posts:
            self.nada_mudou = True
            return []
        categorias = self.nomes("categories", {c for p in posts for c in p.get("categories") or []})
        tags = self.nomes("tags", {t for p in posts for t in p.get("tags") or []})
        return [{
            "id": p["id"],
            "link": p["link"],
            "titulo": html.unescape((p.get("title") or {}).get("rendered") or "").strip(),
            "publicado_em": pd.Timestamp(p["date_gmt"], tz="UTC"),
            "modificado_em": pd.Timestamp(p["modified_gmt"], tz="UTC"),
            "autor_id": p.get("author"),
            "categorias": "; ".join(categorias.get(c, str(c)) for c in p.get("categories") or []),
            "tags": "; ".join(tags.get(t, str(t)) for t in p.get("tags") or []),
            "resumo": _texto((p.get("excerpt") or {}).get("rendered") or ""),
            "texto": _texto((p.get("content") or {}).get("rendered") or ""),
            "html": (p.get("content") or {}).get("rendered") or "",
        } for p in posts]

    def carregar(self, noticias: list[dict]) -> int:
        df = pd.DataFrame(noticias).drop_duplicates("id", keep="last")
        df["data_coleta"] = self.data_coleta
        with self.engine.begin() as c:
            if inspect(c).has_table(TABELA, schema="raw"):
                c.execute(text(f"DELETE FROM raw.{TABELA} WHERE id = ANY(:ids)"),
                          {"ids": df["id"].tolist()})
            df.to_sql(TABELA, c, schema="raw", if_exists="append", index=False)
        return len(df)
