"""Inep - Prova Nacional Docente (PND): candidatos que fizeram a prova no Acre.

Fonte: microdados da PND (um .rar por edicao; a primeira e 2025):
  https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/microdados/pnd
A PND avalia quem quer ser professor (concluintes de licenciatura inscritos pelo Enade e
demais participantes); as redes podem usa-la na selecao de docentes.

Arquivo principal (arq1): um registro por inscrito, anonimo - area da prova (CO_GRUPO,
licenciatura), municipio onde fez a prova, tipo de inscricao, presenca, proficiencia (TRI) e
notas. Guarda so quem fez a prova no Acre, sem os vetores de respostas. Os demais arquivos
(sexo, idade, questionario) nao se ligam ao arq1 (nao ha identificador comum): ficam de fora.
As descricoes dos codigos (area, presenca, inscricao) vem do dicionario do proprio pacote.
"""
from __future__ import annotations

import re
import subprocess
import tempfile
from pathlib import Path

import pandas as pd
from sqlalchemy import inspect, text

from .inep import InepBase

PAGINA = "https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/microdados/pnd"
TABELA = "inep_pnd"
TABELA_DIC = "inep_pnd_dicionario"
COLUNAS = ["NU_ANO", "CO_GRUPO", "CO_MUNICIPIO_PROVA", "SG_UF_MUNICIPIO_PROVA", "TP_INSCRICAO_PND",
           "IN_REAPLICACAO", "TP_PRES", "TP_SIT_DISC", "PROFICIENCIA", "NT_OBJ", "NT_DIS", "NT_GER",
           "QT_ACERTOS"]
VARIAVEIS_DIC = ("CO_GRUPO", "TP_INSCRICAO_PND", "TP_PRES", "TP_SIT_DISC", "IN_REAPLICACAO")


class ColetorInepPND(InepBase):
    nome = "inep_pnd"

    def verificar(self) -> str | None:
        html = self.get(PAGINA).text
        links = sorted(set(re.findall(
            r'https?://download\.inep\.gov\.br/[^"\'<> ]*microdados_pnd_(\d{4})[^"\'<> ]*\.(?:rar|zip)', html)))
        urls = sorted(set(re.findall(
            r'(https?://download\.inep\.gov\.br/[^"\'<> ]*microdados_pnd_\d{4}[^"\'<> ]*\.(?:rar|zip))', html)))
        if not urls:
            raise ValueError("nenhum arquivo de microdados da PND na pagina")
        carregados = {}
        if inspect(self.engine).has_table(TABELA, schema="raw"):
            with self.engine.connect() as c:
                carregados = dict(c.execute(text(
                    f"SELECT DISTINCT arquivo, assinatura_arquivo FROM raw.{TABELA}")).all())
        self._pendentes = []
        for url in urls:
            sig = self.assinatura_remota(url)
            if carregados.get(url) != sig:
                ano = int(re.search(r"microdados_pnd_(\d{4})", url).group(1))
                self._pendentes.append((ano, url, sig))
        print(f"{self.nome}: edicoes {links}; {len(self._pendentes)} a carregar", flush=True)
        return None if self._pendentes else "sem edicoes novas"

    @staticmethod
    def _dicionario(caminho: Path) -> pd.DataFrame:
        """Codigos e descricoes das variaveis categoricas, lidos da aba de variaveis. A linha da
        variavel traz a 1a categoria; as demais vem nas linhas seguintes, com a 1a coluna vazia."""
        linhas = []
        for _, df in pd.read_excel(caminho, sheet_name=None, header=None, dtype=str).items():
            atual = None
            for _, lin in df.iterrows():
                primeira = lin.iloc[0]
                if pd.notna(primeira) and str(primeira).strip():
                    nome = str(primeira).strip()
                    atual = nome if nome in VARIAVEIS_DIC else None
                if atual is None:
                    continue
                texto = "\n".join(str(x) for x in lin.iloc[1:].dropna())
                for cod, desc in re.findall(r"(?:^|\n|;\s*)\s*(\d+)\s*[-=]\s*([^\n;]+)", texto):
                    linhas.append({"variavel": atual, "codigo": cod.strip(),
                                   "descricao": desc.strip(" .*")})
        return pd.DataFrame(linhas).drop_duplicates(["variavel", "codigo"])

    def baixar(self):
        for ano, url, sig in self._pendentes:
            pacote = self.pasta_raw / url.rsplit("/", 1)[-1]
            self.baixar_arquivo(url, pacote)
            membros = subprocess.run(["bsdtar", "-tf", str(pacote)], capture_output=True,
                                     text=True, check=True).stdout.splitlines()
            principal = next(m for m in membros if re.search(r"pnd_arq1\.(txt|csv)$", m, re.I))
            dicionario = next(m for m in membros
                              if m.lower().endswith(".xlsx") and "dicion" in m.lower())
            with tempfile.TemporaryDirectory() as tmp:
                subprocess.run(["bsdtar", "-xf", str(pacote), "-C", tmp, principal, dicionario],
                               check=True)
                partes = []
                for bloco in pd.read_csv(Path(tmp) / principal, sep=";", dtype=str,
                                         encoding="latin-1", usecols=COLUNAS, chunksize=200_000):
                    partes.append(bloco[bloco["SG_UF_MUNICIPIO_PROVA"].str.strip() == "AC"])
                df = pd.concat(partes, ignore_index=True)
                dic = self._dicionario(Path(tmp) / dicionario)
            df.columns = [c.lower() for c in df.columns]
            df["ano_arquivo"] = ano
            df["arquivo"] = url
            df["assinatura_arquivo"] = sig
            dic["ano_arquivo"] = ano
            print(f"{self.nome}: {ano} -> {len(df)} inscritos com prova no Acre; "
                  f"dicionario com {len(dic)} codigos", flush=True)
            yield ano, df, dic

    def carregar(self, dados) -> int:
        total = 0
        for ano, df, dic in dados:
            df["data_coleta"] = self.data_coleta
            dic["data_coleta"] = self.data_coleta
            with self.engine.begin() as c:
                for tabela in (TABELA, TABELA_DIC):
                    if inspect(c).has_table(tabela, schema="raw"):
                        c.execute(text(f"DELETE FROM raw.{tabela} WHERE ano_arquivo = :a"), {"a": ano})
                df.to_sql(TABELA, c, schema="raw", if_exists="append", index=False)
                dic.to_sql(TABELA_DIC, c, schema="raw", if_exists="append", index=False)
            total += len(df)
        return total

    def validar(self, linhas: int) -> None:
        if self._pendentes and linhas < 1000:
            raise ValueError(f"poucos inscritos do Acre na PND: {linhas}")
