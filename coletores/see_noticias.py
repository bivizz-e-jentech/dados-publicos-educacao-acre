"""Noticias do site da SEE (see.ac.gov.br), pelo RSS publico paginado.

Fonte: https://see.ac.gov.br/feed/?paged=N (10 noticias por pagina, mais novas primeiro,
com texto completo em content:encoded). A API REST do WordPress do site e restrita a
usuarios logados (401); o RSS e o sitemap sao publicos.
Incremental: le paginas ate encontrar uma pagina so com noticias ja gravadas.
"""
from __future__ import annotations

import html
import re
import time
import xml.etree.ElementTree as ET
from email.utils import parsedate_to_datetime
from html.parser import HTMLParser

import httpx
import pandas as pd
from sqlalchemy import inspect, text

from .base import Coletor

FEED = "https://see.ac.gov.br/feed/"
NS = {"content": "http://purl.org/rss/1.0/modules/content/",
      "dc": "http://purl.org/dc/elements/1.1/"}
MAX_PAGINAS = 500


class _Texto(HTMLParser):
    def __init__(self):
        super().__init__()
        self.partes = []

    def handle_data(self, data):
        self.partes.append(data)

    def handle_starttag(self, tag, attrs):
        if tag in ("p", "br", "li", "h1", "h2", "h3", "h4"):
            self.partes.append("\n")


def _texto(html_bruto: str) -> str:
    p = _Texto()
    p.feed(html_bruto or "")
    t = html.unescape("".join(p.partes))
    return re.sub(r"\n\s*\n+", "\n\n", re.sub(r"[ \t]+", " ", t)).strip()


class ColetorSEENoticias(Coletor):
    nome = "see_noticias"

    def verificar(self) -> str | None:
        return None

    def ja_gravados(self) -> set[str]:
        if not inspect(self.engine).has_table("see_noticias", schema="raw"):
            return set()
        with self.engine.connect() as c:
            return {r[0] for r in c.execute(text("SELECT link FROM raw.see_noticias"))}

    def baixar(self) -> list[dict]:
        conhecidos = self.ja_gravados()
        noticias = []
        for pagina in range(1, MAX_PAGINAS + 1):
            try:
                r = self.get(FEED, params={"paged": pagina})
            except httpx.HTTPStatusError as exc:
                if exc.response.status_code == 404:      # passou da ultima pagina
                    break
                raise
            itens = ET.fromstring(r.content).findall("./channel/item")
            if not itens:
                break
            novos = 0
            for it in itens:
                link = (it.findtext("link") or "").strip()
                novos += link not in conhecidos
                corpo = it.findtext("content:encoded", namespaces=NS) or ""
                noticias.append({
                    "link": link,
                    "titulo": html.unescape((it.findtext("title") or "").strip()),
                    "publicado_em": parsedate_to_datetime(it.findtext("pubDate")),
                    "autor": it.findtext("dc:creator", namespaces=NS),
                    "categorias": "; ".join(c.text or "" for c in it.findall("category")),
                    "resumo": _texto(it.findtext("description") or ""),
                    "texto": _texto(corpo),
                    "html": corpo,
                })
            if conhecidos and novos == 0:
                break                                    # daqui para tras ja esta gravado
            time.sleep(1)
        return noticias

    def carregar(self, noticias: list[dict]) -> int:
        if not noticias:
            return 0
        df = pd.DataFrame(noticias).drop_duplicates("link")
        df["data_coleta"] = self.data_coleta
        with self.engine.begin() as c:
            if inspect(c).has_table("see_noticias", schema="raw"):
                c.execute(text("DELETE FROM raw.see_noticias WHERE link = ANY(:l)"),
                          {"l": df["link"].tolist()})
            df.to_sql("see_noticias", c, schema="raw", if_exists="append", index=False)
        return len(df)

    def validar(self, linhas: int) -> None:
        with self.engine.connect() as c:
            if not c.execute(text("SELECT EXISTS (SELECT 1 FROM raw.see_noticias)")).scalar():
                raise ValueError("nenhuma noticia da SEE gravada")
