"""Portal da Transparencia (CGU): beneficios sociais pagos por municipio do Acre, por mes.

API com chave (CGU_API_KEY, header chave-api-dados). Um pedido por programa x municipio x
mes (a API exige codigoIbge). Programas e meses em que a API tem dados:
  - bolsa_familia        2013-01 .. 2021-10  (bolsa-familia-por-municipio)
  - auxilio_brasil       2021-11 .. 2023-02  (auxilio-brasil-por-municipio)
  - novo_bolsa_familia   2023-03 .. hoje     (novo-bolsa-familia-por-municipio)
  - auxilio_emergencial  2020-04 .. 2021-12  (auxilio-emergencial-por-municipio)
  - bpc                  2019-01 .. hoje     (bpc-por-municipio; BPC = idoso e pessoa com deficiencia)
Bolsa Familia -> Auxilio Brasil -> Novo Bolsa Familia e a mesma politica de transferencia de
renda: no BI, some os tres para ter a serie continua.

Incremental: um programa x mes ja carregado nao e pedido de novo. Toda noite: meses novos +
o ultimo mes de cada programa (a CGU completa meses recentes). Aos domingos: os 3 ultimos
meses. Primeira carga ~6 mil pedidos; noite comum ~50.
"""
from __future__ import annotations

import time
from datetime import date

import pandas as pd
from sqlalchemy import inspect, text

from .cgu import ColetorCGU

PROGRAMAS = {
    # programa: (endpoint, primeiro mes, ultimo mes ou None = ate hoje)
    "bolsa_familia": ("bolsa-familia-por-municipio", "201301", "202110"),
    "auxilio_brasil": ("auxilio-brasil-por-municipio", "202111", "202302"),
    "novo_bolsa_familia": ("novo-bolsa-familia-por-municipio", "202303", None),
    "auxilio_emergencial": ("auxilio-emergencial-por-municipio", "202004", "202112"),
    "bpc": ("bpc-por-municipio", "201901", None),
}
PAUSA = 0.25
TABELA = "cgu_beneficio_municipio"


def _meses(ini: str, fim: str) -> list[str]:
    a, m = int(ini[:4]), int(ini[4:])
    saida = []
    while f"{a}{m:02d}" <= fim:
        saida.append(f"{a}{m:02d}")
        a, m = (a + 1, 1) if m == 12 else (a, m + 1)
    return saida


class ColetorCGUBeneficios(ColetorCGU):
    nome = "cgu_beneficios_municipio"

    def verificar(self) -> str | None:
        super().verificar()
        with self.engine.connect() as c:
            self._municipios = [r[0] for r in c.execute(text(
                "SELECT cod_ibge FROM raw.ibge_municipios ORDER BY cod_ibge"))]
            carregados = set()
            if inspect(c).has_table(TABELA, schema="raw"):
                carregados = {(p, m) for p, m in c.execute(text(
                    f"SELECT DISTINCT programa, competencia FROM raw.{TABELA}"))}
        hoje = date.today()
        mes_atual = f"{hoje.year}{hoje.month:02d}"
        self._pendentes = []
        for prog, (_, ini, fim) in PROGRAMAS.items():
            meses = _meses(ini, fim or mes_atual)
            recentes = set(meses[-3:] if hoje.weekday() == 6 else meses[-1:])
            self._pendentes += [(prog, m) for m in meses
                                if (prog, m) not in carregados or m in recentes]
        print(f"{self.nome}: {len(self._pendentes)} programa x mes a pedir "
              f"({len(self._municipios)} municipios cada)", flush=True)
        return None

    def baixar(self):
        for prog, mes in self._pendentes:
            endpoint = PROGRAMAS[prog][0]
            linhas = []
            for mun in self._municipios:
                lote = self.get(f"https://api.portaldatransparencia.gov.br/api-de-dados/{endpoint}",
                                params={"mesAno": mes, "codigoIbge": str(mun), "pagina": 1}).json()
                for r in lote:
                    linhas.append({
                        "programa": prog, "competencia": mes, "cod_ibge": mun,
                        "tipo": (r.get("tipo") or {}).get("descricaoDetalhada"),
                        "data_referencia": r.get("dataReferencia"),
                        "valor": r.get("valor"),
                        "beneficiarios": r.get("quantidadeBeneficiados"),
                    })
                time.sleep(PAUSA)
            yield prog, mes, linhas

    def carregar(self, dados) -> int:
        total = 0
        for prog, mes, linhas in dados:
            if not linhas:   # mes ainda sem dado na API: mantem o que ja estava guardado
                continue
            with self.engine.begin() as c:
                if inspect(c).has_table(TABELA, schema="raw"):
                    c.execute(text(f"DELETE FROM raw.{TABELA} WHERE programa = :p AND competencia = :m"),
                              {"p": prog, "m": mes})
                if linhas:
                    df = pd.DataFrame(linhas)
                    df["data_coleta"] = self.data_coleta
                    df.to_sql(TABELA, c, schema="raw", if_exists="append", index=False)
            total += len(linhas)
            if mes.endswith("12") or not linhas:
                print(f"{self.nome}: {prog} {mes} -> {len(linhas)} municipios", flush=True)
        return total

    def validar(self, linhas: int) -> None:
        pass   # mes novo ainda sem dado na API nao e erro (erros de rede/HTTP ja derrubam a coleta)
