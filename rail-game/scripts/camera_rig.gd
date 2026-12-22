class_name CameraRig
extends Node3D
## Strategy camera: WASD or arrows pan, right-drag turns, wheel zooms.

var terrain: Terrain
var camera := Camera3D.new()
var focus := Vector3.ZERO
var distance := 700.0
var yaw := 0.4
var pitch := 0.6
var follow: Train = null
var _want_distance := 700.0


func _ready() -> void:
	camera.fov = 45
	camera.near = 0.5
	camera.far = 9000
	add_child(camera)


func jump(to: Vector3, dist: float) -> void:
	follow = null
	focus = to
	_want_distance = dist
	distance = dist


func zoom(steps: float) -> void:
	_want_distance = clampf(_want_distance * pow(1.16, steps), 16.0, 4200.0)


func turn(rel: Vector2) -> void:
	yaw -= rel.x * 0.005
	pitch = clampf(pitch + rel.y * 0.004, 0.06, 1.5)


var frozen := false            ## while a menu is open, keys belong to the menu

func _process(dt: float) -> void:
	if frozen:
		place()
		return
	var move := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP): move.y -= 1
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN): move.y += 1
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT): move.x -= 1
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT): move.x += 1
	if move != Vector2.ZERO:
		follow = null
		var m := move.normalized().rotated(-yaw) * distance * 0.9 * dt
		focus += Vector3(m.x, 0, m.y)
	if follow:
		focus = follow.head()
	focus.x = clampf(focus.x, -Terrain.HALF, Terrain.HALF)
	focus.z = clampf(focus.z, -Terrain.HALF, Terrain.HALF)
	if not follow:
		focus.y = lerpf(focus.y, terrain.height_at(focus.x, focus.z), minf(1.0, dt * 8.0))
	distance = lerpf(distance, _want_distance, 1.0 - exp(-dt * 10.0))
	place()


func place() -> void:
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	var at := focus + Vector3(0, 2.5, 0) + dir * distance
	at.y = maxf(at.y, terrain.height_at(at.x, at.z) + 3.0)
	camera.position = at
	camera.look_at(focus + Vector3(0, 2.5, 0))
