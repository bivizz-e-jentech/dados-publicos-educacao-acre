-- Indicadores do SIOPE (FNDE) do estado do Acre e municipios, 2010 a 2019, por bimestre.
-- Os dados abertos do SIOPE em arquivo param em 2019. Origem: raw.siope_indicadores.
-- Ex.: 1.1 = % aplicado em MDE (minimo 25%); 1.2 = % do Fundeb no magisterio (minimo 60%).
CREATE TABLE IF NOT EXISTS analitico.fato_siope_indicador (
    ano            integer,
    tipo_periodo   text,      -- BIMESTRAL | ANUAL
    periodo        integer,   -- bimestre (6 = ano)
    esfera         text,      -- ESTADUAL | MUNICIPAL
    cod_ibge       integer,
    municipio      text,
    co_indicador   text,
    indicador      text,
    valor          numeric(18,4),
    data_coleta    timestamp
);

TRUNCATE analitico.fato_siope_indicador;

INSERT INTO analitico.fato_siope_indicador
SELECT s.ano::int,
       s.tipo_periodo,
       s.periodo::int,
       s.esfera,
       CASE WHEN s.esfera = 'ESTADUAL' THEN 12 ELSE m.cod_ibge END,
       coalesce(m.nome, s.municipio),
       s.co_indicador,
       s.indicador,
       s.valor::numeric,
       s.data_coleta
FROM raw.siope_indicadores s
LEFT JOIN analitico.dim_municipio m
       ON s.co_municipio ~ '^\d+$'
      AND (m.cod_ibge = s.co_municipio::int OR m.cod_ibge / 10 = s.co_municipio::int)
WHERE s.ano::int BETWEEN 2010 AND 2026;
