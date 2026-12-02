-- Indicador de Nivel Socioeconomico (INSE) do Inep por escola do Acre e edicao.
-- Origem: raw.inep_inse_escola (coletores/inep_inse.py).
-- metodologia = '2019+' (2019, 2021, 2023): mesma escala, media ~3 a 7, niveis I a VIII e
-- % de alunos por nivel. 'anterior a 2019' (2015, 2011-2013): outra escala (~30 a 80,
-- "Grupo 1..6"), NAO comparar com as edicoes novas.
DROP TABLE IF EXISTS analitico.fato_inse_escola;

CREATE TABLE analitico.fato_inse_escola AS
SELECT i.edicao,
       i.ano,
       i.metodologia,
       i.co_entidade::bigint                 AS co_entidade,
       i.no_escola,
       i.cod_ibge::int                       AS cod_ibge,
       m.nome                                AS municipio,
       i.qtd_alunos_inse::int                AS qtd_alunos_inse,
       round(i.inse_valor::numeric, 2)       AS inse_valor,
       i.inse_classificacao,
       round(i.pc_nivel_1::numeric, 2) AS pc_nivel_1, round(i.pc_nivel_2::numeric, 2) AS pc_nivel_2,
       round(i.pc_nivel_3::numeric, 2) AS pc_nivel_3, round(i.pc_nivel_4::numeric, 2) AS pc_nivel_4,
       round(i.pc_nivel_5::numeric, 2) AS pc_nivel_5, round(i.pc_nivel_6::numeric, 2) AS pc_nivel_6,
       round(i.pc_nivel_7::numeric, 2) AS pc_nivel_7, round(i.pc_nivel_8::numeric, 2) AS pc_nivel_8,
       i.data_coleta
FROM raw.inep_inse_escola i
LEFT JOIN analitico.dim_municipio m ON m.cod_ibge = i.cod_ibge::int
WHERE i.co_entidade IS NOT NULL;

ALTER TABLE analitico.fato_inse_escola ADD PRIMARY KEY (edicao, co_entidade);
