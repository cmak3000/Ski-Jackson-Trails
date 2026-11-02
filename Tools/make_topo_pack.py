#!/usr/bin/env python3
"""Builds JSTFTrails/Resources/topo_tiles.pack: USGS Topo tiles for the JSTF trail region,
bundled in the app so the map works without cell service.

Usage: python3 Tools/make_topo_pack.py

USGS National Map data is U.S. government work in the public domain.
https://basemap.nationalmap.gov/arcgis/rest/services/USGSTopo/MapServer

File format (little-endian): "JSTT" magic, UInt32 index length, JSON index
{"z/x/y": [offset, length]} (offsets relative to the end of the index), then the tile bytes.
"""
import json, math, struct, urllib.request, concurrent.futures, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
GEOJSON = ROOT / "JSTFTrails/Resources/jstf_trails.geojson"
OUT = ROOT / "JSTFTrails/Resources/topo_tiles.pack"
MIN_Z, MAX_Z, MARGIN = 10, 16, 0.02   # degrees of padding around the trails
URL = "https://basemap.nationalmap.gov/arcgis/rest/services/USGSTopo/MapServer/tile/{z}/{y}/{x}"

def tile(lon, lat, z):
    n = 2 ** z
    return (int((lon + 180) / 360 * n),
            int((1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n))

coords = [c for f in json.load(open(GEOJSON))["features"] for c in f["geometry"]["coordinates"]]
west, east = min(c[0] for c in coords) - MARGIN, max(c[0] for c in coords) + MARGIN
south, north = min(c[1] for c in coords) - MARGIN, max(c[1] for c in coords) + MARGIN
print("region", west, east, south, north)

wanted = []
for z in range(MIN_Z, MAX_Z + 1):
    x0, y1 = tile(west, south, z)
    x1, y0 = tile(east, north, z)
    wanted += [(z, x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)]
print(len(wanted), "tiles")

def fetch(t):
    z, x, y = t
    for _ in range(3):
        try:
            with urllib.request.urlopen(URL.format(z=z, x=x, y=y), timeout=30) as r:
                return t, r.read()
        except Exception:
            pass
    raise SystemExit(f"failed to fetch {t}")

with concurrent.futures.ThreadPoolExecutor(4) as pool:
    results = list(pool.map(fetch, wanted))

index, blob = {}, bytearray()
for (z, x, y), data in results:
    index[f"{z}/{x}/{y}"] = [len(blob), len(data)]
    blob += data
head = json.dumps(index, separators=(",", ":")).encode()
OUT.write_bytes(b"JSTT" + struct.pack("<I", len(head)) + head + bytes(blob))
print(f"wrote {OUT} ({OUT.stat().st_size / 1e6:.1f} MB)")
