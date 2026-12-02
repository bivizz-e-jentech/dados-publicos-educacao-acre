-- Escolas Conectadas (MEC): conectividade de cada escola publica do Acre, retrato do mes mais
-- recente publicado pelo MEC. Uma linha por escola. Origem: raw.mec_escolas_conectadas
-- (coletores/mec_escolas_conectadas.py); meses anteriores ficam em historico.versao.
-- Inec: 0 a 5; 4 e 5 = conectada adequadamente (energia, velocidade e Wi-Fi adequados).
DROP TABLE IF EXISTS analitico.fato_escola_conectividade;

CREATE TABLE analitico.fato_escola_conectividade AS
SELECT r.cod_inep::bigint                                           AS co_entidade,
       r.co_municipio::int                                          AS cod_ibge,
       r.no_entidade                                                AS nome,
       r.tp_dependencia                                             AS dependencia,
       nullif(regexp_replace(r.inec, '\D', '', 'g'), '')::int       AS inec_nivel,
       nullif(regexp_replace(r.inec, '\D', '', 'g'), '')::int >= 4  AS conectada_adequada,
       r.energia_situacao,                                          -- Energia Adequada | Energia Inadequada
       r.conect_situacao                                            AS internet_situacao,  -- velocidade adequada/inadequada/nao monitorada/sem informacao
       r.wifi_situacao,                                             -- Wi-Fi adequado | insuficiente | Sem Wi-Fi | nao monitorado
       r.diligencia = 'Velocidade'                                  AS diligencia_velocidade, -- velocidade declarada diverge do medidor
       r.tipo_tecnologia,                                           -- Terrestre | Satelite | Sem informacao
       nullif(r.total_equipamentos, '')::int                        AS total_equipamentos,   -- desktops + tablets + portateis (Censo)
       -- politicas federais (Aprender Conectado, FUST, obrigacoes de operadoras...)
       r.nome_politica_execucao_federal                             AS politica_federal,
       r.servico_politica_execucao_federal                          AS servico_federal,
       r.status_atendimento_execucao_federal                        AS status_federal,
       r.previsao_atendimento_execucao_federal                      AS previsao_federal,
       r.entrega_servico_execucao_federal                           AS entrega_federal,
       r.conclusao_atendimento_execucao_federal                     AS fim_servico_federal,
       -- politica estadual (Lei 14.172/2021)
       r.nome_politica_execucao_estadual                            AS politica_estadual,
       r.servico_politica_execucao_estadual                         AS servico_estadual,
       r.status_atendimento_execucao_estadual                       AS status_estadual,
       -- politica da escola (PIEC: recurso para conectividade)
       r.nome_politica_execucao_escolar                             AS piec_ciclo,
       r.status_pagamento_execucao_escolar                          AS piec_pagamento,
       r.conectividade_alocada_execucao_escolar                     AS piec_alocou_conectividade,
       r.data_coleta
FROM raw.mec_escolas_conectadas r;

ALTER TABLE analitico.fato_escola_conectividade ADD PRIMARY KEY (co_entidade);
