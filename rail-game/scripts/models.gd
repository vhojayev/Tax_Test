class_name Models
extends RefCounted
## Finished models come from res://models (see tools/prepare_models.py); the rest is built in code.
## 1 unit is about 1 m; forward is -Z; y = 0 is rail top.

const GAUGE := 1.6
static var _mats := {}


static func mat(name: String) -> StandardMaterial3D:
	if _mats.has(name):
		return _mats[name]
	# colour, metallic, roughness
	var defs := {
		black = [Color(0.035, 0.037, 0.042), 0.55, 0.38], smokebox = [Color(0.075, 0.075, 0.08), 0.5, 0.62],
		steel = [Color(0.50, 0.49, 0.47), 0.55, 0.42], brass = [Color(0.80, 0.56, 0.22), 0.95, 0.25],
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


## The browser version, or any build started with "-- --light": fewer triangles and cheaper light.
static var light := OS.has_feature("web") or "--light" in OS.get_cmdline_user_args()

## Beyond this many metres the light "far" mesh inside each model takes over.
const FAR_FROM := {loco = 170.0, tender = 130.0, tender_maroon = 130.0, tender_blue = 130.0, tender_black = 130.0, gondola = 110.0, heap = 90.0, mine = 380.0, mill = 700.0, hotel = 230.0, bldg = 200.0, shop = 200.0, depot = 260.0}

static func scene(name: String) -> Node3D:
	var root: Node3D = (load("res://models/%s.glb" % name) as PackedScene).instantiate()
	for n: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		_range(n, name, n.name == "far")
	if not _tuned.has(name):
		# Generated paint is baked dark and very metallic; lift it so that it reads in daylight.
		_tuned[name] = true
		for n: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			var m := n.mesh.surface_get_material(0) as BaseMaterial3D
			var lift: float = LIFT.get(name, 1.15)
			m.albedo_color = Color(lift, lift, lift)
			if n.name != "far":
				m.metallic = 0.45
	return root


static func _range(n: GeometryInstance3D, name: String, far: bool) -> void:
	var from: float = FAR_FROM.get(name, 170.0) * (0.5 if light else 1.0)
	if far:
		n.visibility_range_begin = from
	else:
		n.visibility_range_end = from


static var _tuned := {}
const LIFT := {loco = 1.4, tender = 1.35, tender_maroon = 1.35, tender_blue = 1.35, tender_black = 1.35, american = 1.15, tenwheeler = 1.1,
	consolidation = 0.95, shay = 1.1, gondola = 1.5, mine = 1.6, mill = 1.7, depot = 1.3, heap = 0.8}


static var _meshes := {}

## Near mesh, far mesh and the material for each, of a single-piece model, shared by everything that uses it.
## tint > 0 gives colour variants.
static func mesh_of(name: String, tint := 0) -> Array:
	var key := "%s%d" % [name, tint]
	if not _meshes.has(key):
		var root := scene(name)
		var near: Mesh = root.find_child("body", true, false).mesh
		var far: Mesh = root.find_child("far", true, false).mesh
		var paint: Array[BaseMaterial3D] = []
		for m: Mesh in [near, far]:
			var p: BaseMaterial3D = m.surface_get_material(0)
			if tint > 0:
				p = p.duplicate()
				p.albedo_color *= TINTS[tint % TINTS.size()]
			paint.append(p)
		_meshes[key] = [near, far, paint[0], paint[1]]
		root.free()
	return _meshes[key]


const TINTS: Array[Color] = [Color.WHITE, Color(0.98, 0.88, 0.70), Color(0.72, 0.80, 0.84), Color(0.84, 0.66, 0.58), Color(0.74, 0.80, 0.68)]

static func piece(name: String, tint := 0, reach := 0.0, material: Material = null) -> Node3D:
	var found := mesh_of(name, tint)
	var root := Node3D.new()
	for far in [false, true]:
		var n := MeshInstance3D.new()
		n.mesh = found[1 if far else 0]
		n.material_override = material if material else found[3 if far else 2]
		_range(n, name, far)
		if far:
			n.visibility_range_end = reach
		root.add_child(n)
	return root


static func _parts(root: Node3D, prefix: String) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for n in root.find_children(prefix + "*", "MeshInstance3D", true, false):
		n.set_meta("side", signf(n.position.x))
		out.append(n)
	return out


## The engines on sale. climb: how much hills slow it (lower is better). upkeep: dollars a day.
## The rest places moving parts on the model, in metres: driver and small wheel radius, crank throw,
## rod: the driver that the main rod turns, its length, distance of the two rods from the middle, and
## the height of the cylinder.
const ENGINES := {
	american = {title = "American 4-4-0", year = 1872, cost = 17000.0, speed = 42.0, climb = 26.0, cars = 5, upkeep = 9.0,
		about = "Quick and cheap, weak on hills", model = "american", tender = "tender_maroon", length = 9.6, whistle = ["whistle", 1.12], chuff = 1.1,
		driver_r = 0.89, small_r = 0.39, crank = 0.30, rod = [0, 1.92, 0.99, 1.09, 1.09], stack = Vector3(0, 4.95, -2.5)},
	mogul = {title = "Mogul 2-6-0", year = 1878, cost = 24000.0, speed = 34.0, climb = 16.0, cars = 8, upkeep = 14.0,
		about = "Good all-round freight engine", model = "loco", tender = "tender", length = 10.0, whistle = ["whistle", 1.0], chuff = 1.0,
		driver_r = 0.80, small_r = 0.41, crank = 0.30, rod = [1, 1.95, 1.04, 1.12, 0.87], stack = Vector3(0, 5.4, -2.45)},
	shay = {title = "Shay geared", year = 1881, cost = 21000.0, speed = 18.0, climb = 2.5, cars = 8, upkeep = 11.0,
		about = "Slow, but hills hardly matter", model = "shay", tender = "", length = 10.0, whistle = ["whistle", 1.28], chuff = 1.75,
		driver_r = 0.6, small_r = 0.605, crank = 0.0, rod = [], stack = Vector3(0, 4.85, -3.2)},
	consolidation = {title = "Consolidation 2-8-0", year = 1883, cost = 39000.0, speed = 31.0, climb = 9.0, cars = 14, upkeep = 24.0,
		about = "Hauls the longest trains", model = "consolidation", tender = "tender_black", length = 11.0, whistle = ["whistle_low", 0.9], chuff = 0.85,
		driver_r = 0.72, small_r = 0.47, crank = 0.27, rod = [2, 3.06, 1.01, 1.18, 0.74], stack = Vector3(0, 4.95, -3.2)},
	tenwheeler = {title = "Ten-wheeler 4-6-0", year = 1886, cost = 44000.0, speed = 50.0, climb = 15.0, cars = 9, upkeep = 25.0,
		about = "The fastest engine on the line", model = "tenwheeler", tender = "tender_blue", length = 10.6, whistle = ["whistle_low", 1.08], chuff = 1.1,
		driver_r = 0.84, small_r = 0.44, crank = 0.31, rod = [1, 2.40, 1.09, 1.20, 1.06], stack = Vector3(0, 4.6, -2.97)},
}

## Returns {node, spec, drivers, small, rods, stack}
static func locomotive(kind: String) -> Dictionary:
	var spec: Dictionary = ENGINES[kind]
	var root := Node3D.new()
	root.add_child(scene(spec.model))
	var out := {node = root, spec = spec, drivers = _parts(root, "driver"), small = _parts(root, "small"), rods = [] as Array[Dictionary], stack = spec.stack}
	if spec.rod.is_empty():
		return out
	var hub: float = spec.driver_r * 0.16
	for s in [-1.0, 1.0]:
		var wheels: Array[Node3D] = out.drivers.filter(func(w): return w.get_meta("side") == s)
		wheels.sort_custom(func(a, b): return a.position.z < b.position.z)
		var main_wheel := wheels[spec.rod[0]]
		var parts := Builder.new()
		var from := wheels[0].position - main_wheel.position
		var to := wheels[-1].position - main_wheel.position
		var bar := to - from
		parts.box("steel", Vector3(0.05, 0.12, bar.length()), (from + to) / 2 * Vector3(0, 1, 1), Basis(Vector3.RIGHT, -atan2(bar.y, bar.z)))
		for w in wheels:
			var at := (w.position - main_wheel.position) * Vector3(0, 1, 1)
			parts.cyl("steel", 0.13, 0.13, 0.09, at, "x", 16).cyl("brass", 0.06, 0.06, 0.13, at, "x", 12)
			# A cap where the frozen rods were cut from the wheel, and a crank pin.
			var cap := Builder.new()
			var out_x: float = s * (spec.rod[2] - 0.045) - w.position.x
			cap.cyl("rust", hub, hub, 0.06, Vector3(out_x, 0, 0), "x", 16)
			var cap_node := cap.node()
			_range(cap_node, spec.model, false)
			w.add_child(cap_node)
		var length: float = spec.rod[1]
		var main_rod := Builder.new()
		main_rod.box("steel", Vector3(0.05, 0.12, length), Vector3(0, 0, -length / 2))
		main_rod.cyl("steel", 0.14, 0.14, 0.08, Vector3.ZERO, "x", 16).cyl("steel", 0.10, 0.10, 0.08, Vector3(0, 0, -length), "x", 16)
		var head := Builder.new()
		head.box("steel", Vector3(0.14, 0.26, 0.30), Vector3.ZERO).cyl("steel", 0.04, 0.04, 1.3, Vector3(0, 0, -0.65), "z", 10)
		var guides := Builder.new()
		for y in [-0.17, 0.17]:
			guides.box("steel", Vector3(0.09, 0.05, 1.25), Vector3(s * (spec.rod[3] + 0.06), spec.rod[4] + y, main_wheel.position.z - length - 0.12))
		var set_ := {side = s, axle = main_wheel.position, coupling = parts.node(), main = main_rod.node(), head = head.node()}
		for n: MeshInstance3D in [set_.coupling, set_.main, set_.head, guides.node()]:
			root.add_child(n)
			_range(n, spec.model, false)
		out.rods.append(set_)
	return out


## Move wheels and rods to match the distance travelled.
static func turn_wheels(loco: Dictionary, travelled: float) -> void:
	var spec: Dictionary = loco.spec
	var a: float = -travelled / spec.driver_r
	for w: Node3D in loco.drivers:
		w.rotation.x = a + (PI / 2 if w.get_meta("side") > 0 else 0.0)
	for w: Node3D in loco.small:
		w.rotation.x = -travelled / spec.small_r
	for r: Dictionary in loco.rods:
		var q := a + (PI / 2 if r.side > 0 else 0.0)
		var length: float = spec.rod[1]
		var height: float = spec.rod[4]
		var pin := Vector3(0, r.axle.y - cos(q) * spec.crank, r.axle.z - sin(q) * spec.crank)
		r.coupling.position = pin + Vector3(r.side * spec.rod[2], 0, 0)
		var drop := pin.y - height
		r.main.position = pin + Vector3(r.side * spec.rod[3], 0, 0)
		r.main.rotation.x = -asin(drop / length)
		r.head.position = Vector3(r.side * (spec.rod[3] + 0.06), height, pin.z - sqrt(length * length - drop * drop))


static func tender(name: String) -> Dictionary:
	var root := Node3D.new()
	root.add_child(scene(name))
	return {node = root, wheels = _parts(root, "small")}


## Returns {node, wheels}
static func car(kind: int) -> Dictionary:
	var root := Node3D.new()
	root.add_child(scene("gondola"))
	if kind == Economy.STEEL:
		var cargo := Builder.new()
		for y in 3:
			for x in 6 - y:
				cargo.box("steel", Vector3(0.3, 0.26, 7.6), Vector3((x - (5 - y) * 0.5) * 0.38, 1.62 + y * 0.29, 0))
		root.add_child(cargo.node())
	else:
		for z in [-2.05, 2.05]:
			var h := piece("heap", 0, 0.0, _ore_material() if kind == Economy.ORE else null)
			h.position = Vector3(0, 1.62, z - 0.1)
			h.scale = Vector3(1.0, 1.0, 1.0)
			root.add_child(h)
	return {node = root, wheels = _parts(root, "small")}


static var _ore: BaseMaterial3D

static func _ore_material() -> BaseMaterial3D:
	if _ore == null:
		_ore = mesh_of("heap")[2].duplicate()
		_ore.albedo_color = Color(1.25, 0.66, 0.47)
	return _ore


static func conifer() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# Whorls of drooping boughs, each a thin triangle pair, shaded darker toward the trunk.
	var levels := 5 if light else 9
	for l in levels:
		var f := float(l) / (levels - 1)
		var y := lerpf(1.6, 9.6, f)
		var r := lerpf(2.3, 0.35, pow(f, 0.85))
		var boughs := 5 if light else (8 if l < 6 else 5)
		for i in boughs:
			var a := TAU * (i + rng.randf() * 0.5) / boughs + l * 0.7
			var dir := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-dir.z, 0, dir.x) * r * (0.75 if light else 0.46)
			var rr := r * rng.randf_range(0.8, 1.15)
			var top := Vector3(0, y + 1.1, 0)
			var tip := dir * rr + Vector3(0, y - rr * 0.35, 0)
			var mid := dir * rr * 0.55 + Vector3(0, y + 0.25, 0)
			var inner := Color(0.030, 0.050, 0.022)
			var outer := Color(0.115, 0.175, 0.070)
			for tri in [[top, mid + side, mid], [top, mid, mid - side], [mid, mid + side * 1.05 - Vector3(0, 0.25, 0), tip], [mid, tip, mid - side * 1.05 - Vector3(0, 0.25, 0)]]:
				for v: Vector3 in tri:
					st.set_color(inner.lerp(outer, clampf(Vector2(v.x, v.z).length() / r, 0, 1)).linear_to_srgb())
					st.set_normal((Vector3(v.x, 0.9, v.z)).normalized())
					st.add_vertex(v)
	for i in 5:
		var a0 := TAU * i / 5
		var a1 := TAU * (i + 1) / 5
		for v: Vector3 in [Vector3(cos(a0), 0, sin(a0)) * 0.25, Vector3(0, 8, 0), Vector3(cos(a1), 0, sin(a1)) * 0.25]:
			st.set_color(Color(0.05, 0.035, 0.025).linear_to_srgb())
			st.set_normal(Vector3(v.x, 0.1, v.z).normalized())
			st.add_vertex(v)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	m.metallic_specular = 0.1
	st.set_material(m)
	return st.commit()


static func station() -> Node3D:
	var root := Node3D.new()
	var depot := piece("depot")
	depot.position = Vector3(10.2, -0.6, 0)
	depot.rotation.y = -PI / 2
	root.add_child(depot)
	var b := Builder.new()
	b.cyl("wood", 2.1, 2.1, 3.4, Vector3(-7, 7.2, 12)).cyl("roof", 2.4, 0.1, 1.3, Vector3(-7, 9.5, 12))
	for i in 4:
		b.box("wood", Vector3(0.3, 5.6, 0.3), Vector3(-7 + (1.2 if i % 2 else -1.2), 2.8, 12 + (1.2 if i < 2 else -1.2)))
	root.add_child(b.node())
	return root


## Returns {node, stacks: positions of chimneys that smoke}
static func industry(kind: String) -> Dictionary:
	var root := Node3D.new()
	var stacks: Array[Vector3] = []
	if kind == "steel_mill":
		var works := piece("mill")
		works.position.y = -0.4
		root.add_child(works)
		stacks = [Vector3(36, 61, -28.8), Vector3(1.7, 56, 30.5), Vector3(-30.3, 47.7, 16.5), Vector3(10.6, 40.4, 16.3)]
		for i in 3:
			_stockpile(root, Economy.COAL, 3.2, Vector3(-55, 0, 6 + i * 13))
			_stockpile(root, Economy.ORE, 3.2, Vector3(-55, 0, -8 - i * 13))
	else:
		var works := piece("mine")
		works.position.y = -0.2
		root.add_child(works)
		stacks = [Vector3(2.9, 22.4, -5.8)]
		for at: Vector3 in [Vector3(-3, 0, 21), Vector3(7, 0, 24), Vector3(-12, 0, 25)]:
			_stockpile(root, Economy.COAL if kind == "coal_mine" else Economy.ORE, 2.6, at)
	return {node = root, stacks = stacks}


static func _stockpile(root: Node3D, kind: int, size: float, at: Vector3) -> void:
	var h := piece("heap", 0, 0.0, _ore_material() if kind == Economy.ORE else null)
	h.position = at - Vector3(0, 0.3, 0)
	h.scale = Vector3(size * 1.3, size * 1.5, size)
	h.rotation.y = at.x * 1.7 + at.z
	root.add_child(h)


static func smoke(amount: int, size: float, life: float, dark := 0.25) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount / 2 if light else amount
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
	s.proximity_fade_enabled = not light   # the browser's renderer hides the smoke altogether with it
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
