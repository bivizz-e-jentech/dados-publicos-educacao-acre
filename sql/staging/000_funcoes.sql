-- Funcoes auxiliares usadas pelo SQL das camadas staging/analitico.

CREATE SCHEMA IF NOT EXISTS staging;

-- Minusculas e sem acento (inclui º/ª), para classificar rotulos das planilhas do Inep.
CREATE OR REPLACE FUNCTION staging.sem_acento(t text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT lower(translate(t,
        'áàãâäéèêëíìîïóòõôöúùûüçÁÀÃÂÄÉÈÊËÍÌÎÏÓÒÕÔÖÚÙÛÜÇºª°',
        'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUCoao'))
$$;

-- Censo Escolar (JSONB): quantidade inteira; 88888+ e o codigo do Inep para "nao informado".
CREATE OR REPLACE FUNCTION staging.censo_qt(d jsonb, campo text) RETURNS integer
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN (d->>campo) ~ '^\d+(\.0+)?$' AND (d->>campo)::numeric < 88888
                THEN (d->>campo)::numeric::int END
$$;

-- Censo Escolar (JSONB): indicador 0/1 -> boolean (null quando o campo nao existe no ano).
CREATE OR REPLACE FUNCTION staging.censo_in(d jsonb, campo text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN (d->>campo) ~ '^\d+(\.0+)?$' THEN (d->>campo)::numeric = 1 END
$$;

-- ---------------------------------------------------------------------------------------
-- Normalizacao de texto do analitico (o raw e o historico guardam o texto original).
--   staging.texto_limpo(t)   tira espacos sobrando, espaco duplo, poe espaco depois da virgula
--   staging.nome_proprio(t)  Titulo: "SECRETARIA DE ESTADO DA EDUCACAO" -> "Secretaria de Estado da Educacao"
--                            (palavras em CAIXA ALTA viram Iniciais; de/da/do/e... minusculas;
--                            siglas conhecidas e palavras com numero ficam como estao)
--   staging.frase(t)         Frase: "AQUISICAO DE GENEROS PARA A MERENDA" -> "Aquisicao de generos para a merenda"
--                            (palavras em CAIXA ALTA viram minusculas, menos siglas; maiuscula no
--                            inicio de cada frase)
-- Nas duas, os nomes dos municipios do Acre, "Acre" e "Brasil" voltam com a grafia correta
-- (inclusive acento, quando a fonte veio sem: "ACRELANDIA" -> "Acrelândia").
CREATE OR REPLACE FUNCTION staging.siglas_texto() RETURNS text[]
LANGUAGE sql IMMUTABLE AS $$
    SELECT ARRAY['AC','AM','RO','BR','SEE','SEICT','SEFAZ','SEPLAN','SEAD','SEJUSP','SESACRE','SEME',
        'IEPTEC','IDM','FUNDEB','FNDE','MEC','INEP','IBGE','CGU','TCE','MPAC','MPF','CEE','UFAC','IFAC',
        'PNAE','PDDE','PNATE','PNLD','PAR','EJA','AEE','PCD','UBS','SUS','CNES','CEP','CNPJ','CPF','INSS',
        'FGTS','IRRF','RPPS','IPVA','ICMS','ISS','FPM','FPE','ITR','CIDE','IOF','LC','ADO25','SRP','PNCP',
        'ME','EPP','S/A','SA','EI','APAE','SENAI','SENAC','SESC','SESI','SEBRAE','SEST','SENAT','DNIT',
        'DERACRE','ICMBIO','IBAMA','FUNAI','INCRA','CNPQ','CAPES','ENEM','SAEB','IDEB','ENADE','PND',
        'TI','TV','GPS','HP','LED','USB','PVC','GLP','EVA','MDF','KM','UFIR','RP','ATA','S/N','SN','CD',
        'DVD','PC','EEEF','EEEM','EEEFM','EEF','EMEF','EMEIF','CEI','CMEI','CEMEI','CRAS','CREAS','CAPS',
        'UPA','SAMU','IML','PM','PMAC','CBMAC','PRF','PF','OAB','CRM','CREA','ABNT','NBR','NR','ISO',
        'II','III','IV','VI','VII','VIII','IX','XI','XII','XIII','XIV','XV','XVI','XVII','XVIII','XIX',
        'XX','XXI','EUA','ONU','UNICEF','UNESCO','MOBRAL','PROINFANCIA','PRONATEC','PIEC','IFE']
$$;

CREATE OR REPLACE FUNCTION staging.texto_limpo(t text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT nullif(trim(regexp_replace(regexp_replace(regexp_replace(t,
        '\s+', ' ', 'g'),
        '\s+([,;])', '\1', 'g'),
        ',([[:alpha:]])', ', \1', 'g')), '')
$$;

-- Nomes dos municipios do Acre (e Acre/Brasil) com a grafia correta, em qualquer caixa,
-- com ou sem acento. Os mais longos primeiro ("Porto Acre" antes de "Acre"). So roda a
-- expressao regular dos nomes que aparecem no texto (busca simples antes).
CREATE OR REPLACE FUNCTION staging.restaura_nomes(t text) RETURNS text
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
    nomes text[] := ARRAY['Marechal Thaumaturgo','Santa Rosa do Purus','Plácido de Castro',
        'Senador Guiomard','Rodrigues Alves','Sena Madureira','Cruzeiro do Sul','Epitaciolândia',
        'Manoel Urbano','Assis Brasil','Porto Walter','Mâncio Lima','Acrelândia','Porto Acre',
        'Rio Branco','Brasiléia','Tarauacá','Capixaba','Xapuri','Bujari','Jordão','Feijó','Acre','Brasil'];
    n text; u text; sa text;
BEGIN
    IF t IS NULL THEN RETURN NULL; END IF;
    u := staging.sem_acento(t);
    FOREACH n IN ARRAY nomes LOOP
        sa := staging.sem_acento(n);
        IF strpos(u, sa) > 0 THEN
            t := regexp_replace(t, '\m' || n || '\M', n, 'gi');
            IF sa <> lower(n) THEN
                t := regexp_replace(t, '\m' || sa || '\M', n, 'gi');
            END IF;
        END IF;
    END LOOP;
    RETURN t;
END $$;

-- Palavras em CAIXA ALTA: 'nome' -> Iniciais (de/da/do... minusculas), 'frase' -> minusculas.
-- Ficam como estao: palavras ja em caixa mista, sem letras, com numero e siglas conhecidas.
-- Partes separadas por "/" ou "-" sao tratadas uma a uma ("SELVA/MES/AC" -> "Selva/Mes/AC").
CREATE OR REPLACE FUNCTION staging.ajusta_caixa(t text, modo text) RETURNS text
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
    particulas text[] := ARRAY['de','da','do','das','dos','e','em','na','no','nas','nos','para',
                               'a','o','as','os','com','por','à','ao','aos','sem','sob','sobre'];
    siglas text[] := staging.siglas_texto();
    palavras text[]; partes text[]; p text; sub text; base text; w text;
    i int := 0;
BEGIN
    t := staging.texto_limpo(t);
    IF t IS NULL THEN RETURN NULL; END IF;
    IF t !~ '[[:upper:]]{2,}' THEN                    -- nada em caixa alta
        RETURN staging.restaura_nomes(t);
    END IF;
    palavras := string_to_array(t, ' ');
    FOREACH p IN ARRAY palavras LOOP
        i := i + 1;
        IF p <> upper(p) OR p !~ '[[:alpha:]]' OR p ~ '[0-9]'
           OR upper(regexp_replace(p, '[^[:alnum:]/]', '', 'g')) = ANY(siglas) THEN
            CONTINUE;                                 -- fica como esta
        END IF;
        IF p !~ '[/-]' THEN
            partes := ARRAY[p];
        ELSE
            partes := regexp_split_to_array(p, '(?=[/-])|(?<=[/-])');
        END IF;
        w := '';
        FOREACH sub IN ARRAY partes LOOP
            base := upper(regexp_replace(sub, '[^[:alnum:]]', '', 'g'));
            IF base = '' OR (length(base) > 1 AND base = ANY(siglas)) THEN
                w := w || sub;
            ELSIF modo = 'nome' AND i > 1 AND lower(sub) = ANY(particulas) THEN
                w := w || lower(sub);
            ELSIF modo = 'nome' THEN
                w := w || initcap(sub);
            ELSE
                w := w || lower(sub);
            END IF;
        END LOOP;
        palavras[i] := w;
    END LOOP;
    t := array_to_string(palavras, ' ');
    IF modo = 'frase' THEN                            -- maiuscula no inicio de cada frase
        palavras := string_to_array(t, '. ');
        FOR i IN 1 .. coalesce(array_length(palavras, 1), 0) LOOP
            palavras[i] := upper(left(palavras[i], 1)) || substr(palavras[i], 2);
        END LOOP;
        t := array_to_string(palavras, '. ');
    END IF;
    RETURN staging.restaura_nomes(t);
END $$;

CREATE OR REPLACE FUNCTION staging.nome_proprio(t text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$ SELECT staging.ajusta_caixa(t, 'nome') $$;

CREATE OR REPLACE FUNCTION staging.frase(t text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$ SELECT staging.ajusta_caixa(t, 'frase') $$;

-- Falha o arquivo SQL se uma regra de qualidade nao passar (cada arquivo roda numa transacao:
-- as tabelas da carga anterior ficam). Usada nos dois bancos.
CREATE OR REPLACE FUNCTION staging.exige(condicao boolean, mensagem text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
    IF NOT coalesce(condicao, false) THEN
        RAISE EXCEPTION 'validacao do tratamento falhou: %', mensagem;
    END IF;
END $$;
