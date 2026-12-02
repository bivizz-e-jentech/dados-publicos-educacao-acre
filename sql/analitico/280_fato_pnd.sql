-- Prova Nacional Docente (Inep): inscritos que fizeram a prova no Acre, por edicao x municipio
-- da prova x area (licenciatura) x tipo de inscricao. Origem: raw.inep_pnd (um registro por
-- inscrito, anonimo) e raw.inep_pnd_dicionario (descricoes dos codigos).
-- Medias nao se somam: para qualquer recorte no Power BI use soma_* / presentes_validos.
DROP TABLE IF EXISTS analitico.fato_pnd;

CREATE TABLE analitico.fato_pnd AS
WITH d AS (
    SELECT variavel, codigo, descricao FROM raw.inep_pnd_dicionario
    WHERE ano_arquivo = (SELECT max(ano_arquivo) FROM raw.inep_pnd_dicionario)
), p AS (
    SELECT nu_ano::int                                                     AS ano,
           co_municipio_prova::int                                         AS cod_ibge,
           co_grupo, tp_inscricao_pnd, tp_pres,
           nullif(replace(nullif(trim(proficiencia), '.'), ',', '.'), '')::numeric AS proficiencia,
           nullif(replace(nullif(trim(nt_obj), '.'), ',', '.'), '')::numeric       AS nt_obj,
           nullif(replace(nullif(trim(nt_dis), '.'), ',', '.'), '')::numeric       AS nt_dis,
           nullif(replace(nullif(trim(nt_ger), '.'), ',', '.'), '')::numeric       AS nt_ger,
           data_coleta
    FROM raw.inep_pnd
)
SELECT p.ano,
       p.cod_ibge,                                       -- municipio onde fez a prova
       p.co_grupo::int                                   AS co_area,
       initcap(lower(regexp_replace(coalesce(da.descricao, p.co_grupo), '\s*\(LICENCIATURA\)\s*', '', 'i'))) AS area,
       p.tp_inscricao_pnd::int                           AS tp_inscricao,
       coalesce(di.descricao, p.tp_inscricao_pnd)        AS tipo_inscricao,
       count(*)                                          AS inscritos,
       count(*) FILTER (WHERE p.tp_pres = '555')         AS presentes_validos,
       count(*) FILTER (WHERE p.tp_pres IN ('222', '444')) AS ausentes,
       count(*) FILTER (WHERE p.tp_pres IN ('334', '888')) AS eliminados_ou_desconsiderados,
       -- somas (so presentes com resultado valido), para medias ponderadas em qualquer recorte
       sum(p.proficiencia) FILTER (WHERE p.tp_pres = '555') AS soma_proficiencia,
       sum(p.nt_obj)       FILTER (WHERE p.tp_pres = '555') AS soma_nt_obj,
       sum(p.nt_dis)       FILTER (WHERE p.tp_pres = '555') AS soma_nt_dis,
       sum(p.nt_ger)       FILTER (WHERE p.tp_pres = '555') AS soma_nt_ger,
       -- medias do proprio recorte (area x municipio x tipo)
       round(avg(p.proficiencia) FILTER (WHERE p.tp_pres = '555'), 3) AS proficiencia_media,  -- TRI (theta)
       round(avg(p.nt_obj) FILTER (WHERE p.tp_pres = '555'), 2)       AS nt_obj_media,        -- 0 a 100
       round(avg(p.nt_dis) FILTER (WHERE p.tp_pres = '555'), 2)       AS nt_dis_media,        -- 0 a 10
       round(avg(p.nt_ger) FILTER (WHERE p.tp_pres = '555'), 2)       AS nt_ger_media,        -- objetiva x 0,8 + 2 x discursiva
       max(p.data_coleta)                                AS data_coleta
FROM p
LEFT JOIN d da ON da.variavel = 'CO_GRUPO' AND da.codigo = p.co_grupo
LEFT JOIN d di ON di.variavel = 'TP_INSCRICAO_PND' AND di.codigo = p.tp_inscricao_pnd
GROUP BY p.ano, p.cod_ibge, p.co_grupo, da.descricao, p.tp_inscricao_pnd, di.descricao;

ALTER TABLE analitico.fato_pnd ADD PRIMARY KEY (ano, cod_ibge, co_area, tp_inscricao);
