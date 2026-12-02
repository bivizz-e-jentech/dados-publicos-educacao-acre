"""DATASUS - CNES: estabelecimentos de saude do Acre, com coordenadas (retrato atual).

API aberta do Ministerio da Saude (sem chave):
  https://apidadosabertos.saude.gov.br/cnes/estabelecimentos?codigo_uf=12&limit=20&offset=N
Atencao: o significado de `offset` ja mudou (ate 11/2026 era o NUMERO DA PAGINA; depois
passou a ser a POSICAO DO REGISTRO). O coletor detecta no inicio: se offset=1 comeca no 2o
registro de offset=0, anda de 20 em 20; senao, de 1 em 1. `limit` maximo = 20.
O tipo de unidade (UBS, posto, hospital, unidade fluvial, saude indigena...) vem como codigo;
a descricao sai de /cnes/tipounidades.

E um retrato: cada execucao substitui a tabela (o historico mensal do CNES existe no FTP
do DATASUS em DBC, sem coordenadas; nao e usado aqui).

Incremental: a API nao informa data de atualizacao e o CNES e atualizado por competencia
mensal. O coletor roda no maximo uma vez por semana (intervalo_minimo_dias = 7) e, se o
conteudo baixado for igual ao da ultima carga, nao grava nada (sem_mudanca).
"""
from __future__ import annotations

import json
import time

import pandas as pd

from .base import Coletor

API = "https://apidadosabertos.saude.gov.br/cnes"
TABELA = "cnes_estabelecimento"


class ColetorCNESEstabelecimentos(Coletor):
    nome = "cnes_estabelecimentos"
    intervalo_minimo_dias = 7

    def verificar(self) -> str | None:
        return None  # a API nao informa data de atualizacao

    def baixar(self) -> list[dict]:
        tipos = {t["codigo_tipo_unidade"]: t["descricao_tipo_unidade"]
                 for t in self.get(f"{API}/tipounidades").json()["tipos_unidade"]}
        def pagina(offset: int) -> list[dict]:
            js = self.get(f"{API}/estabelecimentos",
                          params={"codigo_uf": 12, "limit": 20, "offset": offset}).json()
            return js.get("estabelecimentos", [])

        primeira, segunda = pagina(0), pagina(1)
        por_registro = (len(primeira) > 1 and len(segunda) > 0 and
                        segunda[0].get("codigo_cnes") == primeira[1].get("codigo_cnes"))
        passo = 20 if por_registro else 1
        print(f"{self.nome}: offset = {'posicao do registro' if por_registro else 'numero da pagina'}",
              flush=True)
        dados, offset, paginas = [], 0, 0
        while True:
            lote = primeira if offset == 0 else pagina(offset)
            if not lote:
                break
            dados += lote
            paginas += 1
            offset += passo
            time.sleep(0.2)
            if paginas > 2000:
                raise RuntimeError("paginacao do CNES nao terminou (mais de 40 mil registros?)")
        # a mesma unidade pode repetir entre paginas se a API mudar de novo: fica uma por CNES
        dados = list({d.get("codigo_cnes"): d for d in dados}.values())
        pagina = paginas
        for d in dados:
            d["descricao_tipo_unidade"] = tipos.get(d.get("codigo_tipo_unidade"))
        conteudo = json.dumps(sorted(dados, key=lambda d: str(d.get("codigo_cnes"))),
                              ensure_ascii=False, sort_keys=True).encode()
        self.salvar_raw("estabelecimentos_AC.json", conteudo)
        self.conteudo_igual(conteudo)
        print(f"{self.nome}: {len(dados)} estabelecimentos ({pagina} paginas)", flush=True)
        return dados

    def carregar(self, dados: list[dict]) -> int:
        df = pd.DataFrame(dados)
        df["data_coleta"] = self.data_coleta
        df.to_sql(TABELA, self.engine, schema="raw", if_exists="replace", index=False)
        return len(df)

    def validar(self, linhas: int) -> None:
        if linhas < 500:
            raise ValueError(f"so {linhas} estabelecimentos: paginacao da API mudou?")
