-- Convenios do MEC/FNDE com convenente no Acre, vigentes em algum momento de 2010 a 2026.
-- Origem: raw.cgu_convenios (coletores/cgu.py). Para filtrar por ano de inicio, use ano_inicio_vigencia.
CREATE TABLE IF NOT EXISTS analitico.fato_cgu_convenio (
    id                     bigint PRIMARY KEY,
    numero                 text,
    objeto                 text,
    situacao               text,
    tipo_instrumento       text,
    data_inicio_vigencia   date,
    data_final_vigencia    date,
    ano_inicio_vigencia    integer,
    data_publicacao        date,
    data_ultima_liberacao  date,
    data_conclusao         date,
    convenente_nome        text,
    convenente_cnpj        text,
    convenente_tipo        text,
    esfera                 text,
    cod_ibge               integer,
    municipio              text,
    orgao_sigla            text,
    orgao_nome             text,
    unidade_gestora        text,
    funcao                 text,
    subfuncao              text,
    numero_processo        text,
    valor                  numeric(16,2),
    valor_liberado         numeric(16,2),
    valor_contrapartida    numeric(16,2),
    data_coleta            timestamp
);

TRUNCATE analitico.fato_cgu_convenio;

INSERT INTO analitico.fato_cgu_convenio
SELECT id::bigint,
       numero, objeto, situacao, tipo_instrumento,
       nullif(data_inicio_vigencia::text, '')::date,
       nullif(data_final_vigencia::text, '')::date,
       extract(year FROM nullif(data_inicio_vigencia::text, '')::date)::int,
       nullif(data_publicacao::text, '')::date,
       nullif(data_ultima_liberacao::text, '')::date,
       nullif(data_conclusao::text, '')::date,
       convenente_nome, convenente_cnpj, convenente_tipo, esfera,
       nullif(cod_ibge::text, '')::int,
       municipio, orgao_sigla, orgao_nome, unidade_gestora, funcao, subfuncao, numero_processo,
       valor::text::numeric, valor_liberado::text::numeric, valor_contrapartida::text::numeric,
       data_coleta
FROM raw.cgu_convenios
WHERE nullif(data_inicio_vigencia::text, '')::date <= DATE '2026-12-31'
  AND coalesce(nullif(data_final_vigencia::text, '')::date,
               nullif(data_inicio_vigencia::text, '')::date) >= DATE '2010-01-01';
