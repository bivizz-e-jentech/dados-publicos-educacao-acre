-- Emendas parlamentares com localidade de gasto no Acre (estado ou municipio), 2010 a 2026.
-- A API da CGU so tem emendas a partir de 2014. Origem: raw.cgu_emendas (coletores/cgu.py).
CREATE TABLE IF NOT EXISTS analitico.fato_cgu_emenda (
    codigo_emenda          text,
    ano                    integer,
    tipo_emenda            text,
    autor                  text,
    numero_emenda          text,
    localidade_gasto       text,
    abrangencia            text,      -- Estadual (ACRE (UF)) | Municipal
    cod_ibge               integer,   -- so para abrangencia Municipal
    funcao                 text,
    subfuncao              text,
    valor_empenhado        numeric(16,2),
    valor_liquidado        numeric(16,2),
    valor_pago             numeric(16,2),
    valor_resto_inscrito   numeric(16,2),
    valor_resto_cancelado  numeric(16,2),
    valor_resto_pago       numeric(16,2),
    data_coleta            timestamp
);

TRUNCATE analitico.fato_cgu_emenda;

INSERT INTO analitico.fato_cgu_emenda
SELECT e.codigo_emenda,
       e.ano::int,
       e.tipo_emenda, e.autor, e.numero_emenda, e.localidade_gasto,
       CASE WHEN e.localidade_gasto = 'ACRE (UF)' THEN 'Estadual' ELSE 'Municipal' END,
       m.cod_ibge,
       e.funcao, e.subfuncao,
       e.valor_empenhado::text::numeric, e.valor_liquidado::text::numeric,
       e.valor_pago::text::numeric, e.valor_resto_inscrito::text::numeric,
       e.valor_resto_cancelado::text::numeric, e.valor_resto_pago::text::numeric,
       e.data_coleta
FROM raw.cgu_emendas e
LEFT JOIN analitico.dim_municipio m
       ON upper(m.nome) = upper(trim(regexp_replace(e.localidade_gasto, '\s*-\s*AC$', '')))
WHERE e.ano::int BETWEEN 2010 AND 2026;
