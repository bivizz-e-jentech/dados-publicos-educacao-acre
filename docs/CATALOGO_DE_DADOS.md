# Catálogo de dados — schema `analitico` (banco `dados_publicos`)

> Documento **gerado automaticamente** a partir do banco (`orquestracao/catalogo.py`, schema
> `catalogo`). Não edite à mão: as descrições ficam em `sql/analitico/995_dicionario.sql`.
> Situação em 01/12/2026 10:26.

Para a visão geral das fontes, o modelo e as medidas, veja [DADOS_PUBLICOS.md](DADOS_PUBLICOS.md).
As mesmas descrições estão no banco (`COMMENT`), visíveis no DBeaver e no Power BI, e nas views
`catalogo.v_tabelas` e `catalogo.v_colunas`.

**37 tabelas, 749 colunas, todas descritas.**

## 1. Tabelas por ciclo do Data Lake e área do painel

### Dimensões comuns

| Tabela | Tipo | Área do painel | Grão | Linhas | Última coleta | Fonte | Atualização |
|---|---|---|---|---|---|---|---|
| [`dim_ano`](#dim_ano) | Dimensão | Todas (dimensão comum) | ano | 30 |  | Calculada no próprio banco | diária (recalculada a cada carga) |
| [`dim_calendario`](#dim_calendario) | Dimensão | Todas (dimensão comum) | dia | 10.957 |  | Calculada no próprio banco | diária (recalculada a cada carga) |
| [`dim_etapa`](#dim_etapa) | Dimensão | Todas (dimensão comum) | etapa | 12 |  | Calculada no próprio banco | fixa |
| [`dim_municipio`](#dim_municipio) | Dimensão | Todas (dimensão comum) | município | 22 | 17/11/2026 | IBGE localidades + núcleo regional do Censo Escolar | eventual |
| [`dim_rede`](#dim_rede) | Dimensão | Todas (dimensão comum) | rede | 7 |  | Calculada no próprio banco | fixa |

### Ciclo 1: Visão executiva e Rede e oferta

| Tabela | Tipo | Área do painel | Grão | Linhas | Última coleta | Fonte | Atualização |
|---|---|---|---|---|---|---|---|
| [`dim_escola`](#dim_escola) | Dimensão | Rede e oferta | escola | 2.390 | 18/11/2026 | Inep Censo Escolar + Catálogo de Escolas (exportação manual anual) | anual |
| [`dim_escola_geo`](#dim_escola_geo) | Dimensão | Rede e oferta; Infraestrutura; Contexto e intersetorial | escola | 2.390 |  | Catálogo do Inep, IBGE CNEFE, OpenStreetMap, CNES, FUNAI, MMA (cálculo em orquestracao/geo_escolas.py) | anual (recalculada a cada carga) |
| [`fato_populacao_idade_escolar`](#fato_populacao_idade_escolar) | Fato | Rede e oferta | município x faixa de idade | 276 | 18/11/2026 | IBGE SIDRA (Censos Demográficos) | decenal (Censo Demográfico) |

### Ciclos 1 e 2: Rede e oferta e Infraestrutura

| Tabela | Tipo | Área do painel | Grão | Linhas | Última coleta | Fonte | Atualização |
|---|---|---|---|---|---|---|---|
| [`fato_censo_escola`](#fato_censo_escola) | Fato | Rede e oferta; Infraestrutura; Visão executiva | escola x ano | 29.232 | 17/11/2026 | Inep Censo Escolar (microdados) | anual |

### Ciclo 2: Infraestrutura e Fluxo e aprendizagem

| Tabela | Tipo | Área do painel | Grão | Linhas | Última coleta | Fonte | Atualização |
|---|---|---|---|---|---|---|---|
| [`fato_alfabetizacao`](#fato_alfabetizacao) | Fato | Fluxo e aprendizagem; Visão executiva | ano x nível x rede x (município ou estado) | 115 | 19/11/2026 | Inep Avaliação da Alfabetização | anual |
| [`fato_conectividade_municipio`](#fato_conectividade_municipio) | Fato | Infraestrutura; Contexto e intersetorial | serviço x município x mês | 5.241 | 18/11/2026 | Anatel | mensal |
| [`fato_escola_conectividade`](#fato_escola_conectividade) | Fato | Infraestrutura | escola | 1.484 | 27/11/2026 | MEC - Escolas Conectadas | mensal |
| [`fato_ideb`](#fato_ideb) | Fato | Fluxo e aprendizagem; Visão executiva | edição x etapa x nível x rede x (escola, município ou estado) | 6.679 | 17/11/2026 | Inep Ideb | bienal |
| [`fato_inep_indicador`](#fato_inep_indicador) | Fato | Fluxo e aprendizagem; Rede e oferta | indicador x medida x etapa x rede x localização x ano x (escola, município ou estado) | 1.354.277 | 23/11/2026 | Inep Indicadores Educacionais | anual |
| [`fato_inse_escola`](#fato_inse_escola) | Fato | Fluxo e aprendizagem; Contexto e intersetorial | escola x edição | 1.845 | 18/11/2026 | Inep INSE | bienal |
| [`fato_pnd`](#fato_pnd) | Fato | Fluxo e aprendizagem | ano x município da prova x área x tipo de inscrição | 118 | 24/11/2026 | Inep Prova Nacional Docente (microdados) | anual |
| [`fato_saeb`](#fato_saeb) | Fato | Fluxo e aprendizagem | edição x nível x rede x localização x série x disciplina x medida | 100.929 | 18/11/2026 | Inep Saeb (planilhas de resultados) | bienal |

### Ciclo 3a: Financiamento e execução

| Tabela | Tipo | Área do painel | Grão | Linhas | Última coleta | Fonte | Atualização |
|---|---|---|---|---|---|---|---|
| [`fato_cgu_convenio`](#fato_cgu_convenio) | Fato | Financiamento e execução | convênio | 141 | 30/11/2026 | CGU - API do Portal da Transparência | contínua |
| [`fato_cgu_emenda`](#fato_cgu_emenda) | Fato | Financiamento e execução | emenda | 1.242 | 01/12/2026 | CGU - API do Portal da Transparência | contínua |
| [`fato_despesa_estado_educacao`](#fato_despesa_estado_educacao) | Fato | Financiamento e execução; Obras, compras e contratos | empenho | 257.606 | 18/11/2026 | Portal da Transparência do Acre (exportação manual de CSV) | manual (exportação periódica) |
| [`fato_siconfi_despesa_educacao`](#fato_siconfi_despesa_educacao) | Fato | Financiamento e execução | ente x exercício x bimestre x subfunção | 1.215 | 30/11/2026 | Tesouro SICONFI (RREO) | bimestral |
| [`fato_siope_indicador`](#fato_siope_indicador) | Fato | Financiamento e execução | indicador x período x ente | 23.303 | 17/11/2026 | FNDE SIOPE (FTP) | parada em 2019 (a fonte não publica mais em arquivo) |
| [`fato_tesouro_transferencia`](#fato_tesouro_transferencia) | Fato | Financiamento e execução | ente x mês x transferência | 63.474 | 17/11/2026 | Tesouro Transparente | mensal |
| [`fato_transferegov`](#fato_transferegov) | Fato | Financiamento e execução | plano de ação | 1.062 | 01/12/2026 | Transferegov.br (API pública de dados abertos) | diária |
| [`fato_transferencia_educacao`](#fato_transferencia_educacao) | Fato | Financiamento e execução | favorecido x programa x ação x mês | 43.737 | 01/12/2026 | CGU - Portal da Transparência (download de transferências) | mensal |

### Ciclo 3b: Obras, compras e contratos

| Tabela | Tipo | Área do painel | Grão | Linhas | Última coleta | Fonte | Atualização |
|---|---|---|---|---|---|---|---|
| [`fato_compra_educacao`](#fato_compra_educacao) | Fato | Obras, compras e contratos | contratação | 692 | 30/11/2026 | PNCP - API de consulta | contínua |
| [`fato_contrato_educacao`](#fato_contrato_educacao) | Fato | Obras, compras e contratos | contrato | 752 | 01/12/2026 | PNCP - API de consulta (contratos) | contínua |
| [`fato_obra_educacao`](#fato_obra_educacao) | Fato | Obras, compras e contratos | obra (projeto de investimento) | 195 | 30/11/2026 | ObrasGov.br (API pública) | semanal |

### Ciclo 4: Contexto e intersetorial e Comunicação

| Tabela | Tipo | Área do painel | Grão | Linhas | Última coleta | Fonte | Atualização |
|---|---|---|---|---|---|---|---|
| [`dim_estabelecimento_saude`](#dim_estabelecimento_saude) | Dimensão | Contexto e intersetorial | estabelecimento de saúde | 2.115 | 30/11/2026 | DataSUS CNES | mensal |
| [`dim_unidade_conservacao`](#dim_unidade_conservacao) | Dimensão | Contexto e intersetorial | unidade de conservação | 16 | 18/11/2026 | MMA - Cadastro Nacional de Unidades de Conservação | eventual |
| [`fato_beneficio_social`](#fato_beneficio_social) | Fato | Contexto e intersetorial | programa x município x mês | 6.096 | 01/12/2026 | CGU - Portal da Transparência (benefícios) | mensal |
| [`fato_escola_queimada`](#fato_escola_queimada) | Fato | Contexto e intersetorial; Infraestrutura | escola x ano | 18.360 |  | INPE Queimadas cruzado com a coordenada das escolas | anual (recalculada a cada carga) |
| [`fato_foco_queimada`](#fato_foco_queimada) | Fato | Contexto e intersetorial | foco de queimada | 108.735 | 01/12/2026 | INPE - Programa Queimadas | diária |
| [`fato_ibge_contexto`](#fato_ibge_contexto) | Fato | Contexto e intersetorial; Visão executiva | município ou estado x ano | 598 | 18/11/2026 | IBGE SIDRA | anual |
| [`fato_nascido_vivo`](#fato_nascido_vivo) | Fato | Contexto e intersetorial | município x ano | 374 | 18/11/2026 | DataSUS SINASC | anual |
| [`fato_noticia_see`](#fato_noticia_see) | Fato | Comunicação | notícia | 9.630 | 01/12/2026 | Site da SEE (RSS) e Agência de Notícias do Acre (API WordPress) | diária |
| [`ponte_noticia_municipio`](#ponte_noticia_municipio) | Ponte | Comunicação | notícia x município citado | 14.636 |  | Calculada a partir do texto das notícias | diária |

## 2. Dicionário de colunas

### dim_ano

Um ano por linha, para as tabelas anuais (Censo, Ideb, Saeb, SIOPE, SICONFI).

- **Grão:** ano
- **Área do painel / ciclo:** Todas (dimensão comum) / Todos
- **Fonte:** Calculada no próprio banco
- **Atualização:** diária (recalculada a cada carga); período 2001 a ano corrente + 4
- **Ligações:** ano -> ano dos fatos

| Coluna | Tipo | Descrição |
|---|---|---|
| `ano` | integer | Ano de referência do dado. |
| `ano_inicio` | date | Primeiro dia do ano. |
| `ano_fim` | date | Último dia do ano. |
| `ano_indice` | integer | Número sequencial do ano desde o início do calendário. |
| `ano_decrescente_numero` | integer | Ano negativo, para ordenar do mais recente para o mais antigo. |
| `anos_para_hoje` | integer | Anos entre o ano e o ano da carga (0 = ano atual). |
| `ano_atual` | text | "Atual" no ano da carga; senão o ano. |
| `dias_uteis` | bigint | Quantidade de dias úteis no ano (sem fins de semana e feriados nacionais e estaduais). |
| `data_referencia` | date | Data da carga usada para calcular as colunas relativas a hoje. |

### dim_calendario

Calendário diário com feriados nacionais e estaduais do Acre, dias úteis e colunas relativas à data da carga (atual, meses para hoje, fechamento).

- **Grão:** dia
- **Área do painel / ciclo:** Todas (dimensão comum) / Todos
- **Fonte:** Calculada no próprio banco
- **Atualização:** diária (recalculada a cada carga); período 2001 a ano corrente + 4
- **Ligações:** data -> colunas de data dos fatos

| Coluna | Tipo | Descrição |
|---|---|---|
| `data` | date | Dia (chave da dimensão). |
| `data_indice` | integer | Número sequencial do dia, desde o início do calendário. |
| `dias_para_hoje` | integer | Dias entre a data e o dia da carga (negativo = passado). |
| `data_atual` | text | "Atual" no dia da carga; senão a data em DD/MM/AAAA. |
| `ano` | integer | Ano de referência do dado. |
| `ano_inicio` | date | Primeiro dia do ano. |
| `ano_fim` | date | Último dia do ano. |
| `ano_indice` | integer | Número sequencial do ano desde o início do calendário. |
| `ano_decrescente_nome` | integer | Ano (para ordenar decrescente junto com ano_decrescente_numero). |
| `ano_decrescente_numero` | integer | Ano negativo, usado para ordenar os anos do mais recente para o mais antigo. |
| `anos_para_hoje` | integer | Anos entre a data e o ano da carga (0 = ano atual). |
| `ano_atual` | text | "Atual" no ano da carga; senão o ano. |
| `dia_do_mes` | integer | Dia do mês (1 a 31). |
| `dia_do_ano` | integer | Dia do ano (1 a 366). |
| `dia_da_semana_numero` | integer | Dia da semana (0 = segunda ... 6 = domingo). |
| `dia_da_semana_nome` | text | Nome do dia da semana. |
| `dia_da_semana_nome_abreviado` | text | Nome do dia da semana abreviado. |
| `mes_numero` | integer | Mês (1 a 12). |
| `mes_nome` | text | Nome do mês. |
| `mes_nome_abreviado` | text | Nome do mês abreviado. |
| `mes_ano_nome` | text | Mês/ano abreviado (jan/26). |
| `mes_ano_numero` | integer | Ano e mês como número (202601). |
| `mes_dia_numero` | integer | Mês e dia como número (0115), para ordenar datas sem o ano. |
| `mes_dia_nome` | text | Dia/mês (15/jan). |
| `mes_inicio` | date | Primeiro dia do mês. |
| `mes_fim` | date | Último dia do mês. |
| `mes_indice` | integer | Número sequencial do mês desde o início do calendário. |
| `meses_para_hoje` | integer | Meses entre a data e o mês da carga (0 = mês atual). |
| `mes_atual_nome` | text | "Atual" no mês da carga; senão o nome do mês. |
| `mes_atual_nome_abreviado` | text | "Atual" no mês da carga; senão o nome abreviado. |
| `mes_ano_atual_nome` | text | "Mês Atual", "Mês Anterior" ou mês/ano abreviado. |
| `bimestre_numero` | integer | Bimestre (1 a 6), período do SIOPE e do SICONFI. |
| `bimestre_ano_nome` | text | Bimestre e ano (1º bim 2026). |
| `bimestre_ano_numero` | integer | Ano e bimestre como número (202601). |
| `trimestre_numero` | integer | Trimestre (1 a 4). |
| `trimestre_ano_nome` | text | Trimestre e ano (T1 2026). |
| `trimestre_ano_numero` | integer | Ano e trimestre como número (202601). |
| `semestre_numero` | integer | Semestre (1 ou 2). |
| `semestre_ano_nome` | text | Semestre e ano (S1 2026). |
| `semestre_ano_numero` | integer | Ano e semestre como número (202601). |
| `semestre_indice` | integer | Número sequencial do semestre desde o início do calendário. |
| `semestres_para_hoje` | integer | Semestres entre a data e o semestre da carga. |
| `semestre_atual` | text | "Atual" no semestre da carga; senão S1/S2 e o ano. |
| `data_fechamento_ref` | date | Data de referência do mês de fechamento: dias até o dia 16 ficam no mês; depois, no mês seguinte. |
| `ano_fechamento` | integer | Ano do mês de fechamento. |
| `mes_fechamento_nome` | text | Nome do mês de fechamento. |
| `mes_fechamento_nome_abreviado` | text | Nome abreviado do mês de fechamento. |
| `mes_fechamento_numero` | integer | Número do mês de fechamento. |
| `mes_ano_fechamento_nome` | text | Mês/ano de fechamento abreviado. |
| `mes_ano_fechamento_numero` | integer | Ano e mês de fechamento como número. |
| `feriado` | text | Nome do feriado nacional ou estadual do Acre (municipais não entram). |
| `feriado_tipo` | text | Tipo do feriado: nacional ou estadual. |
| `ponto_facultativo` | text | Ponto facultativo (Carnaval, Quarta de Cinzas, Corpus Christi, vésperas de Natal e Ano Novo); não tira o dia útil. |
| `dia_util_numero` | integer | 1 = dia útil (segunda a sexta, sem feriado); 0 = não útil. |
| `dia_util_nome` | text | Dia Útil ou Dia Não Útil. |
| `futuro` | text | Sim se a data é posterior ao dia da carga. |
| `data_referencia` | date | Data da carga usada para calcular as colunas relativas a hoje. |

### dim_escola

Cadastro das escolas do Acre: retrato do ano mais recente do Censo Escolar mais os dados do Catálogo de Escolas do Inep.

- **Grão:** escola
- **Área do painel / ciclo:** Rede e oferta / 1
- **Fonte:** Inep Censo Escolar + Catálogo de Escolas (exportação manual anual) (raw: `inep_censo_escola, inep_catalogo_escolas`)
- **Atualização:** anual; período 2010 a 2025
- **Ligações:** co_entidade -> fatos por escola; cod_ibge -> dim_municipio; rede_id -> dim_rede

| Coluna | Tipo | Descrição |
|---|---|---|
| `co_entidade` | bigint | Código Inep da escola. Liga com dim_escola e dim_escola_geo. |
| `nome` | text | Nome da escola. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `dependencia` | text | Dependência administrativa (rede) como publicada pela fonte. Para filtrar e cruzar tabelas, use rede_id. |
| `localizacao` | text | Localização: Urbana, Rural ou Total. |
| `localidade_diferenciada` | text | Localidade diferenciada: área de assentamento, terra indígena, comunidade quilombola ou não se aplica. |
| `situacao` | text | Situação de funcionamento no último Censo (em atividade, paralisada, extinta). |
| `ultimo_ano_censo` | integer | Último ano em que a escola aparece no Censo Escolar. |
| `endereco` | text | Endereço (Catálogo de Escolas). |
| `telefone` | text | Telefone da escola (Catálogo de Escolas). |
| `porte` | text | Porte da escola por número de matrículas (Catálogo de Escolas). |
| `etapas_oferecidas` | text | Etapas e modalidades oferecidas (Catálogo de Escolas). |
| `latitude` | numeric(10,7) | Latitude do Catálogo do Inep (só cerca de 1/3 das escolas). Para a coordenada final use dim_escola_geo. |
| `longitude` | numeric(10,7) | Longitude do Catálogo do Inep. Para a coordenada final use dim_escola_geo. |
| `tem_coordenada` | boolean | A escola tem coordenada no Catálogo do Inep. |
| `no_catalogo` | boolean | A escola foi encontrada no Catálogo de Escolas do Inep. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `rede_id` | text | Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |

### dim_escola_geo

Coordenada final de cada escola e o contexto geográfico em volta: distância a via, rio, unidade de saúde, terra indígena, aldeia e unidade de conservação; acesso estimado.

- **Grão:** escola
- **Área do painel / ciclo:** Rede e oferta; Infraestrutura; Contexto e intersetorial / 1
- **Fonte:** Catálogo do Inep, IBGE CNEFE, OpenStreetMap, CNES, FUNAI, MMA (cálculo em orquestracao/geo_escolas.py) (raw: `inep_catalogo_escolas, ibge_cnefe_estabelecimento, osm_via, osm_hidrografia, cnes_estabelecimento, funai_terra_indigena, funai_aldeia, mma_uc_poligono`)
- **Atualização:** anual (recalculada a cada carga); período atual
- **Ligações:** co_entidade -> dim_escola (1:1)

| Coluna | Tipo | Descrição |
|---|---|---|
| `co_entidade` | bigint | Código Inep da escola. Liga com dim_escola e dim_escola_geo. |
| `latitude` | double precision | Latitude final da escola (Catálogo do Inep, ou CNEFE do IBGE quando o Catálogo não tem). |
| `longitude` | double precision | Longitude final da escola (Catálogo do Inep, ou CNEFE do IBGE quando o Catálogo não tem). |
| `fonte_coordenada` | text | De onde veio a coordenada: catalogo_inep, cnefe_ibge ou sem coordenada. |
| `cnefe_nome` | text | Nome do estabelecimento de ensino no CNEFE usado para a coordenada. |
| `cnefe_nota` | double precision | Nota de semelhança entre o nome da escola e o do CNEFE (0 a 100). |
| `cnefe_mesmo_cep` | boolean | O estabelecimento do CNEFE tem o mesmo CEP da escola. |
| `dist_catalogo_cnefe_km` | double precision | Distância entre a coordenada do Catálogo e a do CNEFE, quando as duas existem (km). |
| `coordenada_divergente` | boolean | Catálogo e CNEFE a mais de 1 km de distância. |
| `dist_via_principal_km` | double precision | Distância até a estrada principal mais próxima (OpenStreetMap, km). |
| `via_principal` | text | Nome ou referência da estrada principal mais próxima. |
| `dist_via_km` | double precision | Distância até qualquer via mapeada (ramal, vicinal, rua), em km. |
| `via_tipo` | text | Tipo da via mais próxima no OpenStreetMap. |
| `dist_rio_km` | double precision | Distância até o rio mais próximo (km). |
| `rio` | text | Nome do rio mais próximo. |
| `dist_ubs_km` | double precision | Distância até a unidade básica de saúde mais próxima (CNES, km). |
| `ubs_cnes` | double precision | Código CNES da unidade básica de saúde mais próxima (liga com dim_estabelecimento_saude.cnes). |
| `ubs_nome` | text | Nome da unidade básica de saúde mais próxima. |
| `ubs_ate_5km` | double precision | Quantidade de unidades básicas de saúde a até 5 km. |
| `dist_terra_indigena_km` | double precision | Distância até a terra indígena mais próxima (0 = dentro, km). |
| `terra_indigena_proxima` | text | Terra indígena mais próxima (FUNAI). |
| `dentro_terra_indigena` | boolean | A escola fica dentro de terra indígena. |
| `etnia_terra_indigena` | text | Etnia da terra indígena mais próxima. |
| `dist_aldeia_km` | double precision | Distância até a aldeia indígena mais próxima (FUNAI, km). |
| `aldeia_proxima` | text | Aldeia indígena mais próxima. |
| `dist_unidade_conservacao_km` | double precision | Distância até a unidade de conservação mais próxima (0 = dentro, km). |
| `dentro_unidade_conservacao` | boolean | A escola fica dentro de unidade de conservação. |
| `unidade_conservacao_proxima` | text | Unidade de conservação mais próxima (MMA). |
| `uc_categoria` | text | Categoria da unidade de conservação mais próxima. |
| `uc_esfera` | text | Esfera da unidade de conservação mais próxima. |
| `acesso_estimado` | text | Acesso provável: estrada principal a até 1 km; ramal, vicinal ou via urbana a até 1 km; beira de rio (provável acesso fluvial); ou sem estrada nem rio mapeados. |
| `data_calculo` | timestamp without time zone | Data e hora do cálculo geográfico. |

### dim_estabelecimento_saude

Estabelecimentos de saúde do Acre (CNES), com tipo, esfera, atendimento SUS e coordenadas.

- **Grão:** estabelecimento de saúde
- **Área do painel / ciclo:** Contexto e intersetorial / 4
- **Fonte:** DataSUS CNES (raw: `cnes_estabelecimento`)
- **Atualização:** mensal; período atual
- **Ligações:** cod_ibge -> dim_municipio; cnes -> dim_escola_geo.ubs_cnes

| Coluna | Tipo | Descrição |
|---|---|---|
| `cnes` | integer | Código CNES do estabelecimento. |
| `nome_fantasia` | text | Nome fantasia. |
| `nome_razao_social` | text | Razão social. |
| `tipo_unidade` | integer | Código do tipo de unidade no CNES. |
| `tipo_unidade_descricao` | text | Tipo de unidade (posto de saúde, centro de saúde, hospital...). |
| `grupo` | text | Grupo do tipo de unidade: Atenção básica, Unidade móvel fluvial, Saúde indígena, Hospital/unidade mista, Urgência, CAPS, Outros. |
| `atencao_basica` | boolean | Unidade de atenção básica (usada nas distâncias das escolas). |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `atende_sus` | boolean | Atende pelo SUS. |
| `atendimento_hospitalar` | boolean | Tem atendimento hospitalar. |
| `centro_obstetrico` | boolean | Tem centro obstétrico. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `bairro` | text | Bairro. |
| `endereco` | text | Endereço. |
| `latitude` | double precision | Latitude em graus decimais (WGS 84). |
| `longitude` | double precision | Longitude em graus decimais (WGS 84). |
| `coord_valida` | boolean | A coordenada está dentro do Acre. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### dim_etapa

Etapas de ensino padronizadas (creche ao ensino médio e EJA), com a etapa que contém cada uma.

- **Grão:** etapa
- **Área do painel / ciclo:** Todas (dimensão comum) / Todos
- **Fonte:** Calculada no próprio banco
- **Atualização:** fixa
- **Ligações:** etapa_id -> etapa_id dos fatos de educação

| Coluna | Tipo | Descrição |
|---|---|---|
| `etapa_id` | text | Etapa padronizada (infantil_creche, fundamental_anos_iniciais, medio, eja...). Liga com dim_etapa. Calculada pelo banco a partir da coluna original. |
| `etapa` | text | Nome da etapa para exibição. |
| `nivel_ensino` | text | Nível de ensino da etapa (Educação infantil, Ensino fundamental, Ensino médio, EJA). |
| `etapa_pai` | text | Etapa que contém esta (anos iniciais -> fundamental). |
| `agregada` | boolean | Verdadeiro quando a etapa soma outras (infantil, fundamental, eja, todas). |
| `ordem` | integer | Ordem de exibição. |
| `idade_referencia` | text | Idade de referência da etapa. |

### dim_municipio

Os 22 municípios do Acre, com regiões do IBGE e o núcleo regional da SEE.

- **Grão:** município
- **Área do painel / ciclo:** Todas (dimensão comum) / Todos
- **Fonte:** IBGE localidades + núcleo regional do Censo Escolar (raw: `ibge_municipios`)
- **Atualização:** eventual; período atual
- **Ligações:** cod_ibge -> cod_ibge dos fatos

| Coluna | Tipo | Descrição |
|---|---|---|
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `nome` | text | Nome do município. |
| `microrregiao` | text | Microrregião do IBGE. |
| `mesorregiao` | text | Mesorregião do IBGE. |
| `regiao_imediata` | text | Região geográfica imediata do IBGE. |
| `regiao_intermediaria` | text | Região geográfica intermediária do IBGE. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `co_orgao_regional` | text | Código do núcleo regional da SEE no Censo Escolar. |
| `regional` | text | Núcleo regional da SEE (Alto Acre, Baixo Acre, Purus, Tarauacá/Envira, Juruá). |

### dim_rede

Redes de ensino padronizadas (estadual, municipal, federal, privada e os recortes somados).

- **Grão:** rede
- **Área do painel / ciclo:** Todas (dimensão comum) / Todos
- **Fonte:** Calculada no próprio banco
- **Atualização:** fixa
- **Ligações:** rede_id -> rede_id dos fatos de educação

| Coluna | Tipo | Descrição |
|---|---|---|
| `rede_id` | text | Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original. |
| `rede` | text | Nome da rede para exibição. |
| `publica` | boolean | Verdadeiro para redes públicas; vazio no total. |
| `agregada` | boolean | Verdadeiro quando a linha soma outras redes (estadual_municipal, publica, total): não somar junto com as redes que ela contém. |
| `ordem` | integer | Ordem de exibição. |
| `descricao` | text | O que a rede contém. |

### dim_unidade_conservacao

Unidades de conservação no Acre (cadastro nacional do MMA).

- **Grão:** unidade de conservação
- **Área do painel / ciclo:** Contexto e intersetorial / 4
- **Fonte:** MMA - Cadastro Nacional de Unidades de Conservação (raw: `mma_uc_cadastro, mma_uc_poligono`)
- **Atualização:** eventual; período atual
- **Ligações:** nome_uc -> dim_escola_geo.unidade_conservacao_proxima

| Coluna | Tipo | Descrição |
|---|---|---|
| `cd_cnuc` | text | Código no Cadastro Nacional de Unidades de Conservação. |
| `nome_uc` | text | Nome da unidade de conservação. |
| `categoria` | text | Categoria (reserva extrativista, parque, floresta...). |
| `grupo` | text | Grupo: proteção integral ou uso sustentável. |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `orgao_gestor` | text | Órgão gestor. |
| `uf` | text | UF. |
| `municipios` | text | Municípios abrangidos. |
| `ano_criacao` | integer | Ano de criação. |
| `area_ha` | numeric | Área em hectares. |
| `plano_manejo` | text | Tem plano de manejo. |
| `conselho_gestor` | text | Tem conselho gestor. |
| `situacao` | text | Situação no cadastro. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_alfabetizacao

Indicador Criança Alfabetizada (CNCA): % de alunos alfabetizados no 2º ano, distribuição por nível e metas até 2030.

- **Grão:** ano x nível x rede x (município ou estado)
- **Área do painel / ciclo:** Fluxo e aprendizagem; Visão executiva / 2
- **Fonte:** Inep Avaliação da Alfabetização (raw: `inep_alfabetizacao, inep_alfabetizacao_metas`)
- **Atualização:** anual; período 2024 em diante
- **Ligações:** cod_ibge -> dim_municipio; rede_id -> dim_rede; etapa_id -> dim_etapa

| Coluna | Tipo | Descrição |
|---|---|---|
| `ano` | integer | Ano de referência do dado. |
| `nivel` | text | Nível geográfico da linha: escola, municipio ou estado. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `nome` | text | Nome do município ou do estado. |
| `id_rede` | integer | Código da rede no arquivo do Inep. |
| `rede` | text | Rede de ensino como publicada pela fonte (Estadual, Municipal, Federal, Privada, Pública, Total). Para filtrar e cruzar tabelas, use rede_id. |
| `pct_alfabetizados` | numeric | % de alunos alfabetizados (743 pontos ou mais na escala Saeb). |
| `proficiencia_lp` | numeric | Proficiência média em língua portuguesa (avaliação estadual equalizada com o Saeb). |
| `pct_nivel_0` | numeric | % de alunos abaixo do nível 1. |
| `pct_nivel_1` | numeric | % de alunos no nível 1. |
| `pct_nivel_2` | numeric | % de alunos no nível 2. |
| `pct_nivel_3` | numeric | % de alunos no nível 3. |
| `pct_nivel_4` | numeric | % de alunos no nível 4. |
| `pct_nivel_5` | numeric | % de alunos no nível 5. |
| `pct_nivel_6` | numeric | % de alunos no nível 6. |
| `pct_nivel_7` | numeric | % de alunos no nível 7. |
| `pct_nivel_8` | numeric | % de alunos no nível 8. |
| `meta_ano` | numeric | Meta de % de alfabetizados para o ano. |
| `meta_2030` | numeric | Meta de % de alfabetizados para 2030. |
| `nivel_alfabetizacao_municipio` | integer | Faixa de alfabetização em que o município foi classificado. |
| `pct_avaliados` | numeric | % de alunos avaliados. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `rede_id` | text | Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |
| `etapa_id` | text | Etapa padronizada (infantil_creche, fundamental_anos_iniciais, medio, eja...). Liga com dim_etapa. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |

### fato_beneficio_social

Benefícios sociais pagos por município e mês (Bolsa Família, BPC e outros).

- **Grão:** programa x município x mês
- **Área do painel / ciclo:** Contexto e intersetorial / 4
- **Fonte:** CGU - Portal da Transparência (benefícios) (raw: `cgu_beneficio_municipio`)
- **Atualização:** mensal; período 2013 em diante
- **Ligações:** cod_ibge -> dim_municipio; competencia -> dim_calendario

| Coluna | Tipo | Descrição |
|---|---|---|
| `programa` | text | Programa ao qual o valor pertence. |
| `politica` | text | Série contínua dos programas de renda (Bolsa Família -> Auxílio Brasil -> Novo Bolsa Família); use esta coluna para séries longas. |
| `competencia` | date | Mês de referência como data (primeiro dia do mês). |
| `ano` | integer | Ano de referência do dado. |
| `mes` | integer | Mês de referência (1 a 12). |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `valor` | numeric(16,2) | Valor pago no mês (R$). |
| `beneficiarios` | integer | Quantidade de beneficiários no mês (não somar entre meses). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_censo_escola

Censo Escolar por escola e ano: matrículas por etapa e turno, docentes, turmas, infraestrutura, acessibilidade, tecnologia, transporte, profissionais e regularização (144 colunas).

- **Grão:** escola x ano
- **Área do painel / ciclo:** Rede e oferta; Infraestrutura; Visão executiva / 1 e 2
- **Fonte:** Inep Censo Escolar (microdados) (raw: `inep_censo_escola`)
- **Atualização:** anual; período 2010 a 2025
- **Ligações:** co_entidade -> dim_escola; cod_ibge -> dim_municipio; ano -> dim_ano; rede_id -> dim_rede

| Coluna | Tipo | Descrição |
|---|---|---|
| `ano` | bigint | Ano de referência do dado. |
| `co_entidade` | bigint | Código Inep da escola. Liga com dim_escola e dim_escola_geo. |
| `no_entidade` | text | Nome da escola no ano. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `dependencia` | text | Dependência administrativa (rede) como publicada pela fonte. Para filtrar e cruzar tabelas, use rede_id. |
| `localizacao` | text | Localização: Urbana, Rural ou Total. |
| `tp_localizacao_diferenciada` | integer | Localização diferenciada: área de assentamento, terra indígena, área remanescente de quilombo ou não se aplica. |
| `situacao_funcionamento` | text | Situação de funcionamento no ano (em atividade, paralisada, extinta). |
| `qt_mat_bas` | integer | Matrículas na educação básica. |
| `qt_mat_inf` | integer | Matrículas na educação infantil. |
| `qt_mat_fund` | integer | Matrículas no ensino fundamental. |
| `qt_mat_fund_ai` | integer | Matrículas nos anos iniciais do ensino fundamental. |
| `qt_mat_fund_af` | integer | Matrículas nos anos finais do ensino fundamental. |
| `qt_mat_med` | integer | Matrículas no ensino médio. |
| `qt_mat_prof` | integer | Matrículas na educação profissional. |
| `qt_mat_eja` | integer | Matrículas na EJA. |
| `qt_mat_esp` | integer | Matrículas da educação especial. |
| `qt_doc_bas` | integer | Docentes da educação básica (pessoas, sem repetir). |
| `qt_tur_bas` | integer | Turmas da educação básica. |
| `in_internet` | boolean | Tem internet. |
| `in_biblioteca` | boolean | Tem biblioteca. |
| `in_biblioteca_sala_leitura` | boolean | Tem biblioteca ou sala de leitura. |
| `in_laboratorio_informatica` | boolean | Tem laboratório de informática. |
| `in_quadra_esportes` | boolean | Tem quadra de esportes. |
| `in_alimentacao` | boolean | Oferece alimentação escolar. |
| `in_banheiro` | boolean | Tem banheiro. |
| `in_energia_inexistente` | boolean | Não tem energia elétrica. |
| `in_agua_inexistente` | boolean | Não tem abastecimento de água. |
| `in_esgoto_inexistente` | boolean | Não tem esgotamento sanitário. |
| `in_acessibilidade_inexistente` | boolean | Não tem nenhum recurso de acessibilidade. |
| `qt_mat_esp_cc` | integer | Matrículas da educação especial em classes comuns (inclusão). |
| `qt_mat_esp_ce` | integer | Matrículas da educação especial em classes exclusivas. |
| `qt_doc_esp` | integer | Docentes da educação especial. |
| `qt_tur_esp` | integer | Turmas da educação especial. |
| `in_sala_atendimento_especial` | boolean | Tem sala de recursos multifuncionais (atendimento educacional especializado). |
| `tp_aee` | integer | Oferta de atendimento educacional especializado: 0 não oferece, 1 não exclusivo, 2 exclusivo. |
| `in_banheiro_pne` | boolean | Tem banheiro acessível para pessoa com deficiência. |
| `in_acessibilidade_rampas` | boolean | Tem rampas. |
| `in_acessibilidade_corrimao` | boolean | Tem corrimão e guarda-corpos. |
| `in_acessibilidade_elevador` | boolean | Tem elevador. |
| `in_acessibilidade_pisos_tateis` | boolean | Tem pisos táteis. |
| `in_acessibilidade_vao_livre` | boolean | Tem vão livre (portas com largura mínima). |
| `in_acessibilidade_sinal_sonoro` | boolean | Tem sinalização sonora. |
| `in_acessibilidade_sinal_tatil` | boolean | Tem sinalização tátil. |
| `in_acessibilidade_sinal_visual` | boolean | Tem sinalização visual. |
| `qt_salas_utilizadas_acessiveis` | integer | Salas de aula acessíveis. |
| `in_material_ped_edu_esp` | boolean | Tem material pedagógico para a educação especial. |
| `qt_prof_trad_libras` | integer | Tradutores e intérpretes de Libras. |
| `qt_prof_revisor_braille` | integer | Revisores de Braille. |
| `qt_prof_administrativos` | integer | Profissionais administrativos. |
| `qt_prof_servicos_gerais` | integer | Profissionais de serviços gerais. |
| `qt_prof_bibliotecario` | integer | Bibliotecários e auxiliares de biblioteca. |
| `qt_prof_saude` | integer | Profissionais de saúde. |
| `qt_prof_coordenador` | integer | Coordenadores de turno ou disciplinares. |
| `qt_prof_fonaudiologo` | integer | Fonoaudiólogos. |
| `qt_prof_nutricionista` | integer | Nutricionistas. |
| `qt_prof_psicologo` | integer | Psicólogos. |
| `qt_prof_alimentacao` | integer | Profissionais da alimentação escolar (merendeiras, cozinheiras). |
| `qt_prof_pedagogia` | integer | Profissionais de apoio pedagógico (pedagogos, coordenadores pedagógicos). |
| `qt_prof_secretario` | integer | Secretários escolares. |
| `qt_prof_seguranca` | integer | Profissionais de segurança, guardas e vigias. |
| `qt_prof_monitores` | integer | Monitores de atividades complementares. |
| `qt_prof_gestao` | integer | Profissionais de gestão escolar (diretor, vice). |
| `qt_prof_assist_social` | integer | Assistentes sociais. |
| `in_agua_potavel` | boolean | Fornece água potável para consumo. |
| `in_agua_rede_publica` | boolean | Abastecimento de água pela rede pública. |
| `in_agua_poco_artesiano` | boolean | Abastecimento de água por poço artesiano. |
| `in_agua_cacimba` | boolean | Abastecimento de água por cacimba, cisterna ou poço. |
| `in_agua_fonte_rio` | boolean | Abastecimento de água de fonte, rio, igarapé ou riacho. |
| `in_energia_rede_publica` | boolean | Energia elétrica da rede pública. |
| `in_energia_gerador_fossil` | boolean | Energia de gerador a combustível fóssil. |
| `in_energia_renovavel` | boolean | Energia de fontes renováveis (solar, eólica...). |
| `in_esgoto_rede_publica` | boolean | Esgoto na rede pública. |
| `in_esgoto_fossa_septica` | boolean | Esgoto em fossa séptica. |
| `in_esgoto_fossa_comum` | boolean | Esgoto em fossa rudimentar ou comum. |
| `in_lixo_servico_coleta` | boolean | Lixo recolhido por serviço de coleta. |
| `in_lixo_queima` | boolean | Lixo queimado. |
| `in_lixo_enterra` | boolean | Lixo enterrado. |
| `in_cozinha` | boolean | Tem cozinha. |
| `in_refeitorio` | boolean | Tem refeitório. |
| `in_despensa` | boolean | Tem despensa. |
| `in_sala_diretoria` | boolean | Tem sala de diretoria. |
| `in_sala_professor` | boolean | Tem sala de professores. |
| `in_sala_leitura` | boolean | Tem sala de leitura. |
| `in_laboratorio_ciencias` | boolean | Tem laboratório de ciências. |
| `in_quadra_esportes_coberta` | boolean | Tem quadra de esportes coberta. |
| `in_patio_coberto` | boolean | Tem pátio coberto. |
| `in_area_verde` | boolean | Tem área verde. |
| `in_banheiro_funcionarios` | boolean | Tem banheiro exclusivo para funcionários. |
| `qt_salas_utilizadas` | integer | Salas de aula utilizadas. |
| `qt_salas_utiliza_climatizadas` | integer | Salas de aula climatizadas. |
| `qt_salas_utilizadas_fora` | integer | Salas de aula utilizadas fora do prédio escolar. |
| `in_local_func_predio_escolar` | boolean | Funciona em prédio escolar. |
| `in_local_func_galpao` | boolean | Funciona em galpão, rancho, paiol ou barracão. |
| `in_predio_compartilhado` | boolean | Prédio compartilhado com outra escola. |
| `in_internet_alunos` | boolean | Internet disponível para uso dos alunos. |
| `in_internet_aprendizagem` | boolean | Internet usada nos processos de ensino e aprendizagem. |
| `in_internet_administrativo` | boolean | Internet usada para fins administrativos. |
| `in_banda_larga` | boolean | Tem internet banda larga. |
| `qt_desktop_aluno` | integer | Computadores de mesa para uso dos alunos. |
| `qt_comp_portatil_aluno` | integer | Computadores portáteis para uso dos alunos. |
| `qt_tablet_aluno` | integer | Tablets para uso dos alunos. |
| `qt_equip_multimidia` | integer | Projetores multimídia. |
| `in_orgao_conselho_escolar` | boolean | Tem conselho escolar. |
| `in_orgao_gremio_estudantil` | boolean | Tem grêmio estudantil. |
| `in_educacao_indigena` | boolean | Oferece educação escolar indígena. |
| `tp_indigena_lingua` | integer | Língua de ensino na educação indígena (código do Inep: indígena, portuguesa ou ambas). |
| `in_material_ped_indigena` | boolean | Tem material pedagógico para a educação indígena. |
| `qt_mat_bas_indigena` | integer | Matrículas de alunos indígenas na educação básica. |
| `qt_transp_publico` | integer | Alunos que usam transporte escolar público. |
| `qt_transp_resp_est` | integer | Alunos que usam transporte escolar de responsabilidade do Estado. |
| `qt_transp_resp_mun` | integer | Alunos que usam transporte escolar de responsabilidade do município. |
| `co_orgao_regional` | text | Código do núcleo regional da SEE. |
| `regional` | text | Núcleo regional da SEE. |
| `qt_mat_bas_d` | integer | Matrículas da educação básica no turno diurno. |
| `qt_mat_bas_n` | integer | Matrículas da educação básica no turno noturno. |
| `qt_mat_med_d` | integer | Matrículas do ensino médio no turno diurno. |
| `qt_mat_med_n` | integer | Matrículas do ensino médio no turno noturno. |
| `qt_mat_eja_n` | integer | Matrículas da EJA no turno noturno. |
| `qt_mat_bas_int` | integer | Matrículas da educação básica em tempo integral. |
| `qt_mat_inf_int` | integer | Matrículas da educação infantil em tempo integral. |
| `qt_mat_fund_int` | integer | Matrículas do ensino fundamental em tempo integral. |
| `qt_mat_fund_ai_int` | integer | Matrículas dos anos iniciais em tempo integral. |
| `qt_mat_fund_af_int` | integer | Matrículas dos anos finais em tempo integral. |
| `qt_mat_med_int` | integer | Matrículas do ensino médio em tempo integral. |
| `qt_tur_bas_int` | integer | Turmas da educação básica em tempo integral. |
| `qt_doc_bas_vinculo_concur` | integer | Docentes concursados ou efetivos. |
| `qt_doc_bas_vinculo_contra` | integer | Docentes com contrato temporário. |
| `qt_doc_bas_vinculo_clt` | integer | Docentes com contrato CLT. |
| `qt_doc_bas_vinculo_terceir` | integer | Docentes com contrato terceirizado. |
| `qt_doc_bas_esco_ef` | integer | Docentes com escolaridade até o ensino fundamental. |
| `qt_doc_bas_esco_em` | integer | Docentes com ensino médio. |
| `qt_doc_bas_esco_sup_grad` | integer | Docentes com curso superior. |
| `qt_doc_bas_esco_sup_grad_licen` | integer | Docentes com licenciatura. |
| `qt_doc_bas_esco_sup_pos_espec` | integer | Docentes com especialização. |
| `qt_doc_bas_esco_sup_pos_mestra` | integer | Docentes com mestrado. |
| `qt_doc_bas_esco_sup_pos_douto` | integer | Docentes com doutorado. |
| `qt_doc_bas_apoio_pcd` | integer | Profissionais de apoio escolar para alunos com deficiência. |
| `tp_regulamentacao` | integer | Código da regulamentação da escola no conselho de educação. |
| `regulamentacao` | text | Regulamentação no conselho de educação: sim, não ou em tramitação. |
| `tp_ocupacao_predio_escolar` | integer | Código da forma de ocupação do prédio. |
| `ocupacao_predio` | text | Forma de ocupação do prédio: próprio, alugado ou cedido. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `rede_id` | text | Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |

### fato_cgu_convenio

Convênios e contratos de repasse do MEC e do FNDE com convenentes no Acre (origem Transferegov, publicados pela CGU).

- **Grão:** convênio
- **Área do painel / ciclo:** Financiamento e execução / 3a
- **Fonte:** CGU - API do Portal da Transparência (raw: `cgu_convenios`)
- **Atualização:** contínua; período início de vigência de 2006 em diante
- **Ligações:** cod_ibge -> dim_municipio

| Coluna | Tipo | Descrição |
|---|---|---|
| `id` | bigint | Identificador do convênio na CGU. |
| `numero` | text | Número do convênio. |
| `objeto` | text | Objeto (descrição do que foi contratado, comprado ou pactuado). |
| `situacao` | text | Situação do registro segundo a fonte. |
| `tipo_instrumento` | text | Tipo de instrumento (convênio, contrato de repasse, termo de compromisso). |
| `data_inicio_vigencia` | date | Início da vigência. |
| `data_final_vigencia` | date | Fim da vigência. |
| `ano_inicio_vigencia` | integer | Ano de início da vigência. |
| `data_publicacao` | date | Data de publicação na fonte. |
| `data_ultima_liberacao` | date | Data da última liberação de recursos. |
| `data_conclusao` | date | Data de conclusão. |
| `convenente_nome` | text | Convenente (quem recebe). |
| `convenente_cnpj` | text | CNPJ do convenente. |
| `convenente_tipo` | text | Tipo do convenente. |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `orgao_sigla` | text | Sigla do órgão concedente. |
| `orgao_nome` | text | Órgão concedente (MEC, FNDE). |
| `unidade_gestora` | text | Unidade gestora concedente. |
| `funcao` | text | Função orçamentária. |
| `subfuncao` | text | Subfunção orçamentária. |
| `numero_processo` | text | Número do processo. |
| `valor` | numeric(16,2) | Valor total do convênio (R$). |
| `valor_liberado` | numeric(16,2) | Valor já liberado (R$). |
| `valor_contrapartida` | numeric(16,2) | Contrapartida do convenente (R$). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_cgu_emenda

Emendas parlamentares federais com gasto no Acre: empenhado, liquidado, pago e restos a pagar.

- **Grão:** emenda
- **Área do painel / ciclo:** Financiamento e execução / 3a
- **Fonte:** CGU - API do Portal da Transparência (raw: `cgu_emendas`)
- **Atualização:** contínua; período 2014 em diante
- **Ligações:** cod_ibge -> dim_municipio; ano -> dim_ano

| Coluna | Tipo | Descrição |
|---|---|---|
| `codigo_emenda` | text | Código da emenda. |
| `ano` | integer | Ano de referência do dado. |
| `tipo_emenda` | text | Tipo (individual, de bancada, de comissão, de relator). |
| `autor` | text | Autor da emenda. |
| `numero_emenda` | text | Número da emenda. |
| `localidade_gasto` | text | Localidade do gasto declarada. |
| `abrangencia` | text | Abrangência: municipal, estadual ou nacional. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `funcao` | text | Função orçamentária. |
| `subfuncao` | text | Subfunção orçamentária. |
| `valor_empenhado` | numeric(16,2) | Valor empenhado (R$). |
| `valor_liquidado` | numeric(16,2) | Valor liquidado (R$). |
| `valor_pago` | numeric(16,2) | Valor pago (R$). |
| `valor_resto_inscrito` | numeric(16,2) | Restos a pagar inscritos (R$). |
| `valor_resto_cancelado` | numeric(16,2) | Restos a pagar cancelados (R$). |
| `valor_resto_pago` | numeric(16,2) | Restos a pagar pagos (R$). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_compra_educacao

Contratações (compras) de educação publicadas no PNCP no Acre, por unidade de educação ou por objeto de educação.

- **Grão:** contratação
- **Área do painel / ciclo:** Obras, compras e contratos / 3b
- **Fonte:** PNCP - API de consulta (raw: `pncp_contratacoes_educacao`)
- **Atualização:** contínua; período 2022 em diante
- **Ligações:** cod_ibge -> dim_municipio; numero_controle_pncp -> fato_contrato_educacao.numero_controle_pncp_compra

| Coluna | Tipo | Descrição |
|---|---|---|
| `numero_controle_pncp` | text | Número de controle da contratação no PNCP. |
| `ano_compra` | integer | Ano da contratação. |
| `data_publicacao` | date | Data de publicação na fonte. |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `orgao_cnpj` | text | CNPJ do órgão (só dígitos). |
| `orgao` | text | Órgão responsável. |
| `unidade` | text | Unidade administrativa do órgão. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `modalidade` | text | Modalidade (pregão eletrônico, dispensa, inexigibilidade...). |
| `situacao` | text | Situação da contratação no PNCP. |
| `objeto` | text | Objeto (descrição do que foi contratado, comprado ou pactuado). |
| `registro_de_precos` | boolean | É registro de preços (valor é teto, não gasto). |
| `valor_estimado` | numeric(18,2) | Valor total estimado (R$). |
| `valor_homologado` | numeric(18,2) | Valor total homologado (R$). |
| `link` | text | Endereço do registro na fonte original. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `criterio` | text | Por que entrou: unidade (órgão de educação) ou objeto (compra de educação de outro órgão). |

### fato_conectividade_municipio

Densidade de acessos de banda larga fixa e telefonia móvel por 100 habitantes, por município e mês.

- **Grão:** serviço x município x mês
- **Área do painel / ciclo:** Infraestrutura; Contexto e intersetorial / 2
- **Fonte:** Anatel (raw: `anatel_densidade`)
- **Atualização:** mensal; período 2005 em diante
- **Ligações:** cod_ibge -> dim_municipio

| Coluna | Tipo | Descrição |
|---|---|---|
| `servico` | text | Serviço: banda larga fixa ou telefonia móvel. |
| `nivel` | text | Nível geográfico: UF ou Municipio. |
| `cod_ibge` | bigint | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `competencia` | date | Mês de referência como data (primeiro dia do mês). |
| `ano` | integer | Ano de referência do dado. |
| `mes` | integer | Mês de referência (1 a 12). |
| `densidade` | numeric | Acessos por 100 habitantes. |
| `valor_suspeito` | boolean | Mês com valor claramente errado na série da Anatel (excluir das médias). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_contrato_educacao

Contratos publicados no PNCP pelas unidades de educação do Acre (SEE, IEPTEC, IFAC, Secretaria Municipal de Educação de Rio Branco).

- **Grão:** contrato
- **Área do painel / ciclo:** Obras, compras e contratos / 3b
- **Fonte:** PNCP - API de consulta (contratos) (raw: `pncp_contratos_educacao`)
- **Atualização:** contínua; período 2023 em diante
- **Ligações:** numero_controle_pncp_compra -> fato_compra_educacao; cod_ibge -> dim_municipio

| Coluna | Tipo | Descrição |
|---|---|---|
| `numero_controle_pncp` | text | Número de controle do contrato no PNCP. |
| `numero_controle_pncp_compra` | text | Contratação de origem no PNCP (liga com fato_compra_educacao). |
| `numero_controle_pncp_ata` | text | Ata de registro de preços de origem, quando houver. |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `orgao_cnpj` | text | CNPJ do órgão (só dígitos). |
| `orgao` | text | Órgão responsável. |
| `unidade_codigo` | text | Código da unidade administrativa no PNCP (14 = SEE no CNPJ do Estado do Acre). |
| `unidade` | text | Unidade administrativa do órgão. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `ano_contrato` | integer | Ano do contrato. |
| `numero_contrato` | text | Número do contrato como publicado. |
| `contrato_numero_ano` | text | Número/ano do contrato (69/2026). |
| `processo` | text | Processo (SEI) do contrato. |
| `tipo_contrato` | text | Tipo: contrato (termo inicial), empenho, carta-contrato... |
| `categoria` | text | Categoria do processo: compras, serviços, obras... |
| `objeto` | text | Objeto (descrição do que foi contratado, comprado ou pactuado). |
| `fornecedor_documento` | text | CNPJ do fornecedor; CPF mascarado (***.456.789-**) quando pessoa física. |
| `fornecedor_nome` | text | Nome ou razão social do fornecedor. |
| `fornecedor_tipo` | text | Pessoa jurídica, pessoa física ou estrangeira. |
| `valor_inicial` | numeric(18,2) | Valor inicial do contrato (R$). |
| `valor_global` | numeric(18,2) | Valor global do contrato (R$). |
| `valor_acumulado` | numeric(18,2) | Valor acumulado com aditivos (R$). |
| `data_assinatura` | date | Data de assinatura. |
| `vigencia_inicio` | date | Início da vigência. |
| `vigencia_fim` | date | Fim da vigência. |
| `situacao` | text | Vigente, Encerrado ou A iniciar, pela vigência na data da carga. |
| `data_publicacao` | date | Data de publicação na fonte. |
| `numero_retificacao` | integer | Quantas vezes a publicação foi retificada. |
| `link` | text | Endereço do registro na fonte original. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_despesa_estado_educacao

Despesas do Estado do Acre com educação (SEE, Fundeb, educação profissional) por empenho: empenhado, liquidado e pago, credor, elemento e fonte.

- **Grão:** empenho
- **Área do painel / ciclo:** Financiamento e execução; Obras, compras e contratos / 3a
- **Fonte:** Portal da Transparência do Acre (exportação manual de CSV) (raw: `transparencia_ac_despesas`)
- **Atualização:** manual (exportação periódica); período 2010 em diante
- **Ligações:** ano -> dim_ano

| Coluna | Tipo | Descrição |
|---|---|---|
| `ano` | integer | Ano de referência do dado. |
| `orgao` | text | Órgão como publicado no Portal da Transparência do Acre. |
| `numero_empenho` | text | Número da nota de empenho. |
| `data_empenho` | date | Data do empenho. |
| `credor` | text | Nome do credor. |
| `credor_documento` | text | CNPJ ou CPF do credor como publicado (CPF mascarado pelo Portal). |
| `tipo_credor` | text | Tipo do credor (pessoa física ou jurídica). |
| `classe_credor` | text | Classe do credor no Portal. |
| `elemento_codigo` | text | Código do elemento de despesa. |
| `elemento` | text | Elemento de despesa (material de consumo, locação, obras...). |
| `fonte` | text | Fonte de recurso. |
| `funcao` | text | Função orçamentária. |
| `subfuncao_codigo` | text | Código da subfunção. |
| `subfuncao` | text | Subfunção orçamentária. |
| `historico` | text | Histórico do empenho (texto livre; cita contrato, processo e objeto). |
| `valor_empenhado` | numeric(18,2) | Valor empenhado (R$). |
| `valor_liquidado` | numeric(18,2) | Valor liquidado (R$). |
| `valor_pago` | numeric(18,2) | Valor pago (R$). |
| `arquivo_origem` | text | Arquivo da fonte de onde a linha foi lida (rastreabilidade). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `orgao_padronizado` | text | Órgão com o nome padronizado (SEE, Fundeb, IEPTEC...). |

### fato_escola_conectividade

Conectividade de cada escola pública (MEC Escolas Conectadas): energia, internet, Wi-Fi, velocidade adequada e as políticas federal e estadual que atendem a escola.

- **Grão:** escola
- **Área do painel / ciclo:** Infraestrutura / 2
- **Fonte:** MEC - Escolas Conectadas (raw: `mec_escolas_conectadas`)
- **Atualização:** mensal; período atual
- **Ligações:** co_entidade -> dim_escola; cod_ibge -> dim_municipio; rede_id -> dim_rede

| Coluna | Tipo | Descrição |
|---|---|---|
| `co_entidade` | bigint | Código Inep da escola. Liga com dim_escola e dim_escola_geo. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `nome` | text | Nome da escola. |
| `dependencia` | text | Dependência administrativa (rede) como publicada pela fonte. Para filtrar e cruzar tabelas, use rede_id. |
| `inec_nivel` | integer | Nível do Indicador de Escola Conectada (INEC), de 0 a 5; 4 e 5 = conectada adequadamente. |
| `conectada_adequada` | boolean | A escola tem conectividade adequada para uso pedagógico (critério do MEC). |
| `energia_situacao` | text | Situação da energia elétrica na escola. |
| `internet_situacao` | text | Situação da internet (velocidade adequada ou não). |
| `wifi_situacao` | text | Situação da rede Wi-Fi. |
| `diligencia_velocidade` | boolean | A velocidade declarada pela escola diverge da medida pelo medidor (diligência). |
| `tipo_tecnologia` | text | Tecnologia da internet: Terrestre, Satélite ou Sem informação. |
| `total_equipamentos` | integer | Computadores de mesa, tablets e portáteis da escola (Censo 2025). |
| `politica_federal` | text | Política federal que atende a escola (ex.: Aprender Conectado). |
| `servico_federal` | text | Serviço contratado pela política federal. |
| `status_federal` | text | Andamento da política federal na escola. |
| `previsao_federal` | text | Previsão de entrega da política federal. |
| `entrega_federal` | text | Data de entrega da política federal. |
| `fim_servico_federal` | text | Fim do serviço contratado pela política federal. |
| `politica_estadual` | text | Política estadual de conectividade que atende a escola (Lei 14.172/2021). |
| `servico_estadual` | text | Serviço contratado pela política estadual. |
| `status_estadual` | text | Andamento da política estadual na escola. |
| `piec_ciclo` | text | Ciclo do PIEC (Política de Inovação Educação Conectada) na escola. |
| `piec_pagamento` | text | Situação do pagamento do PIEC. |
| `piec_alocou_conectividade` | text | A escola alocou recurso do PIEC em conectividade. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `rede_id` | text | Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |

### fato_escola_queimada

Quantidade de focos de queimada a até 10 km de cada escola, por ano.

- **Grão:** escola x ano
- **Área do painel / ciclo:** Contexto e intersetorial; Infraestrutura / 4
- **Fonte:** INPE Queimadas cruzado com a coordenada das escolas (raw: `inpe_foco_queimada`)
- **Atualização:** anual (recalculada a cada carga); período 2010 em diante
- **Ligações:** co_entidade -> dim_escola; ano -> dim_ano

| Coluna | Tipo | Descrição |
|---|---|---|
| `co_entidade` | bigint | Código Inep da escola. Liga com dim_escola e dim_escola_geo. |
| `ano` | bigint | Ano de referência do dado. |
| `focos_10km` | bigint | Focos de queimada a até 10 km da escola no ano. |

### fato_foco_queimada

Focos de queimada detectados por satélite no Acre.

- **Grão:** foco de queimada
- **Área do painel / ciclo:** Contexto e intersetorial / 4
- **Fonte:** INPE - Programa Queimadas (raw: `inpe_foco_queimada`)
- **Atualização:** diária; período 2010 em diante
- **Ligações:** cod_ibge -> dim_municipio; data -> dim_calendario

| Coluna | Tipo | Descrição |
|---|---|---|
| `foco_id` | text | Identificador do foco no INPE. |
| `data_hora` | timestamp without time zone | Data e hora da detecção (UTC). |
| `data` | date | Data do registro. |
| `ano` | integer | Ano de referência do dado. |
| `mes` | integer | Mês de referência (1 a 12). |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `latitude` | double precision | Latitude em graus decimais (WGS 84). |
| `longitude` | double precision | Longitude em graus decimais (WGS 84). |
| `bioma` | text | Bioma. |
| `numero_dias_sem_chuva` | double precision | Dias sem chuva no local. |
| `risco_fogo` | double precision | Risco de fogo (0 a 1). |
| `frp` | double precision | Potência radiativa do fogo (MW). |
| `arquivo` | text | Arquivo da fonte de onde a linha foi lida (rastreabilidade). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_ibge_contexto

População, PIB e PIB per capita por município e estado.

- **Grão:** município ou estado x ano
- **Área do painel / ciclo:** Contexto e intersetorial; Visão executiva / 4
- **Fonte:** IBGE SIDRA (raw: `ibge_sidra`)
- **Atualização:** anual; período 2001 em diante
- **Ligações:** cod_ibge -> dim_municipio; ano -> dim_ano

| Coluna | Tipo | Descrição |
|---|---|---|
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `nivel` | text | Nível geográfico da linha: escola, municipio ou estado. |
| `ano` | integer | Ano de referência do dado. |
| `populacao` | bigint | População residente. |
| `fonte_populacao` | text | De onde vem a população: estimativa ou censo. Nesta tabela o estado tem cod_ibge = 12. |
| `pib_mil_reais` | numeric(18,2) | PIB a preços correntes (R$ mil). |
| `pib_per_capita` | numeric(14,2) | PIB per capita (R$). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_ideb

Ideb por escola, município e estado, com meta, notas Saeb (padronizada, matemática e português) e indicador de rendimento. As notas por escola são o Saeb por escola.

- **Grão:** edição x etapa x nível x rede x (escola, município ou estado)
- **Área do painel / ciclo:** Fluxo e aprendizagem; Visão executiva / 2
- **Fonte:** Inep Ideb (raw: `inep_ideb`)
- **Atualização:** bienal; período 2005 a 2025
- **Ligações:** co_entidade -> dim_escola; cod_ibge -> dim_municipio; rede_id -> dim_rede; etapa_id -> dim_etapa

| Coluna | Tipo | Descrição |
|---|---|---|
| `edicao` | integer | Edição (ano de aplicação) da avaliação ou do indicador. |
| `etapa` | text | Etapa de ensino como publicada pela fonte. Para filtrar e cruzar tabelas, use etapa_id. |
| `nivel` | text | Nível geográfico da linha: escola, municipio ou estado. |
| `ano` | integer | Ano de referência do dado. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `co_entidade` | bigint | Código Inep da escola. Liga com dim_escola e dim_escola_geo. |
| `rede` | text | Rede de ensino como publicada pela fonte (Estadual, Municipal, Federal, Privada, Pública, Total). Para filtrar e cruzar tabelas, use rede_id. |
| `ideb` | numeric(6,2) | Índice de Desenvolvimento da Educação Básica (0 a 10). |
| `meta` | numeric(6,2) | Meta do Ideb (até 2021). |
| `nota_saeb_padronizada` | numeric(8,4) | Nota média padronizada do Saeb (N), de 0 a 10. |
| `nota_matematica` | numeric(8,2) | Proficiência média em matemática no Saeb (por escola, quando nivel = escola). |
| `nota_portugues` | numeric(8,2) | Proficiência média em língua portuguesa no Saeb (por escola, quando nivel = escola). |
| `indicador_rendimento` | numeric(8,4) | Indicador de rendimento (P), de 0 a 1, a partir das taxas de aprovação. |
| `taxa_aprovacao` | numeric(6,2) | Taxa de aprovação da etapa (%). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `rede_id` | text | Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |
| `etapa_id` | text | Etapa padronizada (infantil_creche, fundamental_anos_iniciais, medio, eja...). Liga com dim_etapa. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |

### fato_inep_indicador

Indicadores educacionais do Inep em formato longo: rendimento (aprovação, reprovação, abandono), distorção idade-série, alunos por turma, horas-aula, formação, esforço e regularidade docente, complexidade de gestão, remuneração docente e taxa de não resposta.

- **Grão:** indicador x medida x etapa x rede x localização x ano x (escola, município ou estado)
- **Área do painel / ciclo:** Fluxo e aprendizagem; Rede e oferta / 2
- **Fonte:** Inep Indicadores Educacionais (raw: `inep_indicadores`)
- **Atualização:** anual; período 2010 a 2025
- **Ligações:** co_entidade -> dim_escola; cod_ibge -> dim_municipio; rede_id -> dim_rede; etapa_id -> dim_etapa

| Coluna | Tipo | Descrição |
|---|---|---|
| `indicador` | text | Indicador do Inep: rendimento, distorcao, alunos_turma, horas_aula, formacao_docente, complexidade_gestao, esforco_docente, regularidade_docente, docentes_superior, remuneracao_docente, nao_resposta. Sempre filtre indicador + medida + etapa + nivel + rede + localizacao. |
| `medida` | text | Medida dentro do indicador (taxa_aprovacao, taxa_reprovacao, taxa_abandono, taxa_distorcao_idade_serie, media_alunos_turma, afd_grupo_1 a 5...). |
| `etapa` | text | Etapa de ensino como publicada pela fonte. Para filtrar e cruzar tabelas, use etapa_id. |
| `nivel` | text | Nível geográfico da linha: escola, municipio ou estado. |
| `ano` | integer | Ano de referência do dado. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `co_entidade` | bigint | Código Inep da escola. Liga com dim_escola e dim_escola_geo. |
| `rede` | text | Rede de ensino como publicada pela fonte (Estadual, Municipal, Federal, Privada, Pública, Total). Para filtrar e cruzar tabelas, use rede_id. |
| `localizacao` | text | Localização: Urbana, Rural ou Total. |
| `valor` | numeric(12,4) | Valor do indicador (taxas em %). |
| `rotulo_origem` | text | Rótulo da coluna no arquivo do Inep (rastreabilidade). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `rede_id` | text | Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |
| `etapa_id` | text | Etapa padronizada (infantil_creche, fundamental_anos_iniciais, medio, eja...). Liga com dim_etapa. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |

### fato_inse_escola

Indicador de Nível Socioeconômico (INSE) das escolas que fizeram o Saeb.

- **Grão:** escola x edição
- **Área do painel / ciclo:** Fluxo e aprendizagem; Contexto e intersetorial / 2
- **Fonte:** Inep INSE (raw: `inep_inse_escola`)
- **Atualização:** bienal; período 2013 a 2023
- **Ligações:** co_entidade -> dim_escola; cod_ibge -> dim_municipio

| Coluna | Tipo | Descrição |
|---|---|---|
| `edicao` | text | Edição (ano de aplicação) da avaliação ou do indicador. |
| `ano` | bigint | Ano de referência do dado. |
| `metodologia` | text | Metodologia do INSE da edição (mudou em 2019). |
| `co_entidade` | bigint | Código Inep da escola. Liga com dim_escola e dim_escola_geo. |
| `no_escola` | text | Nome da escola. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `qtd_alunos_inse` | integer | Alunos com questionário válido para o cálculo. |
| `inse_valor` | numeric | Valor do INSE médio da escola. |
| `inse_classificacao` | text | Grupo do INSE (I a VI ou nível 1 a 8, conforme a metodologia). |
| `pc_nivel_1` | numeric | % de alunos no nível 1 do INSE. |
| `pc_nivel_2` | numeric | % de alunos no nível 2 do INSE. |
| `pc_nivel_3` | numeric | % de alunos no nível 3 do INSE. |
| `pc_nivel_4` | numeric | % de alunos no nível 4 do INSE. |
| `pc_nivel_5` | numeric | % de alunos no nível 5 do INSE. |
| `pc_nivel_6` | numeric | % de alunos no nível 6 do INSE. |
| `pc_nivel_7` | numeric | % de alunos no nível 7 do INSE. |
| `pc_nivel_8` | numeric | % de alunos no nível 8 do INSE. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_nascido_vivo

Nascidos vivos por município de residência e ano: mães adolescentes, pré-natal, baixo peso e prematuridade (projeção de demanda por creche).

- **Grão:** município x ano
- **Área do painel / ciclo:** Contexto e intersetorial / 4
- **Fonte:** DataSUS SINASC (raw: `sinasc_nascido_vivo`)
- **Atualização:** anual; período 2010 em diante
- **Ligações:** cod_ibge -> dim_municipio; ano -> dim_ano

| Coluna | Tipo | Descrição |
|---|---|---|
| `ano` | bigint | Ano de referência do dado. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `situacao` | text | Situação do dado no SINASC (definitivo ou preliminar). |
| `nascidos_vivos` | bigint | Nascidos vivos de mães residentes no município. |
| `maes_10_14` | bigint | Nascidos de mães de 10 a 14 anos. |
| `maes_15_19` | bigint | Nascidos de mães de 15 a 19 anos. |
| `pct_maes_adolescentes` | numeric | % de nascidos de mães de 10 a 19 anos. |
| `maes_adolescentes_ate_7_anos_estudo` | bigint | Nascidos de mães adolescentes com até 7 anos de estudo. |
| `prenatal_7_ou_mais` | bigint | Nascidos com 7 ou mais consultas de pré-natal. |
| `prenatal_nenhuma` | bigint | Nascidos sem nenhuma consulta de pré-natal. |
| `pct_prenatal_7_ou_mais` | numeric | % de nascidos com 7 ou mais consultas de pré-natal. |
| `baixo_peso` | bigint | Nascidos com menos de 2,5 kg. |
| `prematuros` | bigint | Nascidos com menos de 37 semanas de gestação. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_noticia_see

Notícias de educação do site da SEE e da Agência de Notícias do Acre (categoria Educação).

- **Grão:** notícia
- **Área do painel / ciclo:** Comunicação / 4
- **Fonte:** Site da SEE (RSS) e Agência de Notícias do Acre (API WordPress) (raw: `see_noticias, agencia_noticias`)
- **Atualização:** diária; período Agência desde 2008; SEE recente
- **Ligações:** link -> ponte_noticia_municipio

| Coluna | Tipo | Descrição |
|---|---|---|
| `link` | text | Endereço da notícia (chave). |
| `portal` | text | Portal: Secretaria de Educação ou Agência de Notícias do Acre. |
| `data` | date | Data de publicação. |
| `publicado_em` | timestamp with time zone | Data e hora de publicação. |
| `modificado_em` | timestamp with time zone | Data e hora da última edição. |
| `titulo` | text | Título. |
| `categorias` | text | Categorias da notícia no portal. |
| `tags` | text | Tags da notícia (só a Agência de Notícias publica). |
| `resumo` | text | Resumo. |
| `texto` | text | Texto completo, sem HTML. |
| `palavras` | integer | Número de palavras do texto. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_obra_educacao

Obras de educação no Acre cadastradas no ObrasGov.br (tipo Educação ou repassador MEC/FNDE), com coordenadas; obras que saíram da fonte continuam marcadas.

- **Grão:** obra (projeto de investimento)
- **Área do painel / ciclo:** Obras, compras e contratos / 3b
- **Fonte:** ObrasGov.br (API pública) (raw: `obrasgov_projeto_investimento (+ obrasgov_projetos, API antiga congelada)`)
- **Atualização:** semanal; período atual + removidas
- **Ligações:** cod_ibge -> dim_municipio

| Coluna | Tipo | Descrição |
|---|---|---|
| `id_unico` | text | Identificador único do projeto de investimento no ObrasGov. |
| `nome` | text | Nome da obra. |
| `descricao` | text | Descrição da obra. |
| `situacao` | text | Situação: Cadastrada, Em execução, Concluída, Inacabada, Paralisada, Cancelada. |
| `especie` | text | Espécie da intervenção: construção, reforma, ampliação... |
| `natureza` | text | Natureza da intervenção. |
| `tipo` | text | Tipo do eixo (Educação...). |
| `subtipo` | text | Subtipo (creche, escola, quadra...). |
| `executor` | text | Órgão executor. |
| `repassador` | text | Órgão repassador (MEC, FNDE...). |
| `cod_ibge` | integer | Município da obra (inferido do executor ou do texto; vazio quando não identificado). |
| `data_inicial_prevista` | date | Início previsto. |
| `data_final_prevista` | date | Término previsto. |
| `data_inicial_efetiva` | date | Início efetivo. |
| `data_final_efetiva` | date | Término efetivo. |
| `data_situacao` | date | Data da situação (só nas obras da API antiga). |
| `data_cadastro` | date | Data de cadastro no ObrasGov. |
| `valor_previsto` | numeric(18,2) | Investimento previsto (R$). |
| `latitude` | numeric | Latitude em graus decimais (WGS 84). |
| `longitude` | numeric | Longitude em graus decimais (WGS 84). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `removida_da_fonte` | boolean | A obra saiu do ObrasGov (fica na tabela com a última versão guardada). |
| `removida_em` | date | Data em que a obra saiu do ObrasGov. |

### fato_pnd

Prova Nacional Docente: inscritos, presença e notas dos candidatos a professor que fizeram a prova no Acre, por área.

- **Grão:** ano x município da prova x área x tipo de inscrição
- **Área do painel / ciclo:** Fluxo e aprendizagem / 2
- **Fonte:** Inep Prova Nacional Docente (microdados) (raw: `inep_pnd`)
- **Atualização:** anual; período 2025 em diante
- **Ligações:** cod_ibge -> dim_municipio

| Coluna | Tipo | Descrição |
|---|---|---|
| `ano` | integer | Ano de referência do dado. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `co_area` | integer | Código da área (licenciatura) da prova. |
| `area` | text | Área (licenciatura) da prova. |
| `tp_inscricao` | integer | Código do tipo de inscrição. |
| `tipo_inscricao` | text | Tipo de inscrição: Concluinte Enade, Demais participantes ou Concluinte Enade em outra área. |
| `inscritos` | bigint | Inscritos. |
| `presentes_validos` | bigint | Presentes com prova válida. |
| `ausentes` | bigint | Ausentes. |
| `eliminados_ou_desconsiderados` | bigint | Eliminados ou com prova desconsiderada. |
| `soma_proficiencia` | numeric | Soma das proficiências (para médias ponderadas entre recortes). |
| `soma_nt_obj` | numeric | Soma das notas da parte objetiva. |
| `soma_nt_dis` | numeric | Soma das notas da parte discursiva. |
| `soma_nt_ger` | numeric | Soma das notas gerais. |
| `proficiencia_media` | numeric | Proficiência média. |
| `nt_obj_media` | numeric | Nota média da parte objetiva. |
| `nt_dis_media` | numeric | Nota média da parte discursiva. |
| `nt_ger_media` | numeric | Nota geral média. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_populacao_idade_escolar

População residente por faixa de idade escolar (Censos Demográficos 2010 e 2022), denominador das taxas de atendimento.

- **Grão:** município x faixa de idade
- **Área do painel / ciclo:** Rede e oferta / 1
- **Fonte:** IBGE SIDRA (Censos Demográficos) (raw: `ibge_sidra`)
- **Atualização:** decenal (Censo Demográfico); período 2010 e 2022
- **Ligações:** cod_ibge -> dim_municipio; etapa_id -> dim_etapa

| Coluna | Tipo | Descrição |
|---|---|---|
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `nivel` | text | Nível geográfico da linha: escola, municipio ou estado. |
| `ano_censo` | integer | Ano do Censo Demográfico (2010 ou 2022). |
| `faixa` | text | Faixa de idade (ex.: 0 a 3 anos). |
| `idade_min` | integer | Idade inicial da faixa. |
| `idade_max` | integer | Idade final da faixa. |
| `etapa_ref` | text | Etapa de ensino de referência para a faixa de idade (Creche, Pré-escola...). |
| `populacao` | bigint | População residente. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `etapa_id` | text | Etapa padronizada (infantil_creche, fundamental_anos_iniciais, medio, eja...). Liga com dim_etapa. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |

### fato_saeb

Resultados do Saeb em formato longo: proficiência média e distribuição por nível da escala, por série e disciplina.

- **Grão:** edição x nível x rede x localização x série x disciplina x medida
- **Área do painel / ciclo:** Fluxo e aprendizagem / 2
- **Fonte:** Inep Saeb (planilhas de resultados) (raw: `inep_saeb_resultados`)
- **Atualização:** bienal; período 2017 a 2025
- **Ligações:** cod_ibge -> dim_municipio; rede_id -> dim_rede; etapa_id -> dim_etapa

| Coluna | Tipo | Descrição |
|---|---|---|
| `edicao` | integer | Edição (ano de aplicação) da avaliação ou do indicador. |
| `nivel` | text | Nível geográfico da linha: escola, municipio ou estado. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `dependencia` | text | Dependência administrativa (rede) como publicada pela fonte. Para filtrar e cruzar tabelas, use rede_id. |
| `localizacao` | text | Localização: Urbana, Rural ou Total. |
| `area` | text | Recorte geográfico do estado: Total, Capital ou Interior (só nas linhas do estado). |
| `serie_cod` | text | Código da série (2, 5, 9, 12, 13, 14). |
| `serie` | text | Série avaliada (2º ano EF, 5º ano EF, 9º ano EF, ensino médio). |
| `disciplina` | text | Disciplina: língua portuguesa ou matemática. |
| `medida` | text | Medida: media (proficiência média) ou nivel_N (% de alunos no nível N da escala). |
| `nivel_escala` | integer | Nível da escala de proficiência, quando a medida é nivel_N. |
| `valor` | numeric(10,2) | Proficiência média ou % de alunos no nível. |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |
| `rede_id` | text | Rede padronizada (estadual, municipal, federal, privada, estadual_municipal, publica, total). Liga com dim_rede. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |
| `etapa_id` | text | Etapa padronizada (infantil_creche, fundamental_anos_iniciais, medio, eja...). Liga com dim_etapa. Calculada pelo banco a partir da coluna original. *(calculada pelo banco)* |

### fato_siconfi_despesa_educacao

Despesa com educação do RREO (Anexo 2) por subfunção: dotação, empenhado, liquidado e restos a pagar.

- **Grão:** ente x exercício x bimestre x subfunção
- **Área do painel / ciclo:** Financiamento e execução / 3a
- **Fonte:** Tesouro SICONFI (RREO) (raw: `siconfi_rreo_educacao`)
- **Atualização:** bimestral; período 2015 em diante
- **Ligações:** cod_ibge -> dim_municipio; exercicio -> dim_ano

| Coluna | Tipo | Descrição |
|---|---|---|
| `exercicio` | integer | Exercício (ano) do relatório. |
| `periodo` | integer | Bimestre do RREO (1 a 6; o 6º é o acumulado do ano). |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `ente` | text | Ente (Estado do Acre ou município). |
| `grupo` | text | Agrupamento da linha no relatório. |
| `subfuncao` | text | Subfunção orçamentária. |
| `dotacao_inicial` | numeric(18,2) | Dotação inicial (R$). |
| `dotacao_atualizada` | numeric(18,2) | Dotação atualizada (R$). |
| `despesa_empenhada` | numeric(18,2) | Despesa empenhada até o bimestre (R$). |
| `despesa_liquidada` | numeric(18,2) | Despesa liquidada até o bimestre (R$). |
| `rp_nao_processados` | numeric(18,2) | Restos a pagar não processados (R$). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_siope_indicador

Indicadores do SIOPE declarados pelo Estado e municípios: aplicação em MDE, Fundeb no magistério, gasto por aluno.

- **Grão:** indicador x período x ente
- **Área do painel / ciclo:** Financiamento e execução / 3a
- **Fonte:** FNDE SIOPE (FTP) (raw: `siope_indicadores`)
- **Atualização:** parada em 2019 (a fonte não publica mais em arquivo); período 2010 a 2019
- **Ligações:** cod_ibge -> dim_municipio; ano -> dim_ano

| Coluna | Tipo | Descrição |
|---|---|---|
| `ano` | integer | Ano de referência do dado. |
| `tipo_periodo` | text | Tipo de período do SIOPE (bimestral ou anual). |
| `periodo` | integer | Período de referência dentro do ano (bimestre ou semestre, conforme a fonte). |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `co_indicador` | text | Código do indicador no SIOPE (1.1 = % aplicado em MDE, mínimo 25%). |
| `indicador` | text | Nome do indicador no SIOPE. |
| `valor` | numeric(18,4) | Valor do indicador (percentual ou R$, conforme o indicador). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_tesouro_transferencia

Transferências constitucionais da União (FPM, FPE, Fundeb, ITR, CIDE...) por ente, mês e decêndio.

- **Grão:** ente x mês x transferência
- **Área do painel / ciclo:** Financiamento e execução / 3a
- **Fonte:** Tesouro Transparente (raw: `tesouro_transferencias`)
- **Atualização:** mensal; período 2010 em diante
- **Ligações:** cod_ibge -> dim_municipio; competencia -> dim_calendario

| Coluna | Tipo | Descrição |
|---|---|---|
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `ano` | integer | Ano de referência do dado. |
| `mes` | integer | Mês de referência (1 a 12). |
| `competencia` | date | Mês de referência como data (primeiro dia do mês). |
| `item_transferencia` | text | Item da transferência (ex.: FPM, FPE, Fundeb). |
| `transferencia` | text | Transferência constitucional. |
| `decendio_1` | numeric(18,2) | Valor repassado no 1º decêndio do mês (R$). |
| `decendio_2` | numeric(18,2) | Valor repassado no 2º decêndio do mês (R$). |
| `decendio_3` | numeric(18,2) | Valor repassado no 3º decêndio do mês (R$). |
| `valor_mes` | numeric(18,2) | Total repassado no mês (R$). |
| `arquivo_origem` | text | Arquivo da fonte de onde a linha foi lida (rastreabilidade). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_transferegov

Transferências da União ao Estado do Acre e aos municípios no Transferegov.br: transferências especiais (emendas "PIX") e fundo a fundo, com marca de educação.

- **Grão:** plano de ação
- **Área do painel / ciclo:** Financiamento e execução / 3a
- **Fonte:** Transferegov.br (API pública de dados abertos) (raw: `transferegov_especiais_plano, transferegov_especiais_executor, transferegov_fundoafundo_plano`)
- **Atualização:** diária; período 2020 em diante
- **Ligações:** cod_ibge -> dim_municipio; ano -> dim_ano

| Coluna | Tipo | Descrição |
|---|---|---|
| `plano_id` | text | Identificador do plano de ação (ESP- transferência especial, FAF- fundo a fundo). |
| `modalidade` | text | Transferência especial ou Fundo a fundo. |
| `codigo_plano` | text | Código do plano de ação no Transferegov. |
| `ano` | integer | Ano de referência do dado. |
| `situacao` | text | Situação do registro segundo a fonte. |
| `ente_recebedor` | text | Ente que recebe (Estado do Acre, município ou fundo). |
| `ente_cnpj` | text | CNPJ do ente recebedor. |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `cod_ibge` | integer | Código IBGE do município recebedor (vazio quando o recebedor é o Estado). |
| `area_politica_publica` | text | Área de política pública do plano (ex.: 12-Educação / 368-Educação Básica), nas transferências especiais. |
| `educacao` | boolean | O plano é de educação (área 12 nas especiais; programa ou órgão de educação no fundo a fundo). |
| `parlamentar` | text | Parlamentar autor da emenda (transferências especiais). |
| `emenda` | text | Número da emenda parlamentar. |
| `orgao_repassador` | text | Sigla do órgão federal repassador (fundo a fundo). |
| `programa` | text | Programa federal (fundo a fundo). |
| `objeto` | text | Objeto do plano (executores das especiais de educação ou objetivos do fundo a fundo). |
| `executor` | text | Quem executa o plano (só nos planos de educação das transferências especiais). |
| `categoria_despesa` | text | Categoria da despesa: custeio, investimento ou ambos. |
| `valor_custeio` | numeric | Valor de custeio pactuado (R$). |
| `valor_investimento` | numeric | Valor de investimento pactuado (R$). |
| `valor_total` | numeric | Valor total pactuado (R$); não é o valor pago. |
| `vigencia_inicio` | date | Início da vigência (fundo a fundo). |
| `vigencia_fim` | date | Fim da vigência (fundo a fundo). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### fato_transferencia_educacao

Transferências federais da educação: PNAE, PDDE (por escola), PNATE, Fundeb, Salário-Educação, Caminho da Escola.

- **Grão:** favorecido x programa x ação x mês
- **Área do painel / ciclo:** Financiamento e execução / 3a
- **Fonte:** CGU - Portal da Transparência (download de transferências) (raw: `cgu_transferencias_educacao`)
- **Atualização:** mensal; período 2014 em diante
- **Ligações:** cod_ibge -> dim_municipio; competencia -> dim_calendario

| Coluna | Tipo | Descrição |
|---|---|---|
| `competencia` | date | Mês de referência como data (primeiro dia do mês). |
| `ano` | integer | Ano de referência do dado. |
| `mes` | integer | Mês de referência (1 a 12). |
| `programa` | text | Programa ao qual o valor pertence. |
| `acao` | text | Código da ação orçamentária. |
| `nome_acao` | text | Nome da ação orçamentária. |
| `orgao` | text | Órgão concedente (MEC/FNDE). |
| `tipo_transferencia` | text | Tipo de transferência (legal, constitucional, voluntária...). |
| `esfera` | text | Esfera de governo: Federal, Estadual ou Municipal. |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |
| `municipio` | text | Nome do município. |
| `favorecido_codigo` | text | CNPJ do favorecido (ente, escola ou unidade executora). |
| `favorecido_nome` | text | Nome do favorecido (no PDDE, a unidade executora da escola). |
| `valor` | numeric(18,2) | Valor transferido no mês (R$). |
| `data_coleta` | timestamp without time zone | Data e hora em que o dado foi baixado da fonte pela rotina. |

### ponte_noticia_municipio

Municípios citados em cada notícia (uma notícia pode citar vários).

- **Grão:** notícia x município citado
- **Área do painel / ciclo:** Comunicação / 4
- **Fonte:** Calculada a partir do texto das notícias (raw: `see_noticias, agencia_noticias`)
- **Atualização:** diária
- **Ligações:** link -> fato_noticia_see; cod_ibge -> dim_municipio

| Coluna | Tipo | Descrição |
|---|---|---|
| `link` | text | Notícia (liga com fato_noticia_see). |
| `cod_ibge` | integer | Código IBGE do município (7 dígitos). Linhas do estado usam 12 ou 1200000, ou ficam vazias, conforme a tabela (ver a coluna nivel). Liga com dim_municipio. |

