"""Compress the export and cut it into files small enough for hosts with a size limit, and put them beside our own page.
python3 tools/pack_web.py <export dir> <page> <output dir>"""
import glob, os, shutil, sys, zlib

SRC, PAGE, OUT = sys.argv[1:4]
PART = 15_000_000
for old in glob.glob(OUT + "/*.part*.bin"):
    os.remove(old)
sizes, full = {}, {}
for kind in ("wasm", "pck"):
    raw = open(f"{SRC}/index.{kind}", "rb").read()
    z = zlib.compressobj(9, zlib.DEFLATED, -15)   # the page unpacks it as "deflate-raw"
    data = z.compress(raw) + z.flush()
    full[kind] = len(raw)
    parts = [data[i:i + PART] for i in range(0, len(data), PART)]
    for i, p in enumerate(parts):
        open(f"{OUT}/{kind}.part{i}.bin", "wb").write(p)
    sizes[kind] = [len(p) for p in parts]
for f in glob.glob(SRC + "/index*.js"):
    shutil.copy(f, OUT)
shutil.copy(os.path.dirname(PAGE) + "/poster.jpg", OUT)
html = open(PAGE).read().replace("/*SIZES*/", str(sizes)).replace("/*FULL*/", str(full))
open(OUT + "/index.html", "w").write(html)
print("total MB", round(sum(map(sum, sizes.values())) / 1e6, 1), sizes)
