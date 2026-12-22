class_name Surveyor
extends AStarGrid2D
## Finds a buildable route between two points, trading distance against climb.

const G := 20.0                          ## survey grid spacing
const COUNT := int(Terrain.SIZE / G) + 1
const STEP := 4.0                        ## spacing of finished track points
const MAX_GRADE := 0.104                 ## in game units; 4% before vertical exaggeration
const COST_PER_UNIT := 55.0

var terrain: Terrain
var _h := PackedFloat32Array()


func setup(t: Terrain) -> void:
	terrain = t
	region = Rect2i(0, 0, COUNT, COUNT)
	diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ALWAYS
	update()
	resample()


func resample() -> void:
	_h.resize(COUNT * COUNT)
	for z in COUNT:
		for x in COUNT:
			_h[z * COUNT + x] = terrain.height_at(x * G - Terrain.HALF, z * G - Terrain.HALF)


func _estimate_cost(a: Vector2i, b: Vector2i) -> float:
	return Vector2(a - b).length()


func _compute_cost(a: Vector2i, b: Vector2i) -> float:
	var d := 1.0 if a.x == b.x or a.y == b.y else 1.41421
	var g := absf(_h[a.y * COUNT + a.x] - _h[b.y * COUNT + b.x]) / (d * G)
	var c := 1.0 + g * g * 500.0
	if g > 0.09:
		c += (g - 0.09) * 90.0
	return d * c


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(roundi((p.x + Terrain.HALF) / G), 1, COUNT - 2), clampi(roundi((p.z + Terrain.HALF) / G), 1, COUNT - 2))


## Returns {ok, reason, points, length, grade, cost}
func survey(a: Vector3, b: Vector3) -> Dictionary:
	if Vector2(a.x - b.x, a.z - b.z).length() < 40.0:
		return {ok = false, reason = "Too short"}
	var raw := PackedVector2Array([Vector2(a.x, a.z)])
	var cells := get_id_path(_cell(a), _cell(b))
	for i in range(1, cells.size() - 1):
		raw.append(Vector2(cells[i]) * G - Vector2(Terrain.HALF, Terrain.HALF))
	raw.append(Vector2(b.x, b.z))
	var line := _resample(raw, 10.0)
	for pass_i in 60:   # relax the grid steps into railway curves
		var src := line.duplicate()
		for i in range(1, line.size() - 1):
			line[i] = (src[i - 1] + src[i] * 2.0 + src[i + 1]) * 0.25
	line = _resample(line, STEP)
	var n := line.size()
	var step := (line[1] - line[0]).length()
	var ground := PackedFloat32Array()
	for p in line:
		ground.append(terrain.height_at(p.x, p.y))
	ground[0] = a.y
	ground[n - 1] = b.y
	var h := ground.duplicate()
	for pass_i in 120:
		var src := h.duplicate()
		for i in range(1, n - 1):
			h[i] = (src[i - 1] + src[i] * 2.0 + src[i + 1]) * 0.25
	var rise := MAX_GRADE * step
	for i in range(1, n):
		h[i] = clampf(h[i], h[i - 1] - rise, h[i - 1] + rise)
	h[n - 1] = b.y
	for i in range(n - 2, 0, -1):
		h[i] = clampf(h[i], h[i + 1] - rise, h[i + 1] + rise)
	var out := PackedVector3Array()
	var steepest := 0.0
	var earth := 0.0
	for i in n:
		out.append(Vector3(line[i].x, h[i], line[i].y))
		if i > 0:
			steepest = maxf(steepest, absf(h[i] - h[i - 1]) / step)
		var cut := absf(h[i] - ground[i])
		earth += (cut * 6.0 + cut * cut * 1.5) * step
	var length := (n - 1) * step
	var result := {
		ok = true, reason = "", points = out, length = length,
		grade = steepest / Terrain.EXAGGERATION * 100.0,
		cost = length * COST_PER_UNIT + earth,
	}
	if steepest > MAX_GRADE * 1.05:
		result.ok = false
		result.reason = "Too steep"
	return result


## Evenly spaced points; the spacing is stretched slightly so that the end is exact.
static func _resample(line: PackedVector2Array, spacing: float) -> PackedVector2Array:
	var total := 0.0
	for i in range(1, line.size()):
		total += line[i].distance_to(line[i - 1])
	var n := maxi(2, roundi(total / spacing))
	var step := total / n
	var out := PackedVector2Array([line[0]])
	var acc := 0.0
	var target := step
	for i in range(1, line.size()):
		var seg := line[i].distance_to(line[i - 1])
		while target <= acc + seg and out.size() < n and seg > 0.0:
			out.append(line[i - 1].lerp(line[i], (target - acc) / seg))
			target += step
		acc += seg
	out.append(line[line.size() - 1])
	return out
