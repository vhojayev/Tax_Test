class_name SaveFile
extends RefCounted
## Saved games on disk. Each file holds a short summary for the list, then the whole game.

const VERSION := 1
const MAGIC := "FrontRangeSave"
const AUTOSAVES := 3

static var folder := "user://saves"


static func path_of(name: String) -> String:
	return "%s/%s.save" % [folder, name.validate_filename()]


## Returns "" or a reason it failed. The old file stays until the new one is complete.
static func write(name: String, summary: Dictionary, state: Dictionary) -> String:
	DirAccess.make_dir_recursive_absolute(folder)
	var path := path_of(name)
	var f := FileAccess.open_compressed(path + ".new", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return error_string(FileAccess.get_open_error())
	var body := var_to_bytes(state)
	f.store_var({magic = MAGIC, version = VERSION, name = name, time = Time.get_unix_time_from_system(), check = _hash(body)}.merged(summary))
	f.store_var(body)
	var bad := f.get_error()
	f.close()
	if bad != OK or read(path + ".new").is_empty():
		DirAccess.remove_absolute(path + ".new")
		return "the disk may be full"
	var err := DirAccess.rename_absolute(path + ".new", path)
	return "" if err == OK else error_string(err)


static func _hash(body: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_MD5)
	h.update(body)
	return h.finish().hex_encode()


static func _open(path: String) -> FileAccess:
	return FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)


static func _summary(f: FileAccess) -> Dictionary:
	if f == null:
		return {}
	var v: Variant = f.get_var()
	if v is Dictionary and v.get("magic") == MAGIC and v.get("version", 99) <= VERSION:
		return v
	return {}


## The saved state, or empty when the file is damaged or from a newer game.
static func read(path: String) -> Dictionary:
	var f := _open(path)
	var s := _summary(f)
	if s.is_empty():
		return {}
	var body: Variant = f.get_var()
	if not body is PackedByteArray or _hash(body) != s.get("check"):
		return {}
	var v: Variant = bytes_to_var(body)
	return v if v is Dictionary and v.has("nodes") and v.has("trains") else {}


## Summaries of all saved games, newest first, each with its path.
static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for file in DirAccess.get_files_at(folder) if DirAccess.dir_exists_absolute(folder) else PackedStringArray():
		if not file.ends_with(".save"):
			continue
		var s := _summary(_open(folder + "/" + file))
		if not s.is_empty():
			s.path = folder + "/" + file
			out.append(s)
	out.sort_custom(func(a, b): return a.time > b.time)
	return out


static func erase(path: String) -> void:
	DirAccess.remove_absolute(path)


## The autosave to use next: a free one, else the oldest.
static func next_autosave() -> String:
	var used := {}
	for s in list():
		used[s.name] = s.time
	var best := "Autosave 1"
	for i in range(1, AUTOSAVES + 1):
		var n := "Autosave %d" % i
		if not used.has(n):
			return n
		if used[n] < used.get(best, INF):
			best = n
	return best
