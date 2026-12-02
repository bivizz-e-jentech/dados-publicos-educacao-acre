-- Despesas (empenhos) dos orgaos de educacao do Estado do Acre, pelo Portal da
-- Transparencia do Acre (exportacao manual: SEE, FUNDEB, IEPTEC...). Uma linha por empenho.
-- Origem: raw.transparencia_ac_despesas (coletores/transparencia_ac.py).
-- Se o mesmo empenho aparecer em dois arquivos, vale o arquivo mais recente.
CREATE TABLE IF NOT EXISTS analitico.fato_despesa_estado_educacao (
    ano                 integer,
    orgao               text,
    numero_empenho      text,
    data_empenho        date,
    credor              text,
    credor_documento    text,      -- CNPJ completo; CPF ja vem mascarado pelo portal
    tipo_credor         text,      -- pessoa juridica | pessoa fisica
    classe_credor       text,      -- DIARIAS, REPASSES, FORNECEDOR, PRESTADOR DE SERVICO...
    elemento_codigo     text,
    elemento            text,
    fonte               text,
    funcao              text,
    subfuncao_codigo    text,
    subfuncao           text,
    historico           text,
    valor_empenhado     numeric(18,2),
    valor_liquidado     numeric(18,2),
    valor_pago          numeric(18,2),
    arquivo_origem      text,
    data_coleta         timestamp
);

TRUNCATE analitico.fato_despesa_estado_educacao;

INSERT INTO analitico.fato_despesa_estado_educacao
SELECT DISTINCT ON (ano, orgao, numero_empenho)
       ano::int,
       orgao,
       numero_empenho,
       to_date(nullif(data_empenho, ''), 'DD/MM/YYYY'),
       nome_credor,
       nullif(cnpj_cpf, ''),
       CASE WHEN cnpj_cpf ~ '/' THEN 'pessoa jurídica' WHEN cnpj_cpf <> '' THEN 'pessoa física' END,
       classe_credor,
       elemento_despesa,
       elemento_despesa_descricao,
       fonte,
       funcao_descricao,
       subfuncao,
       subfuncao_descricao,
       historico,
       valor_empenho::numeric,
       valor_liquidado::numeric,
       valor_pago::numeric,
       arquivo,
       data_coleta
FROM raw.transparencia_ac_despesas
WHERE ano ~ '^\d{4}$'
ORDER BY ano, orgao, numero_empenho, data_arquivo DESC;
