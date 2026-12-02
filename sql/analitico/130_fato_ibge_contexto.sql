-- Contexto socioeconomico (IBGE SIDRA) do Acre e municipios, por ano: populacao estimada,
-- PIB e PIB per capita. Origem: raw.ibge_sidra (coletores/ibge_sidra.py).
-- Nos anos de Censo (2010, 2022) a estimativa nao e publicada: usa a populacao do Censo.
CREATE TABLE IF NOT EXISTS analitico.fato_ibge_contexto (
    cod_ibge         integer,   -- 12 = estado do Acre
    nivel            text,      -- estado | municipio
    ano              integer,
    populacao        bigint,
    fonte_populacao  text,      -- estimativa | censo
    pib_mil_reais    numeric(18,2),
    pib_per_capita   numeric(14,2),
    data_coleta      timestamp,
    PRIMARY KEY (cod_ibge, ano)
);

TRUNCATE analitico.fato_ibge_contexto;

INSERT INTO analitico.fato_ibge_contexto
WITH pop AS (
    SELECT cod_ibge, periodo AS ano, valor, 'estimativa' AS fonte, data_coleta
    FROM raw.ibge_sidra WHERE consulta = 'populacao_estimada' AND valor IS NOT NULL
    UNION ALL
    SELECT cod_ibge, periodo, valor, 'censo', data_coleta
    FROM raw.ibge_sidra
    WHERE consulta IN ('populacao_idade_2010', 'populacao_idade_2022') AND idade = 'Total'
), pop_ano AS (
    -- se houver estimativa e censo no mesmo ano, vale o censo
    SELECT DISTINCT ON (cod_ibge, ano) cod_ibge, ano, valor, fonte, data_coleta
    FROM pop ORDER BY cod_ibge, ano, (fonte = 'censo') DESC
), pib AS (
    SELECT cod_ibge, periodo AS ano, valor FROM raw.ibge_sidra
    WHERE consulta = 'pib' AND valor IS NOT NULL
)
SELECT coalesce(p.cod_ibge, b.cod_ibge)::int,
       CASE WHEN coalesce(p.cod_ibge, b.cod_ibge) = 12 THEN 'estado' ELSE 'municipio' END,
       coalesce(p.ano, b.ano)::int,
       p.valor::bigint,
       p.fonte,
       b.valor::numeric,
       CASE WHEN p.valor > 0 THEN round(b.valor::numeric * 1000 / p.valor::numeric, 2) END,
       p.data_coleta
FROM pop_ano p
FULL JOIN pib b ON b.cod_ibge = p.cod_ibge AND b.ano = p.ano;
