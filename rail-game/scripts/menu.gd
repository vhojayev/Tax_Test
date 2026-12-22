class_name GameMenu
extends CanvasLayer
## The main menu: continue, save, load, sound, quit. The game stands still while it is open.

signal save_wanted(name: String)
signal load_wanted(path: String)
signal new_wanted
signal quit_wanted

var game: Game
var _pages := {}
var _body := VBoxContainer.new()
var _name := LineEdit.new()
var _sure := ""                  ## the button that waits for a second click


func _ready() -> void:
	layer = 5
	visible = false
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.theme = game.hud._theme()
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	_body.custom_minimum_size.x = 480
	_body.add_theme_constant_override("separation", 10)
	panel.add_child(_body)


func open(page := "main") -> void:
	visible = true
	game.hud.visible = game.started
	_show(page)


func close() -> void:
	visible = false
	game.hud.visible = true


## Esc: back to the first page, then back to the game.
func back() -> void:
	if _pages.get("now", "main") == "main":
		if game.started:
			close()
	else:
		_show("main")


func _show(page: String) -> void:
	_pages.now = page
	_sure = ""
	for c in _body.get_children():
		_body.remove_child(c)
		if c != _name:
			c.queue_free()
	match page:
		"main": _main()
		"save": _save()
		"load": _load()
		"sound": _sound()


func _title(text: String, size := 30) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Hud.GOLD)
	_body.add_child(l)


func _note(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", Hud.DIM)
	_body.add_child(l)


func _button(text: String, action: Callable, parent: Control = _body) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 44
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func():
		game.sound.play("click")
		action.call())
	parent.add_child(b)
	return b


## A button that destroys something asks for a second click.
func _careful(text: String, again: String, action: Callable, parent: Control = _body) -> Button:
	var b := _button(text, func(): pass, parent)
	b.pressed.connect(func():
		if _sure == str(b.get_instance_id()):
			action.call()
		else:
			_sure = str(b.get_instance_id())
			b.text = again)
	return b


func _main() -> void:
	var saves := SaveFile.list()
	_title("Front Range", 40)
	if game.started:
		_button("Back to the game", close)
		_button("Save game", _show.bind("save"))
	else:
		_note("Colorado, 1880")
		if not saves.is_empty():
			_button("Continue   %s, %s" % [saves[0].name, saves[0].date], func(): load_wanted.emit(saves[0].path))
		_button("New game", func():
			game.started = true
			close())
	if not saves.is_empty():
		_button("Load game", _show.bind("load"))
	_button("Sound", _show.bind("sound"))
	if game.started:
		var unsaved: bool = game.unsaved()
		if unsaved:
			_careful("New game", "Unsaved progress will be lost. Start anyway?", func(): new_wanted.emit())
		else:
			_button("New game", func(): new_wanted.emit())
	if not OS.has_feature("web"):
		_button("Quit", func(): quit_wanted.emit())
	else:
		_note("Browser version with simpler graphics. Saves stay in this browser.")


func _save() -> void:
	_title("Save game")
	_name.text = game.save_name if game.save_name != "" else "My railroad"
	_name.max_length = 40
	_name.custom_minimum_size.y = 44
	_body.add_child(_name)
	_name.grab_focus()
	_name.select_all()
	var b := _button("Save", _try_save)
	b.name = "Save"
	if not _name.text_submitted.is_connected(_try_save):
		_name.text_submitted.connect(_try_save)
	_button("Back", back)


func _try_save(_text := "") -> void:
	var n := _name.text.strip_edges()
	if n == "":
		return
	# Writing over some other railroad needs a second click.
	if n != game.save_name and _sure != n and FileAccess.file_exists(SaveFile.path_of(n)):
		_sure = n
		_body.get_node("Save").text = "%s already exists. Replace it?" % n
		return
	save_wanted.emit(n)


func _load() -> void:
	_title("Load game")
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	_body.add_child(scroll)
	var saves := SaveFile.list()
	for s in saves:
		var row := HBoxContainer.new()
		rows.add_child(row)
		var when := Time.get_datetime_string_from_unix_time(int(s.time) + Time.get_time_zone_from_system().bias * 60, true).left(16)
		var text := "%s\n%s   %s   %d %s   saved %s" % [s.name, s.date, Hud.money(s.cash), s.trains, "train" if s.trains == 1 else "trains", when]
		var go := func(): load_wanted.emit(s.path)
		var b := _careful(text, "Unsaved progress will be lost.\nClick again to load %s" % s.name, go, row) if game.started and game.unsaved() else _button(text, go, row)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_careful("Delete", "Sure?", func():
			SaveFile.erase(s.path)
			_show("load"), row)
	if saves.is_empty():
		_note("No saved games")
	scroll.custom_minimum_size.y = minf(420, saves.size() * 68)
	_button("Back", back)


func _sound() -> void:
	_title("Sound")
	for row in [["effects", "Trains and effects"], ["nature", "Countryside and towns"]]:
		var h := HBoxContainer.new()
		_body.add_child(h)
		var l := Label.new()
		l.text = row[1]
		l.custom_minimum_size = Vector2(210, 40)
		h.add_child(l)
		var s := HSlider.new()
		s.max_value = 1.0
		s.step = 0.05
		s.value = game.sound.volume[row[0]]
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		s.focus_mode = Control.FOCUS_NONE
		s.value_changed.connect(func(v: float): game.sound.set_volume(row[0], v))
		h.add_child(s)
	var mute := CheckButton.new()
	mute.text = "Mute everything (M)"
	mute.focus_mode = Control.FOCUS_NONE
	mute.button_pressed = game.sound.muted
	mute.toggled.connect(func(on: bool): game.sound.set_muted(on))
	_body.add_child(mute)
	_button("Back", back)


func _exit_tree() -> void:
	if _name.get_parent() == null:   # only on the save page is it part of the menu
		_name.queue_free()
