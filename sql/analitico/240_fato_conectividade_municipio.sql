-- Densidade de banda larga fixa e de telefonia movel (Anatel) por municipio do Acre e mes.
-- Origem: raw.anatel_densidade (coletores/anatel.py). cod_ibge = 1200000 e o estado (linha UF).
-- valor_suspeito: a serie publicada pela Anatel tem meses com valores claramente errados (ex.:
-- AC com 0,2 em fev/2026 contra ~18 nos meses vizinhos). Marca o mes que fica abaixo da metade
-- ou acima do dobro da mediana dos meses ao redor (6 antes e 6 depois) do mesmo municipio.
DROP TABLE IF EXISTS analitico.fato_conectividade_municipio;

CREATE TABLE analitico.fato_conectividade_municipio AS
WITH base AS (
    SELECT servico,
           CASE WHEN nivel = 'UF' THEN 12 ELSE cod_ibge END AS cod_ibge,
           CASE WHEN nivel = 'UF' THEN 'estado' ELSE 'municipio' END AS nivel,
           make_date(ano::int, mes::int, 1) AS competencia, ano::int AS ano, mes::int AS mes,
           round(densidade::numeric, 2) AS densidade,
           data_coleta
    FROM raw.anatel_densidade
    WHERE nivel IN ('UF', 'Municipio') AND densidade IS NOT NULL
), viz AS (
    SELECT b.*,
           (SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY v.densidade)
            FROM base v
            WHERE v.servico = b.servico AND v.cod_ibge = b.cod_ibge
              AND v.competencia BETWEEN b.competencia - interval '6 months'
                                    AND b.competencia + interval '6 months'
              AND v.competencia <> b.competencia) AS mediana_vizinhos
    FROM base b
)
SELECT v.servico, v.nivel, v.cod_ibge,
       coalesce(m.nome, 'Acre') AS municipio,
       v.competencia, v.ano, v.mes, v.densidade,
       (v.densidade < 0.5 * v.mediana_vizinhos OR v.densidade > 2 * v.mediana_vizinhos) AS valor_suspeito,
       v.data_coleta
FROM viz v
LEFT JOIN analitico.dim_municipio m ON m.cod_ibge = v.cod_ibge;

ALTER TABLE analitico.fato_conectividade_municipio ADD PRIMARY KEY (servico, cod_ibge, competencia);
