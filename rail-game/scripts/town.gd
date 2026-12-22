class_name Town
extends Node3D
## Streets and buildings for one city, sized by population.

const BRICK: Array[Color] = [Color(1, 0.92, 0.86), Color(0.85, 0.72, 0.64), Color(1.1, 1.02, 0.9), Color(0.75, 0.66, 0.62)]
const PAINT: Array[Color] = [Color(0.62, 0.60, 0.54), Color(0.50, 0.46, 0.33), Color(0.33, 0.40, 0.42), Color(0.44, 0.24, 0.19), Color(0.55, 0.50, 0.42), Color(0.30, 0.36, 0.28)]
static var _brick_mat: ShaderMaterial
static var _wood_mat: ShaderMaterial
var _groups: Array[MultiMesh] = []


static func _material(clapboard: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/building.gdshader")
	m.set_shader_parameter("wall_tex", load("res://textures/red_brick_03_diff.jpg"))
	m.set_shader_parameter("roof_tex", load("res://textures/roof_slates_02_diff.jpg"))
	m.set_shader_parameter("clapboard", clapboard)
	return m


func build(terrain: Terrain, center: Vector3, pop: float, seed_: int) -> void:
	if _brick_mat == null:
		_brick_mat = _material(0.0)
		_wood_mat = _material(1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var radius := 52.0 + sqrt(pop) * 0.72
	var turn := rng.randf_range(-0.25, 0.25)
	var brick: Array = []
	var wood: Array = []
	const BLOCK_X := 46.0
	const BLOCK_Z := 33.0
	var n := int(radius / BLOCK_Z) + 1
	for bz in range(-n, n + 1):
		for bx in range(-n, n + 1):
			for row in 2:
				var x := -BLOCK_X * 0.5 + 5.0
				while x < BLOCK_X * 0.5 - 8.0:
					var w := rng.randf_range(7.0, 11.0)
					var local := Vector2(bx * BLOCK_X + x + w * 0.5, bz * BLOCK_Z + (-7.0 if row == 0 else 7.0))
					x += w + 0.4
					var d := local.length() / radius
					if d > 1.0 or rng.randf() < d * d * 0.55:
						continue
					local = local.rotated(turn)
					var at := terrain.on_ground(center.x + local.x, center.z + local.y)
					if terrain.locked[roundi((at.z + Terrain.HALF) / Terrain.CELL) * Terrain.N + roundi((at.x + Terrain.HALF) / Terrain.CELL)]:
						continue
					var depth := rng.randf_range(9.0, 12.0)
					var b := Basis(Vector3.UP, -turn)
					if rng.randf() > d * 1.7:
						var floors := 2 + int(rng.randf() * (3.4 - d * 3.0) * clampf(pop / 18000.0, 0.5, 1.2))
						brick.append([Transform3D(b.scaled_local(Vector3(w, floors * 3.2 + 1.2, depth)), at - Vector3(0, 0.6, 0)), BRICK[rng.randi() % BRICK.size()]])
					else:
						x += rng.randf_range(0.5, 2.2)
						wood.append([Transform3D(b.scaled_local(Vector3(w * 0.8, rng.randf_range(6.5, 9.5), depth * 0.85)), at - Vector3(0, 0.6, 0)), PAINT[rng.randi() % PAINT.size()]])
	_paint_streets(terrain, center, radius, turn, BLOCK_X, BLOCK_Z)
	_add(Models.unit_box(), _brick_mat, brick)
	_add(Models.unit_house(), _wood_mat, wood)


func _paint_streets(terrain: Terrain, center: Vector3, radius: float, turn: float, bx: float, bz: float) -> void:
	terrain._each_vertex(center.x, center.z, radius * 1.05, func(i: int, d: float) -> void:
		var p := Vector2((i % Terrain.N) * Terrain.CELL - Terrain.HALF - center.x, (i / Terrain.N) * Terrain.CELL - Terrain.HALF - center.z).rotated(-turn)
		var sx := absf(fposmod(p.x, bx) - bx * 0.5)
		var sz := absf(fposmod(p.y, bz) - bz * 0.5)
		var street := sx < 5.0 or sz < 5.0
		var fade := 1.0 - smoothstep(0.7, 1.05, d / radius)
		terrain.paint[i] = maxi(terrain.paint[i], int((240 if street else 130) * fade)))


func _add(mesh: Mesh, material: Material, items: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size():
		mm.set_instance_transform(i, items[i][0])
		mm.set_instance_color(i, items[i][1])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	node.visibility_range_end = 4500.0
	add_child(node)
	_groups.append(mm)


## Demolish whatever stands within `radius` of these points.
func clear(points: PackedVector3Array, radius: float) -> void:
	for mm in _groups:
		for i in mm.instance_count:
			var t := mm.get_instance_transform(i)
			for p in points:
				if Vector2(p.x - t.origin.x, p.z - t.origin.z).length_squared() < radius * radius:
					mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * 0.0001), Vector3(0, -100, 0)))
					break
