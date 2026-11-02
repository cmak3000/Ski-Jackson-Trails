#!/usr/bin/env python3
"""Builds JSTFTrails/Resources/terrain.pack: a USGS 3DEP elevation grid for the JSTF trail region,
bundled in the app so elevation gain can use the ground's real height instead of noisy GPS altitude.

Usage: python3 Tools/make_dem_pack.py

USGS 3D Elevation Program data is U.S. government work in the public domain.
https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer

File format (little-endian): "JSDM", UInt32 width, UInt32 height, then four Float64:
west longitude and north latitude of the center of the top-left sample, and the longitude and
latitude step between samples (both positive); then width*height UInt16 samples, row by row from the
north, each the elevation in decimeters (0 = no data).
"""
import json, struct, urllib.request, pathlib
import numpy as np

ROOT = pathlib.Path(__file__).resolve().parent.parent
GEOJSON = ROOT / "JSTFTrails/Resources/jstf_trails.geojson"
OUT = ROOT / "JSTFTrails/Resources/terrain.pack"
MARGIN = 0.02            # degrees of padding around the trails
WIDTH, HEIGHT = 1400, 1540
URL = ("https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer/exportImage"
       "?bbox={w},{s},{e},{n}&bboxSR=4326&size={W},{H}&imageSR=4326&format=tiff&pixelType=F32"
       "&interpolation=RSP_BilinearInterpolation&f=image")

coords = [c for f in json.load(open(GEOJSON))["features"] for c in f["geometry"]["coordinates"]]
west, east = min(c[0] for c in coords) - MARGIN, max(c[0] for c in coords) + MARGIN
south, north = min(c[1] for c in coords) - MARGIN, max(c[1] for c in coords) + MARGIN
print("region", west, east, south, north)

with urllib.request.urlopen(URL.format(w=west, s=south, e=east, n=north, W=WIDTH, H=HEIGHT), timeout=300) as r:
    tiff = r.read()

# Minimal reader for the uncompressed, tiled float32 GeoTIFF the service returns.
bo = "<" if tiff[:2] == b"II" else ">"
def u(fmt, off): return struct.unpack(bo + fmt, tiff[off:off + struct.calcsize(fmt)])
tags = {}
ifd = u("I", 4)[0]
for i in range(u("H", ifd)[0]):
    tag, typ, cnt = u("HHI", ifd + 2 + i * 12)
    tags[tag] = (typ, cnt, ifd + 2 + i * 12 + 8)
def values(tag):
    typ, cnt, slot = tags[tag]
    size = {3: 2, 4: 4, 12: 8}[typ]
    fmt = {3: "H", 4: "I", 12: "d"}[typ]
    base = slot if size * cnt <= 4 else u("I", slot)[0]
    return list(struct.unpack(bo + fmt * cnt, tiff[base:base + size * cnt]))
width, height = values(256)[0], values(257)[0]
assert values(259)[0] == 1 and values(258)[0] == 32, "expected uncompressed float32"
tw, th = values(322)[0], values(323)[0]
offsets, counts = values(324), values(325)
across = (width + tw - 1) // tw
grid = np.full((height, width), np.nan, dtype=np.float32)
for index, (off, cnt) in enumerate(zip(offsets, counts)):
    tile = np.frombuffer(tiff[off:off + cnt], dtype=bo + "f4").reshape(th, tw)
    y0, x0 = (index // across) * th, (index % across) * tw
    h, w = min(th, height - y0), min(tw, width - x0)
    grid[y0:y0 + h, x0:x0 + w] = tile[:h, :w]

scale = values(33550)           # ModelPixelScale: x, y, z
tie = values(33922)             # ModelTiepoint: i, j, k, x, y, z  (top-left corner of the top-left pixel)
dlon, dlat = scale[0], scale[1]
lon0, lat0 = tie[3] + dlon / 2, tie[4] - dlat / 2     # center of the top-left sample
print("grid", width, "x", height, "step", dlon, dlat, "origin", lon0, lat0)

valid = np.isfinite(grid) & (grid > -500) & (grid < 5000)
decimeters = np.where(valid, np.clip(np.round(grid * 10), 1, 65535), 0).astype("<u2")
print("valid samples", int(valid.sum()), "of", grid.size, "min/max m", float(grid[valid].min()), float(grid[valid].max()))

OUT.write_bytes(b"JSDM" + struct.pack("<II4d", width, height, lon0, lat0, dlon, dlat) + decimeters.tobytes())
print(f"wrote {OUT} ({OUT.stat().st_size / 1e6:.1f} MB)")
