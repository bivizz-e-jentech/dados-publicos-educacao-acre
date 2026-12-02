"""Historico de versoes do raw: o que entra no banco nunca e apagado.

Os coletores deixam o raw igual a fonte (trocam a tabela ou apagam e regravam uma parte),
entao uma obra que o ObrasGov remove, uma despesa corrigida ou uma licitacao que muda de
situacao somem do raw. Esta etapa roda logo depois dos coletores e guarda tudo em
historico.versao (estrutura e protecao em orquestracao/historico.sql):

  - linha nova ou alterada  -> entra como nova versao (incluido_em = esta execucao);
  - linha que sumiu do raw  -> a versao fica, so recebe removido_em.

Uma linha e identificada pelo conteudo inteiro (md5 do JSONB, sem data_coleta); linhas
identicas sao numeradas (ocorrencia 1, 2...) para nao perder contagem (ex.: SINASC).

Campos instaveis: algumas fontes devolvem um campo diferente a cada consulta sem o dado
mudar. Esses campos ficam fora do hash (NORMALIZAR), mas continuam guardados em `dados`.

Trava de seguranca: se o raw de uma tabela ficar com menos da metade das linhas ativas no
historico (coletor quebrado, tabela recriada vazia), as novas entram mas nada e marcado
como removido; o aviso fica no log.

Uso isolado:
    docker compose run --rm coletor python -m orquestracao.historico
"""
from __future__ import annotations

import logging
import os
from datetime import datetime
from pathlib import Path

from sqlalchemy import text

from coletores.db import engine

log = logging.getLogger("historico")
ULTIMA_CONTAGEM = {"novas": 0, "removidas": 0}   # da ultima execucao de main()
ESTRUTURA = Path(__file__).with_name("historico.sql")
LIMIAR_REMOCAO = 0.5

# (rotulo, conexao, concede leitura do historico ao usuario de leitura do BI)
BANCOS = [
    (os.getenv("PG_DB", "dados_publicos"), engine, True),
]

# Expressao SQL sobre `d` (a linha em JSONB) usada SO no hash. Sem entrada: hash da linha toda.
NORMALIZAR = {
    # ObrasGov: subTipos[].idTipo alterna a cada consulta para o mesmo subtipo (24/25, 4/39,
    # 30/37...): em 19/11/2026, ~100 obras "mudavam" so por isso entre duas coletas.
    "obrasgov_projetos": ("jsonb_set(d, '{subTipos}', (SELECT coalesce(jsonb_agg(x - 'idTipo'), "
                          "'[]'::jsonb) FROM jsonb_array_elements(d->'subTipos') x))"),
}


def preparar(conn, leitura: bool = False) -> None:
    """Cria/atualiza o historico e as travas no banco da conexao. `leitura` concede SELECT
    do historico ao usuario de leitura do BI."""
    conn.execute(text("SELECT set_config('dados.historico_leitura', :v, true)"),
                 {"v": "on" if leitura else "off"})
    # cursor sem parametros: o arquivo tem varios comandos e blocos $$
    conn.connection.cursor().execute(ESTRUTURA.read_text(encoding="utf-8"))


def versionar(conn, tabela: str, momento: datetime, origem: str | None = None) -> tuple[int, int]:
    """Compara o conteudo atual de `origem` (padrao raw.<tabela>) com as versoes ativas de
    `tabela` no historico. Retorna (versoes novas, versoes marcadas como removidas)."""
    origem = origem or f'raw."{tabela}"'
    chave = NORMALIZAR.get(tabela, "d")
    conn.execute(text(f"""
        CREATE TEMP TABLE _atual ON COMMIT DROP AS
        SELECT hash, row_number() OVER (PARTITION BY hash)::int AS ocorrencia, dados
        FROM (SELECT md5(({chave})::text) AS hash, d AS dados
              FROM (SELECT to_jsonb(t) - 'data_coleta' AS d FROM {origem} t) s) s2"""))
    conn.execute(text("CREATE INDEX ON _atual (hash, ocorrencia)"))
    conn.execute(text("ANALYZE _atual"))

    n_atual = conn.execute(text("SELECT count(*) FROM _atual")).scalar_one()
    n_ativas = conn.execute(text(
        "SELECT count(*) FROM historico.versao WHERE tabela = :t AND removido_em IS NULL"),
        {"t": tabela}).scalar_one()

    novas = conn.execute(text("""
        INSERT INTO historico.versao (tabela, hash, ocorrencia, dados, incluido_em)
        SELECT :t, a.hash, a.ocorrencia, a.dados, :m
        FROM _atual a
        WHERE NOT EXISTS (SELECT 1 FROM historico.versao v
                          WHERE v.tabela = :t AND v.removido_em IS NULL
                            AND v.hash = a.hash AND v.ocorrencia = a.ocorrencia)"""),
        {"t": tabela, "m": momento}).rowcount

    if n_ativas and n_atual < n_ativas * LIMIAR_REMOCAO:
        log.warning("historico: %s tem %s linhas no raw e %s ativas no historico; "
                    "remocoes NAO marcadas (confira o coletor)", tabela, n_atual, n_ativas)
        return novas, 0

    removidas = conn.execute(text("""
        UPDATE historico.versao v SET removido_em = :m
        WHERE v.tabela = :t AND v.removido_em IS NULL
          AND NOT EXISTS (SELECT 1 FROM _atual a
                          WHERE a.hash = v.hash AND a.ocorrencia = v.ocorrencia)"""),
        {"t": tabela, "m": momento}).rowcount
    return novas, removidas


def main() -> str:
    """Versiona o raw (BANCOS) no historico.versao. Registra em controle.execucao
    (coletor = 'historico')."""
    eng = engine()
    momento = datetime.now().replace(microsecond=0)
    registro = "historico"
    with eng.begin() as c:
        exec_id = c.execute(text("INSERT INTO controle.execucao (coletor) VALUES (:r) "
                                 "RETURNING id"), {"r": registro}).scalar_one()
    try:
        total_novas = total_removidas = 0
        falhas = []
        por_banco = []
        for rotulo, obter, leitura in BANCOS:
            try:
                eng_banco = obter()
                with eng_banco.begin() as c:
                    preparar(c, leitura)
                    tabelas = c.execute(text(
                        "SELECT tablename FROM pg_tables WHERE schemaname = 'raw' "
                        "AND tablename NOT LIKE '\\_%' ORDER BY 1")).scalars().all()
            except Exception:  # noqa: BLE001
                log.exception("historico: erro ao preparar o banco %s", rotulo)
                falhas.append(rotulo)
                continue
            por_banco.append(f"{rotulo}: {len(tabelas)}")
            for tabela in tabelas:
                try:
                    with eng_banco.begin() as c:
                        novas, removidas = versionar(c, tabela, momento)
                except Exception:  # noqa: BLE001
                    log.exception("historico: erro em %s.raw.%s", rotulo, tabela)
                    falhas.append(f"{rotulo}.{tabela}")
                    continue
                total_novas += novas
                total_removidas += removidas
                if novas or removidas:
                    log.info("historico: %s.raw.%s -> %s versoes novas, %s removidas da fonte",
                             rotulo, tabela, novas, removidas)
        ULTIMA_CONTAGEM.update(novas=total_novas, removidas=total_removidas)
        msg = (f"tabelas por banco ({'; '.join(por_banco)}); {total_novas} versoes novas; "
               f"{total_removidas} removidas da fonte" + (f"; erro em {falhas}" if falhas else ""))
        log.info("historico: %s", msg)
        status = "erro" if falhas else "ok"
        with eng.begin() as c:
            c.execute(text("UPDATE controle.execucao SET status=:s, linhas=:n, fim=now(), "
                           "mensagem=:m WHERE id=:id"),
                      {"s": status, "n": total_novas, "m": msg[:2000], "id": exec_id})
        return status
    except Exception as exc:  # noqa: BLE001
        log.exception("historico: erro")
        with eng.begin() as c:
            c.execute(text("UPDATE controle.execucao SET status='erro', fim=now(), mensagem=:m "
                           "WHERE id=:id"), {"m": str(exc)[:2000], "id": exec_id})
        return "erro"


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
    raise SystemExit(0 if main() == "ok" else 1)
