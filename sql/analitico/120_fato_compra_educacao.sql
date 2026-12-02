-- Contratacoes (compras) de educacao publicadas no PNCP no Acre, 2021 em diante:
-- por unidade de educacao (criterio = unidade) ou por objeto de educacao (criterio = objeto).
-- Valores estimados de registro de precos sao teto, nao gasto. Origem: raw.pncp_contratacoes_educacao (coletores/pncp.py).
CREATE TABLE IF NOT EXISTS analitico.fato_compra_educacao (
    numero_controle_pncp  text PRIMARY KEY,
    criterio              text,      -- unidade (orgao/unidade de educacao) | objeto (compra de educacao)
    ano_compra            integer,
    data_publicacao       date,
    esfera                text,      -- Federal | Estadual | Municipal
    orgao_cnpj            text,
    orgao                 text,
    unidade               text,
    cod_ibge              integer,
    municipio             text,
    modalidade            text,
    situacao              text,
    objeto                text,
    registro_de_precos    boolean,
    valor_estimado        numeric(18,2),
    valor_homologado      numeric(18,2),
    link                  text,
    data_coleta           timestamp
);

-- tabela criada antes da coluna criterio existir
ALTER TABLE analitico.fato_compra_educacao ADD COLUMN IF NOT EXISTS criterio text;

TRUNCATE analitico.fato_compra_educacao;

INSERT INTO analitico.fato_compra_educacao (
    numero_controle_pncp, criterio, ano_compra, data_publicacao, esfera, orgao_cnpj, orgao,
    unidade, cod_ibge, municipio, modalidade, situacao, objeto, registro_de_precos,
    valor_estimado, valor_homologado, link, data_coleta)
SELECT DISTINCT ON (numero_controle_pncp)
       numero_controle_pncp,
       criterio,
       ano_compra::int,
       left(data_publicacao, 10)::date,
       CASE orgao_esfera WHEN 'F' THEN 'Federal' WHEN 'E' THEN 'Estadual'
                         WHEN 'M' THEN 'Municipal' WHEN 'N' THEN 'Não se aplica'
                         ELSE orgao_esfera END,
       orgao_cnpj, orgao_nome, unidade_nome,
       nullif(cod_ibge, '')::int,
       municipio, modalidade, situacao, objeto,
       srp::boolean,
       valor_estimado::numeric, valor_homologado::numeric,
       'https://pncp.gov.br/app/editais/' || orgao_cnpj || '/' || ano_compra || '/' ||
           (dados->>'sequencialCompra'),
       data_coleta
FROM raw.pncp_contratacoes_educacao
-- Pelo objeto entram compras de escolas de governo/judiciais e de orgaos fora da educacao
-- basica que citam "escola"/"alunos": ficam no raw, fora do analitico.
-- Observacao: a SEICT ("EAC-SECRETARIA DE EST.INDUST.CIENCIA E TECNOL") e a central de
-- compras do Estado e compra para a rede estadual de ensino: essas compras ficam.
WHERE NOT (criterio = 'objeto' AND staging.sem_acento(coalesce(orgao_nome, '') || ' ' ||
           coalesce(unidade_nome, '')) ~
           '(defensoria|tribunal|ministerio publico|assembleia|camara municipal|policia|justica e seguranca)')
ORDER BY numero_controle_pncp, data_coleta DESC;
