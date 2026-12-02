# Operação

Como os containers estão montados, como funciona a rotina diária, qual é a política de
atualização de cada fonte, como o histórico protege o que já foi coletado e como monitorar e
manter o ambiente.

Visão geral do projeto no [README](../README.md); tabelas e uso no BI em
[DADOS_PUBLICOS.md](DADOS_PUBLICOS.md) e [CATALOGO_DE_DADOS.md](CATALOGO_DE_DADOS.md).

## Sumário

1. [Visão geral](#1-visão-geral)
2. [Docker](#2-docker)
3. [Histórico de versões (nada é apagado)](#3-histórico-de-versões-nada-é-apagado)
4. [Rotina diária](#4-rotina-diária)
5. [Política de atualização](#5-política-de-atualização)
6. [Rotinas manuais](#6-rotinas-manuais)
7. [Monitoramento](#7-monitoramento)
8. [Problemas comuns](#8-problemas-comuns)
9. [Backup](#9-backup)
10. [Expor o banco para um BI externo](#10-expor-o-banco-para-um-bi-externo)

---

## 1. Visão geral

```mermaid
flowchart LR
    subgraph HOST["Servidor Linux (relógio em UTC)"]
        CRON[cron<br/>07:00 UTC = 02:00 Rio Branco] -->|docker compose run --rm -T coletor| COL[container coletor<br/>job temporário]
        COL -->|rede Docker interna| PG[(dados-postgres<br/>PostgreSQL 18<br/>banco dados_publicos)]
        COL --> DADOS[dados/raw/<br/>arquivos originais]
        COL --> LOGS[logs/]
    end
    FONTES[~30 fontes públicas<br/>APIs, FTP, downloads] --> COL
    PG -->|usuário leitura_bi<br/>schema analitico| BI[Power BI / Superset]
```

| Peça | O que é | Fica rodando? |
|---|---|---|
| `dados-postgres` | PostgreSQL 18 com o banco `dados_publicos` | sim (`restart: unless-stopped`) |
| `coletor` | imagem Python que coleta, versiona e transforma | não: sobe pelo cron, roda e é removido |
| cron | agenda a rotina | sim (crontab de um usuário do grupo `docker`) |

### Variáveis do `.env`

| Variável | Uso |
|---|---|
| `PG_DB`, `PG_USER`, `PG_PASSWORD` | banco e superusuário `etl` (usado pelos coletores) |
| `PG_PORT`, `PG_BIND` | porta publicada (5434) e interface (`127.0.0.1` por padrão) |
| `PG_HOST`, `PG_PORT_INTERNA` | só se o banco estiver em outro servidor |
| `BI_READ_USER`, `BI_READ_PASSWORD` | usuário de leitura do BI (criado pelo `sql/init`) |
| `CGU_API_KEY` | chave da API do Portal da Transparência (CGU): emendas, convênios, benefícios |
| `SEGUNDA_TENTATIVA_ESPERA_MIN` (opcional) | minutos até a segunda tentativa dos coletores que falharam (padrão 15) |
| `*_ANO_INICIAL` (opcionais) | primeiro ano de carga por fonte: `INEP_`, `CGU_`, `CGU_TRANSF_`, `TESOURO_`, `SICONFI_`, `SIOPE_`, `SAEB_`, `PNCP_`, `SINASC_`, `INPE_` |
| `SQL_SEM_PULAR` (opcional) | `1` roda todo o SQL, mesmo o de fontes sem mudança (seção 4.6) |

---

## 2. Docker

| | `dados-postgres` | `coletor` |
|---|---|---|
| Imagem | `postgres:18` (oficial) | construída do `Dockerfile` |
| Quando roda | sempre (`restart: unless-stopped`) | só com `docker compose run` (perfil `job`; `docker compose up` não o sobe) |
| Porta | `${PG_BIND}:${PG_PORT} → 5432` (padrão `127.0.0.1:5434`) | — |
| Volumes | `pgdata` → `/var/lib/postgresql`<br/>`./sql/init` → scripts de criação (só leitura) | `./dados` → `/app/dados`<br/>`./logs` → `/app/logs` |
| Configuração | `POSTGRES_*` e `BI_READ_*` do `.env` | `env_file: .env`; aponta para `dados-postgres:5432` |
| Fuso | `TZ=America/Rio_Branco` | `TZ=America/Rio_Branco` |
| Saúde | `pg_isready` a cada 10 s | espera o banco estar saudável (`depends_on`) |

**Imagem do coletor:** `python:3.12-slim` + `libarchive-tools` (bsdtar, para os `.rar` do Saeb);
instala o `requirements.txt` e copia `coletores/`, `orquestracao/` e `sql/` para `/app`.

> **O código e o SQL vão dentro da imagem.** O cron usa a imagem já construída: depois de mudar
> qualquer arquivo de código ou SQL, rode `docker compose build coletor`.

**Criação do banco (`sql/init/01_estrutura.sh`):** roda uma única vez, quando o volume é criado.
Cria os schemas `raw`, `staging`, `analitico` e `controle`, a tabela `controle.execucao` e o
usuário `leitura_bi`, com leitura do `analitico`. O schema `historico` e as tabelas de controle
do PNCP são criados pela própria rotina.

```bash
docker compose up -d dados-postgres                 # subir o banco
docker compose build coletor                        # reconstruir a imagem depois de mudar código/SQL
docker compose run --rm coletor                     # rotina completa, à mão
docker exec -it dados-postgres psql -U etl -d dados_publicos   # console SQL
```

**Cuidados:**
- Nunca rode `docker compose down -v`: o `-v` apaga o volume com o banco.
- Duas rotinas ao mesmo tempo concorrem pelas mesmas tabelas. O cron se protege com `flock`;
  ao rodar à mão, confira antes: `docker ps | grep coletor-run`.

---

## 3. Histórico de versões (nada é apagado)

O `raw` espelha a fonte de hoje: quando o ObrasGov tira uma obra, o Portal corrige uma despesa
ou uma licitação muda de situação, a linha antiga sai do `raw`. Por isso, logo depois dos
coletores, `orquestracao/historico.py` guarda **toda linha de toda tabela raw** em
`historico.versao` (~1,1 milhão de versões na carga inicial de 19/11/2026; ~1 min por dia).

| Coluna | O que é |
|---|---|
| `tabela` | tabela do `raw` de onde veio |
| `dados` | a linha inteira em JSONB (sem `data_coleta`) |
| `hash`, `ocorrencia` | identidade do conteúdo; linhas idênticas são numeradas (não perde contagem) |
| `incluido_em` | execução em que essa versão apareceu |
| `removido_em` | execução em que sumiu da fonte ou foi alterada (`NULL` = ainda vale) |

**Regras:**
- Linha nova ou alterada entra como nova versão; a que some **fica**, só recebe `removido_em`.
- Se o `raw` de uma tabela vier com menos da metade das linhas ativas (coletor quebrado), nada é
  marcado como removido e o aviso fica no log.
- **Campos instáveis** (a fonte devolve um valor diferente a cada consulta sem o dado mudar)
  ficam fora da comparação em `NORMALIZAR` (`historico.py`), mas continuam guardados em `dados`.
  Hoje: `subTipos[].idTipo` do ObrasGov. Se o `v_resumo` mostrar centenas de versões novas por
  dia numa tabela sem motivo, procure um campo assim.
- Coluna nova na fonte não quebra nada: versões antigas ficam com o formato antigo no JSONB.

**Consultas úteis:**

```sql
SELECT * FROM historico.v_resumo;                     -- por tabela: atuais, guardadas, desde quando

-- tudo o que saiu da fonte nos últimos 30 dias
SELECT tabela, count(*) FROM historico.versao
WHERE removido_em > now() - interval '30 days' GROUP BY 1;

-- todas as versões de uma compra do PNCP
SELECT incluido_em, removido_em, dados->>'situacao', dados->>'valor_homologado'
FROM historico.versao
WHERE tabela = 'pncp_contratacoes_educacao' AND dados->>'numero_controle_pncp' = '...'
ORDER BY incluido_em;

-- reconstruir versões no formato da tabela raw
SELECT r.* FROM historico.versao v,
     jsonb_populate_record(NULL::raw.obrasgov_projetos, v.dados) r
WHERE v.tabela = 'obrasgov_projetos' AND v.removido_em IS NOT NULL;
```

**Proteção:** no `historico` só é possível incluir versões e preencher `removido_em`. DELETE,
UPDATE do conteúdo, TRUNCATE, DROP e ALTER (inclusive desligar os triggers) são barrados pelo
próprio banco para qualquer usuário, inclusive o `etl` (triggers e event triggers em
`historico.sql`). O resto do banco segue livre. Isso impede acidente, não sabotagem: uma
correção deliberada exige desligar a trava de propósito, numa transação:

```sql
BEGIN;
ALTER EVENT TRIGGER historico_bloqueia_alter DISABLE;
ALTER TABLE historico.versao DISABLE TRIGGER versao_protege_linha;
-- ... correção ...
ALTER TABLE historico.versao ENABLE TRIGGER versao_protege_linha;
ALTER EVENT TRIGGER historico_bloqueia_alter ENABLE;
COMMIT;
```

**Registro de correções:** em 19/11/2026, remoções falsas de obras do ObrasGov (causadas por uma
falha de paginação do coletor, já corrigida, e pelo campo instável `idTipo`) foram consolidadas em
uma versão por obra.

---

## 4. Rotina diária

### 4.1 O agendamento

Arquivo versionado: `orquestracao/crontab.txt`, instalado no crontab de um usuário do grupo `docker`.

```cron
0 7 * * * cd /opt/dados-educacao-acre && /usr/bin/flock -w 900 /tmp/dados-coletor.lock /usr/bin/docker compose run --rm -T coletor >> logs/cron.log 2>&1
0 11 * * * cd /opt/dados-educacao-acre && /usr/bin/flock -w 900 /tmp/dados-coletor.lock /usr/bin/docker compose run --rm -T coletor python -m orquestracao.executar pncp >> logs/cron.log 2>&1
0 17 * * * cd /opt/dados-educacao-acre && /usr/bin/flock -n /tmp/dados-coletor.lock /usr/bin/docker compose run --rm -T coletor python -m orquestracao.executar repescagem >> logs/cron.log 2>&1
```

São três entradas, todas com a mesma trava (`flock`), para nunca rodarem ao mesmo tempo:

| Entrada | Quando (Rio Branco) | O que faz |
|---|---|---|
| Rotina completa | 02:00 | todos os coletores **menos os 2 do PNCP**, histórico, SQL e etapa geográfica. Usa `flock -w 900`: se outra rodada estiver terminando, espera até 15 min em vez de desistir |
| PNCP | 06:00 | só as contratações e os contratos do PNCP; se algum trouxe dado novo, histórico e SQL. A API do PNCP dá 503 quase toda noite entre 02h e 03h e é lenta (contratos: ~30 min; aos domingos revarre o ano corrente e o anterior, 1-2 h), por isso ficou fora da madrugada. `flock -w 900`, como a rotina completa |
| Repescagem | 12:00 | só os coletores cuja última execução deu erro (ver abaixo) |

A repescagem roda de novo só os coletores cuja última execução deu erro. Ela existe porque
algumas APIs do governo (PNCP, ObrasGov) ficam fora do ar de madrugada e voltam durante o dia.
Se algum coletor se recuperar, roda o histórico e o SQL, e o dado chega às tabelas no mesmo dia;
se nenhum tinha falhado, termina sem tocar no banco.

| Parte | Por quê |
|---|---|
| `0 7 * * *` | todo dia às 07:00 **UTC** = **02:00 de Rio Branco** (o cron do Ubuntu não respeita `CRON_TZ`) |
| `cd ...` | o Compose precisa estar na pasta do projeto (lê `docker-compose.yml` e `.env`) |
| `flock -n /tmp/dados-coletor.lock` | se a execução anterior ainda estiver rodando, a nova **não começa** (não há sobreposição) |
| `docker compose run --rm` | sobe um container do coletor, roda a rotina completa e o remove |
| `-T` | sem terminal: o cron não tem TTY |
| `>> logs/cron.log 2>&1` | saída e erros acumulados no `cron.log` |

### 4.2 Duração e janela do Power BI

| Situação | Duração típica | Termina por volta de |
|---|---|---|
| Noite comum (a maioria das fontes sem mudança) | ~40 a 60 min | 03:00 |
| Noite com fonte grande atualizada (ex.: Censo Escolar, indicadores do Inep) | até ~1h30 | 03:30 |

> **Agende a atualização do Power BI para as 06:00 ou mais tarde.** Se ela rodar enquanto o
> SQL recria as tabelas do `analitico`, as consultas ficam esperando a troca terminar e o
> painel pode misturar tabelas de antes e de depois da atualização.

### 4.3 Instalar, conferir, pausar

```bash
crontab -l                                                                # conferir
crontab /opt/dados-educacao-acre/orquestracao/crontab.txt    # instalar / reativar (substitui o crontab do usuário)
crontab -l | sed 's/^\([0-9]\)/# \1/' | crontab -                      # pausar (todas as entradas)
```

> `crontab arquivo` **substitui** o crontab inteiro do usuário. Se outro projeto usar o crontab
> desse usuário, junte as linhas antes de reinstalar.

### 4.4 Ordem da rotina completa

| Etapa | O que faz | Se falhar |
|---|---|---|
| 1. Coletores (32, em ordem fixa em `executar.py`; os 2 do PNCP ficam para o horário próprio, `COLETORES_PNCP`) | atualizam o `raw` | os demais seguem; o `raw` da fonte fica como estava |
| 1b. Segunda tentativa | só os coletores que falharam, 15 min depois | o `raw` da fonte fica como estava; a repescagem do meio-dia tenta de novo |
| 2. Histórico (`historico.py`) | versiona todas as tabelas do `raw` no `historico.versao` (~1 min) | registra erro; o SQL roda mesmo assim |
| 3. SQL (`sql/staging`, depois `sql/analitico`) | recria as tabelas do painel, cada arquivo na sua transação; o último (`990_normaliza_texto.sql`) padroniza os textos. Arquivo com cabeçalho `-- fontes:` / `-- gera:` é **pulado** se nada mudou desde a última execução boa (ver 4.6) | o arquivo com erro mantém a tabela anterior; os demais seguem |
| 4. Etapa geográfica (`geo_escolas.py`) | coordenadas e distâncias por escola | registra erro; tabelas geográficas ficam como estavam |

No final, a linha `Resumo:` do `logs/coleta.log` mostra o status de cada coletor e os arquivos
SQL com erro.

### 4.5 Comandos

```bash
cd /opt/dados-educacao-acre

# rodar
docker compose run --rm coletor                                                      # rotina completa
docker compose run --rm coletor python -m orquestracao.executar inep_saeb_resultados # um coletor + histórico + SQL
docker compose run --rm coletor python -m orquestracao.executar repescagem           # só os que falharam por último
docker compose run --rm coletor python -m orquestracao.executar pncp                 # só o PNCP (horário das 06:00)
docker compose run --rm -e SQL_SEM_PULAR=1 coletor python -m orquestracao.executar somente-sql  # SQL sem pular nada
docker compose run --rm coletor python -m orquestracao.executar somente-sql          # só o SQL
docker compose run --rm coletor python -m orquestracao.executar geo_escolas          # SQL + etapa geográfica
docker compose run --rm coletor python -m orquestracao.historico                     # só o histórico
docker compose run --rm coletor python -m orquestracao.sondar_fontes                 # testa as fontes

# acompanhar
tail -50 logs/cron.log                         # saída da última execução agendada
grep Resumo logs/coleta.log | tail -1           # status de cada coletor e SQL com erro
docker exec dados-postgres psql -U etl -d dados_publicos \
  -c "select coletor, status, linhas, inicio, fim from controle.execucao order by id desc limit 40"

# cron
crontab -l                                                                # conferir
crontab -l | sed 's/^\([0-9]\)/# \1/' | crontab -                      # pausar (todas as entradas)
crontab /opt/dados-educacao-acre/orquestracao/crontab.txt    # reativar / reinstalar
```

**Como os coletores se comportam:**
- Cada coletor registra `ok`, `sem_mudanca` ou `erro` em `controle.execucao`. Um erro não
  interrompe os demais e o `raw` daquela fonte fica com a última carga boa.
- São incrementais: baixam só arquivos, meses ou anos novos/alterados (assinatura da fonte).
- Requisições HTTP têm 5 tentativas com espera crescente para erros de rede, 429 e 5xx; quem
  ainda assim falhar tenta de novo no fim da rodada, 15 minutos depois (segunda tentativa).
- O SQL roda arquivo por arquivo, cada um na sua transação; os que falham aparecem no Resumo.
- Os arquivos originais baixados ficam em `dados/raw/<coletor>/<data>/`.

**Casos especiais:**
- **ObrasGov:** a API pagina sem ordem fixa (páginas se sobrepõem e obras somem de uma varredura
  para outra) e devolve erro 500 em rajadas. O coletor faz a varredura, depois consulta pelo
  `idUnico` cada obra conhecida (no raw ou no histórico, removida há menos de 30 dias) que não
  veio. Páginas com erro são puladas (até 10, ou 3 seguidas = API fora do ar; acima disso a
  coleta falha e o raw fica intacto);
  obra cuja consulta falhou mantém a versão anterior. Com a API lenta, leva até ~1h30.
- **PNCP:** cada ano é varrido uma vez (`controle.pncp_ano_varrido`); depois só o publicado ou
  alterado desde a última execução ok (~1 min).
- **OpenStreetMap:** baixado no máximo uma vez por mês (~480 MB).
- **Certificados:** o Inep (RNP) e a FUNAI (Sectigo) não enviam o certificado intermediário; os
  `.pem` em `coletores/` são somados ao certifi.

### 4.6 SQL pulado quando a fonte não mudou

Os arquivos pesados do `analitico` que dependem só de fontes anuais do Inep (`040_fato_censo_escola`,
`080_fato_inep_indicador`, `090_fato_ideb`; juntos ~13 min) levam no topo:

```sql
-- fontes: raw.inep_indicadores
-- gera: analitico.fato_inep_indicador
```

Antes de rodar o arquivo, `rodar_sql` (`orquestracao/executar.py`) monta uma assinatura com o hash do
arquivo, o hash de `sql/staging/000_funcoes.sql` e, para cada fonte, a última mudança de **conteúdo**
registrada no `historico.versao` (inclusão ou remoção de linha, não a data da carga). Se ela for igual à
da última execução boa, gravada em `controle.sql_execucao`, o arquivo é pulado e o log mostra
`SQL pulado (fonte sem mudanca: ...)`. Roda sempre que: o arquivo ou as funções de staging mudarem, a
fonte mudar, a tabela de saída não existir, ou a fonte não estiver no histórico.

Para forçar tudo: `SQL_SEM_PULAR=1`. Para forçar um arquivo:
`DELETE FROM controle.sql_execucao WHERE arquivo = 'sql/analitico/080_fato_inep_indicador.sql'`.

> Só ponha o cabeçalho num arquivo cujo resultado depende **apenas** das fontes listadas (e de tabelas
> que ele mesmo gera). Um arquivo que lê outra tabela do `analitico` tem de rodar
> sempre.

---

## 5. Política de atualização

### 5.1 Princípios

1. **Só baixa o que mudou (incremental).** Há três formas, conforme o que a fonte oferece:
   - **assinatura da fonte:** data de atualização, ETag, tamanho ou lista de arquivos. Se for igual
     à da última carga boa, o coletor nem baixa (ex.: ObrasGov pela data de atualização da API,
     Tesouro pela data de modificação do conjunto no CKAN);
   - **parte nova:** o coletor pede só os anos, meses, bimestres ou registros que ainda não tem,
     mais uma janela curta de revisão (ex.: PNCP desde a última coleta, SICONFI só o bimestre
     seguinte, notícias da Agência editadas desde a última);
   - **conteúdo igual:** a fonte não informa data; o coletor baixa e compara o hash do conteúdo
     com o da última carga. Se for igual, não grava nada (ex.: convênios da CGU, malhas do IBGE,
     FUNAI). Fontes de atualização mensal sem data (CNES) rodam no máximo uma vez por semana.
   Em todos os casos, sem mudança o coletor termina como `sem_mudanca`, sem tocar no banco.
2. **Falha isolada não derruba o resto.** Um coletor com erro é registrado e os demais seguem.
   O `raw` daquela fonte **fica com a última carga boa**; o painel continua com o dado anterior.
3. **Erros temporários são repetidos.** Rede, HTTP 429 e 5xx: até 5 tentativas com espera
   crescente (até 60 s). Erros 4xx (403, 404) não são repetidos: indicam mudança na fonte.
   Se ainda assim o coletor falhar (API do governo fora do ar de madrugada, o que acontece com
   o PNCP e o ObrasGov), ele **tenta de novo no fim da rodada**, 15 minutos depois dos demais
   (`SEGUNDA_TENTATIVA_ESPERA_MIN`).
4. **Nada é apagado.** O `raw` espelha a fonte de hoje, mas toda linha que já existiu fica no
   `historico.versao`, com a data em que apareceu e a data em que saiu.
5. **O `analitico` é recalculado inteiro todo dia** a partir do `raw` e do `historico`. Não há
   correção manual nas tabelas do painel: qualquer ajuste vai no SQL versionado.
6. **Os arquivos originais ficam guardados** em `dados/raw/<coletor>/<data>/` para auditoria e
   reprocessamento.
7. **Fonte sem API não é raspada à força.** Quando não há download direto (Catálogo de Escolas,
   Portal da Transparência AC), a carga é por exportação manual.

### 5.2 Ciclo de cada coletor

```mermaid
flowchart LR
    V[verificar<br/>assinatura da fonte] -->|igual à última carga ok| S[sem_mudanca]
    V -->|mudou ou sempre baixa| B[baixar<br/>com retry, salva em dados/raw]
    B --> C[carregar<br/>grava no raw]
    C --> VA[validar<br/>carga faz sentido?]
    VA -->|sim| OK[ok]
    VA -->|não| E[erro<br/>raw anterior mantido]
    B -->|falha| E
```

Cada passo fica registrado em `controle.execucao` (coletor, início, fim, status, linhas,
assinatura, mensagem de erro).

### 5.3 Estratégia por fonte

| Coletor | Como detecta mudança | O que recarrega | Frequência real da fonte |
|---|---|---|---|
| `ibge_municipios` | hash da resposta | tudo (22 linhas) | raramente muda |
| `ibge_sidra` | hash das respostas | tudo | anual |
| `inep_censo_escolar` | ETag/Last-Modified/tamanho de cada zip anual | só o ano que mudou | anual (início do ano seguinte) |
| `inep_indicadores` | arquivos dos 2 anos mais recentes reverificados (11 indicadores: rendimento, distorção, alunos/turma, horas-aula, formação docente, complexidade de gestão, esforço e regularidade docente, docentes com superior, remuneração, não resposta) | só o arquivo que mudou | anual |
| `inep_ideb` | assinatura da planilha | substitui pela edição mais recente (traz a série toda) | bienal |
| `inep_saeb_resultados` | assinatura de cada arquivo | só o arquivo que mudou | bienal |
| `inep_inse` | assinatura de todas as edições | tudo, se alguma mudar | a cada edição do Saeb |
| `mec_escolas_conectadas` | hash do arquivo baixado (o gov.br recusa HEAD) | tudo; os meses anteriores ficam no `historico` | mensal |
| `inep_pnd` | assinatura do pacote de microdados (.rar) de cada edição | só a edição nova (filtra o Acre no arquivo de ~370 MB) | anual |
| `inep_alfabetizacao` | assinatura do zip de microdados e da planilha de metas de cada ano | tudo (tabelas pequenas) | anual |
| `inep_catalogo_escolas` | hash do CSV manual mais recente | tudo | exportação manual anual |
| `tesouro_transferencias` | data de modificação do conjunto (CKAN) | só os recursos alterados | mensal |
| `siconfi_rreo_educacao` | ente × ano: ano fechado não é consultado; ano aberto só pergunta pelo bimestre seguinte ao guardado | o ente/ano com bimestre novo; aos domingos, refaz o ano atual e o anterior (retificações) | bimestral |
| `siope_indicadores` | data e tamanho dos arquivos no FTP | só se mudou | parado em 2019 |
| `cgu_emendas` | anos já carregados | anos faltantes + ano atual e anterior (a API não filtra por UF: percorre o Brasil e guarda o Acre, ~10 min) | contínua |
| `cgu_convenios` | hash do conteúdo baixado (a API não informa data) | tudo, só se o conteúdo mudou | contínua |
| `cgu_transferencias_educacao` | lista de meses da página de download | meses novos + **3 últimos** (revisões) | mensal |
| `cgu_beneficios_municipio` | (programa, mês) já carregados | meses novos + o **último** mês; aos domingos, os **3 últimos** | mensal |
| `obrasgov_projetos` | data de atualização da API pública (`/data-atualizacao`) | tudo (~1.700 projetos do Acre, ~30 s), só quando a data muda | semanal |
| `pncp_contratacoes_educacao` | anos já varridos (`controle.pncp_ano_varrido`) e data da última execução ok | ano novo inteiro; depois só o publicado ou alterado desde a última execução, com 7 dias de folga | contínua |
| `pncp_contratos_educacao` | (unidade, ano) já varridos (`controle.pncp_contrato_varrido`) e data da última execução ok | unidade ou ano novo inteiro, mês a mês (a API dá 504 em janelas maiores; ~25 s por mês); depois só os contratos atualizados desde a última execução (rota `/atualizacao`, 7 dias de folga). Aos domingos, refaz o ano atual e o anterior. A primeira carga leva ~3 h | contínua |
| `transferegov_acre` | data de atualização de cada módulo (`/especiais/data-atualizacao`, `/fundoafundo/data-atualizacao`) | tudo (~1.200 registros do Acre, ~1,5 min), só quando uma das datas muda | diária |
| `see_noticias` | lê o RSS até achar uma página só com notícias já gravadas | só as novas | eventual (o site quase não publica) |
| `agencia_noticias_educacao` | data de modificação das notícias (`modified_after`) | primeira carga: todo o histórico da categoria Educação; depois, só o publicado ou editado desde a última notícia guardada | diária |
| `transparencia_ac_despesas` | hash dos CSVs manuais | tudo | exportação manual |
| `cnes_estabelecimentos` | no máximo 1 vez por semana + hash do conteúdo (a API não informa data) | tudo (retrato atual), só se o conteúdo mudou | mensal |
| `sinasc_nascidos_vivos` | tamanho e data de cada arquivo anual no FTP | só o ano que mudou; o consolidado substitui o preliminar | anual |
| `inpe_queimadas` | arquivos já carregados | anuais novos + mensais novos + **2 últimos mensais** | diária |
| `anatel_densidade` | Last-Modified dos zips | tudo | mensal |
| `ibge_malhas`, `funai_terras_indigenas` | hash do conteúdo baixado | tudo, só se o conteúdo mudou | raramente muda |
| `ibge_cnefe` | Last-Modified e tamanho do zip | tudo | por Censo |
| `osm_acre` | mês da data de modificação | tudo, **no máximo 1×/mês** (~480 MB) | diária (usamos mensal) |
| `mma_unidades_conservacao` | recursos publicados no portal de dados do MMA | tudo | eventual |

"Últimos meses" recarregados de propósito: as fontes revisam os meses recentes depois de
publicá-los.

### 5.4 Fontes instáveis e como são tratadas

| Fonte | Problema | Tratamento |
|---|---|---|
| ObrasGov | a API antiga (`api.obrasgov.gestao.gov.br/obrasgov/api`) tinha paginação sem ordem fixa e erros 500/503, e saiu do ar em 11/2026 | migrado para a API pública (`api-publica.obrasgov.gestao.gov.br/obras`): paginação estável, 200 por página, data de atualização para o incremental. A última carga da API antiga ficou congelada em `raw.obrasgov_projetos` (mesmo identificador de obra) |
| CGU download | recusa rajadas com 403/405/429 | espera e repete até 6 vezes |
| PNCP | limite baixo de requisições (429); fora do ar (503) em várias madrugadas | pausa de 2 s entre consultas; segunda tentativa no fim da rodada e **repescagem ao meio-dia**; quando volta, busca tudo o que mudou desde a última coleta ok (não perde dado) |
| CNES (DATASUS) | a API mudou o significado de `offset` em 11/2026 (de número da página para posição do registro) | o coletor detecta o comportamento no início e anda de 1 em 1 ou de 20 em 20; remove repetidos |
| Inep (RNP) e FUNAI (Sectigo) | não enviam o certificado intermediário | `.pem` em `coletores/` somados ao certifi |
| Anatel | meses com valor errado na origem | marcados em `valor_suspeito` no SQL |
| gov.br (MEC) | recusa HEAD (403) e limita rajadas (429) | baixa o arquivo e compara pelo hash; pausa entre pedidos e novas tentativas no 429 |

---

## 6. Rotinas manuais

Algumas fontes não têm API nem download direto; a carga é por exportação manual.

| Rotina | Quando | Onde colocar |
|---|---|---|
| Catálogo de Escolas (Inep) | depois de cada Censo Escolar (anual) | `dados/manual/inep_catalogo_escolas/` (o CSV mais recente é usado) |
| Despesas do Portal da Transparência AC | reexportar o **ano corrente** periodicamente; anos fechados uma vez | `dados/manual/transparencia_ac_despesas/despesas_<ORGAO>_<ANO>.csv` |

O passo a passo de cada exportação está abaixo. O arquivo novo é carregado na
próxima execução do cron (ou à mão: `... executar transparencia_ac_despesas`).

### 6.1 Catálogo de Escolas — anual, depois de cada Censo Escolar
O Catálogo é um painel Oracle BI sem download direto.
1. Abrir o [Catálogo de Escolas](https://www.gov.br/inep/pt-br/acesso-a-informacao/dados-abertos/inep-data/catalogo-de-escolas), UF = AC, **Aplicar**, **Exportar**.
2. Copiar o CSV para `dados/manual/inep_catalogo_escolas/` no servidor (o mais recente é usado).

### 6.2 Despesas do Portal da Transparência do Acre — periódica
O portal não tem download direto nem API pública. Para cada órgão e ano:
1. [transparencia.ac.gov.br/despesas](https://transparencia.ac.gov.br/despesas) → ano →
   **Filtro Avançado** → Lista de Filtros **Órgão** → escolher o órgão → **CSV**.
2. Salvar como `despesas_<ORGAO>_<ANO>.csv` em `dados/manual/transparencia_ac_despesas/` no servidor.

Órgãos: **SEE**, **FUNDEB** (paga a maior parte da folha dos professores) e **IEPTEC** (antes de
2019, **IDM**). Reexportar o **ano corrente** de tempos em tempos: o arquivo substitui o
anterior (liquidado e pago mudam ao longo do ano). Ao clicar em CSV, o portal escreve na área de
transferência do navegador.

---

## 7. Monitoramento

**Verificação rápida da última execução:**

```bash
cd /opt/dados-educacao-acre
grep Resumo logs/coleta.log | tail -1        # status de cada coletor + SQL com erro
tail -30 logs/cron.log                        # saída da última execução agendada
```

**No banco:**

```sql
-- últimas execuções
SELECT coletor, status, linhas, inicio, fim, left(mensagem, 120) AS mensagem
FROM controle.execucao ORDER BY id DESC LIMIT 40;

-- coletores cuja última execução deu erro
SELECT DISTINCT ON (coletor) coletor, status, inicio, left(mensagem, 200)
FROM controle.execucao ORDER BY coletor, id DESC;

-- mudanças guardadas no histórico por tabela
SELECT * FROM historico.v_resumo ORDER BY ultima_mudanca DESC;

```

**O que observar:**
- coletor em `erro` por vários dias seguidos: a fonte mudou de endereço ou de formato;
- tabela com centenas de versões novas por dia no `v_resumo` sem motivo: campo instável na fonte
  (incluir em `NORMALIZAR`, em `orquestracao/historico.py`);
- execução passando de 04:30: ver qual coletor demorou no `coleta.log`.

---

## 8. Problemas comuns

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Cron não rodou | crontab apagado ou pausado; lock preso | `crontab -l`; `ls -la /tmp/dados-coletor.lock` e `docker ps \| grep coletor-run` |
| Coletor em `erro` com HTTP 5xx | instabilidade da fonte | nada: o dado anterior foi mantido; a segunda tentativa (no fim da rodada) e a noite seguinte tentam de novo. Se repetir por vários dias, testar a API à mão |
| Coletor em `erro` com 403/404 | fonte mudou de endereço ou bloqueou o IP do servidor | testar com `python -m orquestracao.sondar_fontes` e ajustar o coletor |
| `CGU_API_KEY vazia` | chave ausente no `.env` | preencher e rodar de novo |
| Mudança de código não fez efeito | imagem não foi reconstruída | `docker compose build coletor` |
| `dados-postgres` reiniciou sozinho | o `docker-compose.yml` mudou e alguém rodou `compose run` | esperado; só confirmar que voltou (`docker compose ps`) |
| Erro ao apagar/alterar algo no `historico` | trava de proteção | é o comportamento esperado; correção só pelo procedimento da seção 3 |

---

## 9. Backup

O projeto não depende de dump para funcionar (tudo pode ser coletado de novo), mas a coleta
completa leva horas e o `historico` guarda o que as fontes já apagaram. Um dump completo tem
cerca de 250 MB:

```bash
D=dados_publicos_$(date +%Y%m%d).dump
docker exec dados-postgres pg_dump -U etl -d dados_publicos -Fc -Z 9 -f /tmp/$D
docker cp dados-postgres:/tmp/$D ./backups/ && docker exec dados-postgres rm /tmp/$D

# restaurar num banco novo (stack recém-criada pelo sql/init, mesmo .env)
docker cp ./backups/$D dados-postgres:/tmp/$D
docker exec dados-postgres pg_restore -U etl -d dados_publicos --clean --if-exists /tmp/$D
```

O dump leva os schemas, as travas do histórico e as permissões, mas não as senhas (roles são
globais): crie o `leitura_bi` antes de restaurar num servidor novo.

---

## 10. Expor o banco para um BI externo

Por padrão a porta fica presa ao `127.0.0.1`. Em produção, o banco foi exposto a um gateway do
Power BI com três camadas, nesta ordem:

1. **Firewall antes da porta:** regra na cadeia `DOCKER-USER` do iptables liberando a porta só
   para os IPs do gateway (o `ufw` não filtra portas publicadas pelo Docker).
2. **SSL obrigatório:** `ssl=on` no PostgreSQL e `hostssl` no `pg_hba.conf`; conexões sem SSL
   são recusadas.
3. **Superusuário só pela rede interna:** no `pg_hba.conf`, o `etl` é recusado de fora; o BI
   entra com o `leitura_bi`, que só lê o `analitico`.

Só depois disso troque `PG_BIND` para `0.0.0.0`.
