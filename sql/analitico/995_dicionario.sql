-- Dicionario de dados do schema analitico (catalogo vivo).
--
-- Fonte unica da descricao de cada tabela e coluna do analitico:
--   catalogo.tabela         uma linha por tabela: o que e, grao, area do painel, ciclo do
--                           Data Lake, fontes, frequencia de atualizacao, chaves de ligacao;
--   catalogo.coluna_padrao  descricao das colunas que tem o mesmo nome e o mesmo sentido em varias
--                           tabelas (ano, cod_ibge, co_entidade, data_coleta...);
--   catalogo.coluna         descricao das demais colunas, tabela a tabela (vale sobre a padrao).
-- A cada carga este arquivo:
--   1. aplica as descricoes como COMMENT ON TABLE/COLUMN (aparecem no DBeaver, no Power BI e em
--      qualquer ferramenta que leia o catalogo do PostgreSQL);
--   2. grava catalogo.situacao: linhas e ultima coleta de cada tabela, na data da carga;
--   3. falha se alguma tabela ou coluna do analitico ficar sem descricao (tabela ou coluna nova
--      precisa entrar aqui).
-- As views catalogo.v_tabelas e catalogo.v_colunas juntam tudo com o tipo real de cada coluna;
-- o documento docs/CATALOGO_DE_DADOS.md e gerado a partir delas (orquestracao/catalogo.py).
--
-- Areas e ciclos seguem o plano de entregas do projeto (data lake e paineis de BI):
--   ciclo 1  Visao executiva; Rede e oferta
--   ciclo 2  Infraestrutura; Fluxo e aprendizagem
--   ciclo 3a Financiamento e execucao
--   ciclo 3b Obras, compras e contratos
--   ciclo 4  Contexto e intersetorial; Comunicacao

CREATE SCHEMA IF NOT EXISTS catalogo;
COMMENT ON SCHEMA catalogo IS 'Dicionario de dados vivo do analitico: tabelas, colunas, area do painel, ciclo, fonte e situacao da ultima carga.';

-- ------------------------------------------------------------------ tabelas
DROP TABLE IF EXISTS catalogo.tabela CASCADE;
CREATE TABLE catalogo.tabela (
    tabela        text PRIMARY KEY,
    tipo          text NOT NULL,      -- Dimensão | Fato | Ponte
    descricao     text NOT NULL,
    grao          text NOT NULL,      -- o que e uma linha
    area_painel   text NOT NULL,      -- area(s) do painel que usam a tabela
    ciclo         text NOT NULL,      -- ciclo de entrega do data lake
    fontes        text NOT NULL,      -- origem dos dados
    raw           text,               -- tabela(s) do schema raw de onde vem
    frequencia    text NOT NULL,      -- com que frequencia a fonte atualiza
    periodo       text,               -- cobertura no tempo
    chaves        text                -- como liga com as outras tabelas
);
INSERT INTO catalogo.tabela VALUES
-- dimensoes comuns
('dim_calendario', 'Dimensão', 'Calendário diário com feriados nacionais e estaduais do Acre, dias úteis e colunas relativas à data da carga (atual, meses para hoje, fechamento).', 'dia', 'Todas (dimensão comum)', 'Todos', 'Calculada no próprio banco', NULL, 'diária (recalculada a cada carga)', '2001 a ano corrente + 4', 'data -> colunas de data dos fatos'),
('dim_ano', 'Dimensão', 'Um ano por linha, para as tabelas anuais (Censo, Ideb, Saeb, SIOPE, SICONFI).', 'ano', 'Todas (dimensão comum)', 'Todos', 'Calculada no próprio banco', NULL, 'diária (recalculada a cada carga)', '2001 a ano corrente + 4', 'ano -> ano dos fatos'),
('dim_municipio', 'Dimensão', 'Os 22 municípios do Acre, com regiões do IBGE e o núcleo regional da SEE.', 'município', 'Todas (dimensão comum)', 'Todos', 'IBGE localidades + núcleo regional do Censo Escolar', 'ibge_municipios', 'eventual', 'atual', 'cod_ibge -> cod_ibge dos fatos'),
('dim_rede', 'Dimensão', 'Redes de ensino padronizadas (estadual, municipal, federal, privada e os recortes somados).', 'rede', 'Todas (dimensão comum)', 'Todos', 'Calculada no próprio banco', NULL, 'fixa', NULL, 'rede_id -> rede_id dos fatos de educação'),
('dim_etapa', 'Dimensão', 'Etapas de ensino padronizadas (creche ao ensino médio e EJA), com a etapa que contém cada uma.', 'etapa', 'Todas (dimensão comum)', 'Todos', 'Calculada no próprio banco', NULL, 'fixa', NULL, 'etapa_id -> etapa_id dos fatos de educação'),
-- rede e oferta / infraestrutura
('dim_escola', 'Dimensão', 'Cadastro das escolas do Acre: retrato do ano mais recente do Censo Escolar mais os dados do Catálogo de Escolas do Inep.', 'escola', 'Rede e oferta', '1', 'Inep Censo Escolar + Catálogo de Escolas (exportação manual anual)', 'inep_censo_escola, inep_catalogo_escolas', 'anual', '2010 a 2025', 'co_entidade -> fatos por escola; cod_ibge -> dim_municipio; rede_id -> dim_rede'),
('dim_escola_geo', 'Dimensão', 'Coordenada final de cada escola e o contexto geográfico em volta: distância a via, rio, unidade de saúde, terra indígena, aldeia e unidade de conservação; acesso estimado.', 'escola', 'Rede e oferta; Infraestrutura; Contexto e intersetorial', '1', 'Catálogo do Inep, IBGE CNEFE, OpenStreetMap, CNES, FUNAI, MMA (cálculo em orquestracao/geo_escolas.py)', 'inep_catalogo_escolas, ibge_cnefe_estabelecimento, osm_via, osm_hidrografia, cnes_estabelecimento, funai_terra_indigena, funai_aldeia, mma_uc_poligono', 'anual (recalculada a cada carga)', 'atual', 'co_entidade -> dim_escola (1:1)'),
('fato_censo_escola', 'Fato', 'Censo Escolar por escola e ano: matrículas por etapa e turno, docentes, turmas, infraestrutura, acessibilidade, tecnologia, transporte, profissionais e regularização (144 colunas).', 'escola x ano', 'Rede e oferta; Infraestrutura; Visão executiva', '1 e 2', 'Inep Censo Escolar (microdados)', 'inep_censo_escola', 'anual', '2010 a 2025', 'co_entidade -> dim_escola; cod_ibge -> dim_municipio; ano -> dim_ano; rede_id -> dim_rede'),
('fato_populacao_idade_escolar', 'Fato', 'População residente por faixa de idade escolar (Censos Demográficos 2010 e 2022), denominador das taxas de atendimento.', 'município x faixa de idade', 'Rede e oferta', '1', 'IBGE SIDRA (Censos Demográficos)', 'ibge_sidra', 'decenal (Censo Demográfico)', '2010 e 2022', 'cod_ibge -> dim_municipio; etapa_id -> dim_etapa'),
('fato_escola_conectividade', 'Fato', 'Conectividade de cada escola pública (MEC Escolas Conectadas): energia, internet, Wi-Fi, velocidade adequada e as políticas federal e estadual que atendem a escola.', 'escola', 'Infraestrutura', '2', 'MEC - Escolas Conectadas', 'mec_escolas_conectadas', 'mensal', 'atual', 'co_entidade -> dim_escola; cod_ibge -> dim_municipio; rede_id -> dim_rede'),
('fato_conectividade_municipio', 'Fato', 'Densidade de acessos de banda larga fixa e telefonia móvel por 100 habitantes, por município e mês.', 'serviço x município x mês', 'Infraestrutura; Contexto e intersetorial', '2', 'Anatel', 'anatel_densidade', 'mensal', '2005 em diante', 'cod_ibge -> dim_municipio'),
-- fluxo e aprendizagem
('fato_inep_indicador', 'Fato', 'Indicadores educacionais do Inep em formato longo: rendimento (aprovação, reprovação, abandono), distorção idade-série, alunos por turma, horas-aula, formação, esforço e regularidade docente, complexidade de gestão, remuneração docente e taxa de não resposta.', 'indicador x medida x etapa x rede x localização x ano x (escola, município ou estado)', 'Fluxo e aprendizagem; Rede e oferta', '2', 'Inep Indicadores Educacionais', 'inep_indicadores', 'anual', '2010 a 2025', 'co_entidade -> dim_escola; cod_ibge -> dim_municipio; rede_id -> dim_rede; etapa_id -> dim_etapa'),
('fato_ideb', 'Fato', 'Ideb por escola, município e estado, com meta, notas Saeb (padronizada, matemática e português) e indicador de rendimento. As notas por escola são o Saeb por escola.', 'edição x etapa x nível x rede x (escola, município ou estado)', 'Fluxo e aprendizagem; Visão executiva', '2', 'Inep Ideb', 'inep_ideb', 'bienal', '2005 a 2025', 'co_entidade -> dim_escola; cod_ibge -> dim_municipio; rede_id -> dim_rede; etapa_id -> dim_etapa'),
('fato_saeb', 'Fato', 'Resultados do Saeb em formato longo: proficiência média e distribuição por nível da escala, por série e disciplina.', 'edição x nível x rede x localização x série x disciplina x medida', 'Fluxo e aprendizagem', '2', 'Inep Saeb (planilhas de resultados)', 'inep_saeb_resultados', 'bienal', '2017 a 2025', 'cod_ibge -> dim_municipio; rede_id -> dim_rede; etapa_id -> dim_etapa'),
('fato_inse_escola', 'Fato', 'Indicador de Nível Socioeconômico (INSE) das escolas que fizeram o Saeb.', 'escola x edição', 'Fluxo e aprendizagem; Contexto e intersetorial', '2', 'Inep INSE', 'inep_inse_escola', 'bienal', '2013 a 2023', 'co_entidade -> dim_escola; cod_ibge -> dim_municipio'),
('fato_alfabetizacao', 'Fato', 'Indicador Criança Alfabetizada (CNCA): % de alunos alfabetizados no 2º ano, distribuição por nível e metas até 2030.', 'ano x nível x rede x (município ou estado)', 'Fluxo e aprendizagem; Visão executiva', '2', 'Inep Avaliação da Alfabetização', 'inep_alfabetizacao, inep_alfabetizacao_metas', 'anual', '2024 em diante', 'cod_ibge -> dim_municipio; rede_id -> dim_rede; etapa_id -> dim_etapa'),
('fato_pnd', 'Fato', 'Prova Nacional Docente: inscritos, presença e notas dos candidatos a professor que fizeram a prova no Acre, por área.', 'ano x município da prova x área x tipo de inscrição', 'Fluxo e aprendizagem', '2', 'Inep Prova Nacional Docente (microdados)', 'inep_pnd', 'anual', '2025 em diante', 'cod_ibge -> dim_municipio'),
-- financiamento e execucao
('fato_siope_indicador', 'Fato', 'Indicadores do SIOPE declarados pelo Estado e municípios: aplicação em MDE, Fundeb no magistério, gasto por aluno.', 'indicador x período x ente', 'Financiamento e execução', '3a', 'FNDE SIOPE (FTP)', 'siope_indicadores', 'parada em 2019 (a fonte não publica mais em arquivo)', '2010 a 2019', 'cod_ibge -> dim_municipio; ano -> dim_ano'),
('fato_siconfi_despesa_educacao', 'Fato', 'Despesa com educação do RREO (Anexo 2) por subfunção: dotação, empenhado, liquidado e restos a pagar.', 'ente x exercício x bimestre x subfunção', 'Financiamento e execução', '3a', 'Tesouro SICONFI (RREO)', 'siconfi_rreo_educacao', 'bimestral', '2015 em diante', 'cod_ibge -> dim_municipio; exercicio -> dim_ano'),
('fato_tesouro_transferencia', 'Fato', 'Transferências constitucionais da União (FPM, FPE, Fundeb, ITR, CIDE...) por ente, mês e decêndio.', 'ente x mês x transferência', 'Financiamento e execução', '3a', 'Tesouro Transparente', 'tesouro_transferencias', 'mensal', '2010 em diante', 'cod_ibge -> dim_municipio; competencia -> dim_calendario'),
('fato_transferencia_educacao', 'Fato', 'Transferências federais da educação: PNAE, PDDE (por escola), PNATE, Fundeb, Salário-Educação, Caminho da Escola.', 'favorecido x programa x ação x mês', 'Financiamento e execução', '3a', 'CGU - Portal da Transparência (download de transferências)', 'cgu_transferencias_educacao', 'mensal', '2014 em diante', 'cod_ibge -> dim_municipio; competencia -> dim_calendario'),
('fato_despesa_estado_educacao', 'Fato', 'Despesas do Estado do Acre com educação (SEE, Fundeb, educação profissional) por empenho: empenhado, liquidado e pago, credor, elemento e fonte.', 'empenho', 'Financiamento e execução; Obras, compras e contratos', '3a', 'Portal da Transparência do Acre (exportação manual de CSV)', 'transparencia_ac_despesas', 'manual (exportação periódica)', '2010 em diante', 'ano -> dim_ano'),
('fato_cgu_emenda', 'Fato', 'Emendas parlamentares federais com gasto no Acre: empenhado, liquidado, pago e restos a pagar.', 'emenda', 'Financiamento e execução', '3a', 'CGU - API do Portal da Transparência', 'cgu_emendas', 'contínua', '2014 em diante', 'cod_ibge -> dim_municipio; ano -> dim_ano'),
('fato_cgu_convenio', 'Fato', 'Convênios e contratos de repasse do MEC e do FNDE com convenentes no Acre (origem Transferegov, publicados pela CGU).', 'convênio', 'Financiamento e execução', '3a', 'CGU - API do Portal da Transparência', 'cgu_convenios', 'contínua', 'início de vigência de 2006 em diante', 'cod_ibge -> dim_municipio'),
('fato_transferegov', 'Fato', 'Transferências da União ao Estado do Acre e aos municípios no Transferegov.br: transferências especiais (emendas "PIX") e fundo a fundo, com marca de educação.', 'plano de ação', 'Financiamento e execução', '3a', 'Transferegov.br (API pública de dados abertos)', 'transferegov_especiais_plano, transferegov_especiais_executor, transferegov_fundoafundo_plano', 'diária', '2020 em diante', 'cod_ibge -> dim_municipio; ano -> dim_ano'),
-- obras, compras e contratos
('fato_obra_educacao', 'Fato', 'Obras de educação no Acre cadastradas no ObrasGov.br (tipo Educação ou repassador MEC/FNDE), com coordenadas; obras que saíram da fonte continuam marcadas.', 'obra (projeto de investimento)', 'Obras, compras e contratos', '3b', 'ObrasGov.br (API pública)', 'obrasgov_projeto_investimento (+ obrasgov_projetos, API antiga congelada)', 'semanal', 'atual + removidas', 'cod_ibge -> dim_municipio'),
('fato_compra_educacao', 'Fato', 'Contratações (compras) de educação publicadas no PNCP no Acre, por unidade de educação ou por objeto de educação.', 'contratação', 'Obras, compras e contratos', '3b', 'PNCP - API de consulta', 'pncp_contratacoes_educacao', 'contínua', '2022 em diante', 'cod_ibge -> dim_municipio; numero_controle_pncp -> fato_contrato_educacao.numero_controle_pncp_compra'),
('fato_contrato_educacao', 'Fato', 'Contratos publicados no PNCP pelas unidades de educação do Acre (SEE, IEPTEC, IFAC, Secretaria Municipal de Educação de Rio Branco).', 'contrato', 'Obras, compras e contratos', '3b', 'PNCP - API de consulta (contratos)', 'pncp_contratos_educacao', 'contínua', '2023 em diante', 'numero_controle_pncp_compra -> fato_compra_educacao; cod_ibge -> dim_municipio'),
-- contexto e intersetorial
('fato_ibge_contexto', 'Fato', 'População, PIB e PIB per capita por município e estado.', 'município ou estado x ano', 'Contexto e intersetorial; Visão executiva', '4', 'IBGE SIDRA', 'ibge_sidra', 'anual', '2001 em diante', 'cod_ibge -> dim_municipio; ano -> dim_ano'),
('fato_beneficio_social', 'Fato', 'Benefícios sociais pagos por município e mês (Bolsa Família, BPC e outros).', 'programa x município x mês', 'Contexto e intersetorial', '4', 'CGU - Portal da Transparência (benefícios)', 'cgu_beneficio_municipio', 'mensal', '2013 em diante', 'cod_ibge -> dim_municipio; competencia -> dim_calendario'),
('dim_estabelecimento_saude', 'Dimensão', 'Estabelecimentos de saúde do Acre (CNES), com tipo, esfera, atendimento SUS e coordenadas.', 'estabelecimento de saúde', 'Contexto e intersetorial', '4', 'DataSUS CNES', 'cnes_estabelecimento', 'mensal', 'atual', 'cod_ibge -> dim_municipio; cnes -> dim_escola_geo.ubs_cnes'),
('fato_nascido_vivo', 'Fato', 'Nascidos vivos por município de residência e ano: mães adolescentes, pré-natal, baixo peso e prematuridade (projeção de demanda por creche).', 'município x ano', 'Contexto e intersetorial', '4', 'DataSUS SINASC', 'sinasc_nascido_vivo', 'anual', '2010 em diante', 'cod_ibge -> dim_municipio; ano -> dim_ano'),
('fato_foco_queimada', 'Fato', 'Focos de queimada detectados por satélite no Acre.', 'foco de queimada', 'Contexto e intersetorial', '4', 'INPE - Programa Queimadas', 'inpe_foco_queimada', 'diária', '2010 em diante', 'cod_ibge -> dim_municipio; data -> dim_calendario'),
('fato_escola_queimada', 'Fato', 'Quantidade de focos de queimada a até 10 km de cada escola, por ano.', 'escola x ano', 'Contexto e intersetorial; Infraestrutura', '4', 'INPE Queimadas cruzado com a coordenada das escolas', 'inpe_foco_queimada', 'anual (recalculada a cada carga)', '2010 em diante', 'co_entidade -> dim_escola; ano -> dim_ano'),
('dim_unidade_conservacao', 'Dimensão', 'Unidades de conservação no Acre (cadastro nacional do MMA).', 'unidade de conservação', 'Contexto e intersetorial', '4', 'MMA - Cadastro Nacional de Unidades de Conservação', 'mma_uc_cadastro, mma_uc_poligono', 'eventual', 'atual', 'nome_uc -> dim_escola_geo.unidade_conservacao_proxima'),
-- comunicacao
('fato_noticia_see', 'Fato', 'Notícias de educação do site da SEE e da Agência de Notícias do Acre (categoria Educação).', 'notícia', 'Comunicação', '4', 'Site da SEE (RSS) e Agência de Notícias do Acre (API WordPress)', 'see_noticias, agencia_noticias', 'diária', 'Agência desde 2008; SEE recente', 'link -> ponte_noticia_municipio'),
('ponte_noticia_municipio', 'Ponte', 'Municípios citados em cada notícia (uma notícia pode citar vários).', 'notícia x município citado', 'Comunicação', '4', 'Calculada a partir do texto das notícias', 'see_noticias, agencia_noticias', 'diária', NULL, 'link -> fato_noticia_see; cod_ibge -> dim_municipio');

-- ------------------------------------------------------------------ colunas com o mesmo sentido em varias tabelas
DROP TABLE IF EXISTS catalogo.coluna_padrao CASCADE;
CREATE TABLE catalogo.coluna_padrao (coluna text PRIMARY KEY, descricao text NOT NULL);
INSERT INTO catalogo.coluna_padrao VALUES
('ano', 'Ano de referência do dado.'),
('mes', 'Mês de referência (1 a 12).'),
('competencia', 'Mês de referência como data (primeiro dia do mês).'),
('edicao', 'Edição (ano de aplicação) da avaliação ou do indicador.'),
('cod_ibge', 'Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio.'),
('municipio', 'Nome do município.'),
('co_entidade', 'Código Inep da escola. Liga com dim_escola e dim_escola_geo.'),
('nivel', 'Nível geográfico da linha: escola, municipio ou estado.'),
('esfera', 'Esfera de governo: Federal, Estadual ou Municipal.'),
('rede', 'Rede de ensino como publicada pela fonte (Estadual, Municipal, Federal, Privada, Pública, Total). Para filtrar e cruzar tabelas, use rede_id.'),
('dependencia', 'Dependência administrativa (rede) como publicada pela fonte. Para filtrar e cruzar tabelas, use rede_id.'),
('rede_id', 'Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original.'),
('etapa', 'Etapa de ensino como publicada pela fonte. Para filtrar e cruzar tabelas, use etapa_id.'),
('etapa_id', 'Etapa padronizada (infantil_creche, fundamental_anos_iniciais, medio, eja...). Liga com dim_etapa. Calculada pelo banco a partir da coluna original.'),
('localizacao', 'Localização: Urbana, Rural ou Total.'),
('latitude', 'Latitude em graus decimais (WGS 84).'),
('longitude', 'Longitude em graus decimais (WGS 84).'),
('data_coleta', 'Data e hora em que o dado foi baixado da fonte pela rotina.'),
('valor', 'Valor numérico da linha (em R$ quando for dinheiro).'),
('situacao', 'Situação do registro segundo a fonte.'),
('objeto', 'Objeto (descrição do que foi contratado, comprado ou pactuado).'),
('link', 'Endereço do registro na fonte original.'),
('nome', 'Nome do registro (escola, ente ou município, conforme a tabela).'),
('orgao', 'Órgão responsável.'),
('orgao_cnpj', 'CNPJ do órgão (só dígitos).'),
('unidade', 'Unidade administrativa do órgão.'),
('data_publicacao', 'Data de publicação na fonte.'),
('programa', 'Programa ao qual o valor pertence.'),
('area', 'Área de conhecimento ou de avaliação.'),
('populacao', 'População residente.'),
('periodo', 'Período de referência dentro do ano (bimestre ou semestre, conforme a fonte).'),
('arquivo_origem', 'Arquivo da fonte de onde a linha foi lida (rastreabilidade).'),
('arquivo', 'Arquivo da fonte de onde a linha foi lida (rastreabilidade).'),
('data_referencia', 'Data da carga usada para calcular as colunas relativas a hoje.'),
('data', 'Data do registro.'),
('tipo_transferencia', 'Tipo de transferência (legal, constitucional, voluntária...).'),
('funcao', 'Função orçamentária.'),
('subfuncao', 'Subfunção orçamentária.'),
('descricao', 'Descrição do registro.');

-- ------------------------------------------------------------------ colunas especificas de cada tabela
DROP TABLE IF EXISTS catalogo.coluna CASCADE;
CREATE TABLE catalogo.coluna (tabela text NOT NULL, coluna text NOT NULL, descricao text NOT NULL,
                              PRIMARY KEY (tabela, coluna));
INSERT INTO catalogo.coluna VALUES
-- dim_calendario
('dim_calendario', 'data', 'Dia (chave da dimensão).'),
('dim_calendario', 'data_indice', 'Número sequencial do dia, desde o início do calendário.'),
('dim_calendario', 'dias_para_hoje', 'Dias entre a data e o dia da carga (negativo = passado).'),
('dim_calendario', 'data_atual', '"Atual" no dia da carga; senão a data em DD/MM/AAAA.'),
('dim_calendario', 'ano_inicio', 'Primeiro dia do ano.'),
('dim_calendario', 'ano_fim', 'Último dia do ano.'),
('dim_calendario', 'ano_indice', 'Número sequencial do ano desde o início do calendário.'),
('dim_calendario', 'ano_decrescente_nome', 'Ano (para ordenar decrescente junto com ano_decrescente_numero).'),
('dim_calendario', 'ano_decrescente_numero', 'Ano negativo, usado para ordenar os anos do mais recente para o mais antigo.'),
('dim_calendario', 'anos_para_hoje', 'Anos entre a data e o ano da carga (0 = ano atual).'),
('dim_calendario', 'ano_atual', '"Atual" no ano da carga; senão o ano.'),
('dim_calendario', 'dia_do_mes', 'Dia do mês (1 a 31).'),
('dim_calendario', 'dia_do_ano', 'Dia do ano (1 a 366).'),
('dim_calendario', 'dia_da_semana_numero', 'Dia da semana (0 = segunda ... 6 = domingo).'),
('dim_calendario', 'dia_da_semana_nome', 'Nome do dia da semana.'),
('dim_calendario', 'dia_da_semana_nome_abreviado', 'Nome do dia da semana abreviado.'),
('dim_calendario', 'mes_numero', 'Mês (1 a 12).'),
('dim_calendario', 'mes_nome', 'Nome do mês.'),
('dim_calendario', 'mes_nome_abreviado', 'Nome do mês abreviado.'),
('dim_calendario', 'mes_ano_nome', 'Mês/ano abreviado (jan/26).'),
('dim_calendario', 'mes_ano_numero', 'Ano e mês como número (202601).'),
('dim_calendario', 'mes_dia_numero', 'Mês e dia como número (0115), para ordenar datas sem o ano.'),
('dim_calendario', 'mes_dia_nome', 'Dia/mês (15/jan).'),
('dim_calendario', 'mes_inicio', 'Primeiro dia do mês.'),
('dim_calendario', 'mes_fim', 'Último dia do mês.'),
('dim_calendario', 'mes_indice', 'Número sequencial do mês desde o início do calendário.'),
('dim_calendario', 'meses_para_hoje', 'Meses entre a data e o mês da carga (0 = mês atual).'),
('dim_calendario', 'mes_atual_nome', '"Atual" no mês da carga; senão o nome do mês.'),
('dim_calendario', 'mes_atual_nome_abreviado', '"Atual" no mês da carga; senão o nome abreviado.'),
('dim_calendario', 'mes_ano_atual_nome', '"Mês Atual", "Mês Anterior" ou mês/ano abreviado.'),
('dim_calendario', 'bimestre_numero', 'Bimestre (1 a 6), período do SIOPE e do SICONFI.'),
('dim_calendario', 'bimestre_ano_nome', 'Bimestre e ano (1º bim 2026).'),
('dim_calendario', 'bimestre_ano_numero', 'Ano e bimestre como número (202601).'),
('dim_calendario', 'trimestre_numero', 'Trimestre (1 a 4).'),
('dim_calendario', 'trimestre_ano_nome', 'Trimestre e ano (T1 2026).'),
('dim_calendario', 'trimestre_ano_numero', 'Ano e trimestre como número (202601).'),
('dim_calendario', 'semestre_numero', 'Semestre (1 ou 2).'),
('dim_calendario', 'semestre_ano_nome', 'Semestre e ano (S1 2026).'),
('dim_calendario', 'semestre_ano_numero', 'Ano e semestre como número (202601).'),
('dim_calendario', 'semestre_indice', 'Número sequencial do semestre desde o início do calendário.'),
('dim_calendario', 'semestres_para_hoje', 'Semestres entre a data e o semestre da carga.'),
('dim_calendario', 'semestre_atual', '"Atual" no semestre da carga; senão S1/S2 e o ano.'),
('dim_calendario', 'data_fechamento_ref', 'Data de referência do mês de fechamento: dias até o dia 16 ficam no mês; depois, no mês seguinte.'),
('dim_calendario', 'ano_fechamento', 'Ano do mês de fechamento.'),
('dim_calendario', 'mes_fechamento_nome', 'Nome do mês de fechamento.'),
('dim_calendario', 'mes_fechamento_nome_abreviado', 'Nome abreviado do mês de fechamento.'),
('dim_calendario', 'mes_fechamento_numero', 'Número do mês de fechamento.'),
('dim_calendario', 'mes_ano_fechamento_nome', 'Mês/ano de fechamento abreviado.'),
('dim_calendario', 'mes_ano_fechamento_numero', 'Ano e mês de fechamento como número.'),
('dim_calendario', 'feriado', 'Nome do feriado nacional ou estadual do Acre (municipais não entram).'),
('dim_calendario', 'feriado_tipo', 'Tipo do feriado: nacional ou estadual.'),
('dim_calendario', 'ponto_facultativo', 'Ponto facultativo (Carnaval, Quarta de Cinzas, Corpus Christi, vésperas de Natal e Ano Novo); não tira o dia útil.'),
('dim_calendario', 'dia_util_numero', '1 = dia útil (segunda a sexta, sem feriado); 0 = não útil.'),
('dim_calendario', 'dia_util_nome', 'Dia Útil ou Dia Não Útil.'),
('dim_calendario', 'futuro', 'Sim se a data é posterior ao dia da carga.'),
-- dim_ano
('dim_ano', 'ano_inicio', 'Primeiro dia do ano.'),
('dim_ano', 'ano_fim', 'Último dia do ano.'),
('dim_ano', 'ano_indice', 'Número sequencial do ano desde o início do calendário.'),
('dim_ano', 'ano_decrescente_numero', 'Ano negativo, para ordenar do mais recente para o mais antigo.'),
('dim_ano', 'anos_para_hoje', 'Anos entre o ano e o ano da carga (0 = ano atual).'),
('dim_ano', 'ano_atual', '"Atual" no ano da carga; senão o ano.'),
('dim_ano', 'dias_uteis', 'Quantidade de dias úteis no ano (sem fins de semana e feriados nacionais e estaduais).'),
-- dim_municipio
('dim_municipio', 'nome', 'Nome do município.'),
('dim_municipio', 'microrregiao', 'Microrregião do IBGE.'),
('dim_municipio', 'mesorregiao', 'Mesorregião do IBGE.'),
('dim_municipio', 'regiao_imediata', 'Região geográfica imediata do IBGE.'),
('dim_municipio', 'regiao_intermediaria', 'Região geográfica intermediária do IBGE.'),
('dim_municipio', 'co_orgao_regional', 'Código do núcleo regional da SEE no Censo Escolar.'),
('dim_municipio', 'regional', 'Núcleo regional da SEE (Alto Acre, Baixo Acre, Purus, Tarauacá/Envira, Juruá).'),
-- dim_rede / dim_etapa
('dim_rede', 'rede', 'Nome da rede para exibição.'),
('dim_rede', 'publica', 'Verdadeiro para redes públicas; vazio no total.'),
('dim_rede', 'agregada', 'Verdadeiro quando a linha soma outras redes (estadual_municipal, publica, total): não somar junto com as redes que ela contém.'),
('dim_rede', 'ordem', 'Ordem de exibição.'),
('dim_rede', 'descricao', 'O que a rede contém.'),
('dim_etapa', 'etapa', 'Nome da etapa para exibição.'),
('dim_etapa', 'nivel_ensino', 'Nível de ensino da etapa (Educação infantil, Ensino fundamental, Ensino médio, EJA).'),
('dim_etapa', 'etapa_pai', 'Etapa que contém esta (anos iniciais -> fundamental).'),
('dim_etapa', 'agregada', 'Verdadeiro quando a etapa soma outras (infantil, fundamental, eja, todas).'),
('dim_etapa', 'ordem', 'Ordem de exibição.'),
('dim_etapa', 'idade_referencia', 'Idade de referência da etapa.'),
-- dim_escola
('dim_escola', 'nome', 'Nome da escola.'),
('dim_escola', 'localidade_diferenciada', 'Localidade diferenciada: área de assentamento, terra indígena, comunidade quilombola ou não se aplica.'),
('dim_escola', 'situacao', 'Situação de funcionamento no último Censo (em atividade, paralisada, extinta).'),
('dim_escola', 'ultimo_ano_censo', 'Último ano em que a escola aparece no Censo Escolar.'),
('dim_escola', 'endereco', 'Endereço (Catálogo de Escolas).'),
('dim_escola', 'telefone', 'Telefone da escola (Catálogo de Escolas).'),
('dim_escola', 'porte', 'Porte da escola por número de matrículas (Catálogo de Escolas).'),
('dim_escola', 'etapas_oferecidas', 'Etapas e modalidades oferecidas (Catálogo de Escolas).'),
('dim_escola', 'latitude', 'Latitude do Catálogo do Inep (só cerca de 1/3 das escolas). Para a coordenada final use dim_escola_geo.'),
('dim_escola', 'longitude', 'Longitude do Catálogo do Inep. Para a coordenada final use dim_escola_geo.'),
('dim_escola', 'tem_coordenada', 'A escola tem coordenada no Catálogo do Inep.'),
('dim_escola', 'no_catalogo', 'A escola foi encontrada no Catálogo de Escolas do Inep.'),
-- dim_escola_geo
('dim_escola_geo', 'latitude', 'Latitude final da escola (Catálogo do Inep, ou CNEFE do IBGE quando o Catálogo não tem).'),
('dim_escola_geo', 'longitude', 'Longitude final da escola (Catálogo do Inep, ou CNEFE do IBGE quando o Catálogo não tem).'),
('dim_escola_geo', 'fonte_coordenada', 'De onde veio a coordenada: catalogo_inep, cnefe_ibge ou sem coordenada.'),
('dim_escola_geo', 'cnefe_nome', 'Nome do estabelecimento de ensino no CNEFE usado para a coordenada.'),
('dim_escola_geo', 'cnefe_nota', 'Nota de semelhança entre o nome da escola e o do CNEFE (0 a 100).'),
('dim_escola_geo', 'cnefe_mesmo_cep', 'O estabelecimento do CNEFE tem o mesmo CEP da escola.'),
('dim_escola_geo', 'dist_catalogo_cnefe_km', 'Distância entre a coordenada do Catálogo e a do CNEFE, quando as duas existem (km).'),
('dim_escola_geo', 'coordenada_divergente', 'Catálogo e CNEFE a mais de 1 km de distância.'),
('dim_escola_geo', 'dist_via_principal_km', 'Distância até a estrada principal mais próxima (OpenStreetMap, km).'),
('dim_escola_geo', 'via_principal', 'Nome ou referência da estrada principal mais próxima.'),
('dim_escola_geo', 'dist_via_km', 'Distância até qualquer via mapeada (ramal, vicinal, rua), em km.'),
('dim_escola_geo', 'via_tipo', 'Tipo da via mais próxima no OpenStreetMap.'),
('dim_escola_geo', 'dist_rio_km', 'Distância até o rio mais próximo (km).'),
('dim_escola_geo', 'rio', 'Nome do rio mais próximo.'),
('dim_escola_geo', 'dist_ubs_km', 'Distância até a unidade básica de saúde mais próxima (CNES, km).'),
('dim_escola_geo', 'ubs_cnes', 'Código CNES da unidade básica de saúde mais próxima (liga com dim_estabelecimento_saude.cnes).'),
('dim_escola_geo', 'ubs_nome', 'Nome da unidade básica de saúde mais próxima.'),
('dim_escola_geo', 'ubs_ate_5km', 'Quantidade de unidades básicas de saúde a até 5 km.'),
('dim_escola_geo', 'dist_terra_indigena_km', 'Distância até a terra indígena mais próxima (0 = dentro, km).'),
('dim_escola_geo', 'terra_indigena_proxima', 'Terra indígena mais próxima (FUNAI).'),
('dim_escola_geo', 'dentro_terra_indigena', 'A escola fica dentro de terra indígena.'),
('dim_escola_geo', 'etnia_terra_indigena', 'Etnia da terra indígena mais próxima.'),
('dim_escola_geo', 'dist_aldeia_km', 'Distância até a aldeia indígena mais próxima (FUNAI, km).'),
('dim_escola_geo', 'aldeia_proxima', 'Aldeia indígena mais próxima.'),
('dim_escola_geo', 'dist_unidade_conservacao_km', 'Distância até a unidade de conservação mais próxima (0 = dentro, km).'),
('dim_escola_geo', 'dentro_unidade_conservacao', 'A escola fica dentro de unidade de conservação.'),
('dim_escola_geo', 'unidade_conservacao_proxima', 'Unidade de conservação mais próxima (MMA).'),
('dim_escola_geo', 'uc_categoria', 'Categoria da unidade de conservação mais próxima.'),
('dim_escola_geo', 'uc_esfera', 'Esfera da unidade de conservação mais próxima.'),
('dim_escola_geo', 'acesso_estimado', 'Acesso provável: estrada principal a até 1 km; ramal, vicinal ou via urbana a até 1 km; beira de rio (provável acesso fluvial); ou sem estrada nem rio mapeados.'),
('dim_escola_geo', 'data_calculo', 'Data e hora do cálculo geográfico.'),
-- dim_estabelecimento_saude
('dim_estabelecimento_saude', 'cnes', 'Código CNES do estabelecimento.'),
('dim_estabelecimento_saude', 'nome_fantasia', 'Nome fantasia.'),
('dim_estabelecimento_saude', 'nome_razao_social', 'Razão social.'),
('dim_estabelecimento_saude', 'tipo_unidade', 'Código do tipo de unidade no CNES.'),
('dim_estabelecimento_saude', 'tipo_unidade_descricao', 'Tipo de unidade (posto de saúde, centro de saúde, hospital...).'),
('dim_estabelecimento_saude', 'grupo', 'Grupo do tipo de unidade: Atenção básica, Unidade móvel fluvial, Saúde indígena, Hospital/unidade mista, Urgência, CAPS, Outros.'),
('dim_estabelecimento_saude', 'atencao_basica', 'Unidade de atenção básica (usada nas distâncias das escolas).'),
('dim_estabelecimento_saude', 'atende_sus', 'Atende pelo SUS.'),
('dim_estabelecimento_saude', 'atendimento_hospitalar', 'Tem atendimento hospitalar.'),
('dim_estabelecimento_saude', 'centro_obstetrico', 'Tem centro obstétrico.'),
('dim_estabelecimento_saude', 'bairro', 'Bairro.'),
('dim_estabelecimento_saude', 'endereco', 'Endereço.'),
('dim_estabelecimento_saude', 'coord_valida', 'A coordenada está dentro do Acre.'),
-- dim_unidade_conservacao
('dim_unidade_conservacao', 'cd_cnuc', 'Código no Cadastro Nacional de Unidades de Conservação.'),
('dim_unidade_conservacao', 'nome_uc', 'Nome da unidade de conservação.'),
('dim_unidade_conservacao', 'categoria', 'Categoria (reserva extrativista, parque, floresta...).'),
('dim_unidade_conservacao', 'grupo', 'Grupo: proteção integral ou uso sustentável.'),
('dim_unidade_conservacao', 'orgao_gestor', 'Órgão gestor.'),
('dim_unidade_conservacao', 'uf', 'UF.'),
('dim_unidade_conservacao', 'municipios', 'Municípios abrangidos.'),
('dim_unidade_conservacao', 'ano_criacao', 'Ano de criação.'),
('dim_unidade_conservacao', 'area_ha', 'Área em hectares.'),
('dim_unidade_conservacao', 'plano_manejo', 'Tem plano de manejo.'),
('dim_unidade_conservacao', 'conselho_gestor', 'Tem conselho gestor.'),
('dim_unidade_conservacao', 'situacao', 'Situação no cadastro.'),
-- fato_censo_escola (Censo Escolar, uma linha por escola e ano; in_ = sim/nao, qt_ = quantidade)
('fato_censo_escola', 'no_entidade', 'Nome da escola no ano.'),
('fato_censo_escola', 'tp_localizacao_diferenciada', 'Localização diferenciada: área de assentamento, terra indígena, área remanescente de quilombo ou não se aplica.'),
('fato_censo_escola', 'situacao_funcionamento', 'Situação de funcionamento no ano (em atividade, paralisada, extinta).'),
('fato_censo_escola', 'qt_mat_bas', 'Matrículas na educação básica.'),
('fato_censo_escola', 'qt_mat_inf', 'Matrículas na educação infantil.'),
('fato_censo_escola', 'qt_mat_fund', 'Matrículas no ensino fundamental.'),
('fato_censo_escola', 'qt_mat_fund_ai', 'Matrículas nos anos iniciais do ensino fundamental.'),
('fato_censo_escola', 'qt_mat_fund_af', 'Matrículas nos anos finais do ensino fundamental.'),
('fato_censo_escola', 'qt_mat_med', 'Matrículas no ensino médio.'),
('fato_censo_escola', 'qt_mat_prof', 'Matrículas na educação profissional.'),
('fato_censo_escola', 'qt_mat_eja', 'Matrículas na EJA.'),
('fato_censo_escola', 'qt_mat_esp', 'Matrículas da educação especial.'),
('fato_censo_escola', 'qt_doc_bas', 'Docentes da educação básica (pessoas, sem repetir).'),
('fato_censo_escola', 'qt_tur_bas', 'Turmas da educação básica.'),
('fato_censo_escola', 'in_internet', 'Tem internet.'),
('fato_censo_escola', 'in_biblioteca', 'Tem biblioteca.'),
('fato_censo_escola', 'in_biblioteca_sala_leitura', 'Tem biblioteca ou sala de leitura.'),
('fato_censo_escola', 'in_laboratorio_informatica', 'Tem laboratório de informática.'),
('fato_censo_escola', 'in_quadra_esportes', 'Tem quadra de esportes.'),
('fato_censo_escola', 'in_alimentacao', 'Oferece alimentação escolar.'),
('fato_censo_escola', 'in_banheiro', 'Tem banheiro.'),
('fato_censo_escola', 'in_energia_inexistente', 'Não tem energia elétrica.'),
('fato_censo_escola', 'in_agua_inexistente', 'Não tem abastecimento de água.'),
('fato_censo_escola', 'in_esgoto_inexistente', 'Não tem esgotamento sanitário.'),
('fato_censo_escola', 'in_acessibilidade_inexistente', 'Não tem nenhum recurso de acessibilidade.'),
('fato_censo_escola', 'qt_mat_esp_cc', 'Matrículas da educação especial em classes comuns (inclusão).'),
('fato_censo_escola', 'qt_mat_esp_ce', 'Matrículas da educação especial em classes exclusivas.'),
('fato_censo_escola', 'qt_doc_esp', 'Docentes da educação especial.'),
('fato_censo_escola', 'qt_tur_esp', 'Turmas da educação especial.'),
('fato_censo_escola', 'in_sala_atendimento_especial', 'Tem sala de recursos multifuncionais (atendimento educacional especializado).'),
('fato_censo_escola', 'tp_aee', 'Oferta de atendimento educacional especializado: 0 não oferece, 1 não exclusivo, 2 exclusivo.'),
('fato_censo_escola', 'in_banheiro_pne', 'Tem banheiro acessível para pessoa com deficiência.'),
('fato_censo_escola', 'in_acessibilidade_rampas', 'Tem rampas.'),
('fato_censo_escola', 'in_acessibilidade_corrimao', 'Tem corrimão e guarda-corpos.'),
('fato_censo_escola', 'in_acessibilidade_elevador', 'Tem elevador.'),
('fato_censo_escola', 'in_acessibilidade_pisos_tateis', 'Tem pisos táteis.'),
('fato_censo_escola', 'in_acessibilidade_vao_livre', 'Tem vão livre (portas com largura mínima).'),
('fato_censo_escola', 'in_acessibilidade_sinal_sonoro', 'Tem sinalização sonora.'),
('fato_censo_escola', 'in_acessibilidade_sinal_tatil', 'Tem sinalização tátil.'),
('fato_censo_escola', 'in_acessibilidade_sinal_visual', 'Tem sinalização visual.'),
('fato_censo_escola', 'qt_salas_utilizadas_acessiveis', 'Salas de aula acessíveis.'),
('fato_censo_escola', 'in_material_ped_edu_esp', 'Tem material pedagógico para a educação especial.'),
('fato_censo_escola', 'qt_prof_trad_libras', 'Tradutores e intérpretes de Libras.'),
('fato_censo_escola', 'qt_prof_revisor_braille', 'Revisores de Braille.'),
('fato_censo_escola', 'qt_prof_administrativos', 'Profissionais administrativos.'),
('fato_censo_escola', 'qt_prof_servicos_gerais', 'Profissionais de serviços gerais.'),
('fato_censo_escola', 'qt_prof_bibliotecario', 'Bibliotecários e auxiliares de biblioteca.'),
('fato_censo_escola', 'qt_prof_saude', 'Profissionais de saúde.'),
('fato_censo_escola', 'qt_prof_coordenador', 'Coordenadores de turno ou disciplinares.'),
('fato_censo_escola', 'qt_prof_fonaudiologo', 'Fonoaudiólogos.'),
('fato_censo_escola', 'qt_prof_nutricionista', 'Nutricionistas.'),
('fato_censo_escola', 'qt_prof_psicologo', 'Psicólogos.'),
('fato_censo_escola', 'qt_prof_alimentacao', 'Profissionais da alimentação escolar (merendeiras, cozinheiras).'),
('fato_censo_escola', 'qt_prof_pedagogia', 'Profissionais de apoio pedagógico (pedagogos, coordenadores pedagógicos).'),
('fato_censo_escola', 'qt_prof_secretario', 'Secretários escolares.'),
('fato_censo_escola', 'qt_prof_seguranca', 'Profissionais de segurança, guardas e vigias.'),
('fato_censo_escola', 'qt_prof_monitores', 'Monitores de atividades complementares.'),
('fato_censo_escola', 'qt_prof_gestao', 'Profissionais de gestão escolar (diretor, vice).'),
('fato_censo_escola', 'qt_prof_assist_social', 'Assistentes sociais.'),
('fato_censo_escola', 'in_agua_potavel', 'Fornece água potável para consumo.'),
('fato_censo_escola', 'in_agua_rede_publica', 'Abastecimento de água pela rede pública.'),
('fato_censo_escola', 'in_agua_poco_artesiano', 'Abastecimento de água por poço artesiano.'),
('fato_censo_escola', 'in_agua_cacimba', 'Abastecimento de água por cacimba, cisterna ou poço.'),
('fato_censo_escola', 'in_agua_fonte_rio', 'Abastecimento de água de fonte, rio, igarapé ou riacho.'),
('fato_censo_escola', 'in_energia_rede_publica', 'Energia elétrica da rede pública.'),
('fato_censo_escola', 'in_energia_gerador_fossil', 'Energia de gerador a combustível fóssil.'),
('fato_censo_escola', 'in_energia_renovavel', 'Energia de fontes renováveis (solar, eólica...).'),
('fato_censo_escola', 'in_esgoto_rede_publica', 'Esgoto na rede pública.'),
('fato_censo_escola', 'in_esgoto_fossa_septica', 'Esgoto em fossa séptica.'),
('fato_censo_escola', 'in_esgoto_fossa_comum', 'Esgoto em fossa rudimentar ou comum.'),
('fato_censo_escola', 'in_lixo_servico_coleta', 'Lixo recolhido por serviço de coleta.'),
('fato_censo_escola', 'in_lixo_queima', 'Lixo queimado.'),
('fato_censo_escola', 'in_lixo_enterra', 'Lixo enterrado.'),
('fato_censo_escola', 'in_cozinha', 'Tem cozinha.'),
('fato_censo_escola', 'in_refeitorio', 'Tem refeitório.'),
('fato_censo_escola', 'in_despensa', 'Tem despensa.'),
('fato_censo_escola', 'in_sala_diretoria', 'Tem sala de diretoria.'),
('fato_censo_escola', 'in_sala_professor', 'Tem sala de professores.'),
('fato_censo_escola', 'in_sala_leitura', 'Tem sala de leitura.'),
('fato_censo_escola', 'in_laboratorio_ciencias', 'Tem laboratório de ciências.'),
('fato_censo_escola', 'in_quadra_esportes_coberta', 'Tem quadra de esportes coberta.'),
('fato_censo_escola', 'in_patio_coberto', 'Tem pátio coberto.'),
('fato_censo_escola', 'in_area_verde', 'Tem área verde.'),
('fato_censo_escola', 'in_banheiro_funcionarios', 'Tem banheiro exclusivo para funcionários.'),
('fato_censo_escola', 'qt_salas_utilizadas', 'Salas de aula utilizadas.'),
('fato_censo_escola', 'qt_salas_utiliza_climatizadas', 'Salas de aula climatizadas.'),
('fato_censo_escola', 'qt_salas_utilizadas_fora', 'Salas de aula utilizadas fora do prédio escolar.'),
('fato_censo_escola', 'in_local_func_predio_escolar', 'Funciona em prédio escolar.'),
('fato_censo_escola', 'in_local_func_galpao', 'Funciona em galpão, rancho, paiol ou barracão.'),
('fato_censo_escola', 'in_predio_compartilhado', 'Prédio compartilhado com outra escola.'),
('fato_censo_escola', 'in_internet_alunos', 'Internet disponível para uso dos alunos.'),
('fato_censo_escola', 'in_internet_aprendizagem', 'Internet usada nos processos de ensino e aprendizagem.'),
('fato_censo_escola', 'in_internet_administrativo', 'Internet usada para fins administrativos.'),
('fato_censo_escola', 'in_banda_larga', 'Tem internet banda larga.'),
('fato_censo_escola', 'qt_desktop_aluno', 'Computadores de mesa para uso dos alunos.'),
('fato_censo_escola', 'qt_comp_portatil_aluno', 'Computadores portáteis para uso dos alunos.'),
('fato_censo_escola', 'qt_tablet_aluno', 'Tablets para uso dos alunos.'),
('fato_censo_escola', 'qt_equip_multimidia', 'Projetores multimídia.'),
('fato_censo_escola', 'in_orgao_conselho_escolar', 'Tem conselho escolar.'),
('fato_censo_escola', 'in_orgao_gremio_estudantil', 'Tem grêmio estudantil.'),
('fato_censo_escola', 'in_educacao_indigena', 'Oferece educação escolar indígena.'),
('fato_censo_escola', 'tp_indigena_lingua', 'Língua de ensino na educação indígena (código do Inep: indígena, portuguesa ou ambas).'),
('fato_censo_escola', 'in_material_ped_indigena', 'Tem material pedagógico para a educação indígena.'),
('fato_censo_escola', 'qt_mat_bas_indigena', 'Matrículas de alunos indígenas na educação básica.'),
('fato_censo_escola', 'qt_transp_publico', 'Alunos que usam transporte escolar público.'),
('fato_censo_escola', 'qt_transp_resp_est', 'Alunos que usam transporte escolar de responsabilidade do Estado.'),
('fato_censo_escola', 'qt_transp_resp_mun', 'Alunos que usam transporte escolar de responsabilidade do município.'),
('fato_censo_escola', 'co_orgao_regional', 'Código do núcleo regional da SEE.'),
('fato_censo_escola', 'regional', 'Núcleo regional da SEE.'),
('fato_censo_escola', 'qt_mat_bas_d', 'Matrículas da educação básica no turno diurno.'),
('fato_censo_escola', 'qt_mat_bas_n', 'Matrículas da educação básica no turno noturno.'),
('fato_censo_escola', 'qt_mat_med_d', 'Matrículas do ensino médio no turno diurno.'),
('fato_censo_escola', 'qt_mat_med_n', 'Matrículas do ensino médio no turno noturno.'),
('fato_censo_escola', 'qt_mat_eja_n', 'Matrículas da EJA no turno noturno.'),
('fato_censo_escola', 'qt_mat_bas_int', 'Matrículas da educação básica em tempo integral.'),
('fato_censo_escola', 'qt_mat_inf_int', 'Matrículas da educação infantil em tempo integral.'),
('fato_censo_escola', 'qt_mat_fund_int', 'Matrículas do ensino fundamental em tempo integral.'),
('fato_censo_escola', 'qt_mat_fund_ai_int', 'Matrículas dos anos iniciais em tempo integral.'),
('fato_censo_escola', 'qt_mat_fund_af_int', 'Matrículas dos anos finais em tempo integral.'),
('fato_censo_escola', 'qt_mat_med_int', 'Matrículas do ensino médio em tempo integral.'),
('fato_censo_escola', 'qt_tur_bas_int', 'Turmas da educação básica em tempo integral.'),
('fato_censo_escola', 'qt_doc_bas_vinculo_concur', 'Docentes concursados ou efetivos.'),
('fato_censo_escola', 'qt_doc_bas_vinculo_contra', 'Docentes com contrato temporário.'),
('fato_censo_escola', 'qt_doc_bas_vinculo_clt', 'Docentes com contrato CLT.'),
('fato_censo_escola', 'qt_doc_bas_vinculo_terceir', 'Docentes com contrato terceirizado.'),
('fato_censo_escola', 'qt_doc_bas_esco_ef', 'Docentes com escolaridade até o ensino fundamental.'),
('fato_censo_escola', 'qt_doc_bas_esco_em', 'Docentes com ensino médio.'),
('fato_censo_escola', 'qt_doc_bas_esco_sup_grad', 'Docentes com curso superior.'),
('fato_censo_escola', 'qt_doc_bas_esco_sup_grad_licen', 'Docentes com licenciatura.'),
('fato_censo_escola', 'qt_doc_bas_esco_sup_pos_espec', 'Docentes com especialização.'),
('fato_censo_escola', 'qt_doc_bas_esco_sup_pos_mestra', 'Docentes com mestrado.'),
('fato_censo_escola', 'qt_doc_bas_esco_sup_pos_douto', 'Docentes com doutorado.'),
('fato_censo_escola', 'qt_doc_bas_apoio_pcd', 'Profissionais de apoio escolar para alunos com deficiência.'),
('fato_censo_escola', 'tp_regulamentacao', 'Código da regulamentação da escola no conselho de educação.'),
('fato_censo_escola', 'regulamentacao', 'Regulamentação no conselho de educação: sim, não ou em tramitação.'),
('fato_censo_escola', 'tp_ocupacao_predio_escolar', 'Código da forma de ocupação do prédio.'),
('fato_censo_escola', 'ocupacao_predio', 'Forma de ocupação do prédio: próprio, alugado ou cedido.'),
-- fato_populacao_idade_escolar
('fato_populacao_idade_escolar', 'ano_censo', 'Ano do Censo Demográfico (2010 ou 2022).'),
('fato_populacao_idade_escolar', 'faixa', 'Faixa de idade (ex.: 0 a 3 anos).'),
('fato_populacao_idade_escolar', 'idade_min', 'Idade inicial da faixa.'),
('fato_populacao_idade_escolar', 'idade_max', 'Idade final da faixa.'),
('fato_populacao_idade_escolar', 'etapa_ref', 'Etapa de ensino de referência para a faixa de idade (Creche, Pré-escola...).'),
-- fato_escola_conectividade
('fato_escola_conectividade', 'nome', 'Nome da escola.'),
('fato_escola_conectividade', 'inec_nivel', 'Nível do Indicador de Escola Conectada (INEC), de 0 a 5; 4 e 5 = conectada adequadamente.'),
('fato_escola_conectividade', 'conectada_adequada', 'A escola tem conectividade adequada para uso pedagógico (critério do MEC).'),
('fato_escola_conectividade', 'energia_situacao', 'Situação da energia elétrica na escola.'),
('fato_escola_conectividade', 'internet_situacao', 'Situação da internet (velocidade adequada ou não).'),
('fato_escola_conectividade', 'wifi_situacao', 'Situação da rede Wi-Fi.'),
('fato_escola_conectividade', 'diligencia_velocidade', 'A velocidade declarada pela escola diverge da medida pelo medidor (diligência).'),
('fato_escola_conectividade', 'tipo_tecnologia', 'Tecnologia da internet: Terrestre, Satélite ou Sem informação.'),
('fato_escola_conectividade', 'total_equipamentos', 'Computadores de mesa, tablets e portáteis da escola (Censo 2025).'),
('fato_escola_conectividade', 'politica_federal', 'Política federal que atende a escola (ex.: Aprender Conectado).'),
('fato_escola_conectividade', 'servico_federal', 'Serviço contratado pela política federal.'),
('fato_escola_conectividade', 'status_federal', 'Andamento da política federal na escola.'),
('fato_escola_conectividade', 'previsao_federal', 'Previsão de entrega da política federal.'),
('fato_escola_conectividade', 'entrega_federal', 'Data de entrega da política federal.'),
('fato_escola_conectividade', 'fim_servico_federal', 'Fim do serviço contratado pela política federal.'),
('fato_escola_conectividade', 'politica_estadual', 'Política estadual de conectividade que atende a escola (Lei 14.172/2021).'),
('fato_escola_conectividade', 'servico_estadual', 'Serviço contratado pela política estadual.'),
('fato_escola_conectividade', 'status_estadual', 'Andamento da política estadual na escola.'),
('fato_escola_conectividade', 'piec_ciclo', 'Ciclo do PIEC (Política de Inovação Educação Conectada) na escola.'),
('fato_escola_conectividade', 'piec_pagamento', 'Situação do pagamento do PIEC.'),
('fato_escola_conectividade', 'piec_alocou_conectividade', 'A escola alocou recurso do PIEC em conectividade.'),
-- fato_conectividade_municipio
('fato_conectividade_municipio', 'servico', 'Serviço: banda larga fixa ou telefonia móvel.'),
('fato_conectividade_municipio', 'nivel', 'Nível geográfico: UF ou Municipio.'),
('fato_conectividade_municipio', 'densidade', 'Acessos por 100 habitantes.'),
('fato_conectividade_municipio', 'valor_suspeito', 'Mês com valor claramente errado na série da Anatel (excluir das médias).'),
-- fato_inep_indicador
('fato_inep_indicador', 'indicador', 'Indicador do Inep: rendimento, distorcao, alunos_turma, horas_aula, formacao_docente, complexidade_gestao, esforco_docente, regularidade_docente, docentes_superior, remuneracao_docente, nao_resposta. Sempre filtre indicador + medida + etapa + nivel + rede + localizacao.'),
('fato_inep_indicador', 'medida', 'Medida dentro do indicador (taxa_aprovacao, taxa_reprovacao, taxa_abandono, taxa_distorcao_idade_serie, media_alunos_turma, afd_grupo_1 a 5...).'),
('fato_inep_indicador', 'valor', 'Valor do indicador (taxas em %).'),
('fato_inep_indicador', 'rotulo_origem', 'Rótulo da coluna no arquivo do Inep (rastreabilidade).'),
-- fato_ideb
('fato_ideb', 'ideb', 'Índice de Desenvolvimento da Educação Básica (0 a 10).'),
('fato_ideb', 'meta', 'Meta do Ideb (até 2021).'),
('fato_ideb', 'nota_saeb_padronizada', 'Nota média padronizada do Saeb (N), de 0 a 10.'),
('fato_ideb', 'nota_matematica', 'Proficiência média em matemática no Saeb (por escola, quando nivel = escola).'),
('fato_ideb', 'nota_portugues', 'Proficiência média em língua portuguesa no Saeb (por escola, quando nivel = escola).'),
('fato_ideb', 'indicador_rendimento', 'Indicador de rendimento (P), de 0 a 1, a partir das taxas de aprovação.'),
('fato_ideb', 'taxa_aprovacao', 'Taxa de aprovação da etapa (%).'),
-- fato_saeb
('fato_saeb', 'area', 'Recorte geográfico do estado: Total, Capital ou Interior (só nas linhas do estado).'),
('fato_saeb', 'serie_cod', 'Código da série (2, 5, 9, 12, 13, 14).'),
('fato_saeb', 'serie', 'Série avaliada (2º ano EF, 5º ano EF, 9º ano EF, ensino médio).'),
('fato_saeb', 'disciplina', 'Disciplina: língua portuguesa ou matemática.'),
('fato_saeb', 'medida', 'Medida: media (proficiência média) ou nivel_N (% de alunos no nível N da escala).'),
('fato_saeb', 'nivel_escala', 'Nível da escala de proficiência, quando a medida é nivel_N.'),
('fato_saeb', 'valor', 'Proficiência média ou % de alunos no nível.'),
-- fato_inse_escola
('fato_inse_escola', 'metodologia', 'Metodologia do INSE da edição (mudou em 2019).'),
('fato_inse_escola', 'no_escola', 'Nome da escola.'),
('fato_inse_escola', 'qtd_alunos_inse', 'Alunos com questionário válido para o cálculo.'),
('fato_inse_escola', 'inse_valor', 'Valor do INSE médio da escola.'),
('fato_inse_escola', 'inse_classificacao', 'Grupo do INSE (I a VI ou nível 1 a 8, conforme a metodologia).'),
('fato_inse_escola', 'pc_nivel_1', '% de alunos no nível 1 do INSE.'),
('fato_inse_escola', 'pc_nivel_2', '% de alunos no nível 2 do INSE.'),
('fato_inse_escola', 'pc_nivel_3', '% de alunos no nível 3 do INSE.'),
('fato_inse_escola', 'pc_nivel_4', '% de alunos no nível 4 do INSE.'),
('fato_inse_escola', 'pc_nivel_5', '% de alunos no nível 5 do INSE.'),
('fato_inse_escola', 'pc_nivel_6', '% de alunos no nível 6 do INSE.'),
('fato_inse_escola', 'pc_nivel_7', '% de alunos no nível 7 do INSE.'),
('fato_inse_escola', 'pc_nivel_8', '% de alunos no nível 8 do INSE.'),
-- fato_alfabetizacao
('fato_alfabetizacao', 'nome', 'Nome do município ou do estado.'),
('fato_alfabetizacao', 'id_rede', 'Código da rede no arquivo do Inep.'),
('fato_alfabetizacao', 'pct_alfabetizados', '% de alunos alfabetizados (743 pontos ou mais na escala Saeb).'),
('fato_alfabetizacao', 'proficiencia_lp', 'Proficiência média em língua portuguesa (avaliação estadual equalizada com o Saeb).'),
('fato_alfabetizacao', 'pct_nivel_0', '% de alunos abaixo do nível 1.'),
('fato_alfabetizacao', 'pct_nivel_1', '% de alunos no nível 1.'),
('fato_alfabetizacao', 'pct_nivel_2', '% de alunos no nível 2.'),
('fato_alfabetizacao', 'pct_nivel_3', '% de alunos no nível 3.'),
('fato_alfabetizacao', 'pct_nivel_4', '% de alunos no nível 4.'),
('fato_alfabetizacao', 'pct_nivel_5', '% de alunos no nível 5.'),
('fato_alfabetizacao', 'pct_nivel_6', '% de alunos no nível 6.'),
('fato_alfabetizacao', 'pct_nivel_7', '% de alunos no nível 7.'),
('fato_alfabetizacao', 'pct_nivel_8', '% de alunos no nível 8.'),
('fato_alfabetizacao', 'meta_ano', 'Meta de % de alfabetizados para o ano.'),
('fato_alfabetizacao', 'meta_2030', 'Meta de % de alfabetizados para 2030.'),
('fato_alfabetizacao', 'nivel_alfabetizacao_municipio', 'Faixa de alfabetização em que o município foi classificado.'),
('fato_alfabetizacao', 'pct_avaliados', '% de alunos avaliados.'),
-- fato_pnd
('fato_pnd', 'co_area', 'Código da área (licenciatura) da prova.'),
('fato_pnd', 'area', 'Área (licenciatura) da prova.'),
('fato_pnd', 'tp_inscricao', 'Código do tipo de inscrição.'),
('fato_pnd', 'tipo_inscricao', 'Tipo de inscrição: Concluinte Enade, Demais participantes ou Concluinte Enade em outra área.'),
('fato_pnd', 'inscritos', 'Inscritos.'),
('fato_pnd', 'presentes_validos', 'Presentes com prova válida.'),
('fato_pnd', 'ausentes', 'Ausentes.'),
('fato_pnd', 'eliminados_ou_desconsiderados', 'Eliminados ou com prova desconsiderada.'),
('fato_pnd', 'soma_proficiencia', 'Soma das proficiências (para médias ponderadas entre recortes).'),
('fato_pnd', 'soma_nt_obj', 'Soma das notas da parte objetiva.'),
('fato_pnd', 'soma_nt_dis', 'Soma das notas da parte discursiva.'),
('fato_pnd', 'soma_nt_ger', 'Soma das notas gerais.'),
('fato_pnd', 'proficiencia_media', 'Proficiência média.'),
('fato_pnd', 'nt_obj_media', 'Nota média da parte objetiva.'),
('fato_pnd', 'nt_dis_media', 'Nota média da parte discursiva.'),
('fato_pnd', 'nt_ger_media', 'Nota geral média.'),
-- fato_siope_indicador
('fato_siope_indicador', 'tipo_periodo', 'Tipo de período do SIOPE (bimestral ou anual).'),
('fato_siope_indicador', 'co_indicador', 'Código do indicador no SIOPE (1.1 = % aplicado em MDE, mínimo 25%).'),
('fato_siope_indicador', 'indicador', 'Nome do indicador no SIOPE.'),
('fato_siope_indicador', 'valor', 'Valor do indicador (percentual ou R$, conforme o indicador).'),
-- fato_siconfi_despesa_educacao
('fato_siconfi_despesa_educacao', 'exercicio', 'Exercício (ano) do relatório.'),
('fato_siconfi_despesa_educacao', 'periodo', 'Bimestre do RREO (1 a 6; o 6º é o acumulado do ano).'),
('fato_siconfi_despesa_educacao', 'ente', 'Ente (Estado do Acre ou município).'),
('fato_siconfi_despesa_educacao', 'grupo', 'Agrupamento da linha no relatório.'),
('fato_siconfi_despesa_educacao', 'dotacao_inicial', 'Dotação inicial (R$).'),
('fato_siconfi_despesa_educacao', 'dotacao_atualizada', 'Dotação atualizada (R$).'),
('fato_siconfi_despesa_educacao', 'despesa_empenhada', 'Despesa empenhada até o bimestre (R$).'),
('fato_siconfi_despesa_educacao', 'despesa_liquidada', 'Despesa liquidada até o bimestre (R$).'),
('fato_siconfi_despesa_educacao', 'rp_nao_processados', 'Restos a pagar não processados (R$).'),
-- fato_tesouro_transferencia
('fato_tesouro_transferencia', 'item_transferencia', 'Item da transferência (ex.: FPM, FPE, Fundeb).'),
('fato_tesouro_transferencia', 'transferencia', 'Transferência constitucional.'),
('fato_tesouro_transferencia', 'decendio_1', 'Valor repassado no 1º decêndio do mês (R$).'),
('fato_tesouro_transferencia', 'decendio_2', 'Valor repassado no 2º decêndio do mês (R$).'),
('fato_tesouro_transferencia', 'decendio_3', 'Valor repassado no 3º decêndio do mês (R$).'),
('fato_tesouro_transferencia', 'valor_mes', 'Total repassado no mês (R$).'),
-- fato_transferencia_educacao
('fato_transferencia_educacao', 'acao', 'Código da ação orçamentária.'),
('fato_transferencia_educacao', 'nome_acao', 'Nome da ação orçamentária.'),
('fato_transferencia_educacao', 'orgao', 'Órgão concedente (MEC/FNDE).'),
('fato_transferencia_educacao', 'favorecido_codigo', 'CNPJ do favorecido (ente, escola ou unidade executora).'),
('fato_transferencia_educacao', 'favorecido_nome', 'Nome do favorecido (no PDDE, a unidade executora da escola).'),
('fato_transferencia_educacao', 'valor', 'Valor transferido no mês (R$).'),
-- fato_despesa_estado_educacao
('fato_despesa_estado_educacao', 'orgao', 'Órgão como publicado no Portal da Transparência do Acre.'),
('fato_despesa_estado_educacao', 'orgao_padronizado', 'Órgão com o nome padronizado (SEE, Fundeb, IEPTEC...).'),
('fato_despesa_estado_educacao', 'numero_empenho', 'Número da nota de empenho.'),
('fato_despesa_estado_educacao', 'data_empenho', 'Data do empenho.'),
('fato_despesa_estado_educacao', 'credor', 'Nome do credor.'),
('fato_despesa_estado_educacao', 'credor_documento', 'CNPJ ou CPF do credor como publicado (CPF mascarado pelo Portal).'),
('fato_despesa_estado_educacao', 'tipo_credor', 'Tipo do credor (pessoa física ou jurídica).'),
('fato_despesa_estado_educacao', 'classe_credor', 'Classe do credor no Portal.'),
('fato_despesa_estado_educacao', 'elemento_codigo', 'Código do elemento de despesa.'),
('fato_despesa_estado_educacao', 'elemento', 'Elemento de despesa (material de consumo, locação, obras...).'),
('fato_despesa_estado_educacao', 'fonte', 'Fonte de recurso.'),
('fato_despesa_estado_educacao', 'subfuncao_codigo', 'Código da subfunção.'),
('fato_despesa_estado_educacao', 'historico', 'Histórico do empenho (texto livre; cita contrato, processo e objeto).'),
('fato_despesa_estado_educacao', 'valor_empenhado', 'Valor empenhado (R$).'),
('fato_despesa_estado_educacao', 'valor_liquidado', 'Valor liquidado (R$).'),
('fato_despesa_estado_educacao', 'valor_pago', 'Valor pago (R$).'),
-- fato_cgu_emenda
('fato_cgu_emenda', 'codigo_emenda', 'Código da emenda.'),
('fato_cgu_emenda', 'tipo_emenda', 'Tipo (individual, de bancada, de comissão, de relator).'),
('fato_cgu_emenda', 'autor', 'Autor da emenda.'),
('fato_cgu_emenda', 'numero_emenda', 'Número da emenda.'),
('fato_cgu_emenda', 'localidade_gasto', 'Localidade do gasto declarada.'),
('fato_cgu_emenda', 'abrangencia', 'Abrangência: municipal, estadual ou nacional.'),
('fato_cgu_emenda', 'valor_empenhado', 'Valor empenhado (R$).'),
('fato_cgu_emenda', 'valor_liquidado', 'Valor liquidado (R$).'),
('fato_cgu_emenda', 'valor_pago', 'Valor pago (R$).'),
('fato_cgu_emenda', 'valor_resto_inscrito', 'Restos a pagar inscritos (R$).'),
('fato_cgu_emenda', 'valor_resto_cancelado', 'Restos a pagar cancelados (R$).'),
('fato_cgu_emenda', 'valor_resto_pago', 'Restos a pagar pagos (R$).'),
-- fato_cgu_convenio
('fato_cgu_convenio', 'id', 'Identificador do convênio na CGU.'),
('fato_cgu_convenio', 'numero', 'Número do convênio.'),
('fato_cgu_convenio', 'tipo_instrumento', 'Tipo de instrumento (convênio, contrato de repasse, termo de compromisso).'),
('fato_cgu_convenio', 'data_inicio_vigencia', 'Início da vigência.'),
('fato_cgu_convenio', 'data_final_vigencia', 'Fim da vigência.'),
('fato_cgu_convenio', 'ano_inicio_vigencia', 'Ano de início da vigência.'),
('fato_cgu_convenio', 'data_ultima_liberacao', 'Data da última liberação de recursos.'),
('fato_cgu_convenio', 'data_conclusao', 'Data de conclusão.'),
('fato_cgu_convenio', 'convenente_nome', 'Convenente (quem recebe).'),
('fato_cgu_convenio', 'convenente_cnpj', 'CNPJ do convenente.'),
('fato_cgu_convenio', 'convenente_tipo', 'Tipo do convenente.'),
('fato_cgu_convenio', 'orgao_sigla', 'Sigla do órgão concedente.'),
('fato_cgu_convenio', 'orgao_nome', 'Órgão concedente (MEC, FNDE).'),
('fato_cgu_convenio', 'unidade_gestora', 'Unidade gestora concedente.'),
('fato_cgu_convenio', 'numero_processo', 'Número do processo.'),
('fato_cgu_convenio', 'valor', 'Valor total do convênio (R$).'),
('fato_cgu_convenio', 'valor_liberado', 'Valor já liberado (R$).'),
('fato_cgu_convenio', 'valor_contrapartida', 'Contrapartida do convenente (R$).'),
-- fato_transferegov
('fato_transferegov', 'plano_id', 'Identificador do plano de ação (ESP- transferência especial, FAF- fundo a fundo).'),
('fato_transferegov', 'modalidade', 'Transferência especial ou Fundo a fundo.'),
('fato_transferegov', 'codigo_plano', 'Código do plano de ação no Transferegov.'),
('fato_transferegov', 'ente_recebedor', 'Ente que recebe (Estado do Acre, município ou fundo).'),
('fato_transferegov', 'ente_cnpj', 'CNPJ do ente recebedor.'),
('fato_transferegov', 'cod_ibge', 'Código IBGE do município recebedor (vazio quando o recebedor é o Estado).'),
('fato_transferegov', 'area_politica_publica', 'Área de política pública do plano (ex.: 12-Educação / 368-Educação Básica), nas transferências especiais.'),
('fato_transferegov', 'educacao', 'O plano é de educação (área 12 nas especiais; programa ou órgão de educação no fundo a fundo).'),
('fato_transferegov', 'parlamentar', 'Parlamentar autor da emenda (transferências especiais).'),
('fato_transferegov', 'emenda', 'Número da emenda parlamentar.'),
('fato_transferegov', 'orgao_repassador', 'Sigla do órgão federal repassador (fundo a fundo).'),
('fato_transferegov', 'programa', 'Programa federal (fundo a fundo).'),
('fato_transferegov', 'objeto', 'Objeto do plano (executores das especiais de educação ou objetivos do fundo a fundo).'),
('fato_transferegov', 'executor', 'Quem executa o plano (só nos planos de educação das transferências especiais).'),
('fato_transferegov', 'categoria_despesa', 'Categoria da despesa: custeio, investimento ou ambos.'),
('fato_transferegov', 'valor_custeio', 'Valor de custeio pactuado (R$).'),
('fato_transferegov', 'valor_investimento', 'Valor de investimento pactuado (R$).'),
('fato_transferegov', 'valor_total', 'Valor total pactuado (R$); não é o valor pago.'),
('fato_transferegov', 'vigencia_inicio', 'Início da vigência (fundo a fundo).'),
('fato_transferegov', 'vigencia_fim', 'Fim da vigência (fundo a fundo).'),
-- fato_obra_educacao
('fato_obra_educacao', 'id_unico', 'Identificador único do projeto de investimento no ObrasGov.'),
('fato_obra_educacao', 'nome', 'Nome da obra.'),
('fato_obra_educacao', 'descricao', 'Descrição da obra.'),
('fato_obra_educacao', 'situacao', 'Situação: Cadastrada, Em execução, Concluída, Inacabada, Paralisada, Cancelada.'),
('fato_obra_educacao', 'especie', 'Espécie da intervenção: construção, reforma, ampliação...'),
('fato_obra_educacao', 'natureza', 'Natureza da intervenção.'),
('fato_obra_educacao', 'tipo', 'Tipo do eixo (Educação...).'),
('fato_obra_educacao', 'subtipo', 'Subtipo (creche, escola, quadra...).'),
('fato_obra_educacao', 'executor', 'Órgão executor.'),
('fato_obra_educacao', 'repassador', 'Órgão repassador (MEC, FNDE...).'),
('fato_obra_educacao', 'cod_ibge', 'Município da obra (inferido do executor ou do texto; vazio quando não identificado).'),
('fato_obra_educacao', 'data_inicial_prevista', 'Início previsto.'),
('fato_obra_educacao', 'data_final_prevista', 'Término previsto.'),
('fato_obra_educacao', 'data_inicial_efetiva', 'Início efetivo.'),
('fato_obra_educacao', 'data_final_efetiva', 'Término efetivo.'),
('fato_obra_educacao', 'data_situacao', 'Data da situação (só nas obras da API antiga).'),
('fato_obra_educacao', 'data_cadastro', 'Data de cadastro no ObrasGov.'),
('fato_obra_educacao', 'valor_previsto', 'Investimento previsto (R$).'),
('fato_obra_educacao', 'removida_da_fonte', 'A obra saiu do ObrasGov (fica na tabela com a última versão guardada).'),
('fato_obra_educacao', 'removida_em', 'Data em que a obra saiu do ObrasGov.'),
-- fato_compra_educacao
('fato_compra_educacao', 'numero_controle_pncp', 'Número de controle da contratação no PNCP.'),
('fato_compra_educacao', 'criterio', 'Por que entrou: unidade (órgão de educação) ou objeto (compra de educação de outro órgão).'),
('fato_compra_educacao', 'ano_compra', 'Ano da contratação.'),
('fato_compra_educacao', 'modalidade', 'Modalidade (pregão eletrônico, dispensa, inexigibilidade...).'),
('fato_compra_educacao', 'situacao', 'Situação da contratação no PNCP.'),
('fato_compra_educacao', 'registro_de_precos', 'É registro de preços (valor é teto, não gasto).'),
('fato_compra_educacao', 'valor_estimado', 'Valor total estimado (R$).'),
('fato_compra_educacao', 'valor_homologado', 'Valor total homologado (R$).'),
-- fato_contrato_educacao
('fato_contrato_educacao', 'numero_controle_pncp', 'Número de controle do contrato no PNCP.'),
('fato_contrato_educacao', 'numero_controle_pncp_compra', 'Contratação de origem no PNCP (liga com fato_compra_educacao).'),
('fato_contrato_educacao', 'numero_controle_pncp_ata', 'Ata de registro de preços de origem, quando houver.'),
('fato_contrato_educacao', 'unidade_codigo', 'Código da unidade administrativa no PNCP (14 = SEE no CNPJ do Estado do Acre).'),
('fato_contrato_educacao', 'ano_contrato', 'Ano do contrato.'),
('fato_contrato_educacao', 'numero_contrato', 'Número do contrato como publicado.'),
('fato_contrato_educacao', 'contrato_numero_ano', 'Número/ano do contrato (69/2026).'),
('fato_contrato_educacao', 'processo', 'Processo (SEI) do contrato.'),
('fato_contrato_educacao', 'tipo_contrato', 'Tipo: contrato (termo inicial), empenho, carta-contrato...'),
('fato_contrato_educacao', 'categoria', 'Categoria do processo: compras, serviços, obras...'),
('fato_contrato_educacao', 'fornecedor_documento', 'CNPJ do fornecedor; CPF mascarado (***.456.789-**) quando pessoa física.'),
('fato_contrato_educacao', 'fornecedor_nome', 'Nome ou razão social do fornecedor.'),
('fato_contrato_educacao', 'fornecedor_tipo', 'Pessoa jurídica, pessoa física ou estrangeira.'),
('fato_contrato_educacao', 'valor_inicial', 'Valor inicial do contrato (R$).'),
('fato_contrato_educacao', 'valor_global', 'Valor global do contrato (R$).'),
('fato_contrato_educacao', 'valor_acumulado', 'Valor acumulado com aditivos (R$).'),
('fato_contrato_educacao', 'data_assinatura', 'Data de assinatura.'),
('fato_contrato_educacao', 'vigencia_inicio', 'Início da vigência.'),
('fato_contrato_educacao', 'vigencia_fim', 'Fim da vigência.'),
('fato_contrato_educacao', 'situacao', 'Vigente, Encerrado ou A iniciar, pela vigência na data da carga.'),
('fato_contrato_educacao', 'numero_retificacao', 'Quantas vezes a publicação foi retificada.'),
-- fato_ibge_contexto
('fato_ibge_contexto', 'fonte_populacao', 'De onde vem a população: estimativa ou censo. Nesta tabela o estado tem cod_ibge = 12.'),
('fato_ibge_contexto', 'pib_mil_reais', 'PIB a preços correntes (R$ mil).'),
('fato_ibge_contexto', 'pib_per_capita', 'PIB per capita (R$).'),
-- fato_beneficio_social
('fato_beneficio_social', 'politica', 'Série contínua dos programas de renda (Bolsa Família -> Auxílio Brasil -> Novo Bolsa Família); use esta coluna para séries longas.'),
('fato_beneficio_social', 'valor', 'Valor pago no mês (R$).'),
('fato_beneficio_social', 'beneficiarios', 'Quantidade de beneficiários no mês (não somar entre meses).'),
-- fato_nascido_vivo
('fato_nascido_vivo', 'situacao', 'Situação do dado no SINASC (definitivo ou preliminar).'),
('fato_nascido_vivo', 'nascidos_vivos', 'Nascidos vivos de mães residentes no município.'),
('fato_nascido_vivo', 'maes_10_14', 'Nascidos de mães de 10 a 14 anos.'),
('fato_nascido_vivo', 'maes_15_19', 'Nascidos de mães de 15 a 19 anos.'),
('fato_nascido_vivo', 'pct_maes_adolescentes', '% de nascidos de mães de 10 a 19 anos.'),
('fato_nascido_vivo', 'maes_adolescentes_ate_7_anos_estudo', 'Nascidos de mães adolescentes com até 7 anos de estudo.'),
('fato_nascido_vivo', 'prenatal_7_ou_mais', 'Nascidos com 7 ou mais consultas de pré-natal.'),
('fato_nascido_vivo', 'prenatal_nenhuma', 'Nascidos sem nenhuma consulta de pré-natal.'),
('fato_nascido_vivo', 'pct_prenatal_7_ou_mais', '% de nascidos com 7 ou mais consultas de pré-natal.'),
('fato_nascido_vivo', 'baixo_peso', 'Nascidos com menos de 2,5 kg.'),
('fato_nascido_vivo', 'prematuros', 'Nascidos com menos de 37 semanas de gestação.'),
-- fato_foco_queimada / fato_escola_queimada
('fato_foco_queimada', 'foco_id', 'Identificador do foco no INPE.'),
('fato_foco_queimada', 'data_hora', 'Data e hora da detecção (UTC).'),
('fato_foco_queimada', 'bioma', 'Bioma.'),
('fato_foco_queimada', 'numero_dias_sem_chuva', 'Dias sem chuva no local.'),
('fato_foco_queimada', 'risco_fogo', 'Risco de fogo (0 a 1).'),
('fato_foco_queimada', 'frp', 'Potência radiativa do fogo (MW).'),
('fato_escola_queimada', 'focos_10km', 'Focos de queimada a até 10 km da escola no ano.'),
-- fato_noticia_see / ponte_noticia_municipio
('fato_noticia_see', 'link', 'Endereço da notícia (chave).'),
('fato_noticia_see', 'portal', 'Portal: Secretaria de Educação ou Agência de Notícias do Acre.'),
('fato_noticia_see', 'data', 'Data de publicação.'),
('fato_noticia_see', 'publicado_em', 'Data e hora de publicação.'),
('fato_noticia_see', 'modificado_em', 'Data e hora da última edição.'),
('fato_noticia_see', 'titulo', 'Título.'),
('fato_noticia_see', 'categorias', 'Categorias da notícia no portal.'),
('fato_noticia_see', 'tags', 'Tags da notícia (só a Agência de Notícias publica).'),
('fato_noticia_see', 'resumo', 'Resumo.'),
('fato_noticia_see', 'texto', 'Texto completo, sem HTML.'),
('fato_noticia_see', 'palavras', 'Número de palavras do texto.'),
('ponte_noticia_municipio', 'link', 'Notícia (liga com fato_noticia_see).');

-- ------------------------------------------------------------------ aplica as descricoes no banco
DO $$
DECLARE
    r record;
BEGIN
    FOR r IN
        SELECT c.relname AS tabela, t.*
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        JOIN catalogo.tabela t ON t.tabela = c.relname
        WHERE n.nspname = 'analitico' AND c.relkind = 'r'
    LOOP
        EXECUTE format('COMMENT ON TABLE analitico.%I IS %L', r.tabela,
                       r.descricao || ' Grão: ' || r.grao || '. Área do painel: ' || r.area_painel
                       || '. Ciclo: ' || r.ciclo || '. Fonte: ' || r.fontes || '. Atualização: '
                       || r.frequencia || '.' || coalesce(' Ligações: ' || r.chaves || '.', ''));
    END LOOP;
    FOR r IN
        SELECT c.relname AS tabela, a.attname AS coluna, coalesce(k.descricao, p.descricao) AS descricao
        FROM pg_attribute a
        JOIN pg_class c ON c.oid = a.attrelid
        JOIN pg_namespace n ON n.oid = c.relnamespace
        LEFT JOIN catalogo.coluna k ON k.tabela = c.relname AND k.coluna = a.attname
        LEFT JOIN catalogo.coluna_padrao p ON p.coluna = a.attname
        WHERE n.nspname = 'analitico' AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped
          AND coalesce(k.descricao, p.descricao) IS NOT NULL
    LOOP
        EXECUTE format('COMMENT ON COLUMN analitico.%I.%I IS %L', r.tabela, r.coluna, r.descricao);
    END LOOP;
END $$;

-- ------------------------------------------------------------------ situacao na data da carga
DROP TABLE IF EXISTS catalogo.situacao CASCADE;
CREATE TABLE catalogo.situacao AS
SELECT c.relname AS tabela,
       (xpath('/row/n/text()', query_to_xml(format('SELECT count(*) AS n FROM analitico.%I', c.relname),
                                            false, true, '')))[1]::text::bigint AS linhas,
       CASE WHEN EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attname = 'data_coleta')
            THEN (xpath('/row/m/text()', query_to_xml(format('SELECT max(data_coleta)::timestamp(0) AS m FROM analitico.%I', c.relname),
                                                      false, true, '')))[1]::text::timestamp
       END AS ultima_coleta,
       (SELECT count(*) FROM pg_attribute a WHERE a.attrelid = c.oid AND a.attnum > 0 AND NOT a.attisdropped) AS colunas,
       now()::timestamp(0) AS verificado_em
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'analitico' AND c.relkind = 'r';
ALTER TABLE catalogo.situacao ADD PRIMARY KEY (tabela);

-- ------------------------------------------------------------------ views de consulta
CREATE VIEW catalogo.v_tabelas AS
SELECT t.tabela, t.tipo, t.area_painel, t.ciclo, t.descricao, t.grao, t.fontes, t.raw, t.frequencia,
       t.periodo, t.chaves, s.linhas, s.colunas, s.ultima_coleta, s.verificado_em,
       (s.tabela IS NOT NULL) AS existe_no_banco
FROM catalogo.tabela t
LEFT JOIN catalogo.situacao s USING (tabela);
COMMENT ON VIEW catalogo.v_tabelas IS 'Catálogo das tabelas do analitico: descrição, grão, área do painel, ciclo, fonte, frequência, linhas e última coleta.';

CREATE VIEW catalogo.v_colunas AS
SELECT c.relname AS tabela, a.attnum AS ordem, a.attname AS coluna,
       format_type(a.atttypid, a.atttypmod) AS tipo,
       col_description(c.oid, a.attnum) AS descricao,
       CASE WHEN k.coluna IS NOT NULL THEN 'específica' WHEN p.coluna IS NOT NULL THEN 'padrão' END AS origem_descricao,
       (a.attgenerated = 's') AS calculada_pelo_banco,
       t.area_painel, t.ciclo
FROM pg_attribute a
JOIN pg_class c ON c.oid = a.attrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
LEFT JOIN catalogo.coluna k ON k.tabela = c.relname AND k.coluna = a.attname
LEFT JOIN catalogo.coluna_padrao p ON p.coluna = a.attname
LEFT JOIN catalogo.tabela t ON t.tabela = c.relname
WHERE n.nspname = 'analitico' AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped;
COMMENT ON VIEW catalogo.v_colunas IS 'Dicionário de colunas do analitico: tipo real, descrição, se é calculada pelo banco, área e ciclo da tabela.';

COMMENT ON TABLE catalogo.tabela IS 'Descrição de cada tabela do analitico (fonte única do dicionário; editar em sql/analitico/995_dicionario.sql).';
COMMENT ON TABLE catalogo.coluna IS 'Descrição das colunas de cada tabela do analitico (vale sobre catalogo.coluna_padrao).';
COMMENT ON TABLE catalogo.coluna_padrao IS 'Descrição das colunas com o mesmo nome e sentido em várias tabelas (ano, cod_ibge, co_entidade...).';
COMMENT ON TABLE catalogo.situacao IS 'Linhas, colunas e última coleta de cada tabela do analitico, na data da carga.';

-- ------------------------------------------------------------------ leitura (Power BI)
DO $$
DECLARE
    papel text;
BEGIN
    FOREACH papel IN ARRAY ARRAY['leitura_bi'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = papel) THEN
            EXECUTE format('GRANT USAGE ON SCHEMA catalogo TO %I', papel);
            EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA catalogo TO %I', papel);
        END IF;
    END LOOP;
END $$;

-- ------------------------------------------------------------------ cobertura: nada sem descricao
SELECT staging.exige(count(*) = 0, 'tabela do analitico sem descricao em catalogo.tabela: ' || string_agg(tabela, ', '))
FROM catalogo.situacao s WHERE NOT EXISTS (SELECT 1 FROM catalogo.tabela t WHERE t.tabela = s.tabela);
SELECT staging.exige(count(*) = 0, 'coluna do analitico sem descricao em catalogo.coluna: '
                     || string_agg(tabela || '.' || coluna, ', '))
FROM catalogo.v_colunas WHERE descricao IS NULL;
