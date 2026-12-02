-- Indicadores Educacionais do Inep (Acre: escolas, municipios e UF), 2010 em diante, em
-- formato longo: uma linha por entidade x ano x medida x etapa.
-- fontes: raw.inep_indicadores
-- gera: analitico.fato_inep_indicador
-- (pulado quando a fonte nao mudou desde a ultima execucao boa: ver orquestracao/executar.py)
-- Origem: raw.inep_indicadores (coletores/inep_indicadores.py), rotulos montados do cabecalho
-- das planilhas. Aqui os rotulos (que mudam de layout ao longo dos anos) viram medida + etapa.
-- So entram as etapas agregadas (anos iniciais, finais, fundamental, medio, infantil, EJA);
-- series/anos individuais continuam no raw.
CREATE TABLE IF NOT EXISTS analitico.fato_inep_indicador (
    indicador      text,     -- rendimento | distorcao | alunos_turma | horas_aula | formacao_docente |
                             -- complexidade_gestao | esforco_docente | regularidade_docente |
                             -- docentes_superior | nao_resposta | remuneracao_docente
    medida         text,     -- taxa_aprovacao, taxa_reprovacao, taxa_abandono, taxa_distorcao_idade_serie,
                             -- media_alunos_turma, media_horas_aula, afd_grupo_1..5
    etapa          text,
    nivel          text,     -- escola | municipio | uf
    ano            integer,
    cod_ibge       integer,
    co_entidade    bigint,
    rede           text,     -- Total | Pública | Estadual | Municipal | Federal | Privada
    localizacao    text,     -- Total | Urbana | Rural
    valor          numeric(12,4),
    rotulo_origem  text,
    data_coleta    timestamp
);

TRUNCATE analitico.fato_inep_indicador;

INSERT INTO analitico.fato_inep_indicador
WITH base AS (
    SELECT i.indicador, i.nivel,
           coalesce(i.ano::int, i.ano_arquivo::int)               AS ano,
           i.co_municipio::int                                    AS cod_ibge,
           i.co_entidade::bigint                                  AS co_entidade,
           i.rede, i.localizacao, i.data_coleta,
           e.key                                                  AS rotulo,
           staging.sem_acento(e.key)                              AS n,
           staging.sem_acento(regexp_replace(e.key, '^.*\|\s*', '')) AS folha,
           -- contexto da etapa: so as ultimas partes do rotulo. As primeiras podem ser
           -- descricoes longas ("... Fundamental de 8 e 9 Anos e Medio ...") que confundem.
           staging.sem_acento(array_to_string((string_to_array(e.key, ' | '))[
               greatest(1, cardinality(string_to_array(e.key, ' | ')) -
                           CASE WHEN i.indicador = 'formacao_docente' THEN 2 ELSE 1 END):], ' | ')) AS ctx,
           (e.value #>> '{}')::numeric                            AS valor
    FROM raw.inep_indicadores i
    CROSS JOIN LATERAL jsonb_each(i.dados) e
    WHERE jsonb_typeof(e.value) = 'number'
), classificado AS (
    SELECT b.*,
        CASE b.indicador
            WHEN 'rendimento' THEN
                CASE WHEN n ~ 'reprova' THEN 'taxa_reprovacao'
                     WHEN n ~ 'abandono' THEN 'taxa_abandono'
                     WHEN n ~ 'aprova' THEN 'taxa_aprovacao' END
            WHEN 'distorcao' THEN 'taxa_distorcao_idade_serie'
            WHEN 'alunos_turma' THEN 'media_alunos_turma'
            WHEN 'horas_aula' THEN 'media_horas_aula'
            WHEN 'formacao_docente' THEN
                'afd_grupo_' || substring(folha FROM 'grupo ?([1-5])')
        END AS medida,
        CASE
            WHEN ctx ~ '(^eja|\| eja|jovens e adultos)' THEN
                CASE WHEN ctx ~ 'medio' THEN 'eja_medio'
                     WHEN ctx ~ 'fundamental' THEN 'eja_fundamental' ELSE 'eja' END
            -- formacao docente: a coluna do Ensino Medio nao tem subdivisao e herda
            -- "Anos Finais" da vizinha no cabecalho; o segmento "Ensino Medio" decide
            WHEN b.indicador = 'formacao_docente' AND ctx ~ '(^|\| )ensino medio' THEN 'medio'
            WHEN ctx ~ '(anos iniciais|1o ao? 5o|1a a 4a)' THEN 'fundamental_anos_iniciais'
            WHEN ctx ~ '(anos finais|6o ao? 9o|5a a 8a)' THEN 'fundamental_anos_finais'
            WHEN ctx ~ 'creche' THEN 'infantil_creche'
            WHEN ctx ~ 'pre-? ?escola' THEN 'infantil_pre_escola'
            -- formacao docente: a ultima parte do rotulo e o grupo, nao "Total"
            WHEN b.indicador = 'formacao_docente' THEN
                CASE WHEN ctx ~ 'infantil' THEN 'infantil'
                     WHEN ctx ~ 'fundamental' AND ctx ~ 'total' THEN 'fundamental'
                     WHEN ctx ~ 'medio' THEN 'medio' END
            -- "Medio Nao-Seriado" e modalidade a parte, nao o total do medio
            WHEN folha ~ 'nao-? ?seriad' THEN NULL
            WHEN ctx ~ 'infantil' AND folha ~ 'total' THEN 'infantil'
            WHEN ctx ~ 'medio' AND folha ~ 'total' THEN 'medio'
            WHEN ctx ~ 'fundamental' AND folha ~ 'total' THEN 'fundamental'
        END AS etapa
    FROM base b
)
SELECT indicador, medida, etapa, nivel, ano, cod_ibge, co_entidade, rede, localizacao,
       valor, rotulo, data_coleta
FROM classificado
WHERE medida IS NOT NULL AND etapa IS NOT NULL
  AND ano BETWEEN 2010 AND 2026;

-- ---------------------------------------------------------------------------------------
-- Indicadores acrescentados em 11/2026 (documento executivo do Mapa da Educacao):
--   complexidade_gestao  icg_nivel (escola: nivel 1-6) | icg_pct_escolas_nivel_1..6 (municipio/UF)
--   esforco_docente      ied_pct_docentes_nivel_1..6, por etapa
--   regularidade_docente ird_media (0 a 5: quanto mais alto, mais regular o corpo docente) |
--                        ird_pct_escolas_baixa / _media_baixa / _media_alta / _alta (municipio/UF)
--   docentes_superior    pct_docentes_superior, por etapa
--   nao_resposta         taxa_nao_resposta (alunos sem informacao de rendimento), por etapa
--   remuneracao_docente  rem_num_docentes, rem_pct_localizados_rais, rem_bruta_media, rem_bruta_mediana,
--                        rem_40h_media (padronizada p/ 40h), rem_carga_horaria_semanal (municipio/UF,
--                        2014-2021, dados da RAIS; so escolaridade "Total")
-- Nestes, o nivel vem da propria linha (em 2013-2015 o arquivo "de escolas" traz tambem
-- tabelas de municipio e UF) e a etapa vem do rotulo inteiro.
INSERT INTO analitico.fato_inep_indicador
WITH base AS (
    SELECT i.indicador,
           CASE WHEN i.co_entidade IS NOT NULL THEN 'escola'
                WHEN i.co_municipio IS NOT NULL THEN 'municipio' ELSE 'uf' END   AS nivel,
           coalesce(i.ano::int, i.ano_arquivo::int)                               AS ano,
           i.co_municipio::int                                                    AS cod_ibge,
           i.co_entidade::bigint                                                  AS co_entidade,
           i.rede, i.localizacao, i.data_coleta,
           e.key                                                                  AS rotulo,
           staging.sem_acento(e.key)                                              AS n,
           staging.sem_acento(regexp_replace(e.key, '^.*\|\s*', ''))              AS folha,
           CASE WHEN jsonb_typeof(e.value) = 'number' THEN (e.value #>> '{}')::numeric
                ELSE substring(e.value #>> '{}' FROM 'N[ií]vel\s*([1-6])')::numeric END AS valor,
           staging.sem_acento(coalesce(i.dados->>'Escolaridade do docente',
                                       i.dados->>'Escolaridade do Docente', 'Total'))  AS escolaridade
    FROM raw.inep_indicadores i
    CROSS JOIN LATERAL jsonb_each(i.dados) e
    WHERE i.indicador IN ('complexidade_gestao', 'esforco_docente', 'regularidade_docente',
                          'docentes_superior', 'nao_resposta', 'remuneracao_docente')
      AND (jsonb_typeof(e.value) = 'number'
           OR (i.indicador = 'complexidade_gestao' AND e.value #>> '{}' ~ 'N[ií]vel\s*[1-6]'))
      AND e.key !~* '^(ano|c[oó]digo|n[uú]mero de escolas)'
), classificado AS (
    SELECT b.*,
        CASE b.indicador
            WHEN 'complexidade_gestao' THEN
                CASE WHEN n ~ 'percentual' THEN 'icg_pct_escolas_nivel_' || substring(folha FROM '([1-6])')
                     WHEN n ~ 'nivel de complexidade' THEN 'icg_nivel' END
            WHEN 'esforco_docente' THEN 'ied_pct_docentes_nivel_' || substring(folha FROM '([1-6])')
            WHEN 'regularidade_docente' THEN
                CASE WHEN n ~ '^media do indicador' THEN 'ird_media'
                     WHEN n ~ 'percentual' AND n ~ 'media-baixa' THEN 'ird_pct_escolas_media_baixa'
                     WHEN n ~ 'percentual' AND n ~ 'media-alta' THEN 'ird_pct_escolas_media_alta'
                     WHEN n ~ 'percentual' AND n ~ 'baixa' THEN 'ird_pct_escolas_baixa'
                     WHEN n ~ 'percentual' AND n ~ 'alta' THEN 'ird_pct_escolas_alta' END
            WHEN 'docentes_superior' THEN 'pct_docentes_superior'
            WHEN 'nao_resposta' THEN 'taxa_nao_resposta'
            WHEN 'remuneracao_docente' THEN
                CASE WHEN n ~ 'numero de docentes' THEN 'rem_num_docentes'
                     WHEN n ~ 'localizados' AND n ~ '%' THEN 'rem_pct_localizados_rais'
                     WHEN n ~ 'carga horaria' THEN 'rem_carga_horaria_semanal'
                     WHEN n ~ '40 ?h' THEN 'rem_40h_media'
                     -- "mediana" contem "media": testar antes
                     WHEN n ~ 'bruta' AND folha ~ '^mediana' THEN 'rem_bruta_mediana'
                     WHEN n ~ 'bruta' AND folha ~ '^media' THEN 'rem_bruta_media' END
        END AS medida,
        CASE
            WHEN b.indicador IN ('complexidade_gestao', 'regularidade_docente', 'remuneracao_docente')
                THEN 'todas'
            -- series/anos individuais (1o ano, 2a serie...) ficam fora, como nos demais
            -- ("Anos Finais (6o ao 9o Ano)" e agregado, nao serie)
            WHEN folha ~ '([0-9]+ ?(o|a|º|ª) ?(ano|serie)|serie [0-9])' AND folha !~ 'anos (iniciais|finais)' THEN NULL
            WHEN n ~ '(\| eja|jovens e adultos)' THEN
                CASE WHEN n ~ 'medio' THEN 'eja_medio' WHEN n ~ 'fundamental' THEN 'eja_fundamental' ELSE 'eja' END
            WHEN n ~ 'ensino medio' THEN CASE WHEN n ~ 'nao-? ?seriad' THEN NULL ELSE 'medio' END
            WHEN n ~ 'anos iniciais' THEN 'fundamental_anos_iniciais'
            WHEN n ~ 'anos finais' THEN 'fundamental_anos_finais'
            WHEN n ~ 'creche' THEN 'infantil_creche'
            WHEN n ~ 'pre-? ?escola' THEN 'infantil_pre_escola'
            WHEN n ~ 'infantil' THEN 'infantil'
            WHEN n ~ 'fundamental' THEN 'fundamental'
        END AS etapa
    FROM base b
    WHERE b.escolaridade = 'total'
)
SELECT indicador, medida, etapa, nivel, ano, cod_ibge, co_entidade, rede, localizacao,
       valor, rotulo, data_coleta
FROM classificado
WHERE medida IS NOT NULL AND etapa IS NOT NULL AND valor IS NOT NULL
  AND ano BETWEEN 2010 AND 2026;
