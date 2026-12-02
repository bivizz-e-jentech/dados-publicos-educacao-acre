CREATE TABLE IF NOT EXISTS analitico.dim_municipio (
    cod_ibge              integer PRIMARY KEY,
    nome                  text NOT NULL,
    microrregiao          text,
    mesorregiao           text,
    regiao_imediata       text,
    regiao_intermediaria  text,
    data_coleta           timestamp
);
-- Nucleo regional da SEE (orgao regional de ensino informado ao Censo Escolar): cada
-- municipio pertence a uma regional. Permite filtrar por nucleo qualquer fato ligada ao
-- municipio. O Inep publica so o codigo; os nomes foram inferidos pelos municipios de cada
-- regional (confirmar com a SEE).
ALTER TABLE analitico.dim_municipio
    ADD COLUMN IF NOT EXISTS co_orgao_regional text,
    ADD COLUMN IF NOT EXISTS regional          text;

TRUNCATE analitico.dim_municipio;

INSERT INTO analitico.dim_municipio
    (cod_ibge, nome, microrregiao, mesorregiao, regiao_imediata, regiao_intermediaria,
     data_coleta, co_orgao_regional, regional)
SELECT m.cod_ibge, m.nome, m.microrregiao, m.mesorregiao,
       m.regiao_imediata, m.regiao_intermediaria, m.data_coleta,
       r.co_orgao_regional,
       CASE r.co_orgao_regional WHEN '00001' THEN 'Alto Acre' WHEN '00002' THEN 'Baixo Acre'
            WHEN '00003' THEN 'Purus' WHEN '00004' THEN 'Tarauacá/Envira' WHEN '00005' THEN 'Juruá' END
FROM raw.ibge_municipios m
LEFT JOIN LATERAL (
    -- codigo mais frequente entre as escolas do municipio no Censo mais recente
    SELECT e.dados->>'CO_ORGAO_REGIONAL' AS co_orgao_regional
    FROM raw.inep_censo_escola e
    WHERE e.co_municipio::int = m.cod_ibge
      AND coalesce(e.dados->>'CO_ORGAO_REGIONAL', '') <> ''
      AND e.ano = (SELECT max(ano) FROM raw.inep_censo_escola)
    GROUP BY 1 ORDER BY count(*) DESC LIMIT 1
) r ON true;
