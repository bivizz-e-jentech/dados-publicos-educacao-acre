"""Sondagem de fontes publicas: testa se cada fonte responde e em que formato.

Nao baixa bases inteiras: faz uma requisicao pequena por fonte e registra
status HTTP, tipo de conteudo, tamanho, tempo e erro.

Uso (no servidor):
    docker compose run --rm coletor python -m orquestracao.sondar_fontes
Saida:
    logs/sondagem_<data>.csv  e  tabela controle.sondagem (se o banco estiver no ar)

URLs marcadas com confianca "a confirmar" sao palpites de endpoint a validar.
"""
from __future__ import annotations

import csv
import os
import time
from datetime import date, datetime, timedelta
from pathlib import Path

import httpx

hoje = date.today()
mes_passado = hoje - timedelta(days=30)
CGU_KEY = os.getenv("CGU_API_KEY", "")

# (tema, fonte, url, headers, confianca)
FONTES = [
    # --- Educacao basica ---
    ("educacao", "Inep - pagina de microdados do Censo Escolar",
     "https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/microdados/censo-escolar", {}, "alta"),
    ("educacao", "Inep - ZIP microdados Censo Escolar 2024",
     "https://download.inep.gov.br/dados_abertos/microdados_censo_escolar_2024.zip", {}, "a confirmar"),
    ("educacao", "Inep - ZIP microdados Censo Escolar 2025",
     "https://download.inep.gov.br/dados_abertos/microdados_censo_escolar_2025.zip", {}, "a confirmar"),
    ("educacao", "Inep - pagina Ideb",
     "https://www.gov.br/inep/pt-br/areas-de-atuacao/pesquisas-estatisticas-e-indicadores/ideb/resultados", {}, "a confirmar"),
    ("educacao", "Inep - pagina Indicadores Educacionais",
     "https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/indicadores-educacionais", {}, "a confirmar"),
    ("educacao", "Inep - pagina microdados Enem",
     "https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/microdados/enem", {}, "a confirmar"),
    ("educacao", "Inep - pagina microdados Saeb",
     "https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/microdados/saeb", {}, "a confirmar"),
    # --- Territorio ---
    ("territorio", "IBGE - municipios do Acre",
     "https://servicodados.ibge.gov.br/api/v1/localidades/estados/12/municipios", {}, "alta"),
    ("territorio", "IBGE - agregados SIDRA (catalogo)",
     "https://servicodados.ibge.gov.br/api/v3/agregados?assunto=70", {}, "a confirmar"),
    # --- Financiamento federal ---
    ("financiamento", "Tesouro SICONFI - entes",
     "https://apidatalake.tesouro.gov.br/ords/siconfi/tt/entes", {}, "alta"),
    ("financiamento", "Tesouro SICONFI - RREO Acre",
     "https://apidatalake.tesouro.gov.br/ords/siconfi/tt/rreo?an_exercicio=2025&nr_periodo=6"
     "&co_tipo_demonstrativo=RREO&id_ente=12", {}, "alta"),
    ("financiamento", "Tesouro - Transferencias Constitucionais (docs)",
     "https://apiapex.tesouro.gov.br/aria/v1/transferencias_constitucionais/docs", {}, "alta"),
    ("financiamento", "FNDE - pagina de dados abertos",
     "https://www.gov.br/fnde/pt-br/acesso-a-informacao/dados-abertos", {}, "alta"),
    ("financiamento", "FNDE - SIOPE arquivos analiticos",
     "https://www.gov.br/fnde/pt-br/assuntos/sistemas/siope/arquivos-dados-analiticos", {}, "alta"),
    ("financiamento", "CGU - convenios no Acre (API)",
     "https://api.portaldatransparencia.gov.br/api-de-dados/convenios?uf=AC&pagina=1",
     {"chave-api-dados": CGU_KEY}, "alta"),
    ("financiamento", "CGU - emendas parlamentares (API)",
     f"https://api.portaldatransparencia.gov.br/api-de-dados/emendas?ano={hoje.year}&pagina=1",
     {"chave-api-dados": CGU_KEY}, "alta"),
    ("financiamento", "CGU - download em lote de despesas",
     "https://portaldatransparencia.gov.br/download-de-dados/despesas", {}, "alta"),
    # --- Estado do Acre ---
    ("estado", "Portal da Transparencia do Acre",
     "https://transparencia.ac.gov.br/", {}, "alta"),
    ("estado", "Diario Oficial do Acre",
     "https://www.diario.ac.gov.br/", {}, "alta"),
    # --- SEE ---
    ("see", "Site SEE - API WordPress (posts)",
     "https://see.ac.gov.br/wp-json/wp/v2/posts?per_page=1", {}, "a confirmar"),
    ("see", "Site SEE - RSS",
     "https://see.ac.gov.br/feed/", {}, "a confirmar"),
    ("see", "Agencia de Noticias do Acre - API WordPress",
     "https://agencia.ac.gov.br/wp-json/wp/v2/posts?per_page=1", {}, "a confirmar"),
    # --- Contratacoes e obras ---
    ("contratacoes", "PNCP - contratacoes publicadas no Acre",
     "https://pncp.gov.br/api/consulta/v1/contratacoes/publicacao"
     f"?dataInicial={mes_passado:%Y%m%d}&dataFinal={hoje:%Y%m%d}"
     "&codigoModalidadeContratacao=6&uf=AC&pagina=1", {}, "a confirmar"),
    ("contratacoes", "PNCP - contratos da SEE (unidade 14 do Estado do Acre)",
     "https://pncp.gov.br/api/consulta/v1/contratos"
     f"?dataInicial={mes_passado:%Y%m%d}&dataFinal={hoje:%Y%m%d}"
     "&cnpjOrgao=63606479000124&codigoUnidadeAdministrativa=14&pagina=1&tamanhoPagina=10", {}, "a confirmar"),
    ("transferencias", "Transferegov - data de atualizacao (transferencias especiais)",
     "https://api-publica.transferegov.gestao.gov.br/especiais/data-atualizacao", {}, "a confirmar"),
    ("transferencias", "Transferegov - planos fundo a fundo com recebedor no Acre",
     "https://api-publica.transferegov.gestao.gov.br/fundoafundo/planos-acao?uf_ente_recebedor_plano_acao=AC&pagina=1&tamanho_da_pagina=1",
     {}, "a confirmar"),
    ("obras", "ObrasGov - data de atualizacao da API publica",
     "https://api-publica.obrasgov.gestao.gov.br/obras/data-atualizacao", {}, "a confirmar"),
    ("obras", "ObrasGov - projetos de investimento no Acre (API publica)",
     "https://api-publica.obrasgov.gestao.gov.br/obras/projeto-investimento?uf_principal=AC&pagina=1&tamanho_da_pagina=1",
     {}, "a confirmar"),
    ("noticias", "Agencia de Noticias do Acre - categoria Educacao (API REST)",
     "https://agencia.ac.gov.br/wp-json/wp/v2/posts?categories=19&per_page=1&_fields=id,date", {}, "a confirmar"),
]


def sondar(cliente: httpx.Client, url: str, headers: dict) -> dict:
    inicio = time.perf_counter()
    try:
        # stream: le no maximo 64 KB, para nao baixar ZIPs inteiros
        with cliente.stream("GET", url, headers=headers) as r:
            amostra = b""
            for bloco in r.iter_bytes():
                amostra += bloco
                if len(amostra) >= 65536:
                    break
            return {
                "status": r.status_code,
                "tipo": r.headers.get("content-type", ""),
                "tamanho_declarado": r.headers.get("content-length", ""),
                "url_final": str(r.url),
                "amostra": amostra[:200].decode("utf-8", "replace").replace("\n", " "),
                "erro": "",
                "segundos": round(time.perf_counter() - inicio, 2),
            }
    except Exception as exc:  # noqa: BLE001
        return {"status": "", "tipo": "", "tamanho_declarado": "", "url_final": "",
                "amostra": "", "erro": f"{type(exc).__name__}: {exc}"[:300],
                "segundos": round(time.perf_counter() - inicio, 2)}


def main() -> None:
    Path("logs").mkdir(exist_ok=True)
    saida = Path("logs") / f"sondagem_{datetime.now():%Y%m%d_%H%M}.csv"
    linhas = []
    with httpx.Client(timeout=30, follow_redirects=True,
                      headers={"User-Agent": "dados-educacao-acre/1.0 (sondagem)"}) as cli:
        for tema, fonte, url, headers, confianca in FONTES:
            if "chave-api-dados" in headers and not CGU_KEY:
                res = {"status": "", "tipo": "", "tamanho_declarado": "", "url_final": "",
                       "amostra": "", "erro": "CGU_API_KEY vazia no .env", "segundos": 0}
            else:
                res = sondar(cli, url, headers)
            ok = res["status"] == 200
            print(f"[{'OK ' if ok else 'XX '}] {res['status'] or '---'} {fonte} "
                  f"({res['tipo'][:40]}) {res['erro']}")
            linhas.append({"tema": tema, "fonte": fonte, "confianca": confianca, "url": url, **res})

    with saida.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(linhas[0].keys()))
        w.writeheader()
        w.writerows(linhas)
    print(f"\nRelatorio: {saida}")

    # Grava tambem no banco, se disponivel
    try:
        import pandas as pd
        from coletores.db import engine
        df = pd.DataFrame(linhas)
        df["data_sondagem"] = datetime.now()
        df.to_sql("sondagem", engine(), schema="controle", if_exists="append", index=False)
        print("Gravado em controle.sondagem")
    except Exception as exc:  # noqa: BLE001
        print(f"(banco indisponivel, so CSV: {exc})")


if __name__ == "__main__":
    main()
