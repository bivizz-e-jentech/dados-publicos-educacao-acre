-- Saeb (Inep): proficiencia media e distribuicao dos alunos por nivel da escala, para o
-- estado do Acre e seus municipios, por edicao, serie, disciplina, rede e localizacao.
-- Formato longo: medida = 'media' ou 'nivel_0', 'nivel_1', ... (percentual de alunos).
-- Origem: raw.inep_saeb_resultados (coletores/inep_saeb.py).
CREATE TABLE IF NOT EXISTS analitico.fato_saeb (
    edicao        integer,
    nivel         text,      -- estado | municipio
    cod_ibge      integer,
    dependencia   text,      -- Total | Publica | Estadual e Municipal | Estadual | Municipal | Federal | Privada
    localizacao   text,      -- Total | Urbana | Rural
    area          text,      -- Total | Capital | Interior (so no nivel estado)
    serie_cod     text,      -- codigo do Inep: 2, 5, 9, 12, 13, 14...
    serie         text,
    disciplina    text,      -- Lingua Portuguesa | Matematica | Ciencias Humanas | Ciencias da Natureza
    medida        text,      -- media | nivel_0 .. nivel_10
    nivel_escala  integer,   -- numero do nivel (null para media)
    valor         numeric(10,2),
    data_coleta   timestamp
);

TRUNCATE analitico.fato_saeb;

INSERT INTO analitico.fato_saeb
WITH base AS (
    SELECT s.edicao, s.nivel, s.cod_ibge, s.dependencia, s.localizacao, s.capital, s.data_coleta,
           e.key AS codigo, (e.value #>> '{}')::numeric AS valor,
           regexp_match(e.key, '^MEDIA_([0-9A-Z]+)_(LP|MT|CH|CN)$', 'i')            AS m_media,
           regexp_match(e.key, '^nivel_([0-9]+)_(LP|MT|CH|CN)([0-9A-Z]+)$', 'i')     AS m_nivel
    FROM raw.inep_saeb_resultados s
    CROSS JOIN LATERAL jsonb_each(s.dados) e
    WHERE jsonb_typeof(e.value) = 'number'
), classificado AS (
    SELECT b.*,
           coalesce(m_media[1], m_nivel[3])        AS serie_cod,
           upper(coalesce(m_media[2], m_nivel[2])) AS disc,
           CASE WHEN m_media IS NOT NULL THEN 'media' ELSE 'nivel_' || m_nivel[1] END AS medida,
           m_nivel[1]::int                          AS nivel_escala
    FROM base b
    WHERE m_media IS NOT NULL OR m_nivel IS NOT NULL
)
SELECT edicao, nivel, cod_ibge::int,
       -- tres totais diferentes no Inep: geral, publica (com federal) e estadual+municipal
       CASE WHEN dependencia ILIKE 'Total%Privada%' THEN 'Total'
            WHEN dependencia ILIKE 'Total%Federal%' THEN 'Pública'
            WHEN dependencia ILIKE 'Total%Estadual e Municipal%' THEN 'Estadual e Municipal'
            ELSE dependencia END,
       coalesce(localizacao, 'Total'),
       coalesce(capital, 'Total'),
       serie_cod,
       CASE upper(serie_cod)
           WHEN '2' THEN '2º ano EF'  WHEN '5' THEN '5º ano EF'  WHEN '9' THEN '9º ano EF'
           WHEN '12' THEN 'Ensino médio tradicional' WHEN '13' THEN 'Ensino médio integrado'
           WHEN '14' THEN 'Ensino médio (total)'
           ELSE serie_cod END,
       CASE disc WHEN 'LP' THEN 'Língua Portuguesa' WHEN 'MT' THEN 'Matemática'
                 WHEN 'CH' THEN 'Ciências Humanas' WHEN 'CN' THEN 'Ciências da Natureza' END,
       medida, nivel_escala, valor, data_coleta
FROM classificado;
