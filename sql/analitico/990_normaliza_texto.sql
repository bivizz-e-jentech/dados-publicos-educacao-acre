-- Normalizacao dos textos do analitico. Roda depois de todas as tabelas (ordem 990) e e
-- idempotente: rodar de novo nao muda o que ja esta normalizado. O raw e o historico
-- continuam com o texto original da fonte.
--   staging.nome_proprio : nomes (escolas, orgaos, credores, enderecos...) em Titulo
--   staging.frase        : textos longos e categorias em frase (so a 1a letra maiuscula)
-- Funcoes em sql/staging/000_funcoes.sql. Nas tabelas grandes a funcao roda uma vez por
-- valor distinto (tabela temporaria de-para) e o UPDATE so toca as linhas que mudam.
-- A etapa geografica (orquestracao/geo_escolas.py) normaliza a dim_escola_geo ao gravar.

-- ------------------------------------------------------------------ escolas
UPDATE analitico.dim_escola
   SET nome = staging.nome_proprio(nome), endereco = staging.nome_proprio(endereco)
 WHERE nome IS DISTINCT FROM staging.nome_proprio(nome)
    OR endereco IS DISTINCT FROM staging.nome_proprio(endereco);

CREATE TEMP TABLE _nome_escola ON COMMIT DROP AS
SELECT o, staging.nome_proprio(o) AS n
FROM (SELECT DISTINCT no_entidade AS o FROM analitico.fato_censo_escola) x;
UPDATE analitico.fato_censo_escola f SET no_entidade = m.n
  FROM _nome_escola m WHERE f.no_entidade = m.o AND m.o IS DISTINCT FROM m.n;

UPDATE analitico.fato_inse_escola SET no_escola = staging.nome_proprio(no_escola)
 WHERE no_escola IS DISTINCT FROM staging.nome_proprio(no_escola);

UPDATE analitico.fato_escola_conectividade
   SET nome = staging.nome_proprio(nome),
       politica_federal = staging.nome_proprio(politica_federal)
 WHERE nome IS DISTINCT FROM staging.nome_proprio(nome)
    OR politica_federal IS DISTINCT FROM staging.nome_proprio(politica_federal);

-- ------------------------------------------------------------------ saude e territorio
UPDATE analitico.dim_estabelecimento_saude
   SET nome_fantasia = staging.nome_proprio(nome_fantasia),
       nome_razao_social = staging.nome_proprio(nome_razao_social),
       tipo_unidade_descricao = staging.nome_proprio(tipo_unidade_descricao),
       bairro = staging.nome_proprio(bairro),
       endereco = staging.nome_proprio(endereco),
       esfera = staging.frase(esfera);

UPDATE analitico.dim_unidade_conservacao
   SET nome_uc = staging.nome_proprio(nome_uc),
       orgao_gestor = staging.nome_proprio(orgao_gestor),
       municipios = staging.nome_proprio(municipios),
       uf = staging.frase(uf);

-- ------------------------------------------------------------------ CGU
UPDATE analitico.fato_cgu_convenio c
   SET convenente_nome = staging.nome_proprio(c.convenente_nome),
       unidade_gestora = staging.nome_proprio(c.unidade_gestora),
       objeto = staging.frase(c.objeto),
       situacao = staging.frase(c.situacao),
       tipo_instrumento = staging.frase(c.tipo_instrumento),
       municipio = coalesce((SELECT m.nome FROM analitico.dim_municipio m WHERE m.cod_ibge = c.cod_ibge),
                            staging.nome_proprio(c.municipio));

UPDATE analitico.fato_cgu_emenda
   SET autor = staging.nome_proprio(autor),
       localidade_gasto = staging.nome_proprio(localidade_gasto)
 WHERE autor IS DISTINCT FROM staging.nome_proprio(autor)
    OR localidade_gasto IS DISTINCT FROM staging.nome_proprio(localidade_gasto);

-- ------------------------------------------------------------------ compras e obras
UPDATE analitico.fato_compra_educacao
   SET objeto = staging.frase(objeto),
       orgao = staging.nome_proprio(orgao),
       unidade = staging.nome_proprio(unidade);

UPDATE analitico.fato_obra_educacao
   SET nome = staging.frase(nome),
       descricao = staging.frase(descricao),
       executor = staging.nome_proprio(executor),
       repassador = staging.nome_proprio(repassador);

-- ------------------------------------------------------------------ transferencias federais
CREATE TEMP TABLE _favorecido ON COMMIT DROP AS
SELECT o, staging.nome_proprio(o) AS n
FROM (SELECT DISTINCT favorecido_nome AS o FROM analitico.fato_transferencia_educacao) x;
UPDATE analitico.fato_transferencia_educacao f SET favorecido_nome = m.n
  FROM _favorecido m WHERE f.favorecido_nome = m.o AND m.o IS DISTINCT FROM m.n;

CREATE TEMP TABLE _acao ON COMMIT DROP AS
SELECT o, staging.frase(o) AS n
FROM (SELECT DISTINCT nome_acao AS o FROM analitico.fato_transferencia_educacao) x;
UPDATE analitico.fato_transferencia_educacao f SET nome_acao = m.n
  FROM _acao m WHERE f.nome_acao = m.o AND m.o IS DISTINCT FROM m.n;

-- ------------------------------------------------------------------ esfera: mesma grafia em todas as tabelas
UPDATE analitico.fato_transferencia_educacao
   SET esfera = CASE esfera WHEN 'estado' THEN 'Estadual' WHEN 'municipio' THEN 'Municipal'
                            WHEN 'entidade' THEN 'Entidade' ELSE esfera END
 WHERE esfera IN ('estado', 'municipio', 'entidade');
UPDATE analitico.fato_siconfi_despesa_educacao
   SET esfera = CASE esfera WHEN 'estado' THEN 'Estadual' WHEN 'municipio' THEN 'Municipal' ELSE esfera END
 WHERE esfera IN ('estado', 'municipio');
UPDATE analitico.fato_tesouro_transferencia
   SET esfera = CASE esfera WHEN 'estado' THEN 'Estadual' WHEN 'municipio' THEN 'Municipal' ELSE esfera END
 WHERE esfera IN ('estado', 'municipio');
UPDATE analitico.fato_siope_indicador
   SET esfera = staging.frase(esfera),
       tipo_periodo = staging.frase(tipo_periodo),
       municipio = staging.frase(municipio)
 WHERE esfera = upper(esfera) OR tipo_periodo = upper(tipo_periodo) OR municipio = upper(municipio);

-- ------------------------------------------------------------------ noticias (titulos em caixa alta)
UPDATE analitico.fato_noticia_see SET titulo = staging.frase(titulo) WHERE titulo = upper(titulo);

-- ------------------------------------------------------------------ despesa estadual (257 mil empenhos)
-- Orgao: os nomes do portal vem quebrados ("EDUCACAOCULTURA", "DESENVOLVI -MENTO"); troca pelo
-- nome oficial correto e cria orgao_padronizado (SEE | FUNDEB | Educacao profissional).
ALTER TABLE analitico.fato_despesa_estado_educacao ADD COLUMN IF NOT EXISTS orgao_padronizado text;
UPDATE analitico.fato_despesa_estado_educacao
   SET orgao = CASE
           WHEN staging.sem_acento(orgao) ~ 'fundeb' THEN
               'Fundo de Manutenção e Desenvolvimento da Educação Básica - FUNDEB'
           WHEN staging.sem_acento(orgao) ~ 'ieptec' THEN
               'Instituto Estadual de Educação Profissional e Tecnológica - IEPTEC'
           WHEN staging.sem_acento(orgao) ~ 'moacyr|idm' THEN
               'Instituto Estadual de Desenvolvimento da Educação Profissional Dom Moacyr Grechi - IDM'
           WHEN staging.sem_acento(orgao) ~ 'cultura' THEN
               'Secretaria de Estado da Educação, Cultura e Esportes - SEE'
           WHEN staging.sem_acento(orgao) ~ 'esporte' THEN
               'Secretaria de Estado de Educação e Esporte - SEE'
           WHEN staging.sem_acento(orgao) ~ 'educacao' THEN
               'Secretaria de Estado de Educação - SEE'
           ELSE staging.nome_proprio(orgao) END,
       orgao_padronizado = CASE
           WHEN staging.sem_acento(orgao) ~ 'fundeb' THEN 'FUNDEB'
           WHEN staging.sem_acento(orgao) ~ 'ieptec|moacyr|idm' THEN 'Educação profissional (IEPTEC/IDM)'
           WHEN staging.sem_acento(orgao) ~ 'educacao' THEN 'SEE'
           ELSE 'Outro' END,
       funcao = CASE funcao WHEN 'Educacao' THEN 'Educação' WHEN 'Administracao' THEN 'Administração'
                            WHEN 'Assistencia Social' THEN 'Assistência Social' ELSE funcao END
 WHERE orgao_padronizado IS NULL OR orgao = upper(orgao);

CREATE TEMP TABLE _credor ON COMMIT DROP AS
SELECT o, staging.nome_proprio(o) AS n
FROM (SELECT DISTINCT credor AS o FROM analitico.fato_despesa_estado_educacao) x;
UPDATE analitico.fato_despesa_estado_educacao f SET credor = m.n
  FROM _credor m WHERE f.credor = m.o AND m.o IS DISTINCT FROM m.n;

CREATE TEMP TABLE _classe ON COMMIT DROP AS
SELECT o, staging.frase(o) AS n
FROM (SELECT DISTINCT classe_credor AS o FROM analitico.fato_despesa_estado_educacao) x;
UPDATE analitico.fato_despesa_estado_educacao f SET classe_credor = m.n
  FROM _classe m WHERE f.classe_credor = m.o AND m.o IS DISTINCT FROM m.n;

CREATE TEMP TABLE _historico ON COMMIT DROP AS
SELECT o, staging.frase(o) AS n
FROM (SELECT DISTINCT historico AS o FROM analitico.fato_despesa_estado_educacao) x;
UPDATE analitico.fato_despesa_estado_educacao f SET historico = m.n
  FROM _historico m WHERE f.historico = m.o AND m.o IS DISTINCT FROM m.n;
