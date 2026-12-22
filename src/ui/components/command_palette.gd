extends Control
## Global Ctrl+K command palette.

const UIKit = preload("res://src/ui/uikit.gd")

var _input: LineEdit
var _list: VBoxContainer
var _items: Array = []
var _filtered: Array = []

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, 0.45)
	UIKit.full_rect(bg)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	bg.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: hide_palette())
	add_child(bg)
	var panel := UIKit.panel(UIKit.C_CARD, 14, UIKit.C_LINE, 1, 18, 14)
	panel.custom_minimum_size = Vector2(560, 420)
	panel.position = Vector2(0, 0)
	# center via anchors handled by parent; set size only
	add_child(panel)
	var box := UIKit.vbox(8)
	panel.add_child(box)
	_input = UIKit.field("Search commands, beds, plants…")
	box.add_child(_input)
	var scroll := UIKit.scroll_box()
	scroll.custom_minimum_size = Vector2(520, 360)
	box.add_child(scroll)
	_list = UIKit.vbox(4)
	scroll.add_child(_list)
	_input.text_changed.connect(_filter)
	_rebuild_items()

func show_palette() -> void:
	visible = true
	_input.text = ""
	_filter("")
	_input.grab_focus()

func hide_palette() -> void:
	visible = false

func _rebuild_items() -> void:
	_items.clear()
	# Navigation
	for kv in [["today","Today"],["almanac","Almanac"],["studio","Studio"],["journal","Journal & Library"]]:
		_items.append({"label": "Go to " + kv[1], "action": func(): Grow.set_screen(kv[0]); hide_palette()})
	# Theme
	_items.append({"label": "Toggle theme (dark/daylight)", "action": func():
		var next := "daylight" if Grow.prefs.get("theme_id","dark") == "dark" else "dark"
		Grow.set_theme(next)
		hide_palette()})
	# Beds
	for b in Grow.project.get("beds", []):
		var bid := str(b.get("id",""))
		var bname := str(b.get("name", bid))
		_items.append({"label": "Bed: " + bname, "action": func():
			Grow.set_selection(bid, "bed"); Grow.set_screen("studio"); hide_palette()})
	# Plants
	for p in Grow.pack_plants():
		var pid := str(p.get("id",""))
		var pname := str(p.get("common_name", pid))
		_items.append({"label": "Plant: " + pname, "action": func(): Grow.set_screen("almanac"); hide_palette()})
	# Location search
	_items.append({"label": "Location search", "action": func():
		# toggle location dialog handled by main; just switch to today
		hide_palette()})
	# Export
	_items.append({"label": "Export…", "action": func(): hide_palette()})

func _filter(text: String) -> void:
	_filtered.clear()
	var q := text.strip_edges().to_lower()
	for it in _items:
		if q == "" or str(it["label"]).to_lower().find(q) >= 0:
			_filtered.append(it)
	_render()

func _render() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	for it in _filtered:
		var b := UIKit.compact_button(str(it["label"]), false, true, 500, 11)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var act: Callable = it["action"]
		b.pressed.connect(act)
		_list.add_child(b)