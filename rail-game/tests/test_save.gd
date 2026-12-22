extends SceneTree
## Saves a busy railway, loads it into a new game, and checks that both then live the same year.
## xvfb-run godot --path . --windowed -s tests/test_save.gd

var failures := 0

func check(ok: bool, what: String) -> void:
	print("PASS  " if ok else "FAIL  ", what)
	if not ok:
		failures += 1

func _init() -> void:
	run.call_deferred()

func start(path := "") -> Game:
	Game._load_next = path
	var g: Game = load("res://main.tscn").instantiate()
	root.add_child(g)
	g.set_process(false)
	g.sound.set_process(false)
	return g

func years(g: Game, n: float) -> void:
	for i in int(n * 730):
		g.step(0.5)

func snap(g: Game, id: int) -> Dictionary:
	return {pos = g.network.nodes[id].pos, node = id}

func run() -> void:
	SaveFile.folder = "user://test_saves"
	for f in DirAccess.get_files_at(SaveFile.folder) if DirAccess.dir_exists_absolute(SaveFile.folder) else PackedStringArray():
		SaveFile.erase(SaveFile.folder + "/" + f)
	var g := start()
	await process_frame
	RenderingServer.render_loop_enabled = false
	check(not g.unsaved(), "a new game has nothing to save")
	var at := {}
	for p in g.places:
		at[p.name] = p.pos
	g.cash = 2000000
	var mine := g.place_station(at["Canon City Coal Mine"] + Vector3(75, 0, 20))
	var mill := g.place_station(at["Pueblo Steel Works"] + Vector3(-85, 0, 0))
	var iron := g.place_station(at["Orient Iron Mine"] + Vector3(70, 0, 20))
	var town := g.place_station(at["Denver"] + Vector3(60, 0, 40))
	g.lay_track(snap(g, mine), snap(g, mill))
	g.lay_track(snap(g, iron), snap(g, mill))
	g.lay_track(snap(g, mill), snap(g, town))
	g.buy_train([mine, mill] as Array[int])
	g.buy_train([iron, mill] as Array[int])
	g.day = 365.0 * 4
	g.engine = "consolidation"
	g.buy_train([mill, town] as Array[int])
	g._bond(true)
	years(g, 1.13)
	# Join new track to a line that a train is using, then save in the middle of the trip.
	var spare := g.place_station(at["Colorado Springs"] + Vector3(90, 0, 60))
	var on := g.network.nearest_track(g.network.nodes[spare].pos, 900.0)
	if not on.is_empty():
		g.lay_track(snap(g, spare), {pos = g.network.edges[on.edge].points[on.index], on = on})
	g.step(0.3)
	check(g.unsaved(), "progress counts as unsaved")
	var t := Time.get_ticks_msec()
	check(g.save_game("Test / railroad: 1"), "saved, even with odd characters in the name")
	print("saving took ", Time.get_ticks_msec() - t, " ms, ", FileAccess.get_file_as_bytes(SaveFile.path_of("Test / railroad: 1")).size() / 1024, " KB")
	check(not g.unsaved(), "nothing is unsaved after saving")
	var list := SaveFile.list()
	check(list.size() == 1 and list[0].name == "Test / railroad: 1" and list[0].trains == 3, "it is in the list")

	t = Time.get_ticks_msec()
	var h := start(list[0].path)
	print("loading took ", Time.get_ticks_msec() - t, " ms")
	await process_frame
	check(h.cash == g.cash and h.debt == g.debt and h.day == g.day and h.engine == g.engine, "money, bonds, date and engine choice")
	check(h.terrain.heights == g.terrain.heights and h.terrain.paint == g.terrain.paint and h.terrain.locked == g.terrain.locked, "the ground")
	check(h.network.nodes == g.network.nodes and h.network.edges.keys() == g.network.edges.keys(), "stations and track")
	check(h._station_views.size() == g._station_views.size() and h._track_views.size() == g._track_views.size(), "stations and track are drawn")
	check(h.towns.map(func(x): return x._buildings.size()) == g.towns.map(func(x): return x._buildings.size()), "demolished houses stay demolished")
	var gone := 0
	for x in g.towns:
		gone += x.demolished.size()
	check(gone > 0, "(%d houses were demolished)" % gone)
	var same := h.trains.size() == g.trains.size()
	for i in h.trains.size():
		var a := g.trains[i].to_save()
		var b := h.trains[i].to_save()
		for k in a:
			if a[k] != b[k]:
				same = false
				print("  train ", i, " differs in ", k)
	check(same, "trains, their loads and their place on the line")
	years(g, 1)
	years(h, 1)
	print("a year later: ", g.cash, " and ", h.cash)
	check(g.cash == h.cash and g.trains[2].trips == h.trains[2].trips and g.economy.stock == h.economy.stock, "both games live exactly the same year")
	var far := h.place_station(at["Golden"] + Vector3(60, 0, 50))
	check(far >= 0 and h.lay_track(snap(h, far), snap(h, town)), "building goes on after loading")

	# Autosaves take turns; a damaged file is refused and does no harm.
	for i in 5:
		h._works += 1
		h._autosave()
		OS.delay_msec(15)
	check(SaveFile.list().size() == 1 + SaveFile.AUTOSAVES, "autosaves reuse three files")
	var bytes := FileAccess.get_file_as_bytes(list[0].path)
	var bad := FileAccess.open(SaveFile.folder + "/Bad.save", FileAccess.WRITE)
	bad.store_buffer(bytes.slice(0, bytes.size() / 2))
	bad.close()
	print("(errors about a damaged file are expected here)")
	check(SaveFile.read(SaveFile.folder + "/Bad.save").is_empty(), "a damaged file is refused")
	var j := start(SaveFile.folder + "/Bad.save")
	check(j.trains.is_empty() and j.cash == 400000.0, "and the game starts fresh instead")

	# The menu.
	var press := func(code: Key):
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.keycode = code
		e.pressed = true
		h._unhandled_input(e)
	press.call(KEY_ESCAPE)
	check(h.menu.visible, "Esc opens the menu")
	var day := h.day
	h._process(1.0)
	check(h.day == day, "time stops in the menu")
	h.rig.camera.position = Vector3.ZERO
	h.rig._process(0.1)
	check(h.rig.camera.position.distance_to(h.rig.focus) > 10.0, "the view stays in place behind the menu")
	press.call(KEY_1)
	check(h.tool == "", "game keys do nothing in the menu")
	h.menu._show("save")
	h.menu._name.text = "Autosave 1"
	h.menu._try_save()
	check(h.menu.visible, "replacing another save asks first")
	h.menu._try_save()
	check(not h.menu.visible and h.save_name == "Autosave 1", "and a second click does it")
	h.menu.open("load")
	press.call(KEY_ESCAPE)
	press.call(KEY_ESCAPE)
	check(not h.menu.visible, "Esc goes back, then closes")

	# Sound: the nearest trains get the voices, and pausing silences them.
	h.sound.game = h
	h.rig.jump(h.trains[0].head(), 40)
	h.rig.place()
	h.rig.camera.make_current()
	h.trains[0].wait = 0.0
	h.trains[0].speed = 20.0
	h.trains[0]._process(0.0)
	h.set_speed(1.0)
	h.sound._process(0.1)
	var v: Dictionary = h.sound._voices[0]
	check(v.train == h.trains[0] and v.engine.playing and v.engine.volume_db > -6.0, "the nearest train is heard")
	await physics_frame   # Godot starts 3D sounds on the next physics step
	await physics_frame
	h.set_speed(0.0)
	h.sound._process(0.1)
	check(v.engine.stream_paused, "pausing silences it")
	h.sell_train(h.trains[0])
	await process_frame
	h.sound._process(0.1)
	check(v.train == null or is_instance_valid(v.train), "selling a train frees its voice")
	for s in SaveFile.list():
		SaveFile.erase(s.path)
	SaveFile.erase(SaveFile.folder + "/Bad.save")
	print("FAILURES: ", failures)
	quit(1 if failures else 0)
