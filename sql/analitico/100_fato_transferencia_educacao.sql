-- Transferencias federais de educacao para o Acre (estado, municipios e escolas), 2014 em
-- diante, por mes e programa. Origem: raw.cgu_transferencias_educacao
-- (coletores/cgu_transferencias.py, download em lote do Portal da Transparencia).
-- Programa classificado pelo nome da acao orcamentaria. O PDDE vai direto para a escola
-- (favorecido = conselho escolar / unidade executora).
-- Obs.: a complementacao da Uniao ao Fundeb tambem aparece em
-- fato_tesouro_transferencia (visao do Tesouro); nao somar as duas.
CREATE TABLE IF NOT EXISTS analitico.fato_transferencia_educacao (
    competencia         date,
    ano                 integer,
    mes                 integer,
    programa            text,   -- PNAE | PDDE | PNATE | Caminho da Escola | Fundeb (complementacao)
                                -- | Salario-Educacao | Infraestrutura escolar
                                -- | Educacao Infantil (manutencao) | Outros
    acao                text,
    nome_acao           text,
    orgao               text,
    tipo_transferencia  text,
    esfera              text,   -- estado | municipio | entidade (escolas, conselhos)
    cod_ibge            integer,
    municipio           text,
    favorecido_codigo   text,
    favorecido_nome     text,
    valor               numeric(18,2),
    data_coleta         timestamp
);

TRUNCATE analitico.fato_transferencia_educacao;

INSERT INTO analitico.fato_transferencia_educacao
SELECT to_date(t.competencia, 'YYYYMM'),
       left(t.competencia, 4)::int,
       right(t.competencia, 2)::int,
       CASE
           WHEN a ~ 'alimentacao escolar'                          THEN 'PNAE'
           WHEN a ~ 'dinheiro direto na escola'                    THEN 'PDDE'
           WHEN a ~ '(caminho da escola|veiculos)'                 THEN 'Caminho da Escola'
           WHEN a ~ 'transporte escolar'                           THEN 'PNATE'
           WHEN a ~ '(fundo de manutencao e desenvolvimento|fundeb)' THEN 'Fundeb (complementação)'
           WHEN a ~ 'salario-? ?educacao'                          THEN 'Salário-Educação'
           WHEN a ~ '(implantacao de escolas|infraestrutura|construcao|quadra|creche|reestruturacao|estruturas esportivas)'
                                                                   THEN 'Infraestrutura escolar'
           WHEN a ~ 'manutencao da educacao infantil'              THEN 'Educação Infantil (manutenção)'
           ELSE 'Outros'
       END,
       t.acao,
       t.nome_acao,
       t.nome_orgao,
       t.tipo_transferencia,
       CASE WHEN t.tipo_favorecido ~* 'municipal' THEN 'municipio'
            WHEN t.tipo_favorecido ~* 'estadual' THEN 'estado'
            ELSE 'entidade' END,
       m.cod_ibge,
       coalesce(m.nome, nullif(t.nome_municipio, '')),
       t.codigo_favorecido,
       t.nome_favorecido,
       t.valor_transferido::numeric,
       t.data_coleta
FROM (SELECT r.*, staging.sem_acento(coalesce(r.nome_acao, '')) AS a
      FROM raw.cgu_transferencias_educacao r) t
LEFT JOIN analitico.dim_municipio m
       ON staging.sem_acento(m.nome) = staging.sem_acento(nullif(t.nome_municipio, ''))
WHERE left(t.competencia, 4)::int BETWEEN 2010 AND 2026;
