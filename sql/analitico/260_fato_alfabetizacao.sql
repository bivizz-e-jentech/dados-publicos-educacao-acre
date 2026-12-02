-- Indicador Crianca Alfabetizada (CNCA/Inep): 2o ano do ensino fundamental, Acre e municipios.
-- Uma linha por ano x ente (estado ou municipio) x rede. Origem: raw.inep_alfabetizacao
-- (microdados TS_ESTADO/TS_MUNICIPIO) e raw.inep_alfabetizacao_metas (metas da rede municipal).
-- O Acre nao participou em 2023: a serie comeca em 2024.
DROP TABLE IF EXISTS analitico.fato_alfabetizacao;

CREATE TABLE analitico.fato_alfabetizacao AS
SELECT r.nu_ano_avaliacao::int                                    AS ano,
       r.nivel,                                                   -- estado | municipio
       CASE WHEN r.nivel = 'estado' THEN 12 ELSE r.co_municipio::int END AS cod_ibge,
       CASE WHEN r.nivel = 'estado' THEN 'Acre' ELSE r.no_municipio END  AS nome,
       r.id_tipo_rede::int                                        AS id_rede,
       CASE r.id_tipo_rede
            WHEN '0' THEN 'Total'
            WHEN '1' THEN 'Federal'
            WHEN '2' THEN 'Estadual'
            WHEN '3' THEN 'Municipal'
            WHEN '4' THEN 'Privada'
            WHEN '5' THEN 'Pública (estadual e municipal)'
            WHEN '6' THEN 'Pública (federal, estadual e municipal)'
       END                                                        AS rede,
       nullif(r.pc_aluno_alfabetizado, '')::numeric               AS pct_alfabetizados,
       nullif(r.vl_media_lp, '')::numeric                         AS proficiencia_lp,    -- escala Saeb; alfabetizado = 743 pontos ou mais
       nullif(r.pc_aluno_nivel_0_lp, '')::numeric                 AS pct_nivel_0,
       nullif(r.pc_aluno_nivel_1_lp, '')::numeric                 AS pct_nivel_1,
       nullif(r.pc_aluno_nivel_2_lp, '')::numeric                 AS pct_nivel_2,
       nullif(r.pc_aluno_nivel_3_lp, '')::numeric                 AS pct_nivel_3,
       nullif(r.pc_aluno_nivel_4_lp, '')::numeric                 AS pct_nivel_4,
       nullif(r.pc_aluno_nivel_5_lp, '')::numeric                 AS pct_nivel_5,
       nullif(r.pc_aluno_nivel_6_lp, '')::numeric                 AS pct_nivel_6,
       nullif(r.pc_aluno_nivel_7_lp, '')::numeric                 AS pct_nivel_7,
       nullif(r.pc_aluno_nivel_8_lp, '')::numeric                 AS pct_nivel_8,
       -- metas do CNCA (so rede municipal, por municipio): meta do proprio ano e de 2030,
       -- da planilha publicada no mesmo ano (o Inep recalcula as metas a cada edicao)
       nullif(CASE r.nu_ano_avaliacao
                   WHEN '2024' THEN m.meta_final_2024 WHEN '2025' THEN m.meta_final_2025
                   WHEN '2026' THEN m.meta_final_2026 WHEN '2027' THEN m.meta_final_2027
                   WHEN '2028' THEN m.meta_final_2028 WHEN '2029' THEN m.meta_final_2029
                   WHEN '2030' THEN m.meta_final_2030 END, '')::numeric AS meta_ano,
       nullif(m.meta_final_2030, '')::numeric                     AS meta_2030,
       nullif(m.co_nivel_alfabetizacao, '')::int                  AS nivel_alfabetizacao_municipio,
       round(nullif(m.pc_avaliados_lp, '')::numeric, 2)           AS pct_avaliados,
       r.data_coleta
FROM raw.inep_alfabetizacao r
LEFT JOIN raw.inep_alfabetizacao_metas m
       ON r.nivel = 'municipio' AND r.id_tipo_rede = '3'
      AND m.co_municipio = r.co_municipio AND m.ano_arquivo = r.ano_arquivo;

ALTER TABLE analitico.fato_alfabetizacao ADD PRIMARY KEY (ano, nivel, cod_ibge, id_rede);
