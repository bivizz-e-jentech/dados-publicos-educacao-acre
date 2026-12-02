-- Obras de educacao no Acre cadastradas no ObrasGov.br (tipo "Educacao" ou repassador
-- MEC/FNDE). Uma linha por projeto. Origem: raw.obrasgov_projeto_investimento (API publica,
-- coletores/obrasgov.py).
-- Obras que sairam da fonte continuam aqui, com removida_da_fonte = true e a data em que
-- sumiram: as que sairam da API atual (ultima versao em historico.versao) e as que so
-- existiam na API antiga, desativada em 11/2026 (raw.obrasgov_projetos, congelada; mesmo id).
DROP TABLE IF EXISTS analitico.fato_obra_educacao;
CREATE TABLE analitico.fato_obra_educacao (
    id_unico               text PRIMARY KEY,
    nome                   text,
    descricao              text,
    situacao               text,      -- Cadastrada | Em execucao | Concluida | Inacabada | Paralisada | Cancelada
    especie                text,      -- Construcao | Reforma | Ampliacao...
    natureza               text,
    tipo                   text,
    subtipo                text,
    executor               text,
    repassador             text,
    cod_ibge               integer,   -- pelo executor (municipio) ou pelo municipio citado no nome/descricao
    data_inicial_prevista  date,
    data_final_prevista    date,
    data_inicial_efetiva   date,
    data_final_efetiva     date,
    data_situacao          date,      -- so na API antiga; na atual, NULL
    data_cadastro          date,
    valor_previsto         numeric(18,2),
    latitude               numeric,
    longitude              numeric,
    data_coleta            timestamp,
    removida_da_fonte      boolean,
    removida_em            date
);

WITH atual AS (
    SELECT o.*, NULL::timestamp AS removida_em FROM raw.obrasgov_projeto_investimento o
    UNION ALL
    -- ultima versao de cada obra que saiu da API atual
    SELECT r.*, h.removido_em
    FROM (SELECT DISTINCT ON (v.dados->>'id_projeto_investimento') v.dados, v.removido_em
          FROM historico.versao v
          WHERE v.tabela = 'obrasgov_projeto_investimento' AND v.removido_em IS NOT NULL
            AND NOT EXISTS (SELECT 1 FROM raw.obrasgov_projeto_investimento o
                            WHERE o.id_projeto_investimento = v.dados->>'id_projeto_investimento')
          ORDER BY v.dados->>'id_projeto_investimento', v.removido_em DESC) h,
         jsonb_populate_record(NULL::raw.obrasgov_projeto_investimento, h.dados) r),
nova AS (
    SELECT a.id_projeto_investimento AS id_unico,
           a.desc_nome AS nome,
           a.desc_projeto AS descricao,
           a.situacao,
           a.especie_intervencao AS especie,
           a.natureza_intervencao AS natureza,
           (SELECT string_agg(DISTINCT x->>'tipo', '; ') FROM jsonb_array_elements(a.eixos_tipos) x) AS tipo,
           (SELECT string_agg(DISTINCT x->>'subtipo', '; ') FROM jsonb_array_elements(a.eixos_tipos) x) AS subtipo,
           (SELECT string_agg(DISTINCT x->>'organizacao_executor', '; ') FROM jsonb_array_elements(a.executores) x) AS executor,
           (SELECT string_agg(DISTINCT x->>'organizacao_repassador', '; ') FROM jsonb_array_elements(a.repassadores) x) AS repassador,
           nullif(a.dt_inicial_prevista, '')::date AS data_inicial_prevista,
           nullif(a.dt_final_prevista, '')::date AS data_final_prevista,
           nullif(a.dt_inicial_efetiva, '')::date AS data_inicial_efetiva,
           nullif(a.dt_final_efetiva, '')::date AS data_final_efetiva,
           NULL::date AS data_situacao,
           nullif(a.dt_cadastro, '')::date AS data_cadastro,
           (SELECT sum((x->>'vl_investimento_previsto')::numeric) FROM jsonb_array_elements(a.investimentos_previstos) x) AS valor_previsto,
           -- coordenada: a API as vezes traz sujeira ("7.58161000099327)"); fica so numero dentro do Acre
           (SELECT v FROM (SELECT (regexp_match(x->>'latitude', '-?\d+(?:\.\d+)?'))[1]::numeric AS v
                           FROM jsonb_array_elements(a.pins) x) c
             WHERE v BETWEEN -12 AND -6 LIMIT 1) AS latitude,
           (SELECT v FROM (SELECT (regexp_match(x->>'longitude', '-?\d+(?:\.\d+)?'))[1]::numeric AS v
                           FROM jsonb_array_elements(a.pins) x) c
             WHERE v BETWEEN -75 AND -66 LIMIT 1) AS longitude,
           a.data_coleta,
           a.removida_em,
           EXISTS (SELECT 1 FROM jsonb_array_elements(a.eixos_tipos) x WHERE x->>'tipo' = 'Educação')
             OR EXISTS (SELECT 1 FROM jsonb_array_elements(a.repassadores) x
                        WHERE staging.sem_acento(x->>'organizacao_repassador') ~ '(ministerio da educacao|desenvolvimento da educacao)')
             AS educacao
    FROM atual a),
antiga AS (   -- so na API antiga (raw congelado): saiu da fonte quando a API mudou
    SELECT p."idUnico" AS id_unico, p.nome, p.descricao, p.situacao, p.especie, p.natureza,
           (SELECT string_agg(DISTINCT x->>'descricao', '; ') FROM jsonb_array_elements(p."tipos") x),
           (SELECT string_agg(DISTINCT x->>'descricao', '; ') FROM jsonb_array_elements(p."subTipos") x),
           (SELECT string_agg(DISTINCT x->>'nome', '; ') FROM jsonb_array_elements(p.executores) x),
           (SELECT string_agg(DISTINCT x->>'nome', '; ') FROM jsonb_array_elements(p.repassadores) x),
           nullif(p."dataInicialPrevista", '')::date, nullif(p."dataFinalPrevista", '')::date,
           nullif(p."dataInicialEfetiva", '')::date, nullif(p."dataFinalEfetiva", '')::date,
           nullif(left(p."dataSituacao", 10), '')::date, NULL::date,
           (SELECT sum((x->>'valorInvestimentoPrevisto')::numeric) FROM jsonb_array_elements(p."fontesDeRecurso") x),
           NULL::numeric, NULL::numeric,
           p.data_coleta,
           p.data_coleta AS removida_em,
           EXISTS (SELECT 1 FROM jsonb_array_elements(p."tipos") x WHERE x->>'descricao' = 'Educação')
             OR EXISTS (SELECT 1 FROM jsonb_array_elements(p.repassadores) x
                        WHERE staging.sem_acento(x->>'nome') ~ '(ministerio da educacao|desenvolvimento da educacao)')
    FROM raw.obrasgov_projetos p
    WHERE NOT EXISTS (SELECT 1 FROM atual a WHERE a.id_projeto_investimento = p."idUnico")),
todas AS (SELECT * FROM nova UNION ALL SELECT * FROM antiga)
INSERT INTO analitico.fato_obra_educacao
SELECT t.id_unico, t.nome, t.descricao, t.situacao, t.especie, t.natureza, t.tipo, t.subtipo,
       t.executor, t.repassador,
       -- municipio: pelo executor ("MUNICIPIO DE FEIJO") ou pelo nome do municipio citado no
       -- nome/descricao da obra (o nome mais longo vence: "Porto Acre" antes de outro)
       coalesce(
         (SELECT m.cod_ibge FROM unnest(string_to_array(t.executor, '; ')) e(nome)
            JOIN analitico.dim_municipio m
              ON staging.sem_acento(m.nome) =
                 staging.sem_acento(regexp_replace(e.nome, '^(MUNICIPIO|PREFEITURA MUNICIPAL) DE ', '', 'i'))
           LIMIT 1),
         (SELECT m.cod_ibge FROM analitico.dim_municipio m
           WHERE staging.sem_acento(coalesce(t.nome, '') || ' ' || coalesce(t.descricao, ''))
                 ~ ('(^|[^a-z])' || staging.sem_acento(m.nome) || '([^a-z]|$)')
           ORDER BY length(m.nome) DESC LIMIT 1)),
       t.data_inicial_prevista, t.data_final_prevista, t.data_inicial_efetiva, t.data_final_efetiva,
       t.data_situacao, t.data_cadastro, t.valor_previsto, t.latitude, t.longitude, t.data_coleta,
       t.removida_em IS NOT NULL, t.removida_em::date
FROM todas t
WHERE t.educacao;
