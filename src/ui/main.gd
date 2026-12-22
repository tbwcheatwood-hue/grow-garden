extends Control
## G.R.O.W. root shell: branded top bar, four workspace tabs, toast, help overlay and shortcuts.
## Views are built in code by their own scripts and share the `Grow` store.

const UIKit = preload("res://src/ui/uikit.gd")
const BrandMark = preload("res://src/ui/brand_mark.gd")
const LocationPicker = preload("res://src/ui/location_picker.gd")
const AIDrawer = preload("res://src/ui/ai_drawer.gd")
const AISettingsDialog = preload("res://src/ui/ai_settings_dialog.gd")

const TOPBAR_H := 74.0
const VIEW_SCRIPTS := {
	"today": "res://src/ui/today_view.gd",
	"almanac": "res://src/ui/almanac_view.gd",
	"studio": "res://src/ui/studio_view.gd",
	"library": "res://src/ui/library_view.gd",
	"journal": "res://src/ui/journal_view.gd",
	"worklist": "res://src/ui/worklist_view.gd",
}
const VIEW_LABELS := [
	{"key": "today", "label": "Today"},
	{"key": "almanac", "label": "Almanac"},
	{"key": "studio", "label": "Studio"},
	{"key": "library", "label": "Library"},
	{"key": "journal", "label": "Journal"},
	{"key": "worklist", "label": "Worklist"},
]

var views: Dictionary = {}
var _tabs: Dictionary = {}
var _topbar: PanelContainer
var _content: Control
var _brand: Control
var _project_btn: Button
var _project_sub: Label
var _location_btn: Button
var _location_dialog: Control
var _undo_btn: Button
var _redo_btn: Button
var _units_btn: Button
var _save_btn: Button
var _demo_tag: PanelContainer
var _demo_label: Label
var _help_btn: Button
var _ai_btn: Button
var _ai_drawer: Control
var _ai_settings: Control

var _project_menu: PopupMenu
var _file_dialog: FileDialog
var _file_dialog_mode := "save"

var _toast: PanelContainer
var _toast_dot: Panel
var _toast_label: Label
var _toast_until := 0

var _help_overlay: Control
var _current_screen := ""

func _ready() -> void:
	set_process(true)
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Today is always the landing screen.
	Grow.screen = "today"
	Grow.prefs["last_screen"] = "today"
	add_child(_make_background())
	_build_topbar()
	_build_content()
	_build_toast()
	_build_help()
	_build_dialogs()
	_location_dialog = LocationPicker.new()
	_location_dialog.visible = false
	add_child(_location_dialog)
	_ai_drawer = AIDrawer.new()
	_ai_drawer.visible = false
	add_child(_ai_drawer)
	_ai_settings = AISettingsDialog.new()
	_ai_settings.visible = false
	add_child(_ai_settings)
	pass
	Grow.screen_changed.connect(_on_screen_changed)
	Grow.project_changed.connect(_on_project_changed)
	Grow.selection_changed.connect(_on_selection_changed)
	Grow.cursor_changed.connect(_on_cursor_changed)
	Grow.prefs_changed.connect(_on_prefs_changed)
	Grow.units_changed.connect(_on_units_changed)
	Grow.toast_requested.connect(_on_toast_requested)
	resized.connect(_layout)
	_layout()
	_show_screen("today", true)
	_update_topbar()
	call_deferred("_layout")

func _make_background() -> Control:
	var bg := ColorRect.new()
	bg.color = UIKit.C_PAPER
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full_rect(bg)
	return bg

# ---------------------------------------------------------------------------
# Top bar
# ---------------------------------------------------------------------------

func _build_topbar() -> void:
	_topbar = PanelContainer.new()
	var sb := UIKit.stylebox(UIKit.C_PANEL, 0, Color(1, 1, 1, 0.06), 0, 0, 0)
	sb.border_width_bottom = 1
	sb.border_color = Color(0.85, 0.65, 0.38, 0.35)
	_topbar.add_theme_stylebox_override("panel", sb)
	add_child(_topbar)

	var margin := UIKit.margin(20, 9, 16, 9)
	_topbar.add_child(margin)
	var row := UIKit.hbox(12)
	margin.add_child(row)

	_brand = BrandMark.new()
	_brand.custom_minimum_size = Vector2(44, 44)
	_brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_brand)
	var brand_box := UIKit.vbox(0)
	brand_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_box.add_child(UIKit.label("G.R.O.W.", 29, UIKit.C_CARD, "display"))
	var sub := UIKit.label("GARDEN RESOURCE AND ORGANIZATION WORKSPACE", 8, UIKit.C_DARK_TEXT_SOFT, "bold")
	brand_box.add_child(sub)
	row.add_child(brand_box)

	row.add_child(_vdivider())

	var project_box := UIKit.vbox(1)
	project_box.custom_minimum_size.x = 230
	project_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_project_btn = UIKit.compact_button("Project  ▾", false, true, 230, 12)
	_project_btn.clip_text = true
	_project_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_project_btn.tooltip_text = "Project menu: open the sample, open a project file, save a copy or reload."
	_project_btn.pressed.connect(_open_project_menu)
	project_box.add_child(_project_btn)
	_project_sub = UIKit.label("SAMPLE BACKYARD", 8, UIKit.C_DARK_TEXT_SOFT, "bold")
	_project_sub.clip_text = true
	project_box.add_child(_project_sub)
	row.add_child(project_box)

	_location_btn = UIKit.compact_button("Location  ▾", false, true, 150, 11)
	_location_btn.tooltip_text = "Search and switch city / microclimate"
	_location_btn.pressed.connect(_toggle_location_dialog)
	row.add_child(_location_btn)

	row.add_child(UIKit.spacer())
	var tabs := UIKit.hbox(4)
	tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for item in VIEW_LABELS:
		var key := str(item["key"])
		var b := UIKit.compact_button(str(item["label"]), false, true, 96 if key != "journal" else 140, 12)
		b.custom_minimum_size.y = 36
		b.tooltip_text = "Open %s (Ctrl+%d)" % [str(item["label"]), VIEW_LABELS.find(item) + 1]
		b.pressed.connect(func() -> void: Grow.set_screen(key))
		tabs.add_child(b)
		_tabs[key] = b
	row.add_child(tabs)
	row.add_child(UIKit.spacer())

	_demo_tag = UIKit.tag("DEMO CLOCK", Color(0.84, 0.64, 0.38, 0.22), UIKit.C_AMBER, 9)
	_demo_label = _demo_tag.get_child(0) as Label
	_demo_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_demo_tag.visible = false
	row.add_child(_demo_tag)

	_undo_btn = UIKit.compact_button("Undo", false, true, 58, 11)
	_undo_btn.tooltip_text = "Undo the last edit (Ctrl+Z)"
	_undo_btn.pressed.connect(func() -> void: Grow.undo())
	row.add_child(_undo_btn)
	_redo_btn = UIKit.compact_button("Redo", false, true, 58, 11)
	_redo_btn.tooltip_text = "Redo (Ctrl+Shift+Z or Ctrl+Y)"
	_redo_btn.pressed.connect(func() -> void: Grow.redo())
	row.add_child(_redo_btn)
	_units_btn = UIKit.compact_button("Units: Imperial", false, true, 116, 11)
	_units_btn.tooltip_text = "Switch display units. Stored geometry and records keep their original units."
	_units_btn.pressed.connect(func() -> void: Grow.set_units("metric" if Grow.units == "imperial" else "imperial"))
	row.add_child(_units_btn)
	_save_btn = UIKit.button("Save", "amber", "sm", 12)
	_save_btn.custom_minimum_size.x = 74
	_save_btn.tooltip_text = "Save the project (Ctrl+S)"
	_save_btn.pressed.connect(func() -> void: Grow.save_project())
	row.add_child(_save_btn)
	_ai_btn = UIKit.compact_button("AI", false, true, 46, 11)
	_ai_btn.tooltip_text = "Open AI advisor (Ctrl+Shift+A)"
	_ai_btn.pressed.connect(func() -> void: _toggle_ai())
	row.add_child(_ai_btn)
	var ai_set_btn := UIKit.compact_button("AI Settings", false, true, 86, 10)
	ai_set_btn.pressed.connect(func() -> void: _toggle_ai_settings())
	row.add_child(ai_set_btn)
	_help_btn = UIKit.compact_button("Help", false, true, 50, 11)
	_help_btn.tooltip_text = "Help, limits and credits (F1)"
	_help_btn.pressed.connect(_toggle_help)
	row.add_child(_help_btn)

func _vdivider() -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(1, 1, 1, 0.11)
	d.custom_minimum_size = Vector2(1, 34)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d

func _build_content() -> void:
	_content = Control.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_content)

func _build_toast() -> void:
	_toast = PanelContainer.new()
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.z_index = 80
	var sb := UIKit.stylebox(Color(0.06, 0.11, 0.09, 0.96), 16, Color(1, 1, 1, 0.14), 1, 16, 10)
	sb.shadow_color = Color(0, 0, 0, 0.28)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 4)
	_toast.add_theme_stylebox_override("panel", sb)
	_toast.visible = false
	add_child(_toast)
	var h := UIKit.hbox(9)
	_toast.add_child(h)
	_toast_dot = Panel.new()
	_toast_dot.custom_minimum_size = Vector2(9, 9)
	_toast_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toast_dot.add_theme_stylebox_override("panel", UIKit.stylebox(UIKit.C_AMBER, 5, Color.TRANSPARENT, 0, 0, 0))
	_toast_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(_toast_dot)
	_toast_label = UIKit.label("", 12, UIKit.C_CARD, "bold")
	h.add_child(_toast_label)

func _build_help() -> void:
	_help_overlay = Control.new()
	_help_overlay.z_index = 120
	_help_overlay.visible = false
	_help_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.full_rect(_help_overlay)
	add_child(_help_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.05, 0.04, 0.66)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.full_rect(dim)
	_help_overlay.add_child(dim)
	var center := CenterContainer.new()
	UIKit.full_rect(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_overlay.add_child(center)
	var card := UIKit.panel(UIKit.C_PAPER, 18, Color(0.85, 0.65, 0.38, 0.55), 1, 30, 24)
	card.custom_minimum_size = Vector2(820, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)
	var box := UIKit.vbox(10)
	card.add_child(box)
	box.add_child(UIKit.section_label("G.R.O.W. · HELP, LIMITS AND CREDITS", UIKit.C_LILAC_DARK))
	box.add_child(UIKit.label("Open it before walking outside.", 30, UIKit.C_INK, "display"))
	box.add_child(UIKit.wrapped_label("G.R.O.W. is an offline-first garden workspace. Today, Almanac, Studio and Journal all read one editable garden project. Nothing here is a site survey, a botanical forecast, a chemical recommendation or an official weather warning.", 13, UIKit.C_INK_SOFT, "regular", 740.0))
	box.add_child(UIKit.divider())
	var cols := UIKit.hbox(26)
	box.add_child(cols)
	var left := UIKit.vbox(6)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(left)
	left.add_child(UIKit.label("How the workspaces link", 13, UIKit.C_INK, "bold"))
	left.add_child(UIKit.wrapped_label("Today cards jump to the real bed, plant, date and weather detail. Studio shares the selected object and date with the almanac. Journal entries keep their own observation time and units.\n\nShortcuts: Ctrl+S save · Ctrl+Z undo · Ctrl+Shift+Z redo · Ctrl+1…4 switch workspace · F1 help · Esc closes this panel. Tab and Shift+Tab move focus; Enter or Space activates the focused control.", 12, UIKit.C_INK_SOFT, "regular", 350.0))
	var right := UIKit.vbox(6)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	right.add_child(UIKit.label("What to trust — and what not to", 13, UIKit.C_INK, "bold"))
	right.add_child(UIKit.wrapped_label("Forecast chips show issue time and age. Sample weather is always labeled and is not a forecast. Historical freeze dates are statistics, not predictions. Growing windows come from cited regional rules; missing data stays unknown. Bloom and bloom-gap results are model estimates. The shade model covers modeled objects only: off-site trees, buildings and clouds are not included.\n\nCredits: original design, code, 3D scene, sample yard and icon. Godot Engine 4.8 (MIT). DM Serif Display and Lato (SIL OFL 1.1). NOAA NCEI and NWS data; UMN Extension and other cited references.", 12, UIKit.C_INK_SOFT, "regular", 350.0))
	var row := UIKit.hbox(8)
	row.add_child(UIKit.spacer())
	var close := UIKit.button("Close help", "primary", "sm", 12)
	close.pressed.connect(_toggle_help)
	row.add_child(close)
	box.add_child(row)

func _build_dialogs() -> void:
	_project_menu = PopupMenu.new()
	_project_menu.add_item("Open fresh sample backyard", 0)
	_project_menu.add_item("Open project file…", 1)
	_project_menu.add_item("Reload saved project", 2)
	_project_menu.add_item("Save a copy as…", 3)
	_project_menu.add_separator()
	_project_menu.add_item("Help, limits and credits", 4)
	_project_menu.id_pressed.connect(_on_project_menu)
	add_child(_project_menu)

	_file_dialog = FileDialog.new()
	_file_dialog.use_native_dialog = false
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.filters = PackedStringArray(["*.grow.json ; G.R.O.W. project"])
	_file_dialog.file_selected.connect(_on_file_dialog_selected)
	_file_dialog.canceled.connect(func() -> void: _file_dialog.hide())
	add_child(_file_dialog)

func _open_project_menu() -> void:
	var p := Vector2i(_project_btn.get_screen_position() + Vector2(0, _project_btn.size.y + 4))
	_project_menu.reset_size()
	_project_menu.popup(Rect2i(p, Vector2i(310, 0)))

func _on_project_menu(id: int) -> void:
	match id:
		0:
			if Grow.dirty:
				Grow.show_toast("warning", "You have unsaved changes. Save or save a copy before opening a fresh sample.")
				return
			Grow.open_sample(true)
			Grow.set_screen("today")
			Grow.show_toast("info", "Opened a fresh sample backyard. Save a copy to keep your changes.")
		1:
			if Grow.dirty:
				Grow.show_toast("warning", "You have unsaved changes. Save a copy before opening another project.")
				return
			_file_dialog_mode = "open"
			_file_dialog.title = "Open a G.R.O.W. project"
			_file_dialog.ok_button_text = "Open project"
			_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
			_file_dialog.current_dir = ProjectSettings.globalize_path("user://projects")
			_file_dialog.current_file = ""
			_file_dialog.popup_centered(Vector2i(860, 580))
		2:
			if Grow.dirty:
				Grow.show_toast("warning", "You have unsaved changes. Save first, then reload from disk.")
				return
			Grow.reload_project()
		3:
			_file_dialog_mode = "save"
			_file_dialog.title = "Save a copy of this garden"
			_file_dialog.ok_button_text = "Save copy"
			_file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
			_file_dialog.current_dir = ProjectSettings.globalize_path("user://projects")
			_file_dialog.current_file = "my-garden.grow.json"
			_file_dialog.popup_centered(Vector2i(860, 580))
		4:
			_toggle_help()

func _on_file_dialog_selected(path: String) -> void:
	if _file_dialog_mode == "open":
		var res: Dictionary = Grow.open_project_path(path)
		if bool(res.get("ok", false)):
			Grow.show_toast("success", "Opened %s" % path.get_file())
			Grow.set_screen("today")
	else:
		if not path.ends_with(".grow.json"):
			path += ".grow.json"
		Grow.save_project_as(path)
	_file_dialog.hide()

func _toggle_location_dialog() -> void:
	if _location_dialog == null:
		return
	_location_dialog.visible = not _location_dialog.visible

func _toggle_help() -> void:
	_help_overlay.visible = not _help_overlay.visible
	if _help_overlay.visible and _help_overlay.get_child_count() > 1:
		pass

func _toggle_ai() -> void:
	if _ai_drawer == null:
		return
	_ai_drawer.visible = not _ai_drawer.visible
	if _ai_drawer.visible and _ai_drawer.has_method("show_drawer"):
		_ai_drawer.show_drawer()

func _toggle_ai_settings() -> void:
	if _ai_settings == null:
		return
	_ai_settings.visible = not _ai_settings.visible

func open_library_entry(entry_id: String) -> void:
	Grow.set_screen("library")
	var v = views.get("library")
	if v != null and v.has_method("open_entry"):
		v.call_deferred("open_entry", entry_id)

func open_library_search(query: String) -> void:
	Grow.set_screen("library")
	var v = views.get("library")
	if v != null and v.has_method("open_search"):
		v.call_deferred("open_search", query)

# ---------------------------------------------------------------------------
# Layout and refresh
# ---------------------------------------------------------------------------

func _layout() -> void:
	var w := maxf(1100.0, size.x)
	var h := maxf(680.0, size.y)
	if _topbar != null:
		_topbar.position = Vector2(0, 0)
		_topbar.size = Vector2(w, TOPBAR_H)
	if _content != null:
		_content.position = Vector2(0, TOPBAR_H)
		_content.size = Vector2(w, maxf(200.0, h - TOPBAR_H))
	_layout_toast()
	if _ai_drawer != null:
		var dw := 360.0
		_ai_drawer.position = Vector2(size.x - dw, TOPBAR_H)
		_ai_drawer.size = Vector2(dw, size.y - TOPBAR_H)
	if _ai_settings != null:
		_ai_settings.position = Vector2((size.x - 740.0) * 0.5, (size.y - 540.0) * 0.5)
		_ai_settings.size = Vector2(740, 540)

func _layout_toast() -> void:
	if _toast == null or not _toast.visible:
		return
	var ms := _toast.get_combined_minimum_size()
	_toast.position = Vector2((size.x - ms.x) * 0.5, size.y - ms.y - 24.0)
	_toast.size = ms

func _show_screen(key: String, force: bool = false) -> void:
	if not VIEW_SCRIPTS.has(key):
		key = "today"
	if not force and key == _current_screen:
		return
	_current_screen = key
	_ensure_view(key)
	for k in views.keys():
		var v: Control = views[k]
		v.visible = k == key
	for k in _tabs.keys():
		UIKit.retint_compact(_tabs[k], k == key, true)
	var view = views.get(key)
	if view != null and view.has_method("refresh"):
		view.call_deferred("refresh")
	_update_topbar()

func _ensure_view(key: String) -> void:
	if views.has(key):
		return
	var script_path: String = VIEW_SCRIPTS[key]
	var script = load(script_path)
	var view: Control
	if script == null:
		view = _placeholder_view(key, "The %s workspace module could not be loaded." % key)
	else:
		view = script.new()
		if view == null:
			view = _placeholder_view(key, "The %s workspace module could not be created." % key)
	content_add(view)

func content_add(view: Control) -> void:
	_content.add_child(view)
	UIKit.full_rect(view)
	view.visible = false
	views[_current_screen if _current_screen == "" else _view_key_for(view)] = view

func _view_key_for(view: Control) -> String:
	for k in VIEW_SCRIPTS.keys():
		if views.has(k) and views[k] == view:
			return k
	# Newly created: the caller sets `_current_screen` before calling.
	return _current_screen

func _placeholder_view(key: String, message: String) -> Control:
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := ColorRect.new()
	bg.color = UIKit.C_PAPER
	UIKit.full_rect(bg)
	root.add_child(bg)
	var box := UIKit.vbox(8)
	box.position = Vector2(64, 64)
	box.custom_minimum_size = Vector2(720, 0)
	root.add_child(box)
	box.add_child(UIKit.section_label("G.R.O.W. · %s" % key.to_upper()))
	box.add_child(UIKit.label("Workspace not ready", 34, UIKit.C_INK, "display"))
	box.add_child(UIKit.wrapped_label(message, 14, UIKit.C_INK_SOFT, "regular", 680.0))
	return root

func _on_screen_changed(screen: String) -> void:
	_show_screen(screen)

func _on_project_changed(_reason: String) -> void:
	_update_topbar()
	_refresh_visible()

func _refresh_visible() -> void:
	var view = views.get(_current_screen)
	if view != null and view.has_method("refresh"):
		view.refresh()

func _on_selection_changed(_id: String) -> void:
	pass

func _on_cursor_changed(_cursor: Dictionary) -> void:
	pass

func _on_prefs_changed() -> void:
	_update_topbar()

func _on_units_changed(_units: String) -> void:
	_update_topbar()

func _update_topbar() -> void:
	if _project_btn == null:
		return
	var pname := str(Grow.project.get("name", "Garden"))
	if pname.length() > 29:
		pname = pname.substr(0, 28) + "…"
	_project_btn.text = pname + "  ▾"
	var loc := str(Grow.project.get("location", {}).get("label", Grow.project.get("region", {}).get("label", "")))
	var sub := loc.to_upper()
	if bool(Grow.project.get("is_sample", false)):
		sub = "SAMPLE BACKYARD · " + sub
	_project_sub.text = sub
	_undo_btn.disabled = not Grow.can_undo()
	_redo_btn.disabled = not Grow.can_redo()
	_undo_btn.tooltip_text = "Undo: %s (Ctrl+Z)" % Grow.undo_label() if Grow.can_undo() else "Nothing to undo"
	_redo_btn.tooltip_text = "Redo: %s (Ctrl+Shift+Z)" % Grow.redo_label() if Grow.can_redo() else "Nothing to redo"
	_units_btn.text = "Units: Imperial" if Grow.units == "imperial" else "Units: Metric"
	_save_btn.text = "Save •" if Grow.dirty else "Save"
	if _location_btn != null:
		var locname := str(Grow.project.get("location", {}).get("label", Grow.project.get("region", {}).get("label", "Location")))
		if locname.length() > 22:
			locname = locname.substr(0, 21) + "…"
		_location_btn.text = locname + "  ▾"
	_demo_tag.visible = GrowDates.demo_clock_active()
	if _demo_tag.visible:
		_demo_label.text = "DEMO CLOCK · %s" % GrowDates.format_short(Grow.today).to_upper()

# ---------------------------------------------------------------------------
# Toast, process, shortcuts
# ---------------------------------------------------------------------------

func _on_toast_requested(kind: String, text: String) -> void:
	if _toast == null:
		return
	var col: Color = UIKit.C_AMBER
	match kind:
		"success":
			col = Color(0.55, 0.78, 0.58)
		"error":
			col = Color(0.92, 0.45, 0.36)
		"warning":
			col = Color(0.9, 0.64, 0.32)
	_toast_dot.add_theme_stylebox_override("panel", UIKit.stylebox(col, 5, Color.TRANSPARENT, 0, 0, 0))
	_toast_label.text = text
	_toast.visible = true
	_toast_until = Time.get_ticks_msec() + 5600
	_toast.reset_size()
	call_deferred("_layout_toast")

func _process(_delta: float) -> void:
	if _toast != null and _toast.visible and Time.get_ticks_msec() > _toast_until:
		_toast.visible = false

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: InputEventKey = event
	var focus := get_viewport().gui_get_focus_owner()
	var typing := focus is LineEdit or focus is TextEdit
	if k.keycode == KEY_F1:
		_toggle_help()
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_ESCAPE:
		if _help_overlay.visible:
			_help_overlay.visible = false
			get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and k.shift_pressed and k.keycode == KEY_A:
		_toggle_ai()
		get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and k.keycode == KEY_S:
		Grow.save_project()
		get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and k.keycode >= KEY_1 and k.keycode <= KEY_4:
		var idx := int(k.keycode - KEY_1)
		Grow.set_screen(str(VIEW_LABELS[idx]["key"]))
		get_viewport().set_input_as_handled()
		return
	if typing:
		return
	if k.ctrl_pressed and k.keycode == KEY_Z:
		if k.shift_pressed:
			Grow.redo()
		else:
			Grow.undo()
		get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed and k.keycode == KEY_Y:
		Grow.redo()
		get_viewport().set_input_as_handled()
		return
