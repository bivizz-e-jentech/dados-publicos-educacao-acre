-- Historico de versoes do raw (orquestracao/historico.py). Idempotente: roda a cada execucao.
--
-- Regra: nada que entra no historico e apagado. Cada linha distinta de cada tabela raw vira
-- uma versao (conteudo em JSONB, sem a coluna data_coleta). Quando a linha some da fonte
-- (ou muda), a versao antiga so recebe removido_em; a nova entra como outra linha.
--
-- Protecao contra exclusao acidental:
--   - trigger por linha: bloqueia DELETE e qualquer UPDATE que nao seja preencher removido_em;
--   - trigger por comando: bloqueia TRUNCATE;
--   - event trigger: bloqueia DROP e ALTER (inclusive RENAME e SET SCHEMA) de qualquer
--     objeto do schema historico.
-- Um superusuario ainda consegue desligar isso de proposito (ALTER EVENT TRIGGER ...
-- DISABLE); a ideia e impedir acidente, nao sabotagem. Ver docs/INFRAESTRUTURA_E_OPERACAO.md, secao 6.
--
-- A leitura (fim do arquivo) so e concedida quando o historico.py liga dados.historico_leitura = on.

CREATE SCHEMA IF NOT EXISTS controle;
CREATE SCHEMA IF NOT EXISTS historico;

CREATE TABLE IF NOT EXISTS historico.versao (
    id           bigserial PRIMARY KEY,
    tabela       text      NOT NULL,              -- nome da tabela em raw
    hash         text      NOT NULL,              -- md5 do conteudo (JSONB sem data_coleta)
    ocorrencia   integer   NOT NULL DEFAULT 1,    -- linhas identicas: 1, 2, 3... (nao perde contagem)
    dados        jsonb     NOT NULL,              -- a linha inteira, como estava no raw
    incluido_em  timestamp NOT NULL,              -- execucao em que a versao apareceu
    removido_em  timestamp                        -- execucao em que sumiu (NULL = ainda na fonte)
);
CREATE UNIQUE INDEX IF NOT EXISTS versao_ativa_uq
    ON historico.versao (tabela, hash, ocorrencia) WHERE removido_em IS NULL;
CREATE INDEX IF NOT EXISTS versao_tabela_idx ON historico.versao (tabela, removido_em);

CREATE OR REPLACE VIEW historico.v_resumo AS
SELECT tabela,
       count(*) FILTER (WHERE removido_em IS NULL)     AS linhas_atuais,
       count(*) FILTER (WHERE removido_em IS NOT NULL) AS versoes_guardadas,
       min(incluido_em)                                AS historico_desde,
       greatest(max(incluido_em), max(removido_em))    AS ultima_mudanca
FROM historico.versao
GROUP BY tabela;

-- ---------------------------------------------------------------- protecao
CREATE OR REPLACE FUNCTION controle.historico_protege_linha() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE'
       AND OLD.removido_em IS NULL AND NEW.removido_em IS NOT NULL
       AND (NEW.id, NEW.tabela, NEW.hash, NEW.ocorrencia, NEW.dados, NEW.incluido_em)
           IS NOT DISTINCT FROM
           (OLD.id, OLD.tabela, OLD.hash, OLD.ocorrencia, OLD.dados, OLD.incluido_em) THEN
        RETURN NEW;
    END IF;
    RAISE EXCEPTION 'historico.%: % bloqueado. O historico so aceita incluir versoes e marcar removido_em.',
        TG_TABLE_NAME, TG_OP;
END $$;

CREATE OR REPLACE FUNCTION controle.historico_protege_tabela() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    RAISE EXCEPTION 'historico.%: TRUNCATE bloqueado.', TG_TABLE_NAME;
END $$;

CREATE OR REPLACE TRIGGER versao_protege_linha
    BEFORE UPDATE OR DELETE ON historico.versao
    FOR EACH ROW EXECUTE FUNCTION controle.historico_protege_linha();
CREATE OR REPLACE TRIGGER versao_protege_truncate
    BEFORE TRUNCATE ON historico.versao
    FOR EACH STATEMENT EXECUTE FUNCTION controle.historico_protege_tabela();

-- Event trigger: vale para o banco inteiro, mas so barra objetos do schema historico.
CREATE OR REPLACE FUNCTION controle.historico_protege_ddl() RETURNS event_trigger
LANGUAGE plpgsql AS $$
DECLARE
    r record;
BEGIN
    IF TG_EVENT = 'sql_drop' THEN
        FOR r IN SELECT * FROM pg_event_trigger_dropped_objects() LOOP
            IF r.schema_name = 'historico'
               OR (r.object_type = 'schema' AND r.object_name = 'historico') THEN
                RAISE EXCEPTION 'historico: DROP bloqueado (%).', r.object_identity;
            END IF;
        END LOOP;
    ELSE
        FOR r IN SELECT * FROM pg_event_trigger_ddl_commands() LOOP
            -- depois de um RENAME / SET SCHEMA a identidade ja vem com o nome novo: por isso
            -- tambem confere pelo OID (tabela com a trigger de protecao, schema com "versao")
            IF r.command_tag IN ('ALTER TABLE', 'ALTER SCHEMA', 'ALTER TRIGGER')
               AND (r.schema_name = 'historico' OR r.object_identity = 'historico'
                    OR (r.classid = 'pg_class'::regclass AND EXISTS (
                            SELECT 1 FROM pg_trigger t
                            WHERE t.tgrelid = r.objid AND t.tgname = 'versao_protege_linha'))
                    OR (r.classid = 'pg_namespace'::regclass AND EXISTS (
                            SELECT 1 FROM pg_class c
                            WHERE c.relnamespace = r.objid AND c.relname = 'versao'))) THEN
                RAISE EXCEPTION 'historico: % bloqueado (%).', r.command_tag, r.object_identity;
            END IF;
        END LOOP;
    END IF;
END $$;

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_event_trigger WHERE evtname = 'historico_bloqueia_drop') THEN
        CREATE EVENT TRIGGER historico_bloqueia_drop ON sql_drop
            EXECUTE FUNCTION controle.historico_protege_ddl();
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_event_trigger WHERE evtname = 'historico_bloqueia_alter') THEN
        CREATE EVENT TRIGGER historico_bloqueia_alter ON ddl_command_end
            WHEN TAG IN ('ALTER TABLE', 'ALTER SCHEMA', 'ALTER TRIGGER')
            EXECUTE FUNCTION controle.historico_protege_ddl();
    END IF;
END $$;

-- ---------------------------------------------------------------- leitura (usuario do BI)
DO $$
DECLARE
    papel text;
BEGIN
    IF coalesce(current_setting('dados.historico_leitura', true), '') <> 'on' THEN
        RETURN;
    END IF;
    FOREACH papel IN ARRAY ARRAY['leitura_bi'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = papel) THEN
            EXECUTE format('GRANT USAGE ON SCHEMA historico TO %I', papel);
            EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA historico TO %I', papel);
            EXECUTE format('ALTER DEFAULT PRIVILEGES IN SCHEMA historico GRANT SELECT ON TABLES TO %I', papel);
        END IF;
    END LOOP;
END $$;
