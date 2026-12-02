"""Portal da Transparencia do Acre - despesas (empenhos) dos orgaos de educacao.

Fonte MANUAL: o portal (transparencia.ac.gov.br/despesas) nao tem download direto nem
API publica; a exportacao e feita pela propria pagina:
  1. Despesas -> ano -> Filtro Avancado -> Lista de Filtros "Orgao" -> escolher o orgao
     (SEE - Secretaria de Estado da Educacao, Cultura e Esportes; FUNDEB - Fundo de
     Manutencao e Desenvolvimento da Educacao Basica; IEPTEC...);
  2. clicar em CSV;
  3. copiar para dados/manual/transparencia_ac_despesas/ no servidor, um arquivo por orgao e
     ano (ex.: despesas_SEE_2025.csv, despesas_FUNDEB_2025.csv).
Reexportar o ano corrente de tempos em tempos substitui o arquivo (valores liquidados e
pagos mudam ao longo do ano). O portal ja mascara CPF de pessoa fisica (6 digitos).
"""
from __future__ import annotations

import csv
import io
import re
from pathlib import Path

import pandas as pd

from .base import Coletor

PASTA = Path("dados/manual/transparencia_ac_despesas")
COLUNAS = ["ano", "orgao", "nome_credor", "cnpj_cpf", "classe_credor", "numero_empenho",
           "data_empenho", "elemento_despesa", "elemento_despesa_descricao", "fonte",
           "funcao", "funcao_descricao", "subfuncao", "subfuncao_descricao", "historico",
           "valor_empenho", "valor_liquidado", "valor_pago"]


def _valor(v) -> float | None:
    v = str(v or "").strip()
    if not v:
        return None
    return float(v.replace(".", "").replace(",", ".")) if "," in v else float(v)


class ColetorTransparenciaACDespesas(Coletor):
    nome = "transparencia_ac_despesas"

    def verificar(self) -> str | None:
        self._arquivos = sorted(PASTA.glob("*.csv"))
        if not self._arquivos:
            print(f"{self.nome}: nenhum CSV em {PASTA} (exportacao manual do portal)", flush=True)
            return "sem arquivo"
        return self.hash_bytes(b"".join(p.name.encode() + p.read_bytes() for p in self._arquivos))

    def baixar(self) -> pd.DataFrame | None:
        if not self._arquivos:
            return None
        partes = []
        for arq in self._arquivos:
            bruto = arq.read_bytes()
            for enc in ("utf-8-sig", "latin-1"):
                try:
                    texto = bruto.decode(enc)
                    break
                except UnicodeDecodeError:
                    continue
            linhas = list(csv.reader(io.StringIO(texto), delimiter=";"))
            cab = [re.sub(r"\W+", "_", c.strip().lower()) for c in linhas[0]]
            # O portal nao poe aspas no historico: um ";" dentro dele vira colunas a mais.
            # O historico e o unico texto livre e fica antes dos 3 valores finais, entao o
            # excesso e juntado de volta nele.
            i_hist = cab.index("historico") if "historico" in cab else None
            corrigidas = 0
            dados = []
            for lin in linhas[1:]:
                if not lin:
                    continue
                if len(lin) > len(cab) and i_hist is not None:
                    sobra = len(lin) - len(cab)
                    lin = lin[:i_hist] + [";".join(lin[i_hist:i_hist + sobra + 1])] \
                        + lin[i_hist + sobra + 1:]
                    corrigidas += 1
                dados.append(lin + [""] * (len(cab) - len(lin)))
            df = pd.DataFrame(dados, columns=cab)
            if corrigidas:
                print(f"{self.nome}: {arq.name}: {corrigidas} linhas com ';' no historico",
                      flush=True)
            faltam = [c for c in ("ano", "orgao", "numero_empenho", "valor_empenho")
                      if c not in df.columns]
            if faltam:
                raise ValueError(f"{arq.name}: colunas ausentes {faltam} (layout do portal mudou?)")
            df = df.reindex(columns=COLUNAS)
            df["arquivo"] = arq.name
            df["data_arquivo"] = pd.Timestamp(arq.stat().st_mtime, unit="s")
            partes.append(df)
            print(f"{self.nome}: {arq.name} -> {len(df)} empenhos", flush=True)
        return pd.concat(partes, ignore_index=True)

    def carregar(self, df: pd.DataFrame | None) -> int:
        if df is None:
            return 0
        for col in ("valor_empenho", "valor_liquidado", "valor_pago"):
            df[col] = df[col].map(_valor)
        df["data_coleta"] = self.data_coleta
        df.to_sql("transparencia_ac_despesas", self.engine, schema="raw", if_exists="replace",
                  index=False)
        return len(df)

    def validar(self, linhas: int) -> None:
        if self._arquivos and linhas <= 0:
            raise ValueError("CSVs do portal sem linhas")
