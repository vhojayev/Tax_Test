class_name Sound
extends Node
## Everything the player hears. Trains and industries sound from where they stand;
## the countryside and the towns fade in and out with the camera.

const FILES := ["engine", "idle", "wheels", "mill", "mine", "prairie", "mountain", "town",
	"whistle", "whistle_low", "brake", "bell", "track", "station", "cash", "remove", "click"]
const LOOPS := ["engine", "idle", "wheels", "mill", "mine", "prairie", "mountain", "town"]
const SETTINGS := "user://settings.cfg"
const VOICES := 6            ## trains that can be heard at once

## Player settings, 0 to 1.
var volume := {effects = 0.8, nature = 0.7}
var muted := false
var game: Game
var _streams := {}
var _nature := {}            ## name -> AudioStreamPlayer
var _ui: Array[AudioStreamPlayer] = []
var _voices: Array[Dictionary] = []   ## {train, engine, idle, wheels}
var _works: Array[AudioStreamPlayer3D] = []
var _last_cash := -1000


func _ready() -> void:
	for bus in ["Effects", "Nature"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	if AudioServer.get_bus_effect_count(0) == 0:
		var guard := AudioEffectHardLimiter.new()   # many trains at once must not distort
		guard.ceiling_db = -1.0
		AudioServer.add_bus_effect(0, guard)
	for f: String in FILES:
		var stream: AudioStreamOggVorbis = load("res://sounds/%s.ogg" % f)
		stream.loop = f in LOOPS
		_streams[f] = stream
	for f in ["prairie", "mountain", "town"]:
		var p := AudioStreamPlayer.new()
		p.stream = _streams[f]
		p.bus = "Nature"
		p.volume_db = -80
		add_child(p)
		p.play()
		_nature[f] = p
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "Effects"
		add_child(p)
		_ui.append(p)
	for i in VOICES:
		var v := {train = null}
		for f in ["engine", "idle", "wheels"]:
			v[f] = _player(f, 38.0, 900.0)
		_voices.append(v)
	for i in game.economy.industries:
		var mill: bool = i.kind == "steel_mill"
		var p := _player("mill" if mill else "mine", 70.0 if mill else 38.0, 1100.0 if mill else 600.0)
		p.position = game.terrain.on_ground(i.x, i.z) + Vector3(0, 15, 0)
		p.play(randf() * 8.0)
		_works.append(p)
	load_settings()


func _player(file: String, size: float, reach: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.stream = _streams[file]
	p.bus = "Effects"
	p.unit_size = size
	p.max_distance = reach
	p.max_db = 0.0
	p.panning_strength = 0.6
	p.attenuation_filter_cutoff_hz = 7000
	add_child(p)
	return p


## A sound of the interface, the same wherever the camera is.
func play(file: String, db := 0.0) -> void:
	if file == "cash":   # many trains can arrive together
		if Time.get_ticks_msec() - _last_cash < 700:
			return
		_last_cash = Time.get_ticks_msec()
	for p in _ui:
		if not p.playing:
			p.stream = _streams[file]
			p.volume_db = db
			p.play()
			return


## A single sound from a place on the map. Skipped when too far away to be heard.
func play_at(file: String, at: Vector3, pitch := 1.0, db := 0.0) -> void:
	var eye := get_viewport().get_camera_3d()
	if eye == null or eye.global_position.distance_to(at) > 1100.0:
		return
	var p := _player(file, 80.0, 1100.0)
	p.position = at
	p.pitch_scale = pitch
	p.volume_db = db
	p.finished.connect(p.queue_free)
	p.play()


func train_left(t: Train) -> void:
	# Whistling at every stop is charming at normal speed and maddening at 8x.
	if game.speed > 3.0:
		return
	play_at(t.spec.whistle[0], t.head(), t.spec.whistle[1])


func train_arrived(t: Train) -> void:
	if game.speed <= 3.0:
		play_at("brake", t.head())
		play_at("bell", t.head(), 1.0, -4.0)


func _process(dt: float) -> void:
	var eye := game.rig.camera.global_position
	var running := game.speed > 0.0 and not game.menu.visible
	_hear_trains(eye, running)
	for p in _works:
		p.stream_paused = not running
	var height := eye.y - game.terrain.height_at(eye.x, eye.z)
	var low := 1.0 - smoothstep(60.0, 900.0, height)
	var alpine := smoothstep(45.0, 95.0, game.terrain.height_at(eye.x, eye.z)) if low > 0.0 else 1.0
	alpine = maxf(alpine, 1.0 - low)   # high above the map there is only wind
	var town := 0.0
	for c in game.economy.cities:
		var d := Vector2(c.x - eye.x, c.z - eye.z).length()
		var radius: float = 56.0 + sqrt(c.pop) * 0.78
		town = maxf(town, (1.0 - smoothstep(radius * 0.7, radius + 170.0, d)) * clampf(sqrt(c.pop / 9000.0), 0.35, 1.0))
	town *= 1.0 - smoothstep(40.0, 260.0, height)
	var want := {prairie = (1.0 - alpine) * (1.0 - town * 0.6), mountain = alpine * lerpf(0.45, 1.0, low), town = town}
	for f in want:
		var p: AudioStreamPlayer = _nature[f]
		var now := db_to_linear(p.volume_db)
		p.volume_db = linear_to_db(maxf(0.0001, lerpf(now, want[f], 1.0 - exp(-dt * 2.5))))


## Give the few voices to the trains nearest the camera.
func _hear_trains(eye: Vector3, running: bool) -> void:
	var near: Array = game.trains.filter(func(t: Train): return not t.stuck and eye.distance_to(t.head()) < 900.0)
	near.sort_custom(func(a: Train, b: Train): return eye.distance_squared_to(a.head()) < eye.distance_squared_to(b.head()))
	near.resize(mini(near.size(), VOICES))
	for v in _voices:
		if v.train != null and (not is_instance_valid(v.train) or v.train not in near):
			v.train = null
			for f in ["engine", "idle", "wheels"]:
				v[f].stop()
	for t: Train in near:
		if _voices.any(func(v): return v.train == t):
			continue
		for v in _voices:
			if v.train == null:
				v.train = t
				for f in ["engine", "idle", "wheels"]:
					v[f].play(randf() * 6.0)   # so that two engines never beat in step
				break
	for v in _voices:
		if v.train == null:
			continue
		var t: Train = v.train
		var pace: float = clampf(t.speed / t.spec.speed, 0.0, 1.0) if t.wait <= 0.0 else 0.0
		# Hard work on a hill: slow, heavy beats.
		var labour: float = clampf(1.0 - pace, 0.0, 1.0) if pace > 0.0 else 0.0
		for f in ["engine", "idle", "wheels"]:
			v[f].stream_paused = not running
			v[f].global_position = t.head()
		v.wheels.global_position = t.middle()
		v.engine.pitch_scale = t.spec.chuff * (0.55 + 0.6 * pace) * (1.15 if game.speed > 1.0 else 1.0)
		v.engine.volume_db = linear_to_db(maxf(0.0001, minf(1.0, pace * 6.0) * (0.75 + 0.25 * labour)))
		v.wheels.pitch_scale = 0.6 + 0.6 * pace
		v.wheels.volume_db = linear_to_db(maxf(0.0001, pace * (0.8 if t.cars.size() else 0.4)))
		v.idle.volume_db = linear_to_db(lerpf(1.0, 0.15, minf(1.0, pace * 4.0)))


# --- Settings --------------------------------------------------------------

func set_volume(kind: String, v: float) -> void:
	volume[kind] = v
	_apply()
	save_settings()


func set_muted(on: bool) -> void:
	muted = on
	_apply()
	save_settings()


func _apply() -> void:
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Effects"), volume.effects * 2.8)
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index("Nature"), volume.nature * 1.8)
	AudioServer.set_bus_mute(0, muted)


func load_settings() -> void:
	var f := ConfigFile.new()
	if f.load(SETTINGS) == OK:
		for k in volume:
			volume[k] = clampf(float(f.get_value("sound", k, volume[k])), 0.0, 1.0)
		muted = bool(f.get_value("sound", "muted", false))
	_apply()


func save_settings() -> void:
	var f := ConfigFile.new()
	f.load(SETTINGS)
	for k in volume:
		f.set_value("sound", k, volume[k])
	f.set_value("sound", "muted", muted)
	f.save(SETTINGS)


func _exit_tree() -> void:
	for p in get_children():
		p.stop()
