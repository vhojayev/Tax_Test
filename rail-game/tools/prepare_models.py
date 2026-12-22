#!/usr/bin/env python3
"""Turn raw AI-generated GLBs into game-ready ones: scale, orient, simplify, cut out moving parts.

pip install bpy scipy scikit-image; python3 prepare_models.py <raw dir> <models dir> [name ...]
In game: 1 unit = 1 m, y = 0 is the ground or rail top, vehicles face -Z, building fronts face +Z.
"""
import math, sys
import bpy, bmesh
import numpy as np
from scipy import ndimage
from skimage import measure
from mathutils import Matrix, Vector

RAW, OUT = sys.argv[1:3]
ONLY = sys.argv[3:]

# name: size in m of the longest side, rotation about up (deg), triangles, texture px, bottom slice to drop
SIMPLE = {
    "bldg":   dict(size=13.5, turn=0,   tris=20000, tex=2048),
    "hotel":  dict(size=17.0, turn=0,   tris=20000, tex=2048),
    "shop":   dict(size=17.0, turn=-90, tris=16000, tex=2048),
    "house1": dict(size=11.0, turn=0,   tris=16000, tex=2048),
    "house2": dict(size=9.0,  turn=-90, tris=9000,  tex=1024),
    "depot":  dict(size=26.0, turn=0,   tris=18000, tex=2048),
    "mine":   dict(size=30.0, turn=0,   tris=26000, tex=2048),
    "mill":   dict(size=95.0, turn=0,   tris=45000, tex=2048),
}
# Vehicles. Positions are in raw space after "pre" (turn so that the front faces -Y): along the length,
# height above the lowest point, radius. "band": how far from the middle the wheels sit, "rods": frozen rods
# to cut away (across, along, height); the game draws moving ones.
VEHICLES = {
    "loco": dict(size=10.0, tris=75000, tex=4096, band=(0.050, 0.0985), wheels=[
        ("driver_0", -0.0913, 0.0793, 0.0800), ("driver_1", 0.0913, 0.0800, 0.0808), ("driver_2", 0.2967, 0.0775, 0.0775),
        ("small_0", -0.3413, 0.0442, 0.0410)],
        rods=[((0.0985, 1), (-0.170, 0.335), (0.055, 0.118)), ((0.090, 0.0985), (0.165, 0.225), (0.055, 0.100))]),
    "american": dict(size=9.6, pre=-90, tris=70000, tex=2048, band=(0.055, 0.0975), wheels=[
        ("driver_0", 0.0795, 0.0935, 0.0930), ("driver_1", 0.3100, 0.0935, 0.0930),
        ("small_0", -0.3280, 0.0425, 0.0410), ("small_1", -0.1475, 0.0420, 0.0405)],
        rods=[((0.0975, 0.137), (-0.203, 0.350), (0.075, 0.155))]),
    "tenwheeler": dict(raw="tenw", size=10.6, tris=70000, tex=2048, band=(0.055, 0.0975), wheels=[
        ("driver_0", -0.0543, 0.0875, 0.0790), ("driver_1", 0.0990, 0.0850, 0.0785), ("driver_2", 0.3015, 0.0800, 0.0775),
        ("small_0", -0.3590, 0.0380, 0.0425), ("small_1", -0.1680, 0.0500, 0.0400)],
        rods=[((0.0975, 0.128), (-0.213, 0.350), (0.030, 0.124))]),
    "consolidation": dict(raw="consol", size=11.0, tris=75000, tex=2048, band=(0.050, 0.0865), wheels=[
        ("driver_0", -0.1240, 0.0660, 0.0655), ("driver_1", 0.0160, 0.0660, 0.0655),
        ("driver_2", 0.1540, 0.0660, 0.0655), ("driver_3", 0.2960, 0.0640, 0.0640), ("small_0", -0.3630, 0.0430, 0.0435)],
        rods=[((0.0865, 0.128), (-0.213, 0.335), (0.010, 0.098)), ((0.0865, 0.150), (-0.165, -0.060), (0.010, 0.130))]),
    "shay": dict(size=10.0, tris=70000, tex=2048, band=(0.050, 0.1000), wheels=[
        ("small_0", -0.3740, 0.0605, 0.0610), ("small_1", -0.2260, 0.0605, 0.0610),
        ("small_2", 0.2370, 0.0605, 0.0610), ("small_3", 0.3640, 0.0605, 0.0610)]),
    "tender": dict(size=6.9, turn=0, tris=26000, tex=2048, band=(0.097, 0.130), wheels=[
        ("small_0", -0.3333, 0.0777, 0.081), ("small_1", -0.1360, 0.0777, 0.081),
        ("small_2", 0.1347, 0.0777, 0.081), ("small_3", 0.3347, 0.0777, 0.081)]),
    # Both wheels of an axle in one piece keeps long trains cheap to draw.
    "gondola": dict(size=9.0, pre=-90, tris=13000, tex=2048, band=(0.062, 0.100), axles=True, wheels=[
        ("small_0", -0.3870, 0.0570, 0.0560), ("small_1", -0.2390, 0.0570, 0.0560),
        ("small_2", 0.2430, 0.0570, 0.0560), ("small_3", 0.3970, 0.0570, 0.0560)]),
}
# Repaint the green of the tender to match other engines.
for paint, colour in dict(maroon=(0.20, 0.030, 0.045), blue=(0.05, 0.08, 0.19), black=(0.09, 0.09, 0.095)).items():
    VEHICLES["tender_" + paint] = dict(VEHICLES["tender"], raw="tender", paint=colour)


def load(name):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=f"{RAW}/{name}.glb")
    ob = [o for o in bpy.data.objects if o.type == "MESH"][0]
    ob.data.transform(ob.matrix_world)
    ob.parent = None
    ob.matrix_world = Matrix()
    for o in list(bpy.data.objects):
        if o != ob:
            bpy.data.objects.remove(o)
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(ob.data)
    bm.free()
    for m in ob.data.materials:
        m.surface_render_method = "DITHERED"
        bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        for link in list(bsdf.inputs["Alpha"].links):
            m.node_tree.links.remove(link)
        bsdf.inputs["Alpha"].default_value = 1.0
    return ob


def simplify(ob, tris):
    ob.data.calc_loop_triangles()
    have = len(ob.data.loop_triangles)
    if have <= tris:
        return
    bpy.context.view_layer.objects.active = ob
    mod = ob.modifiers.new("d", "DECIMATE")
    mod.ratio = tris / have
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.ops.object.modifier_apply(modifier="d")


def separate(ob, name, test):
    """Move the faces whose centre passes the test into a new object."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    keep = bm.copy()
    bmesh.ops.delete(keep, geom=[f for f in keep.faces if not test(f.calc_center_median())], context="FACES")
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if test(f.calc_center_median())], context="FACES")
    bm.to_mesh(ob.data)
    me = bpy.data.meshes.new(name)
    keep.to_mesh(me)
    for m in ob.data.materials:
        me.materials.append(m)
    new = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(new)
    print("  part", name, len(me.polygons))
    return new


FAR = dict(bldg=700, hotel=900, shop=700, house1=700, house2=800, depot=1000, mine=2500, mill=5000,
    gondola=900, heap=350, loco=5000, american=4000, tenwheeler=4000, consolidation=4500, shay=4500,
    tender=2000, tender_maroon=2000, tender_blue=2000, tender_black=2000)


def add_far(name, obs):
    """A light stand-in for distant views: a clean shell around the model with its colours baked on.

    Simplifying the generated mesh itself does not get below about 10,000 triangles, as it is made of
    many loose fragments.
    """
    copies = []
    for o in obs:
        c = o.copy()
        c.data = o.data.copy()
        bpy.context.scene.collection.objects.link(c)
        c.data.transform(Matrix.Translation(c.location))
        c.location = (0, 0, 0)
        copies.append(c)
    bpy.ops.object.select_all(action="DESELECT")
    for c in copies:
        c.select_set(True)
    bpy.context.view_layer.objects.active = copies[0]
    if len(copies) > 1:
        bpy.ops.object.join()
    source = copies[0]

    # Solid voxels: the surface plus everything the outside air cannot reach.
    me = source.data
    me.calc_loop_triangles()
    v = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", v)
    v = v.reshape(-1, 3)
    t = np.empty(len(me.loop_triangles) * 3, int)
    me.loop_triangles.foreach_get("vertices", t)
    t = v[t.reshape(-1, 3)]
    area = np.linalg.norm(np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]), axis=1)
    rng = np.random.default_rng(1)
    pick = t[rng.choice(len(t), 1500000, p=area / area.sum())]
    u = rng.random((len(pick), 2))
    u[u.sum(1) > 1] = 1 - u[u.sum(1) > 1]
    pts = pick[:, 0] + u[:, :1] * (pick[:, 1] - pick[:, 0]) + u[:, 1:] * (pick[:, 2] - pick[:, 0])
    lo, cell = v.min(0), np.ptp(v, axis=0).max() / 110
    at = ((pts - lo) / cell).astype(int) + 4
    shell = np.zeros(at.max(0) + 5, bool)
    shell[tuple(at.T)] = True
    closed = ndimage.binary_dilation(shell, iterations=2)
    air, _ = ndimage.label(~closed)
    solid = shell | ndimage.binary_erosion(air != air[0, 0, 0], iterations=2)
    vol = ndimage.gaussian_filter(solid.astype(np.float32), 0.6)
    verts, faces, _, _ = measure.marching_cubes(vol, 0.45)
    fm = bpy.data.meshes.new("far")
    fm.from_pydata(((verts - 3.5) * cell + lo).tolist(), [], faces[:, ::-1].tolist())
    far = bpy.data.objects.new("far", fm)
    bpy.context.scene.collection.objects.link(far)
    bpy.context.view_layer.objects.active = far
    bpy.ops.object.select_all(action="DESELECT")
    far.select_set(True)
    simplify(far, FAR[name] * 3)
    wrap = far.modifiers.new("w", "SHRINKWRAP")
    wrap.target = source
    bpy.ops.object.modifier_apply(modifier="w")
    simplify(far, FAR[name])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.006)
    bpy.ops.object.mode_set(mode="OBJECT")

    # Bake the colours of the detailed model.
    image = bpy.data.images.new(name + "_far", 512, 512)
    m = bpy.data.materials.new("far")
    m.use_nodes = True
    tex = m.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = image
    m.node_tree.nodes.active = tex
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.85
    fm.materials.append(m)
    glow = source.data.materials[0].copy()
    nodes, links = glow.node_tree.nodes, glow.node_tree.links
    colour = next(n for n in nodes if n.type == "BSDF_PRINCIPLED").inputs["Base Color"].links[0].from_socket
    emit = nodes.new("ShaderNodeEmission")
    links.new(colour, emit.inputs["Color"])
    links.new(emit.outputs[0], next(n for n in nodes if n.type == "OUTPUT_MATERIAL").inputs["Surface"])
    for i in range(len(source.data.materials)):
        source.data.materials[i] = glow
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 4
    source.select_set(True)
    bpy.context.view_layer.objects.active = far
    bpy.ops.object.bake(type="EMIT", use_selected_to_active=True, cage_extrusion=cell * 2.5, max_ray_distance=cell * 8, margin=6)
    links = m.node_tree.links
    links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bpy.data.objects.remove(source)
    return far


def finish(name, obs, size, turn, tex, floor):
    """Scale and turn everything, keep each part's own origin, then export."""
    m = Matrix.Rotation(math.radians(turn), 4, "Z") @ Matrix.Scale(size, 4) @ Matrix.Translation((0, 0, -floor))
    for o in obs:
        o.data.transform(m)
        if "pivot" in o:
            at = m @ Vector(o["pivot"])
            o.data.transform(Matrix.Translation(-at))
            o.location = at
            del o["pivot"]
        for p in o.data.polygons:
            p.use_smooth = True
        o.data.set_sharp_from_angle(angle=math.radians(40))
        # Let large flat faces decide the shading, or they pick up false highlights from their edges.
        mod = o.modifiers.new("n", "WEIGHTED_NORMAL")
        mod.keep_sharp = True
        mod.weight = 100
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier="n")
    far = add_far(name, obs)
    print("  far", len(far.data.polygons))
    for img in bpy.data.images:
        if img.size[0] > tex:
            img.scale(tex, tex)
    bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}.glb", export_format="GLB", export_yup=True,
        export_image_format="JPEG", export_image_quality=88, export_animations=False)
    print(name, "tris", sum(len(o.data.polygons) for o in obs))


def low(ob):
    return min(v.co.z for v in ob.data.vertices)


def repaint(ob, colour):
    """Give every greenish pixel of the colour texture a new hue, keeping its brightness."""
    nodes = ob.data.materials[0].node_tree
    bsdf = next(n for n in nodes.nodes if n.type == "BSDF_PRINCIPLED")
    source = bsdf.inputs["Base Color"].links[0].from_node
    while source.type != "TEX_IMAGE":
        source = next(i for i in source.inputs if i.links).links[0].from_node
    img = source.image
    px = np.empty(img.size[0] * img.size[1] * 4, np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(-1, 4)
    red, green, blue = px[:, 0], px[:, 1], px[:, 2]
    amount = np.clip((green - np.maximum(red, blue)) / np.maximum(green, 0.02) / 0.10 - 0.8, 0, 1) * (green > red)
    target = np.array(colour) / np.mean(colour) * px[:, :3].mean(1, keepdims=True)
    target *= np.mean(colour) / 0.13
    px[:, :3] = px[:, :3] * (1 - amount[:, None]) + target * amount[:, None]
    img.pixels.foreach_set(np.clip(px, 0, 1).ravel())
    img.update()
    img.pack()


def vehicle(name, c):
    ob = load(c.get("raw", name))
    ob.data.transform(Matrix.Rotation(math.radians(c.get("pre", 0)), 4, "Z"))
    if "paint" in c:
        repaint(ob, c["paint"])
    floor = float(np.percentile([v.co.z for v in ob.data.vertices], 0.02))
    a, b = c["band"]
    parts = []
    for across, along, height in c.get("rods", []):
        rods = separate(ob, "rods", lambda p: across[0] < abs(p.x) <= across[1] and along[0] < p.y < along[1]
            and height[0] < p.z - floor < height[1])
        bpy.data.objects.remove(rods)
    for wname, y, h, r in c["wheels"]:
        z = floor + h
        for side, tag in [(0, "ab")] if c.get("axles") else [(-1, "a"), (1, "b")]:
            w = separate(ob, f"{wname}_{tag}", lambda p: a < (p.x * side if side else abs(p.x)) < b
                and (p.y - y) ** 2 + (p.z - z) ** 2 < (r * 1.02) ** 2)
            w["pivot"] = ((a + b) / 2 * side, y, z)
            simplify(w, 3500 if "driver" in wname else 1500)
            parts.append(w)
    ob.name = "body"
    simplify(ob, c["tris"])
    finish(name, [ob] + parts, c["size"], c.get("turn", 180), c["tex"], floor)


def heap():
    """The coal on the tender doubles as a load for the freight cars."""
    ob = load("tender")
    top = separate(ob, "heap", lambda p: abs(p.x) < 0.158 and -0.27 < p.y < 0.30 and p.z > 0.165)
    bpy.data.objects.remove(ob)
    simplify(top, 6000)
    top.name = "body"
    finish("heap", [top], 7.4, 0, 1024, low(top))


for n, c in SIMPLE.items():
    if ONLY and n not in ONLY:
        continue
    o = load(n)
    f = low(o)
    simplify(o, c["tris"])
    o.name = "body"
    finish(n, [o], c["size"], c["turn"], c["tex"], f)
for n, c in VEHICLES.items():
    if not ONLY or n in ONLY:
        vehicle(n, c)
if not ONLY or "heap" in ONLY:
    heap()
