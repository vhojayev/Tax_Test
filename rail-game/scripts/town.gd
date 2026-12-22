class_name Town
extends Node3D
## Streets and buildings for one city, sized by population.

## name: [width along the street, depth, colour variants]
const SHOPS := {bldg = [12.4, 13.5, 1], hotel = [12.2, 16.5, 1], shop = [10.6, 17.0, 5]}
const HOUSES := {house1 = [11.4, 11.0, 5], house2 = [8.4, 9.0, 5]}
const BLOCK_X := 64.0
const BLOCK_Z := 47.0
const STREET := 6.0          ## half width
var _buildings: Array[Node3D] = []
var demolished: Array[Vector3] = []


func build(terrain: Terrain, center: Vector3, pop: float, seed_: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var radius := 56.0 + sqrt(pop) * 0.78
	terrain.soften(center, radius)
	center = terrain.on_ground(center.x, center.z)
	var turn := rng.randf_range(-0.25, 0.25)
	var n := int(radius / BLOCK_Z) + 1
	for bz in range(-n, n + 1):
		for bx in range(-n, n + 1):
			for row in [-1.0, 1.0]:
				var x := -BLOCK_X * 0.5 + STREET
				while x < BLOCK_X * 0.5 - STREET - 7.0:
					var d := Vector2(bx * BLOCK_X + x, bz * BLOCK_Z).length() / radius
					var central := rng.randf() > d * 1.75
					var kind := _pick(rng, central)
					var size: Array = SHOPS[kind] if central else HOUSES[kind]
					var gap := rng.randf_range(0.1, 0.8) if central else rng.randf_range(1.2, 4.0)
					if x + size[0] > BLOCK_X * 0.5 - STREET + 1.5:
						break
					# Fronts line up along the street, whatever the depth.
					var setback := 0.0 if central else rng.randf_range(1.5, 4.0)
					var local := Vector2(bx * BLOCK_X + x + size[0] * 0.5, bz * BLOCK_Z + row * (BLOCK_Z * 0.5 - STREET - setback - size[1] * 0.5))
					x += size[0] + gap
					if local.length() > radius or rng.randf() < d * d * 0.35:
						continue
					local = local.rotated(turn)
					_place(terrain, kind, rng.randi() % int(size[2]), Vector2(center.x, center.z) + local, -turn + (0.0 if row > 0 else PI))
	_paint_streets(terrain, center, radius, turn)


func _pick(rng: RandomNumberGenerator, central: bool) -> String:
	var r := rng.randf()
	if central:
		return "bldg" if r < 0.5 else ("shop" if r < 0.82 else "hotel")
	return "house1" if r < 0.5 else "house2"


func _place(terrain: Terrain, kind: String, tint: int, at: Vector2, yaw: float) -> void:
	if maxf(absf(at.x), absf(at.y)) > Terrain.HALF - 12.0:
		return
	if terrain.locked[roundi((at.y + Terrain.HALF) / Terrain.CELL) * Terrain.N + roundi((at.x + Terrain.HALF) / Terrain.CELL)]:
		return
	# Mountain towns: stand on the lowest corner, and leave slopes too steep to build on empty.
	var low := INF
	var high := -INF
	for corner: Vector2 in [Vector2(-5, -5), Vector2(5, -5), Vector2(-5, 5), Vector2(5, 5)]:
		var h := terrain.height_at(at.x + corner.x, at.y + corner.y)
		low = minf(low, h)
		high = maxf(high, h)
	if high - low > 3.6:
		return
	var b := Models.piece(kind, tint, 4500.0)
	b.position = Vector3(at.x, low - 0.35, at.y)
	b.rotation.y = yaw
	add_child(b)
	_buildings.append(b)


func _paint_streets(terrain: Terrain, center: Vector3, radius: float, turn: float) -> void:
	terrain._each_vertex(center.x, center.z, radius * 1.05, func(i: int, d: float) -> void:
		var p := Vector2((i % Terrain.N) * Terrain.CELL - Terrain.HALF - center.x, (i / Terrain.N) * Terrain.CELL - Terrain.HALF - center.z).rotated(-turn)
		var sx := absf(fposmod(p.x, BLOCK_X) - BLOCK_X * 0.5)
		var sz := absf(fposmod(p.y, BLOCK_Z) - BLOCK_Z * 0.5)
		var street := sx < STREET or sz < STREET
		var fade := 1.0 - smoothstep(0.7, 1.05, d / radius)
		terrain.paint[i] = maxi(terrain.paint[i], int((240 if street else 110) * fade)))


## Demolish whatever stands within `radius` of these points.
func clear(points: PackedVector3Array, radius: float) -> void:
	for i in range(_buildings.size() - 1, -1, -1):
		var at := _buildings[i].position
		for p in points:
			if Vector2(p.x - at.x, p.z - at.z).length_squared() < radius * radius:
				demolished.append(at)
				_buildings[i].queue_free()
				_buildings.remove_at(i)
				break
