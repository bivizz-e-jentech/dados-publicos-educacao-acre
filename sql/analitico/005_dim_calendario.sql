-- Calendario (uma linha por dia) e dimensao de anos, para o Power BI.
-- Baseado na dCalendario em Power Query usada pela equipe (mesmas colunas, nomes em
-- snake_case como no resto do banco), adaptado ao Acre.
--
-- Periodo: 01/01/2001 (dado mais antigo do banco: populacao/PIB do IBGE) ate 31/12 de
-- (ano corrente + 4) -- obras e convenios tem datas previstas ate 2030.
--
-- Tabelas recriadas a cada execucao do SQL (como fato_censo_escola). As colunas relativas
-- a hoje (dias_para_hoje, ano_atual, mes_ano_atual_nome, futuro...) sao calculadas na data
-- da execucao, gravada em data_referencia: ficam certas enquanto a rotina diaria rodar.
--
-- Feriados: nacionais + estaduais do Acre. Municipais (ex.: aniversario de Rio Branco,
-- 28/12) ficam de fora porque variam por municipio. Conferir os estaduais com o
-- calendario oficial do Governo do Acre antes de usar dia_util em indicadores.
-- Ponto facultativo (Carnaval, Quarta de Cinzas, Corpus Christi, vesperas de Natal e Ano
-- Novo) nao tira o dia util: fica na coluna ponto_facultativo.
--
-- O usuario leitura_bi le as tabelas pelo privilegio padrao do schema analitico.

DROP TABLE IF EXISTS analitico.dim_ano;
DROP TABLE IF EXISTS analitico.dim_calendario;

CREATE TABLE analitico.dim_calendario AS
WITH parametros AS (
    SELECT DATE '2001-01-01'                                            AS data_inicio,
           make_date(extract(year FROM current_date)::int + 4, 12, 31)   AS data_fim,
           current_date                                                  AS hoje,
           16                                                            AS dia_inicio_fechamento
),
dias AS (
    -- serie de inteiros (generate_series com interval passa por timestamptz e o fuso
    -- America/Rio_Branco fazia perder o ultimo dia)
    SELECT p.data_inicio + n AS data
    FROM parametros p, generate_series(0, p.data_fim - p.data_inicio) AS n
),
anos AS (
    SELECT DISTINCT extract(year FROM data)::int AS ano FROM dias
),
-- Pascoa (algoritmo de Meeus/Jones/Butcher, calendario gregoriano)
pascoa AS (
    SELECT ano,
           make_date(ano, (h + l - 7 * m + 114) / 31, ((h + l - 7 * m + 114) % 31) + 1) AS data
    FROM (
        SELECT ano, h, l, (a + 11 * h + 22 * l) / 451 AS m
        FROM (
            SELECT ano, a, h, (32 + 2 * e + 2 * i - h - k) % 7 AS l
            FROM (
                SELECT ano, a, e, i, k,
                       (19 * a + b - d - g + 15) % 30 AS h
                FROM (
                    SELECT ano, ano % 19 AS a, ano / 100 AS b, (ano % 100) / 4 AS i,
                           (ano % 100) % 4 AS k, (ano / 100) / 4 AS d, (ano / 100) % 4 AS e,
                           ((ano / 100) - ((ano / 100) + 8) / 25 + 1) / 3 AS g
                    FROM anos
                ) x1
            ) x2
        ) x3
    ) x4
),
feriados AS (
    -- fixos: (dia, mes, nome, tipo, ano a partir do qual vale)
    SELECT make_date(a.ano, f.mes, f.dia) AS data, f.nome, f.tipo
    FROM anos a
    CROSS JOIN (VALUES
        ( 1,  1, 'Confraternização Universal',              'nacional',          2001),
        (21,  4, 'Tiradentes',                              'nacional',          2001),
        ( 1,  5, 'Dia do Trabalhador',                      'nacional',          2001),
        ( 7,  9, 'Independência do Brasil',                 'nacional',          2001),
        (12, 10, 'Nossa Senhora Aparecida',                 'nacional',          2001),
        ( 2, 11, 'Finados',                                 'nacional',          2001),
        (15, 11, 'Proclamação da República',                'nacional',          2001),
        (20, 11, 'Dia Nacional de Zumbi e da Consciência Negra', 'nacional',     2024),
        (25, 12, 'Natal',                                   'nacional',          2001),
        (23,  1, 'Dia do Evangélico',                       'estadual',          2001),
        ( 8,  3, 'Dia Internacional da Mulher',             'estadual',          2001),
        (15,  6, 'Aniversário do Acre',                     'estadual',          2001),
        ( 6,  8, 'Início da Revolução Acreana',             'estadual',          2001),
        ( 5,  9, 'Dia da Amazônia',                         'estadual',          2001),
        (17, 11, 'Assinatura do Tratado de Petrópolis',     'estadual',          2001),
        (24, 12, 'Véspera de Natal',                        'ponto facultativo', 2001),
        (31, 12, 'Véspera de Ano Novo',                     'ponto facultativo', 2001)
    ) AS f(dia, mes, nome, tipo, desde)
    WHERE a.ano >= f.desde
    UNION ALL
    -- moveis, a partir da Pascoa
    SELECT p.data + m.desloc, m.nome, m.tipo
    FROM pascoa p
    CROSS JOIN (VALUES
        (-48, 'Carnaval (segunda-feira)', 'ponto facultativo'),
        (-47, 'Carnaval (terça-feira)',   'ponto facultativo'),
        (-46, 'Quarta-Feira de Cinzas',   'ponto facultativo'),
        ( -2, 'Sexta-Feira Santa',        'nacional'),
        (  0, 'Páscoa',                   'nacional'),
        ( 60, 'Corpus Christi',           'ponto facultativo')
    ) AS m(desloc, nome, tipo)
),
feriados_dia AS (
    SELECT data,
           string_agg(nome, ' / ' ORDER BY nome) FILTER (WHERE tipo <> 'ponto facultativo') AS feriado,
           string_agg(tipo, ' / ' ORDER BY tipo) FILTER (WHERE tipo <> 'ponto facultativo') AS feriado_tipo,
           string_agg(nome, ' / ' ORDER BY nome) FILTER (WHERE tipo = 'ponto facultativo')  AS ponto_facultativo
    FROM feriados
    GROUP BY data
),
base AS (
    SELECT d.data,
           extract(year FROM d.data)::int                  AS ano,
           extract(month FROM d.data)::int                 AS mes,
           extract(day FROM d.data)::int                   AS dia,
           extract(isodow FROM d.data)::int - 1            AS dow,      -- 0 = segunda
           CASE WHEN extract(day FROM d.data) <= p.dia_inicio_fechamento
                THEN d.data ELSE (d.data + interval '1 month')::date END AS data_fechamento_ref,
           p.hoje, p.data_inicio,
           f.feriado, f.feriado_tipo, f.ponto_facultativo
    FROM dias d
    CROSS JOIN parametros p
    LEFT JOIN feriados_dia f ON f.data = d.data
),
nomes AS (
    SELECT ARRAY['Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho','Agosto',
                 'Setembro','Outubro','Novembro','Dezembro']                          AS mes_nome,
           ARRAY['Segunda-Feira','Terça-Feira','Quarta-Feira','Quinta-Feira',
                 'Sexta-Feira','Sábado','Domingo']                                    AS dia_nome
)
SELECT
    -- data
    b.data,
    row_number() OVER (ORDER BY b.data)::int                                   AS data_indice,
    (b.data - b.hoje)                                                          AS dias_para_hoje,
    CASE WHEN b.data = b.hoje THEN 'Atual' ELSE to_char(b.data, 'DD/MM/YYYY') END AS data_atual,
    -- ano
    b.ano,
    make_date(b.ano, 1, 1)                                                     AS ano_inicio,
    make_date(b.ano, 12, 31)                                                   AS ano_fim,
    b.ano - extract(year FROM b.data_inicio)::int + 1                          AS ano_indice,
    b.ano                                                                      AS ano_decrescente_nome,
    -b.ano                                                                     AS ano_decrescente_numero,
    b.ano - extract(year FROM b.hoje)::int                                     AS anos_para_hoje,
    CASE WHEN b.ano = extract(year FROM b.hoje) THEN 'Atual' ELSE b.ano::text END AS ano_atual,
    -- dia
    b.dia                                                                      AS dia_do_mes,
    extract(doy FROM b.data)::int                                              AS dia_do_ano,
    b.dow                                                                      AS dia_da_semana_numero,
    n.dia_nome[b.dow + 1]                                                      AS dia_da_semana_nome,
    left(n.dia_nome[b.dow + 1], 3)                                             AS dia_da_semana_nome_abreviado,
    -- mes
    b.mes                                                                      AS mes_numero,
    n.mes_nome[b.mes]                                                          AS mes_nome,
    left(n.mes_nome[b.mes], 3)                                                 AS mes_nome_abreviado,
    left(n.mes_nome[b.mes], 3) || '/' || to_char(b.data, 'YY')                 AS mes_ano_nome,
    b.ano * 100 + b.mes                                                        AS mes_ano_numero,
    b.mes * 100 + b.dia                                                        AS mes_dia_numero,
    left(n.mes_nome[b.mes], 3) || ' ' || b.dia                                 AS mes_dia_nome,
    date_trunc('month', b.data)::date                                          AS mes_inicio,
    (date_trunc('month', b.data) + interval '1 month - 1 day')::date           AS mes_fim,
    12 * (b.ano - extract(year FROM b.data_inicio)::int) + b.mes               AS mes_indice,
    (b.ano * 12 + b.mes) - (extract(year FROM b.hoje)::int * 12
                            + extract(month FROM b.hoje)::int)                  AS meses_para_hoje,
    CASE WHEN date_trunc('month', b.data) = date_trunc('month', b.hoje::timestamp)
         THEN 'Atual' ELSE n.mes_nome[b.mes] END                               AS mes_atual_nome,
    CASE WHEN date_trunc('month', b.data) = date_trunc('month', b.hoje::timestamp)
         THEN 'Atual' ELSE left(n.mes_nome[b.mes], 3) END                      AS mes_atual_nome_abreviado,
    CASE (b.ano * 12 + b.mes) - (extract(year FROM b.hoje)::int * 12 + extract(month FROM b.hoje)::int)
         WHEN 0  THEN 'Mês Atual'
         WHEN -1 THEN 'Mês Anterior'
         ELSE left(n.mes_nome[b.mes], 3) || '/' || to_char(b.data, 'YY') END   AS mes_ano_atual_nome,
    -- bimestre (SIOPE e SICONFI sao bimestrais) e trimestre
    (b.mes + 1) / 2                                                            AS bimestre_numero,
    ((b.mes + 1) / 2) || 'º bim ' || b.ano                                     AS bimestre_ano_nome,
    b.ano * 100 + (b.mes + 1) / 2                                              AS bimestre_ano_numero,
    (b.mes + 2) / 3                                                            AS trimestre_numero,
    'T' || ((b.mes + 2) / 3) || ' ' || b.ano                                   AS trimestre_ano_nome,
    b.ano * 100 + (b.mes + 2) / 3                                              AS trimestre_ano_numero,
    -- semestre
    CASE WHEN b.mes <= 6 THEN 1 ELSE 2 END                                     AS semestre_numero,
    'S' || CASE WHEN b.mes <= 6 THEN 1 ELSE 2 END || ' ' || b.ano              AS semestre_ano_nome,
    b.ano * 100 + CASE WHEN b.mes <= 6 THEN 1 ELSE 2 END                       AS semestre_ano_numero,
    2 * (b.ano - extract(year FROM b.data_inicio)::int)
        + CASE WHEN b.mes <= 6 THEN 1 ELSE 2 END                               AS semestre_indice,
    (2 * b.ano + CASE WHEN b.mes <= 6 THEN 1 ELSE 2 END)
        - (2 * extract(year FROM b.hoje)::int
           + CASE WHEN extract(month FROM b.hoje) <= 6 THEN 1 ELSE 2 END)      AS semestres_para_hoje,
    CASE WHEN b.ano = extract(year FROM b.hoje)
              AND (b.mes <= 6) = (extract(month FROM b.hoje) <= 6)
         THEN 'Atual'
         ELSE 'S' || CASE WHEN b.mes <= 6 THEN 1 ELSE 2 END || ' ' || b.ano END AS semestre_atual,
    -- fechamento (mes de fechamento comeca no dia 16)
    b.data_fechamento_ref,
    extract(year FROM b.data_fechamento_ref)::int                              AS ano_fechamento,
    n.mes_nome[extract(month FROM b.data_fechamento_ref)::int]                 AS mes_fechamento_nome,
    left(n.mes_nome[extract(month FROM b.data_fechamento_ref)::int], 3)        AS mes_fechamento_nome_abreviado,
    extract(month FROM b.data_fechamento_ref)::int                             AS mes_fechamento_numero,
    left(n.mes_nome[extract(month FROM b.data_fechamento_ref)::int], 3) || '/'
        || to_char(b.data_fechamento_ref, 'YY')                                AS mes_ano_fechamento_nome,
    extract(year FROM b.data_fechamento_ref)::int * 100
        + extract(month FROM b.data_fechamento_ref)::int                       AS mes_ano_fechamento_numero,
    -- feriados e dias uteis
    b.feriado,
    b.feriado_tipo,                                     -- nacional | estadual
    b.ponto_facultativo,
    CASE WHEN b.feriado IS NOT NULL OR b.dow >= 5 THEN 0 ELSE 1 END            AS dia_util_numero,
    CASE WHEN b.feriado IS NOT NULL OR b.dow >= 5 THEN 'Dia Não Útil' ELSE 'Dia Útil' END AS dia_util_nome,
    CASE WHEN b.data >= (date_trunc('month', b.hoje::timestamp) + interval '1 month')::date
         THEN 'Sim' ELSE 'Não' END                                             AS futuro,
    b.hoje                                                                     AS data_referencia
FROM base b
CROSS JOIN nomes n;

ALTER TABLE analitico.dim_calendario ADD PRIMARY KEY (data);

-- Uma linha por ano, para as fatos anuais (Censo, Ideb, Saeb, SIOPE, SICONFI...), que
-- tem a coluna ano mas nao data. Ligar fato[ano] -> dim_ano[ano] no Power BI.
CREATE TABLE analitico.dim_ano AS
SELECT ano,
       ano_inicio,
       ano_fim,
       ano_indice,
       ano_decrescente_numero,
       anos_para_hoje,
       ano_atual,
       count(*) FILTER (WHERE dia_util_numero = 1) AS dias_uteis,
       data_referencia
FROM analitico.dim_calendario
GROUP BY ano, ano_inicio, ano_fim, ano_indice, ano_decrescente_numero, anos_para_hoje, ano_atual,
         data_referencia;

ALTER TABLE analitico.dim_ano ADD PRIMARY KEY (ano);
