class_name Models
extends RefCounted
## Placeholder models built in code. 1 unit is about 1 m; forward is -Z; y = 0 is rail top.
## Swap any of these functions for a load() of a finished model later.

const GAUGE := 1.6
static var _mats := {}


static func mat(name: String) -> StandardMaterial3D:
	if _mats.has(name):
		return _mats[name]
	# colour, metallic, roughness
	var defs := {
		black = [Color(0.035, 0.037, 0.042), 0.55, 0.38], smokebox = [Color(0.075, 0.075, 0.08), 0.5, 0.62],
		steel = [Color(0.55, 0.56, 0.58), 0.95, 0.28], brass = [Color(0.80, 0.56, 0.22), 0.95, 0.25],
		red = [Color(0.34, 0.045, 0.03), 0.1, 0.45], green = [Color(0.035, 0.12, 0.07), 0.25, 0.35],
		wood = [Color(0.23, 0.12, 0.065), 0.0, 0.85], tie = [Color(0.12, 0.085, 0.06), 0.0, 0.95],
		rust = [Color(0.27, 0.105, 0.05), 0.1, 0.85], coal = [Color(0.018, 0.018, 0.02), 0.1, 0.55],
		ore = [Color(0.30, 0.10, 0.05), 0.05, 0.95], glass = [Color(0.05, 0.06, 0.07), 0.3, 0.08],
		concrete = [Color(0.36, 0.34, 0.31), 0.0, 0.9], roof = [Color(0.16, 0.13, 0.12), 0.1, 0.8],
		sheet = [Color(0.25, 0.23, 0.22), 0.5, 0.7], cream = [Color(0.66, 0.55, 0.36), 0.0, 0.8],
	}
	var m := StandardMaterial3D.new()
	m.albedo_color = defs[name][0]
	m.metallic = defs[name][1]
	m.roughness = defs[name][2]
	_mats[name] = m
	return m


## Collects shapes and merges them into one mesh with a surface per material.
class Builder:
	var parts := {}

	func put(material: String, mesh: Mesh, at: Vector3, basis := Basis()) -> Builder:
		if not parts.has(material):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			parts[material] = st
		parts[material].append_from(mesh, 0, Transform3D(basis, at))
		return self

	func box(material: String, size: Vector3, at: Vector3, basis := Basis()) -> Builder:
		var m := BoxMesh.new()
		m.size = size
		return put(material, m, at, basis)

	## axis: "y" upright, "z" lengthwise, "x" across
	func cyl(material: String, r0: float, r1: float, length: float, at: Vector3, axis := "y", seg := 24) -> Builder:
		var m := CylinderMesh.new()
		m.bottom_radius = r0
		m.top_radius = r1
		m.height = length
		m.radial_segments = seg
		m.rings = 1
		var b := Basis()
		if axis == "z":
			b = Basis(Vector3.RIGHT, -PI / 2)
		elif axis == "x":
			b = Basis(Vector3.BACK, -PI / 2)
		return put(material, m, at, b)

	func ball(material: String, r: float, at: Vector3, squash := 1.0) -> Builder:
		var m := SphereMesh.new()
		m.radius = r
		m.height = r * 2.0
		m.radial_segments = 20
		m.rings = 10
		return put(material, m, at, Basis().scaled(Vector3(1, squash, 1)))

	func mesh() -> ArrayMesh:
		var out := ArrayMesh.new()
		for k in parts:
			parts[k].commit(out)
			out.surface_set_material(out.get_surface_count() - 1, Models.mat(k))
		return out

	func node() -> MeshInstance3D:
		var n := MeshInstance3D.new()
		n.mesh = mesh()
		return n


static func wheel(r: float, spokes: int, weight := false) -> MeshInstance3D:
	var b := Builder.new()
	var tyre := TorusMesh.new()
	tyre.outer_radius = r
	tyre.inner_radius = r * 0.84
	tyre.rings = 32
	tyre.ring_segments = 8
	b.put("steel", tyre, Vector3.ZERO, Basis(Vector3.BACK, PI / 2).scaled(Vector3(1.5, 1, 1)))
	b.cyl("red", r * 0.2, r * 0.2, 0.2, Vector3.ZERO, "x", 12)
	for i in spokes:
		var q := Basis(Vector3.RIGHT, TAU * i / spokes)
		b.box("red", Vector3(0.07, r * 0.88, 0.075), q * Vector3(0, r * 0.44, 0), q)
	if weight:
		b.box("red", Vector3(0.1, r * 0.34, r * 0.8), Vector3(0, r * 0.62, 0))
	return b.node()


## 2-8-0 Consolidation. Returns {node, drivers, rods, small_wheels, stack}
static func locomotive() -> Dictionary:
	var root := Node3D.new()
	var b := Builder.new()
	# Boiler, smokebox, firebox
	b.cyl("green", 0.92, 0.92, 5.6, Vector3(0, 2.55, -0.9), "z", 32)
	b.cyl("smokebox", 0.95, 0.95, 1.7, Vector3(0, 2.55, -4.5), "z", 32)
	b.cyl("smokebox", 0.80, 0.86, 0.14, Vector3(0, 2.55, -5.40), "z", 32)
	b.cyl("steel", 0.16, 0.12, 0.16, Vector3(0, 2.55, -5.54), "z", 12)
	b.box("black", Vector3(1.75, 1.5, 2.2), Vector3(0, 2.2, 2.2))
	for z in [-3.6, -2.4, -1.1, 0.2, 1.5]:
		b.cyl("brass", 0.94, 0.94, 0.07, Vector3(0, 2.55, z), "z", 32)
	# Stack, domes, bell, headlamp
	b.cyl("black", 0.27, 0.30, 1.0, Vector3(0, 3.85, -4.6))
	b.cyl("black", 0.40, 0.40, 0.14, Vector3(0, 4.38, -4.6))
	b.cyl("black", 0.42, 0.34, 0.25, Vector3(0, 3.45, -4.6))
	b.cyl("green", 0.40, 0.38, 0.65, Vector3(0, 3.62, -2.9)).ball("brass", 0.38, Vector3(0, 3.94, -2.9), 0.7)
	b.cyl("green", 0.44, 0.42, 0.75, Vector3(0, 3.65, -0.5)).ball("brass", 0.42, Vector3(0, 4.02, -0.5), 0.7)
	b.cyl("brass", 0.20, 0.10, 0.28, Vector3(0, 3.78, -1.75)).box("black", Vector3(0.5, 0.07, 0.07), Vector3(0, 3.95, -1.75))
	b.box("black", Vector3(0.55, 0.6, 0.45), Vector3(0, 3.72, -5.2)).cyl("glass", 0.22, 0.22, 0.08, Vector3(0, 3.72, -5.45), "z")
	b.cyl("brass", 0.25, 0.25, 0.05, Vector3(0, 3.72, -5.43), "z")
	# Running boards, handrails, frame
	for s in [-1.0, 1.0]:
		b.box("black", Vector3(0.62, 0.07, 7.3), Vector3(s * 1.2, 1.88, -1.7))
		b.box("red", Vector3(0.05, 0.16, 7.3), Vector3(s * 1.5, 1.84, -1.7))
		b.cyl("steel", 0.025, 0.025, 6.6, Vector3(s * 0.98, 2.95, -2.0), "z", 6)
		b.box("black", Vector3(0.12, 0.65, 8.6), Vector3(s * 0.52, 1.05, -1.0))
		b.cyl("black", 0.40, 0.40, 1.15, Vector3(s * 1.18, 1.02, -4.35), "z")
		b.cyl("steel", 0.41, 0.41, 0.06, Vector3(s * 1.18, 1.02, -4.95), "z")
		b.box("black", Vector3(0.55, 0.5, 1.0), Vector3(s * 1.15, 1.6, -4.35))
		b.box("steel", Vector3(0.09, 0.09, 1.3), Vector3(s * 1.25, 1.28, -3.1))
		b.cyl("black", 0.21, 0.21, 1.5, Vector3(s * 1.28, 2.2, -0.2), "z", 14)
	b.box("red", Vector3(2.7, 0.35, 0.3), Vector3(0, 1.05, -5.75))
	# Cowcatcher
	for i in 9:
		var x := (i - 4) * 0.27
		b.box("red", Vector3(0.08, 0.09, 1.25), Vector3(x * 0.72, 0.55, -6.25), Basis(Vector3.UP, x * 0.35) * Basis(Vector3.RIGHT, -0.62))
	b.box("red", Vector3(2.2, 0.1, 0.1), Vector3(0, 0.2, -5.95))
	# Cab
	b.box("green", Vector3(2.7, 1.0, 0.09), Vector3(0, 1.95, 2.4)).box("green", Vector3(2.7, 0.35, 0.09), Vector3(0, 3.75, 2.4))
	for s in [-1.0, 1.0]:
		b.box("green", Vector3(0.08, 1.05, 2.1), Vector3(s * 1.35, 2.0, 3.4))
		b.box("green", Vector3(0.08, 0.3, 2.1), Vector3(s * 1.35, 3.72, 3.4))
		for z in [2.42, 3.4, 4.4]:
			b.box("green", Vector3(0.1, 1.2, 0.12), Vector3(s * 1.35, 3.0, z))
		b.box("glass", Vector3(0.03, 1.0, 0.85), Vector3(s * 1.34, 3.05, 2.9))
		b.box("glass", Vector3(0.7, 0.8, 0.03), Vector3(s * 0.95, 3.15, 2.42))
	b.box("black", Vector3(2.6, 0.1, 2.3), Vector3(0, 1.45, 3.5))
	b.box("black", Vector3(3.0, 0.1, 2.7), Vector3(0, 3.95, 3.5))
	b.box("black", Vector3(1.7, 0.16, 2.6), Vector3(0, 4.06, 3.5))
	root.add_child(b.node())
	var drivers: Array[Node3D] = []
	var rods: Array[Node3D] = []
	var small: Array[Node3D] = []
	for z in [-2.55, -0.95, 0.65, 2.25]:
		for s in [-1.0, 1.0]:
			var w := wheel(0.72, 12, true)
			w.position = Vector3(s * GAUGE / 2, 0.72, z)
			w.set_meta("side", s)
			root.add_child(w)
			drivers.append(w)
	for s in [-1.0, 1.0]:
		var rod := Builder.new().box("steel", Vector3(0.08, 0.15, 5.0), Vector3.ZERO).box("steel", Vector3(0.07, 0.12, 2.6), Vector3(s * 0.12, 0.02, -2.5)).node()
		rod.set_meta("side", s)
		rod.position = Vector3(s * 1.05, 0.72, -0.15)
		root.add_child(rod)
		rods.append(rod)
		var lead := wheel(0.42, 8)
		lead.position = Vector3(s * GAUGE / 2, 0.42, -5.35)
		root.add_child(lead)
		small.append(lead)
	return {node = root, drivers = drivers, rods = rods, small = small, stack = Vector3(0, 4.5, -4.6)}


static func _trucks(root: Node3D, b: Builder, z: float) -> Array[Node3D]:
	var wheels: Array[Node3D] = []
	for end in [-1.0, 1.0]:
		for s in [-1.0, 1.0]:
			b.box("black", Vector3(0.12, 0.28, 2.0), Vector3(s * 0.98, 0.5, end * z))
			for dz in [-0.75, 0.75]:
				var w := wheel(0.42, 6)
				w.position = Vector3(s * GAUGE / 2, 0.42, end * z + dz)
				root.add_child(w)
				wheels.append(w)
		b.box("black", Vector3(2.0, 0.22, 0.4), Vector3(0, 0.62, end * z))
	return wheels


## kind: tender, coal, ore, steel. Returns {node, wheels, load}
static func car(kind: int) -> Dictionary:
	var root := Node3D.new()
	var b := Builder.new()
	var wheels := _trucks(root, b, 2.4)
	var cargo := Builder.new()
	b.box("black", Vector3(2.5, 0.25, 7.6), Vector3(0, 0.95, 0))
	match kind:
		-1:   # tender
			b.box("green", Vector3(2.6, 1.5, 7.2), Vector3(0, 1.8, 0)).box("brass", Vector3(2.64, 0.06, 7.24), Vector3(0, 2.45, 0))
			b.box("green", Vector3(2.5, 0.6, 4.0), Vector3(0, 2.8, -1.5))
			_heap(cargo, "coal", Vector3(2.2, 0.8, 3.6), Vector3(0, 3.0, -1.5))
		Economy.STEEL:
			b.box("wood", Vector3(2.7, 0.18, 7.8), Vector3(0, 1.15, 0))
			for i in 8:
				b.box("wood", Vector3(0.1, 0.9, 0.1), Vector3(-1.3 if i % 2 else 1.3, 1.6, (i / 2 - 1.5) * 2.2))
			for y in 3:
				for x in 6 - y:
					cargo.box("steel", Vector3(0.3, 0.26, 7.0), Vector3((x - (5 - y) * 0.5) * 0.38, 1.38 + y * 0.29, 0))
		_:
			var m := "rust" if kind == Economy.COAL else "wood"
			for s in [-1.0, 1.0]:
				b.box(m, Vector3(0.1, 1.45, 7.6), Vector3(s * 1.35, 1.75, 0)).box(m, Vector3(2.7, 1.45, 0.1), Vector3(0, 1.75, s * 3.8))
				for i in 6:
					b.box("black", Vector3(0.1, 1.5, 0.12), Vector3(s * 1.44, 1.75, (i - 2.5) * 1.45))
			b.box(m, Vector3(2.7, 0.1, 7.6), Vector3(0, 1.15, 0))
			_heap(cargo, "coal" if kind == Economy.COAL else "ore", Vector3(2.55, 1.0, 7.3), Vector3(0, 2.1, 0))
	root.add_child(b.node())
	var load_node := cargo.node()
	root.add_child(load_node)
	return {node = root, wheels = wheels, load = load_node}


static func _heap(b: Builder, material: String, size: Vector3, at: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	b.box(material, Vector3(size.x, size.y * 0.5, size.z), at)
	for i in 70:
		var p := Vector3(rng.randf_range(-0.42, 0.42), 0, rng.randf_range(-0.46, 0.46))
		var lift := (0.25 - p.x * p.x) * 4.0 * size.y * 0.45
		var q := Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU)
		b.box(material, Vector3.ONE * rng.randf_range(0.3, 0.65), at + Vector3(p.x * size.x, size.y * 0.1 + lift, p.z * size.z), q)


## A loose cone of coal or ore on the ground.
static func _pile(b: Builder, material: String, r: float, at: Vector3) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(at.z * 7)
	b.cyl(material, r, r * 0.12, r * 0.62, at + Vector3(0, r * 0.31, 0), "y", 22)
	for i in 130:
		var f := sqrt(rng.randf())
		var a := rng.randf() * TAU
		var p := Vector3(cos(a) * f * r, (1.0 - f) * r * 0.66, sin(a) * f * r)
		b.box(material, Vector3.ONE * rng.randf_range(0.5, 1.3), at + p, Basis.from_euler(Vector3(rng.randf(), rng.randf(), rng.randf()) * TAU))


static func conifer() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# Whorls of drooping boughs, each a thin triangle pair, shaded darker toward the trunk.
	var levels := 9
	for l in levels:
		var f := float(l) / (levels - 1)
		var y := lerpf(1.6, 9.6, f)
		var r := lerpf(2.3, 0.35, pow(f, 0.85))
		var boughs := 8 if l < 6 else 5
		for i in boughs:
			var a := TAU * (i + rng.randf() * 0.5) / boughs + l * 0.7
			var dir := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-dir.z, 0, dir.x) * r * 0.46
			var rr := r * rng.randf_range(0.8, 1.15)
			var top := Vector3(0, y + 1.1, 0)
			var tip := dir * rr + Vector3(0, y - rr * 0.35, 0)
			var mid := dir * rr * 0.55 + Vector3(0, y + 0.25, 0)
			var inner := Color(0.030, 0.050, 0.022)
			var outer := Color(0.115, 0.175, 0.070)
			for tri in [[top, mid + side, mid], [top, mid, mid - side], [mid, mid + side * 1.05 - Vector3(0, 0.25, 0), tip], [mid, tip, mid - side * 1.05 - Vector3(0, 0.25, 0)]]:
				for v: Vector3 in tri:
					st.set_color(inner.lerp(outer, clampf(Vector2(v.x, v.z).length() / r, 0, 1)))
					st.set_normal((Vector3(v.x, 0.9, v.z)).normalized())
					st.add_vertex(v)
	for i in 5:
		var a0 := TAU * i / 5
		var a1 := TAU * (i + 1) / 5
		for v: Vector3 in [Vector3(cos(a0), 0, sin(a0)) * 0.25, Vector3(0, 8, 0), Vector3(cos(a1), 0, sin(a1)) * 0.25]:
			st.set_color(Color(0.05, 0.035, 0.025))
			st.set_normal(Vector3(v.x, 0.1, v.z).normalized())
			st.add_vertex(v)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	m.metallic_specular = 0.1
	st.set_material(m)
	return st.commit()


## Unit wall box standing on y = 0, scaled per building.
static func unit_box() -> ArrayMesh:
	var b := BoxMesh.new()
	var st := SurfaceTool.new()
	st.append_from(b, 0, Transform3D(Basis(), Vector3(0, 0.5, 0)))
	return st.commit()


## Unit house: walls to 0.62, then a gable roof along Z.
static func unit_house() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.append_from(BoxMesh.new(), 0, Transform3D(Basis().scaled(Vector3(0.9, 0.62, 0.92)), Vector3(0, 0.31, 0)))
	var p := PrismMesh.new()
	p.size = Vector3(1.06, 0.38, 1.04)
	st.append_from(p, 0, Transform3D(Basis(), Vector3(0, 0.81, 0)))
	return st.commit()


static func station() -> MeshInstance3D:
	var b := Builder.new()
	b.box("concrete", Vector3(4, 0.9, 34), Vector3(6, 0.1, 0))
	b.box("cream", Vector3(6, 4.2, 14), Vector3(11, 2.1, 0)).box("red", Vector3(6.1, 0.9, 14.1), Vector3(11, 0.5, 0))
	var roof := PrismMesh.new()
	roof.size = Vector3(8.5, 2.8, 17)
	b.put("roof", roof, Vector3(11, 5.6, 0)).box("wood", Vector3(6.0, 0.2, 26), Vector3(6.4, 4.1, 0), Basis(Vector3.BACK, 0.12))
	for i in 7:
		b.box("wood", Vector3(0.18, 3.6, 0.18), Vector3(4.6, 2.1, (i - 3) * 4.0))
	for i in 5:
		b.box("glass", Vector3(0.1, 1.5, 1.0), Vector3(7.97, 2.4, (i - 2) * 2.6))
		b.box("glass", Vector3(0.1, 1.5, 1.0), Vector3(14.03, 2.4, (i - 2) * 2.6))
	b.box("concrete", Vector3(0.9, 3.0, 0.9), Vector3(12, 7.0, 4))
	# Water tower
	b.cyl("wood", 2.1, 2.1, 3.4, Vector3(-7, 7.2, 12)).cyl("roof", 2.4, 0.1, 1.3, Vector3(-7, 9.5, 12))
	for i in 4:
		b.box("wood", Vector3(0.3, 5.6, 0.3), Vector3(-7 + (1.2 if i % 2 else -1.2), 2.8, 12 + (1.2 if i < 2 else -1.2)))
	return b.node()


## Returns {node, stacks: positions of chimneys that smoke}
static func industry(kind: String) -> Dictionary:
	var b := Builder.new()
	var stacks: Array[Vector3] = []
	if kind == "steel_mill":
		for i in 3:
			b.box("sheet", Vector3(16, 11, 62), Vector3(-22 + i * 17, 5.5, 0))
			var r := PrismMesh.new()
			r.size = Vector3(17, 5, 63)
			b.put("rust", r, Vector3(-22 + i * 17, 13.5, 0)).box("glass", Vector3(3, 1.6, 56), Vector3(-22 + i * 17, 16.4, 0))
		for i in 5:
			b.cyl("concrete", 1.7, 1.1, 38, Vector3(30, 19, -26 + i * 11))
			stacks.append(Vector3(30, 38.5, -26 + i * 11))
		for i in 2:   # blast furnaces with stoves
			var z := -14.0 + i * 26
			b.cyl("rust", 4.6, 3.2, 22, Vector3(43, 11, z)).cyl("rust", 3.2, 1.6, 5, Vector3(43, 24.5, z))
			for j in 3:
				b.cyl("sheet", 2, 2, 17, Vector3(53, 8.5, z - 6 + j * 6)).ball("sheet", 2, Vector3(53, 17, z - 6 + j * 6))
			b.box("rust", Vector3(2, 1.2, 34), Vector3(43, 15, z - 15), Basis(Vector3.RIGHT, 0.75))
		_pile(b, "coal", 10.0, Vector3(-46, 0, 14))
		_pile(b, "coal", 8.0, Vector3(-47, 0, 26))
		_pile(b, "ore", 10.0, Vector3(-46, 0, -14))
		_pile(b, "ore", 7.5, Vector3(-45, 0, -26))
	else:
		var ore := "coal" if kind == "coal_mine" else "ore"
		b.box("wood", Vector3(11, 8, 15), Vector3(-10, 4, 0)).box("sheet", Vector3(8, 5, 11), Vector3(12, 2.5, 12))
		var r := PrismMesh.new()
		r.size = Vector3(12.5, 4, 16.5)
		b.put("rust", r, Vector3(-10, 10, 0)).box("wood", Vector3(2.6, 2.6, 26), Vector3(-10, 9, 16), Basis(Vector3.RIGHT, 0.5))
		for x in [-1.0, 1.0]:   # headframe
			for z in [-1.0, 1.0]:
				b.box("wood", Vector3(0.6, 20, 0.6), Vector3(6 + x * 2.4, 9.7, -4 + z * 2.6), Basis(Vector3.BACK, x * 0.07) * Basis(Vector3.RIGHT, -z * 0.07))
			b.box("wood", Vector3(0.6, 23, 0.6), Vector3(6 + x * 2.0, 9.5, -12), Basis(Vector3.RIGHT, 0.55))
		for y in [5.0, 10.0, 15.0]:
			b.box("wood", Vector3(5.4, 0.4, 5.8), Vector3(6, y, -4))
		var w := TorusMesh.new()
		w.outer_radius = 2.1
		w.inner_radius = 1.8
		b.put("steel", w, Vector3(6, 20.5, -4), Basis(Vector3.BACK, PI / 2))
		b.cyl("concrete", 1.1, 0.8, 17, Vector3(15, 8.5, 5))
		stacks.append(Vector3(15, 17.4, 5))
		for h in [Vector3(-2, 0, 27), Vector3(8, 0, 34), Vector3(-15, 0, 35)]:
			_pile(b, ore, 8.0, h)
	return {node = b.node(), stacks = stacks}


static func smoke(amount: int, size: float, life: float, dark := 0.25) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-150, -50, -150), Vector3(300, 200, 300))
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3.UP
	m.spread = 12
	m.initial_velocity_min = 5
	m.initial_velocity_max = 8
	m.gravity = Vector3(1.6, 0.8, 0.5)
	m.damping_min = 0.8
	m.damping_max = 1.4
	m.angle_max = 360
	m.angular_velocity_min = -25
	m.angular_velocity_max = 25
	m.scale_min = 0.7
	m.scale_max = 1.2
	var c := Curve.new()
	c.add_point(Vector2(0, 0.15))
	c.add_point(Vector2(1, 1))
	var ct := CurveTexture.new()
	ct.curve = c
	m.scale_curve = ct
	var g := Gradient.new()
	g.colors = PackedColorArray([Color(dark, dark, dark, 0.0), Color(dark, dark, dark, 0.55), Color(0.6, 0.6, 0.6, 0.0)])
	g.offsets = PackedFloat32Array([0, 0.08, 1])
	var gt := GradientTexture1D.new()
	gt.gradient = g
	m.color_ramp = gt
	p.process_material = m
	var q := QuadMesh.new()
	q.size = Vector2.ONE * size
	var s := StandardMaterial3D.new()
	s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	s.vertex_color_use_as_albedo = true
	s.albedo_texture = _puff()
	s.roughness = 1.0
	s.proximity_fade_enabled = true
	s.proximity_fade_distance = 2.0
	q.material = s
	p.draw_pass_1 = q
	return p


static var _puff_tex: ImageTexture

static func _puff() -> ImageTexture:
	if _puff_tex:
		return _puff_tex
	var n := FastNoiseLite.new()
	n.frequency = 0.035
	n.fractal_octaves = 4
	var img := Image.create(128, 128, true, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var d := Vector2(x - 63.5, y - 63.5).length() / 64.0
			var v := n.get_noise_2d(x, y) * 0.5 + 0.5
			img.set_pixel(x, y, Color(0.75 + v * 0.35, 0.75 + v * 0.35, 0.75 + v * 0.35, clampf((1.0 - d) * 2.2 - v * 1.0, 0, 1)))
	img.generate_mipmaps()
	_puff_tex = ImageTexture.create_from_image(img)
	return _puff_tex
