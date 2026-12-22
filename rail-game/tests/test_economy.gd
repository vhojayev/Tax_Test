extends SceneTree
## godot --headless --path . -s tests/test_economy.gd

var failures := 0

func check(ok: bool, what: String) -> void:
	print("PASS  " if ok else "FAIL  ", what)
	if not ok:
		failures += 1

func load_economy() -> Economy:
	var e := Economy.new()
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/places.json"))
	for c in d.cities:
		e.add_city(c.name, c.x, c.z, c.pop)
	for i in d.industries:
		e.add_industry(i.name, i.kind, i.x, i.z)
	return e

func _init() -> void:
	var e := load_economy()
	var t := Time.get_ticks_usec()
	e.settle(720)
	print("tick ms: ", (Time.get_ticks_usec() - t) / 240000.0)
	for c in 3:
		var balance := e.produced[c] - e.consumed[c] - e.total_stock(c)
		check(absf(balance) < 0.5, "%s is conserved (off by %.3f)" % [Economy.CARGO_NAMES[c], balance])
		for v in e.price[c]:
			if not (v >= 0.0 and v < Economy.BASE_PRICE[c] * 1.6):
				check(false, "price in range")
				break
	for p in e.cities + e.industries:
		var cells := Economy.cells_near(p.x, p.z, 140)
		var line := "%-24s" % p.name
		for c in 3:
			line += " %s $%d (%.1f)" % [Economy.CARGO_NAMES[c], e.sell_price(c, cells), e.available(c, cells)]
		print(line)
	var mine := Economy.cells_near(379.6, 1727.1, 140)
	var mill := Economy.cells_near(1345.8, 2144.9, 140)
	check(e.sell_price(0, mill) > e.buy_price(0, mine) + 500, "hauling coal to the mill is profitable")
	var before := e.sell_price(0, mill)
	var got := e.take(0, mine, 6)
	check(got > 0, "mine has coal to load")
	e.deliver(0, mill, 30)
	e.advance(30)
	check(e.sell_price(0, mill) < before, "flooding the mill lowers the price it pays")
	# Supplying ore should start the mill.
	var steel := e.produced[2]
	for i in 12:
		e.deliver(1, mill, 5)
		e.deliver(0, mill, 5)
		e.advance(30)
	check(e.produced[2] > steel + 50, "a supplied mill makes steel (%.0f loads)" % (e.produced[2] - steel))
	print("FAILURES: ", failures)
	quit(failures)
