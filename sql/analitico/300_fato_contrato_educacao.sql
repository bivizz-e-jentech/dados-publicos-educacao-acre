-- Contratos publicados no PNCP pelas unidades de educacao do Acre (SEE, IEPTEC, IFAC, Secretaria
-- Municipal de Educacao de Rio Branco), 2021 em diante. Uma linha por contrato.
-- Liga com fato_compra_educacao pela compra de origem (numero_controle_pncp_compra).
-- contrato_numero_ano: numero e ano do contrato (69/2026), chave para cruzar com controles
-- de contratos mantidos fora do PNCP.
-- CPF de fornecedor pessoa fisica vem mascarado do coletor (***.456.789-**).
-- Origem: raw.pncp_contratos_educacao (coletores/pncp_contratos.py).
DO $$
BEGIN
    IF to_regclass('raw.pncp_contratos_educacao') IS NULL THEN
        RAISE NOTICE 'raw.pncp_contratos_educacao ainda nao existe (primeira carga em andamento)';
        RETURN;
    END IF;
    DROP TABLE IF EXISTS analitico.fato_contrato_educacao;
    CREATE TABLE analitico.fato_contrato_educacao AS
    SELECT DISTINCT ON (numero_controle_pncp)
           numero_controle_pncp,
           numero_controle_pncp_compra,
           numero_controle_pncp_ata,
           CASE orgao_esfera WHEN 'F' THEN 'Federal' WHEN 'E' THEN 'Estadual'
                             WHEN 'M' THEN 'Municipal' ELSE orgao_esfera END AS esfera,
           orgao_cnpj,
           orgao_nome AS orgao,
           unidade_codigo::text AS unidade_codigo,
           unidade_nome AS unidade,
           nullif(cod_ibge::text, '')::int AS cod_ibge,
           municipio,
           ano_contrato::int AS ano_contrato,
           numero_contrato,
           nullif(ltrim((regexp_match(numero_contrato, '(\d+)'))[1], '0'), '') || '/' ||
               coalesce((regexp_match(numero_contrato, '/\s*(\d{4})'))[1], ano_contrato::text) AS contrato_numero_ano,
           processo,
           tipo_contrato,
           categoria,
           objeto,
           fornecedor_ni AS fornecedor_documento,
           fornecedor_nome,
           CASE fornecedor_tipo WHEN 'PJ' THEN 'Pessoa jurídica' WHEN 'PF' THEN 'Pessoa física'
                                WHEN 'PE' THEN 'Pessoa estrangeira' ELSE fornecedor_tipo END AS fornecedor_tipo,
           valor_inicial::numeric(18,2) AS valor_inicial,
           valor_global::numeric(18,2) AS valor_global,
           valor_acumulado::numeric(18,2) AS valor_acumulado,
           left(data_assinatura::text, 10)::date AS data_assinatura,
           left(data_vigencia_inicio::text, 10)::date AS vigencia_inicio,
           left(data_vigencia_fim::text, 10)::date AS vigencia_fim,
           CASE WHEN left(data_vigencia_fim::text, 10)::date < current_date THEN 'Encerrado'
                WHEN left(data_vigencia_inicio::text, 10)::date > current_date THEN 'A iniciar'
                ELSE 'Vigente' END AS situacao,
           left(data_publicacao::text, 10)::date AS data_publicacao,
           numero_retificacao::int AS numero_retificacao,
           'https://pncp.gov.br/app/contratos/' || orgao_cnpj || '/' || ano_contrato || '/' || sequencial_contrato AS link,
           data_coleta
    FROM raw.pncp_contratos_educacao
    ORDER BY numero_controle_pncp, data_coleta DESC;
    ALTER TABLE analitico.fato_contrato_educacao ADD PRIMARY KEY (numero_controle_pncp);
    CREATE INDEX ON analitico.fato_contrato_educacao (contrato_numero_ano);
    COMMENT ON TABLE analitico.fato_contrato_educacao IS
        'Contratos publicados no PNCP pelas unidades de educacao do Acre (SEE, IEPTEC, IFAC, SEME Rio Branco), 2021 em diante. Liga com fato_compra_educacao por numero_controle_pncp_compra.';
    COMMENT ON COLUMN analitico.fato_contrato_educacao.contrato_numero_ano IS 'Numero/ano do contrato (69/2026), chave para cruzar com controles de contratos mantidos fora do PNCP.';
END $$;
