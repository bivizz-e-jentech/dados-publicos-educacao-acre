"""Camadas geograficas do Acre (bloco 5, lote 2). Sem PostGIS: geometrias guardadas em WKT
(lon/lat, SIRGAS 2000 ~ WGS84) e o calculo de distancias e feito em Python
(orquestracao/geo_escolas.py).

- ColetorIBGEMalhas: contorno do estado e dos 22 municipios (API de malhas do IBGE).
- ColetorIBGECNEFE: Cadastro Nacional de Enderecos (Censo 2022), so estabelecimentos de
  ensino (especie 4) e de saude (especie 5), com nome e coordenada. Usado para dar
  coordenada as escolas que o Catalogo do Inep nao georreferencia.
- ColetorOSMAcre: vias e rios do OpenStreetMap (extrato Geofabrik da regiao Norte, shapefile
  de ~480 MB). So as feicoes que tocam o retangulo do Acre. A Geofabrik atualiza todo dia;
  o coletor baixa no maximo uma vez por mes.
- ColetorMMAUnidadesConservacao: unidades de conservacao (poligonos e cadastro do CNUC/MMA).
- ColetorFUNAI: terras indigenas (poligonos) e aldeias (pontos) do geoserver da FUNAI.
  O servidor nao envia o certificado intermediario (Sectigo OV R36): ele vai junto em
  coletores/sectigo_public_server_auth_ca_ov_r36.pem (verificacao TLS continua ligada).
"""
from __future__ import annotations

import io
import json
import ssl
import tempfile
import zipfile
from datetime import datetime
from email.utils import parsedate_to_datetime
from pathlib import Path

import certifi
import httpx
import pandas as pd
import shapefile  # pyshp
from shapely.geometry import box, shape

from .base import Coletor

BBOX_AC = (-74.1, -11.2, -66.5, -7.0)       # lon_min, lat_min, lon_max, lat_max
CERT_SECTIGO = Path(__file__).with_name("sectigo_public_server_auth_ca_ov_r36.pem")


class ColetorIBGEMalhas(Coletor):
    nome = "ibge_malhas"
    URL = "https://servicodados.ibge.gov.br/api/v3/malhas/estados/12"

    def verificar(self) -> str | None:
        return None

    def baixar(self) -> list[dict]:
        linhas = []
        for nivel, params in (("estado", {}), ("municipio", {"intrarregiao": "municipio"})):
            gj = self.get(self.URL, params={**params, "formato": "application/vnd.geo+json",
                                            "qualidade": "maxima"}).json()
            self.salvar_raw(f"malha_{nivel}.geojson", json.dumps(gj).encode())
            for f in gj["features"]:
                cod = f["properties"].get("codarea")
                linhas.append({"nivel": nivel, "cod_ibge": int(cod),
                               "wkt": shape(f["geometry"]).wkt})
        # a API nao informa data: compara o conteudo; igual a ultima carga = nao grava
        self.conteudo_igual(json.dumps(linhas, sort_keys=True).encode())
        return linhas

    def carregar(self, linhas: list[dict]) -> int:
        df = pd.DataFrame(linhas)
        df["data_coleta"] = self.data_coleta
        df.to_sql("ibge_malha", self.engine, schema="raw", if_exists="replace", index=False)
        return len(df)

    def validar(self, linhas: int) -> None:
        if linhas != 23:
            raise ValueError(f"esperado 1 estado + 22 municipios, veio {linhas}")


class ColetorIBGECNEFE(Coletor):
    nome = "ibge_cnefe"
    URL = ("https://ftp.ibge.gov.br/Cadastro_Nacional_de_Enderecos_para_Fins_Estatisticos/"
           "Censo_Demografico_2022/Arquivos_CNEFE/CSV/UF/12_AC.zip")
    ESPECIES = {"4": "ensino", "5": "saude"}

    def verificar(self) -> str | None:
        h = self.http.head(self.URL).headers
        return f"{h.get('last-modified')}|{h.get('content-length')}"

    def baixar(self) -> pd.DataFrame:
        destino = self.baixar_arquivo(self.URL, self.pasta_raw / "12_AC.zip")
        with zipfile.ZipFile(destino) as z:
            nome = [n for n in z.namelist() if n.lower().endswith(".csv")][0]
            df = pd.read_csv(z.open(nome), sep=";", dtype=str, encoding="latin-1",
                             keep_default_na=False)
        df = df[df["COD_ESPECIE"].isin(self.ESPECIES)].copy()
        df.columns = [c.lower() for c in df.columns]
        df["especie"] = df["cod_especie"].map(self.ESPECIES)
        return df

    def carregar(self, df: pd.DataFrame) -> int:
        for c in ("latitude", "longitude"):
            df[c] = pd.to_numeric(df[c], errors="coerce")
        df["cod_municipio"] = pd.to_numeric(df["cod_municipio"], errors="coerce").astype("Int64")
        df["data_coleta"] = self.data_coleta
        df.to_sql("ibge_cnefe_estabelecimento", self.engine, schema="raw", if_exists="replace",
                  index=False)
        print(f"{self.nome}: {df['especie'].value_counts().to_dict()}", flush=True)
        return len(df)


class ColetorOSMAcre(Coletor):
    nome = "osm_acre"
    URL = "https://download.geofabrik.de/south-america/brazil/norte-latest-free.shp.zip"
    CAMADAS = {"gis_osm_roads_free_1": "osm_via", "gis_osm_waterways_free_1": "osm_hidrografia"}

    def verificar(self) -> str | None:
        h = self.http.head(self.URL).headers
        data = parsedate_to_datetime(h["last-modified"]) if h.get("last-modified") else datetime.now()
        return data.strftime("%Y-%m")   # muda uma vez por mes -> baixa no maximo mensalmente

    def baixar(self) -> dict[str, pd.DataFrame]:
        ret = box(*BBOX_AC)
        saida = {}
        with tempfile.TemporaryDirectory() as tmp:
            zp = self.baixar_arquivo(self.URL, Path(tmp) / "norte.zip")
            with zipfile.ZipFile(zp) as z:
                for camada, tabela in self.CAMADAS.items():
                    for ext in ("shp", "shx", "dbf", "cpg"):
                        if f"{camada}.{ext}" in z.namelist():
                            z.extract(f"{camada}.{ext}", tmp)
                    leitor = shapefile.Reader(str(Path(tmp) / camada), encoding="utf-8",
                                              encodingErrors="replace")
                    campos = [f[0] for f in leitor.fields[1:]]
                    linhas = []
                    for i, forma in enumerate(leitor.iterShapes()):
                        if not getattr(forma, "points", None):
                            continue
                        x0, y0, x1, y1 = forma.bbox
                        if x1 < BBOX_AC[0] or x0 > BBOX_AC[2] or y1 < BBOX_AC[1] or y0 > BBOX_AC[3]:
                            continue
                        geom = shape(forma.__geo_interface__)
                        if not geom.intersects(ret):
                            continue
                        reg = dict(zip(campos, leitor.record(i)))
                        linhas.append({"osm_id": reg.get("osm_id"), "fclass": reg.get("fclass"),
                                       "nome": reg.get("name") or None, "ref": reg.get("ref") or None,
                                       "wkt": geom.wkt})
                    saida[tabela] = pd.DataFrame(linhas)
                    print(f"{self.nome}: {camada} -> {len(linhas)} feicoes no retangulo do Acre",
                          flush=True)
        return saida

    def carregar(self, saida: dict[str, pd.DataFrame]) -> int:
        total = 0
        for tabela, df in saida.items():
            df["data_coleta"] = self.data_coleta
            df.to_sql(tabela, self.engine, schema="raw", if_exists="replace", index=False,
                      chunksize=5000)
            total += len(df)
        return total


class ColetorMMAUnidadesConservacao(Coletor):
    """Cadastro Nacional de Unidades de Conservacao (MMA/CNUC): poligonos (shapefile) e
    cadastro (CSV). Usa os recursos mais recentes hospedados no proprio dados.mma.gov.br
    (versoes publicadas so em SharePoint sao ignoradas). Ficam as UCs que tocam o Acre."""
    nome = "mma_unidades_conservacao"
    PACOTE = "https://dados.mma.gov.br/api/3/action/package_show?id=44b6dc8a-dc82-4a84-8d95-1b0da7c85dac"

    def verificar(self) -> str | None:
        recursos = [r for r in self.get(self.PACOTE).json()["result"]["resources"]
                    if "dados.mma.gov.br" in (r.get("url") or "")]
        shp = [r for r in recursos if "shp" in (r.get("format") or "").lower()]
        csv_ = [r for r in recursos if (r.get("url") or "").lower().endswith(".csv")]
        if not shp or not csv_:
            raise ValueError("recursos do CNUC nao encontrados")
        self._shp, self._csv = shp[-1]["url"], csv_[-1]["url"]   # publicados em ordem cronologica
        print(f"{self.nome}: {self._shp.rsplit('/', 1)[-1]} + {self._csv.rsplit('/', 1)[-1]}", flush=True)
        return f"{self._shp}|{self._csv}"

    def baixar(self) -> dict[str, pd.DataFrame]:
        from sqlalchemy import text
        with self.engine.connect() as c:
            wkt_ac = c.execute(text("SELECT wkt FROM raw.ibge_malha WHERE nivel = 'estado'")).scalar()
        import shapely
        acre = shapely.from_wkt(wkt_ac) if wkt_ac else box(*BBOX_AC)
        with tempfile.TemporaryDirectory() as tmp:
            zp = self.baixar_arquivo(self._shp, Path(tmp) / "cnuc.zip")
            with zipfile.ZipFile(zp) as z:
                z.extractall(tmp)
            shp = next(Path(tmp).rglob("*.shp"))
            cpg = shp.with_suffix(".cpg")
            enc = cpg.read_text().strip() if cpg.exists() else "latin-1"
            leitor = shapefile.Reader(str(shp), encoding=enc.replace("UTF-8", "utf-8"),
                                     encodingErrors="replace")  # DBF corta acento no meio
            campos = [f[0].lower() for f in leitor.fields[1:]]
            linhas = []
            for forma, reg in zip(leitor.iterShapes(), leitor.iterRecords()):
                if not getattr(forma, "points", None):   # registro sem geometria
                    continue
                x0, y0, x1, y1 = forma.bbox
                if abs(x0) > 180 or abs(y0) > 90:
                    raise ValueError("shapefile do CNUC nao esta em graus (projecao mudou?)")
                if x1 < BBOX_AC[0] or x0 > BBOX_AC[2] or y1 < BBOX_AC[1] or y0 > BBOX_AC[3]:
                    continue
                geom = shapely.make_valid(shape(forma.__geo_interface__))
                if geom.intersects(acre):
                    linhas.append({**{k: (str(v) if v not in (None, "") else None)
                                      for k, v in zip(campos, reg)}, "wkt": geom.wkt})
        poligonos = pd.DataFrame(linhas)
        bruto = self.get(self._csv).content
        texto = next(bruto.decode(e) for e in ("utf-8-sig", "latin-1") if _decodifica(bruto, e))
        sep = ";" if texto[:2000].count(";") > texto[:2000].count(",") else ","
        cad = pd.read_csv(io.StringIO(texto), sep=sep, dtype=str, keep_default_na=False)
        cad.columns = [c.strip().lower() for c in cad.columns]
        col_uf = next((c for c in cad.columns if c in ("uf", "ufs", "uf_abrang") or c.startswith("uf")), None)
        if col_uf:
            cad = cad[cad[col_uf].str.contains(r"\bAC\b", regex=True)]
        print(f"{self.nome}: {len(poligonos)} poligonos tocam o Acre; {len(cad)} UCs no cadastro com AC",
              flush=True)
        return {"mma_uc_poligono": poligonos, "mma_uc_cadastro": cad}

    def carregar(self, saida: dict[str, pd.DataFrame]) -> int:
        for tabela, df in saida.items():
            df = df.copy()
            df["data_coleta"] = self.data_coleta
            df.to_sql(tabela, self.engine, schema="raw", if_exists="replace", index=False)
        return sum(len(d) for d in saida.values())


def _decodifica(bruto: bytes, enc: str) -> bool:
    try:
        bruto.decode(enc)
        return True
    except UnicodeDecodeError:
        return False


class ColetorFUNAI(Coletor):
    nome = "funai_terras_indigenas"
    WFS = "https://geoserver.funai.gov.br/geoserver/Funai/ows"

    def __init__(self) -> None:
        super().__init__()
        ctx = ssl.create_default_context(cafile=certifi.where())
        ctx.load_verify_locations(cafile=str(CERT_SECTIGO))
        self.http.close()
        self.http = httpx.Client(timeout=300, follow_redirects=True, verify=ctx,
                                 headers={"User-Agent": "dados-educacao-acre/1.0"})

    def verificar(self) -> str | None:
        return None

    def _camada(self, nome: str) -> list[dict]:
        gj = self.get(self.WFS, params={
            "service": "WFS", "version": "1.0.0", "request": "GetFeature", "typeName": nome,
            "outputFormat": "application/json", "BBOX": ",".join(map(str, BBOX_AC))}).json()
        self.salvar_raw(nome.replace(":", "_") + ".geojson", json.dumps(gj).encode())
        return [{**f["properties"], "wkt": shape(f["geometry"]).wkt}
                for f in gj["features"] if f.get("geometry")]

    def baixar(self) -> dict[str, pd.DataFrame]:
        tis = [t for t in self._camada("Funai:tis_poligonais") if "AC" in str(t.get("uf_sigla"))]
        aldeias = self._camada("Funai:aldeias_pontos")
        print(f"{self.nome}: {len(tis)} terras indigenas com AC; {len(aldeias)} aldeias no retangulo",
              flush=True)
        # o geoserver nao informa data: compara o conteudo; igual a ultima carga = nao grava
        self.conteudo_igual(json.dumps([tis, aldeias], sort_keys=True, default=str).encode())
        return {"funai_terra_indigena": pd.DataFrame(tis), "funai_aldeia": pd.DataFrame(aldeias)}

    def carregar(self, saida: dict[str, pd.DataFrame]) -> int:
        for tabela, df in saida.items():
            df = df.astype({c: "string" for c in df.columns if df[c].dtype == object})
            df["data_coleta"] = self.data_coleta
            df.to_sql(tabela, self.engine, schema="raw", if_exists="replace", index=False)
        return sum(len(d) for d in saida.values())
