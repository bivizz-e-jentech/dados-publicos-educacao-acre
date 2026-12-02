-- Estabelecimentos de saude do Acre (CNES), retrato atual, com coordenadas.
-- Origem: raw.cnes_estabelecimento (coletores/cnes.py).
-- atencao_basica: posto de saude, centro de saude/UBS, unidade movel fluvial, apoio a saude
-- da familia e unidade de atencao a saude indigena (tipos 1, 2, 32, 71, 72).
-- coord_valida: coordenada dentro do retangulo do Acre (descarta zeros e trocas lat/lon).
DROP TABLE IF EXISTS analitico.dim_estabelecimento_saude;

CREATE TABLE analitico.dim_estabelecimento_saude AS
SELECT e.codigo_cnes::int                                   AS cnes,
       e.nome_fantasia,
       e.nome_razao_social,
       e.codigo_tipo_unidade::int                           AS tipo_unidade,
       e.descricao_tipo_unidade                             AS tipo_unidade_descricao,
       CASE WHEN e.codigo_tipo_unidade IN (1, 2) THEN 'Atencao basica (UBS / posto)'
            WHEN e.codigo_tipo_unidade = 32 THEN 'Unidade movel fluvial'
            WHEN e.codigo_tipo_unidade = 72 THEN 'Saude indigena'
            WHEN e.codigo_tipo_unidade = 71 THEN 'Apoio a saude da familia'
            WHEN e.codigo_tipo_unidade IN (5, 7, 15, 62) THEN 'Hospital / unidade mista'
            WHEN e.codigo_tipo_unidade IN (20, 21, 73) THEN 'Urgencia / pronto atendimento'
            WHEN e.codigo_tipo_unidade = 70 THEN 'CAPS'
            ELSE 'Outros' END                               AS grupo,
       e.codigo_tipo_unidade IN (1, 2, 32, 71, 72)          AS atencao_basica,
       e.descricao_esfera_administrativa                    AS esfera,
       e.estabelecimento_faz_atendimento_ambulatorial_sus = 'SIM' AS atende_sus,
       e.estabelecimento_possui_atendimento_hospitalar = 1  AS atendimento_hospitalar,
       e.estabelecimento_possui_centro_obstetrico = 1       AS centro_obstetrico,
       m.cod_ibge,
       m.nome                                               AS municipio,
       e.bairro_estabelecimento                             AS bairro,
       e.endereco_estabelecimento                           AS endereco,
       e.latitude_estabelecimento_decimo_grau               AS latitude,
       e.longitude_estabelecimento_decimo_grau              AS longitude,
       coalesce(e.latitude_estabelecimento_decimo_grau BETWEEN -11.2 AND -7.0
                AND e.longitude_estabelecimento_decimo_grau BETWEEN -74.1 AND -66.5, false)
                                                            AS coord_valida,
       e.data_coleta
FROM raw.cnes_estabelecimento e
LEFT JOIN analitico.dim_municipio m ON m.cod_ibge / 10 = e.codigo_municipio;

ALTER TABLE analitico.dim_estabelecimento_saude ADD PRIMARY KEY (cnes);
