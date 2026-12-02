-- Unidades de conservacao (MMA/CNUC) que tocam o Acre: atributos do poligono oficial.
-- Origem: raw.mma_uc_poligono (coletores/geo.py). A relacao com as escolas (dentro de UC,
-- distancia) esta em analitico.dim_escola_geo (colunas *_unidade_conservacao).
DROP TABLE IF EXISTS analitico.dim_unidade_conservacao;

CREATE TABLE analitico.dim_unidade_conservacao AS
SELECT DISTINCT ON (cd_cnuc)
       cd_cnuc,
       nome_uc,
       categoria,
       grupo,                      -- Protecao Integral | Uso Sustentavel
       esfera,
       org_gestor                  AS orgao_gestor,
       uf,
       municipio                   AS municipios,
       substring(cria_ano FROM '([0-9]{4})')::int AS ano_criacao,
       round(nullif(ha_total, '')::numeric, 1) AS area_ha,
       pl_manejo                   AS plano_manejo,
       co_gestor                   AS conselho_gestor,
       situacao,
       data_coleta
FROM raw.mma_uc_poligono
WHERE cd_cnuc IS NOT NULL
ORDER BY cd_cnuc;

ALTER TABLE analitico.dim_unidade_conservacao ADD PRIMARY KEY (cd_cnuc);
