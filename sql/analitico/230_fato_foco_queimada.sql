-- Focos de calor no Acre (INPE/BDQueimadas), so o SATELITE DE REFERENCIA (AQUA_M-T), que e
-- a serie comparavel entre anos. Um registro por foco, com coordenadas (mapa no Power BI).
-- Origem: raw.inpe_foco_queimada (coletores/inpe_queimadas.py). Os arquivos anuais nao
-- trazem o codigo do municipio: o municipio e casado pelo nome (sem acento).
DROP TABLE IF EXISTS analitico.fato_foco_queimada;

CREATE TABLE analitico.fato_foco_queimada AS
SELECT f.foco_id,
       f.data_hora,
       f.data_hora::date                                AS data,
       extract(year FROM f.data_hora)::int              AS ano,
       extract(month FROM f.data_hora)::int             AS mes,
       coalesce(mi.cod_ibge, m.cod_ibge)                AS cod_ibge,
       coalesce(mi.nome, m.nome, initcap(f.municipio))  AS municipio,
       f.lat                                            AS latitude,
       f.lon                                            AS longitude,
       f.bioma,
       f.numero_dias_sem_chuva,
       f.risco_fogo,
       f.frp,
       f.arquivo,
       f.data_coleta
FROM raw.inpe_foco_queimada f
LEFT JOIN analitico.dim_municipio mi ON mi.cod_ibge = f.cod_ibge
LEFT JOIN analitico.dim_municipio m  ON f.cod_ibge IS NULL
                                    AND staging.sem_acento(m.nome) = staging.sem_acento(f.municipio)
WHERE f.referencia
  AND f.data_hora >= DATE '2010-01-01';

CREATE INDEX ON analitico.fato_foco_queimada (ano, mes, cod_ibge);
