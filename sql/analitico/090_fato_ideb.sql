-- Ideb (Inep), Acre: escolas, municipios e UF, por etapa e rede, serie 2005 em diante
-- da edicao mais recente. Uma linha por entidade x etapa x rede x ano.
-- fontes: raw.inep_ideb
-- gera: analitico.fato_ideb
-- (pulado quando a fonte nao mudou desde a ultima execucao boa: ver orquestracao/executar.py)
-- Origem: raw.inep_ideb (coletores/inep_indicadores.py).
--
-- Usa os ROTULOS montados do cabecalho, nao a linha de codigos VL_*: na edicao 2025 a
-- linha de codigos dos anos iniciais esta desalinhada no indicador de rendimento
-- (o P de 2025 aparece sob VL_INDICADOR_REND_2023). Os rotulos conferem com Ideb = N x P.
-- Anos com nota de rodape aparecem como "20215" (2021 + nota 5): usa os 4 primeiros digitos.
CREATE TABLE IF NOT EXISTS analitico.fato_ideb (
    edicao                integer,
    etapa                 text,      -- anos_iniciais | anos_finais | ensino_medio
    nivel                 text,      -- escola | municipio | uf
    ano                   integer,
    cod_ibge              integer,
    co_entidade           bigint,
    rede                  text,
    ideb                  numeric(6,2),   -- IDEB (N x P)
    meta                  numeric(6,2),   -- metas do 1o ciclo (2007-2021)
    nota_saeb_padronizada numeric(8,4),   -- N
    nota_matematica       numeric(8,2),
    nota_portugues        numeric(8,2),
    indicador_rendimento  numeric(8,4),   -- P
    taxa_aprovacao        numeric(6,2),   -- aprovacao da etapa toda
    data_coleta           timestamp
);

TRUNCATE analitico.fato_ideb;

INSERT INTO analitico.fato_ideb
WITH base AS (
    SELECT i.edicao::int AS edicao,
           CASE WHEN i.etapa <> 'todas' THEN i.etapa
                WHEN staging.sem_acento(i.titulo) ~ 'anos iniciais' THEN 'anos_iniciais'
                WHEN staging.sem_acento(i.titulo) ~ 'anos finais' THEN 'anos_finais'
                WHEN staging.sem_acento(i.titulo) ~ 'medio' THEN 'ensino_medio' END AS etapa,
           i.nivel,
           i.co_municipio::int    AS cod_ibge,
           i.co_entidade::bigint  AS co_entidade,
           i.rede, i.data_coleta,
           staging.sem_acento(e.key) AS n,
           e.key AS rotulo,
           (e.value #>> '{}')::numeric AS valor
    FROM raw.inep_ideb i
    CROSS JOIN LATERAL jsonb_each(i.dados) e
    WHERE jsonb_typeof(e.value) = 'number'
), medidas AS (
    SELECT b.*,
        CASE
            WHEN n ~ '^metas' THEN 'meta'
            WHEN n ~ '^ideb' THEN 'ideb'
            WHEN n ~ '^nota saeb' AND n ~ 'padronizada' THEN 'nota_n'
            WHEN n ~ '^nota saeb' AND n ~ 'matematica' THEN 'nota_mat'
            WHEN n ~ '^nota saeb' AND n ~ 'portuguesa' THEN 'nota_port'
            WHEN n ~ '^taxa de aprovacao' AND n ~ 'rendimento' THEN 'rendimento'
            WHEN n ~ '^taxa de aprovacao'
             AND n ~ '\| (1o ao 5o ano|6o a 9o ano|total)$' THEN 'aprovacao'
        END AS medida,
        CASE WHEN n ~ '^metas' THEN substring(rotulo FROM '\|\s*((?:19|20)\d{2})\d?\s*$')
             ELSE substring(rotulo FROM '((?:19|20)\d{2})') END::int AS ano
    FROM base b
)
SELECT edicao, etapa, nivel, ano, cod_ibge, co_entidade, rede,
       max(valor) FILTER (WHERE medida = 'ideb'),
       max(valor) FILTER (WHERE medida = 'meta'),
       max(valor) FILTER (WHERE medida = 'nota_n'),
       max(valor) FILTER (WHERE medida = 'nota_mat'),
       max(valor) FILTER (WHERE medida = 'nota_port'),
       max(valor) FILTER (WHERE medida = 'rendimento'),
       max(valor) FILTER (WHERE medida = 'aprovacao'),
       max(data_coleta)
FROM medidas
WHERE etapa IS NOT NULL AND medida IS NOT NULL AND ano IS NOT NULL
GROUP BY edicao, etapa, nivel, ano, cod_ibge, co_entidade, rede;
