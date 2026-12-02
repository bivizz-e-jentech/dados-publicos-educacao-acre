-- Transferencias da Uniao para o Estado do Acre e os 22 municipios registradas no Transferegov.br:
--   Transferencia especial: emendas parlamentares individuais ("PIX"), um plano de acao por emenda,
--                           com a area de politica publica escolhida pelo ente;
--   Fundo a fundo:          repasses de fundos federais (cultura, seguranca, assistencia...) aos
--                           fundos do ente, com o programa e o orgao repassador.
-- Uma linha por plano de acao. educacao = area "12-Educacao" (especiais) ou orgao/programa de
-- educacao (fundo a fundo). Valores sao os do plano (pactuados), nao o pago.
-- Origem: raw.transferegov_especiais_plano, raw.transferegov_especiais_executor e
-- raw.transferegov_fundoafundo_plano (coletores/transferegov.py).
-- Convenios e contratos de repasse (Discricionarias e Legais) estao em fato_cgu_convenio.
DROP TABLE IF EXISTS analitico.fato_transferegov;
CREATE TABLE analitico.fato_transferegov AS
WITH exe AS (
    SELECT id_plano_acao,
           string_agg(DISTINCT nome_executor, '; ') AS executor,
           string_agg(DISTINCT objeto_executor, ' | ') AS objeto
    FROM raw.transferegov_especiais_executor GROUP BY 1),
esp AS (
    SELECT 'ESP-' || p.id_plano_acao AS plano_id,
           'Transferência especial' AS modalidade,
           p.codigo_plano_acao AS codigo_plano,
           p.ano_plano_acao::int AS ano,
           p.situacao_plano_acao AS situacao,
           p.nome_beneficiario AS ente_recebedor,
           p.cnpj_beneficiario AS ente_cnpj,
           CASE WHEN p.nome_beneficiario ~* '^ESTADO' THEN 'Estadual' ELSE 'Municipal' END AS esfera,
           CASE WHEN p.nome_beneficiario !~* '^ESTADO' THEN
               (SELECT m.cod_ibge FROM analitico.dim_municipio m
                 WHERE staging.sem_acento(m.nome) =
                       staging.sem_acento(regexp_replace(p.nome_beneficiario, '^MUNICIPIO DE ', '', 'i')))
           END AS cod_ibge,
           p.codigo_descricao_areas_politicas_publicas_plano_acao AS area_politica_publica,
           coalesce(p.codigo_descricao_areas_politicas_publicas_plano_acao ~ '12-Educa', false) AS educacao,
           p.nome_parlamentar_emenda_plano_acao AS parlamentar,
           p.numero_emenda_parlamentar_plano_acao AS emenda,
           NULL::text AS orgao_repassador,
           NULL::text AS programa,
           coalesce(e.objeto, p.detalhamento_objeto, p.nome_objeto) AS objeto,
           e.executor,
           p.categoria_despesa_plano_acao AS categoria_despesa,
           p.valor_custeio_plano_acao::numeric AS valor_custeio,
           p.valor_investimento_plano_acao::numeric AS valor_investimento,
           coalesce(p.valor_custeio_plano_acao::numeric, 0) + coalesce(p.valor_investimento_plano_acao::numeric, 0) AS valor_total,
           NULL::date AS vigencia_inicio,
           NULL::date AS vigencia_fim,
           p.data_coleta
    FROM raw.transferegov_especiais_plano p
    LEFT JOIN exe e USING (id_plano_acao)),
faf AS (
    SELECT 'FAF-' || p.id_plano_acao,
           'Fundo a fundo',
           p.codigo_plano_acao,
           coalesce(p.ano_programa::int, extract(year FROM left(p.data_inicio_vigencia_plano_acao, 10)::date)::int),
           p.situacao_plano_acao,
           p.nome_ente_recebedor_plano_acao,
           p.cnpj_ente_recebedor_plano_acao,
           CASE WHEN p.descricao_tipo_unidade_ente_plano_acao ~* 'estadual' THEN 'Estadual' ELSE 'Municipal' END,
           CASE WHEN p.descricao_tipo_unidade_ente_plano_acao !~* 'estadual'
                THEN nullif(p.codigo_ibge_municipio_ente_recebedor_plano_acao, '')::int END,
           NULL::text,
           coalesce(p.sigla_orgao_repassador_plano_acao IN ('FNDE', 'MEC')
                    OR staging.sem_acento(coalesce(p.nome_programa, '')) ~ '\m(educa|escola)', false),   -- \m: inicio de palavra ("reducao" nao conta)
           NULL::text,
           NULL::text,
           p.sigla_orgao_repassador_plano_acao,
           p.nome_programa,
           p.objetivos_plano_acao,
           NULL::text,
           NULL::text,
           p.valor_total_custeio_plano_acao::numeric,
           p.valor_total_investimento_plano_acao::numeric,
           p.valor_total_plano_acao::numeric,
           left(p.data_inicio_vigencia_plano_acao, 10)::date,
           left(p.data_fim_vigencia_plano_acao, 10)::date,
           p.data_coleta
    FROM raw.transferegov_fundoafundo_plano p)
SELECT * FROM esp
UNION ALL
SELECT * FROM faf;

ALTER TABLE analitico.fato_transferegov ADD PRIMARY KEY (plano_id);
COMMENT ON TABLE analitico.fato_transferegov IS
    'Transferencias da Uniao ao Estado do Acre e aos municipios no Transferegov.br (transferencias especiais e fundo a fundo), um plano de acao por linha; educacao = area de politica publica 12 ou programa de educacao. Valores pactuados.';
COMMENT ON COLUMN analitico.fato_transferegov.area_politica_publica IS 'Area escolhida pelo ente no plano da transferencia especial (ex.: 12-Educacao / 368-Educacao Basica).';
COMMENT ON COLUMN analitico.fato_transferegov.executor IS 'Orgao/entidade que executa o plano (so nos planos de educacao das transferencias especiais).';
