extends SceneTree
## godot --headless --path . -s tests/test_rail.gd

var failures := 0

func check(ok: bool, what: String) -> void:
	print("PASS  " if ok else "FAIL  ", what)
	if not ok:
		failures += 1

func _init() -> void:
	var t := Terrain.new()
	var s := Surveyor.new()
	s.setup(t)
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/places.json"))
	var at := {}
	for p in d.cities + d.industries:
		at[p.name] = t.on_ground(p.x, p.z)
	for pair in [["Denver", "Boulder"], ["Denver", "Colorado Springs"], ["Colorado Springs", "Pueblo"],
			["Canon City Coal Mine", "Pueblo Steel Works"], ["Leadville Iron Mine", "Pueblo Steel Works"], ["Orient Iron Mine", "Pueblo Steel Works"], ["Leadville", "Denver"]]:
		var us := Time.get_ticks_usec()
		var r := s.survey(at[pair[0]], at[pair[1]])
		check(r.ok and r.points[0] == at[pair[0]], "%s: %s len %d grade %.1f%% cost $%d (%d ms)" % [pair, r.reason, r.length, r.grade, r.cost, (Time.get_ticks_usec() - us) / 1000])
	check(not s.survey(at.Denver, at.Denver + Vector3(5, 0, 0)).ok, "very short track is refused")
	var n := RailNetwork.new()
	var a := n.add_node(Vector3.ZERO, "A")
	var b := n.add_node(Vector3(100, 0, 0), "B")
	var pts := PackedVector3Array()
	for i in 26:
		pts.append(Vector3(i * 4, 0, 0))
	var e := n.add_edge(a, b, pts, 1000)
	check(n.route(b, a)[0] == Vector3(100, 0, 0), "route runs in the direction of travel")
	var m := n.split(e, 10, "M")
	check(n.route(a, b).size() == 26, "splitting track keeps the route intact")
	check(n.route(a, m).size() == 11 and n.edges.size() == 2, "route to a new mid-track station")
	check(n.route(a, n.add_node(Vector3(0, 0, 900))).is_empty(), "unconnected stations have no route")
	t.free()
	print("FAILURES: ", failures)
	quit(failures)
