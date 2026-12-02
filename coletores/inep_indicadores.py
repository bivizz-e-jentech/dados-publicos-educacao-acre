"""Inep - Indicadores Educacionais e Ideb, recorte Acre (escolas, municipios e UF).

Indicadores (um arquivo por ano e nivel; 2010 em diante): taxas de rendimento,
distorcao idade-serie, media de alunos por turma, media de horas-aula diaria,
adequacao da formacao docente, complexidade de gestao da escola, esforco docente,
regularidade do corpo docente, % de docentes com curso superior, remuneracao media dos
docentes (municipio/UF) e taxas de nao resposta. Taxas de transicao ficam de fora (layout
que o leitor nao reconhece, sem escola e so ate 2022).
Ideb: so a edicao mais recente (cada arquivo traz a serie 2005-<edicao> em colunas).

Os links ficam em abas carregadas de <pagina>/<aba>. Cada arquivo e baixado de novo so
se for novo ou, nos anos recentes, se ETag/Last-Modified/tamanho mudou.
Linhas guardadas em JSONB (rotulos montados do cabecalho + codigos quando existem);
a padronizacao das medidas e feita no SQL.
"""
from __future__ import annotations

import os
import re
import tempfile
from datetime import date
from pathlib import Path

import httpx
import pandas as pd
from sqlalchemy import BigInteger, Integer, Text, inspect, text
from sqlalchemy.dialects.postgresql import JSONB

from .inep import InepBase
from .planilhas import filtro_acre, ler_tabelas, registros

IND = "https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/indicadores-educacionais/"
INDICADORES = {
    "rendimento": "taxas-de-rendimento-escolar",
    "distorcao": "taxas-de-distorcao-idade-serie",
    "alunos_turma": "media-de-alunos-por-turma",
    "horas_aula": "media-de-horas-aula-diaria",
    "formacao_docente": "adequacao-da-formacao-docente",
    # indicadores de pessoal e de fluxo escolar
    "complexidade_gestao": "complexidade-de-gestao-da-escola",       # 2013+, escola: nivel 1-6
    "esforco_docente": "esforco-docente",                             # 2013+, % docentes por nivel
    "regularidade_docente": "regularidade-do-corpo-docente",          # 2013+, media do IRD (0-5)
    "docentes_superior": "percentual-de-docentes-com-curso-superior", # 2011+, % por etapa
    "remuneracao_docente": "remuneracao-media-dos-docentes",          # 2014-2021, municipio/UF
    "nao_resposta": "taxas-de-nao-resposta",                          # 2010+, % por etapa
}
IDEB = "https://www.gov.br/inep/pt-br/areas-de-atuacao/pesquisas-estatisticas-e-indicadores/ideb/resultados"
ANO_INICIAL = int(os.getenv("INEP_ANO_INICIAL", "2010"))


def nivel_do_arquivo(url: str) -> str:
    nome = url.rsplit("/", 1)[-1].lower()
    if "escola" in nome:
        return "escola"
    if "munic" in nome:
        return "municipio"
    if "brasil" in nome and "uf" not in nome:
        return "brasil"
    return "uf"


class _InepArquivos(InepBase):
    """Fluxo comum: lista de arquivos -> baixa os pendentes -> grava por arquivo."""
    tabela: str
    colunas_extras: tuple[str, ...]

    def arquivos_carregados(self) -> dict[str, str]:
        if not inspect(self.engine).has_table(self.tabela, schema="raw"):
            return {}
        with self.engine.connect() as c:
            return dict(c.execute(text(
                f"SELECT DISTINCT arquivo, assinatura_arquivo FROM raw.{self.tabela}")).all())

    def baixar(self):
        for meta in self._pendentes:
            with tempfile.TemporaryDirectory() as tmp:
                destino = Path(tmp) / meta["arquivo"].rsplit("/", 1)[-1]
                self.baixar_arquivo(meta["arquivo"], destino)
                tabelas = ler_tabelas(destino, filtro_acre)
            regs = []
            for t in tabelas:
                for r in registros(t):
                    r["titulo"] = t.titulo
                    regs.append(r)
            yield meta, regs

    def carregar(self, dados) -> int:
        total = 0
        for meta, regs in dados:
            df = pd.DataFrame(regs, columns=["ano", "co_municipio", "co_entidade", "rede",
                                             "localizacao", "titulo", "dados", "dados_cod"])
            for k in self.colunas_extras + ("arquivo", "assinatura_arquivo"):
                df[k] = meta[k]
            df["data_coleta"] = self.data_coleta
            # tipos fixos: um arquivo sem escolas (co_entidade vazio) nao pode virar texto
            for col in ("ano", "co_municipio", "co_entidade"):
                df[col] = pd.to_numeric(df[col], errors="coerce").astype("Int64")
            with self.engine.begin() as c:
                if inspect(c).has_table(self.tabela, schema="raw"):
                    c.execute(text(f"DELETE FROM raw.{self.tabela} WHERE arquivo = :a"),
                              {"a": meta["arquivo"]})
                if not df.empty:
                    df.to_sql(self.tabela, c, schema="raw", if_exists="append", index=False,
                              dtype={"dados": JSONB, "dados_cod": JSONB, "ano": Integer,
                                     "co_municipio": BigInteger, "co_entidade": BigInteger,
                                     "titulo": Text, "rede": Text, "localizacao": Text})
            total += len(df)
            print(f"{self.nome}: {meta['arquivo'].rsplit('/', 1)[-1]} -> {len(df)} linhas do Acre",
                  flush=True)
        return total

    def validar(self, linhas: int) -> None:
        if self._pendentes and linhas <= 0:
            raise ValueError("nenhuma linha do Acre carregada")


class ColetorInepIndicadores(_InepArquivos):
    nome = "inep_indicadores"
    tabela = "inep_indicadores"
    colunas_extras = ("indicador", "nivel", "ano_arquivo")

    def links_aba(self, url: str) -> list[str]:
        try:
            return self.links_download(url)
        except httpx.HTTPStatusError:
            return []

    def verificar(self) -> str | None:
        carregados = self.arquivos_carregados()
        anos_carregados = set()
        if carregados:
            with self.engine.connect() as c:
                anos_carregados = set(c.execute(text(
                    "SELECT DISTINCT indicador, ano_arquivo FROM raw.inep_indicadores")).all())
        recente = date.today().year - 2      # anos antigos nao sao republicados
        self._pendentes = []
        for indicador, slug in INDICADORES.items():
            # rotulos das abas podem vir com sujeira (ex.: "2021."): guarda o rotulo original,
            # que e o caminho da subpagina, e o ano numerico
            abas = {}
            for rotulo in self.abas(IND + slug):
                m = re.fullmatch(r"\s*(\d{4})\W*", rotulo)
                if m:
                    abas[int(m.group(1))] = rotulo.strip()
            for ano, aba in sorted(abas.items()):
                if ano < ANO_INICIAL:
                    continue
                if ano < recente and (indicador, ano) in anos_carregados:
                    continue
                for url in (self.links_aba(f"{IND}{slug}/{aba}")
                            or self.links_aba(f"{IND}{slug}/{ano}")):
                    if not url.lower().endswith((".zip", ".xlsx", ".xls")):
                        continue
                    if ano < recente and url in carregados:
                        continue
                    sig = self.assinatura_remota(url)
                    if carregados.get(url) != sig:
                        self._pendentes.append({"arquivo": url, "assinatura_arquivo": sig,
                                                "indicador": indicador, "ano_arquivo": ano,
                                                "nivel": nivel_do_arquivo(url)})
        print(f"{self.nome}: {len(self._pendentes)} arquivos a baixar", flush=True)
        return None if self._pendentes else "sem arquivos novos"


class ColetorInepIdeb(_InepArquivos):
    nome = "inep_ideb"
    tabela = "inep_ideb"
    colunas_extras = ("etapa", "nivel", "edicao")

    def verificar(self) -> str | None:
        carregados = self.arquivos_carregados()
        abas = self.abas(IDEB)
        # aba no formato "2005 | 2025" -> subpagina "2005-2025"; usa a edicao mais recente
        aba = max(abas, key=lambda a: [int(x) for x in re.findall(r"\d{4}", a)][-1:] or [0])
        edicao = int(re.findall(r"\d{4}", aba)[-1])
        self._pendentes = []
        for url in self.links_download(f"{IDEB}/{re.sub(r'\s*\|\s*', '-', aba)}"):
            nome = url.rsplit("/", 1)[-1].lower()
            # pula o EM integrado e o arquivo so do Brasil (sem linha do Acre)
            if not nome.endswith((".zip", ".xlsx")) or "integrado" in nome or "_brasil_" in nome:
                continue
            etapa = ("anos_iniciais" if "anos_iniciais" in nome else
                     "anos_finais" if "anos_finais" in nome else
                     "ensino_medio" if "ensino_medio" in nome else "todas")
            sig = self.assinatura_remota(url)
            if carregados.get(url) != sig:
                self._pendentes.append({"arquivo": url, "assinatura_arquivo": sig, "etapa": etapa,
                                        "nivel": nivel_do_arquivo(url), "edicao": edicao})
        print(f"{self.nome}: edicao {edicao}, {len(self._pendentes)} arquivos a baixar", flush=True)
        return None if self._pendentes else f"edicao {edicao} sem mudanca"

    def carregar(self, dados) -> int:
        # uma edicao nova substitui a anterior (cada edicao traz a serie inteira)
        total = super().carregar(dados)
        if self._pendentes:
            ed = self._pendentes[0]["edicao"]
            with self.engine.begin() as c:
                c.execute(text("DELETE FROM raw.inep_ideb WHERE edicao <> :e"), {"e": ed})
        return total
