"""Smaller copies of the finished models for the browser version.
python3 tools/lighten_models.py models <output dir> [name ...]"""
import glob, os, sys
import math
import bpy

SRC, OUT, ONLY = sys.argv[1], sys.argv[2], sys.argv[3:]
ENGINES = ["loco", "american", "consolidation", "tenwheeler", "shay"]

for path in sorted(glob.glob(SRC + "/*.glb")):
    name = os.path.basename(path)[:-4]
    if ONLY and name not in ONLY:
        continue
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path, merge_vertices=True)
    engine = name in ENGINES
    body = 22000 if engine else 9000 if name in ("mill", "mine") or name.startswith("tender") else 6000 if name != "heap" else 1500
    report = []
    for ob in [o for o in bpy.data.objects if o.type == "MESH"]:
        want = body if ob.name == "body" else 1300 if ob.name.startswith("driver") else 450 if ob.name.startswith("small") else 10 ** 9
        have = sum(len(p.vertices) - 2 for p in ob.data.polygons)
        if have > want:
            bpy.context.view_layer.objects.active = ob
            mod = ob.modifiers.new("d", "DECIMATE")
            mod.ratio = want / have
            bpy.ops.object.modifier_apply(modifier="d")
            # Large flat faces decide the shading, as in prepare_models.py.
            ob.data.normals_split_custom_set([(0, 0, 0)] * len(ob.data.loops))
            ob.data.set_sharp_from_angle(angle=math.radians(40))
            mod = ob.modifiers.new("n", "WEIGHTED_NORMAL")
            mod.keep_sharp = True
            mod.weight = 100
            bpy.ops.object.modifier_apply(modifier="n")
            have = sum(len(p.vertices) - 2 for p in ob.data.polygons)
        report.append(f"{ob.name} {have}")
    for img in bpy.data.images:
        side = 1024 if engine else 512 if name == "heap" else 1024
        if img.size[0] > side and img.size[0] > 256:
            img.scale(side, side)
            img.pack()
    bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}.glb", export_image_format="JPEG", export_jpeg_quality=85, export_yup=True, export_tangents=False)
    print(name, os.path.getsize(f"{OUT}/{name}.glb") // 1024, "KB", ", ".join(report[:4]))
