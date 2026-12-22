class_name Hud
extends CanvasLayer
## All interface. Emits what the player asked for; main.gd decides what happens.

signal tool_picked(tool: String)
signal speed_picked(speed: float)
signal overlay_picked(cargo: int)
signal train_confirmed
signal train_clicked(train: Train)
signal bond_pressed(issue: bool)
signal quality_toggled
signal train_sold(train: Train)
signal engine_swapped(train: Train, kind: String)
signal engine_picked(kind: String)
signal menu_pressed
signal clicked

const GOLD := Color(0.90, 0.72, 0.40)
const DIM := Color(0.68, 0.66, 0.62)

var cash := Label.new()
var date := Label.new()
var debt := Label.new()
var hint := Label.new()
var toast := Label.new()
var place_title := Label.new()
var place_body := RichTextLabel.new()
var place_panel: PanelContainer
var cursor := Label.new()
var train_list := VBoxContainer.new()
var confirm := Button.new()
var tools := {}
var overlays: Array[Button] = []
var speeds := {}
var year := 1880
var selected: Train = null
var engines := {}
var engine_row := HBoxContainer.new()
var train_scroll := ScrollContainer.new()
var orders := HBoxContainer.new()
var swap := MenuButton.new()
var sell := Button.new()
var _toast_left := 0.0
var _shown: Array[Train] = []


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _theme()
	add_child(root)

	var top := _panel(root, Control.PRESET_TOP_WIDE)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 22)
	top.add_child(bar)
	cash.add_theme_font_size_override("font_size", 24)
	cash.add_theme_color_override("font_color", GOLD)
	cash.custom_minimum_size.x = 150
	bar.add_child(cash)
	debt.add_theme_color_override("font_color", DIM)
	bar.add_child(debt)
	for issue in [true, false]:
		var b := _button("Issue bond" if issue else "Repay bond", bar)
		b.tooltip_text = "Borrow $100,000 at 8% a year" if issue else "Pay back $100,000"
		b.pressed.connect(func(): bond_pressed.emit(issue))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(gap)
	date.add_theme_font_size_override("font_size", 20)
	bar.add_child(date)
	var sp := HBoxContainer.new()
	bar.add_child(sp)
	for v in [0.0, 1.0, 3.0, 8.0]:
		var b := _button("Pause" if v == 0.0 else "%dx" % v, sp, true)
		b.pressed.connect(func(): speed_picked.emit(v))
		speeds[v] = b
	_button("Graphics", bar).pressed.connect(func(): quality_toggled.emit())
	_button("Menu", bar).pressed.connect(func(): menu_pressed.emit())

	var bottom := _panel(root, Control.PRESET_CENTER_BOTTOM)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.offset_bottom = -14
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var col := VBoxContainer.new()
	bottom.add_child(col)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", DIM)
	col.add_child(hint)
	engine_row.alignment = BoxContainer.ALIGNMENT_CENTER
	engine_row.add_theme_constant_override("separation", 8)
	engine_row.visible = false
	col.add_child(engine_row)
	for kind in Models.ENGINES:
		_engine_card(kind)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)
	for t in [["station", "1  Station"], ["track", "2  Track"], ["train", "3  Train"], ["remove", "4  Remove"]]:
		var b := _button(t[1], row, true)
		b.custom_minimum_size = Vector2(120, 44)
		b.pressed.connect(func(): tool_picked.emit(t[0]))
		tools[t[0]] = b
	confirm.text = "Buy train"
	confirm.custom_minimum_size = Vector2(150, 44)
	confirm.focus_mode = Control.FOCUS_NONE
	confirm.add_theme_color_override("font_color", GOLD)
	confirm.pressed.connect(func(): train_confirmed.emit())
	confirm.visible = false
	row.add_child(confirm)
	var line := VSeparator.new()
	row.add_child(line)
	var l := Label.new()
	l.text = "Prices"
	l.add_theme_color_override("font_color", DIM)
	row.add_child(l)
	for c in Economy.CARGO_COUNT:
		var b := _button(Economy.CARGO_NAMES[c], row, true)
		b.custom_minimum_size.y = 44
		b.pressed.connect(func(): overlay_picked.emit(c))
		overlays.append(b)

	place_panel = _panel(root, Control.PRESET_TOP_LEFT)
	place_panel.position = Vector2(14, 72)
	place_panel.custom_minimum_size.x = 330
	var pv := VBoxContainer.new()
	place_panel.add_child(pv)
	place_title.add_theme_font_size_override("font_size", 20)
	place_title.add_theme_color_override("font_color", GOLD)
	pv.add_child(place_title)
	place_body.bbcode_enabled = true
	place_body.fit_content = true
	place_body.custom_minimum_size.x = 306
	place_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pv.add_child(place_body)
	place_panel.visible = false

	var right := _panel(root, Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right.offset_right = -14
	right.offset_top = 72
	right.custom_minimum_size.x = 300
	var rv := VBoxContainer.new()
	right.add_child(rv)
	var rt := Label.new()
	rt.text = "Trains"
	rt.add_theme_font_size_override("font_size", 20)
	rt.add_theme_color_override("font_color", GOLD)
	rv.add_child(rt)
	train_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	train_scroll.add_child(train_list)
	train_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_child(train_scroll)
	orders.visible = false
	rv.add_child(orders)
	swap.text = "Change engine"
	swap.flat = false
	swap.focus_mode = Control.FOCUS_NONE
	swap.about_to_popup.connect(_fill_swap)
	swap.get_popup().index_pressed.connect(func(i: int): engine_swapped.emit(selected, swap.get_popup().get_item_metadata(i)))
	orders.add_child(swap)
	sell.focus_mode = Control.FOCUS_NONE
	sell.pressed.connect(func(): train_sold.emit(selected))
	orders.add_child(sell)

	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast.offset_top = 84
	toast.add_theme_font_size_override("font_size", 20)
	root.add_child(toast)
	cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(cursor)
	for lab: Label in [toast, cursor]:
		lab.add_theme_constant_override("outline_size", 8)
		lab.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))


func _process(dt: float) -> void:
	_toast_left -= dt
	toast.modulate.a = clampf(_toast_left, 0, 1)


func say(text: String) -> void:
	toast.text = text
	_toast_left = 4.0


static func money(v: float) -> String:
	var t := str(absi(int(v)))
	var out := ""
	while t.length() > 3:
		out = "," + t.right(3) + out
		t = t.left(-3)
	return ("-$" if v <= -1.0 else "$") + t + out


func _engine_card(kind: String) -> void:
	var e: Dictionary = Models.ENGINES[kind]
	var b := _button("", engine_row, true)
	b.custom_minimum_size = Vector2(176, 196)
	b.pressed.connect(func(): engine_picked.emit(kind))
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 1)
	b.add_child(v)
	var picture := TextureRect.new()
	picture.texture = load("res://textures/engines/%s.jpg" % kind)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.custom_minimum_size.y = 100
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(picture)
	var labels: Array[Label] = []
	for text: String in [e.title, "", "%d mph   %d cars" % [roundi(e.speed * 1.0), e.cars], "Hills: %s" % _hills(e.climb)]:
		var l := Label.new()
		l.text = text
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_size_override("font_size", 15 if labels.is_empty() else 14)
		v.add_child(l)
		labels.append(l)
	b.tooltip_text = "%s. Upkeep %s a year." % [e.about, money(e.upkeep * 365)]
	engines[kind] = {button = b, picture = picture, labels = labels}


static func _hills(climb: float) -> String:
	return "excellent" if climb < 5 else ("strong" if climb < 12 else ("fair" if climb < 20 else "weak"))


func show_engines(on: bool, now: int, picked: String) -> void:
	engine_row.visible = on
	for kind in engines:
		var e: Dictionary = Models.ENGINES[kind]
		var card: Dictionary = engines[kind]
		var ready: bool = e.year <= now
		card.button.set_pressed_no_signal(kind == picked)
		card.picture.modulate = Color.WHITE if ready else Color(0.35, 0.35, 0.35)
		card.labels[1].text = money(e.cost) if ready else "From %d" % e.year
		for l: Label in card.labels:
			l.add_theme_color_override("font_color", Color(0.08, 0.06, 0.03) if kind == picked else (Color.WHITE if ready else DIM))


func _fill_swap() -> void:
	var menu := swap.get_popup()
	menu.clear()
	for kind in Models.ENGINES:
		var e: Dictionary = Models.ENGINES[kind]
		if selected == null or kind == selected.engine or e.year > year:
			continue
		var cost: float = e.cost - selected.spec.cost * Game.RESALE
		menu.add_item("%s   %s" % [e.title, money(cost) if cost >= 0 else "get " + money(-cost)])
		menu.set_item_metadata(menu.item_count - 1, kind)


func show_trains(trains: Array[Train]) -> void:
	if _shown != trains or train_list.get_child_count() == 0:
		_shown = trains.duplicate()
		for c in train_list.get_children():
			train_list.remove_child(c)
			c.queue_free()
		for t in trains:
			var b := _button("", train_list, true)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(func():
				selected = t
				train_clicked.emit(t)
				show_trains(_shown))
		if trains.is_empty():
			var l := Label.new()
			l.text = "None yet"
			l.add_theme_color_override("font_color", DIM)
			train_list.add_child(l)
	for i in trains.size():
		var t := trains[i]
		var b: Button = train_list.get_child(i)
		b.text = "%s\n%s, %s   Profit %s" % [t.title, t.spec.title.get_slice(" ", 0), t.status().to_lower(), money(t.earned - t.spent)]
		b.set_pressed_no_signal(t == selected)
	train_scroll.custom_minimum_size = Vector2(train_list.get_combined_minimum_size().x + 10, minf(train_list.get_combined_minimum_size().y, get_viewport().get_visible_rect().size.y - 420.0))
	orders.visible = selected != null
	if selected:
		sell.text = "Sell  %s" % money(selected.spec.cost * Game.RESALE)


func _panel(root: Control, preset: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.set_anchors_preset(preset)
	root.add_child(p)
	return p


func _button(text: String, parent: Control, toggle := false) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func(): clicked.emit())
	parent.add_child(b)
	return b


func _theme() -> Theme:
	var th := Theme.new()
	th.default_font_size = 16
	var box := func(c: Color, pad: int) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = c
		s.set_corner_radius_all(4)
		s.content_margin_left = pad
		s.content_margin_right = pad
		s.content_margin_top = pad * 0.6
		s.content_margin_bottom = pad * 0.6
		return s
	th.set_stylebox("panel", "PanelContainer", box.call(Color(0.07, 0.075, 0.08, 0.86), 14))
	th.set_stylebox("normal", "Button", box.call(Color(0.17, 0.175, 0.18, 0.9), 12))
	th.set_stylebox("hover", "Button", box.call(Color(0.25, 0.25, 0.25, 0.95), 12))
	th.set_stylebox("pressed", "Button", box.call(GOLD, 12))
	th.set_stylebox("hover_pressed", "Button", box.call(GOLD.lightened(0.15), 12))
	th.set_color("font_pressed_color", "Button", Color(0.08, 0.06, 0.03))
	th.set_color("font_hover_pressed_color", "Button", Color(0.08, 0.06, 0.03))
	return th
