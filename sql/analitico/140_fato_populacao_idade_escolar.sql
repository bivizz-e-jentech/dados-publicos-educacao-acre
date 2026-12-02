-- Populacao em idade escolar (Censos 2010 e 2022, IBGE) do Acre e municipios, por faixa.
-- Base para taxa de atendimento: matriculas da etapa / populacao da faixa correspondente.
-- Faixas: 0-3 (creche), 4-5 (pre-escola), 6-10 (anos iniciais), 11-14 (anos finais),
-- 15-17 (ensino medio), 18-24. Origem: raw.ibge_sidra (idade simples).
CREATE TABLE IF NOT EXISTS analitico.fato_populacao_idade_escolar (
    cod_ibge     integer,   -- 12 = estado do Acre
    nivel        text,      -- estado | municipio
    ano_censo    integer,   -- 2010 | 2022
    faixa        text,
    idade_min    integer,
    idade_max    integer,
    etapa_ref    text,      -- etapa que atende a faixa
    populacao    bigint,
    data_coleta  timestamp,
    PRIMARY KEY (cod_ibge, ano_censo, faixa)
);

TRUNCATE analitico.fato_populacao_idade_escolar;

INSERT INTO analitico.fato_populacao_idade_escolar
WITH idade_simples AS (
    SELECT cod_ibge, periodo AS ano_censo, valor, data_coleta,
           CASE WHEN idade = 'Menos de 1 ano' THEN 0
                ELSE substring(idade FROM '^(\d+) anos?$')::int END AS idade
    FROM raw.ibge_sidra
    WHERE consulta IN ('populacao_idade_2010', 'populacao_idade_2022')
      AND (idade = 'Menos de 1 ano' OR idade ~ '^\d+ anos?$')
), faixas(faixa, idade_min, idade_max, etapa_ref) AS (
    VALUES ('0 a 3 anos', 0, 3, 'Creche'),
           ('4 a 5 anos', 4, 5, 'Pré-escola'),
           ('6 a 10 anos', 6, 10, 'Ensino fundamental - anos iniciais'),
           ('11 a 14 anos', 11, 14, 'Ensino fundamental - anos finais'),
           ('15 a 17 anos', 15, 17, 'Ensino médio'),
           ('18 a 24 anos', 18, 24, 'Ensino superior / EJA')
)
SELECT i.cod_ibge::int,
       CASE WHEN i.cod_ibge = 12 THEN 'estado' ELSE 'municipio' END,
       i.ano_censo::int,
       f.faixa, f.idade_min, f.idade_max, f.etapa_ref,
       sum(i.valor)::bigint,
       max(i.data_coleta)
FROM idade_simples i
JOIN faixas f ON i.idade BETWEEN f.idade_min AND f.idade_max
GROUP BY i.cod_ibge, i.ano_censo, f.faixa, f.idade_min, f.idade_max, f.etapa_ref;
