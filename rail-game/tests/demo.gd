extends SceneTree
## Plays a scripted opening and saves screenshots.
## godot --path . --resolution 1600x900 -s tests/demo.gd -- <output dir> [shot names...]

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	var only := args.slice(1)
	var g: Game = load("res://main.tscn").instantiate()
	root.add_child(g)
	await process_frame
	g.set_process(false)
	var at := {}
	for p in g.places:
		at[p.name] = p.pos
	var mine := g.place_station(at["Canon City Coal Mine"] + Vector3(75, 0, 20))
	var mill := g.place_station(at["Pueblo Steel Works"] + Vector3(-85, 0, 0))
	var denver := g.place_station(at["Denver"] + Vector3(60, 0, 40))
	g.lay_track({pos = g.network.nodes[mine].pos, node = mine}, {pos = g.network.nodes[mill].pos, node = mill})
	g.cash += 600000
	g.lay_track({pos = g.network.nodes[mill].pos, node = mill}, {pos = g.network.nodes[denver].pos, node = denver})
	var iron := g.place_station(at["Leadville Iron Mine"] + Vector3(70, 0, 20))
	g.lay_track({pos = g.network.nodes[iron].pos, node = iron}, {pos = g.network.nodes[mill].pos, node = mill})
	var t1 := g.buy_train([mine, mill] as Array[int])
	var t2 := g.buy_train([iron, mill] as Array[int])
	for i in 80: g.step(0.25)
	print("edges ", g.network.edges.size(), " trains ", g.trains.size(), " cars ", t1.cars.size(), "/", t2.cars.size())
	for i in 40: await process_frame if i % 10 == 0 else null
	var R := g.rig
	var shots := {
		denver = func(): R.jump(at["Denver"], 330); R.yaw = 0.95; R.pitch = 0.38,
		train = func(): R.jump(t1.head(), 34); R.yaw = t1._loco.node.rotation.y + PI - 0.65; R.pitch = 0.16,
		mountains = func(): R.jump(t2.head(), 130); R.yaw = 2.4; R.pitch = 0.22,
		wheels = func(): R.jump(t1.head(), 15); R.yaw = t1._loco.node.rotation.y + PI / 2 + 0.35; R.pitch = 0.08,
		street = func(): R.jump(at["Denver"] + Vector3(10, 0, 10), 75); R.yaw = 0.7; R.pitch = 0.22,
		station = func(): R.jump(g.network.nodes[denver].pos, 60); R.yaw = g._station_views[denver].rotation.y - 1.0; R.pitch = 0.3,
		mine = func(): R.jump(at["Canon City Coal Mine"], 90); R.yaw = 0.5; R.pitch = 0.25,
		mill = func(): R.jump(at["Pueblo Steel Works"], 260); R.yaw = -0.6; R.pitch = 0.33,
		region = func(): R.jump(Vector3(-300, 90, 400), 3300); R.yaw = 0.0; R.pitch = 0.75,
		prices = func(): R.jump(Vector3(-300, 90, 400), 3300); R.yaw = 0.0; R.pitch = 0.95; g.set_overlay(0),
	}
	g._update_hud()
	for name in shots:
		if not only.is_empty() and name not in only:
			continue
		shots[name].call()
		g._update_hud()
		g.rig.place()
		g.tune_view()
		for i in 5: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
		print("saved %s: %.2f M triangles, %d draws, %d MB video memory" % [name, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1e6, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576])
	quit()
