"""Inep - resultados do Saeb (Brasil, estados e municipios), recorte Acre.

Fonte: planilhas "Brasil, Estados e Municipios" de cada edicao, na pagina de resultados
do Saeb (abas por ano: <pagina>/<ano>). Formatos: xlsx, zip ou rar (2023), extraidos com
bsdtar. Usa as folhas de Estados e Municipios (codigos IBGE reais).
Os microdados do Saeb NAO servem para escola/municipio: desde 2019 os codigos de escola e
municipio vem mascarados (LGPD).

Conteudo por estado/municipio x rede x localizacao (x capital/interior no estado):
  MEDIA_<serie>_<disciplina>       proficiencia media
  nivel_<n>_<disciplina><serie>    % de alunos no nivel n da escala
Series (2025): 2, 5, 9 = anos do EF; 12 = EM tradicional; 13 = EM integrado; 14 = EM total.
"""
from __future__ import annotations

import os
import re
import subprocess
import tempfile
import zipfile
from pathlib import Path

import openpyxl
import pandas as pd
from sqlalchemy import BigInteger, Integer, Text, inspect, text
from sqlalchemy.dialects.postgresql import JSONB

from .inep import InepBase

PAGINA = ("https://www.gov.br/inep/pt-br/areas-de-atuacao/avaliacao-e-exames-educacionais/"
          "saeb/resultados")
ANO_INICIAL = int(os.getenv("SAEB_ANO_INICIAL", "2017"))
RE_ARQUIVO = re.compile(r"(estados?_municipios|planilha_de_resultados)", re.IGNORECASE)
# 2021 tem uma 2a planilha "c_tx_alfabetizado" que repete as linhas de estado da principal
RE_IGNORAR = re.compile(r"tx_alfabetizado", re.IGNORECASE)


def _extrair_planilhas(arquivo: Path, pasta: Path) -> list[Path]:
    nome = arquivo.name.lower()
    pasta.mkdir(parents=True, exist_ok=True)
    if nome.endswith(".xlsx"):
        return [arquivo]
    if nome.endswith(".zip"):
        with zipfile.ZipFile(arquivo) as z:
            z.extractall(pasta)
    elif nome.endswith(".rar"):
        subprocess.run(["bsdtar", "-xf", str(arquivo), "-C", str(pasta)], check=True)
    else:
        raise ValueError(f"formato nao suportado: {arquivo.name}")
    # 2023 publicou a planilha principal em .xlsb (Excel binario)
    return sorted(p for p in pasta.rglob("*") if p.suffix.lower() in (".xlsx", ".xlsb")
                  and not p.name.startswith("~$"))


def _folhas(planilha: Path):
    """(titulo, linhas) de cada folha, para .xlsx (openpyxl) ou .xlsb (pyxlsb)."""
    if planilha.suffix.lower() == ".xlsb":
        from pyxlsb import open_workbook
        with open_workbook(str(planilha)) as wb:
            for nome in wb.sheets:
                with wb.get_sheet(nome) as ws:
                    yield nome, ([c.v for c in linha] for linha in ws.rows())
    else:
        wb = openpyxl.load_workbook(planilha, read_only=True, data_only=True)
        try:
            for ws in wb.worksheets:
                yield ws.title, ws.iter_rows(values_only=True)
        finally:
            wb.close()


def _linhas_acre(planilha: Path) -> list[dict]:
    """Linhas do Acre das folhas de Estados e Municipios, com os codigos de variavel."""
    saida = []
    for titulo, linhas in _folhas(planilha):
        titulo = titulo.lower()
        # 2019+: folhas "Estados"/"Municipios"; 2017: TS_UF/TS_MUNICIPIO
        nivel = ("municipio" if "munic" in titulo else
                 "estado" if ("estado" in titulo or titulo.endswith("_uf")) else None)
        if nivel is None:
            continue
        cab = None
        for linha in linhas:
            if cab is None:
                nomes = [str(v).strip() for v in linha if v is not None] if linha else []
                if "CO_UF" in nomes or "CO_MUNICIPIO" in nomes:
                    cab = [str(v).strip() if v is not None else None for v in linha]
                continue
            reg = {k: v for k, v in zip(cab, linha) if k}
            eh_acre = (str(reg.get("CO_UF")).strip() in ("12", "12.0")
                       or str(reg.get("NO_UF") or "").strip() == "Acre"
                       or str(reg.get("CO_MUNICIPIO") or "").startswith("12"))
            if not eh_acre:
                continue          # linha descritiva logo abaixo do cabecalho, ou outra UF
            reg["_nivel"] = nivel
            saida.append(reg)
    return saida


class ColetorInepSaeb(InepBase):
    nome = "inep_saeb_resultados"

    def verificar(self) -> str | None:
        carregados = {}
        if inspect(self.engine).has_table("inep_saeb_resultados", schema="raw"):
            with self.engine.connect() as c:
                carregados = dict(c.execute(text(
                    "SELECT DISTINCT arquivo, assinatura_arquivo FROM raw.inep_saeb_resultados")).all())
        self._pendentes = []
        for aba in self.abas(PAGINA):
            if not (aba.strip().isdigit() and int(aba) >= ANO_INICIAL):
                continue
            for url in self.links_download(f"{PAGINA}/{aba.strip()}"):
                nome_arq = url.rsplit("/", 1)[-1]
                if not RE_ARQUIVO.search(nome_arq) or RE_IGNORAR.search(nome_arq):
                    continue
                if not url.lower().endswith((".xlsx", ".zip", ".rar")):
                    continue
                sig = self.assinatura_remota(url)
                if carregados.get(url) != sig:
                    self._pendentes.append((int(aba), url, sig))
        print(f"{self.nome}: {len(self._pendentes)} arquivos a baixar", flush=True)
        return None if self._pendentes else "sem arquivos novos"

    def baixar(self):
        for edicao, url, sig in self._pendentes:
            with tempfile.TemporaryDirectory() as tmp:
                arq = self.baixar_arquivo(url, Path(tmp) / url.rsplit("/", 1)[-1])
                linhas = []
                for planilha in _extrair_planilhas(arq, Path(tmp) / "x"):
                    linhas += _linhas_acre(planilha)
            yield edicao, url, sig, linhas

    def carregar(self, dados) -> int:
        total = 0
        for edicao, url, sig, linhas in dados:
            df = pd.DataFrame([{
                "edicao": edicao,
                "nivel": r["_nivel"],
                "cod_ibge": int(float(r.get("CO_MUNICIPIO") or r.get("CO_UF")))
                if r["_nivel"] == "municipio" else 12,
                "dependencia": r.get("DEPENDENCIA_ADM"),
                "localizacao": r.get("LOCALIZACAO"),
                "capital": r.get("CAPITAL"),
                "dados": {k: v for k, v in r.items()
                          if not k.startswith("_") and isinstance(v, (int, float))},
            } for r in linhas])
            df["arquivo"] = url
            df["assinatura_arquivo"] = sig
            df["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                if inspect(c).has_table("inep_saeb_resultados", schema="raw"):
                    c.execute(text("DELETE FROM raw.inep_saeb_resultados WHERE arquivo = :a"),
                              {"a": url})
                if not df.empty:
                    df.to_sql("inep_saeb_resultados", c, schema="raw", if_exists="append",
                              index=False, dtype={"dados": JSONB, "edicao": Integer,
                                                  "cod_ibge": BigInteger, "capital": Text,
                                                  "localizacao": Text, "dependencia": Text})
            total += len(df)
            print(f"{self.nome}: {edicao} {url.rsplit('/', 1)[-1]} -> {len(df)} linhas do Acre",
                  flush=True)
        return total

    def validar(self, linhas: int) -> None:
        if self._pendentes and linhas <= 0:
            raise ValueError("nenhuma linha do Acre nas planilhas do Saeb")
