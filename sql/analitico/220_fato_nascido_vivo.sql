-- Nascidos vivos de maes residentes no Acre (SINASC/DATASUS), por municipio de residencia e ano.
-- Origem: raw.sinasc_nascido_vivo (coletores/sinasc.py), um registro por nascimento.
-- Codigos do SINASC: CONSULTAS 1 nenhuma, 2 1-3, 3 4-6, 4 7 ou mais, 9 ignorado;
-- GESTACAO 1 <22 sem, 2 22-27, 3 28-31, 4 32-36, 5 37-41, 6 42+; ESCMAE 1 nenhuma,
-- 2 1-3 anos, 3 4-7, 4 8-11, 5 12+ anos de estudo. situacao = preliminar nos anos recentes.
DROP TABLE IF EXISTS analitico.fato_nascido_vivo;

CREATE TABLE analitico.fato_nascido_vivo AS
WITH n AS (
    SELECT ano,
           situacao,
           codmunres::int                                                  AS mun6,
           CASE WHEN idademae ~ '^\d+$' AND idademae::int BETWEEN 8 AND 60
                THEN idademae::int END                                     AS idade,
           consultas, gestacao, escmae,
           CASE WHEN peso ~ '^\d+$' AND peso::int BETWEEN 200 AND 7000 THEN peso::int END AS peso,
           data_coleta
    FROM raw.sinasc_nascido_vivo
    WHERE codmunres ~ '^12\d{4}$'
)
SELECT n.ano,
       m.cod_ibge,
       m.nome                                                               AS municipio,
       max(n.situacao)                                                      AS situacao,
       count(*)                                                             AS nascidos_vivos,
       count(*) FILTER (WHERE idade BETWEEN 10 AND 14)                      AS maes_10_14,
       count(*) FILTER (WHERE idade BETWEEN 15 AND 19)                      AS maes_15_19,
       round(100.0 * count(*) FILTER (WHERE idade BETWEEN 10 AND 19)
             / nullif(count(*) FILTER (WHERE idade IS NOT NULL), 0), 2)     AS pct_maes_adolescentes,
       count(*) FILTER (WHERE idade BETWEEN 10 AND 19 AND escmae IN ('1', '2', '3'))
                                                                            AS maes_adolescentes_ate_7_anos_estudo,
       count(*) FILTER (WHERE consultas = '4')                              AS prenatal_7_ou_mais,
       count(*) FILTER (WHERE consultas = '1')                              AS prenatal_nenhuma,
       round(100.0 * count(*) FILTER (WHERE consultas = '4')
             / nullif(count(*) FILTER (WHERE consultas IN ('1', '2', '3', '4')), 0), 2)
                                                                            AS pct_prenatal_7_ou_mais,
       count(*) FILTER (WHERE peso < 2500)                                  AS baixo_peso,
       count(*) FILTER (WHERE gestacao IN ('1', '2', '3', '4'))             AS prematuros,
       max(n.data_coleta)                                                   AS data_coleta
FROM n
JOIN analitico.dim_municipio m ON m.cod_ibge / 10 = n.mun6
GROUP BY n.ano, m.cod_ibge, m.nome;

ALTER TABLE analitico.fato_nascido_vivo ADD PRIMARY KEY (ano, cod_ibge);
