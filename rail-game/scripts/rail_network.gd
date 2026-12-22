class_name RailNetwork
extends RefCounted
## Track as a graph: nodes are junctions, track ends and stations; edges carry points.

const CATCH := 140.0   ## how far a station reaches for cargo

var nodes := {}        ## id -> {pos, station: name or ""}
var edges := {}        ## id -> {a, b, points, length, cost}
var _next := 1


func to_save() -> Dictionary:
	var n := {}
	for id in nodes:
		n[id] = {pos = nodes[id].pos, station = nodes[id].station}
	return {nodes = n, edges = edges.duplicate(true), next = _next}


func restore(d: Dictionary) -> void:
	nodes = d.nodes
	for id in nodes:
		var p: Vector3 = nodes[id].pos
		nodes[id].cells = Economy.cells_near(p.x, p.z, CATCH)
	edges = d.edges
	_next = d.next


func add_node(pos: Vector3, station := "") -> int:
	var id := _next
	_next += 1
	nodes[id] = {pos = pos, station = station, cells = Economy.cells_near(pos.x, pos.z, CATCH)}
	return id


func add_edge(a: int, b: int, points: PackedVector3Array, cost := 0.0) -> int:
	var length := 0.0
	for i in range(1, points.size()):
		length += points[i].distance_to(points[i - 1])
	var id := _next
	_next += 1
	edges[id] = {a = a, b = b, points = points, length = length, cost = cost}
	return id


func nearest_node(pos: Vector3, radius: float, stations_only := false) -> int:
	var best := -1
	var best_d := radius
	for id in nodes:
		if stations_only and nodes[id].station == "":
			continue
		var d := Vector2(nodes[id].pos.x - pos.x, nodes[id].pos.z - pos.z).length()
		if d < best_d:
			best_d = d
			best = id
	return best


## Nearest interior track point: {edge, index} or empty.
func nearest_track(pos: Vector3, radius: float) -> Dictionary:
	var best := {}
	var best_d := radius
	for id in edges:
		var pts: PackedVector3Array = edges[id].points
		for i in range(1, pts.size() - 1):
			var d := Vector2(pts[i].x - pos.x, pts[i].z - pos.z).length()
			if d < best_d:
				best_d = d
				best = {edge = id, index = i}
	return best


## Put a node in the middle of existing track. Returns the node.
func split(edge: int, index: int, station := "") -> int:
	var e: Dictionary = edges[edge]
	var share: float = float(index) / (e.points.size() - 1)
	var node := add_node(e.points[index], station)
	add_edge(e.a, node, e.points.slice(0, index + 1), e.cost * share)
	add_edge(node, e.b, e.points.slice(index), e.cost * (1.0 - share))
	edges.erase(edge)
	return node


func edges_of(node: int) -> Array:
	return edges.keys().filter(func(id): return edges[id].a == node or edges[id].b == node)


## Shortest way along the track, as points. Empty when not connected.
func route(from: int, to: int) -> PackedVector3Array:
	var links := {}
	for id in edges:
		var e: Dictionary = edges[id]
		links.get_or_add(e.a, []).append([e.b, id])
		links.get_or_add(e.b, []).append([e.a, id])
	var dist := {from: 0.0}
	var via := {}
	var open := [from]
	while not open.is_empty():
		var at: int = open[0]
		for n in open:
			if dist[n] < dist[at]:
				at = n
		open.erase(at)
		if at == to:
			break
		for link in links.get(at, []):
			var d: float = dist[at] + edges[link[1]].length
			if d < dist.get(link[0], INF):
				dist[link[0]] = d
				via[link[0]] = [at, link[1]]
				if link[0] not in open:
					open.append(link[0])
	var out := PackedVector3Array()
	if from == to or not via.has(to):
		return out
	var legs := []
	var at := to
	while at != from:
		legs.push_front([via[at][0], via[at][1]])
		at = via[at][0]
	for leg in legs:
		var pts: PackedVector3Array = edges[leg[1]].points.duplicate()
		if edges[leg[1]].a != leg[0]:
			pts.reverse()
		out.append_array(pts if out.is_empty() else pts.slice(1))
	return out
