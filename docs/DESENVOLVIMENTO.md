# Desenvolvimento

Como mudar o código, adicionar uma fonte pública e as convenções do repositório. Para a visão geral, veja o [README](../README.md).

## Sumário

1. [Regra de ouro: o código vai dentro da imagem](#1-regra-de-ouro-o-código-vai-dentro-da-imagem)
2. [Como o código está organizado](#2-como-o-código-está-organizado)
3. [Adicionar uma fonte pública](#3-adicionar-uma-fonte-pública)
4. [Testar uma mudança](#4-testar-uma-mudança)
5. [Convenções](#5-convenções)

---

## 1. Regra de ouro: o código vai dentro da imagem

O cron usa a imagem do coletor já construída. **Depois de mudar qualquer código Python ou SQL:**

```bash
docker compose build coletor
```

Sem isso, a próxima execução agendada roda a versão antiga.

> Se o `docker-compose.yml` mudar, qualquer `docker compose run coletor` recria o `dados-postgres`
> (reinício de poucos segundos). Faça esse tipo de mudança fora do horário do cron.

---

## 2. Como o código está organizado

| Peça | Onde | Papel |
|---|---|---|
| Coletor | `coletores/<fonte>.py`, classe que herda de `Coletor` (`coletores/base.py`) | baixa a fonte e grava no `raw`; registra a execução em `controle.execucao` |
| Lista da rotina | `COLETORES` em `orquestracao/executar.py` | ordem dos coletores, segunda tentativa, histórico, SQL e etapa geográfica |
| Histórico | `orquestracao/historico.py` e `historico.sql` | versiona o `raw`; `NORMALIZAR` tira campos instáveis da comparação |
| SQL | `sql/staging/` e `sql/analitico/NNN_*.sql` | recriam as tabelas do `analitico` a cada execução, em ordem numérica |
| Conexão | `coletores/db.py` | `engine()`, montada a partir das variáveis `PG_*` do `.env` |

Cada arquivo SQL roda **na sua própria transação**: se um falha, as tabelas dele ficam como
estavam e os demais seguem. O erro aparece na linha `Resumo:` do `logs/coleta.log`.

---

## 3. Adicionar uma fonte pública

1. Criar `coletores/<fonte>.py` com uma classe que herda de `Coletor` (`coletores/base.py`):
   - `nome` — identificador (aparece em `controle.execucao` e na linha de comando);
   - `verificar()` — devolve uma assinatura da origem (hash, data, ETag) ou `None` para sempre
     baixar; se for igual à da última execução ok, o coletor termina como `sem_mudanca`;
   - **incremental:** prefira, nesta ordem, (1) uma data de atualização da fonte em
     `verificar()`; (2) pedir só a parte nova em `baixar()` (anos, meses, registros editados
     desde a última carga, como em `coletores/pncp.py` e `coletores/agencia_noticias.py`); (3) se
     a fonte não informa nada, chamar `self.conteudo_igual(bytes)` em `baixar()` com o conteúdo
     baixado: se for igual ao da última carga, nada é gravado. Para fonte mensal sem data, use
     também `intervalo_minimo_dias` (ex.: `coletores/cnes.py`). Se `baixar()` concluir que não há
     nada novo, ligue `self.nada_mudou = True`;
   - `baixar()` — usa `self.get` / `self.baixar_arquivo` (com novas tentativas automáticas) e
     `self.salvar_raw` (guarda o arquivo original em `dados/raw/`);
   - `carregar(dados)` — grava no schema `raw` e devolve o número de linhas;
   - `validar(linhas)` — opcional; levanta erro se a carga não fizer sentido.
2. Incluir a classe em `COLETORES` (`orquestracao/executar.py`).
3. Criar `sql/analitico/NNN_<tabela>.sql` (o número define a ordem; o arquivo recria a tabela a
   cada execução). Se o arquivo é pesado e depende só de tabelas do `raw`, ponha no topo
   `-- fontes: raw.<tabela> [raw.<outra>]` e `-- gera: analitico.<tabela>`: ele passa a ser pulado
   quando a fonte não mudou ([OPERACAO.md](OPERACAO.md), 4.6).
4. Se a fonte tiver campos que mudam a cada consulta sem o dado mudar, incluí-los em
   `NORMALIZAR` (`orquestracao/historico.py`).
5. Se a tabela tiver nomes ou textos em CAIXA ALTA, incluí-los em
   `sql/analitico/990_normaliza_texto.sql` (`staging.nome_proprio` para nomes, `staging.frase`
   para textos e categorias).
6. **Descrever a tabela e as colunas** em `sql/analitico/995_dicionario.sql`: uma linha em
   `catalogo.tabela` (descrição, grão, área do painel, ciclo, fonte, frequência, ligações) e uma
   linha por coluna em `catalogo.coluna` (colunas comuns como `ano`, `cod_ibge` e `co_entidade`
   já estão em `catalogo.coluna_padrao`). **O arquivo falha se alguma tabela ou coluna do
   `analitico` ficar sem descrição.** Se a tabela tiver rede ou etapa, acrescentar a coluna
   padronizada em `sql/analitico/992_rede_etapa.sql`.
7. `docker compose build coletor` e rodar só a fonte (seção 4).
8. Documentar em [DADOS_PUBLICOS.md](DADOS_PUBLICOS.md): seção 1 (fonte), seção 4 (dicionário) e
   seção 9 (armadilhas, se houver), e a estratégia de atualização em
   [OPERACAO.md](OPERACAO.md), seção 5.3. Regerar o catálogo:
   `docker compose run --rm -T coletor python -m orquestracao.catalogo > docs/CATALOGO_DE_DADOS.md`.

Novas tabelas no `analitico` ficam legíveis pelo `leitura_bi`
automaticamente (privilégios padrão do schema).

---

## 4. Testar uma mudança

```bash
docker compose build coletor

# um coletor (mais histórico e SQL; SQL_SEM_PULAR=1 roda também o SQL de fontes sem mudança)
docker compose run --rm coletor python -m orquestracao.executar <nome_do_coletor>

# testar um arquivo SQL sem gravar nada
{ echo 'BEGIN;'; cat sql/analitico/150_dim_escola.sql; echo 'ROLLBACK;'; } | \
  docker exec -i dados-postgres psql -U etl -d dados_publicos
```

Depois confira a linha `Resumo:` do `logs/coleta.log` e o `controle.execucao`.

---

## 5. Convenções

- **Python 3.12**, dependências em `requirements.txt`.
- **Fim de linha LF** em todos os arquivos (`.gitattributes` força `eol=lf`). Arquivos com CRLF
  quebram os scripts no servidor.
- **SQL:** um arquivo por tabela (ou grupo de tabelas ligadas), numerado; o número define a ordem.
  Cada arquivo é idempotente: apaga e recria as suas tabelas, e pode rodar de novo a qualquer
  momento.
- **O `raw` é cópia fiel da fonte:** nenhuma correção no `raw`. Toda regra de tratamento fica no
  SQL versionado.
- **Nomes:** tabelas `dim_*` (dimensões), `fato_*` (fatos), `ponte_*` (relações muitos para
  muitos); colunas em português, minúsculas, com `_`. Os nomes das tabelas do `analitico` são
  contrato com quem monta painel: não mudam sem aviso.
- **Rede e etapa:** toda tabela com rede ou etapa ganha `rede_id` e `etapa_id` (colunas geradas
  pelo banco, ligadas a `dim_rede` e `dim_etapa`); a coluna original da fonte continua.
- **Dicionário:** toda tabela e coluna do `analitico` é descrita em `995_dicionario.sql`; o
  catálogo (`docs/CATALOGO_DE_DADOS.md`) é gerado do banco, não editado à mão.
- **Textos:** `staging.nome_proprio` para nomes e `staging.frase` para textos longos e categorias;
  o `raw` e o histórico guardam o texto original.
- **Segredos fora do Git:** `.env`, `dados/` e `logs/` estão no `.gitignore`.
- **Documentação:** toda mudança de fonte, tabela ou regra é registrada no documento
  correspondente em `docs/`.
