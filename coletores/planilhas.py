"""Leitor generico das planilhas do Inep (Indicadores Educacionais e Ideb).

O layout muda ao longo dos anos (xls/xlsx, 2-5 linhas de cabecalho mescladas, com ou
sem linha de codigos de variavel, colunas em ordens diferentes). Em vez de depender de
posicao, o leitor:
  1. separa linhas de titulo (<= 1 celula), cabecalho e dados;
  2. monta o rotulo de cada coluna juntando as linhas de cabecalho (com preenchimento
     horizontal das celulas mescladas): "Taxa de Aprovacao | Ensino Medio | Total";
  3. guarda a linha de codigos (SG_UF, VL_OBSERVADO_2023...) quando existe;
  4. identifica UF, municipio, escola, rede e localizacao pelo conteudo das celulas.
A padronizacao das medidas e feita no SQL (staging/analitico).
"""
from __future__ import annotations

import csv
import io
import re
import tempfile
import zipfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterator

UFS = {"AC", "AL", "AM", "AP", "BA", "CE", "DF", "ES", "GO", "MA", "MG", "MS", "MT", "PA",
       "PB", "PE", "PI", "PR", "RJ", "RN", "RO", "RR", "RS", "SC", "SE", "SP", "TO"}
REDES = {"estadual", "municipal", "federal", "privada", "particular", "publica", "pública",
         "publico", "público", "total"}
LOCALIZACOES = {"urbana", "rural", "total"}
VAZIOS = {"", "--", "-", "---", "*", "x", "nan"}
RE_CODIGO = re.compile(r"^[A-Za-z0-9_]+$")
RE_NOTA = re.compile(r"\s*\(\d+\)")          # notas de rodape: "Total (3)(4)"
# linhas de dados dos arquivos por UF/regiao comecam pelo nome, nao pela sigla
NOMES_GEO = {"brasil", "norte", "nordeste", "sudeste", "sul", "centro-oeste", "acre", "alagoas",
             "amapá", "amazonas", "bahia", "ceará", "distrito federal", "espírito santo", "goiás",
             "maranhão", "mato grosso", "mato grosso do sul", "minas gerais", "pará", "paraíba",
             "paraná", "pernambuco", "piauí", "rio de janeiro", "rio grande do norte",
             "rio grande do sul", "rondônia", "roraima", "santa catarina", "são paulo", "sergipe",
             "tocantins"}


@dataclass
class Tabela:
    rotulos: list[str]
    codigos: list[str] | None
    titulo: str = ""                     # linhas de titulo da folha (ex.: etapa do Ideb)
    linhas: list[list] = field(default_factory=list)


def _limpa(v):
    if v is None:
        return None
    if isinstance(v, float) and v.is_integer():
        v = int(v)
    if isinstance(v, str):
        v = v.strip()
        if v.lower() in VAZIOS:
            return None
        num = v.replace(".", "").replace(",", ".") if re.fullmatch(r"-?[\d.]+,\d+", v) else v
        try:
            return float(num) if re.fullmatch(r"-?\d+(\.\d+)?", num) else v
        except ValueError:
            return v
    return v


def _membro(z: zipfile.ZipFile) -> str:
    nomes = [n for n in z.namelist() if not Path(n).name.startswith(("~$", "."))]
    for ext in (".xlsx", ".xls", ".csv"):
        cand = [n for n in nomes if n.lower().endswith(ext) and "md5" not in n.lower()]
        if cand:
            return max(cand, key=lambda n: z.getinfo(n).file_size)
    raise ValueError(f"nenhuma planilha xlsx/xls/csv no ZIP: {nomes}")


def folhas(caminho: Path) -> Iterator[Iterator[list]]:
    """Itera as folhas do arquivo (zip com planilha, ou planilha direta)."""
    with tempfile.TemporaryDirectory() as tmp:
        if zipfile.is_zipfile(caminho) and not caminho.suffix.lower() == ".xlsx":
            with zipfile.ZipFile(caminho) as z:
                nome = _membro(z)
                destino = Path(tmp) / Path(nome).name
                destino.write_bytes(z.read(nome))
        else:
            destino = caminho
        ext = destino.suffix.lower()
        if ext == ".xlsx":
            import openpyxl
            wb = openpyxl.load_workbook(destino, read_only=True, data_only=True)
            try:
                for ws in wb.worksheets:
                    yield (list(r) for r in ws.iter_rows(values_only=True))
            finally:
                wb.close()
        elif ext == ".xls":
            import xlrd
            wb = xlrd.open_workbook(str(destino), on_demand=True)
            for i in range(wb.nsheets):
                sh = wb.sheet_by_index(i)
                yield (sh.row_values(r) for r in range(sh.nrows))
                wb.unload_sheet(i)
        else:
            bruto = destino.read_bytes()
            try:
                texto = bruto.decode("utf-8")
            except UnicodeDecodeError:
                texto = bruto.decode("latin-1")
            yield iter(list(csv.reader(io.StringIO(texto), delimiter=";")))


def _eh_dado(linha: list) -> bool:
    for v in linha[:3]:
        v = _limpa(v)
        if v is None:
            continue
        if isinstance(v, (int, float)) and 2000 <= v <= 2040:
            return True
        if not isinstance(v, str):
            return False
        t = RE_NOTA.sub("", v).strip()
        return t.upper() in UFS or t.lower() in NOMES_GEO
    return False


def _eh_codigos(celulas: list) -> bool:
    texto = [str(c).strip() for c in celulas if c not in (None, "")]
    if len(texto) < 4:
        return False
    cod = [t for t in texto if RE_CODIGO.match(t)]
    return len(cod) >= 0.8 * len(texto) and any("_" in t for t in cod)


def _rotulos(cabecalhos: list[list], largura: int) -> list[str]:
    linhas = [[str(v).strip() if v not in (None, "") else None
               for v in (list(l) + [None] * largura)[:largura]] for l in cabecalhos]
    # Celula mesclada na horizontal aparece so na primeira coluna. O rotulo e herdado
    # para a direita apenas onde ha subcabecalho em alguma linha abaixo (agrupamento);
    # colunas mescladas na vertical (sem nada abaixo) nao herdam o rotulo do vizinho.
    cheias = []
    for k, linha in enumerate(linhas):
        abaixo = linhas[k + 1:]
        atual, nova = None, []
        for j, v in enumerate(linha):
            if v:
                atual = v
                nova.append(v)
            elif atual and any(l[j] for l in abaixo):
                nova.append(atual)
            else:
                nova.append(None)
        cheias.append(nova)
    rotulos, vistos = [], {}
    for j in range(largura):
        partes = []
        for linha in cheias:
            if linha[j] and linha[j] not in partes:
                partes.append(linha[j])
        r = re.sub(r"\s+", " ", " | ".join(partes)) or f"coluna_{j}"
        vistos[r] = vistos.get(r, 0) + 1
        rotulos.append(r if vistos[r] == 1 else f"{r} #{vistos[r]}")
    return rotulos


def ler_tabelas(caminho: Path, filtro_linha) -> list[Tabela]:
    """Uma Tabela por folha com dados. Cada folha tem seu proprio cabecalho (no Ideb por
    UF, cada folha e uma etapa com layout diferente)."""
    tabelas = []
    for linhas in folhas(caminho):
        cabecalhos, codigos, titulo, tabela = [], None, [], None
        for linha in linhas:
            if tabela is None:
                cheias = [c for c in linha if c not in (None, "")]
                if not _eh_dado(linha):
                    if len(cheias) >= 2:
                        if _eh_codigos(linha):
                            codigos = [str(c).strip() if c not in (None, "") else None
                                       for c in linha]
                        else:
                            cabecalhos.append(linha)
                    elif len(cheias) == 1:
                        titulo.append(str(cheias[0]).strip())
                    continue
                largura = max([len(linha)] + [len(c) for c in cabecalhos])
                tabela = Tabela(rotulos=_rotulos(cabecalhos, largura), codigos=codigos,
                                titulo=" | ".join(titulo))
                tabelas.append(tabela)
            if _eh_dado(linha) and filtro_linha(linha):
                tabela.linhas.append([_limpa(v) for v in linha])
    if not tabelas:
        raise ValueError(f"{caminho.name}: nenhuma linha de dados encontrada")
    return tabelas


def filtro_acre(linha: list) -> bool:
    for v in linha[:8]:
        if isinstance(v, str):
            t = v.strip()
            if t == "AC" or t.lower() == "acre":
                return True
    return False


def identificar(linha: list) -> dict:
    """Extrai identificadores pelo conteudo das celulas (independe da ordem das colunas).
    "Total" aparece tanto em localizacao quanto em rede: so vale se nao houver valor
    especifico (Urbana/Rural; Estadual/Municipal/...)."""
    ids = {"ano": None, "co_municipio": None, "co_entidade": None}
    rede, localizacao = None, None
    for v in linha[:14]:
        if isinstance(v, (int, float)):
            n = int(v)
            if ids["ano"] is None and 2000 <= n <= 2040:
                ids["ano"] = n
            elif ids["co_municipio"] is None and 1200000 <= n <= 1299999:
                ids["co_municipio"] = n
            elif ids["co_entidade"] is None and 12000000 <= n <= 12999999:
                ids["co_entidade"] = n
        elif isinstance(v, str):
            t = RE_NOTA.sub("", v).strip()
            tl = t.lower()
            if tl in ("urbana", "rural") and localizacao is None:
                localizacao = t.title()
            elif tl in REDES and tl != "total" and rede is None:
                rede = ("Pública" if tl in ("publica", "pública", "publico", "público") else
                        "Privada" if tl in ("privada", "particular") else t.title())
    ids["rede"] = rede or "Total"
    ids["localizacao"] = localizacao or "Total"
    return ids


def registros(tabela: Tabela) -> Iterator[dict]:
    for linha in tabela.linhas:
        dados = {r: v for r, v in zip(tabela.rotulos, linha) if v is not None}
        dados_cod = None
        if tabela.codigos:
            dados_cod = {c: v for c, v in zip(tabela.codigos, linha) if c and v is not None}
        yield {**identificar(linha), "dados": dados, "dados_cod": dados_cod}
