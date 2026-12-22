extends SceneTree
## Plays through real input events, then runs several years to check the money works.
## xvfb-run godot --path . --windowed -s tests/test_play.gd

var failures := 0
var g: Game

func check(ok: bool, what: String) -> void:
	print("PASS  " if ok else "FAIL  ", what)
	if not ok:
		failures += 1

func _init() -> void:
	run.call_deferred()

func click(world: Vector3) -> void:
	g.rig.jump(world, 300)
	g.rig.place()
	var p := g.rig.camera.unproject_position(world)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = p
		root.push_input(e, true)

func key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = true
	root.push_input(e, true)

func run() -> void:
	g = load("res://main.tscn").instantiate()
	root.add_child(g)
	await process_frame
	g.set_process(false)
	RenderingServer.render_loop_enabled = false
	var at := {}
	for p in g.places:
		at[p.name] = p.pos
	var a: Vector3 = at["Canon City Coal Mine"] + Vector3(75, 0, 20)
	var b: Vector3 = at["Pueblo Steel Works"] + Vector3(-85, 0, 0)
	key(KEY_1)
	check(g.tool == "station", "1 picks the station tool")
	click(a)
	click(b)
	check(g.network.nodes.size() == 2, "two clicks place two stations")
	click(b + Vector3(10, 0, 10))
	check(g.network.nodes.size() == 2, "stations cannot overlap")
	key(KEY_2)
	click(a)
	click(b)
	check(g.network.edges.size() == 1, "track laid between them")
	key(KEY_3)
	click(a)
	click(b)
	key(KEY_ENTER)
	check(g.trains.size() == 1, "train bought")
	print("cash after opening ", Hud.money(g.cash))
	check(g.cash > 200000, "opening route is affordable with room to expand")
	key(KEY_4)
	click(a)
	check(g.network.nodes.size() == 2, "a station in use cannot be removed")
	key(KEY_ESCAPE)
	check(g.tool == "", "Esc puts the tool away")
	var before := g.cash
	years(1)
	print("year 1: ", Hud.money(g.cash - before), " from ", g.trains[0].trips, " deliveries")
	check(g.cash > before, "the coal line makes money in its first year")
	# Expand to ore and steel.
	g._bond(true)
	g._bond(true)
	var mill := g.network.nearest_node(b, 40)
	var iron := g.place_station(at["Orient Iron Mine"] + Vector3(70, 0, 20))
	check(g.lay_track({pos = g.network.nodes[iron].pos, node = iron}, {pos = g.network.nodes[mill].pos, node = mill}), "ore line built")
	check(g.buy_train([iron, mill] as Array[int]) != null, "ore train bought")
	before = g.cash
	years(2)
	print("years 2-3 per year: ", Hud.money((g.cash - before) / 2))
	var steel := g.economy.produced[Economy.STEEL]
	check(steel > 10, "the mill is making steel (%.0f carloads)" % steel)
	g.cash = maxf(g.cash, 400000)
	var town := g.place_station(at["Colorado Springs"] + Vector3(70, 0, 40))
	check(g.lay_track({pos = g.network.nodes[mill].pos, node = mill}, {pos = g.network.nodes[town].pos, node = town}), "steel line built")
	g.buy_train([mill, town] as Array[int])
	before = g.cash
	years(2)
	print("years 4-5 per year: ", Hud.money((g.cash - before) / 2))
	for t in g.trains:
		print("  %-50s %d trips, profit %s" % [t.title, t.trips, Hud.money(t.earned - t.spent)])
		check(t.earned > t.spent, "train is profitable")
	# The engine catalogue.
	check(g.year() == 1885, "five years have passed")
	g.cash = 500000
	key(KEY_3)
	g.hud.engines["tenwheeler"].button.pressed.emit()
	check(g.engine == "mogul", "an engine from the future cannot be bought")
	g.hud.engines["consolidation"].button.pressed.emit()
	check(g.engine == "consolidation", "an engine on sale can be chosen")
	var coal := g.network.nearest_node(a, 40)
	click(g.network.nodes[coal].pos)
	click(g.network.nodes[mill].pos)
	key(KEY_ENTER)
	check(g.trains.size() == 4 and g.trains[3].engine == "consolidation" and is_equal_approx(g.cash, 461000), "bought a Consolidation for its price")
	years(1)
	for kind in Models.ENGINES:
		var had := g.cash
		var old: float = g.trains[3].spec.cost
		if kind == g.trains[3].engine:
			continue
		check(g.swap_engine(g.trains[3], kind) and is_equal_approx(g.cash, had - Models.ENGINES[kind].cost + old * 0.5), "swap to " + kind)
		var trips := g.trains[3].trips
		years(0.5)
		g.trains[3]._process(0.0)
		check(g.trains[3].trips > trips, "it delivers with the new engine")
	g.hud.show_trains(g.trains)
	(g.hud.train_list.get_child(3) as Button).pressed.emit()
	check(g.hud.orders.visible, "clicking a train offers its orders")
	g.hud.sell.pressed.emit()
	check(g.trains.size() == 3, "a train can be sold")
	print("FAILURES: ", failures)
	quit(failures)

func years(n: float) -> void:
	for i in int(n * 365 * 2):
		g.step(0.5)
