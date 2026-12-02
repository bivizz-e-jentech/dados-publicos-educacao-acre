"""Gera o catalogo de dados (docs/CATALOGO_DE_DADOS.md) a partir do proprio banco.

A fonte e o schema `catalogo` do dados_publicos (sql/analitico/995_dicionario.sql), que a
rotina recalcula a cada carga: descricao, grao, area do painel, ciclo, fonte, frequencia, linhas e
ultima coleta de cada tabela do analitico, e tipo e descricao de cada coluna. Assim o documento
nunca diverge do banco.

Uso (no servidor):
    docker compose run --rm -T coletor python -m orquestracao.catalogo > docs/CATALOGO_DE_DADOS.md
"""
from __future__ import annotations

import sys
from collections import defaultdict

from sqlalchemy import text

from coletores.db import engine

CICLOS = [
    ("Todos", "Dimensões comuns"),
    ("1", "Ciclo 1: Visão executiva e Rede e oferta"),
    ("1 e 2", "Ciclos 1 e 2: Rede e oferta e Infraestrutura"),
    ("2", "Ciclo 2: Infraestrutura e Fluxo e aprendizagem"),
    ("3a", "Ciclo 3a: Financiamento e execução"),
    ("3b", "Ciclo 3b: Obras, compras e contratos"),
    ("4", "Ciclo 4: Contexto e intersetorial e Comunicação"),
]


def _md(t) -> str:
    return "" if t is None else str(t).replace("|", "\\|").replace("\n", " ")


def _num(n) -> str:
    return "" if n is None else f"{n:,}".replace(",", ".")


def gerar() -> str:
    with engine().connect() as c:
        tabelas = c.execute(text("SELECT * FROM catalogo.v_tabelas ORDER BY tabela")).mappings().all()
        colunas = c.execute(text("SELECT * FROM catalogo.v_colunas ORDER BY tabela, ordem")).mappings().all()
    verificado = max((t["verificado_em"] for t in tabelas if t["verificado_em"]), default=None)
    por_tabela = defaultdict(list)
    for col in colunas:
        por_tabela[col["tabela"]].append(col)

    linhas = [
        "# Catálogo de dados — schema `analitico` (banco `dados_publicos`)",
        "",
        "> Documento **gerado automaticamente** a partir do banco (`orquestracao/catalogo.py`, schema",
        "> `catalogo`). Não edite à mão: as descrições ficam em `sql/analitico/995_dicionario.sql`.",
        f"> Situação em {verificado:%d/%m/%Y %H:%M}." if verificado else "",
        "",
        "Para a visão geral das fontes, o modelo e as medidas, veja [DADOS_PUBLICOS.md](DADOS_PUBLICOS.md).",
        "As mesmas descrições estão no banco (`COMMENT`), visíveis no DBeaver e no Power BI, e nas views",
        "`catalogo.v_tabelas` e `catalogo.v_colunas`.",
        "",
        f"**{len(tabelas)} tabelas, {len(colunas)} colunas, todas descritas.**",
        "",
        "## 1. Tabelas por ciclo do Data Lake e área do painel",
        "",
    ]
    for ciclo, titulo in CICLOS:
        grupo = [t for t in tabelas if t["ciclo"] == ciclo]
        if not grupo:
            continue
        linhas += [f"### {titulo}", "",
                   "| Tabela | Tipo | Área do painel | Grão | Linhas | Última coleta | Fonte | Atualização |",
                   "|---|---|---|---|---|---|---|---|"]
        for t in grupo:
            coleta = f"{t['ultima_coleta']:%d/%m/%Y}" if t["ultima_coleta"] else ""
            linhas.append(f"| [`{t['tabela']}`](#{t['tabela']}) | {t['tipo']} | {_md(t['area_painel'])} | "
                          f"{_md(t['grao'])} | {_num(t['linhas'])} | {coleta} | {_md(t['fontes'])} | "
                          f"{_md(t['frequencia'])} |")
        linhas.append("")
    linhas += ["## 2. Dicionário de colunas", ""]
    for t in tabelas:
        linhas += [f"### {t['tabela']}", "", _md(t["descricao"]), "",
                   f"- **Grão:** {_md(t['grao'])}",
                   f"- **Área do painel / ciclo:** {_md(t['area_painel'])} / {_md(t['ciclo'])}",
                   f"- **Fonte:** {_md(t['fontes'])}" + (f" (raw: `{t['raw']}`)" if t["raw"] else ""),
                   f"- **Atualização:** {_md(t['frequencia'])}" + (f"; período {_md(t['periodo'])}" if t["periodo"] else ""),
                   f"- **Ligações:** {_md(t['chaves'])}" if t["chaves"] else "",
                   "", "| Coluna | Tipo | Descrição |", "|---|---|---|"]
        for col in por_tabela.get(t["tabela"], []):
            marca = " *(calculada pelo banco)*" if col["calculada_pelo_banco"] else ""
            linhas.append(f"| `{col['coluna']}` | {col['tipo']} | {_md(col['descricao'])}{marca} |")
        linhas.append("")
    return "\n".join(l for l in linhas if l is not None) + "\n"


if __name__ == "__main__":
    sys.stdout.write(gerar())
