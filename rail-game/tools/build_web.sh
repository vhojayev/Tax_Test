#!/bin/bash
# Browser version: tools/build_web.sh <output dir>
# Works on a copy of the project with lighter models and textures. Needs the web export template, bpy and Pillow.
set -e
OUT=$(realpath -m "$1"); HERE=$(cd "$(dirname "$0")/.." && pwd); COPY=${WEB_COPY:-$(mktemp -d)}
mkdir -p "$OUT" "$COPY"
tar -C "$HERE" --exclude=./build --exclude=./.godot --exclude=./models --exclude=./tests -cf - . | tar -C "$COPY" -xf -
mkdir -p "$COPY/models"; cp "$HERE"/models/*.glb.import "$COPY/models/"
if [ ! -f "$COPY/models/loco.glb" ]; then
	cd "$HERE"
	python3 tools/lighten_models.py models "$COPY/models" loco american consolidation tenwheeler shay > /dev/null &
	python3 tools/lighten_models.py models "$COPY/models" tender tender_black tender_blue tender_maroon gondola heap > /dev/null &
	python3 tools/lighten_models.py models "$COPY/models" bldg hotel shop house1 house2 depot mill mine > /dev/null &
	wait
fi
python3 - "$COPY" <<'P'
import glob, sys
from PIL import Image
for f in glob.glob(sys.argv[1] + "/textures/*.jpg"):
    Image.open(f).convert("RGB").resize((1024, 1024), Image.LANCZOS).save(f, quality=90)
P
cd "$COPY"
godot --headless --path . --import > import.log 2>&1
mkdir -p build/web
godot --headless --path . --export-release Web build/web/index.html > export.log 2>&1
grep -h ERROR import.log export.log || true
python3 "$HERE/tools/pack_web.py" build/web "$HERE/web/index.html" "$OUT"
