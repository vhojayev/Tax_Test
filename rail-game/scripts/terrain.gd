class_name Terrain
extends Node3D
## Real elevation drawn as chunks. Track laying reshapes it.

const N := 1025
const SIZE := 4800.0
const HALF := SIZE * 0.5
const CELL := SIZE / (N - 1)
const EXAGGERATION := 2.6
const SEA := 1300.0                      ## metres that sit at y = 0
const Y_SCALE := EXAGGERATION / 50.0     ## 1 unit is 50 m of map
const CHUNKS := 16
const FOREST_N := 512
const TREES := 95000

var heights := PackedFloat32Array()
var paint := PackedByteArray()
var locked := PackedByteArray()          ## ground already shaped for track or a town
var forest := PackedByteArray()
var _untouched := {}                     ## the ground before the player built anything
var material := ShaderMaterial.new()
var _height_tex: ImageTexture
var _paint_tex: ImageTexture
var _tree_chunks: Array[MultiMeshInstance3D] = []


func _init() -> void:
	heights = FileAccess.get_file_as_bytes("res://data/height.bin").to_float32_array()
	forest = FileAccess.get_file_as_bytes("res://data/forest.bin")
	for i in heights.size():
		heights[i] = (heights[i] - SEA) * Y_SCALE
	paint.resize(N * N)
	locked.resize(N * N)


func _ready() -> void:
	_height_tex = ImageTexture.create_from_image(_height_image())
	_paint_tex = ImageTexture.create_from_image(_paint_image())
	material.shader = load("res://shaders/terrain.gdshader")
	var params := {
		height_map = _height_tex, paint_map = _paint_tex,
		satellite = load("res://data/satellite.jpg"),
		grass_tex = load("res://textures/aerial_grass_rock_diff.jpg"),
		grass_nrm = load("res://textures/aerial_grass_rock_nor_gl.jpg"),
		rock_tex = load("res://textures/rock_face_diff.jpg"),
		rock_nrm = load("res://textures/rock_face_nor_gl.jpg"),
		snow_nrm = load("res://textures/snow_02_nor_gl.jpg"),
		gravel_tex = load("res://textures/gravel_floor_diff.jpg"),
		map_size = SIZE, map_n = float(N),
		snow_line = (3600.0 - SEA) * Y_SCALE,
	}
	for k in params:
		material.set_shader_parameter(k, params[k])
	# [detail, from, to]
	var lods := [[_chunk_mesh(64), 0.0, 1500.0], [_chunk_mesh(16), 1500.0, 0.0]]
	if Models.light:
		lods = [[_chunk_mesh(64), 0.0, 420.0], [_chunk_mesh(32), 420.0, 1000.0], [_chunk_mesh(16), 1000.0, 0.0]]
	var step := SIZE / CHUNKS
	for z in CHUNKS:
		for x in CHUNKS:
			var at := Vector3((x + 0.5) * step - HALF, 0, (z + 0.5) * step - HALF)
			for lod in lods:
				var m := MeshInstance3D.new()
				m.mesh = lod[0]
				m.material_override = material
				m.position = at
				m.custom_aabb = AABB(Vector3(-step / 2, -20, -step / 2), Vector3(step, 220, step))
				m.visibility_range_begin = lod[1]
				m.visibility_range_end = lod[2]
				if Models.light:
					m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(m)


func _height_image() -> Image:
	return Image.create_from_data(N, N, false, Image.FORMAT_RF, heights.to_byte_array())


func _paint_image() -> Image:
	return Image.create_from_data(N, N, false, Image.FORMAT_R8, paint)


func remember() -> void:
	_untouched = {heights = heights.duplicate(), paint = paint.duplicate(), locked = locked.duplicate()}


## Only the ground the player has changed.
func to_save() -> Dictionary:
	var out := {at = PackedInt32Array(), heights = PackedFloat32Array(), paint = PackedByteArray(), locked = PackedByteArray()}
	for row in N:
		var a := row * N
		var b := a + N
		if heights.slice(a, b) == _untouched.heights.slice(a, b) and paint.slice(a, b) == _untouched.paint.slice(a, b) and locked.slice(a, b) == _untouched.locked.slice(a, b):
			continue
		_changed_in(a, b, out)
	return out


func _changed_in(from: int, to: int, out: Dictionary) -> void:
	for i in range(from, to):
		if heights[i] != _untouched.heights[i] or paint[i] != _untouched.paint[i] or locked[i] != _untouched.locked[i]:
			out.at.append(i)
			out.heights.append(heights[i])
			out.paint.append(paint[i])
			out.locked.append(locked[i])


func restore(d: Dictionary) -> void:
	for k in d.at.size():
		var i: int = d.at[k]
		heights[i] = d.heights[k]
		paint[i] = d.paint[k]
		locked[i] = d.locked[k]


func refresh() -> void:
	_height_tex.update(_height_image())
	_paint_tex.update(_paint_image())


func _chunk_mesh(q: int) -> ArrayMesh:
	var step := SIZE / CHUNKS
	var verts := PackedVector3Array()
	var uv2 := PackedVector2Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var w := q + 3   # one extra ring on each side folds down into a skirt
	for z in w:
		for x in w:
			var gx := clampi(x - 1, 0, q)
			var gz := clampi(z - 1, 0, q)
			var skirt := x == 0 or z == 0 or x == w - 1 or z == w - 1
			verts.append(Vector3((float(gx) / q - 0.5) * step, 0, (float(gz) / q - 0.5) * step))
			uv2.append(Vector2(1.0 if skirt else 0.0, 0))
			normals.append(Vector3.UP)
	for z in w - 1:
		for x in w - 1:
			var a := z * w + x
			idx.append_array([a, a + 1, a + w, a + 1, a + w + 1, a + w])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func height_at(x: float, z: float) -> float:
	var fx := clampf((x + HALF) / CELL, 0, N - 1.001)
	var fz := clampf((z + HALF) / CELL, 0, N - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	fx -= ix
	fz -= iz
	var i := iz * N + ix
	return lerpf(lerpf(heights[i], heights[i + 1], fx), lerpf(heights[i + N], heights[i + N + 1], fx), fz)


func on_ground(x: float, z: float) -> Vector3:
	return Vector3(x, height_at(x, z), z)


static func inside(x: float, z: float) -> bool:
	return absf(x) < HALF - 40 and absf(z) < HALF - 40


## Where a camera ray meets the ground, or null.
func raycast(from: Vector3, dir: Vector3) -> Variant:
	var t := 0.0
	for i in 400:
		var p := from + dir * t
		var gap := p.y - height_at(p.x, p.z)
		if gap < 0.15:
			return on_ground(p.x, p.z) if inside(p.x, p.z) else null
		t += maxf(gap * 0.45, 0.15)
		if t > 12000.0:
			break
	return null


## Flatten a pad for a station, town block or factory.
func flatten(center: Vector3, radius: float, blend: float, bare := 0.0) -> void:
	_each_vertex(center.x, center.z, radius + blend, func(i: int, d: float) -> void:
		var w := 1.0 - smoothstep(radius, radius + blend, d)
		if locked[i] == 0:
			heights[i] = lerpf(heights[i], center.y, w)
		paint[i] = maxi(paint[i], int(255 * bare * w))
		if d < radius:
			locked[i] = 1)


## Wear steep ground down to slopes a town can stand on, keeping its overall shape.
func soften(center: Vector3, radius: float) -> void:
	var inside := {}
	_each_vertex(center.x, center.z, radius * 1.25, func(i: int, d: float) -> void:
		var x := i % N
		if locked[i] == 0 and x > 0 and x < N - 1 and i >= N and i < N * (N - 1):
			inside[i] = 1.0 - smoothstep(radius * 0.8, radius * 1.25, d))
	for pass_i in 40:
		for i: int in inside:
			var mean := (heights[i - 1] + heights[i + 1] + heights[i - N] + heights[i + N]) * 0.25
			heights[i] = lerpf(heights[i], mean, inside[i])


func _each_vertex(x: float, z: float, r: float, f: Callable) -> void:
	for iz in range(maxi(0, ceili((z - r + HALF) / CELL)), mini(N - 1, int((z + r + HALF) / CELL)) + 1):
		for ix in range(maxi(0, ceili((x - r + HALF) / CELL)), mini(N - 1, int((x + r + HALF) / CELL)) + 1):
			var d := Vector2(ix * CELL - HALF - x, iz * CELL - HALF - z).length()
			if d <= r:
				f.call(iz * N + ix, d)


## Cut and fill the ground to carry a railway along these points.
func grade_track(points: PackedVector3Array) -> void:
	const FLAT := 5.5
	const REACH := 24.0
	var near := {}
	for p in points:
		_each_vertex(p.x, p.z, REACH, func(i: int, d: float) -> void:
			if not near.has(i) or d < near[i].x:
				near[i] = Vector2(d, p.y))
	for i: int in near:
		if locked[i] == 1:
			continue
		var d: float = near[i].x
		var bed: float = near[i].y - 0.55
		var cut := absf(heights[i] - bed)
		# Deep cuttings get wide sloping sides, shallow ones stay tidy.
		var side := clampf(cut * 1.6, 3.0, REACH - FLAT)
		var w := 1.0 - smoothstep(FLAT, FLAT + side, d)
		heights[i] = lerpf(heights[i], bed, w)
		paint[i] = maxi(paint[i], int(255.0 * w * clampf(0.35 + cut * 0.12, 0.0, 0.9)))
		if d < FLAT:
			locked[i] = 1
	refresh()


# --- Trees -----------------------------------------------------------------

func forest_at(x: float, z: float) -> float:
	var ix := clampi(int((x / SIZE + 0.5) * FOREST_N), 0, FOREST_N - 1)
	var iz := clampi(int((z / SIZE + 0.5) * FOREST_N), 0, FOREST_N - 1)
	return forest[iz * FOREST_N + ix] / 255.0


func plant_trees(mesh: Mesh) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var buckets: Array[PackedVector3Array] = []
	buckets.resize(CHUNKS * CHUNKS)
	var planted := 0
	var wanted := TREES * 2 / 3 if Models.light else TREES
	for tries in TREES * 8:
		if planted >= wanted:
			break
		var x := rng.randf_range(-HALF + 10, HALF - 10)
		var z := rng.randf_range(-HALF + 10, HALF - 10)
		if rng.randf() > forest_at(x, z) or is_occupied(x, z):
			continue
		var c := int((z + HALF) / SIZE * CHUNKS) * CHUNKS + int((x + HALF) / SIZE * CHUNKS)
		buckets[c].append(on_ground(x, z))
		planted += 1
	var step := SIZE / CHUNKS
	for c in buckets.size():
		if buckets[c].is_empty():
			continue
		var origin := Vector3((c % CHUNKS + 0.5) * step - HALF, 0, (c / CHUNKS + 0.5) * step - HALF)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = buckets[c].size()
		for i in buckets[c].size():
			var s := rng.randf_range(0.7, 1.35)
			var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.25), s))
			mm.set_instance_transform(i, Transform3D(b, buckets[c][i] - origin - Vector3(0, 0.3, 0)))
			var k := rng.randf_range(0.7, 1.2)
			mm.set_instance_color(i, Color(k * rng.randf_range(0.85, 1.2), k, k * 0.9))
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.position = origin
		node.visibility_range_end = 950.0 if Models.light else 1500.0
		node.visibility_range_end_margin = 200.0
		add_child(node)
		_tree_chunks.append(node)


func is_occupied(x: float, z: float) -> bool:
	var i := roundi((z + HALF) / CELL) * N + roundi((x + HALF) / CELL)
	return locked[i] == 1 or paint[i] > 70


## Remove trees standing on new works, and settle the rest onto the reshaped ground.
func clear_trees(box: AABB) -> void:
	for node in _tree_chunks:
		var half := SIZE / CHUNKS * 0.5
		if not AABB(node.position - Vector3(half, 500, half), Vector3(half * 2, 1000, half * 2)).intersects(box):
			continue
		for i in node.multimesh.instance_count:
			var t := node.multimesh.get_instance_transform(i)
			var p := t.origin + node.position
			if p.x < box.position.x or p.x > box.end.x or p.z < box.position.z or p.z > box.end.z:
				continue
			if is_occupied(p.x, p.z):
				t = Transform3D(Basis().scaled(Vector3.ONE * 0.0001), t.origin - Vector3(0, 60, 0))
			else:
				t.origin.y = height_at(p.x, p.z) - 0.3
			node.multimesh.set_instance_transform(i, t)
