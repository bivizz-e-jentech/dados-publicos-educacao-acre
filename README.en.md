# Public education data for Acre, Brazil

[Versão em português](README.md)

A data platform that brings together, in PostgreSQL, the open data available on education in the
state of Acre, Brazil: about 30 official sources (Inep, IBGE, National Treasury, FNDE, CGU, the
national procurement portal PNCP, ObrasGov, DATASUS, INPE, Anatel, the Ministry of Education and
the state transparency portal), collected daily, versioned and modeled as a star schema ready for
Power BI.

It started from a familiar problem in public education departments: the data exists, but it is
scattered across dozens of portals, each with its own format, update frequency and failure modes.
Crossing school performance (Ideb) with school infrastructure, spending per student with federal
transfers, or dropout rates with income and distance to the nearest health unit used to take weeks
of spreadsheets. Here it is a query.

| | |
|---|---|
| Sources | ~30 agencies, 32 collectors |
| History | from 2010 for most sources |
| Analytical model | 37 tables (dimensions and facts), 749 columns, all documented in the database |
| Version history | over 1.1 million row versions kept; nothing that comes in is ever deleted |
| Schedule | daily, 40 to 60 min, incremental; automatic retry run at noon |
| Stack | Python 3.12, PostgreSQL 18, Docker Compose, SQL, cron |

Code, SQL and detailed docs are in Portuguese; table and column names follow the Brazilian
sources (e.g. `fato_censo_escola` = school census fact table).

## Contents

1. [Architecture](#1-architecture)
2. [Engineering decisions](#2-engineering-decisions)
3. [What you can analyze](#3-what-you-can-analyze)
4. [Running it](#4-running-it)
5. [Documentation](#5-documentation)
6. [Authors](#6-authors)

---

## 1. Architecture

```mermaid
flowchart LR
    subgraph Sources["~30 public sources"]
        F1[REST APIs<br/>PNCP, CGU, ObrasGov,<br/>Transferegov, CNES]
        F2[Files and FTP<br/>Inep, DATASUS, FNDE,<br/>Treasury, IBGE, INPE]
        F3[Manual exports<br/>state portal, Inep catalog]
    end
    Sources --> COL[Python collectors<br/>daily Docker job]
    subgraph PG["PostgreSQL 18"]
        RAW[(raw<br/>exact copy of the source)] --> HIS[(historico<br/>every version of every row)]
        RAW --> STG[(staging<br/>cleaning functions)]
        STG --> ANA[(analitico<br/>star schema)]
        HIS --> ANA
        ANA --> CAT[(catalogo<br/>live data dictionary)]
    end
    COL --> RAW
    COL --> GEO[Geo step<br/>shapely + rapidfuzz]
    GEO --> ANA
    ANA -->|read-only user| BI[Power BI / Superset]
```

| Layer | What it holds |
|---|---|
| `raw` | an exact copy of each source as it is today; never corrected in place |
| `historico` | every version of every row that ever passed through `raw`, with when it appeared and when it left; protected against deletion by the database itself |
| `staging` | SQL cleaning functions (text, numbers, dates, keys) |
| `analitico` | dimensions (`dim_*`) and facts (`fato_*`) for BI, fully rebuilt on every run |
| `catalogo` | description, grain, source, frequency and status of every table and column in `analitico` |
| `controle` | run log, source signatures and SQL signatures |

The daily routine (`orquestracao/executar.py`) has four steps: **collect** (each collector asks
its source whether anything changed and downloads only what is new), **history** (versions
`raw`), **SQL** (rebuilds `analitico`, file by file) and **geo** (school coordinates and
distances).

---

## 2. Engineering decisions

**Truly incremental, source by source.** Each collector uses whatever the source offers to detect
change: the API's last-update date (ObrasGov, Transferegov), ETag and size of files (School
Census, Saeb), only new months or bimesters (SICONFI, CGU), records edited since the last run
(PNCP, news) or, when the source tells nothing, a hash of the content. With no change, the
collector exits without touching the database.

**Nothing is deleted, and the database enforces it.** Government portals fix and remove records:
a construction project disappears from ObrasGov, an expense is reversed, a tender changes status.
`raw` mirrors today's source, and a history step stores each distinct row as JSONB with
`incluido_em` / `removido_em`. Row triggers, statement triggers and event triggers block
`DELETE`, content `UPDATE`, `TRUNCATE`, `DROP` and `ALTER` on the `historico` schema for every
user, including the database owner. If a broken collector brings less than half of the rows,
nothing is marked as removed.

**SQL that does not run for nothing.** Heavy `analitico` files declare in their header which
`raw` tables they depend on. Before running one, the orchestrator builds a signature from the
file hash, the staging functions hash and the last content change of each source in the history.
If nothing changed, the file is skipped, which cut about 13 minutes from the daily run.

**Isolated failures, automatic recovery.** Each collector and each SQL file runs on its own; a
failure keeps the last good load and the dashboards stay up. Network errors, 429 and 5xx get up
to 5 retries with backoff; whatever still fails is retried at the end of the run, and a noon
retry run catches APIs that go down overnight (PNCP returns 503 almost every night between 2 and
3 a.m., so it got its own time slot).

**Unstable sources handled one by one.** The old ObrasGov API paginated without a stable order
(projects vanished and came back between sweeps); the CNES API changed the meaning of `offset`
without notice; Inep and FUNAI don't send their intermediate certificate; gov.br rejects `HEAD`.
Each case has a fix in its collector and is documented.

**A data dictionary that doesn't go stale.** Every table and column in `analitico` is described
in SQL (`995_dicionario.sql`), stored as database `COMMENT`s (visible in Power BI and DBeaver) and
used to generate the [catalog](docs/CATALOGO_DE_DADOS.md). The file fails if a new column has no
description.

**Geography without PostGIS.** School coordinates come from the Census, the Inep catalog and,
when missing, from the address fuzzy-matched (`rapidfuzz`) against IBGE's CNEFE address registry.
Distances to the nearest health unit, protected areas, indigenous lands and wildfire hotspots are
computed in Python with `shapely`.

**Personal data kept out.** Only public data comes in. Individual suppliers' tax IDs (CPF) are
masked at collection, and the BI user can only read `analitico`.

---

## 3. What you can analyze

| Area | Tables | Example questions |
|---|---|---|
| Schools and enrollment | `dim_escola`, `fato_censo_escola`, `dim_escola_geo` | how many rural schools lack power or internet? where is full-time enrollment? |
| Flow and learning | `fato_ideb`, `fato_saeb`, `fato_inep_indicador`, `fato_alfabetizacao`, `fato_inse_escola` | Ideb and proficiency by network and municipality; age-grade distortion; literacy in 2nd grade |
| Funding | `fato_siconfi_despesa_educacao`, `fato_siope_indicador`, `fato_tesouro_transferencia`, `fato_transferencia_educacao` | how much does the state spend on education and how much comes from the federal government? |
| Execution | `fato_obra_educacao`, `fato_compra_educacao`, `fato_contrato_educacao`, `fato_despesa_estado_educacao`, `fato_cgu_emenda` | stalled construction; purchases and contracts; committed, settled and paid expenses |
| Context and territory | `fato_ibge_contexto`, `fato_beneficio_social`, `fato_nascido_vivo`, `fato_foco_queimada`, `fato_conectividade_municipio` | school-age population; cash-transfer programs; wildfires near schools |

---

## 4. Running it

Requirements: Docker with Compose and about 5 GB of free disk.

```bash
git clone https://github.com/bivizz-e-jentech/dados-publicos-educacao-acre.git
cd dados-publicos-educacao-acre
cp .env.example .env          # change the passwords; CGU_API_KEY is free at portaldatransparencia.gov.br

docker compose up -d dados-postgres          # creates the database (schemas, read-only user)
docker compose build coletor
docker compose run --rm coletor              # full run (the first load takes a few hours)
```

To try a single fast source:

```bash
docker compose run --rm coletor python -m orquestracao.executar ibge_municipios
docker exec -it dados-postgres psql -U etl -d dados_publicos \
  -c "select coletor, status, linhas, inicio from controle.execucao order by id desc limit 10"
```

The database listens on `localhost:5434`, database `dados_publicos`. For Power BI, use the
`leitura_bi` user (set in `.env`) and the tables in the `analitico` schema.

---

## 5. Documentation

| Document (Portuguese) | Contents |
|---|---|
| [docs/DADOS_PUBLICOS.md](docs/DADOS_PUBLICOS.md) | each source, what was left out and why, annotated dictionary, Power BI model, DAX measures, dashboard ideas, validations and pitfalls |
| [docs/CATALOGO_DE_DADOS.md](docs/CATALOGO_DE_DADOS.md) | catalog generated from the database |
| [docs/OPERACAO.md](docs/OPERACAO.md) | Docker, history, schedule, per-source update policy, monitoring, backup, troubleshooting |
| [docs/DESENVOLVIMENTO.md](docs/DESENVOLVIMENTO.md) | how to add a source, test, and code conventions |

---

## 6. Authors

Built by **João** and **Denisson**, at Bivizz e Jen Tech.

The data is public and belongs to the agencies that publish it; this repository contains only the
collection and processing code.
