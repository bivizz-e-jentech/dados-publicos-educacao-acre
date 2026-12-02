#!/bin/bash
# Executado UMA vez, quando o volume do PostgreSQL e criado.
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
  -- Camadas
  CREATE SCHEMA IF NOT EXISTS raw;
  CREATE SCHEMA IF NOT EXISTS staging;
  CREATE SCHEMA IF NOT EXISTS analitico;
  CREATE SCHEMA IF NOT EXISTS controle;

  REVOKE CREATE ON SCHEMA public FROM PUBLIC;

  -- Log de execucoes dos coletores
  CREATE TABLE IF NOT EXISTS controle.execucao (
      id             bigserial PRIMARY KEY,
      coletor        text        NOT NULL,
      inicio         timestamptz NOT NULL DEFAULT now(),
      fim            timestamptz,
      status         text        NOT NULL DEFAULT 'rodando',  -- rodando | ok | sem_mudanca | erro
      linhas         bigint,
      assinatura     text,       -- hash/etag/data da origem usada para detectar mudanca
      mensagem       text
  );
  CREATE INDEX IF NOT EXISTS ix_execucao_coletor ON controle.execucao (coletor, inicio DESC);

  -- Usuario somente leitura para o Power BI (apenas o schema analitico)
  DO \$\$
  BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${BI_READ_USER}') THEN
      CREATE ROLE ${BI_READ_USER} LOGIN PASSWORD '${BI_READ_PASSWORD}';
    END IF;
  END
  \$\$;

  GRANT CONNECT ON DATABASE ${POSTGRES_DB} TO ${BI_READ_USER};
  GRANT USAGE ON SCHEMA analitico TO ${BI_READ_USER};
  GRANT SELECT ON ALL TABLES IN SCHEMA analitico TO ${BI_READ_USER};
  ALTER DEFAULT PRIVILEGES FOR ROLE ${POSTGRES_USER} IN SCHEMA analitico
      GRANT SELECT ON TABLES TO ${BI_READ_USER};
EOSQL
