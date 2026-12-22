class_name Train
extends Node3D
## A train shuttling along its stops, buying cargo low and selling it high.

signal delivered(amount: float, at: Vector3, text: String)
signal arrived
signal left

const STOP_DAYS := 4.0
const STEP := 4.0
const RATE := 0.7            ## share of the price difference the railway keeps

var title := ""
var engine := "mogul"
var spec: Dictionary                ## the entry in Models.ENGINES
var stops: Array[int] = []
var network: RailNetwork
var economy: Economy
var next_stop := 1
var wait := 0.0
var speed := 0.0
var s := 0.0                 ## head position along the current leg
var path := PackedVector3Array()
var path_len := 0.0
var step_len := STEP
var cars: Array[Dictionary] = []   ## {cargo, bought, view}
var earned := 0.0
var spent := 0.0
var trips := 0
var stuck := false
var _loco: Dictionary
var _tender: Dictionary
var _smoke: GPUParticles3D
var _phase := 0.0


func setup(name_: String, net: RailNetwork, eco: Economy, stops_: Array[int], engine_ := "mogul") -> void:
	title = name_
	network = net
	economy = eco
	stops = stops_
	set_engine(engine_)
	_load(stops[0], stops[1])
	start_leg()


func set_engine(kind: String) -> void:
	engine = kind
	spec = Models.ENGINES[kind]
	if _loco:
		_loco.node.queue_free()
		if _tender:
			_tender.node.queue_free()
	_loco = Models.locomotive(kind)
	add_child(_loco.node)
	_tender = {}
	if spec.tender != "":
		_tender = Models.tender(spec.tender)
		add_child(_tender.node)
	_smoke = Models.smoke(70, 6.0, 4.0)
	_smoke.position = _loco.stack
	_loco.node.add_child(_smoke)


func start_leg() -> void:
	var from := stops[posmod(next_stop - 1, stops.size())]
	var pts := network.route(from, stops[next_stop])
	stuck = pts.is_empty()
	if stuck:
		return
	# Even spacing makes position lookups a simple index.
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
	var n := maxi(2, roundi(total / STEP))
	step_len = total / n
	path = PackedVector3Array([pts[0]])
	var acc := 0.0
	var target := step_len
	for i in range(1, pts.size()):
		var seg := pts[i].distance_to(pts[i - 1])
		while target <= acc + seg and path.size() < n and seg > 0.0:
			path.append(pts[i - 1].lerp(pts[i], (target - acc) / seg))
			target += step_len
		acc += seg
	path.append(pts[pts.size() - 1])
	path_len = total
	s = 0.0
	speed = 0.0


func point(d: float) -> Vector3:
	var f := clampf(d / step_len, 0.0, path.size() - 1.001)
	var i := int(f)
	return path[i].lerp(path[i + 1], f - i)


func advance(days: float) -> void:
	spent += spec.upkeep * days
	if stuck:
		start_leg()
		return
	if wait > 0.0:
		wait -= days
		if wait <= 0.0:
			left.emit()
	else:
		var climb := (point(s + 12).y - point(s - 30).y) / 42.0
		var weight := 0.35 + 0.65 * cars.size() / 8.0   # a long train feels the hill more
		var limit: float = spec.speed / (1.0 + maxf(0.0, climb) * spec.climb * weight)
		limit = minf(limit, 5.0 + (path_len - s) * 0.5)   # brake for the station
		speed = move_toward(speed, limit, (9.0 if speed < limit else 40.0) * days)
		s += speed * days
		_phase += speed * days
		if s >= path_len - 0.5:
			s = path_len
			_arrive()
	_smoke.amount_ratio = 1.0 if wait <= 0.0 else 0.2


func _arrive() -> void:
	arrived.emit()
	var here := stops[next_stop]
	var node: Dictionary = network.nodes[here]
	var income := 0.0
	var sold := {}
	for car in cars:
		var paid := economy.deliver(car.cargo, node.cells, 1.0)
		income += maxf(0.0, paid - car.bought) * RATE
		sold[car.cargo] = sold.get(car.cargo, 0) + 1
	if not sold.is_empty():
		trips += 1
		earned += income
		var what := []
		for c in sold:
			what.append("%d %s" % [sold[c], Economy.CARGO_NAMES[c].to_lower()])
		delivered.emit(income, node.pos, ", ".join(what))
	next_stop = (next_stop + 1) % stops.size()
	_load(here, stops[next_stop])
	start_leg()
	wait = STOP_DAYS


## Fill each car with whatever gains most value between here and the next stop.
func _load(here: int, there: int) -> void:
	for car in cars:
		car.view.node.queue_free()
	cars.clear()
	var from: PackedInt32Array = network.nodes[here].cells
	var to: PackedInt32Array = network.nodes[there].cells
	var planned := [0, 0, 0]
	for i in int(spec.cars):
		var best := -1
		var best_gain := 150.0
		for c in Economy.CARGO_COUNT:
			if economy.available(c, from) < 1.0:
				continue
			var gain := economy.sell_price(c, to) * pow(0.985, planned[c]) - economy.buy_price(c, from)
			if gain > best_gain:
				best_gain = gain
				best = c
		if best < 0:
			break
		var bought := economy.buy_price(best, from)
		economy.take(best, from, 1.0)
		planned[best] += 1
		_add_car(best, bought)


func _add_car(cargo: int, bought: float) -> void:
	var view := Models.car(cargo)
	add_child(view.node)
	cars.append({cargo = cargo, bought = bought, view = view})


const SAVED: Array[String] = ["title", "engine", "stops", "next_stop", "wait", "speed", "s", "path", "path_len", "step_len",
	"earned", "spent", "trips", "stuck", "_phase"]

func to_save() -> Dictionary:
	var d := {cars = cars.map(func(c): return [c.cargo, c.bought])}
	for k in SAVED:
		d[k] = get(k)
	return d


## Put a train back exactly where it was, instead of setup().
func restore(d: Dictionary, net: RailNetwork, eco: Economy) -> void:
	network = net
	economy = eco
	for k in SAVED:
		set(k, d[k])
	set_engine(engine if Models.ENGINES.has(engine) else "mogul")
	for c in d.cars:
		_add_car(c[0], c[1])


func _place(node: Node3D, center: float, half: float) -> void:
	node.visible = center - half > -4.0
	if not node.visible:
		return
	var a := point(center + half)
	var b := point(center - half)
	if a.distance_to(b) < 0.5:
		return
	node.global_transform = Transform3D(Basis.looking_at(a - b), (a + b) * 0.5 + Vector3(0, 0.12, 0))


func _process(_dt: float) -> void:
	if stuck or path.is_empty():
		return
	var half: float = spec.length / 2
	var at := s - half - 0.2
	_place(_loco.node, at, 3.0)
	_loco.node.visible = true
	if s < 10.0:   # nose out of the station
		_place(_loco.node, 3.0 + s * 0.3, 3.0)
	if _tender:
		at -= half + 3.7
		_place(_tender.node, at, 1.6)
		half = 3.45
	for car in cars:
		at -= half + 4.75
		_place(car.view.node, at, 2.8)
		half = 4.55
	var eye := get_viewport().get_camera_3d()
	var length := s - at + 10.0
	if eye == null or eye.global_position.distance_to(head()) > length + 200.0:
		return   # too far away to see wheels turn
	Models.turn_wheels(_loco, _phase)
	if _tender:
		for w: Node3D in _tender.wheels:
			w.rotation.x = -_phase / 0.54
	for car in cars:
		for w: Node3D in car.view.wheels:
			w.rotation.x = -_phase / 0.51


func status() -> String:
	if stuck:
		return "No route"
	if wait > 0.0:
		return "Loading"
	if cars.is_empty():
		return "Running empty"
	return "%d cars" % cars.size()


func middle() -> Vector3:
	return cars[cars.size() / 2].view.node.global_position if cars.size() else head()


func head() -> Vector3:
	return _loco.node.global_position
