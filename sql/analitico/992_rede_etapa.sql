-- Dimensoes de rede e de etapa, comuns a todas as tabelas de educacao.
--
-- Cada fonte do Inep chama a rede e a etapa de um jeito: "dependencia" no Censo e no Saeb, "rede"
-- no Ideb, nos Indicadores e na Alfabetizacao; "Publica (estadual e municipal)" na Alfabetizacao
-- e "Estadual e Municipal" no Saeb; "anos_iniciais" no Ideb e "fundamental_anos_iniciais" nos
-- Indicadores; "5o ano EF" no Saeb. Aqui cada tabela ganha as colunas padronizadas
--   rede_id  -> analitico.dim_rede
--   etapa_id -> analitico.dim_etapa
-- sem mudar as colunas originais. As colunas sao GERADAS pelo banco (GENERATED ... STORED): sao
-- calculadas a cada insercao a partir da coluna original, sem UPDATE e sem mexer no SQL de cada
-- tabela. Este arquivo roda depois de todas as tabelas (ordem 992) e repoe as colunas nas tabelas
-- recriadas a cada carga (Censo, Escolas Conectadas, Alfabetizacao).

-- ------------------------------------------------------------------ funcoes de padronizacao
CREATE OR REPLACE FUNCTION staging.rede_id(t text) RETURNS text
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT CASE
        WHEN s ~ 'estadual e municipal' THEN 'estadual_municipal'   -- "Publica (estadual e municipal)", "Estadual e Municipal"
        WHEN s ~ '^estadual'  THEN 'estadual'
        WHEN s ~ '^municipal' THEN 'municipal'
        WHEN s ~ '^federal'   THEN 'federal'
        WHEN s ~ '^privad'    THEN 'privada'
        WHEN s ~ '^public'    THEN 'publica'
        WHEN s ~ '^total'     THEN 'total'
    END
    FROM (SELECT btrim(staging.sem_acento(t)) AS s) x
$$;

CREATE OR REPLACE FUNCTION staging.etapa_id(t text) RETURNS text
LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT CASE
        WHEN s IN ('todas', 'total')                                         THEN 'todas'
        WHEN s ~ 'eja' AND s ~ 'fundamental'                                 THEN 'eja_fundamental'
        WHEN s ~ 'eja' AND s ~ 'medio'                                       THEN 'eja_medio'
        WHEN s ~ 'superior'                                                  THEN 'superior_eja'
        WHEN s ~ '^eja'                                                      THEN 'eja'
        WHEN s ~ 'creche'                                                    THEN 'infantil_creche'
        WHEN s ~ 'pre.?escola'                                               THEN 'infantil_pre_escola'
        WHEN s ~ 'infantil'                                                  THEN 'infantil'
        WHEN s ~ 'anos.iniciais' OR s ~ '^[1-5]o? ano'                       THEN 'fundamental_anos_iniciais'
        WHEN s ~ 'anos.finais' OR s ~ '^[6-9]o? ano'                         THEN 'fundamental_anos_finais'
        WHEN s ~ 'medio'                                                     THEN 'medio'
        WHEN s ~ 'fundamental'                                               THEN 'fundamental'
    END
    FROM (SELECT btrim(staging.sem_acento(t)) AS s) x
$$;

-- ------------------------------------------------------------------ dimensoes
DROP TABLE IF EXISTS analitico.dim_rede;
CREATE TABLE analitico.dim_rede (
    rede_id    text PRIMARY KEY,
    rede       text NOT NULL,
    publica    boolean,
    agregada   boolean NOT NULL,   -- soma de outras redes (nao somar junto com elas)
    ordem      integer NOT NULL,
    descricao  text
);
INSERT INTO analitico.dim_rede VALUES
    ('estadual',           'Estadual',             true,  false, 1, 'Rede estadual (SEE/AC)'),
    ('municipal',          'Municipal',            true,  false, 2, 'Redes municipais'),
    ('federal',            'Federal',              true,  false, 3, 'Rede federal (IFAC, Colégio de Aplicação da UFAC)'),
    ('privada',            'Privada',              false, false, 4, 'Escolas privadas'),
    ('estadual_municipal', 'Estadual e municipal', true,  true,  5, 'Estadual + municipal (Saeb e Alfabetização publicam esse recorte)'),
    ('publica',            'Pública',              true,  true,  6, 'Federal + estadual + municipal'),
    ('total',              'Total',                NULL,  true,  7, 'Todas as redes, públicas e privada');

DROP TABLE IF EXISTS analitico.dim_etapa;
CREATE TABLE analitico.dim_etapa (
    etapa_id        text PRIMARY KEY,
    etapa           text NOT NULL,
    nivel_ensino    text NOT NULL,
    etapa_pai       text,              -- etapa que contem esta (anos iniciais -> fundamental)
    agregada        boolean NOT NULL,  -- soma de outras etapas
    ordem           integer NOT NULL,
    idade_referencia text
);
INSERT INTO analitico.dim_etapa VALUES
    ('infantil',                  'Educação infantil',                 'Educação infantil',   NULL,          true,  1,  '0 a 5 anos'),
    ('infantil_creche',           'Creche',                            'Educação infantil',   'infantil',    false, 2,  '0 a 3 anos'),
    ('infantil_pre_escola',       'Pré-escola',                        'Educação infantil',   'infantil',    false, 3,  '4 e 5 anos'),
    ('fundamental',               'Ensino fundamental',                'Ensino fundamental',  NULL,          true,  4,  '6 a 14 anos'),
    ('fundamental_anos_iniciais', 'Ensino fundamental - anos iniciais', 'Ensino fundamental', 'fundamental', false, 5,  '6 a 10 anos (1º ao 5º ano)'),
    ('fundamental_anos_finais',   'Ensino fundamental - anos finais',  'Ensino fundamental',  'fundamental', false, 6,  '11 a 14 anos (6º ao 9º ano)'),
    ('medio',                     'Ensino médio',                      'Ensino médio',        NULL,          false, 7,  '15 a 17 anos'),
    ('eja',                       'EJA',                               'EJA',                 NULL,          true,  8,  '15 anos ou mais'),
    ('eja_fundamental',           'EJA - ensino fundamental',          'EJA',                 'eja',         false, 9,  '15 anos ou mais'),
    ('eja_medio',                 'EJA - ensino médio',                'EJA',                 'eja',         false, 10, '18 anos ou mais'),
    ('superior_eja',              'Ensino superior / EJA',             'Fora da educação básica regular', NULL, false, 11, '18 a 24 anos (população de referência)'),
    ('todas',                     'Todas as etapas',                   'Todas',               NULL,          true,  12, NULL);

-- ------------------------------------------------------------------ colunas padronizadas nas tabelas
-- (tabela, coluna nova, expressao); ADD COLUMN IF NOT EXISTS: nas tabelas persistentes so na 1a vez
DO $$
DECLARE
    r record;
BEGIN
    FOR r IN SELECT * FROM (VALUES
        ('dim_escola',                   'rede_id',  'staging.rede_id(dependencia)'),
        ('fato_censo_escola',            'rede_id',  'staging.rede_id(dependencia)'),
        ('fato_escola_conectividade',    'rede_id',  'staging.rede_id(dependencia)'),
        ('fato_ideb',                    'rede_id',  'staging.rede_id(rede)'),
        ('fato_ideb',                    'etapa_id', 'staging.etapa_id(etapa)'),
        ('fato_inep_indicador',          'rede_id',  'staging.rede_id(rede)'),
        ('fato_inep_indicador',          'etapa_id', 'staging.etapa_id(etapa)'),
        ('fato_saeb',                    'rede_id',  'staging.rede_id(dependencia)'),
        ('fato_saeb',                    'etapa_id', 'staging.etapa_id(serie)'),
        ('fato_alfabetizacao',           'rede_id',  'staging.rede_id(rede)'),
        ('fato_alfabetizacao',           'etapa_id', '''fundamental_anos_iniciais''::text'),   -- 2o ano do EF
        ('fato_populacao_idade_escolar', 'etapa_id', 'staging.etapa_id(etapa_ref)')
    ) v(tabela, coluna, expr)
    LOOP
        IF to_regclass('analitico.' || r.tabela) IS NOT NULL THEN
            EXECUTE format('ALTER TABLE analitico.%I ADD COLUMN IF NOT EXISTS %I text GENERATED ALWAYS AS (%s) STORED',
                           r.tabela, r.coluna, r.expr);
        END IF;
    END LOOP;
END $$;

-- todo valor de rede/etapa das tabelas tem de cair numa linha das dimensoes
SELECT staging.exige(NOT EXISTS (
    SELECT 1 FROM analitico.fato_censo_escola WHERE dependencia IS NOT NULL AND rede_id IS NULL
    UNION ALL SELECT 1 FROM analitico.fato_ideb WHERE (rede IS NOT NULL AND rede_id IS NULL) OR (etapa IS NOT NULL AND etapa_id IS NULL)
    UNION ALL SELECT 1 FROM analitico.fato_inep_indicador WHERE (rede IS NOT NULL AND rede_id IS NULL) OR (etapa IS NOT NULL AND etapa_id IS NULL)
    UNION ALL SELECT 1 FROM analitico.fato_saeb WHERE (dependencia IS NOT NULL AND rede_id IS NULL) OR (serie IS NOT NULL AND etapa_id IS NULL)
    UNION ALL SELECT 1 FROM analitico.fato_alfabetizacao WHERE rede IS NOT NULL AND rede_id IS NULL
    UNION ALL SELECT 1 FROM analitico.fato_populacao_idade_escolar WHERE etapa_ref IS NOT NULL AND etapa_id IS NULL),
    'rede ou etapa sem correspondencia em dim_rede/dim_etapa (ver staging.rede_id/etapa_id)');
