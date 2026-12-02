-- Transferencias constitucionais (Tesouro) para o estado do Acre e seus municipios, 2010 a 2026.
-- Origem: raw.tesouro_transferencias (coletores/tesouro.py).
-- Quando dois arquivos do portal trazem o mesmo mes/item (republicacao), vale o mais recente.
CREATE TABLE IF NOT EXISTS analitico.fato_tesouro_transferencia (
    esfera              text,      -- estado | municipio
    cod_ibge            integer,   -- so esfera municipio
    municipio           text,
    ano                 integer,
    mes                 integer,
    competencia         date,      -- primeiro dia do mes
    item_transferencia  text,      -- FPM, FPE, FUNDEB, ITR, CIDE/Combustivel...
    transferencia       text,
    decendio_1          numeric(18,2),
    decendio_2          numeric(18,2),
    decendio_3          numeric(18,2),
    valor_mes           numeric(18,2),
    arquivo_origem      text,
    data_coleta         timestamp
);

TRUNCATE analitico.fato_tesouro_transferencia;

INSERT INTO analitico.fato_tesouro_transferencia
WITH ordenado AS (
    SELECT t.*,
           rank() OVER (PARTITION BY esfera, ano, mes, item_transferencia
                        ORDER BY recurso_modificado DESC, recurso_id DESC) AS rk
    FROM raw.tesouro_transferencias t
)
SELECT o.esfera,
       m.cod_ibge,
       o.municipio,
       o.ano::int,
       o.mes::int,
       make_date(o.ano::int, o.mes::int, 1),
       o.item_transferencia,
       o.transferencia,
       o.decendio_1::numeric, o.decendio_2::numeric, o.decendio_3::numeric,
       coalesce(o.decendio_1::numeric, 0) + coalesce(o.decendio_2::numeric, 0)
         + coalesce(o.decendio_3::numeric, 0),
       o.recurso_nome,
       o.data_coleta
FROM ordenado o
LEFT JOIN analitico.dim_municipio m
       ON o.esfera = 'municipio' AND upper(m.nome) = upper(o.municipio)
WHERE o.rk = 1
  AND o.ano::int BETWEEN 2010 AND 2026;
