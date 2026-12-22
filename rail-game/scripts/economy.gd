class_name Economy
extends RefCounted
## The whole economy, with no dependency on graphics.
##
## The map is a grid of cells. Every cell has a stock and a price for each cargo.
## Consumers bid prices up, the bids spread outward minus the cost of hauling by wagon,
## and cargo creeps overland toward better prices on its own. Railways earn the
## difference in price between where a load is picked up and where it is dropped.

enum { COAL, ORE, STEEL }
const CARGO_NAMES: Array[String] = ["Coal", "Iron ore", "Steel"]
const CARGO_COLORS: Array[Color] = [Color(0.30, 0.31, 0.34), Color(0.72, 0.36, 0.20), Color(0.50, 0.66, 0.80)]
const BASE_PRICE: Array[float] = [1800.0, 2200.0, 7000.0]   ## dollars per carload
const WAGON_COST: Array[float] = [190.0, 210.0, 330.0]      ## dollars per carload, per flat cell
const CARGO_COUNT := 3

const N := 48
const CELL := 100.0
const HALF := N * CELL * 0.5
const TICK_DAYS := 3.0
const STOCK_DAYS := 60.0        ## days of supply a consumer likes to hold
const GLUT := 12.0              ## carloads that halve the price where nobody is buying
const WAGON_RATE := 0.015       ## share of a stockpile that moves overland each day

var stock: Array[PackedFloat32Array] = []
var price: Array[PackedFloat32Array] = []
var demand: Array[PackedFloat32Array] = []   ## carloads per day
var roughness := PackedFloat32Array()        ## multiplier on wagon cost
var cities: Array[Dictionary] = []
var industries: Array[Dictionary] = []
var produced := PackedFloat32Array([0, 0, 0])
var consumed := PackedFloat32Array([0, 0, 0])
var _pending := 0.0


func _init() -> void:
	for c in CARGO_COUNT:
		for list in [stock, price, demand]:
			var a := PackedFloat32Array()
			a.resize(N * N)
			list.append(a)
	roughness.resize(N * N)
	roughness.fill(1.0)


static func cell_of(x: float, z: float) -> int:
	var cx := clampi(int((x + HALF) / CELL), 0, N - 1)
	var cz := clampi(int((z + HALF) / CELL), 0, N - 1)
	return cz * N + cx


func add_city(name: String, x: float, z: float, pop: float) -> void:
	var i := cell_of(x, z)
	cities.append({name = name, x = x, z = z, pop = pop, cell = i})
	demand[COAL][i] += pop / 35000.0 * 0.22
	demand[STEEL][i] += pop / 35000.0 * 0.13


## kind: coal_mine, iron_mine or steel_mill
func add_industry(name: String, kind: String, x: float, z: float) -> void:
	var i := cell_of(x, z)
	industries.append({name = name, kind = kind, x = x, z = z, cell = i, rate = 0.0})
	if kind == "steel_mill":
		demand[COAL][i] += 0.35
		demand[ORE][i] += 0.35


## Let prices spread and starting stockpiles build up before the player arrives.
func settle(days := 360.0) -> void:
	for i in int(days / TICK_DAYS):
		tick()


func advance(days: float) -> void:
	_pending += days
	while _pending >= TICK_DAYS:
		_pending -= TICK_DAYS
		tick()


func tick() -> void:
	_run_industries()
	_consume()
	for c in CARGO_COUNT:
		_update_cargo(c)


func _run_industries() -> void:
	for ind in industries:
		var i: int = ind.cell
		match ind.kind:
			"coal_mine", "iron_mine":
				var c := COAL if ind.kind == "coal_mine" else ORE
				# Mines work harder when prices are good and slow down in a glut.
				ind.rate = 0.30 * clampf(price[c][i] / (BASE_PRICE[c] * 0.5), 0.25, 1.25)
				stock[c][i] += ind.rate * TICK_DAYS
				produced[c] += ind.rate * TICK_DAYS
			"steel_mill":
				var made := minf(0.35 * TICK_DAYS, minf(stock[COAL][i], stock[ORE][i]))
				if price[STEEL][i] < 900.0:
					made *= 0.3
				stock[COAL][i] -= made
				stock[ORE][i] -= made
				stock[STEEL][i] += made
				consumed[COAL] += made
				consumed[ORE] += made
				produced[STEEL] += made
				ind.rate = made / TICK_DAYS


func _consume() -> void:
	for city in cities:
		for c in [COAL, STEEL]:
			var rate: float = city.pop / 35000.0 * (0.22 if c == COAL else 0.13)
			var used := minf(stock[c][city.cell], rate * TICK_DAYS)
			stock[c][city.cell] -= used
			consumed[c] += used


func _update_cargo(c: int) -> void:
	var p := price[c]
	var s := stock[c]
	var d := demand[c]
	var next := p.duplicate()
	var moved := s.duplicate()
	var base := BASE_PRICE[c]
	var wagon := WAGON_COST[c]
	var move_share := WAGON_RATE * TICK_DAYS
	for z in N:
		for x in N:
			var i := z * N + x
			var haul := wagon * roughness[i]
			var best := -1
			var best_p := 0.0
			if x > 0 and p[i - 1] > best_p:
				best = i - 1
				best_p = p[i - 1]
			if x < N - 1 and p[i + 1] > best_p:
				best = i + 1
				best_p = p[i + 1]
			if z > 0 and p[i - N] > best_p:
				best = i - N
				best_p = p[i - N]
			if z < N - 1 and p[i + N] > best_p:
				best = i + N
				best_p = p[i + N]
			var bid := maxf(0.0, best_p - haul) / (1.0 + s[i] / GLUT)
			if d[i] > 0.0:
				var filled := s[i] / (d[i] * STOCK_DAYS)
				bid = maxf(bid, base * clampf(1.5 - 0.7 * filled, 0.15, 1.5))
			next[i] = p[i] + (bid - p[i]) * 0.25
			if best >= 0 and s[i] > 0.001 and best_p - haul > p[i] * 0.98:
				var m := s[i] * move_share
				moved[i] -= m
				moved[best] += m
	price[c] = next
	stock[c] = moved


func to_save() -> Dictionary:
	return {stock = stock.duplicate(true), price = price.duplicate(true), produced = produced.duplicate(), consumed = consumed.duplicate(),
		pending = _pending, rates = industries.map(func(i): return i.rate)}


func restore(d: Dictionary) -> void:
	for c in mini(CARGO_COUNT, d.stock.size()):
		stock[c] = d.stock[c]
		price[c] = d.price[c]
	produced = d.produced
	consumed = d.consumed
	_pending = d.pending
	for i in mini(industries.size(), d.rates.size()):
		industries[i].rate = d.rates[i]


# --- What a station sees ---------------------------------------------------

static func cells_near(x: float, z: float, radius: float) -> PackedInt32Array:
	var out := PackedInt32Array([cell_of(x, z)])
	var r := int(radius / CELL) + 1
	var cx := int((x + HALF) / CELL)
	var cz := int((z + HALF) / CELL)
	for j in range(maxi(0, cz - r), mini(N, cz + r + 1)):
		for i in range(maxi(0, cx - r), mini(N, cx + r + 1)):
			var dx := (i + 0.5) * CELL - HALF - x
			var dz := (j + 0.5) * CELL - HALF - z
			var k := j * N + i
			if dx * dx + dz * dz <= radius * radius and k != out[0]:
				out.append(k)
	return out


func available(c: int, cells: PackedInt32Array) -> float:
	var t := 0.0
	for i in cells:
		t += stock[c][i]
	return t


## Price paid for deliveries: the best buyer in reach.
func sell_price(c: int, cells: PackedInt32Array) -> float:
	var best := 0.0
	for i in cells:
		best = maxf(best, price[c][i])
	return best


## Price of cargo waiting here, averaged over the stock.
func buy_price(c: int, cells: PackedInt32Array) -> float:
	var t := 0.0
	var v := 0.0
	for i in cells:
		t += stock[c][i]
		v += stock[c][i] * price[c][i]
	return v / t if t > 0.0 else sell_price(c, cells)


## Take up to `amount` carloads. Returns what was actually loaded.
func take(c: int, cells: PackedInt32Array, amount: float) -> float:
	var have := available(c, cells)
	var got := minf(have, amount)
	if got <= 0.0:
		return 0.0
	for i in cells:
		stock[c][i] -= stock[c][i] / have * got
	return got


## Drop one delivery at the best buyer in reach. Returns the price paid per carload.
func deliver(c: int, cells: PackedInt32Array, amount: float) -> float:
	var best := cells[0]
	for i in cells:
		if price[c][i] > price[c][best]:
			best = i
	var paid := price[c][best]
	stock[c][best] += amount
	price[c][best] *= pow(0.985, amount)
	return paid


func total_stock(c: int) -> float:
	var t := 0.0
	for v in stock[c]:
		t += v
	return t
