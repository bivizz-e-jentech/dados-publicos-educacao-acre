-- Dimensao de escolas do Acre: todas as escolas que aparecem no Censo Escolar (2010 em
-- diante), com os dados do ano mais recente, completados pelo Catalogo de Escolas
-- (endereco, telefone, porte, etapas oferecidas e coordenadas, quando existem).
-- Liga com fato_censo_escola, fato_inep_indicador, fato_ideb (co_entidade).
-- Origem: analitico.fato_censo_escola + raw.inep_catalogo_escolas (coletores/inep_catalogo.py).
CREATE TABLE IF NOT EXISTS analitico.dim_escola (
    co_entidade              bigint PRIMARY KEY,
    nome                     text,
    cod_ibge                 integer,
    municipio                text,
    dependencia              text,
    localizacao              text,
    localidade_diferenciada  text,
    situacao                 text,       -- situacao no Censo mais recente
    ultimo_ano_censo         integer,
    endereco                 text,
    telefone                 text,
    porte                    text,
    etapas_oferecidas        text,
    latitude                 numeric(10,7),
    longitude                numeric(10,7),
    tem_coordenada           boolean,    -- false: usar o municipio no mapa
    no_catalogo              boolean,
    data_coleta              timestamp
);

TRUNCATE analitico.dim_escola;

INSERT INTO analitico.dim_escola
WITH censo AS (
    SELECT DISTINCT ON (co_entidade) *
    FROM analitico.fato_censo_escola
    ORDER BY co_entidade, ano DESC
)
SELECT c.co_entidade,
       coalesce(k.escola, c.no_entidade),
       c.cod_ibge,
       c.municipio,
       c.dependencia,
       c.localizacao,
       nullif(k.localidade_diferenciada, ''),
       c.situacao_funcionamento,
       c.ano,
       nullif(k.endereco, ''),
       nullif(k.telefone, ''),
       nullif(k.porte_da_escola, ''),
       nullif(k.etapas_e_modalidade_de_ensino_oferecidas, ''),
       k.latitude::numeric,
       k.longitude::numeric,
       k.latitude IS NOT NULL AND k.longitude IS NOT NULL,
       k.co_entidade IS NOT NULL,
       greatest(c.data_coleta, k.data_coleta)
FROM censo c
LEFT JOIN raw.inep_catalogo_escolas k ON k.co_entidade = c.co_entidade;
