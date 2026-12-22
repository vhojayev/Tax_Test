class_name Game
extends Node3D
## Ties the economy, the railway and the visuals together.

const STATION_COST := 20000.0
const RESALE := 0.5
const BOND := 100000.0
const BOND_RATE := 0.08
const AUTOSAVE_SECONDS := 300.0
const MONTHS: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

var economy := Economy.new()
var network := RailNetwork.new()
var terrain := Terrain.new()
var surveyor := Surveyor.new()
var rig := CameraRig.new()
var hud := Hud.new()
var trains: Array[Train] = []
var towns: Array[Town] = []
var places: Array[Dictionary] = []       ## {name, pos}
var cash := 400000.0
var debt := 0.0
var day := 0.0
var speed := 1.0
var tool := ""
var overlay := -1
var env: Environment
var sound := Sound.new()
var menu := GameMenu.new()
var started := true                      ## false while the title menu is showing
var save_name := ""
var high_quality := true
var engine := "mogul"                    ## the engine chosen for the next purchase

var _track_views := {}                   ## edge id -> Node3D
var _station_views := {}                 ## node id -> Node3D
var _from := {}                          ## start of the track being drawn
var _plan := {}
var _preview := MeshInstance3D.new()
var _marker := MeshInstance3D.new()
var _picked: Array[int] = []
var _mouse_idle := 0.0
var _dirty := false
var _dragged := 0.0
var _price_tex: ImageTexture
var _refresh := 0.0
var _next_number := 1
var _last_year := 1880
var _saved_day := 0.0
var _saved_works := 0
var _works := 0                          ## counts everything built, bought or sold
var _until_autosave := AUTOSAVE_SECONDS
var _slow := 0.0                         ## seconds of poor frame rate lately

## A saved game for the next scene to start from, and whether to skip the title.
static var _load_next := ""
static var _skip_title := false


func _ready() -> void:
	_build_sky()
	surveyor.setup(terrain)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/places.json"))
	for i in data.industries:
		economy.add_industry(i.name, i.kind, i.x, i.z)
		_build_industry(i)
	for c in data.cities:
		economy.add_city(c.name, c.x, c.z, c.pop)
		var town := Town.new()
		town.build(terrain, terrain.on_ground(c.x, c.z), c.pop, hash(c.name))
		var at := terrain.on_ground(c.x, c.z)
		add_child(town)
		towns.append(town)
		places.append({name = c.name, pos = at})
		# Big places can be read from anywhere, small ones only from nearer.
		var big: bool = c.pop >= 8000
		var l := _label(c.name, at + Vector3(0, 48, 0), 40 if big else (32 if c.pop >= 2500 else 27), Color(1, 0.96, 0.88))
		l.add_to_group("place_names")
		if not big:
			l.visibility_range_end = 5000.0 if c.pop >= 2500 else 2600.0
	_set_roughness()
	var saved := SaveFile.read(_load_next) if _load_next != "" else {}
	var failed := _load_next != "" and saved.is_empty()
	_load_next = ""
	terrain.remember()
	if saved.is_empty():
		economy.settle(720)
	else:
		terrain.restore(saved.ground)
	add_child(terrain)
	terrain.plant_trees(Models.conifer())
	surveyor.resample()
	rig.terrain = terrain
	add_child(rig)
	rig.jump(terrain.on_ground(data.cities[0].x, data.cities[0].z), 620)
	rig.yaw = 0.95
	rig.pitch = 0.42
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_preview.material_override = m
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_preview)
	var ring := TorusMesh.new()
	ring.inner_radius = 9
	ring.outer_radius = 10.5
	_marker.mesh = ring
	var mm := m.duplicate()
	mm.vertex_color_use_as_albedo = false
	mm.albedo_color = Color(1, 0.8, 0.4, 0.9)
	_marker.material_override = mm
	_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.visible = false
	add_child(_marker)
	add_child(hud)
	hud.tool_picked.connect(pick_tool)
	hud.speed_picked.connect(set_speed)
	hud.overlay_picked.connect(func(c: int): set_overlay(-1 if overlay == c else c))
	hud.train_confirmed.connect(_confirm_train)
	hud.train_clicked.connect(func(t: Train):
		rig.follow = t
		rig._want_distance = 60.0)
	hud.train_sold.connect(sell_train)
	hud.engine_swapped.connect(swap_engine)
	hud.engine_picked.connect(pick_engine)
	hud.bond_pressed.connect(_bond)
	hud.quality_toggled.connect(_toggle_quality)
	hud.menu_pressed.connect(func(): menu.open())
	hud.clicked.connect(func(): sound.play("click"))
	sound.game = self
	menu.game = self
	add_child(sound)
	add_child(menu)
	menu.save_wanted.connect(func(n: String):
		if save_game(n):
			menu.close())
	menu.load_wanted.connect(load_game)
	menu.new_wanted.connect(func(): _restart(""))
	menu.quit_wanted.connect(func():
		_autosave()
		get_tree().quit())
	pick_tool("")
	set_speed(1.0)
	if not saved.is_empty():
		_restore(saved)
	elif failed:
		hud.say("That saved game cannot be read")
	# Show the title only when the game itself was started, not in tests.
	if get_tree().current_scene == self and not _skip_title and saved.is_empty():
		started = false
		menu.open()
	_skip_title = false


# --- Saving ----------------------------------------------------------------

func save_game(name_: String, quiet := false) -> bool:
	var state := {
		day = day, cash = cash, debt = debt, engine = engine, next_number = _next_number, last_year = _last_year,
		ground = terrain.to_save(), economy = economy.to_save(),
		demolished = towns.map(func(t: Town): return t.demolished),
		trains = trains.map(func(t: Train): return t.to_save()),
		view = [rig.focus, rig._want_distance, rig.yaw, rig.pitch],
		name = save_name if quiet else name_,
	}
	state.merge(network.to_save())
	var bad := SaveFile.write(name_, {date = date_text(), cash = cash, trains = trains.size()}, state)
	if bad != "":
		hud.say("Could not save: %s" % bad)
		return false
	if not quiet:
		save_name = name_
	_saved_day = day
	_saved_works = _works
	_until_autosave = AUTOSAVE_SECONDS
	hud.say("Autosaved" if quiet else "Saved as %s" % name_)
	return true


func load_game(path: String) -> void:
	if SaveFile.read(path).is_empty():
		menu.close()
		hud.say("That saved game cannot be read")
		return
	_restart(path)


func _restart(path: String) -> void:
	_load_next = path
	_skip_title = true
	get_tree().reload_current_scene()


func unsaved() -> bool:
	return _works != _saved_works or (day - _saved_day > 10.0 and not trains.is_empty())


func _autosave() -> void:
	if started and unsaved():
		save_game(SaveFile.next_autosave(), true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_inside_tree():
		_autosave()
	# A browser does not say when its page is closed, so save when the player looks away.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and OS.has_feature("web") and is_inside_tree() and _until_autosave < AUTOSAVE_SECONDS - 30.0:
		_autosave()
		_until_autosave = AUTOSAVE_SECONDS


## Rebuild everything the player had. The ground is already shaped.
func _restore(d: Dictionary) -> void:
	day = d.day
	cash = d.cash
	debt = d.debt
	engine = d.engine
	save_name = d.name
	_next_number = d.next_number
	_last_year = d.last_year
	economy.restore(d.economy)
	network.restore(d)
	for id in network.nodes:
		if network.nodes[id].station != "":
			_show_station(id)
	for id in network.edges:
		_draw_track(id)
	for id in _station_views:
		_turn_station(id)
	for i in mini(towns.size(), d.demolished.size()):
		if not d.demolished[i].is_empty():
			towns[i].clear(PackedVector3Array(d.demolished[i]), 0.5)
	for saved: Dictionary in d.trains:
		var t := Train.new()
		add_child(t)
		t.restore(saved, network, economy)
		_welcome(t)
	rig.jump(d.view[0], d.view[1])
	rig.yaw = d.view[2]
	rig.pitch = d.view[3]
	_saved_day = day
	hud.say("Welcome back. It is %s" % date_text())


func _build_sky() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-34, -128, 0)
	sun.light_color = Color(1.0, 0.92, 0.80)
	sun.light_energy = 2.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 1400
	sun.directional_shadow_split_1 = 0.05
	sun.directional_shadow_split_2 = 0.16
	sun.directional_shadow_split_3 = 0.42
	sun.shadow_bias = 0.06
	if Models.light:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun.directional_shadow_max_distance = 420
		sun.directional_shadow_split_1 = 0.2
		sun.light_energy = 1.9
	add_child(sun)
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.13, 0.30, 0.62)
	sky_mat.sky_horizon_color = Color(0.66, 0.76, 0.86)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_horizon_color = Color(0.66, 0.74, 0.82)
	sky_mat.ground_bottom_color = Color(0.42, 0.44, 0.44)
	sky_mat.sun_angle_max = 12.0
	sky_mat.sun_curve = 0.06
	var clouds := FastNoiseLite.new()
	clouds.frequency = 0.0035
	clouds.fractal_octaves = 6
	var cover := NoiseTexture2D.new()
	cover.width = 1024 if Models.light else 2048
	cover.height = 512 if Models.light else 1024
	cover.seamless = true
	cover.noise = clouds
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.48, 0.80])
	ramp.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0.55, 0.55, 0.56, 0.8)])
	cover.color_ramp = ramp
	sky_mat.sky_cover = cover
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.80, 0.74, 0.66)
	env.ambient_light_sky_contribution = 0.45
	env.ambient_light_energy = 0.95
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.15
	env.ssao_enabled = true
	env.ssao_radius = 2.5
	env.ssao_intensity = 2.0
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.70, 0.80)
	env.fog_density = 0.0001
	env.fog_aerial_perspective = 0.55
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.05
	if Models.light:
		env.ssao_enabled = false
		env.glow_enabled = false
		RenderingServer.directional_shadow_atlas_set_size(2048, true)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


func _toggle_quality() -> void:
	high_quality = not high_quality
	env.ssao_enabled = high_quality and not Models.light
	env.glow_enabled = high_quality and not Models.light
	get_viewport().msaa_3d = Viewport.MSAA_2X if high_quality else Viewport.MSAA_DISABLED
	get_viewport().scaling_3d_scale = 1.0 if high_quality else 0.65
	_slow = -INF   # the player has chosen, so stop adjusting
	hud.say("Graphics: high" if high_quality else "Graphics: fast")


func _build_industry(i: Dictionary) -> void:
	var at := terrain.on_ground(i.x, i.z)
	var size := 70.0 if i.kind == "steel_mill" else 32.0
	terrain.flatten(at, size, size * 0.9, 0.75)
	var made := Models.industry(i.kind)
	made.node.position = at
	add_child(made.node)
	for s in made.stacks:
		var p := Models.smoke(36, 16.0, 9.0, 0.16)
		p.position = s
		made.node.add_child(p)
	places.append({name = i.name, pos = at, industry = true})
	var l := _label(i.name, at + Vector3(0, 50, 0), 26, Color(1, 0.80, 0.55))
	l.visibility_range_end = 1500
	l.add_to_group("place_names")


func _label(text: String, at: Vector3, size: int, color: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = 12
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0, 0.7)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = 0.0007
	l.no_depth_test = true
	l.position = at
	add_child(l)
	return l


## Wagons are slower in the mountains, so cargo there needs the railway more.
func _set_roughness() -> void:
	for z in Economy.N:
		for x in Economy.N:
			var cx := (x + 0.5) * Economy.CELL - Economy.HALF
			var cz := (z + 0.5) * Economy.CELL - Economy.HALF
			var lo := INF
			var hi := -INF
			for k in 9:
				var h := terrain.height_at(cx + (k % 3 - 1) * 45.0, cz + (k / 3 - 1) * 45.0)
				lo = minf(lo, h)
				hi = maxf(hi, h)
			economy.roughness[z * Economy.N + x] = 1.0 + (hi - lo) / 25.0


# --- Simulation ------------------------------------------------------------

## In the browser, trade sharpness for speed on weak computers.
func _keep_smooth(dt: float) -> void:
	_slow = maxf(_slow + (dt if Engine.get_frames_per_second() < 25.0 else -dt), 0.0) if _slow > -INF else _slow
	var view := get_viewport()
	if _slow > 3.0 and view.scaling_3d_scale > 0.5:
		view.scaling_3d_scale = maxf(0.5, view.scaling_3d_scale - 0.17)
		view.msaa_3d = Viewport.MSAA_DISABLED
		_slow = 0.0


func _process(dt: float) -> void:
	if Models.light:
		_keep_smooth(dt)
	rig.frozen = menu.visible
	if menu.visible:
		_update_hud()
		return
	_until_autosave -= dt
	if _until_autosave <= 0.0:
		_until_autosave = AUTOSAVE_SECONDS
		_autosave()
	var left := minf(dt, 0.1) * speed
	while left > 0.0:
		var d := minf(left, 0.25)
		step(d)
		left -= d
	_refresh -= dt
	if _refresh <= 0.0:
		_refresh = 0.25
		_update_hud()
	_mouse_idle += dt
	tune_view()
	if _dirty and _mouse_idle > 0.07:
		_dirty = false
		_update_preview()


## Thin the haze as the camera climbs, so the whole map stays readable.
func tune_view() -> void:
	env.fog_density = 0.0001 * clampf(900.0 / rig.distance, 0.12, 1.0)
	# Up close, names of far-off places only get in the way.
	get_tree().call_group("place_names", "set_visible", rig.distance > 110.0)


func step(days: float) -> void:
	day += days
	economy.advance(days)
	for t in trains:
		t.advance(days)
		cash -= t.spec.upkeep * days
	cash -= debt * BOND_RATE / 365.0 * days


func set_speed(v: float) -> void:
	speed = v
	for k in hud.speeds:
		hud.speeds[k].set_pressed_no_signal(k == v)


func _bond(issue: bool) -> void:
	if issue:
		if debt >= 500000.0:
			hud.say("Banks will not lend more than $500,000")
			return
		_works += 1
		debt += BOND
		cash += BOND
	elif debt > 0.0 and cash >= BOND:
		_works += 1
		debt -= BOND
		cash -= BOND
	else:
		hud.say("No bond to repay" if debt <= 0.0 else "Not enough cash to repay a bond")


# --- Building --------------------------------------------------------------

func pick_tool(t: String) -> void:
	tool = "" if t == tool else t
	_from = {}
	_plan = {}
	_picked.clear()
	_preview.mesh = null
	_marker.visible = false
	hud.cursor.text = ""
	hud.confirm.visible = false
	hud.show_engines(tool == "train", year(), engine)
	for k in hud.tools:
		hud.tools[k].set_pressed_no_signal(k == tool)
	hud.hint.text = {
		"": "WASD to move, right-drag to turn, wheel to zoom. Start by placing two stations.",
		"station": "Click near a town, mine or mill, or on existing track.",
		"track": "Click a station to start, then click another. The surveyor finds the route.",
		"train": "Choose an engine, click two or more connected stations, then Buy train.",
		"remove": "Click a train's track or a station with no trains using it.",
	}[tool]


func place_station(pos: Vector3) -> int:
	if network.nearest_node(pos, 60.0, true) >= 0:
		hud.say("Too close to another station")
		return -1
	if cash < STATION_COST:
		hud.say("A station costs %s" % Hud.money(STATION_COST))
		return -1
	var title := _station_name(pos)
	var id := network.nearest_node(pos, 25.0)
	if id >= 0:
		network.nodes[id].station = title
	else:
		var on := network.nearest_track(pos, 25.0)
		if not on.is_empty():
			id = _split(on, title)
		else:
			pos.y = terrain.height_at(pos.x, pos.z) + 0.55
			id = network.add_node(pos, title)
	cash -= STATION_COST
	_works += 1
	sound.play("station")
	var at: Vector3 = network.nodes[id].pos
	terrain.flatten(at - Vector3(0, 0.55, 0), 21.0, 22.0, 0.55)
	terrain.refresh()
	_clear_around(PackedVector3Array([at]), 27.0)
	_show_station(id)
	_turn_station(id)
	surveyor.resample()
	return id


func _show_station(id: int) -> void:
	var at: Vector3 = network.nodes[id].pos
	var view := Node3D.new()
	view.position = at
	view.add_child(Models.station())
	add_child(view)
	var l := _label(network.nodes[id].station, at + Vector3(0, 22, 0), 24, Color(0.75, 0.92, 1.0))
	l.visibility_range_end = 700
	l.reparent(view)
	_station_views[id] = view


func _station_name(pos: Vector3) -> String:
	var best := "Junction"
	var best_d := 320.0
	for p in places:
		var d: float = Vector2(p.pos.x - pos.x, p.pos.z - pos.z).length()
		if p.has("industry") and d < 130.0:
			d *= 0.3   # a station beside a mine or mill is there to serve it
		if d < best_d:
			best_d = d
			best = p.name
	var used := 0
	for n in network.nodes.values():
		if n.station.begins_with(best + " Station"):
			used += 1
	return best + " Station" if used == 0 else "%s Station %d" % [best, used + 1]


## Line the platform up with the track beside it.
func _turn_station(id: int) -> void:
	if not _station_views.has(id):
		return
	var at: Vector3 = network.nodes[id].pos
	for e in network.edges_of(id):
		var pts: PackedVector3Array = network.edges[e].points
		var k := mini(6, pts.size() - 1)
		var to := pts[k] if network.edges[e].a == id else pts[pts.size() - 1 - k]
		_station_views[id].rotation.y = atan2(to.x - at.x, to.z - at.z)
		return


func _split(on: Dictionary, title := "") -> int:
	var id := network.split(on.edge, on.index, title)
	_track_views[on.edge].queue_free()
	_track_views.erase(on.edge)
	for e in network.edges_of(id):
		_draw_track(e)
	return id


## What a click on the map would attach track to: {pos, node} or {pos, on} or {pos}
func _snap(pos: Vector3) -> Dictionary:
	var node := network.nearest_node(pos, 30.0)
	if node >= 0:
		return {pos = network.nodes[node].pos, node = node}
	var on := network.nearest_track(pos, 16.0)
	if not on.is_empty():
		return {pos = network.edges[on.edge].points[on.index], on = on}
	return {pos = pos + Vector3(0, 0.55, 0)}


func _node_for(snap: Dictionary) -> int:
	if snap.has("node") and network.nodes.has(snap.node):
		return snap.node
	# Track may have been split since the snap was taken, so look again.
	var near := network.nearest_node(snap.pos, 2.0)
	if near >= 0:
		return near
	var on := network.nearest_track(snap.pos, 3.0)
	if not on.is_empty():
		return _split(on)
	return network.add_node(snap.pos)


func lay_track(a: Dictionary, b: Dictionary) -> bool:
	var plan := surveyor.survey(a.pos, b.pos)
	if not plan.ok:
		hud.say(plan.reason)
		return false
	if cash < plan.cost:
		hud.say("This track costs %s" % Hud.money(plan.cost))
		return false
	cash -= plan.cost
	_works += 1
	sound.play("track")
	var na := _node_for(a)
	var nb := _node_for(b)
	var id := network.add_edge(na, nb, plan.points, plan.cost)
	terrain.grade_track(plan.points)
	surveyor.resample()
	_clear_around(plan.points, 13.0)
	_draw_track(id)
	_turn_station(na)
	_turn_station(nb)
	return true


func _clear_around(points: PackedVector3Array, radius: float) -> void:
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	box = box.grow(40.0)
	for t in towns:
		t.clear(points, radius)
	terrain.clear_trees(box)


func _draw_track(id: int) -> void:
	var pts: PackedVector3Array = network.edges[id].points
	var root := Node3D.new()
	add_child(root)
	_track_views[id] = root
	# Split long lines so that distant parts can be culled.
	var i := 0
	while i < pts.size() - 1:
		var part := pts.slice(i, i + 61)
		i += 60
		root.add_child(_track_piece(part))
		root.add_child(_tie_piece(part))


static var _ballast: StandardMaterial3D

func _track_piece(pts: PackedVector3Array) -> MeshInstance3D:
	if _ballast == null:
		_ballast = StandardMaterial3D.new()
		_ballast.albedo_texture = load("res://textures/gravel_floor_diff.jpg")
		_ballast.albedo_color = Color(0.62, 0.74, 0.92)
		_ballast.normal_enabled = true
		_ballast.normal_texture = load("res://textures/gravel_floor_nor_gl.jpg")
		_ballast.roughness = 1.0
	var bed := SurfaceTool.new()
	var rail := SurfaceTool.new()
	bed.begin(Mesh.PRIMITIVE_TRIANGLES)
	rail.begin(Mesh.PRIMITIVE_TRIANGLES)
	var profile: Array[Vector2] = [Vector2(-4.2, -1.5), Vector2(-1.9, -0.12), Vector2(1.9, -0.12), Vector2(4.2, -1.5)]
	var run := 0.0
	for i in pts.size():
		var dir := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side := dir.cross(Vector3.UP).normalized()
		if i > 0:
			run += pts[i].distance_to(pts[i - 1])
		for k in 4:
			bed.set_uv(Vector2(profile[k].x / 6.0, run / 6.0))
			bed.set_normal((Vector3.UP + side * [-0.6, 0.0, 0.0, 0.6][k]).normalized())
			bed.add_vertex(pts[i] + side * profile[k].x + Vector3.UP * profile[k].y)
		for r in [-1.0, 1.0]:
			for c in [Vector2(-0.07, -0.05), Vector2(-0.07, 0.12), Vector2(0.07, 0.12), Vector2(0.07, -0.05)]:
				rail.set_normal((Vector3.UP * 0.8 + side * signf(c.x) * 0.5).normalized())
				rail.add_vertex(pts[i] + side * (r * Models.GAUGE / 2 + c.x) + Vector3.UP * c.y)
		if i > 0:
			_strip(bed, (i - 1) * 4, 4, 3)
			for r in 2:
				_strip(rail, (i - 1) * 8 + r * 4, 8, 3)
	bed.generate_tangents()
	var mesh := bed.commit()
	rail.commit(mesh)
	mesh.surface_set_material(0, _ballast)
	mesh.surface_set_material(1, Models.mat("steel"))
	var n := MeshInstance3D.new()
	n.mesh = mesh
	return n


func _strip(st: SurfaceTool, base: int, stride: int, quads: int) -> void:
	for k in quads:
		var a := base + k
		for v in [a, a + stride, a + 1, a + 1, a + stride, a + stride + 1]:
			st.add_index(v)


func _tie_piece(pts: PackedVector3Array) -> MultiMeshInstance3D:
	var places_: Array[Transform3D] = []
	for i in pts.size() - 1:
		var d := pts[i + 1] - pts[i]
		var b := Basis.looking_at(d)
		for k in 4:
			places_.append(Transform3D(b, pts[i] + d * (k + 0.5) / 4.0 + Vector3(0, -0.1, 0)))
	var box := BoxMesh.new()
	box.size = Vector3(2.7, 0.16, 0.34)
	box.material = Models.mat("tie")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box
	mm.instance_count = places_.size()
	for i in places_.size():
		mm.set_instance_transform(i, places_[i])
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.visibility_range_end = 700.0
	return n


func buy_train(stops: Array[int]) -> Train:
	if stops.size() < 2:
		hud.say("A train needs at least two stations")
		return null
	for i in stops.size():
		if network.route(stops[i], stops[(i + 1) % stops.size()]).is_empty():
			hud.say("No track from %s to %s" % [network.nodes[stops[i]].station, network.nodes[stops[(i + 1) % stops.size()]].station])
			return null
	var cost: float = Models.ENGINES[engine].cost
	if cash < cost:
		hud.say("This train costs %s" % Hud.money(cost))
		return null
	cash -= cost
	var t := Train.new()
	add_child(t)
	var ends := [network.nodes[stops[0]].station, network.nodes[stops[-1]].station]
	t.setup("%d. %s to %s" % [_next_number, ends[0].replace(" Station", ""), ends[1].replace(" Station", "")], network, economy, stops, engine)
	_next_number += 1
	_welcome(t)
	_works += 1
	sound.play("cash")
	return t


func _welcome(t: Train) -> void:
	t.delivered.connect(_on_delivered)
	t.left.connect(func(): sound.train_left(t))
	t.arrived.connect(func(): sound.train_arrived(t))
	trains.append(t)


func year() -> int:
	return 1880 + int(day / 365.0)


func pick_engine(kind: String) -> void:
	if Models.ENGINES[kind].year > year():
		hud.say("The %s arrives in %d" % [Models.ENGINES[kind].title, Models.ENGINES[kind].year])
	else:
		engine = kind
	hud.show_engines(tool == "train", year(), engine)
	_show_price()


func _show_price() -> void:
	hud.confirm.text = "Buy train  %s" % Hud.money(Models.ENGINES[engine].cost)


func sell_train(t: Train) -> void:
	if not t in trains:
		return
	cash += t.spec.cost * RESALE
	_works += 1
	sound.play("cash")
	if rig.follow == t:
		rig.follow = null
	trains.erase(t)
	t.queue_free()
	hud.selected = null
	hud.show_trains(trains)
	hud.say("Sold for %s" % Hud.money(t.spec.cost * RESALE))


## Trade in the old engine for a new one; the train keeps its route and its load.
func swap_engine(t: Train, kind: String) -> bool:
	var cost: float = Models.ENGINES[kind].cost - t.spec.cost * RESALE
	if kind == t.engine or Models.ENGINES[kind].year > year():
		return false
	if cash < cost:
		hud.say("The exchange costs %s" % Hud.money(cost))
		return false
	cash -= cost
	_works += 1
	sound.play("cash")
	t.set_engine(kind)
	hud.say("%s now has a %s" % [t.title, Models.ENGINES[kind].title])
	return true


func _on_delivered(amount: float, at: Vector3, text: String) -> void:
	cash += amount
	if speed <= 3.0 or at.distance_to(rig.focus) < 400.0:
		sound.play("cash", -5.0)
	var l := _label("+%s\n%s" % [Hud.money(amount), text], at + Vector3(0, 30, 0), 30, Color(0.65, 1.0, 0.6))
	var tw := create_tween()
	tw.tween_property(l, "position:y", at.y + 60, 3.0)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 3.0).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(l, "outline_modulate:a", 0.0, 3.0)
	tw.tween_callback(l.queue_free)


func _in_use(edge: int) -> bool:
	# A train needs this edge if taking it away leaves any of its legs without a route.
	var e: Dictionary = network.edges[edge]
	network.edges.erase(edge)
	var used := false
	for t in trains:
		for i in t.stops.size():
			if network.route(t.stops[i], t.stops[(i + 1) % t.stops.size()]).is_empty():
				used = true
	network.edges[edge] = e
	return used


func remove_at(pos: Vector3) -> void:
	var id := network.nearest_node(pos, 25.0, true)
	if id >= 0:
		for t in trains:
			if id in t.stops:
				hud.say("%s still stops here" % t.title)
				return
		network.nodes[id].station = ""
		_station_views[id].queue_free()
		_station_views.erase(id)
		cash += STATION_COST * 0.25
		_works += 1
		sound.play("remove")
		if network.edges_of(id).is_empty():
			network.nodes.erase(id)
		return
	var on := network.nearest_track(pos, 16.0)
	if on.is_empty():
		return
	if _in_use(on.edge):
		hud.say("A train needs this track")
		return
	var e: Dictionary = network.edges[on.edge]
	cash += e.cost * 0.25
	_works += 1
	sound.play("remove")
	network.edges.erase(on.edge)
	_track_views[on.edge].queue_free()
	_track_views.erase(on.edge)
	for n in [e.a, e.b]:
		if network.nodes[n].station == "" and network.edges_of(n).is_empty():
			network.nodes.erase(n)


# --- Input -----------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if menu.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
			menu.back()
		return
	if event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			rig.turn(event.relative)
			_dragged += event.relative.length()
		_mouse_idle = 0.0
		_dirty = true
		hud.cursor.position = event.position + Vector2(20, 14)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			rig.zoom(-1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			rig.zoom(1)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			if event.pressed:
				_dragged = 0.0
			elif _dragged < 6.0:
				_cancel()
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var hit: Variant = mouse_ground(event.position)
			if hit != null:
				_click(hit)
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1: pick_tool("station")
			KEY_2: pick_tool("track")
			KEY_3: pick_tool("train")
			KEY_4: pick_tool("remove")
			KEY_SPACE: set_speed(1.0 if speed == 0.0 else 0.0)
			KEY_ENTER: _confirm_train()
			KEY_ESCAPE:
				if tool == "":
					menu.open()
				else:
					_cancel()
			KEY_F5: save_game(save_name if save_name != "" else "Quick save")
			KEY_F9: menu.open("load")
			KEY_M:
				sound.set_muted(not sound.muted)
				hud.say("Sound off" if sound.muted else "Sound on")
			KEY_F11:
				var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)


func _cancel() -> void:
	if tool == "track" and not _from.is_empty():
		_from = {}
		_plan = {}
		_preview.mesh = null
		hud.cursor.text = ""
	elif tool != "":
		pick_tool(tool)


func mouse_ground(at: Vector2) -> Variant:
	return terrain.raycast(rig.camera.project_ray_origin(at), rig.camera.project_ray_normal(at))


func _click(pos: Vector3) -> void:
	match tool:
		"station":
			place_station(pos)
		"track":
			var snap := _snap(pos)
			if _from.is_empty():
				_from = snap
			elif lay_track(_from, snap):
				_from = {} if snap.has("node") else {pos = snap.pos}
				_preview.mesh = null
				hud.cursor.text = ""
		"train":
			var id := network.nearest_node(pos, 45.0, true)
			if id >= 0 and (_picked.is_empty() or _picked[-1] != id):
				_picked.append(id)
				hud.confirm.visible = _picked.size() >= 2
				_show_price()
				hud.hint.text = "Route: " + ", ".join(_picked.map(func(i): return network.nodes[i].station))
		"remove":
			remove_at(pos)


func _confirm_train() -> void:
	if tool == "train" and _picked.size() >= 2:
		var stops := _picked.duplicate()
		if stops.size() > 2 and stops[0] == stops[-1]:
			stops.pop_back()
		if buy_train(stops):
			pick_tool("train")


func _update_preview() -> void:
	var hit: Variant = mouse_ground(get_viewport().get_mouse_position())
	_marker.visible = hit != null and tool != ""
	if hit == null:
		return
	if tool == "":
		return
	var snap := _snap(hit)
	_marker.position = snap.pos + Vector3(0, 0.6, 0)
	if tool == "station":
		hud.cursor.text = Hud.money(STATION_COST)
	if tool != "track" or _from.is_empty():
		return
	_plan = surveyor.survey(_from.pos, snap.pos)
	if not _plan.has("points"):
		_preview.mesh = null
		hud.cursor.text = _plan.reason
		return
	var ok: bool = _plan.ok and _plan.cost <= cash
	hud.cursor.text = "%s   %d km   steepest %.1f%%%s" % [Hud.money(_plan.cost), _plan.length / 20.0, _plan.grade, "" if _plan.ok else "   " + _plan.reason]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	st.set_color(Color(0.5, 1.0, 0.55, 0.75) if ok else Color(1.0, 0.35, 0.25, 0.75))
	var pts: PackedVector3Array = _plan.points
	var w := clampf(rig.distance * 0.004, 1.5, 9.0)
	for i in pts.size():
		var side := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).cross(Vector3.UP).normalized() * w
		st.add_vertex(pts[i] + side + Vector3.UP)
		st.add_vertex(pts[i] - side + Vector3.UP)
	_preview.mesh = st.commit()


# --- Information -----------------------------------------------------------

func set_overlay(c: int) -> void:
	overlay = c
	for i in hud.overlays.size():
		hud.overlays[i].set_pressed_no_signal(i == c)
	terrain.material.set_shader_parameter("overlay", 0.0 if c < 0 else 1.0)
	_update_overlay()


func _update_overlay() -> void:
	if overlay < 0:
		return
	var img := Image.create(Economy.N, Economy.N, false, Image.FORMAT_RGB8)
	var low := Color(0.10, 0.16, 0.38)
	var mid := Color(0.20, 0.62, 0.45)
	var high := Color(0.98, 0.78, 0.22)
	for i in Economy.N * Economy.N:
		var f := clampf(economy.price[overlay][i] / (Economy.BASE_PRICE[overlay] * 1.5), 0, 1)
		img.set_pixel(i % Economy.N, i / Economy.N, low.lerp(mid, f * 2) if f < 0.5 else mid.lerp(high, f * 2 - 1))
	_price_tex = ImageTexture.create_from_image(img)
	terrain.material.set_shader_parameter("price_map", _price_tex)


func date_text() -> String:
	return "%s %d" % [MONTHS[mini(11, int(fposmod(day, 365.0) / 30.42))], year()]


func _update_hud() -> void:
	hud.cash.text = Hud.money(cash)
	hud.debt.text = "Bonds %s" % Hud.money(debt)
	hud.date.text = date_text()
	hud.year = year()
	hud.show_trains(trains)
	if year() != _last_year:
		_last_year = year()
		for e: Dictionary in Models.ENGINES.values():
			if e.year == _last_year and e.year > 1880:
				hud.say("New engine on sale: %s" % e.title)
		hud.show_engines(tool == "train", year(), engine)
	_update_overlay()
	_describe_place()


func _describe_place() -> void:
	var hit: Variant = mouse_ground(get_viewport().get_mouse_position())
	hud.place_panel.visible = hit != null
	if hit == null:
		return
	var title := "Open country"
	var cells := PackedInt32Array([Economy.cell_of(hit.x, hit.z)])
	var extra := ""
	var id := network.nearest_node(hit, 40.0, true)
	if id >= 0:
		title = network.nodes[id].station
		cells = network.nodes[id].cells
	else:
		var nearest := 150.0
		for c in economy.cities:
			var d := Vector2(c.x - hit.x, c.z - hit.z).length()
			if d < nearest:
				nearest = d
				title = c.name
				cells = PackedInt32Array([c.cell])
				extra = "Population %d. Buys coal and steel." % c.pop
		for i in economy.industries:
			if Vector2(i.x - hit.x, i.z - hit.z).length() < 80:
				title = i.name
				cells = PackedInt32Array([i.cell])
				extra = "Turns coal and iron ore into steel." if i.kind == "steel_mill" else "Digs %.0f carloads a month." % (i.rate * 30)
	var body := "[table=3][cell][color=#a8a49c]Cargo[/color][/cell][cell][color=#a8a49c]   Price[/color][/cell][cell][color=#a8a49c]   Waiting[/color][/cell]"
	for c in Economy.CARGO_COUNT:
		body += "[cell]%s[/cell][cell]   %s[/cell][cell]   %.0f cars[/cell]" % [Economy.CARGO_NAMES[c], Hud.money(economy.sell_price(c, cells)), economy.available(c, cells)]
	hud.place_title.text = title
	hud.place_body.text = body + "[/table]" + ("\n" + extra if extra else "")
