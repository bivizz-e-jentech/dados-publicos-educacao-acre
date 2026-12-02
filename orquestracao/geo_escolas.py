"""Etapa geografica por escola (bloco 5, lote 2). Roda DEPOIS do SQL (precisa de
analitico.dim_escola, dim_estabelecimento_saude e fato_foco_queimada) e grava:

  analitico.dim_escola_geo        1 linha por escola: coordenada final + distancias
  analitico.fato_escola_queimada  focos de calor (satelite de referencia) a ate 10 km, por ano

Coordenada final: a do Catalogo de Escolas do Inep quando existe; senao, a do CNEFE 2022 do
IBGE (estabelecimento de ensino do mesmo municipio com nome equivalente; o CEP do Censo
Escolar desempata). Coordenada fora do municipio da propria escola e descartada.

Distancias em km, numa projecao plana local (equiretangular a 9 graus S): erro < 1% no Acre.
Sem PostGIS no banco: tudo em Python com shapely (STRtree).

Uso isolado:  docker compose run --rm coletor python -m orquestracao.geo_escolas
"""
from __future__ import annotations

import logging
import math
import re
import unicodedata
from datetime import datetime

import numpy as np
import pandas as pd
import shapely
from rapidfuzz import fuzz
from sqlalchemy import text

from coletores.db import engine

log = logging.getLogger("geo_escolas")

LAT0 = -9.0
ESCALA = np.array([111.320 * math.cos(math.radians(LAT0)), 110.574])   # km por grau (lon, lat)
RAIO_QUEIMADA_KM = 10
RAIO_UBS_KM = 5
VIA_PRINCIPAL = {"motorway", "trunk", "primary", "secondary", "motorway_link", "trunk_link",
                 "primary_link", "secondary_link"}
VIA_QUALQUER = VIA_PRINCIPAL | {"tertiary", "tertiary_link", "unclassified", "residential",
                                "living_street", "service", "road", "track", "track_grade1",
                                "track_grade2", "track_grade3", "track_grade4", "track_grade5"}
GENERICOS = set("""ESCOLA ESCOLAS ESC E EST ESTADUAL MUNICIPAL MUN ENSINO ENS FUNDAMENTAL FUND
    MEDIO INFANTIL EDUCACAO EDUCACIONAL EDUC DE DA DO DAS DOS EEF EEFM EEM EMEF EMEI EMEIF EEIF
    EE EM EMF EF EI CENTRO COLEGIO UNIDADE ANEXO EXTENSAO NUCLEO SALA PROFESSOR PROFESSORA PROF
    PROFA DR DRA DONA SEDE INTEGRAL TEMPO PUBLICA CRECHE PRE INDIGENA RURAL MUNICIAL ESCOLAR
    INSTITUTO""".split())


def _proj(geoms):
    """lon/lat -> km (plano local)."""
    return shapely.transform(geoms, lambda c: c * ESCALA)


def _norm(nome) -> str:
    s = unicodedata.normalize("NFKD", str(nome or "")).encode("ascii", "ignore").decode().upper()
    s = re.sub(r"[^A-Z0-9 ]+", " ", s)
    return " ".join(t for t in s.split() if t not in GENERICOS and len(t) > 1)


def _score(n_escola: str, n_cnefe: str, cnefe_truncado: bool) -> float:
    """0-100. Media de token_set (ignora ordem/palavras extras) e token_sort (pune palavras
    sobrando): "FLORESTA" x "UNIAO FLORESTA" nao vira 100."""
    if len(n_escola) < 3 or len(n_cnefe) < 3:
        return 0.0
    s = (fuzz.token_set_ratio(n_escola, n_cnefe) + fuzz.token_sort_ratio(n_escola, n_cnefe)) / 2
    # o CNEFE corta o nome em 40 caracteres: a ultima palavra pode estar pela metade
    if cnefe_truncado and len(n_cnefe) >= 8:
        s = max(s, fuzz.partial_ratio(n_cnefe, n_escola) - 3)
    return float(s)


def _cep_util(cep) -> str | None:
    c = re.sub(r"\D", "", str(cep or ""))
    return c if len(c) == 8 and not c.endswith("000") else None   # xxxxx000 = CEP geral da cidade


def casar_cnefe(esc: pd.DataFrame, cnefe: pd.DataFrame) -> pd.DataFrame:
    """Para cada escola, o melhor estabelecimento de ensino do CNEFE no mesmo municipio."""
    cnefe = cnefe.assign(n=cnefe["dsc_estabelecimento"].map(_norm),
                         trunc=cnefe["dsc_estabelecimento"].str.len() >= 40,
                         cep_u=cnefe["cep"].map(_cep_util))
    por_mun = {m: g for m, g in cnefe.groupby("cod_municipio")}
    saida = []
    for e in esc.itertuples():
        cand = por_mun.get(e.cod_ibge)
        n_e, cep_e = _norm(e.nome), _cep_util(e.cep)
        if cand is None or not n_e:
            continue
        notas = sorted(((_score(n_e, c.n, c.trunc) + (8 if cep_e and cep_e == c.cep_u else 0), c)
                        for c in cand.itertuples()), key=lambda x: -x[0])
        melhor, c = notas[0]
        # concorrentes com nota parecida; se estao no mesmo lugar (<= 1 km) sao o mesmo predio
        # cadastrado duas vezes no CNEFE e nao contam como empate
        rivais = [n for n, r in notas[1:] if n >= melhor - 4
                  and np.hypot((r.longitude - c.longitude) * ESCALA[0],
                               (r.latitude - c.latitude) * ESCALA[1]) > 1]
        segunda = max(rivais) if rivais else melhor - 100
        mesmo_cep = bool(cep_e and cep_e == c.cep_u)
        aceito = (melhor >= 90 and melhor - segunda >= 4) or (melhor >= 82 and mesmo_cep)
        if aceito:
            saida.append({"co_entidade": e.co_entidade, "cnefe_id": c.Index,
                          "cnefe_nome": c.dsc_estabelecimento,
                          "cnefe_nota": round(min(melhor, 100), 1), "cnefe_mesmo_cep": mesmo_cep,
                          "cnefe_lat": c.latitude, "cnefe_lon": c.longitude})
    df = pd.DataFrame(saida)
    if df.empty:
        return df
    # um registro do CNEFE disputado por varias escolas do Inep (nomes repetidos no municipio)
    # fica so com a vencedora clara (nota 4+ acima ou mesmo CEP); empate -> ninguem leva
    def vencedora(g: pd.DataFrame) -> pd.DataFrame:
        if len(g) == 1:
            return g
        g = g.sort_values(["cnefe_mesmo_cep", "cnefe_nota"], ascending=False)
        a, b = g.iloc[0], g.iloc[1]
        if (a["cnefe_mesmo_cep"] and not b["cnefe_mesmo_cep"]) or a["cnefe_nota"] - b["cnefe_nota"] >= 4:
            return g.iloc[[0]]
        return g.iloc[0:0]
    return (df.groupby("cnefe_id", group_keys=False).apply(vencedora)
              .drop(columns="cnefe_id").reset_index(drop=True))


def _mais_proximo(origens_km, alvos_km, rotulos: pd.DataFrame | None = None):
    """Distancia (km) de cada origem ao alvo mais proximo e o indice do alvo."""
    arvore = shapely.STRtree(alvos_km)
    (i_orig, i_alvo), dist = arvore.query_nearest(origens_km, return_distance=True, all_matches=False)
    d = np.full(len(origens_km), np.nan)
    idx = np.full(len(origens_km), -1)
    d[i_orig], idx[i_orig] = dist, i_alvo
    return d, idx


def calcular() -> tuple[pd.DataFrame, pd.DataFrame, dict]:
    eng = engine()
    with eng.connect() as c:
        esc = pd.read_sql(text("""
            SELECT d.co_entidade, d.nome, d.cod_ibge, d.latitude::float AS lat_cat,
                   d.longitude::float AS lon_cat, c.cep
            FROM analitico.dim_escola d
            LEFT JOIN (SELECT DISTINCT ON (co_entidade) co_entidade, dados->>'CO_CEP' AS cep
                       FROM raw.inep_censo_escola WHERE dados ? 'CO_CEP'
                       ORDER BY co_entidade, ano DESC) c USING (co_entidade)"""), c)
        cnefe = pd.read_sql(text("""
            SELECT dsc_estabelecimento, cod_municipio, cep, latitude, longitude
            FROM raw.ibge_cnefe_estabelecimento
            WHERE especie = 'ensino' AND latitude IS NOT NULL AND dsc_estabelecimento <> ''"""), c)
        municipios = {int(cod): shapely.from_wkt(w) for cod, w in c.execute(text(
            "SELECT cod_ibge, wkt FROM raw.ibge_malha WHERE nivel = 'municipio'"))}
        vias = pd.read_sql(text("SELECT fclass, nome, ref, wkt FROM raw.osm_via"), c)
        rios = pd.read_sql(text("SELECT nome, wkt FROM raw.osm_hidrografia WHERE fclass = 'river'"), c)
        ubs = pd.read_sql(text("""SELECT cnes, nome_fantasia, latitude, longitude
            FROM analitico.dim_estabelecimento_saude WHERE atencao_basica AND coord_valida"""), c)
        tis = pd.read_sql(text("SELECT terrai_nome, etnia_nome, fase_ti, wkt FROM raw.funai_terra_indigena"), c)
        aldeias = pd.read_sql(text("SELECT * FROM raw.funai_aldeia"), c)
        focos = pd.read_sql(text("SELECT ano, latitude, longitude FROM analitico.fato_foco_queimada"), c)
        tem_uc = c.execute(text("SELECT to_regclass('raw.mma_uc_poligono') IS NOT NULL")).scalar()
        ucs = pd.read_sql(text("SELECT * FROM raw.mma_uc_poligono"), c) if tem_uc else pd.DataFrame()

    # ---- coordenada final ----
    casados = casar_cnefe(esc, cnefe)
    esc = esc.merge(casados, on="co_entidade", how="left")
    for g in municipios.values():
        shapely.prepare(g)

    def dentro(lon, lat):
        """Coordenada dentro do municipio da propria escola (folga de ~500 m na divisa)."""
        res = pd.Series(False, index=lon.index)
        for i in lon.index[lon.notna() & lat.notna()]:
            poly = municipios.get(int(esc.at[i, "cod_ibge"]))
            if poly is not None:
                res[i] = shapely.dwithin(poly, shapely.points(lon[i], lat[i]), 0.005)
        return res
    cat_ok, cnefe_ok = dentro(esc["lon_cat"], esc["lat_cat"]), dentro(esc["cnefe_lon"], esc["cnefe_lat"])
    esc["fonte_coordenada"] = np.select([cat_ok, cnefe_ok], ["catalogo_inep", "cnefe_ibge"], "sem coordenada")
    esc["latitude"] = np.where(cat_ok, esc["lat_cat"], np.where(cnefe_ok, esc["cnefe_lat"], np.nan))
    esc["longitude"] = np.where(cat_ok, esc["lon_cat"], np.where(cnefe_ok, esc["cnefe_lon"], np.nan))

    # validacao do casamento: escolas com as duas coordenadas
    ambas = cat_ok & cnefe_ok
    dif = np.hypot((esc.loc[ambas, "lon_cat"] - esc.loc[ambas, "cnefe_lon"]) * ESCALA[0],
                   (esc.loc[ambas, "lat_cat"] - esc.loc[ambas, "cnefe_lat"]) * ESCALA[1])
    esc["dist_catalogo_cnefe_km"] = np.nan
    esc.loc[ambas, "dist_catalogo_cnefe_km"] = dif.round(3)
    esc["coordenada_divergente"] = esc["dist_catalogo_cnefe_km"] > 1
    metricas = {"escolas": len(esc), "catalogo": int(cat_ok.sum()),
                "catalogo_fora_do_municipio": int((esc["lat_cat"].notna() & ~cat_ok).sum()),
                "cnefe_casadas": int(cnefe_ok.sum()),
                "cnefe_novas": int((cnefe_ok & ~cat_ok).sum()),
                "com_coordenada": int((esc["fonte_coordenada"] != "sem coordenada").sum()),
                "validacao_n": int(ambas.sum()),
                "validacao_mediana_km": float(np.median(dif)) if len(dif) else None,
                "validacao_ate_1km_pct": float((dif <= 1).mean() * 100) if len(dif) else None}

    # ---- distancias ----
    tem = esc["latitude"].notna()
    pts = _proj(shapely.points(esc.loc[tem, "longitude"].values, esc.loc[tem, "latitude"].values))
    res = pd.DataFrame(index=esc.index[tem])

    def via(conjunto, prefixo):
        v = vias[vias["fclass"].isin(conjunto)].reset_index(drop=True)
        d, i = _mais_proximo(pts, _proj(shapely.from_wkt(v["wkt"].values)))
        res[f"dist_{prefixo}_km"] = d.round(3)
        return v, i
    v, i = via(VIA_PRINCIPAL, "via_principal")
    res["via_principal"] = [(v.at[k, "ref"] or v.at[k, "nome"] or v.at[k, "fclass"]) if k >= 0 else None for k in i]
    v, i = via(VIA_QUALQUER, "via")
    res["via_tipo"] = [v.at[k, "fclass"] if k >= 0 else None for k in i]
    d, i = _mais_proximo(pts, _proj(shapely.from_wkt(rios["wkt"].values)))
    res["dist_rio_km"], res["rio"] = d.round(3), [rios.at[k, "nome"] if k >= 0 else None for k in i]

    ubs_pts = _proj(shapely.points(ubs["longitude"].values, ubs["latitude"].values))
    d, i = _mais_proximo(pts, ubs_pts)
    res["dist_ubs_km"] = d.round(3)
    res["ubs_cnes"] = [int(ubs.at[k, "cnes"]) if k >= 0 else None for k in i]
    res["ubs_nome"] = [ubs.at[k, "nome_fantasia"] if k >= 0 else None for k in i]
    i_esc, _ = shapely.STRtree(ubs_pts).query(shapely.buffer(pts, RAIO_UBS_KM), predicate="intersects")
    res[f"ubs_ate_{RAIO_UBS_KM}km"] = np.bincount(i_esc, minlength=len(pts))

    ti_geom = _proj(shapely.from_wkt(tis["wkt"].values))
    d, i = _mais_proximo(pts, ti_geom)
    res["dist_terra_indigena_km"] = d.round(3)
    res["terra_indigena_proxima"] = [tis.at[k, "terrai_nome"] if k >= 0 else None for k in i]
    res["dentro_terra_indigena"] = res["dist_terra_indigena_km"] == 0
    res["etnia_terra_indigena"] = [tis.at[k, "etnia_nome"] if k >= 0 and dd == 0 else None
                                   for k, dd in zip(i, d)]
    col_nome_aldeia = next((c for c in aldeias.columns if "nome" in c.lower()), None)
    d, i = _mais_proximo(pts, _proj(shapely.from_wkt(aldeias["wkt"].values)))
    res["dist_aldeia_km"] = d.round(3)
    res["aldeia_proxima"] = [aldeias.at[k, col_nome_aldeia] if k >= 0 and col_nome_aldeia else None
                             for k in i]

    # unidades de conservacao (MMA/CNUC); nomes das colunas do shapefile podem variar
    if not ucs.empty:
        col = lambda *ops: next((c for o in ops for c in ucs.columns if c == o), None)  # noqa: E731
        c_nome = col("nome_uc", "nome", "nome_uc1") or next(c for c in ucs.columns if "nome" in c)
        c_cat = col("categoria", "categori3", "cat_iucn") or next((c for c in ucs.columns if "categ" in c), None)
        c_esf = col("esfera", "esfera5", "esfera_adm") or next((c for c in ucs.columns if "esfera" in c), None)
        d, i = _mais_proximo(pts, _proj(shapely.from_wkt(ucs["wkt"].values)))
        res["dist_unidade_conservacao_km"] = d.round(3)
        res["dentro_unidade_conservacao"] = res["dist_unidade_conservacao_km"] == 0
        res["unidade_conservacao_proxima"] = [ucs.at[k, c_nome] if k >= 0 else None for k in i]
        res["uc_categoria"] = [ucs.at[k, c_cat] if k >= 0 and c_cat else None for k in i]
        res["uc_esfera"] = [ucs.at[k, c_esf] if k >= 0 and c_esf else None for k in i]

    res["acesso_estimado"] = np.select(
        [res["dist_via_principal_km"] <= 1, res["dist_via_km"] <= 1, res["dist_rio_km"] <= 1],
        ["Estrada principal a até 1 km", "Ramal, vicinal ou via urbana a até 1 km",
         "Sem estrada mapeada a 1 km, na beira de rio (provável acesso fluvial)"],
        "Sem estrada nem rio mapeados a 1 km")

    geo = esc[["co_entidade", "latitude", "longitude", "fonte_coordenada", "cnefe_nome",
               "cnefe_nota", "cnefe_mesmo_cep", "dist_catalogo_cnefe_km",
               "coordenada_divergente"]].join(res)
    geo["data_calculo"] = datetime.now()

    # ---- queimadas a ate 10 km por ano ----
    linhas = []
    buf = shapely.buffer(pts, RAIO_QUEIMADA_KM)
    cods = esc.loc[tem, "co_entidade"].values
    for ano, g in focos.groupby("ano"):
        fp = _proj(shapely.points(g["longitude"].values, g["latitude"].values))
        i_esc, _ = shapely.STRtree(fp).query(buf, predicate="intersects")
        cont = np.bincount(i_esc, minlength=len(pts))
        linhas.append(pd.DataFrame({"co_entidade": cods, "ano": int(ano), "focos_10km": cont}))
    queimada = pd.concat(linhas, ignore_index=True)
    return geo, queimada, metricas


def gravar(geo: pd.DataFrame, queimada: pd.DataFrame) -> None:
    eng = engine()
    with eng.begin() as c:
        geo.to_sql("dim_escola_geo", c, schema="analitico", if_exists="replace", index=False)
        c.execute(text("ALTER TABLE analitico.dim_escola_geo ADD PRIMARY KEY (co_entidade)"))
        # nomes em Titulo, como no resto do analitico (sql/analitico/990_normaliza_texto.sql)
        c.execute(text("""
            UPDATE analitico.dim_escola_geo
               SET cnefe_nome = staging.nome_proprio(cnefe_nome),
                   ubs_nome = staging.nome_proprio(ubs_nome),
                   unidade_conservacao_proxima = staging.nome_proprio(unidade_conservacao_proxima),
                   via_principal = staging.nome_proprio(via_principal)"""))
        queimada.to_sql("fato_escola_queimada", c, schema="analitico", if_exists="replace",
                        index=False, chunksize=10000)
        c.execute(text("ALTER TABLE analitico.fato_escola_queimada ADD PRIMARY KEY (co_entidade, ano)"))


def main() -> str:
    """Roda e registra em controle.execucao (coletor = 'geo_escolas')."""
    eng = engine()
    with eng.begin() as c:
        exec_id = c.execute(text("INSERT INTO controle.execucao (coletor) VALUES ('geo_escolas') "
                                 "RETURNING id")).scalar_one()
    try:
        geo, queimada, metricas = calcular()
        gravar(geo, queimada)
        log.info("geo_escolas: %s", metricas)
        with eng.begin() as c:
            c.execute(text("UPDATE controle.execucao SET status='ok', linhas=:n, fim=now(), "
                           "mensagem=:m WHERE id=:id"),
                      {"n": len(geo), "m": str(metricas)[:2000], "id": exec_id})
        return "ok"
    except Exception as exc:  # noqa: BLE001
        log.exception("geo_escolas: erro")
        with eng.begin() as c:
            c.execute(text("UPDATE controle.execucao SET status='erro', fim=now(), mensagem=:m "
                           "WHERE id=:id"), {"m": str(exc)[:2000], "id": exec_id})
        return "erro"


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
    raise SystemExit(0 if main() == "ok" else 1)
