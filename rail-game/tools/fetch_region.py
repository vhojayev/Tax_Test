#!/usr/bin/env python3
"""Download real elevation + aerial imagery for the map region.

Elevation: AWS Terrain Tiles (terrarium encoding). Imagery: USGS National Map (public domain).
Usage: python3 fetch_region.py <output data dir>
"""
import concurrent.futures as cf, io, json, math, sys, time, urllib.request
import numpy as np
from PIL import Image, ImageFilter

LAT, LON, KM = 39.2, -105.4, 240.0   # map centre and side length
UNITS = 4800.0                       # side length in game units (1 unit = 50 m)
HEIGHT_N = 1025
OUT = sys.argv[1]

def merc(lat, lon):
    s = math.sin(math.radians(lat))
    return (lon + 180) / 360, 0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)

frac = KM / (40075.017 * math.cos(math.radians(LAT)))
cx, cy = merc(LAT, LON)
x0, y0 = cx - frac / 2, cy - frac / 2

def get(url):
    for i in range(4):
        try:
            return urllib.request.urlopen(url, timeout=30).read()
        except Exception:
            if i == 3: raise
            time.sleep(2 ** i)

def mosaic(url, z):
    n = 2 ** z
    a, b = int(x0 * n), int(y0 * n)
    c, d = int((x0 + frac) * n), int((y0 + frac) * n)
    img = Image.new("RGB", ((c - a + 1) * 256, (d - b + 1) * 256))
    def one(t):
        return t, Image.open(io.BytesIO(get(url.format(z=z, x=t[0], y=t[1])))).convert("RGB")
    with cf.ThreadPoolExecutor(12) as ex:
        for (x, y), im in ex.map(one, [(x, y) for x in range(a, c + 1) for y in range(b, d + 1)]):
            img.paste(im, ((x - a) * 256, (y - b) * 256))
    box = ((x0 * n - a) * 256, (y0 * n - b) * 256, ((x0 + frac) * n - a) * 256, ((y0 + frac) * n - b) * 256)
    return img, box

img, box = mosaic("https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png", 10)
a = np.asarray(img).astype(np.float32)
h = Image.fromarray(a[..., 0] * 256 + a[..., 1] + a[..., 2] / 256 - 32768)
h = np.asarray(h.resize((HEIGHT_N, HEIGHT_N), Image.BICUBIC, box=box))
h.astype("<f4").tofile(f"{OUT}/height.bin")
print("height metres", h.min(), h.max())

img, box = mosaic("https://basemap.nationalmap.gov/arcgis/rest/services/USGSImageryOnly/MapServer/tile/{z}/{y}/{x}", 11)
img.resize((4096, 4096), Image.LANCZOS, box=box).save(f"{OUT}/satellite.jpg", quality=88)

places = json.load(open(f"{OUT}/places.json"))
for p in places["cities"] + places["industries"]:
    mx, my = merc(p["lat"], p["lon"])
    p["x"] = round(((mx - x0) / frac - 0.5) * UNITS, 1)
    p["z"] = round(((my - y0) / frac - 0.5) * UNITS, 1)
    i, j = [int((p[k] / UNITS + 0.5) * (HEIGHT_N - 1)) for k in "zx"]
    print(p["name"], p["x"], p["z"], "elev", h[i, j])
json.dump(places, open(f"{OUT}/places.json", "w"), indent=1)

# Forest density from imagery: dark and not reddish = conifer forest.
s = np.asarray(Image.open(f"{OUT}/satellite.jpg").resize((512, 512), Image.LANCZOS).filter(ImageFilter.GaussianBlur(0.7))).astype(np.float32)
r, g, b = s[..., 0], s[..., 1], s[..., 2]
lum = (r + g + b) / 3
dark = np.clip((95 - lum) / 35, 0, 1)
green = np.clip((g - r + 6) / 10, 0, 1)
water = (b > g + 1) & (lum < 60)
hh = np.asarray(Image.fromarray(h).resize((512, 512)))
f = dark * green * ~water * np.clip((hh - 1750) / 150, 0, 1) * np.clip((3650 - hh) / 150, 0, 1)
(f * 255).astype(np.uint8).tofile(f"{OUT}/forest.bin")
print("forest cover", f.mean())
