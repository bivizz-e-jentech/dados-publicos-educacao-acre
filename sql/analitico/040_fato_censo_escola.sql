-- Censo Escolar (Inep): uma linha por escola do Acre por ano, 2010 em diante.
-- fontes: raw.inep_censo_escola
-- gera: analitico.fato_censo_escola
-- (pulado quando a fonte nao mudou desde a ultima execucao boa: ver orquestracao/executar.py)
-- Origem: raw.inep_censo_escola (coletores/inep.py). A linha completa do Inep
-- (370-880 colunas, conforme o ano) fica em raw.inep_censo_escola.dados (JSONB).
-- Campos que nao existem num ano ficam NULL (ex.: transporte escolar so a partir de 2023,
-- Libras 2023+, braille 2024+). Quantidades 88888+ ("nao informado" no Inep) viram NULL.
-- A tabela e recriada a cada execucao (o conjunto de colunas pode crescer).
DROP TABLE IF EXISTS analitico.fato_censo_escola;

CREATE TABLE analitico.fato_censo_escola AS
SELECT e.ano,
       e.co_entidade,
       e.no_entidade,
       e.co_municipio::int AS cod_ibge,
       e.dados->>'NO_MUNICIPIO' AS municipio,
       CASE e.dados->>'TP_DEPENDENCIA' WHEN '1' THEN 'Federal' WHEN '2' THEN 'Estadual'
            WHEN '3' THEN 'Municipal' WHEN '4' THEN 'Privada' END AS dependencia,
       CASE e.dados->>'TP_LOCALIZACAO' WHEN '1' THEN 'Urbana' WHEN '2' THEN 'Rural' END AS localizacao,
       staging.censo_qt(e.dados, 'TP_LOCALIZACAO_DIFERENCIADA') AS tp_localizacao_diferenciada,
       CASE e.dados->>'TP_SITUACAO_FUNCIONAMENTO' WHEN '1' THEN 'Em atividade'
            WHEN '2' THEN 'Paralisada' WHEN '3' THEN 'Extinta no ano'
            WHEN '4' THEN 'Extinta em anos anteriores' END AS situacao_funcionamento,
       -- Matriculas, docentes e turmas
       staging.censo_qt(e.dados, 'QT_MAT_BAS') AS qt_mat_bas,
       staging.censo_qt(e.dados, 'QT_MAT_INF') AS qt_mat_inf,
       staging.censo_qt(e.dados, 'QT_MAT_FUND') AS qt_mat_fund,
       staging.censo_qt(e.dados, 'QT_MAT_FUND_AI') AS qt_mat_fund_ai,
       staging.censo_qt(e.dados, 'QT_MAT_FUND_AF') AS qt_mat_fund_af,
       staging.censo_qt(e.dados, 'QT_MAT_MED') AS qt_mat_med,
       staging.censo_qt(e.dados, 'QT_MAT_PROF') AS qt_mat_prof,
       staging.censo_qt(e.dados, 'QT_MAT_EJA') AS qt_mat_eja,
       staging.censo_qt(e.dados, 'QT_MAT_ESP') AS qt_mat_esp,
       staging.censo_qt(e.dados, 'QT_DOC_BAS') AS qt_doc_bas,
       staging.censo_qt(e.dados, 'QT_TUR_BAS') AS qt_tur_bas,
       -- Infraestrutura basica (colunas da primeira versao, mantidas)
       staging.censo_in(e.dados, 'IN_INTERNET') AS in_internet,
       staging.censo_in(e.dados, 'IN_BIBLIOTECA') AS in_biblioteca,
       staging.censo_in(e.dados, 'IN_BIBLIOTECA_SALA_LEITURA') AS in_biblioteca_sala_leitura,
       staging.censo_in(e.dados, 'IN_LABORATORIO_INFORMATICA') AS in_laboratorio_informatica,
       staging.censo_in(e.dados, 'IN_QUADRA_ESPORTES') AS in_quadra_esportes,
       staging.censo_in(e.dados, 'IN_ALIMENTACAO') AS in_alimentacao,
       staging.censo_in(e.dados, 'IN_BANHEIRO') AS in_banheiro,
       staging.censo_in(e.dados, 'IN_ENERGIA_INEXISTENTE') AS in_energia_inexistente,
       staging.censo_in(e.dados, 'IN_AGUA_INEXISTENTE') AS in_agua_inexistente,
       staging.censo_in(e.dados, 'IN_ESGOTO_INEXISTENTE') AS in_esgoto_inexistente,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_INEXISTENTE') AS in_acessibilidade_inexistente,
       -- Inclusao: educacao especial e acessibilidade
       staging.censo_qt(e.dados, 'QT_MAT_ESP_CC') AS qt_mat_esp_cc,
       staging.censo_qt(e.dados, 'QT_MAT_ESP_CE') AS qt_mat_esp_ce,
       staging.censo_qt(e.dados, 'QT_DOC_ESP') AS qt_doc_esp,
       staging.censo_qt(e.dados, 'QT_TUR_ESP') AS qt_tur_esp,
       staging.censo_in(e.dados, 'IN_SALA_ATENDIMENTO_ESPECIAL') AS in_sala_atendimento_especial,
       staging.censo_qt(e.dados, 'TP_AEE') AS tp_aee,
       staging.censo_in(e.dados, 'IN_BANHEIRO_PNE') AS in_banheiro_pne,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_RAMPAS') AS in_acessibilidade_rampas,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_CORRIMAO') AS in_acessibilidade_corrimao,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_ELEVADOR') AS in_acessibilidade_elevador,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_PISOS_TATEIS') AS in_acessibilidade_pisos_tateis,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_VAO_LIVRE') AS in_acessibilidade_vao_livre,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_SINAL_SONORO') AS in_acessibilidade_sinal_sonoro,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_SINAL_TATIL') AS in_acessibilidade_sinal_tatil,
       staging.censo_in(e.dados, 'IN_ACESSIBILIDADE_SINAL_VISUAL') AS in_acessibilidade_sinal_visual,
       staging.censo_qt(e.dados, 'QT_SALAS_UTILIZADAS_ACESSIVEIS') AS qt_salas_utilizadas_acessiveis,
       staging.censo_in(e.dados, 'IN_MATERIAL_PED_EDU_ESP') AS in_material_ped_edu_esp,
       staging.censo_qt(e.dados, 'QT_PROF_TRAD_LIBRAS') AS qt_prof_trad_libras,
       staging.censo_qt(e.dados, 'QT_PROF_REVISOR_BRAILLE') AS qt_prof_revisor_braille,
       -- Profissionais da escola (alem dos docentes)
       staging.censo_qt(e.dados, 'QT_PROF_ADMINISTRATIVOS') AS qt_prof_administrativos,
       staging.censo_qt(e.dados, 'QT_PROF_SERVICOS_GERAIS') AS qt_prof_servicos_gerais,
       staging.censo_qt(e.dados, 'QT_PROF_BIBLIOTECARIO') AS qt_prof_bibliotecario,
       staging.censo_qt(e.dados, 'QT_PROF_SAUDE') AS qt_prof_saude,
       staging.censo_qt(e.dados, 'QT_PROF_COORDENADOR') AS qt_prof_coordenador,
       staging.censo_qt(e.dados, 'QT_PROF_FONAUDIOLOGO') AS qt_prof_fonaudiologo,
       staging.censo_qt(e.dados, 'QT_PROF_NUTRICIONISTA') AS qt_prof_nutricionista,
       staging.censo_qt(e.dados, 'QT_PROF_PSICOLOGO') AS qt_prof_psicologo,
       staging.censo_qt(e.dados, 'QT_PROF_ALIMENTACAO') AS qt_prof_alimentacao,
       staging.censo_qt(e.dados, 'QT_PROF_PEDAGOGIA') AS qt_prof_pedagogia,
       staging.censo_qt(e.dados, 'QT_PROF_SECRETARIO') AS qt_prof_secretario,
       staging.censo_qt(e.dados, 'QT_PROF_SEGURANCA') AS qt_prof_seguranca,
       staging.censo_qt(e.dados, 'QT_PROF_MONITORES') AS qt_prof_monitores,
       staging.censo_qt(e.dados, 'QT_PROF_GESTAO') AS qt_prof_gestao,
       staging.censo_qt(e.dados, 'QT_PROF_ASSIST_SOCIAL') AS qt_prof_assist_social,
       -- Agua, energia, esgoto e lixo
       staging.censo_in(e.dados, 'IN_AGUA_POTAVEL') AS in_agua_potavel,
       staging.censo_in(e.dados, 'IN_AGUA_REDE_PUBLICA') AS in_agua_rede_publica,
       staging.censo_in(e.dados, 'IN_AGUA_POCO_ARTESIANO') AS in_agua_poco_artesiano,
       staging.censo_in(e.dados, 'IN_AGUA_CACIMBA') AS in_agua_cacimba,
       staging.censo_in(e.dados, 'IN_AGUA_FONTE_RIO') AS in_agua_fonte_rio,
       staging.censo_in(e.dados, 'IN_ENERGIA_REDE_PUBLICA') AS in_energia_rede_publica,
       staging.censo_in(e.dados, 'IN_ENERGIA_GERADOR_FOSSIL') AS in_energia_gerador_fossil,
       staging.censo_in(e.dados, 'IN_ENERGIA_RENOVAVEL') AS in_energia_renovavel,
       staging.censo_in(e.dados, 'IN_ESGOTO_REDE_PUBLICA') AS in_esgoto_rede_publica,
       staging.censo_in(e.dados, 'IN_ESGOTO_FOSSA_SEPTICA') AS in_esgoto_fossa_septica,
       staging.censo_in(e.dados, 'IN_ESGOTO_FOSSA_COMUM') AS in_esgoto_fossa_comum,
       staging.censo_in(e.dados, 'IN_LIXO_SERVICO_COLETA') AS in_lixo_servico_coleta,
       staging.censo_in(e.dados, 'IN_LIXO_QUEIMA') AS in_lixo_queima,
       staging.censo_in(e.dados, 'IN_LIXO_ENTERRA') AS in_lixo_enterra,
       -- Espacos fisicos
       staging.censo_in(e.dados, 'IN_COZINHA') AS in_cozinha,
       staging.censo_in(e.dados, 'IN_REFEITORIO') AS in_refeitorio,
       staging.censo_in(e.dados, 'IN_DESPENSA') AS in_despensa,
       staging.censo_in(e.dados, 'IN_SALA_DIRETORIA') AS in_sala_diretoria,
       staging.censo_in(e.dados, 'IN_SALA_PROFESSOR') AS in_sala_professor,
       staging.censo_in(e.dados, 'IN_SALA_LEITURA') AS in_sala_leitura,
       staging.censo_in(e.dados, 'IN_LABORATORIO_CIENCIAS') AS in_laboratorio_ciencias,
       staging.censo_in(e.dados, 'IN_QUADRA_ESPORTES_COBERTA') AS in_quadra_esportes_coberta,
       staging.censo_in(e.dados, 'IN_PATIO_COBERTO') AS in_patio_coberto,
       staging.censo_in(e.dados, 'IN_AREA_VERDE') AS in_area_verde,
       staging.censo_in(e.dados, 'IN_BANHEIRO_FUNCIONARIOS') AS in_banheiro_funcionarios,
       staging.censo_qt(e.dados, 'QT_SALAS_UTILIZADAS') AS qt_salas_utilizadas,
       staging.censo_qt(e.dados, 'QT_SALAS_UTILIZA_CLIMATIZADAS') AS qt_salas_utiliza_climatizadas,
       staging.censo_qt(e.dados, 'QT_SALAS_UTILIZADAS_FORA') AS qt_salas_utilizadas_fora,
       staging.censo_in(e.dados, 'IN_LOCAL_FUNC_PREDIO_ESCOLAR') AS in_local_func_predio_escolar,
       staging.censo_in(e.dados, 'IN_LOCAL_FUNC_GALPAO') AS in_local_func_galpao,
       staging.censo_in(e.dados, 'IN_PREDIO_COMPARTILHADO') AS in_predio_compartilhado,
       -- Tecnologia e conectividade
       staging.censo_in(e.dados, 'IN_INTERNET_ALUNOS') AS in_internet_alunos,
       staging.censo_in(e.dados, 'IN_INTERNET_APRENDIZAGEM') AS in_internet_aprendizagem,
       staging.censo_in(e.dados, 'IN_INTERNET_ADMINISTRATIVO') AS in_internet_administrativo,
       staging.censo_in(e.dados, 'IN_BANDA_LARGA') AS in_banda_larga,
       staging.censo_qt(e.dados, 'QT_DESKTOP_ALUNO') AS qt_desktop_aluno,
       staging.censo_qt(e.dados, 'QT_COMP_PORTATIL_ALUNO') AS qt_comp_portatil_aluno,
       staging.censo_qt(e.dados, 'QT_TABLET_ALUNO') AS qt_tablet_aluno,
       staging.censo_qt(e.dados, 'QT_EQUIP_MULTIMIDIA') AS qt_equip_multimidia,
       -- Gestao democratica
       staging.censo_in(e.dados, 'IN_ORGAO_CONSELHO_ESCOLAR') AS in_orgao_conselho_escolar,
       staging.censo_in(e.dados, 'IN_ORGAO_GREMIO_ESTUDANTIL') AS in_orgao_gremio_estudantil,
       -- Educacao indigena
       staging.censo_in(e.dados, 'IN_EDUCACAO_INDIGENA') AS in_educacao_indigena,
       staging.censo_qt(e.dados, 'TP_INDIGENA_LINGUA') AS tp_indigena_lingua,
       staging.censo_in(e.dados, 'IN_MATERIAL_PED_INDIGENA') AS in_material_ped_indigena,
       staging.censo_qt(e.dados, 'QT_MAT_BAS_INDIGENA') AS qt_mat_bas_indigena,
       -- Transporte escolar (2023+)
       staging.censo_qt(e.dados, 'QT_TRANSP_PUBLICO') AS qt_transp_publico,
       staging.censo_qt(e.dados, 'QT_TRANSP_RESP_EST') AS qt_transp_resp_est,
       staging.censo_qt(e.dados, 'QT_TRANSP_RESP_MUN') AS qt_transp_resp_mun,
       -- Nucleo regional (orgao regional de ensino informado ao Censo, 2011+). O Inep publica
       -- so o codigo; o nome vem da composicao de municipios de cada regional (confirmar com a SEE)
       nullif(e.dados->>'CO_ORGAO_REGIONAL', '') AS co_orgao_regional,
       CASE e.dados->>'CO_ORGAO_REGIONAL' WHEN '00001' THEN 'Alto Acre' WHEN '00002' THEN 'Baixo Acre'
            WHEN '00003' THEN 'Purus' WHEN '00004' THEN 'Tarauacá/Envira' WHEN '00005' THEN 'Juruá' END AS regional,
       -- Turno: matriculas diurnas e noturnas (2010+)
       staging.censo_qt(e.dados, 'QT_MAT_BAS_D') AS qt_mat_bas_d,
       staging.censo_qt(e.dados, 'QT_MAT_BAS_N') AS qt_mat_bas_n,
       staging.censo_qt(e.dados, 'QT_MAT_MED_D') AS qt_mat_med_d,
       staging.censo_qt(e.dados, 'QT_MAT_MED_N') AS qt_mat_med_n,
       staging.censo_qt(e.dados, 'QT_MAT_EJA_N') AS qt_mat_eja_n,
       -- Tempo integral (o Inep publica por escola a partir de 2025)
       staging.censo_qt(e.dados, 'QT_MAT_BAS_INT') AS qt_mat_bas_int,
       staging.censo_qt(e.dados, 'QT_MAT_INF_INT') AS qt_mat_inf_int,
       staging.censo_qt(e.dados, 'QT_MAT_FUND_INT') AS qt_mat_fund_int,
       staging.censo_qt(e.dados, 'QT_MAT_FUND_AI_INT') AS qt_mat_fund_ai_int,
       staging.censo_qt(e.dados, 'QT_MAT_FUND_AF_INT') AS qt_mat_fund_af_int,
       staging.censo_qt(e.dados, 'QT_MAT_MED_INT') AS qt_mat_med_int,
       staging.censo_qt(e.dados, 'QT_TUR_BAS_INT') AS qt_tur_bas_int,
       -- Docentes por vinculo e escolaridade, e apoio a inclusao (2025+)
       staging.censo_qt(e.dados, 'QT_DOC_BAS_VINCULO_CONCUR') AS qt_doc_bas_vinculo_concur,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_VINCULO_CONTRA') AS qt_doc_bas_vinculo_contra,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_VINCULO_CLT') AS qt_doc_bas_vinculo_clt,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_VINCULO_TERCEIR') AS qt_doc_bas_vinculo_terceir,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_ESCO_EF') AS qt_doc_bas_esco_ef,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_ESCO_EM') AS qt_doc_bas_esco_em,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_ESCO_SUP_GRAD') AS qt_doc_bas_esco_sup_grad,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_ESCO_SUP_GRAD_LICEN') AS qt_doc_bas_esco_sup_grad_licen,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_ESCO_SUP_POS_ESPEC') AS qt_doc_bas_esco_sup_pos_espec,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_ESCO_SUP_POS_MESTRA') AS qt_doc_bas_esco_sup_pos_mestra,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_ESCO_SUP_POS_DOUTO') AS qt_doc_bas_esco_sup_pos_douto,
       staging.censo_qt(e.dados, 'QT_DOC_BAS_APOIO_PCD') AS qt_doc_bas_apoio_pcd,
       -- Regularizacao (2010+): escola regulamentada no conselho de educacao e ocupacao do predio
       staging.censo_qt(e.dados, 'TP_REGULAMENTACAO') AS tp_regulamentacao,
       CASE e.dados->>'TP_REGULAMENTACAO' WHEN '0' THEN 'Não' WHEN '1' THEN 'Sim'
            WHEN '2' THEN 'Em tramitação' END AS regulamentacao,
       staging.censo_qt(e.dados, 'TP_OCUPACAO_PREDIO_ESCOLAR') AS tp_ocupacao_predio_escolar,
       CASE e.dados->>'TP_OCUPACAO_PREDIO_ESCOLAR' WHEN '1' THEN 'Próprio' WHEN '2' THEN 'Alugado'
            WHEN '3' THEN 'Cedido' END AS ocupacao_predio,
       e.data_coleta
FROM raw.inep_censo_escola e
WHERE e.ano BETWEEN 2010 AND 2026;

ALTER TABLE analitico.fato_censo_escola ADD PRIMARY KEY (ano, co_entidade);

-- Dicionario das colunas acrescentadas (grupo e significado):
-- Inclusao: educacao especial e acessibilidade
--   qt_mat_esp_cc                      integer  matriculas de educacao especial em classes comuns (inclusao)
--   qt_mat_esp_ce                      integer  matriculas em classes exclusivas de educacao especial
--   qt_doc_esp                         integer  docentes de educacao especial
--   qt_tur_esp                         integer  turmas de educacao especial
--   in_sala_atendimento_especial       boolean  sala de recursos multifuncionais / AEE
--   tp_aee                             integer  AEE: 0 nao oferece, 1 nao exclusivo, 2 exclusivo
--   in_banheiro_pne                    boolean  banheiro acessivel
--   in_acessibilidade_rampas           boolean
--   in_acessibilidade_corrimao         boolean
--   in_acessibilidade_elevador         boolean
--   in_acessibilidade_pisos_tateis     boolean
--   in_acessibilidade_vao_livre        boolean
--   in_acessibilidade_sinal_sonoro     boolean
--   in_acessibilidade_sinal_tatil      boolean
--   in_acessibilidade_sinal_visual     boolean
--   qt_salas_utilizadas_acessiveis     integer
--   in_material_ped_edu_esp            boolean  material pedagogico de educacao especial (2024+)
--   qt_prof_trad_libras                integer  tradutores/interpretes de Libras (2023+)
--   qt_prof_revisor_braille            integer  revisores de braille (2024+)
-- Profissionais da escola (alem dos docentes)
--   qt_prof_administrativos            integer
--   qt_prof_servicos_gerais            integer
--   qt_prof_bibliotecario              integer
--   qt_prof_saude                      integer
--   qt_prof_coordenador                integer
--   qt_prof_fonaudiologo               integer
--   qt_prof_nutricionista              integer
--   qt_prof_psicologo                  integer
--   qt_prof_alimentacao                integer
--   qt_prof_pedagogia                  integer
--   qt_prof_secretario                 integer
--   qt_prof_seguranca                  integer
--   qt_prof_monitores                  integer
--   qt_prof_gestao                     integer
--   qt_prof_assist_social              integer
-- Agua, energia, esgoto e lixo
--   in_agua_potavel                    boolean
--   in_agua_rede_publica               boolean
--   in_agua_poco_artesiano             boolean
--   in_agua_cacimba                    boolean
--   in_agua_fonte_rio                  boolean
--   in_energia_rede_publica            boolean
--   in_energia_gerador_fossil          boolean
--   in_energia_renovavel               boolean
--   in_esgoto_rede_publica             boolean
--   in_esgoto_fossa_septica            boolean
--   in_esgoto_fossa_comum              boolean
--   in_lixo_servico_coleta             boolean
--   in_lixo_queima                     boolean
--   in_lixo_enterra                    boolean
-- Espacos fisicos
--   in_cozinha                         boolean
--   in_refeitorio                      boolean
--   in_despensa                        boolean
--   in_sala_diretoria                  boolean
--   in_sala_professor                  boolean
--   in_sala_leitura                    boolean
--   in_laboratorio_ciencias            boolean
--   in_quadra_esportes_coberta         boolean
--   in_patio_coberto                   boolean
--   in_area_verde                      boolean
--   in_banheiro_funcionarios           boolean
--   qt_salas_utilizadas                integer
--   qt_salas_utiliza_climatizadas      integer
--   qt_salas_utilizadas_fora           integer  salas usadas fora do predio escolar
--   in_local_func_predio_escolar       boolean
--   in_local_func_galpao               boolean  funciona em galpao/rancho/paiol
--   in_predio_compartilhado            boolean
-- Tecnologia e conectividade
--   in_internet_alunos                 boolean
--   in_internet_aprendizagem           boolean
--   in_internet_administrativo         boolean
--   in_banda_larga                     boolean
--   qt_desktop_aluno                   integer
--   qt_comp_portatil_aluno             integer
--   qt_tablet_aluno                    integer
--   qt_equip_multimidia                integer
-- Gestao democratica
--   in_orgao_conselho_escolar          boolean
--   in_orgao_gremio_estudantil         boolean
-- Educacao indigena
--   in_educacao_indigena               boolean
--   tp_indigena_lingua                 integer  lingua de ensino: 1 so indigena, 2 so portugues, 3 ambas
--   in_material_ped_indigena           boolean
--   qt_mat_bas_indigena                integer
-- Transporte escolar (2023+)
--   qt_transp_publico                  integer  alunos que usam transporte escolar publico
--   qt_transp_resp_est                 integer  ... sob responsabilidade estadual
--   qt_transp_resp_mun                 integer  ... sob responsabilidade municipal
-- Nucleo regional, turno, tempo integral, vinculo, regularizacao (acrescentadas em 11/2026)
--   co_orgao_regional                  text     codigo do orgao regional no Censo (2011+)
--   regional                           text     Alto Acre | Baixo Acre | Purus | Tarauaca/Envira | Jurua (nome inferido)
--   qt_mat_bas_d, qt_mat_bas_n         integer  matriculas diurnas / noturnas (2010+); idem _med_d, _med_n, _eja_n
--   qt_mat_*_int, qt_tur_bas_int       integer  matriculas e turmas em tempo integral (2025+)
--   qt_doc_bas_vinculo_concur          integer  docentes concursados/efetivos (2025+); _contra temporarios, _clt, _terceir
--   qt_doc_bas_esco_*                  integer  docentes por escolaridade: ef, em, sup_grad (licen = licenciatura), pos (2025+)
--   qt_doc_bas_apoio_pcd               integer  profissionais de apoio a alunos com deficiencia (2025+)
--   tp_regulamentacao, regulamentacao  int/text escola regulamentada: 0 Nao, 1 Sim, 2 Em tramitacao (2010+)
--   tp_ocupacao_predio_escolar, ocupacao_predio  1 Proprio, 2 Alugado, 3 Cedido (2010+)
