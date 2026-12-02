"""Rotina diaria: roda os coletores, guarda o historico de versoes do raw
(orquestracao/historico.py), depois o SQL das camadas staging e analitico.

Uso:
    docker compose run --rm coletor                       # tudo
    docker compose run --rm coletor python -m orquestracao.executar ibge_municipios
    docker compose run --rm coletor python -m orquestracao.executar repescagem
    docker compose run --rm coletor python -m orquestracao.executar pncp

repescagem: roda de novo so os coletores cuja ultima execucao deu erro (APIs do governo que
ficam fora do ar de madrugada, como PNCP e ObrasGov). Agendada para o meio-dia (crontab.txt).
Se algum se recuperar, roda o historico e o SQL; se nenhum falhou, termina sem tocar no banco.

pncp: so os coletores do PNCP (contratacoes e contratos), em horario proprio (06:00, crontab.txt).
A API do PNCP fica fora do ar de madrugada (503 quase toda noite entre 02h e 03h) e e lenta (30 a
70 s por pagina; contratos levam ~30 min no incremental e 1-2 h na revarredura de domingo). Por
isso eles nao entram na rotina noturna. Depois da coleta roda historico e SQL (o SQL das fontes
sem mudanca e pulado).

Pular SQL sem mudanca: arquivo com as linhas "-- fontes: raw.x" e "-- gera: analitico.y" no
cabecalho so roda se a assinatura mudou: hash do arquivo + hash das funcoes de staging + ultima
mudanca de cada fonte no historico.versao (conteudo, nao data de carga). A assinatura da ultima
execucao boa fica em controle.sql_execucao. SQL_SEM_PULAR=1 forca tudo.
"""
from __future__ import annotations

import hashlib
import logging
import os
import re
import sys
import time
from pathlib import Path

from sqlalchemy import text

from coletores.db import engine
from orquestracao import geo_escolas, historico
from coletores.cgu import ColetorCGUConvenios, ColetorCGUEmendas
from coletores.cgu_beneficios import ColetorCGUBeneficios
from coletores.cgu_transferencias import ColetorCGUTransferenciasEducacao
from coletores.cnes import ColetorCNESEstabelecimentos
from coletores.anatel import ColetorAnatelDensidade
from coletores.geo import (ColetorFUNAI, ColetorIBGECNEFE, ColetorIBGEMalhas,
                           ColetorMMAUnidadesConservacao, ColetorOSMAcre)
from coletores.ibge import ColetorIBGEMunicipios
from coletores.ibge_sidra import ColetorIBGESidra
from coletores.inep import ColetorInepCensoEscolar
from coletores.inep_catalogo import ColetorInepCatalogoEscolas
from coletores.inep_saeb import ColetorInepSaeb
from coletores.inep_alfabetizacao import ColetorInepAlfabetizacao
from coletores.mec_escolas_conectadas import ColetorMECEscolasConectadas
from coletores.inep_indicadores import ColetorInepIdeb, ColetorInepIndicadores
from coletores.inep_pnd import ColetorInepPND
from coletores.inep_inse import ColetorInepINSE
from coletores.inpe_queimadas import ColetorINPEQueimadas
from coletores.obrasgov import ColetorObrasGov
from coletores.pncp import ColetorPNCPEducacao
from coletores.pncp_contratos import ColetorPNCPContratos
from coletores.agencia_noticias import ColetorAgenciaNoticias
from coletores.see_noticias import ColetorSEENoticias
from coletores.siconfi import ColetorSiconfiEducacao
from coletores.sinasc import ColetorSINASC
from coletores.siope import ColetorSiopeIndicadores
from coletores.tesouro import ColetorTesouroTransferencias
from coletores.transparencia_ac import ColetorTransparenciaACDespesas
from coletores.transferegov import ColetorTransferegov

# Ordem de execucao. Novos coletores entram aqui.
# Coletores do PNCP: so no modo "pncp" (horario proprio) e na repescagem; fora da rotina noturna.
COLETORES_PNCP = [ColetorPNCPEducacao, ColetorPNCPContratos]
COLETORES = [
    ColetorIBGEMunicipios,
    ColetorCGUConvenios,
    ColetorCGUEmendas,
    ColetorInepCensoEscolar,
    ColetorTesouroTransferencias,
    ColetorSiconfiEducacao,
    ColetorSiopeIndicadores,
    ColetorInepIndicadores,
    ColetorInepIdeb,
    # bloco 2
    ColetorCGUTransferenciasEducacao,
    ColetorObrasGov,
    ColetorPNCPEducacao,
    ColetorPNCPContratos,      # depois das contratacoes: usa as unidades de educacao delas
    ColetorTransferegov,
    # bloco 3
    ColetorIBGESidra,
    ColetorInepCatalogoEscolas,
    ColetorInepSaeb,
    # bloco 4
    ColetorSEENoticias,
    ColetorAgenciaNoticias,
    ColetorTransparenciaACDespesas,
    # bloco 5 (setores adjacentes), lote 1
    ColetorInepINSE,
    ColetorCNESEstabelecimentos,
    ColetorSINASC,
    ColetorINPEQueimadas,
    ColetorCGUBeneficios,
    # bloco 5, lote 2 (geografico; distancias calculadas em orquestracao/geo_escolas.py)
    ColetorIBGEMalhas,
    ColetorIBGECNEFE,
    ColetorOSMAcre,
    ColetorFUNAI,
    # bloco 5, lote 3
    ColetorMMAUnidadesConservacao,
    ColetorAnatelDensidade,
    # indicadores de alfabetizacao (CNCA), conectividade e PND
    ColetorInepAlfabetizacao,
    ColetorMECEscolasConectadas,
    ColetorInepPND,
]

PASTAS_SQL = [Path("sql/staging"), Path("sql/analitico")]


CABECALHO_SQL = re.compile(r"^--\s*(fontes|gera):\s*(.+)$", re.M)
FUNCOES_STAGING = Path("sql/staging/000_funcoes.sql")


def assinatura_sql(conn, sql: str) -> tuple[str | None, list[str]]:
    """Assinatura de um arquivo com cabecalho fontes/gera, ou None se ele tem de rodar sempre
    (sem cabecalho, fonte fora do historico ou tabela de saida ausente)."""
    meta: dict[str, list[str]] = {}
    for chave, valor in CABECALHO_SQL.findall(sql):
        meta.setdefault(chave, []).extend(valor.split())
    if not meta.get("fontes") or not meta.get("gera"):
        return None, []
    partes = [hashlib.md5(sql.encode()).hexdigest(),
              hashlib.md5(FUNCOES_STAGING.read_bytes()).hexdigest()]
    for fonte in meta["fontes"]:
        esquema, _, tabela = fonte.partition(".")
        if esquema != "raw":
            return None, []
        marca = conn.execute(text(
            "SELECT max(greatest(incluido_em, removido_em))::text FROM historico.versao WHERE tabela = :t"),
            {"t": tabela}).scalar()
        if marca is None:
            return None, []
        partes.append(f"{fonte}={marca}")
    if any(conn.execute(text("SELECT to_regclass(:t)"), {"t": t}).scalar() is None for t in meta["gera"]):
        return None, []
    return "|".join(partes), meta["fontes"]


def rodar_sql(eng=None, pastas=PASTAS_SQL, prefixo: str = "") -> list[str]:
    """Roda cada arquivo em sua transacao. Um arquivo com erro (ex.: tabela raw
    ainda nao carregada, layout de planilha mudado) e registrado e os demais seguem; as
    tabelas desse arquivo ficam como estavam. Arquivo com cabecalho fontes/gera e pulado se a
    assinatura nao mudou (ver docstring do modulo). Retorna os que falharam."""
    eng = eng or engine()
    pular = os.getenv("SQL_SEM_PULAR") != "1"
    with eng.begin() as conn:
        conn.execute(text("""CREATE TABLE IF NOT EXISTS controle.sql_execucao (
            arquivo text PRIMARY KEY, assinatura text NOT NULL,
            executado_em timestamptz NOT NULL DEFAULT now())"""))
    falhas = []
    for pasta in pastas:
        for arquivo in sorted(pasta.glob("*.sql")):
            sql = arquivo.read_text(encoding="utf-8")
            nome = prefixo + arquivo.as_posix()
            with eng.connect() as conn:
                assinatura, fontes = assinatura_sql(conn, sql)
                anterior = conn.execute(text(
                    "SELECT assinatura FROM controle.sql_execucao WHERE arquivo = :a"), {"a": nome}).scalar()
            if pular and assinatura and assinatura == anterior:
                logging.info("SQL pulado (fonte sem mudanca: %s): %s", ", ".join(fontes), nome)
                continue
            logging.info("SQL: %s", nome)
            try:
                with eng.begin() as conn:
                    # cursor sem parametros: '%' do ILIKE nao e tratado como placeholder
                    conn.connection.cursor().execute(sql)
                    if assinatura:
                        conn.execute(text("""
                            INSERT INTO controle.sql_execucao (arquivo, assinatura) VALUES (:a, :s)
                            ON CONFLICT (arquivo) DO UPDATE SET assinatura = excluded.assinatura,
                                                                executado_em = now()"""),
                                     {"a": nome, "s": assinatura})
            except Exception:  # noqa: BLE001
                logging.exception("SQL com erro: %s", nome)
                falhas.append(prefixo + arquivo.name)
    return falhas


def coletores_com_falha() -> list[str]:
    """Coletores cuja ultima execucao terminou em erro."""
    with engine().connect() as c:
        return [r[0] for r in c.execute(text("""
            SELECT coletor FROM (
                SELECT DISTINCT ON (coletor) coletor, status FROM controle.execucao
                WHERE status <> 'rodando' ORDER BY coletor, inicio DESC) u
            WHERE status = 'erro'"""))]


def main(filtro: list[str]) -> int:
    Path("logs").mkdir(exist_ok=True)
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s %(message)s",
        handlers=[logging.StreamHandler(), logging.FileHandler("logs/coleta.log", encoding="utf-8")],
    )
    modo_pncp = filtro == ["pncp"]
    if modo_pncp:
        filtro = [cls.nome for cls in COLETORES_PNCP]

    repescagem = filtro == ["repescagem"]
    if repescagem:
        nomes = {cls.nome for cls in COLETORES}
        filtro = [n for n in coletores_com_falha() if n in nomes]
        logging.info("Repescagem: %s", filtro or "nenhum coletor com falha")
        if not filtro:
            return 0

    resultados = {}
    for cls in COLETORES:
        if filtro and cls.nome not in filtro:
            continue
        if not filtro and cls in COLETORES_PNCP:
            continue   # rotina noturna: o PNCP tem horario proprio (modo pncp)
        resultados[cls.nome] = cls().executar()

    # Segunda passada: APIs do governo ficam fora do ar por algumas horas de madrugada (503).
    # Quem falhou tenta de novo no fim da rodada (os coletores sao incrementais: e seguro).
    falharam = [cls for cls in COLETORES if resultados.get(cls.nome) == "erro"]
    if falharam:
        espera = int(os.getenv("SEGUNDA_TENTATIVA_ESPERA_MIN", "15"))
        logging.info("Segunda tentativa em %s min: %s", espera, [c.nome for c in falharam])
        time.sleep(espera * 60)
        for cls in falharam:
            resultados[cls.nome] = cls().executar()

    if repescagem and "ok" not in resultados.values():
        logging.info("Repescagem: nenhum coletor se recuperou; SQL nao roda. Resumo: %s", resultados)
        return 1

    if modo_pncp and "ok" not in resultados.values():
        logging.info("PNCP: nada novo ou API fora do ar; SQL nao roda. Resumo: %s", resultados)
        return 1 if "erro" in resultados.values() else 0

    # historico: antes do SQL, para o analitico ja enxergar o que saiu da fonte hoje
    if not filtro or resultados or "historico" in filtro:
        resultados["historico"] = historico.main()

    falhas = [n for n, s in resultados.items() if s == "erro"]
    # O SQL roda mesmo com falha pontual: as tabelas da fonte que falhou
    # continuam com a ultima carga boa.
    falhas_sql = rodar_sql()
    # etapa geografica por escola: depende das tabelas analiticas (dim_escola, CNES, focos)
    if not filtro or "geo_escolas" in filtro:
        resultados["geo_escolas"] = geo_escolas.main()
        if resultados["geo_escolas"] == "erro":
            falhas.append("geo_escolas")

    logging.info("Resumo: %s | SQL com erro: %s", resultados, falhas_sql or "nenhum")
    return 1 if falhas or falhas_sql else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
