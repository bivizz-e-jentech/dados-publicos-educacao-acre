-- Noticias da educacao do Acre e os municipios citados em cada uma, de dois portais:
--   - Secretaria de Educacao (see.ac.gov.br, RSS): raw.see_noticias (coletores/see_noticias.py)
--   - Agencia de Noticias do Acre (agencia.ac.gov.br, categoria Educacao):
--     raw.agencia_noticias (coletores/agencia_noticias.py)
-- A coluna `portal` diz de onde veio cada noticia. A mesma pauta pode aparecer nos dois portais
-- (o site da SEE republica materias da Agencia): cada uma fica com o seu link.
DROP TABLE IF EXISTS analitico.ponte_noticia_municipio;
DROP TABLE IF EXISTS analitico.fato_noticia_see;
CREATE TABLE analitico.fato_noticia_see (
    link            text PRIMARY KEY,
    portal          text,          -- Secretaria de Educação | Agência de Notícias do Acre
    data            date,
    publicado_em    timestamptz,
    modificado_em   timestamptz,   -- so a Agencia informa
    titulo          text,
    categorias      text,
    tags            text,          -- so a Agencia informa
    resumo          text,
    texto           text,
    palavras        integer,
    data_coleta     timestamp
);

INSERT INTO analitico.fato_noticia_see
SELECT DISTINCT ON (link) link, portal,
       (publicado_em AT TIME ZONE 'America/Rio_Branco')::date,
       publicado_em, modificado_em, titulo, categorias, tags, resumo, texto,
       coalesce(array_length(regexp_split_to_array(trim(texto), '\s+'), 1), 0),
       data_coleta
FROM (
    SELECT link, 'Secretaria de Educação' AS portal, publicado_em, NULL::timestamptz AS modificado_em,
           titulo, categorias, NULL::text AS tags, resumo, texto, data_coleta
    FROM raw.see_noticias
    UNION ALL
    SELECT link, 'Agência de Notícias do Acre', publicado_em, modificado_em,
           titulo, categorias, tags, resumo, texto, data_coleta
    FROM raw.agencia_noticias
) n
ORDER BY link, data_coleta DESC;
CREATE INDEX ON analitico.fato_noticia_see (data);

-- Ponte noticia x municipio citado (titulo ou texto), para filtrar noticias por municipio.
CREATE TABLE analitico.ponte_noticia_municipio (
    link      text,
    cod_ibge  integer,
    PRIMARY KEY (link, cod_ibge)
);

-- texto sem acento calculado uma vez por noticia (MATERIALIZED), e nao uma vez por par
-- noticia x municipio
WITH n AS MATERIALIZED (
    SELECT link, staging.sem_acento(titulo || ' ' || coalesce(texto, '')) AS t
    FROM analitico.fato_noticia_see),
m AS MATERIALIZED (
    SELECT cod_ibge, '(^|[^a-z])' || staging.sem_acento(nome) || '([^a-z]|$)' AS padrao
    FROM analitico.dim_municipio)
INSERT INTO analitico.ponte_noticia_municipio
SELECT DISTINCT n.link, m.cod_ibge
FROM n JOIN m ON n.t ~ m.padrao;
