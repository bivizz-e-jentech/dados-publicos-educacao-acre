-- Despesa com a funcao Educacao (RREO Anexo 2, SICONFI) do estado do Acre e municipios,
-- por subfuncao, no ultimo bimestre publicado de cada ano (6 = ano fechado). 2015 em diante.
-- Origem: raw.siconfi_rreo_educacao (coletores/siconfi.py).
CREATE TABLE IF NOT EXISTS analitico.fato_siconfi_despesa_educacao (
    exercicio            integer,
    periodo              integer,   -- bimestre (6 = ano fechado)
    esfera               text,      -- estado | municipio
    cod_ibge             integer,
    ente                 text,
    grupo                text,      -- Exceto intra-orcamentarias | Intra-orcamentarias
    subfuncao            text,      -- 'Total Educacao' = linha da funcao
    dotacao_inicial      numeric(18,2),
    dotacao_atualizada   numeric(18,2),
    despesa_empenhada    numeric(18,2),   -- acumulada ate o bimestre
    despesa_liquidada    numeric(18,2),   -- acumulada ate o bimestre
    rp_nao_processados   numeric(18,2),
    data_coleta          timestamp
);

TRUNCATE analitico.fato_siconfi_despesa_educacao;

INSERT INTO analitico.fato_siconfi_despesa_educacao
SELECT exercicio::int,
       periodo::int,
       CASE WHEN cod_ibge::int = 12 THEN 'estado' ELSE 'municipio' END,
       cod_ibge::int,
       max(instituicao),
       CASE WHEN rotulo ILIKE '%intra%' AND rotulo NOT ILIKE '%exceto%'
            THEN 'Intra-orçamentárias' ELSE 'Exceto intra-orçamentárias' END AS grupo,
       CASE WHEN conta = 'Educação' THEN 'Total Educação' ELSE conta END AS subfuncao,
       sum(valor::numeric) FILTER (WHERE coluna ILIKE 'DOTAÇÃO INICIAL%'),
       sum(valor::numeric) FILTER (WHERE coluna ILIKE 'DOTAÇÃO ATUALIZADA%'),
       sum(valor::numeric) FILTER (WHERE coluna ILIKE 'DESPESAS EMPENHADAS ATÉ%'),
       sum(valor::numeric) FILTER (WHERE coluna ILIKE 'DESPESAS LIQUIDADAS ATÉ%'),
       sum(valor::numeric) FILTER (WHERE coluna ILIKE 'INSCRITAS EM RESTOS A PAGAR N%'),
       max(data_coleta)
FROM raw.siconfi_rreo_educacao
GROUP BY exercicio, periodo, cod_ibge, grupo, subfuncao;
