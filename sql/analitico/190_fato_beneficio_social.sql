-- Beneficios sociais pagos por municipio do Acre e mes (Portal da Transparencia/CGU).
-- Origem: raw.cgu_beneficio_municipio (coletores/cgu_beneficios.py).
-- `politica` junta Bolsa Familia (2013 a 2021/10) -> Auxilio Brasil (2021/11 a 2023/02) ->
-- Novo Bolsa Familia (2023/03+) numa serie continua de transferencia de renda.
-- BPC (idoso e pessoa com deficiencia) a partir de 2019; Auxilio Emergencial 2020-2021.
DROP TABLE IF EXISTS analitico.fato_beneficio_social;

CREATE TABLE analitico.fato_beneficio_social AS
SELECT b.programa,
       CASE WHEN b.programa IN ('bolsa_familia', 'auxilio_brasil', 'novo_bolsa_familia')
                THEN 'Transferência de renda (Bolsa Família / Auxílio Brasil)'
            WHEN b.programa = 'bpc' THEN 'BPC (idoso e pessoa com deficiência)'
            ELSE 'Auxílio Emergencial' END                      AS politica,
       to_date(b.competencia, 'YYYYMM')                          AS competencia,
       left(b.competencia, 4)::int                               AS ano,
       right(b.competencia, 2)::int                              AS mes,
       b.cod_ibge::int                                           AS cod_ibge,
       m.nome                                                    AS municipio,
       sum(b.valor)::numeric(16, 2)                              AS valor,
       sum(b.beneficiarios)::int                                 AS beneficiarios,
       max(b.data_coleta)                                        AS data_coleta
FROM raw.cgu_beneficio_municipio b
LEFT JOIN analitico.dim_municipio m ON m.cod_ibge = b.cod_ibge::int
GROUP BY 1, 2, 3, 4, 5, 6, 7;

ALTER TABLE analitico.fato_beneficio_social ADD PRIMARY KEY (programa, competencia, cod_ibge);
