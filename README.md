# Dados públicos da educação do Acre

[English version](README.en.md)

Plataforma de dados que reúne, num PostgreSQL, o que existe de dado aberto sobre a educação do
Acre: cerca de 30 fontes oficiais (Inep, IBGE, Tesouro, FNDE, CGU, PNCP, ObrasGov, DATASUS, INPE,
Anatel, MEC e o Portal da Transparência do Estado), coletadas todos os dias, versionadas e
transformadas num modelo estrela pronto para Power BI.

O ponto de partida foi um problema comum em secretarias de educação: os dados existem, mas estão
espalhados em dezenas de portais, cada um com um formato, uma frequência e uma instabilidade
diferentes. Cruzar Ideb com infraestrutura da escola, gasto por aluno com transferência federal,
ou abandono escolar com renda e distância até a unidade de saúde mais próxima exigia semanas de
planilha. Aqui isso vira uma consulta.

| | |
|---|---|
| Fontes | ~30 órgãos, 32 coletores |
| Série histórica | desde 2010 na maioria das fontes |
| Modelo analítico | 37 tabelas (dimensões e fatos), 749 colunas, todas descritas no banco |
| Histórico | mais de 1,1 milhão de versões de linhas guardadas; nada que entra é apagado |
| Rotina | diária, 40 a 60 min, incremental; repescagem automática ao meio-dia |
| Stack | Python 3.12, PostgreSQL 18, Docker Compose, SQL, cron |

## Sumário

1. [Arquitetura](#1-arquitetura)
2. [Decisões de engenharia](#2-decisões-de-engenharia)
3. [O que dá para analisar](#3-o-que-dá-para-analisar)
4. [Como rodar](#4-como-rodar)
5. [Estrutura do repositório](#5-estrutura-do-repositório)
6. [Documentação](#6-documentação)
7. [Autores](#7-autores)

---

## 1. Arquitetura

```mermaid
flowchart LR
    subgraph Fontes["~30 fontes públicas"]
        F1[APIs REST<br/>PNCP, CGU, ObrasGov,<br/>Transferegov, CNES]
        F2[Arquivos e FTP<br/>Inep, DATASUS, FNDE,<br/>Tesouro, IBGE, INPE]
        F3[Exportações manuais<br/>Portal AC, Catálogo Inep]
    end
    Fontes --> COL[Coletores Python<br/>job Docker diário]
    subgraph PG["PostgreSQL 18"]
        RAW[(raw<br/>cópia fiel da fonte)] --> HIS[(historico<br/>toda versão de toda linha)]
        RAW --> STG[(staging<br/>funções de tratamento)]
        STG --> ANA[(analitico<br/>modelo estrela)]
        HIS --> ANA
        ANA --> CAT[(catalogo<br/>dicionário vivo)]
    end
    COL --> RAW
    COL --> GEO[Etapa geográfica<br/>shapely + rapidfuzz]
    GEO --> ANA
    ANA -->|usuário leitura_bi| BI[Power BI / Superset]
```

| Camada | O que é |
|---|---|
| `raw` | cópia fiel da fonte, como ela veio hoje; nenhuma correção é feita aqui |
| `historico` | toda versão de toda linha que já passou pelo `raw`, com a data em que apareceu e a data em que saiu; protegida contra exclusão pelo próprio banco |
| `staging` | funções SQL de tratamento (texto, números, datas, chaves) |
| `analitico` | dimensões (`dim_*`) e fatos (`fato_*`) prontos para o BI, recalculados inteiros a cada rodada |
| `catalogo` | descrição, grão, fonte, frequência e situação de cada tabela e coluna do `analitico` |
| `controle` | log de cada execução, assinaturas das fontes e do SQL |

A rotina diária (`orquestracao/executar.py`) roda em quatro etapas: **coleta** (cada coletor
pergunta à fonte se algo mudou e só baixa o que é novo), **histórico** (versiona o `raw`),
**SQL** (recria o `analitico`, arquivo por arquivo) e **etapa geográfica** (coordenadas e
distâncias por escola).

---

## 2. Decisões de engenharia

**Incremental de verdade, fonte por fonte.** Cada coletor usa o que a fonte oferece para saber se
mudou: data de atualização da API (ObrasGov, Transferegov), ETag e tamanho dos arquivos (Censo
Escolar, Saeb), só os meses ou bimestres novos (SICONFI, CGU), registros editados desde a última
coleta (PNCP, notícias) ou, quando a fonte não informa nada, o hash do conteúdo. Sem mudança, o
coletor termina sem tocar no banco. A estratégia de cada uma das 32 está em
[docs/OPERACAO.md](docs/OPERACAO.md#53-estratégia-por-fonte).

**Nada é apagado, e o banco garante isso.** Portais do governo corrigem e removem registros: uma
obra some do ObrasGov, uma despesa é estornada, uma licitação muda de situação. O `raw` espelha a
fonte de hoje, e uma etapa de histórico guarda cada linha distinta em JSONB, com `incluido_em` e
`removido_em`. Triggers por linha, por comando e event triggers bloqueiam `DELETE`, `UPDATE` de
conteúdo, `TRUNCATE`, `DROP` e `ALTER` no schema `historico` para qualquer usuário, inclusive o
dono do banco. Se um coletor quebrado trouxer menos da metade das linhas, nada é marcado como
removido.

**SQL que não roda à toa.** Os arquivos pesados do `analitico` declaram no cabeçalho de quais
tabelas do `raw` dependem. Antes de rodar, a orquestração monta uma assinatura com o hash do
arquivo, o hash das funções de staging e a última mudança de conteúdo de cada fonte no histórico.
Se nada mudou, o arquivo é pulado: isso tirou cerca de 13 minutos da rotina diária.

**Falha isolada, recuperação automática.** Cada coletor e cada arquivo SQL roda separado; quem
falha mantém a última carga boa e o painel continua de pé. Erros de rede, 429 e 5xx têm até 5
tentativas com espera crescente; quem ainda falhar tenta de novo no fim da rodada, e uma
repescagem ao meio-dia pega as APIs que ficam fora do ar de madrugada (o PNCP dá 503 quase toda
noite entre 2h e 3h, e por isso ganhou horário próprio).

**Fontes instáveis tratadas uma a uma.** A API antiga do ObrasGov paginava sem ordem fixa (obras
sumiam e voltavam entre varreduras); a do CNES mudou o significado de `offset` sem aviso; o Inep e
a FUNAI não enviam o certificado intermediário; o gov.br recusa `HEAD`. Cada caso tem um
tratamento no coletor e está documentado.

**Dicionário de dados que não envelhece.** Toda tabela e coluna do `analitico` é descrita em SQL
(`995_dicionario.sql`), vai para o banco como `COMMENT` (aparece no Power BI e no DBeaver) e gera o
[catálogo](docs/CATALOGO_DE_DADOS.md). O arquivo falha se alguma coluna nova ficar sem descrição.

**Geografia sem PostGIS.** Coordenadas de escola vêm do Censo, do Catálogo do Inep e, quando
faltam, do endereço casado com o CNEFE do IBGE por similaridade de texto (`rapidfuzz`). As
distâncias até a unidade de saúde mais próxima, unidades de conservação, terras indígenas e focos
de queimada são calculadas em Python com `shapely`, sem trocar a imagem do banco.

**Dados pessoais fora do caminho.** Só entram dados públicos. CPF de fornecedor pessoa física
(PNCP, Portal da Transparência) é mascarado na coleta, e o usuário do BI só lê o `analitico`.

---

## 3. O que dá para analisar

| Área | Tabelas | Exemplos de pergunta |
|---|---|---|
| Rede e oferta | `dim_escola`, `fato_censo_escola`, `dim_escola_geo` | quantas escolas rurais sem energia ou internet? onde estão as matrículas de tempo integral? |
| Fluxo e aprendizagem | `fato_ideb`, `fato_saeb`, `fato_inep_indicador`, `fato_alfabetizacao`, `fato_inse_escola` | Ideb e proficiência por rede e município; distorção idade-série; alfabetização no 2º ano |
| Financiamento | `fato_siconfi_despesa_educacao`, `fato_siope_indicador`, `fato_tesouro_transferencia`, `fato_transferencia_educacao` | quanto o estado gasta em educação e quanto vem da União? Fundeb e PNAE |
| Execução | `fato_obra_educacao`, `fato_compra_educacao`, `fato_contrato_educacao`, `fato_despesa_estado_educacao`, `fato_cgu_emenda` | obras paralisadas; compras e contratos por unidade; empenhado, liquidado e pago |
| Contexto e território | `fato_ibge_contexto`, `fato_beneficio_social`, `fato_nascido_vivo`, `fato_foco_queimada`, `fato_conectividade_municipio` | população em idade escolar; Bolsa Família; queimadas perto da escola |

Cruzamentos que o modelo permite: Ideb e Saeb × infraestrutura da escola; abandono no ensino
médio × tempo integral × distância; gasto por aluno × resultado; obras × matrículas.

---

## 4. Como rodar

Pré-requisitos: Docker com Compose e uns 5 GB livres.

```bash
git clone https://github.com/bivizz-e-jentech/dados-publicos-educacao-acre.git
cd dados-publicos-educacao-acre
cp .env.example .env          # troque as senhas; CGU_API_KEY é gratuita no Portal da Transparência

docker compose up -d dados-postgres          # cria o banco (schemas, usuário de leitura)
docker compose build coletor
docker compose run --rm coletor              # rotina completa (a primeira carga leva algumas horas)
```

Para testar só uma fonte, rápida:

```bash
docker compose run --rm coletor python -m orquestracao.executar ibge_municipios
docker exec -it dados-postgres psql -U etl -d dados_publicos \
  -c "select coletor, status, linhas, inicio from controle.execucao order by id desc limit 10"
```

O banco fica em `localhost:5434`, banco `dados_publicos`. Para o Power BI, use o usuário
`leitura_bi` (definido no `.env`) e as tabelas do schema `analitico`. Para agendar a rotina:
`crontab orquestracao/crontab.txt` ([docs/OPERACAO.md](docs/OPERACAO.md), seção 4).

---

## 5. Estrutura do repositório

```text
├── coletores/                 um arquivo por fonte; contrato comum em base.py
│   ├── base.py                classe Coletor: verificar → baixar → carregar → validar, retry HTTP, log
│   ├── planilhas.py           leitor genérico das planilhas do Inep (cabeçalhos que mudam todo ano)
│   ├── inep*.py               Censo Escolar, Catálogo, indicadores, Ideb, Saeb, INSE, PND, alfabetização
│   ├── ibge*.py, geo.py       municípios, população, malhas, CNEFE, OpenStreetMap, FUNAI, MMA
│   ├── tesouro.py, siconfi.py, siope.py, cgu*.py, transferegov.py   financiamento e transferências
│   ├── obrasgov.py, pncp*.py, transparencia_ac.py                   obras, compras, contratos, despesas
│   ├── cnes.py, sinasc.py, inpe_queimadas.py, anatel.py, mec_escolas_conectadas.py
│   └── see_noticias.py, agencia_noticias.py                         notícias de educação
├── orquestracao/
│   ├── executar.py            rotina: ordem dos coletores, segunda tentativa, histórico, SQL, geo
│   ├── historico.py / .sql    versionamento do raw e as travas do schema historico
│   ├── geo_escolas.py         coordenadas e distâncias por escola
│   ├── catalogo.py            gera docs/CATALOGO_DE_DADOS.md a partir do banco
│   ├── sondar_fontes.py       teste rápido de disponibilidade das fontes
│   └── crontab.txt            agendamento
├── sql/
│   ├── init/                  roda uma vez, na criação do banco
│   ├── staging/               funções de tratamento
│   └── analitico/NNN_*.sql    uma tabela (ou grupo) por arquivo, em ordem numérica
├── docs/                      documentação detalhada
├── docker-compose.yml, Dockerfile, requirements.txt, .env.example
```

---

## 6. Documentação

| Documento | O que tem |
|---|---|
| [docs/DADOS_PUBLICOS.md](docs/DADOS_PUBLICOS.md) | cada fonte, o que ficou de fora e por quê, dicionário comentado, modelo no Power BI, medidas DAX, ideias de painel, validações e armadilhas de cada fonte |
| [docs/CATALOGO_DE_DADOS.md](docs/CATALOGO_DE_DADOS.md) | catálogo gerado do banco: cada tabela e coluna do `analitico` |
| [docs/OPERACAO.md](docs/OPERACAO.md) | Docker, histórico, rotina, política de atualização por fonte, monitoramento, backup, problemas comuns |
| [docs/DESENVOLVIMENTO.md](docs/DESENVOLVIMENTO.md) | como adicionar uma fonte, testar e as convenções do código |

---

## 7. Autores

Projeto desenvolvido por **João** e **Denisson**, da Bivizz e Jen Tech.

Os dados são públicos e pertencem aos órgãos que os publicam; este repositório contém apenas o
código de coleta e tratamento.
