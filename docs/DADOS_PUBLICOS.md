# Dados públicos — fontes, tabelas e Power BI

Este documento descreve o banco **`dados_publicos`**: de onde vem cada dado, o que ficou de
fora e por quê, como conectar, o dicionário das tabelas prontas para o Power BI (schema
`analitico`), o modelo de dados sugerido, medidas DAX, ideias de painel, as validações feitas e
as armadilhas de cada fonte.

Para a visão geral do projeto, veja o [README](../README.md). A operação (rotina diária,
atualização, histórico, backup) está em [OPERACAO.md](OPERACAO.md).

## Sumário

1. [Fontes por bloco](#1-fontes-por-bloco)
2. [O que ficou de fora e por quê](#2-o-que-ficou-de-fora-e-por-quê)
3. [Como conectar](#3-como-conectar)
4. [Dicionário das tabelas analíticas](#4-dicionário-das-tabelas-analíticas)
5. [Modelo de dados no Power BI](#5-modelo-de-dados-no-power-bi)
6. [Medidas DAX sugeridas](#6-medidas-dax-sugeridas)
7. [Páginas de painel e análises possíveis](#7-páginas-de-painel-e-análises-possíveis)
8. [Qualidade e validações realizadas](#8-qualidade-e-validações-realizadas)
9. [Armadilhas — resumo rápido](#9-armadilhas--resumo-rápido)

---

## 1. Fontes por bloco

Coluna **coletor** = nome usado em `controle.execucao` e na linha de comando.

### Bloco 1 — Resultados educacionais e financiamento da educação
**Propósito:** "como está a rede" (oferta, fluxo, aprendizagem) e "quanto se investe".

| Fonte | Coletor → raw | Tabela analítica | Período | Observações |
|---|---|---|---|---|
| IBGE localidades | `ibge_municipios` | `dim_municipio` | atual | 22 municípios |
| Inep Censo Escolar | `inep_censo_escolar` → `inep_censo_escola` | `fato_censo_escola` | 2010–2025 | 1 linha por escola/ano, 144 colunas (inclui núcleo regional, turno, tempo integral, vínculo docente e regularização). Em 2025 o Inep dividiu o arquivo em 4 tabelas; o coletor junta |
| Inep Ideb | `inep_ideb` | `fato_ideb` | 2005–2025 | escola, município, estado; usa os rótulos (os códigos VL_* de 2025 vêm desalinhados) |
| Inep Indicadores Educacionais | `inep_indicadores` | `fato_inep_indicador` | 2010–2025 | rendimento, distorção, alunos/turma, horas-aula, formação docente (2013–), complexidade de gestão, esforço e regularidade docente (2013–), % de docentes com curso superior (2011–), remuneração média dos docentes (município/estado, 2014–2021), taxa de não resposta; formato longo |
| FNDE SIOPE (FTP) | `siope_indicadores` | `fato_siope_indicador` | 2010–2019 | dados abertos param em 2019 |
| Tesouro SICONFI (RREO Anexo 2) | `siconfi_rreo_educacao` | `fato_siconfi_despesa_educacao` | 2015– | despesa por subfunção da Educação |
| Tesouro Transparente | `tesouro_transferencias` | `fato_tesouro_transferencia` | 2010– | FPM, FPE, Fundeb, ITR, CIDE... |
| CGU API | `cgu_emendas`, `cgu_convenios` | `fato_cgu_emenda`, `fato_cgu_convenio` | 2014– / vigentes 2010– | precisa de `CGU_API_KEY`; convênios MEC/FNDE com convenente no Acre |

### Bloco 2 — Execução e financiamento federal
**Propósito:** o dinheiro federal que chega à educação do Acre e como vira entrega.

| Fonte | Coletor → raw | Tabela analítica | Período | Observações |
|---|---|---|---|---|
| CGU download de transferências | `cgu_transferencias_educacao` | `fato_transferencia_educacao` | 2014– | PNAE, PDDE (por escola), PNATE, Fundeb, Salário-Educação, Caminho da Escola |
| ObrasGov.br (API pública) | `obrasgov_projetos` → `obrasgov_projeto_investimento` | `fato_obra_educacao` | atual + removidas | tipo Educação ou repassador MEC/FNDE; com coordenadas. Incremental pela data de atualização da API (em geral semanal). A API antiga saiu do ar em 11/2026; a última carga dela fica em `raw.obrasgov_projetos` ([OPERACAO.md](OPERACAO.md), seção 5.4) |
| PNCP | `pncp_contratacoes_educacao` | `fato_compra_educacao` | 2022– | por unidade de educação ou por objeto; **incremental** (cada ano varrido uma vez em `controle.pncp_ano_varrido`; depois só o publicado/alterado desde a última execução ok, com 7 dias de folga) |
| PNCP (contratos) | `pncp_contratos_educacao` | `fato_contrato_educacao` | 2023– | contratos das unidades de educação que publicam compras no PNCP (SEE, IEPTEC, IFAC, Secretaria Municipal de Educação de Rio Branco); liga com a compra de origem. CPF de fornecedor pessoa física mascarado. **Incremental** (cada unidade × ano varrida uma vez em `controle.pncp_contrato_varrido`; depois só o atualizado desde a última execução) |
| Transferegov.br (API pública) | `transferegov_acre` → `transferegov_especiais_plano`, `transferegov_especiais_executor`, `transferegov_fundoafundo_plano` | `fato_transferegov` | 2020– | transferências especiais (emendas "PIX") e fundo a fundo para o Estado do Acre e os 22 municípios, todas as áreas, com marca de educação; executores e objeto dos planos de educação. Sem dados bancários. Incremental pela data de atualização de cada módulo |

### Bloco 3 — Contexto e aprendizagem
**Propósito:** denominador (população em idade escolar, PIB), aprendizagem por nível e cadastro de escolas.

| Fonte | Coletor → raw | Tabela analítica | Período | Observações |
|---|---|---|---|---|
| Inep Prova Nacional Docente (PND, microdados) | `inep_pnd` → `inep_pnd`, `inep_pnd_dicionario` | `fato_pnd` | 2025– | candidatos a professor que fizeram a prova no Acre: área (licenciatura), município da prova, presença, proficiência e notas. Sem escola; registros anônimos |
| Inep Avaliação da Alfabetização (Indicador Criança Alfabetizada, CNCA) | `inep_alfabetizacao` → `inep_alfabetizacao`, `inep_alfabetizacao_metas` | `fato_alfabetizacao` | 2024– | 2º ano do EF, estado e municípios, por rede, com metas até 2030. O Acre não participou em 2023; não há resultado por escola (microdados com escola anônima) |
| Inep Saeb (planilhas de resultados) | `inep_saeb_resultados` | `fato_saeb` | 2017–2025 | estado e município; sem escola (microdados mascarados por LGPD) |
| IBGE SIDRA | `ibge_sidra` | `fato_ibge_contexto`, `fato_populacao_idade_escolar` | 2001– / Censos 2010 e 2022 | população, PIB, faixas etárias escolares |
| Inep Catálogo de Escolas + Censo | `inep_catalogo_escolas` | `dim_escola` | 2010–2025 | Catálogo é exportação **manual** anual ([OPERACAO.md](OPERACAO.md), seção 6) |

### Bloco 4 — Governo do Estado
**Propósito:** comunicação da SEE e execução da despesa estadual em educação.

| Fonte | Coletor → raw | Tabela analítica | Período | Observações |
|---|---|---|---|---|
| Site da SEE (RSS público) | `see_noticias` | `fato_noticia_see`, `ponte_noticia_municipio` | 2022– | texto completo e municípios citados; o site quase não publica mais (2 notícias em 2026) |
| Agência de Notícias do Acre (API, categoria Educação) | `agencia_noticias_educacao` → `agencia_noticias` | `fato_noticia_see`, `ponte_noticia_municipio` | 2008– | mesma tabela das notícias da SEE, com a coluna `portal`; incremental pelas notícias publicadas ou editadas desde a última coleta |
| Portal da Transparência do Acre | `transparencia_ac_despesas` | `fato_despesa_estado_educacao` | 2010–2026 | empenhos de SEE, FUNDEB, IEPTEC/IDM; exportação **manual** ([OPERACAO.md](OPERACAO.md), seção 6); CPF já vem mascarado |

### Bloco 5 — Setores adjacentes à educação
**Propósito:** explicar o resultado da escola pelo que acontece em volta dela.

**Lote 1 — renda, saúde, queimadas**

| Fonte | Coletor → raw | Tabela analítica | Período | Liga por |
|---|---|---|---|---|
| Inep INSE (nível socioeconômico) | `inep_inse` → `inep_inse_escola` | `fato_inse_escola` | 2011-13, 2015, 2019, 2021, 2023 | escola |
| CGU Bolsa Família / Auxílio Brasil / Novo BF, BPC, Auxílio Emergencial | `cgu_beneficios_municipio` → `cgu_beneficio_municipio` | `fato_beneficio_social` | 2013– (BPC 2019–) | município × mês |
| DATASUS CNES (API) | `cnes_estabelecimentos` → `cnes_estabelecimento` | `dim_estabelecimento_saude` | retrato atual | município e coordenada |
| DATASUS SINASC (FTP, .dbc) | `sinasc_nascidos_vivos` → `sinasc_nascido_vivo` | `fato_nascido_vivo` | 2010– (2025–26 preliminares) | município × ano |
| INPE BDQueimadas | `inpe_queimadas` → `inpe_foco_queimada` | `fato_foco_queimada` | 2010– | município × data e coordenada |

**Lote 2 — geográfico (por escola)**, calculado depois do SQL em `orquestracao/geo_escolas.py`:

| Fonte | Coletor → raw | Uso em `dim_escola_geo` |
|---|---|---|
| IBGE CNEFE 2022 | `ibge_cnefe` → `ibge_cnefe_estabelecimento` | coordenada das escolas que o Catálogo não tem |
| OpenStreetMap (Geofabrik Norte, ~480 MB, no máximo 1×/mês) | `osm_acre` → `osm_via`, `osm_hidrografia` | distância até estrada principal, ramal/vicinal e rio; acesso estimado |
| FUNAI (WFS) | `funai_terras_indigenas` → `funai_terra_indigena`, `funai_aldeia` | escola em terra indígena; aldeia mais próxima |
| IBGE malhas | `ibge_malhas` → `ibge_malha` | descarta coordenada fora do município da escola |
| CNES + INPE (lote 1) | — | UBS mais próxima; focos a até 10 km por ano (`fato_escola_queimada`) |

**Lote 3 — conectividade e território**

| Fonte | Coletor → raw | Tabela analítica | Período | Liga por |
|---|---|---|---|---|
| MEC — Escolas Conectadas (Indicador Escolas Conectadas, Inec) | `mec_escolas_conectadas` | `fato_escola_conectividade` | retrato mensal (meses anteriores no `historico`) | escola |
| Anatel densidade (banda larga fixa, telefonia móvel) | `anatel_densidade` | `fato_conectividade_municipio` | fixa 2007–; móvel por município 2019– | município × mês |
| MMA CNUC (unidades de conservação) | `mma_unidades_conservacao` → `mma_uc_poligono`, `mma_uc_cadastro` | `dim_unidade_conservacao` + colunas em `dim_escola_geo` | retrato atual | UC; escola dentro/perto |

**Calendário** — `dim_calendario` e `dim_ano` são geradas pelo SQL (`005_dim_calendario.sql`),
sem fonte externa: feriados nacionais e estaduais do Acre calculados.

## 2. O que ficou de fora e por quê

| Fonte | Motivo |
|---|---|
| Diário Oficial do Acre | PDFs diários; a extração é pesada demais para o ganho |
| Obras do PAR no SIMEC | o site bloqueia o acesso de servidores em nuvem (HTTP 403); parte das obras FNDE/MEC vem pelo ObrasGov |
| SIOPE a partir de 2020 | o FNDE só publica arquivos abertos até 2019 |
| Saeb por escola | desde 2019 o Inep mascara escola e município nos microdados (LGPD); usamos as planilhas oficiais |
| API do site da SEE | restrita a usuários logados (401); usamos o RSS público |
| Despesas do Portal AC automáticas | o portal não tem API pública; a carga é por exportação manual de CSV |
| Desastres/cheias (S2iD) | o site bloqueia servidores em nuvem (403); possível exportação manual |
| CadÚnico agregado (MDS) | o serviço do MDS não responde mais com dados; Bolsa Família e BPC vêm pela CGU |
| Assentamentos (INCRA) | os servidores do INCRA não resolvem (DNS) a partir de servidores em nuvem |
| Escolas Rurais Conectadas (Anatel) | parado em 2020–2022 e só no dados.gov.br com login; substituído pela base do Escolas Conectadas do MEC (`fato_escola_conectividade`) |
| Velocidade medida em Mbps por escola (NIC.br/SIMET) | só no painel do NIC.br; a base do MEC traz a situação (adequada ou não), não o valor |

---

## 3. Como conectar

| Uso | Usuário | Lê |
|---|---|---|
| BI (Power BI, Superset, Metabase) | `leitura_bi` (criado pelo `sql/init`) | `analitico`, `historico` |
| Rotina e manutenção | `etl` (superusuário, só pela rede interna do Docker) | tudo |

Com a stack local, o banco responde em `localhost:5434`, banco `dados_publicos`; usuário e senha
no `.env`.

**Power BI Desktop:** conector **PostgreSQL** (servidor `localhost:5434`, banco `dados_publicos`)
ou ODBC com o driver psqlODBC 64-bit. Importe as tabelas do schema `analitico`.

> Para expor o banco a um BI na nuvem (gateway do Power BI, Superset hospedado), veja
> [OPERACAO.md](OPERACAO.md), seção 10: firewall antes da porta, SSL obrigatório e
> superusuário só pela rede interna.

## 4. Dicionário das tabelas analíticas

Contagens de linhas em 29/11/2026.

**Textos normalizados.** No `analitico`, os textos que vinham em CAIXA ALTA estão padronizados
(`sql/analitico/990_normaliza_texto.sql`, roda depois de todas as tabelas, a cada carga):

| Tipo | Regra | Exemplo | Colunas |
|---|---|---|---|
| Nomes | Título; de/da/do/e em minúsculo; siglas mantidas (SEE, FNDE, Ltda, ME...) | ESC PRESIDENTE TANCREDO DE ALMEIDA NEVES → Esc Presidente Tancredo de Almeida Neves | nomes de escola, credor, órgão, unidade, favorecido, convenente, executor, repassador, estabelecimento de saúde, UC, endereço, bairro, autor de emenda |
| Textos longos e categorias | Frase: só a 1ª letra de cada frase maiúscula; siglas mantidas | AQUISIÇÃO DE GÊNEROS ... DE FEIJÓ-ACRE → Aquisição de gêneros ... de Feijó-Acre | `objeto`, `historico`, `descricao`, `nome` da obra, `nome_acao`, situação do convênio, classe do credor, títulos de notícia em caixa alta |
| Municípios | Grafia oficial, com acento, em qualquer texto | ACRELANDIA → Acrelândia | todas as acima |
| Esfera | Mesma grafia em todas as tabelas | estado/municipio/ESTADUAL → Estadual/Municipal | `esfera` de transferências, Tesouro, SICONFI, SIOPE, CNES |

O `raw` e o `historico` guardam o texto **original** da fonte. Limites: acentos que a fonte não
tem continuam faltando (exceto nos nomes de município); abreviações do Inep nos nomes de escola
("Esc", "Est", "Ens Fund") não são expandidas; nomes próprios no meio de textos longos (fora os
municípios) ficam em minúsculo. Códigos técnicos (`taxa_aprovacao`, `anos_finais`,
`novo_bolsa_familia`) não mudam: são usados nos filtros e nas medidas.

### Dimensões

> **Descrição de cada coluna:** está no próprio banco (`COMMENT`, visível no DBeaver e no Power
> BI) e no [CATALOGO_DE_DADOS.md](CATALOGO_DE_DADOS.md), gerado do banco. Esta seção explica o que
> o catálogo não explica sozinho: regras, cobertura e cuidados.

#### `dim_rede` e `dim_etapa`
Dimensões **comuns a todas as tabelas de educação**. Cada fonte do Inep chama rede e etapa de um
jeito (`dependencia` no Censo e no Saeb, `rede` no Ideb e nos Indicadores; "anos_iniciais" no Ideb,
"fundamental_anos_iniciais" nos Indicadores, "5º ano EF" no Saeb). Por isso as tabelas ganharam
**`rede_id`** e **`etapa_id`**, colunas calculadas pelo banco a partir da coluna original (que
continua). Use-as nos filtros e para ligar tabelas diferentes.

| Dimensão | Linhas | Valores |
|---|---|---|
| `dim_rede` | 7 | `estadual`, `municipal`, `federal`, `privada` e os recortes somados `estadual_municipal`, `publica`, `total` (coluna `agregada` = não somar junto com as redes que contém) |
| `dim_etapa` | 12 | `infantil` (`infantil_creche`, `infantil_pre_escola`), `fundamental` (`fundamental_anos_iniciais`, `fundamental_anos_finais`), `medio`, `eja` (`eja_fundamental`, `eja_medio`), `superior_eja` (população de referência), `todas`; `etapa_pai` e `agregada` |

Tabelas com `rede_id`: `dim_escola`, `fato_censo_escola`, `fato_escola_conectividade`,
`fato_ideb`, `fato_inep_indicador`, `fato_saeb`, `fato_alfabetizacao`. Com `etapa_id`:
`fato_ideb`, `fato_inep_indicador`, `fato_saeb`, `fato_alfabetizacao`,
`fato_populacao_idade_escolar`.

#### `dim_municipio` — 22 linhas
Municípios do Acre (IBGE). **Uma linha por município.**

| Coluna | Significado |
|---|---|
| `cod_ibge` (PK) | código IBGE de 7 dígitos — **chave de ligação com quase todas as fatos** |
| `nome`, `microrregiao`, `mesorregiao`, `regiao_imediata`, `regiao_intermediaria` | nome e regionalizações do IBGE |
| `co_orgao_regional`, `regional` | **núcleo regional da SEE**: Alto Acre, Baixo Acre, Purus, Tarauacá/Envira, Juruá (código do órgão regional no Censo; nomes inferidos — confirmar com a SEE). Use este campo para o filtro de núcleo em qualquer fato ligada ao município |

> O estado do Acre aparece nas fatos com `cod_ibge = 12` (código da UF), que **não** existe
> na `dim_municipio`. Para visuais estaduais, filtre pela coluna `nivel`/`esfera` da fato.

#### `dim_escola` — 2.390 linhas
Todas as escolas do Acre que aparecem no Censo Escolar desde 2010 (inclusive extintas), com o
retrato do ano mais recente e dados do Catálogo de Escolas. **Uma linha por escola.**

| Coluna | Significado |
|---|---|
| `co_entidade` (PK) | código Inep da escola — liga com `fato_censo_escola`, `fato_inep_indicador`, `fato_ideb`, `fato_inse_escola`, `dim_escola_geo` |
| `nome`, `cod_ibge`, `municipio` | identificação e município |
| `dependencia`, `localizacao`, `localidade_diferenciada` | rede, Urbana/Rural, terra indígena/assentamento/quilombola… |
| `situacao`, `ultimo_ano_censo` | situação no Censo mais recente (em atividade, paralisada, extinta) |
| `endereco`, `telefone`, `porte`, `etapas_oferecidas` | do Catálogo de Escolas |
| `latitude`, `longitude`, `tem_coordenada` | coordenadas **do Catálogo** (só ~1/3 das escolas). Para a coordenada final, use `dim_escola_geo` |
| `no_catalogo` | se a escola foi encontrada no Catálogo |

#### `dim_escola_geo` — 2.390 linhas (1 por escola)
Calculada em Python depois do SQL (`orquestracao/geo_escolas.py`; o banco não tem PostGIS).

| Coluna | Significado |
|---|---|
| `co_entidade` (PK) | liga 1:1 com `dim_escola` |
| `latitude`, `longitude`, `fonte_coordenada` | coordenada final: `catalogo_inep` (prioridade), `cnefe_ibge` ou `sem coordenada` |
| `cnefe_nome`, `cnefe_nota`, `cnefe_mesmo_cep` | estabelecimento do CNEFE casado com a escola (nome no mesmo município; o CEP desempata) |
| `dist_catalogo_cnefe_km`, `coordenada_divergente` | quando as duas fontes existem: distância entre elas; divergente = mais de 1 km |
| `dist_via_principal_km`, `via_principal` | rodovia/estrada principal mais próxima (ex.: BR-364) |
| `dist_via_km`, `via_tipo` | qualquer via mapeada (inclui ramais, vicinais, ruas) |
| `dist_rio_km`, `rio` | rio mais próximo |
| `acesso_estimado` | Estrada principal a até 1 km · Ramal, vicinal ou via urbana a até 1 km · Sem estrada mapeada a 1 km, na beira de rio (provável acesso fluvial) · Sem estrada nem rio mapeados a 1 km |
| `dist_ubs_km`, `ubs_cnes`, `ubs_nome`, `ubs_ate_5km` | unidade de atenção básica mais próxima e quantas há a até 5 km |
| `dentro_terra_indigena`, `terra_indigena_proxima`, `etnia_terra_indigena`, `dist_terra_indigena_km` | FUNAI |
| `dist_aldeia_km`, `aldeia_proxima` | aldeia indígena mais próxima |
| `dentro_unidade_conservacao`, `unidade_conservacao_proxima`, `uc_categoria`, `uc_esfera`, `dist_unidade_conservacao_km` | MMA |

> **Cobertura:** 985 das 1.524 escolas em atividade (65%) têm coordenada — 532 pelo Catálogo e
> 453 pelo CNEFE. As restantes são quase todas rurais; no mapa, use o município.
> **Precisão:** nas 345 escolas com as duas fontes, diferença mediana de 24 m; 94% a menos de 1 km.
> **Acesso estimado depende do OpenStreetMap**, incompleto em ramais da Amazônia: "sem estrada
> mapeada" não quer dizer "sem estrada". Distâncias em linha reta, em km.

#### `dim_estabelecimento_saude` — 2.115 linhas
Um estabelecimento de saúde por linha (CNES, retrato atual). `cnes` (PK), `nome_fantasia`,
`tipo_unidade`, `tipo_unidade_descricao`, `grupo` (Atenção básica, Unidade móvel fluvial, Saúde
indígena, Hospital/unidade mista, Urgência, CAPS, Outros), `atencao_basica` (bool), `esfera`,
`atende_sus`, `atendimento_hospitalar`, `centro_obstetrico`, `cod_ibge`, `municipio`, `bairro`,
`endereco`, `latitude`, `longitude`, `coord_valida`.

> 357 unidades de atenção básica + 8 móveis fluviais + 25 de saúde indígena; 91% com coordenada
> válida. "Outros" são sobretudo consultórios privados — filtre `atencao_basica = TRUE`.

#### `dim_unidade_conservacao` — 16 linhas
UCs que tocam o Acre (CNUC/MMA): `cd_cnuc` (PK), `nome_uc`, `categoria`, `grupo` (Proteção
Integral | Uso Sustentável), `esfera`, `orgao_gestor`, `municipios`, `ano_criacao`, `area_ha`,
`plano_manejo`, `conselho_gestor`, `situacao`.

> 94 escolas com coordenada ficam dentro de UCs — sobretudo Resex Chico Mendes (39), Resex do
> Alto Juruá (23) e Parque Nacional da Serra do Divisor (14).

#### `dim_calendario` — 10.957 linhas (01/01/2001 a 31/12 do ano corrente + 4) e `dim_ano` — 30 linhas
Calendário diário no padrão de uma `dCalendario` de Power Query: `data` (PK), ano, mês,
bimestre, trimestre, semestre (números, nomes e índices), colunas relativas a hoje
(`dias_para_hoje`, `ano_atual`, `mes_ano_atual_nome`, `futuro`…), mês de fechamento (dia 16),
`feriado`, `feriado_tipo`, `ponto_facultativo`, `dia_util_numero`/`dia_util_nome`, `data_referencia`.
`dim_ano`: uma linha por ano (`ano`, início, fim, `dias_uteis`…) para as fatos anuais.

> Feriados nacionais e estaduais do Acre; municipais ficam de fora. As colunas relativas a hoje
> são recalculadas a cada execução diária (`data_referencia`).

### Educação: oferta, fluxo e aprendizagem

#### `fato_censo_escola` — 29.232 linhas
Censo Escolar. **Uma linha por escola × ano** (2010–2025). PK (`ano`, `co_entidade`).

| Coluna | Significado |
|---|---|
| `ano`, `co_entidade`, `cod_ibge` | chaves |
| `dependencia`, `localizacao`, `tp_localizacao_diferenciada`, `situacao_funcionamento` | perfil da escola no ano |
| `qt_mat_bas`, `qt_mat_inf`, `qt_mat_fund`, `qt_mat_fund_ai`, `qt_mat_fund_af`, `qt_mat_med`, `qt_mat_prof`, `qt_mat_eja`, `qt_mat_esp` | matrículas por etapa/modalidade (somáveis) |
| `qt_doc_bas`, `qt_tur_bas` | docentes e turmas da educação básica |
| `in_internet`, `in_biblioteca`, `in_laboratorio_informatica`, `in_quadra_esportes`, `in_alimentacao`, `in_banheiro`, `in_energia_inexistente`, `in_agua_inexistente`, `in_esgoto_inexistente`, `in_acessibilidade_inexistente`, … | infraestrutura (booleanos) |

**Colunas ampliadas (82, extraídas do JSONB `raw.inep_censo_escola.dados`).** O nome é o campo
do Inep em minúsculas; `qt_*`/`tp_*` são inteiros e `in_*` booleanos. Dicionário completo no
final de `sql/analitico/040_fato_censo_escola.sql`.

| Grupo | Colunas |
|---|---|
| **Inclusão: educação especial** | `qt_mat_esp_cc` (em classes comuns), `qt_mat_esp_ce` (classes exclusivas), `qt_doc_esp`, `qt_tur_esp`, `in_sala_atendimento_especial` (sala de recursos), `tp_aee` (0 não oferece, 1 não exclusivo, 2 exclusivo), `in_material_ped_edu_esp` (2024+), `qt_prof_trad_libras` (2023+), `qt_prof_revisor_braille` (2024+) |
| **Acessibilidade do prédio** | `in_banheiro_pne`, `in_acessibilidade_rampas`, `_corrimao`, `_elevador`, `_pisos_tateis`, `_vao_livre`, `_sinal_sonoro`, `_sinal_tatil`, `_sinal_visual`, `qt_salas_utilizadas_acessiveis` |
| **Profissionais (além dos docentes)** | `qt_prof_administrativos`, `_servicos_gerais`, `_bibliotecario`, `_saude`, `_coordenador`, `_fonaudiologo`, `_nutricionista`, `_psicologo`, `_alimentacao`, `_pedagogia`, `_secretario`, `_seguranca`, `_monitores`, `_gestao`, `_assist_social` |
| **Água, energia, esgoto, lixo** | `in_agua_potavel`, `in_agua_rede_publica`, `_poco_artesiano`, `_cacimba`, `_fonte_rio`; `in_energia_rede_publica`, `_gerador_fossil`, `_renovavel`; `in_esgoto_rede_publica`, `_fossa_septica`, `_fossa_comum`; `in_lixo_servico_coleta`, `_queima`, `_enterra` |
| **Espaços físicos** | `in_cozinha`, `in_refeitorio`, `in_despensa`, `in_sala_diretoria`, `in_sala_professor`, `in_sala_leitura`, `in_laboratorio_ciencias`, `in_quadra_esportes_coberta`, `in_patio_coberto`, `in_area_verde`, `in_banheiro_funcionarios`, `qt_salas_utilizadas`, `qt_salas_utiliza_climatizadas`, `qt_salas_utilizadas_fora`, `in_local_func_predio_escolar`, `in_local_func_galpao`, `in_predio_compartilhado` |
| **Tecnologia** | `in_internet_alunos`, `in_internet_aprendizagem`, `in_internet_administrativo`, `in_banda_larga`, `qt_desktop_aluno`, `qt_comp_portatil_aluno`, `qt_tablet_aluno`, `qt_equip_multimidia` |
| **Gestão democrática** | `in_orgao_conselho_escolar`, `in_orgao_gremio_estudantil` |
| **Educação indígena** | `in_educacao_indigena`, `tp_indigena_lingua` (1 só indígena, 2 só português, 3 ambas), `in_material_ped_indigena`, `qt_mat_bas_indigena` |
| **Transporte escolar (2023+)** | `qt_transp_publico`, `qt_transp_resp_est`, `qt_transp_resp_mun` |
| **Núcleo regional (2011+)** | `co_orgao_regional` (código do órgão regional informado ao Censo) e `regional`: Alto Acre (00001), Baixo Acre (00002), Purus (00003), Tarauacá/Envira (00004), Juruá (00005). O Inep publica só o código; **os nomes foram inferidos pelos municípios de cada regional — confirmar com a SEE**. Escolas federais não têm regional |
| **Turno (2010+)** | `qt_mat_bas_d`, `qt_mat_bas_n` (matrículas diurnas e noturnas), `qt_mat_med_d`, `qt_mat_med_n`, `qt_mat_eja_n` |
| **Tempo integral (2025+)** | `qt_mat_bas_int`, `qt_mat_inf_int`, `qt_mat_fund_int`, `qt_mat_fund_ai_int`, `qt_mat_fund_af_int`, `qt_mat_med_int`, `qt_tur_bas_int`. Série histórica: `media_horas_aula` em `fato_inep_indicador` |
| **Vínculo e escolaridade dos docentes (2025+)** | `qt_doc_bas_vinculo_concur` (efetivos), `_contra` (temporários), `_clt`, `_terceir`; `qt_doc_bas_esco_ef`, `_em`, `_sup_grad`, `_sup_grad_licen` (licenciatura), `_sup_pos_espec`, `_sup_pos_mestra`, `_sup_pos_douto`; `qt_doc_bas_apoio_pcd` (profissional de apoio à inclusão). Contados por escola: somar entre escolas dá vínculos, não pessoas |
| **Regularização (2010+)** | `tp_regulamentacao` / `regulamentacao` (escola regulamentada no conselho: Sim, Não, Em tramitação); `tp_ocupacao_predio_escolar` / `ocupacao_predio` (Próprio, Alugado, Cedido) |

> Campo que não existe num ano fica **NULL** (não é "não"). Quantidades 88888 ("não informado")
> também viram NULL. O dado é o declarado pela escola, sem correção (há erros de digitação):
> em médias e máximos, filtre valores absurdos ou use a mediana. Retrato de 2025 (1.524 escolas
> em atividade): 538 com aluno da educação especial em classe comum sem sala de recursos, 688
> sem água potável (166 usam água de rio), 558 sem energia da rede pública, 1.264 sem internet
> para os alunos, 823 sem nenhum item de acessibilidade; 64.941 alunos usam transporte escolar.

> **Docentes somados entre escolas = vínculos**, não pessoas (o professor de várias escolas
> conta várias vezes).

#### `fato_ideb` — 6.679 linhas
**Uma linha por entidade (escola, município, estado) × etapa × rede × ano.**
`edicao` (2025 traz a série 2005–2025), `etapa` (`anos_iniciais`, `anos_finais`,
`ensino_medio`), `nivel` (`escola`, `municipio`, `uf`), `cod_ibge`, `co_entidade`, `rede`, `ano`,
`ideb`, `meta` (até 2021), `nota_saeb_padronizada` (N), `nota_matematica`, `nota_portugues`,
`indicador_rendimento` (P), `taxa_aprovacao`.

> **Não somar nem tirar média simples de Ideb**: use a linha do nível agregado.

#### `fato_inep_indicador` — 1.354.277 linhas
Indicadores do Inep em **formato longo**: entidade × ano × indicador × medida × etapa × rede × localização.

| Coluna | Significado |
|---|---|
| `indicador` | `rendimento`, `distorcao`, `alunos_turma`, `horas_aula`, `formacao_docente`, `complexidade_gestao`, `esforco_docente`, `regularidade_docente`, `docentes_superior`, `remuneracao_docente`, `nao_resposta` |
| `medida` | `taxa_aprovacao`, `taxa_reprovacao`, `taxa_abandono`, `taxa_distorcao_idade_serie`, `media_alunos_turma`, `media_horas_aula`, `afd_grupo_1` … `afd_grupo_5`, e as medidas dos indicadores novos (tabela abaixo) |
| `etapa` | `fundamental`, `fundamental_anos_iniciais`, `fundamental_anos_finais`, `medio`, `infantil`, `infantil_creche`, `infantil_pre_escola`, `eja_fundamental`, `eja_medio` |
| `nivel`, `ano`, `cod_ibge`, `co_entidade` | `escola`, `municipio`, `uf` e chaves |
| `rede`, `localizacao` | `Total`, `Pública`, `Estadual`, `Municipal`, `Federal`, `Privada`; `Total`, `Urbana`, `Rural` |
| `valor`, `rotulo_origem` | valor (taxa em %, média) e rótulo original da planilha |

> **Sempre filtre `indicador` + `medida` + `etapa` + `nivel` + `rede` + `localizacao`.** Taxas
> não se somam. Formação docente (AFD) só a partir de 2013; grupo 1 = formação adequada.

**Indicadores acrescentados (solicitados no documento executivo do Mapa da Educação):**

| `indicador` | `medida` | Etapa | Anos | O que é |
|---|---|---|---|---|
| `complexidade_gestao` | `icg_nivel` (escola: 1 a 6) · `icg_pct_escolas_nivel_1..6` (município/UF) | `todas` | 2013–2025 | Complexidade de gestão da escola (porte, turnos, etapas, modalidades). **Nível é categoria**: compare a distribuição, não tire média |
| `esforco_docente` | `ied_pct_docentes_nivel_1..6` | fundamental, anos iniciais, anos finais, médio | 2013–2025 | % de docentes em cada nível de esforço (nº de escolas, turnos, alunos e etapas em que atua); nível 6 = maior esforço. Os níveis somam 100% |
| `regularidade_docente` | `ird_media` (0 a 5) · `ird_pct_escolas_baixa` / `_media_baixa` / `_media_alta` / `_alta` (município/UF) | `todas` | 2013–2025 | Permanência dos mesmos professores na escola ao longo dos anos — **o mais próximo de "vínculo" com série histórica** (mais alto = corpo docente mais estável) |
| `docentes_superior` | `pct_docentes_superior` | infantil (creche, pré), fundamental (iniciais, finais), médio, EJA | 2011–2025 | % das funções docentes com curso superior |
| `remuneracao_docente` | `rem_40h_media` (R$, padronizada p/ 40h) · `rem_bruta_media` · `rem_bruta_mediana` · `rem_carga_horaria_semanal` · `rem_num_docentes` · `rem_pct_localizados_rais` | `todas` | 2014–2021 | Remuneração média dos docentes da educação básica (RAIS); **só município e estado**, por rede; não há por escola |
| `nao_resposta` | `taxa_nao_resposta` | fundamental (iniciais, finais), médio | 2011–2025 | % de alunos sem informação de rendimento no Censo — qualidade do dado de fluxo |

> Acre, rede estadual: professores do fundamental com curso superior 64% (2011) → 85% (2025);
> regularidade docente média das escolas 2,64 (2014) → 2,78 (2025); remuneração média
> padronizada para 40h R$ 3.749 (2014) → R$ 6.155 (2021).

#### `fato_saeb` — 100.929 linhas
Planilhas oficiais do Saeb em formato longo: edição × nível × rede × localização × área × série × disciplina × medida.
`edicao` (2017–2025), `nivel`/`cod_ibge` (`estado` = 12 ou `municipio`), `dependencia` (`Total`,
`Pública`, `Estadual e Municipal`, `Estadual`, `Municipal`, `Federal`, `Privada`), `localizacao`,
`area` (Total/Capital/Interior, só no estado), `serie_cod`/`serie` (2º, 5º, 9º EF; EM 12/13/14),
`disciplina`, `medida`/`nivel_escala`/`valor` (`media` ou `nivel_N` = % de alunos no nível).

> Há **três "totais" de rede** — `Total`, `Pública` e `Estadual e Municipal`: escolha um. Os
> `nivel_*` de uma combinação somam 100%.

#### `fato_alfabetizacao` — 115 linhas
Indicador Criança Alfabetizada (Compromisso Nacional Criança Alfabetizada, Inep), 2º ano do
ensino fundamental. **Uma linha por ano × ente (estado ou município) × rede.** PK (`ano`,
`nivel`, `cod_ibge`, `id_rede`).

| Coluna | Significado |
|---|---|
| `ano`, `nivel`, `cod_ibge`, `nome` | ano da avaliação (2024, 2025), `estado` (cod_ibge 12) ou `municipio` |
| `id_rede`, `rede` | 2 Estadual · 3 Municipal · 5 Pública (estadual e municipal) |
| `pct_alfabetizados` | % de alunos alfabetizados (proficiência de 743 pontos ou mais na escala Saeb) |
| `proficiencia_lp` | proficiência média em Língua Portuguesa (avaliação estadual equalizada com o Saeb) |
| `pct_nivel_0` … `pct_nivel_8` | % de alunos em cada nível de desempenho (somam 100%) |
| `meta_ano`, `meta_2030` | meta do CNCA para o ano e para 2030 — **só rede municipal** (`id_rede = 3`) |
| `nivel_alfabetizacao_municipio`, `pct_avaliados` | nível do município na escala do CNCA e % de alunos avaliados (rede municipal) |

> Acre (pública): 51,4% alfabetizados em 2024 → 68,2% em 2025 (estadual 71,5%, municipal 65,8%).
> **Escolha uma rede por visual** (a 5 já soma estadual e municipal). Não há meta para 2024:
> o Acre não participou da edição de 2023, que serviu de base. Não existe resultado por escola.

#### `fato_pnd` — 118 linhas
**Prova Nacional Docente (Inep)**: prova para quem quer ser professor (concluintes de
licenciatura inscritos pelo Enade e demais participantes); as redes podem usá-la na seleção de
docentes. **Uma linha por edição × município da prova × área × tipo de inscrição.** PK (`ano`,
`cod_ibge`, `co_area`, `tp_inscricao`).

| Coluna | Significado |
|---|---|
| `ano`, `cod_ibge` | edição; município **onde fez a prova** (Rio Branco, Cruzeiro do Sul, Sena Madureira) — não é onde mora |
| `co_area`, `area` | licenciatura da prova (17 no Acre: Pedagogia, Letras, Matemática, Ciências Biológicas, História...) |
| `tp_inscricao`, `tipo_inscricao` | 1 Concluinte Enade · 2 Demais participantes · 3 Concluinte Enade em outra área |
| `inscritos`, `presentes_validos`, `ausentes`, `eliminados_ou_desconsiderados` | contagens (somáveis) |
| `soma_proficiencia`, `soma_nt_obj`, `soma_nt_dis`, `soma_nt_ger` | somas dos presentes válidos — **use `SUM(soma_*) / SUM(presentes_validos)` para a média de qualquer recorte** |
| `proficiencia_media`, `nt_obj_media`, `nt_dis_media`, `nt_ger_media` | médias do próprio recorte: proficiência TRI (theta), objetiva 0–100, discursiva 0–10, geral (objetiva × 0,8 + 2 × discursiva) |

> Acre 2025: 5.992 inscritos, 3.758 presentes com resultado válido; nota geral média 51,2 e
> proficiência −0,30 (Brasil ≈ 0). Pedagogia tem 2.835 inscritos. Só há a edição 2025. Os
> arquivos de sexo, idade e questionário não se ligam às notas (sem identificador comum) e não
> foram carregados.

#### `fato_inse_escola` — 1.845 linhas
**Escola × edição** do INSE (só escolas que fizeram o Saeb, ~380 por edição). `edicao`, `ano`,
`metodologia`, `co_entidade`, `cod_ibge`, `qtd_alunos_inse`, `inse_valor`, `inse_classificacao`,
`pc_nivel_1` … `pc_nivel_8` (só 2019+).

> **Duas escalas:** `metodologia = '2019+'` (2019, 2021, 2023; ~3 a 7, níveis I a VIII) e
> `'anterior a 2019'` (~30 a 80, Grupos 1–6). **Não comparar** entre elas.

### Financiamento e gasto

#### `fato_siope_indicador` — 23.303 linhas
**Ente × ano × período × indicador** (2010–2019). `ano`, `tipo_periodo`, `periodo` (6 = ano),
`esfera`, `cod_ibge`, `co_indicador`, `indicador`, `valor`. Chave: **1.1** % em MDE (mínimo 25%),
**1.2** % do Fundeb no magistério, **4.x** investimento por aluno.

> Use `periodo = 6` para o fechamento do ano; bimestres são acumulados.

#### `fato_siconfi_despesa_educacao` — 1.215 linhas
RREO Anexo 2. **Ente × ano × grupo × subfunção.** `exercicio`, `periodo` (6 = ano fechado),
`esfera`, `cod_ibge`, `ente`, `grupo`, `subfuncao`, `dotacao_inicial`, `dotacao_atualizada`,
`despesa_empenhada`, `despesa_liquidada`, `rp_nao_processados`.

> Total da função: `subfuncao = 'Total Educação'` e `grupo = 'Exceto intra-orçamentárias'`;
> **não some** subfunções com a linha total. Começa em 2015.

#### `fato_tesouro_transferencia` — 63.474 linhas
Transferências constitucionais. **Ente × mês × item.** `esfera`, `cod_ibge`, `municipio`, `ano`,
`mes`, `competencia`, `item_transferencia` (FPM, FPE, FUNDEB, ITR, CIDE…), `transferencia`,
`decendio_1..3`, `valor_mes`.

#### `fato_transferencia_educacao` — 43.737 linhas
Transferências federais da educação (CGU). **Favorecido × mês × ação.** `competencia`, `ano`,
`mes`, `programa` (PNAE, PDDE, PNATE, Caminho da Escola, Fundeb (complementação),
Salário-Educação, Infraestrutura escolar, Educação Infantil, Outros), `acao`, `nome_acao`,
`esfera` (Estadual, Municipal, Entidade), `cod_ibge`, `favorecido_codigo`, `favorecido_nome`, `valor`.

> **PDDE vem por escola** (~930 favorecidos). **Não some o Fundeb daqui com o de
> `fato_tesouro_transferencia`** — é o mesmo dinheiro visto por duas fontes.

#### `fato_despesa_estado_educacao` — 257.606 linhas
Despesa estadual por empenho (Portal da Transparência do Acre, 2010–2026; cobre 74–86% da
função Educação segundo o SICONFI). **Uma linha por empenho.** `ano`, `orgao`, `numero_empenho`,
`orgao_padronizado` (SEE | FUNDEB | Educação profissional (IEPTEC/IDM)), `data_empenho`, `credor`,
`credor_documento` (CPF mascarado pelo portal), `tipo_credor`,
`classe_credor`, `elemento_codigo`, `elemento`, `fonte`, `funcao`, `subfuncao_codigo`,
`subfuncao`, `historico`, `valor_empenhado`, `valor_liquidado`, `valor_pago`, `arquivo_origem`.

> Órgãos: **SEE, FUNDEB e IEPTEC** (antes de 2019, **IDM**, antecessor do IEPTEC). Os nomes do
> portal vinham quebrados e mudavam ao longo dos anos; `orgao` traz o nome oficial correto de cada
> período e **`orgao_padronizado`** junta a série (use este nos visuais). O **FUNDEB paga a maior
> parte da folha dos professores**: sem ele o gasto fica subestimado.

#### `fato_cgu_emenda` — 1.242 linhas
Emendas parlamentares com gasto no Acre (2014–). **Emenda × localidade.** `codigo_emenda`,
`ano`, `tipo_emenda`, `autor`, `localidade_gasto`, `abrangencia`, `cod_ibge`, `funcao`,
`subfuncao`, valores empenhado/liquidado/pago e restos a pagar. Todas as áreas — filtre
`funcao = 'Educação'`.

#### `fato_cgu_convenio` — 141 linhas
Convênios MEC/FNDE com convenente no Acre, vigentes em 2010–. `id`, `numero`, `objeto`,
`situacao`, vigências, `ano_inicio_vigencia`, `convenente_*`, `cod_ibge`, `orgao_sigla`, `valor`,
`valor_liberado`, `valor_contrapartida`.

#### `fato_beneficio_social` — 6.096 linhas
**Programa × mês × município.** `programa` (bolsa_familia, auxilio_brasil, novo_bolsa_familia,
bpc, auxilio_emergencial), `politica` (série contínua dos três programas de renda),
`competencia`, `ano`, `mes`, `cod_ibge`, `municipio`, `valor` (R$ no mês), `beneficiarios`.

> `valor` soma no ano; `beneficiarios` **não soma entre meses** (use o último mês ou a média).

### Execução

#### `fato_obra_educacao` — 195 linhas
Obras de educação no ObrasGov (tipo Educação ou repassador MEC/FNDE). **Uma linha por projeto.**
`id_unico`, `nome`, `descricao`, `situacao` (Cadastrada, Em execução, Concluída, Inacabada,
Paralisada, Cancelada), `especie`, `natureza`, `tipo`, `subtipo`, `executor`, `repassador`,
`cod_ibge` (inferido do executor ou do texto — 101 das 195), datas previstas/efetivas,
`data_cadastro`, `valor_previsto`, **`latitude`/`longitude`** (193 das 195; coordenadas fora do
Acre ou com erro de digitação na fonte ficam vazias), `data_coleta`, **`removida_da_fonte`**,
**`removida_em`**. `data_situacao` só existe para obras vindas da API antiga. Inclui obras da UFAC
e do IFAC.

> Obras que saem do ObrasGov **continuam na tabela** (última versão guardada no `historico`),
> com `removida_da_fonte = TRUE`. Para o retrato atual, filtre `removida_da_fonte = FALSE`.

#### `fato_compra_educacao` — 692 linhas
Compras de educação no PNCP (2022–). **Uma linha por contratação.** `numero_controle_pncp`,
`criterio` (`unidade` = órgão de educação; `objeto` = objeto de educação), `ano_compra`,
`data_publicacao`, `esfera`, `orgao`, `unidade`, `cod_ibge`, `municipio`, `modalidade`,
`situacao`, `objeto`, `registro_de_precos`, `valor_estimado`, `valor_homologado`, `link`.

> **Registro de preços é teto**, não gasto. A **SEICT ("EAC-…")** é a central de compras do
> Estado e compra para a rede estadual — entra por `criterio = 'objeto'`.

#### `fato_contrato_educacao`
Contratos publicados no PNCP pelas unidades de educação do Acre. **Uma linha por contrato.**
`numero_controle_pncp`, `numero_controle_pncp_compra` (liga com `fato_compra_educacao`), `esfera`,
`orgao`, `unidade_codigo`, `unidade`, `cod_ibge`, `ano_contrato`, `numero_contrato`,
**`contrato_numero_ano`** (69/2026), `processo`, `tipo_contrato`,
`categoria`, `objeto`, `fornecedor_documento` (CPF mascarado quando pessoa física),
`fornecedor_nome`, `fornecedor_tipo`, `valor_inicial`, `valor_global`, `valor_acumulado`,
`data_assinatura`, `vigencia_inicio`, `vigencia_fim`, `situacao` (Vigente, Encerrado, A iniciar),
`data_publicacao`, `link`.

> A SEE só publica contratos no PNCP a partir de 2023 (antes, o Estado contratava pela Lei 8.666).
> Contratos de compras de educação de prefeituras publicadas como "Prefeitura Municipal" não entram.

#### `fato_transferegov` — 1.062 linhas
Transferências da União ao Estado do Acre e aos municípios no Transferegov.br. **Uma linha por
plano de ação.** `plano_id` (`ESP-` transferência especial, `FAF-` fundo a fundo), `modalidade`,
`codigo_plano`, `ano`, `situacao`, `ente_recebedor`, `ente_cnpj`, `esfera` (Estadual/Municipal),
`cod_ibge` (municípios), **`area_politica_publica`** (ex.: "12-Educação / 368-Educação Básica"),
**`educacao`**, `parlamentar` e `emenda` (especiais), `orgao_repassador` e `programa` (fundo a
fundo), `objeto`, `executor` (planos de educação), `categoria_despesa`, `valor_custeio`,
`valor_investimento`, `valor_total`, `vigencia_inicio`, `vigencia_fim`.

> Em 12/2026: 916 planos de transferências especiais (R$ 968 mi; 94 de educação, R$ 140 mi) e 146
> de fundo a fundo (R$ 567 mi; 2 de educação: conectividade da Lei 14.172 e segurança nas
> escolas). **Valores pactuados**, não pagos. Convênios e contratos de repasse continuam em
> `fato_cgu_convenio`.

### Contexto e território

#### `fato_ibge_contexto` — 598 linhas
**Ente × ano.** `cod_ibge` (12 = estado), `nivel`, `ano`, `populacao`, `fonte_populacao`,
`pib_mil_reais`, `pib_per_capita`. 2023 sem população (o IBGE não publicou estimativa).

#### `fato_populacao_idade_escolar` — 276 linhas
**Ente × Censo (2010, 2022) × faixa.** Faixas 0–3, 4–5, 6–10, 11–14, 15–17, 18–24. `cod_ibge`,
`nivel`, `ano_censo`, `faixa`, `idade_min`, `idade_max`, `etapa_ref`, `populacao`.

#### `fato_noticia_see` — 9.630 linhas e `ponte_noticia_municipio` — 14.636 linhas
Notícias da educação de dois portais, identificados na coluna **`portal`**: *Secretaria de
Educação* (site da SEE, 835 notícias, 2022–) e *Agência de Notícias do Acre* (categoria Educação,
8.795 notícias, 2008–). Colunas: `link` (PK), `portal`, `data`, `publicado_em`, `modificado_em`
e `tags` (só da Agência), `titulo`, `categorias`, `resumo`, `texto`, `palavras`. A ponte liga cada
notícia aos municípios citados (`link`, `cod_ibge`). A mesma pauta pode aparecer nos dois portais,
cada uma com o seu link. Em agosto e setembro de 2026 a Agência quase não publica (período
eleitoral).

#### `fato_nascido_vivo` — 374 linhas
**Município de residência da mãe × ano** (SINASC). `nascidos_vivos`, `maes_10_14`, `maes_15_19`,
`pct_maes_adolescentes`, `maes_adolescentes_ate_7_anos_estudo`, `prenatal_7_ou_mais`,
`prenatal_nenhuma`, `pct_prenatal_7_ou_mais`, `baixo_peso`, `prematuros`, `situacao`
(consolidado/preliminar).

> Gravidez na adolescência no Acre: 26,8% dos nascimentos (2010) → 20,2% (2024). 2025 e 2026
> são **preliminares**.

#### `fato_foco_queimada` — 108.735 linhas
**Um foco de calor por linha**, só do **satélite de referência (AQUA_M-T)**. `foco_id`,
`data_hora`, `data`, `ano`, `mes`, `cod_ibge`, `municipio`, `latitude`, `longitude`, `bioma`,
`numero_dias_sem_chuva`, `risco_fogo`, `frp` (só 2025+).

> Os outros satélites detectam o mesmo fogo várias vezes; ficam só no `raw`. 2022 foi o pico
> (11.840 focos).

#### `fato_escola_queimada` — 18.360 linhas
**Escola × ano:** `co_entidade`, `ano`, `focos_10km` (focos de referência a até 10 km; só escolas
com coordenada).

#### `fato_conectividade_municipio` — 5.241 linhas
**Serviço × ente × mês** (Anatel). `servico` (banda_larga_fixa | telefonia_movel), `nivel`,
`cod_ibge` (12 = estado), `municipio`, `competencia`, `ano`, `mes`, `densidade` (acessos por 100
hab.), `valor_suspeito`.

> A série da Anatel tem **meses errados na origem**: `valor_suspeito = TRUE` marca o mês abaixo
> da metade ou acima do dobro da mediana dos 6 meses antes e depois. **Filtre `FALSE`.**

#### `fato_escola_conectividade` — 1.484 linhas
Estratégia Nacional de **Escolas Conectadas** (MEC): conectividade de cada escola pública, retrato
do mês mais recente publicado pelo MEC (atualização mensal; os meses anteriores ficam no
`historico`). **Uma linha por escola.** PK `co_entidade`.

| Coluna | Significado |
|---|---|
| `co_entidade`, `cod_ibge`, `nome`, `dependencia` | escola (liga com `dim_escola`) |
| `inec_nivel`, `conectada_adequada` | Indicador Escolas Conectadas, 0 a 5; **4 e 5 = conectada adequadamente** |
| `energia_situacao` | Energia Adequada / Inadequada |
| `internet_situacao` | Velocidade adequada / inadequada / não monitorada / sem informação (medidor do NIC.br + relatórios) |
| `wifi_situacao` | Wi-Fi adequado / insuficiente / Sem Wi-Fi / não monitorado |
| `diligencia_velocidade` | velocidade declarada diverge da medida pelo medidor |
| `tipo_tecnologia` | internet Terrestre / Satélite / Sem informação |
| `total_equipamentos` | desktops + tablets + portáteis (Censo 2025) |
| `politica_federal`, `servico_federal`, `status_federal`, `previsao_federal`, `entrega_federal`, `fim_servico_federal` | políticas federais (Aprender Conectado, FUST, obrigações das operadoras) e seu andamento |
| `politica_estadual`, `servico_estadual`, `status_estadual` | política estadual (Lei 14.172/2021) |
| `piec_ciclo`, `piec_pagamento`, `piec_alocou_conectividade` | PIEC: recurso da escola para conectividade |

> Acre: **69,9% das escolas conectadas adequadamente** (estaduais 72,5%, municipais 68,7%;
> urbanas 86,6%, rurais 63,3%); 507 com internet por satélite; 145 com energia inadequada.
> **É mais atual que o Censo:** 376 escolas com Inec 5 aparecem "sem internet" no Censo 2025 —
> 359 delas receberam internet do Aprender Conectado depois do Censo. Para conectividade hoje,
> use esta tabela; para a série histórica, os campos `in_internet*` do Censo.

### Histórico (camada `historico`)

#### `historico.versao` e `historico.v_resumo`
Toda versão de toda linha do `raw` (detalhes em [OPERACAO.md](OPERACAO.md), seção 3). Útil no Power BI para "o que mudou" e
"o que saiu da fonte"; para o uso comum, as tabelas do `analitico` já bastam.

## 5. Modelo de dados no Power BI

### Relacionamentos (estrela)

| De (fato) | Para (dimensão) | Cardinalidade | Filtro |
|---|---|---|---|
| `fato_censo_escola`, `fato_inep_indicador`, `fato_ideb`, `fato_inse_escola`, `fato_escola_queimada`, `fato_escola_conectividade` `.co_entidade` | `dim_escola.co_entidade` | N:1 | único |
| `dim_escola_geo.co_entidade` | `dim_escola.co_entidade` | **1:1** | único (ou mescle as colunas na `dim_escola` no Power Query) |
| `dim_escola.cod_ibge` | `dim_municipio.cod_ibge` | N:1 | único |
| `fato_*.cod_ibge` (censo, indicador, ideb, saeb, alfabetização, PND, transferências, tesouro, siconfi, siope, emenda, convênio, obra, compra, contexto, população, benefício, nascido vivo, queimada, conectividade) e `dim_estabelecimento_saude.cod_ibge` | `dim_municipio.cod_ibge` | N:1 | único |
| `ponte_noticia_municipio.cod_ibge` | `dim_municipio.cod_ibge` | N:1 | único |
| `ponte_noticia_municipio.link` | `fato_noticia_see.link` | N:1 | **bidirecional** |
| fatos com data (`data`, `competencia`, `data_empenho`…) | `dim_calendario.data` | N:1 | único |
| fatos anuais (`ano`, `exercicio`, `edicao`, `ano_censo`) | `dim_ano.ano` | N:1 | único |
| fatos de educação `.rede_id` | `dim_rede.rede_id` | N:1 | único |
| fatos de educação `.etapa_id` | `dim_etapa.etapa_id` | N:1 | único |

**Cuidados:**
- **Filtro de núcleo regional:** use `dim_municipio.regional` (vale para todas as fatos ligadas ao município). Na `fato_censo_escola` também há `regional` por escola (é o mesmo valor).
- Linhas de **estado** (`cod_ibge = 12`) aparecem como "(Em branco)" ao filtrar por município.
- Não relacione `dim_escola` com fatos municipais (Saeb, transferências): o caminho é `dim_municipio`.
- `fato_populacao_idade_escolar` usa `ano_censo` (2010, 2022): combine com o Censo Escolar do mesmo ano.
- Opcional: tabela `dOrgaoEstadual` mapeando os nomes históricos de `orgao` da
  `fato_despesa_estado_educacao` para SEE / FUNDEB / Educação profissional.

## 6. Medidas DAX sugeridas

```DAX
-- Matrículas
Matrículas EB = SUM ( fato_censo_escola[qt_mat_bas] )
Matrículas Médio = SUM ( fato_censo_escola[qt_mat_med] )
Escolas ativas =
    CALCULATE ( DISTINCTCOUNT ( fato_censo_escola[co_entidade] ),
        fato_censo_escola[situacao_funcionamento] = "Em atividade" )

-- Taxa de atendimento 15-17 (usar 2022 no Censo Escolar e no IBGE)
População 15-17 =
    CALCULATE ( SUM ( fato_populacao_idade_escolar[populacao] ),
        fato_populacao_idade_escolar[faixa] = "15 a 17 anos" )
Taxa atendimento EM (aprox.) = DIVIDE ( [Matrículas Médio], [População 15-17] )

-- Indicador do Inep já agregado (sempre fixar nível/rede/localização)
Taxa de aprovação =
    CALCULATE ( AVERAGE ( fato_inep_indicador[valor] ),
        fato_inep_indicador[medida] = "taxa_aprovacao",
        fato_inep_indicador[localizacao] = "Total" )

-- Ideb vs meta
Ideb = MAX ( fato_ideb[ideb] )
Meta Ideb = MAX ( fato_ideb[meta] )
Atingiu a meta = IF ( [Ideb] >= [Meta Ideb], "Sim", "Não" )

-- Saeb: % nos níveis mais baixos
% nível 0-1 =
    CALCULATE ( SUM ( fato_saeb[valor] ), fato_saeb[medida] IN { "nivel_0", "nivel_1" } )

-- Gasto
Despesa liquidada (SICONFI) =
    CALCULATE ( SUM ( fato_siconfi_despesa_educacao[despesa_liquidada] ),
        fato_siconfi_despesa_educacao[subfuncao] = "Total Educação",
        fato_siconfi_despesa_educacao[grupo] = "Exceto intra-orçamentárias" )
Despesa por aluno (estado) = DIVIDE ( [Despesa liquidada (SICONFI)], [Matrículas EB] )
Pago Portal AC = SUM ( fato_despesa_estado_educacao[valor_pago] )

-- Transferências federais
PDDE = CALCULATE ( SUM ( fato_transferencia_educacao[valor] ),
        fato_transferencia_educacao[programa] = "PDDE" )
PNAE por aluno = DIVIDE (
    CALCULATE ( SUM ( fato_transferencia_educacao[valor] ),
        fato_transferencia_educacao[programa] = "PNAE" ),
    [Matrículas EB] )

-- SIOPE (aplicação em MDE)
% MDE = CALCULATE ( MAX ( fato_siope_indicador[valor] ),
        fato_siope_indicador[co_indicador] = "1.1",
        fato_siope_indicador[periodo] = 6 )

-- Obras atuais (sem as removidas da fonte)
Obras atuais = CALCULATE ( COUNTROWS ( fato_obra_educacao ),
        fato_obra_educacao[removida_da_fonte] == FALSE () )

-- Prova Nacional Docente: media ponderada (vale em qualquer recorte)
PND inscritos = SUM ( fato_pnd[inscritos] )
PND nota geral media = DIVIDE ( SUM ( fato_pnd[soma_nt_ger] ), SUM ( fato_pnd[presentes_validos] ) )
PND % presentes = DIVIDE ( SUM ( fato_pnd[presentes_validos] ), [PND inscritos] )
```

**Painel de pontos críticos (escolas em atividade, último ano):**

```DAX
Escolas ativas último ano =
    CALCULATE ( DISTINCTCOUNT ( fato_censo_escola[co_entidade] ),
        fato_censo_escola[situacao_funcionamento] = "Em atividade",
        fato_censo_escola[ano] = MAX ( fato_censo_escola[ano] ) )
Inclusão sem sala de recursos =
    CALCULATE ( [Escolas ativas último ano],
        fato_censo_escola[qt_mat_esp_cc] > 0,
        fato_censo_escola[in_sala_atendimento_especial] == FALSE () )
Sem água potável =
    CALCULATE ( [Escolas ativas último ano], fato_censo_escola[in_agua_potavel] == FALSE () )
-- Coluna calculada: índice de carências por escola e ano
Carências =
    INT ( fato_censo_escola[qt_mat_esp_cc] > 0
          && fato_censo_escola[in_sala_atendimento_especial] == FALSE () )
  + INT ( fato_censo_escola[in_agua_potavel] == FALSE () )
  + INT ( fato_censo_escola[in_energia_rede_publica] == FALSE () )
  + INT ( fato_censo_escola[in_acessibilidade_inexistente] == TRUE () )
  + INT ( fato_censo_escola[in_local_func_predio_escolar] == FALSE () )
  + INT ( fato_censo_escola[in_internet_alunos] == FALSE () )
  + INT ( fato_censo_escola[in_cozinha] == FALSE () )
  + INT ( fato_censo_escola[in_banheiro] == FALSE () )
```

Use `==` (igualdade estrita): em DAX `BLANK() = FALSE()` é verdadeiro, e um campo que não existe
no ano seria contado como carência.

## 7. Páginas de painel e análises possíveis

| Página | Perguntas | Tabelas |
|---|---|---|
| **Panorama da rede** | Escolas, matrículas, turmas e docentes por rede, município e zona desde 2010 | `fato_censo_escola`, `dim_escola`, `dim_municipio` |
| **Infraestrutura e mapa** | Escolas sem internet, água, energia, esgoto ou acessibilidade, e onde estão | `fato_censo_escola`, `dim_escola_geo` |
| **Pontos críticos** | Escolas que acumulam carências (receita na seção 6) | `fato_censo_escola`, `dim_escola`, `fato_ideb` |
| **Fluxo escolar** | Abandono, reprovação e distorção por etapa, rede, zona e escola | `fato_inep_indicador` |
| **Corpo docente e gestão** | Candidatos a professor (PND: inscritos e nota por área), formação (curso superior, adequação), estabilidade (regularidade docente), esforço docente, vínculo efetivo × temporário (2025), remuneração média por rede, complexidade de gestão das escolas — por núcleo regional, município e escola | `fato_inep_indicador`, `fato_censo_escola` |
| **Condições de oferta** | Alunos por turma, horas-aula (tempo integral), formação docente | `fato_inep_indicador` |
| **Aprendizagem — Ideb** | Evolução, meta, componente que puxa (nota ou fluxo) | `fato_ideb` |
| **Aprendizagem — Saeb** | % de alunos nos níveis mais baixos; capital × interior, rede | `fato_saeb` |
| **Alfabetização na idade certa** | % de crianças alfabetizadas no 2º ano por município e rede; quem está abaixo da meta do CNCA; evolução 2024 → 2025 | `fato_alfabetizacao` |
| **Nível socioeconômico** | Escolas que vão **melhor do que o INSE prevê** | `fato_inse_escola`, `fato_ideb` |
| **Financiamento** | Mínimo em MDE, Fundeb no magistério, gasto por subfunção e por aluno | `fato_siope_indicador`, `fato_siconfi_despesa_educacao`, `fato_censo_escola` |
| **Despesa estadual** | Empenhado, liquidado e pago por SEE/FUNDEB/IEPTEC; credores; folha × custeio | `fato_despesa_estado_educacao` |
| **Transferências federais** | PNAE, PDDE (por escola), PNATE, Fundeb, Salário-Educação | `fato_transferencia_educacao`, `fato_tesouro_transferencia` |
| **Obras e compras** | Obras em execução/paralisadas; o que se compra, por quem e como | `fato_obra_educacao`, `fato_compra_educacao` |
| **Emendas e convênios** | Parlamentares que destinam recursos à educação; convênios FNDE | `fato_cgu_emenda`, `fato_cgu_convenio` |
| **Contexto e atendimento** | População em idade escolar, taxa de atendimento, PIB × resultados | `fato_populacao_idade_escolar`, `fato_ibge_contexto` |
| **Vulnerabilidade social** | Dependência de Bolsa Família/BPC × abandono e distorção | `fato_beneficio_social`, `fato_inep_indicador` |
| **Saúde e adolescência** | Gravidez na adolescência × abandono no médio; UBS por município | `fato_nascido_vivo`, `dim_estabelecimento_saude` |
| **Acesso e isolamento** | Escolas só por rio ou ramal; distância até estrada e UBS; terra indígena | `dim_escola_geo`, `fato_censo_escola`, `fato_ideb` |
| **Conectividade** | Quais escolas estão conectadas adequadamente (energia, velocidade, Wi-Fi)? Satélite × terrestre; andamento do Aprender Conectado; banda larga e móvel por 100 hab. × Ideb | `fato_escola_conectividade`, `fato_conectividade_municipio`, `fato_censo_escola` |
| **Áreas protegidas** | Escolas em Resex, parques e florestas nacionais | `dim_escola_geo`, `dim_unidade_conservacao` |
| **Queimadas** | Meses e municípios com mais focos; anos de fumaça × rendimento | `fato_foco_queimada`, `fato_escola_queimada` |
| **Comunicação da SEE** | Temas e municípios nas notícias | `fato_noticia_see`, `ponte_noticia_municipio` |
| **Atualização** | Cartão "última atualização" (precisa de leitura no `controle`) | `controle.execucao` |

**Cruzamentos de alto valor:** Ideb/Saeb × infraestrutura; abandono no médio × tempo integral ×
distorção; PDDE por escola × resultados; gasto por aluno × Ideb; atendimento 4–5 e 15–17 por município.

## 8. Qualidade e validações realizadas

| Verificação | Resultado |
|---|---|
| Ideb = N × P | nenhuma divergência nas 5.130 linhas com Ideb |
| Aprovação Indicadores × Ideb (rede estadual) | idênticas (ex.: 2025: 97,1 / 93,9 / 89,0) |
| Códigos do Ideb 2025 | desalinhados na fonte; o SQL usa os rótulos, validados contra N × P |
| Saeb — % por nível | somam 100% em todas as combinações; sem duplicatas |
| Duplicatas em `fato_inep_indicador` | zero (inclusive nos 6 indicadores acrescentados) |
| Prova Nacional Docente | `fato_pnd` soma os mesmos 5.992 inscritos e 3.758 presentes do raw; 17 áreas com nome pelo dicionário do Inep |
| Indicadores acrescentados do Inep | 226 arquivos, 123.603 linhas do Acre; as 1.521 escolas com complexidade de gestão em 2025 casam com `dim_escola`; níveis de esforço docente somam 100% em todas as escolas |
| População do Acre — Censo 2022 | 830.018 (oficial) |
| Censo Escolar 2025 | 1.678 escolas e 242.727 matrículas |
| Despesas do Portal AC | cada arquivo conferido contra o total do portal; 2025: R$ 2,42 bi ≈ 86% da Educação no SICONFI |
| Municípios (Tesouro, emendas, queimadas, CNES, benefícios, INSE) | 100% casados com o IBGE |
| Obras do ObrasGov no Acre (todas as áreas) | 1.724 na API pública em 30/11/2026 (a API antiga, com paginação instável, chegou a 1.488); 101 das 195 de educação com município e 193 com coordenada |
| SINASC 2022 | 14.483 nascidos vivos (igual ao DATASUS) |
| Queimadas — satélite de referência | set/2024: 3.855 focos no arquivo anual = 3.855 no mensal |
| Benefícios (CGU) | Acre dez/2024: 132.959 famílias no Novo Bolsa Família; R$ 1,11 bi no ano |
| Coordenadas Catálogo × CNEFE | mediana 24 m, 94% a menos de 1 km |
| Escolas Conectadas (MEC) | 1.484 escolas, todas casadas com `dim_escola`; todas as públicas em atividade no Censo 2025 estão na base |
| Alfabetização (CNCA) | % da rede municipal nos microdados = planilha oficial de metas nos 22 municípios; níveis somam 100% em todas as 115 linhas |

## 9. Armadilhas — resumo rápido

1. **Fundeb em duas tabelas** (`fato_tesouro_transferencia` e `fato_transferencia_educacao`) — não somar.
2. **`fato_inep_indicador` é longo:** filtre indicador + medida + etapa + nível + rede + localização; taxas não se somam.
3. **Saeb tem três totais de rede** — escolha um.
4. **Ideb não se soma nem se tira média simples.**
5. **`cod_ibge = 12` é o estado** e não existe na `dim_municipio`.
6. **PNCP:** registro de preços é teto; a SEICT compra para a SEE.
7. **Portal AC:** nomes de órgão mudam por ano; inclua o FUNDEB; IDM = antecessor do IEPTEC.
8. **Inícios diferentes:** SIOPE para em 2019; SICONFI começa em 2015; emendas em 2014; PNCP efetivo em 2022.
9. **Docentes somados entre escolas = vínculos**, não pessoas.
10. **Coordenadas:** só 65% das escolas ativas; use o município como fallback no mapa.
11. **INSE tem duas escalas** (`metodologia`).
12. **Bolsa Família → Auxílio Brasil → Novo BF:** use `politica`; `beneficiarios` não soma entre meses.
13. **SINASC 2025–2026 é preliminar.**
14. **Queimadas:** só o satélite de referência; não compare com painéis que somam todos os satélites.
15. **CNES é retrato atual:** estabelecimentos fechados no passado não aparecem.
16. **`acesso_estimado` usa o OpenStreetMap**, incompleto em ramais; distâncias em linha reta.
17. **Anatel:** filtre `valor_suspeito = FALSE`.
18. **Obras removidas da fonte continuam em `fato_obra_educacao`:** filtre `removida_da_fonte = FALSE` para o retrato atual.
19. **Campos do Censo que não existem num ano são NULL**; em DAX use `==` (seção 6).
20. **O `historico` começa em 19/11/2026** (ObrasGov desde 17/11): mudanças anteriores não estão lá.
21. **Alfabetização (`fato_alfabetizacao`):** escolha uma rede por visual; metas só na rede municipal; série começa em 2024 (o Acre não participou em 2023); sem resultado por escola.
22. **Conectividade:** `fato_escola_conectividade` é o retrato do mês (MEC) e pode divergir do Censo do ano; Inec 4 e 5 = adequada; federais (IFAC etc.) aparecem com nível 0 por não estarem no monitoramento.
23. **Complexidade de gestão (`icg_nivel`) é categoria**, não nota: conte escolas por nível; não tire média. Remuneração docente só existe por município/estado e para em 2021.
24. **Núcleo regional:** os nomes de `regional` (`fato_censo_escola`) foram inferidos pelos municípios de cada código do Censo; confirmar com a SEE antes de publicar.
25. **PND:** município é onde o candidato fez a prova (só 3 no Acre), não onde mora; são candidatos, não professores da rede; média de nota não se soma (use `soma_*`).
26. **Textos normalizados no `analitico`:** para buscar o texto exatamente como veio da fonte, use o `raw` (ou o `historico`). Siglas fora da lista de `staging.siglas_texto()` ficam em minúsculo nos textos longos.
