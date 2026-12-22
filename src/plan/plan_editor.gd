class_name GrowPlanEditor
extends Control
## G.R.O.W. 2D Plan editor. Reads and edits the single Grow.project model.
## Draws the yard, beds, paths, patio, fences, trellis and plantings on a parchment board.
## - Click to select, drag beds/hardscape/plants to move (snapped; committed on release),
##   arrow keys nudge, R rotates, wheel zooms, Fit resets view, Space/middle-drag pans.
## - Conflicts (overlaps, objects outside the yard, plants outside their bed) are flagged in
##   amber and kept. Valid user placements are never auto-rejected.
## Static helpers snap_to_grid() and find_conflicts() are testable headless.

signal selection_made(id: String, kind: String)
signal edit_committed(label: String)

const UIKit = preload("res://src/ui/uikit.gd")
const GrowAIActions = preload("res://src/core/ai_actions.gd")

const YARD_W := 12.0
const YARD_D := 9.0
const YARD_HALF_W := 6.0
const YARD_HALF_D := 4.5
const SNAP_GRID := 0.25
const PLANT_GRID := 0.1
const MIN_ZOOM := 0.7
const MAX_ZOOM := 2.8

const C_BOARD := Color("#EEE7D9")
const C_YARD := Color("#F9F4E9")
const C_GRID := Color(0.12, 0.17, 0.14, 0.065)
const C_GRID_MAJOR := Color(0.12, 0.17, 0.14, 0.11)
const C_CEDAR := Color("#B97845")
const C_CEDAR_DARK := Color("#85532D")
const C_CEDAR_LIGHT := Color("#D49A66")
const C_SOIL := Color("#5C4637")
const C_SOIL_BORDER := Color("#6A5846")
const C_AMBER := Color("#C9862F")
const C_LILAC := Color("#9B6CB8")
const C_LILAC_DARK := Color("#5E3D78")
const C_VEG := Color("#C98645")
const C_HERB := Color("#5F8060")
const C_GRASS := Color("#9C8A5A")
const C_UNKNOWN := Color("#7C8379")

var _enabled := true
var _zoom := 1.0
var _pan := Vector2.ZERO
var _scale := 60.0
var _yard_center := Vector2.ZERO

var _toolbar: PanelContainer
var _toolbar_row: HBoxContainer
var _selection_label: Label
var _btn_remove: Button
var _btn_map: Dictionary = {}
var _legend: PanelContainer
var _conflict_panel: PanelContainer
var _conflict_box: VBoxContainer

var _drag_id := ""
var _drag_kind := ""
var _drag_mouse_start := Vector2.ZERO
var _drag_orig_x := 0.0
var _drag_orig_z := 0.0
var _drag_target_x := 0.0
var _drag_target_z := 0.0
var _drag_moved := false
var _panning := false
var _pan_mouse_start := Vector2.ZERO
var _pan_start := Vector2.ZERO
var _hover_id := ""
var _remove_armed_until := 0
# 4D / overlay state (Wave 2)
var _scrub_date := ""
var _show_overlays := false
var _show_sun := false
var _show_square_foot := false
var _timeline_panel: PanelContainer
var _add_plant_popup: PopupPanel
var _add_plant_plant_ob: OptionButton
var _add_plant_bed_ob: OptionButton
var _add_plant_plant_ids: Array = []
var _add_plant_bed_ids: Array = []
var _ai_plan_popup: PopupPanel
var _ai_goal_edit: LineEdit
var _ai_pending_plan: Array = []

func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_build_overlays()
	resized.connect(_on_resized)
	if not Grow.project_changed.is_connected(_on_store_changed):
		Grow.project_changed.connect(_on_store_changed)
		Grow.selection_changed.connect(_on_store_changed)
		Grow.cursor_changed.connect(_on_store_changed)
		Grow.units_changed.connect(_on_store_changed)
	call_deferred("_on_resized")
	call_deferred("refresh")

func _on_store_changed(_arg = null) -> void:
	if _drag_id == "" and not _panning:
		refresh()

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func refresh() -> void:
	if not is_inside_tree():
		return
	if Grow.selected_id != "" and GrowSchema.find_object_display(Grow.project, Grow.selected_id, Grow.pack).is_empty():
		Grow.clear_selection()
	_update_geometry()
	_update_overlay_text()
	_layout_overlays()
	queue_redraw()

func set_editor_enabled(enabled: bool) -> void:
	_enabled = enabled
	mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
	for key in _btn_map.keys():
		var b: Button = _btn_map[key]
		if b != null:
			b.disabled = not enabled or (key == "remove" and not _has_selection())
	if not enabled:
		_drag_id = ""
		_panning = false
	queue_redraw()

func fit_view() -> void:
	_zoom = 1.0
	_pan = Vector2.ZERO
	_update_geometry()
	queue_redraw()

# ---------------------------------------------------------------------------
# Testable static geometry
# ---------------------------------------------------------------------------

static func snap_to_grid(value: float, grid: float = SNAP_GRID) -> float:
	if grid <= 0.0:
		return value
	return snappedf(value, grid)

static func object_corners(obj: Dictionary) -> Array:
	var cx := float(obj.get("x", 0.0))
	var cz := float(obj.get("z", 0.0))
	var hw := float(obj.get("width_m", 1.0)) * 0.5
	var hd := float(obj.get("depth_m", 1.0)) * 0.5
	var rot := deg_to_rad(float(obj.get("rotation_deg", 0.0)))
	var out: Array = []
	for corner in [Vector2(-hw, -hd), Vector2(hw, -hd), Vector2(hw, hd), Vector2(-hw, hd)]:
		out.append(Vector2(cx, cz) + corner.rotated(rot))
	return out

static func obb_overlap(a: Dictionary, b: Dictionary) -> bool:
	var ca := object_corners(a)
	var cb := object_corners(b)
	var axes: Array = []
	for obj in [a, b]:
		var rot := deg_to_rad(float(obj.get("rotation_deg", 0.0)))
		axes.append(Vector2(1, 0).rotated(rot))
		axes.append(Vector2(0, 1).rotated(rot))
	for axis in axes:
		var a_min := INF
		var a_max := -INF
		var b_min := INF
		var b_max := -INF
		for p in ca:
			var d: float = p.dot(axis)
			a_min = minf(a_min, d)
			a_max = maxf(a_max, d)
		for p in cb:
			var d2: float = p.dot(axis)
			b_min = minf(b_min, d2)
			b_max = maxf(b_max, d2)
		if a_max <= b_min + 0.0001 or b_max <= a_min + 0.0001:
			return false
	return true

static func point_in_object(wx: float, wz: float, obj: Dictionary, margin_m: float = 0.0) -> bool:
	var dx := wx - float(obj.get("x", 0.0))
	var dz := wz - float(obj.get("z", 0.0))
	var rot := -deg_to_rad(float(obj.get("rotation_deg", 0.0)))
	var local := Vector2(dx, dz).rotated(rot)
	var hw := float(obj.get("width_m", 1.0)) * 0.5 + margin_m
	var hd := float(obj.get("depth_m", 1.0)) * 0.5 + margin_m
	return absf(local.x) <= hw and absf(local.y) <= hd

static func find_conflicts(project: Dictionary) -> Array:
	## Returns warnings only. The caller keeps the user's placements. Covers modeled objects:
	## beds overlapping beds or hardscape, objects beyond the yard, and plantings outside beds.
	var conflicts: Array = []
	var beds: Array = project.get("beds", [])
	var hardscape: Array = project.get("hardscape", [])
	for b in beds:
		var name_b := str(b.get("name", b.get("id", "Bed")))
		var out_of_yard := false
		for c in object_corners(b):
			if absf(c.x) > YARD_HALF_W + 0.001 or absf(c.y) > YARD_HALF_D + 0.001:
				out_of_yard = true
				break
		if out_of_yard:
			conflicts.append({"type": "out_of_bounds", "severity": "warning", "ids": [str(b.get("id", ""))], "message": "%s extends outside the 12 × 9 m yard." % name_b})
	for i in beds.size():
		for j in range(i + 1, beds.size()):
			if obb_overlap(beds[i], beds[j]):
				conflicts.append({"type": "bed_overlap", "severity": "warning", "ids": [str(beds[i].get("id", "")), str(beds[j].get("id", ""))], "message": "%s overlaps %s." % [str(beds[i].get("name", "Bed")), str(beds[j].get("name", "Bed"))]})
	for h in hardscape:
		var name_h := str(h.get("name", h.get("id", "Object")))
		var hard_out := false
		for c in object_corners(h):
			if absf(c.x) > YARD_HALF_W + 0.001 or absf(c.y) > YARD_HALF_D + 0.001:
				hard_out = true
				break
		if hard_out:
			conflicts.append({"type": "out_of_bounds", "severity": "warning", "ids": [str(h.get("id", ""))], "message": "%s extends outside the 12 × 9 m yard." % name_h})
		for b in beds:
			if obb_overlap(b, h):
				conflicts.append({"type": "hardscape_overlap", "severity": "warning", "ids": [str(b.get("id", "")), str(h.get("id", ""))], "message": "%s overlaps %s." % [str(b.get("name", "Bed")), name_h]})
	for inst in project.get("plant_instances", []):
		var inst_id := str(inst.get("id", ""))
		var label := str(inst.get("label", ""))
		if label == "":
			label = str(inst.get("plant_id", "Plant")).replace("plant_", "").replace("_", " ").capitalize()
		var bed := GrowSchema.find_bed(project, str(inst.get("bed_id", "")))
		if bed.is_empty():
			conflicts.append({"type": "plant_missing_bed", "severity": "warning", "ids": [inst_id], "message": "%s points to a bed that is not in the project." % label})
		elif not point_in_object(float(inst.get("x", 0.0)), float(inst.get("z", 0.0)), bed, 0.02):
			conflicts.append({"type": "plant_outside_bed", "severity": "warning", "ids": [inst_id, str(bed.get("id", ""))], "message": "%s sits outside %s." % [label, str(bed.get("name", "its bed"))]})
	return conflicts

# ---------------------------------------------------------------------------
# Geometry mapping
# ---------------------------------------------------------------------------

func _update_geometry() -> void:
	if size.x < 20.0 or size.y < 20.0:
		return
	var usable := Rect2(36.0, 66.0, maxf(100.0, size.x - 72.0), maxf(100.0, size.y - 122.0))
	var base := minf(usable.size.x / (YARD_W + 0.4), usable.size.y / (YARD_D + 0.4))
	_scale = maxf(8.0, base * _zoom)
	_yard_center = usable.position + usable.size * 0.5 + _pan

func world_to_screen(wx: float, wz: float) -> Vector2:
	return _yard_center + Vector2(wx, wz) * _scale

func screen_to_world(pos: Vector2) -> Vector2:
	if _scale <= 0.0:
		return Vector2.ZERO
	return (pos - _yard_center) / _scale

func _yard_rect() -> Rect2:
	var top_left := world_to_screen(-YARD_HALF_W, -YARD_HALF_D)
	return Rect2(top_left, Vector2(YARD_W, YARD_D) * _scale)

func _on_resized() -> void:
	_update_geometry()
	_layout_overlays()
	queue_redraw()

# ---------------------------------------------------------------------------
# Overlay controls
# ---------------------------------------------------------------------------

func _build_overlays() -> void:
	_toolbar = UIKit.panel(Color(0.06, 0.10, 0.08, 0.94), 12, Color(1, 1, 1, 0.13), 1, 8, 6)
	_toolbar.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_toolbar)
	_toolbar_row = UIKit.hbox(5)
	_toolbar.add_child(_toolbar_row)
	_add_tool_button("add_bed", "Add bed", 76, "Place a new cedar raised bed in a free spot.")
	_add_tool_button("add_path", "Add path", 78, "Place a new gravel path in a free spot.")
	_add_tool_button("add_trellis", "Add trellis", 86, "Place a new cedar trellis in a free spot.")
	_add_tool_button("add_fence", "Add fence", 80, "Place a new cedar fence run in a free spot.")
	_add_tool_button("add_plant", "Add plant", 84, "Add a plant from the regional pack into a selected bed.")
	_add_tool_button("ai_plan", "AI plan bed", 92, "Generate a bed layout with AI and preview it before applying.")
	_add_tool_button("library", "Library", 70, "Open the gardening reference library.")
	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.14)
	sep.custom_minimum_size = Vector2(1, 24)
	sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toolbar_row.add_child(sep)
	_add_tool_button("fit", "Fit", 46, "Fit the whole yard in view.")
	_btn_remove = UIKit.compact_button("Remove selected", false, true, 126, 11)
	_btn_remove.focus_mode = Control.FOCUS_ALL
	_btn_remove.tooltip_text = "Remove the selected bed, hardscape object or plant. Press twice to confirm."
	_btn_remove.pressed.connect(_arm_remove)
	_toolbar_row.add_child(_btn_remove)
	_btn_map["remove"] = _btn_remove
	_selection_label = UIKit.label("Selected: none", 11, UIKit.C_DARK_TEXT_SOFT, "bold")
	_selection_label.custom_minimum_size.x = 170
	_selection_label.clip_text = true
	_selection_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_toolbar_row.add_child(_selection_label)

	_legend = UIKit.panel(Color(0.06, 0.10, 0.08, 0.92), 12, Color(1, 1, 1, 0.10), 1, 12, 10)
	_legend.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_legend)
	var lv := UIKit.vbox(4)
	_legend.add_child(lv)
	lv.add_child(UIKit.label("PLAN LEGEND", 9, UIKit.C_AMBER, "bold"))
	var lgrid := GridContainer.new()
	lgrid.columns = 2
	lgrid.add_theme_constant_override("h_separation", 14)
	lgrid.add_theme_constant_override("v_separation", 3)
	lv.add_child(lgrid)
	lgrid.add_child(_legend_dot(C_CEDAR, "Bed frame", false))
	lgrid.add_child(_legend_dot(C_SOIL, "Soil / border", false))
	lgrid.add_child(_legend_dot(Color("#D9CCB7"), "Path / patio", false))
	lgrid.add_child(_legend_dot(C_CEDAR_LIGHT, "Fence / trellis", false))
	lgrid.add_child(_legend_dot(C_VEG, "Vegetable", false))
	lgrid.add_child(_legend_dot(C_HERB, "Herb", false))
	lgrid.add_child(_legend_dot(C_LILAC, "Perennial / bloom", true))
	lgrid.add_child(_legend_dot(C_GRASS, "Grass", false))
	lv.add_child(UIKit.divider(Color(1, 1, 1, 0.10)))
	var note := UIKit.wrapped_label("Shade covers modeled objects only. Off-site trees, buildings and clouds are not modeled. Afternoon sun enters from the south-west.", 10, UIKit.C_DARK_TEXT_SOFT, "regular", 252.0)
	lv.add_child(note)

	# 4D timeline scrubber + overlay toggles.
	_timeline_panel = UIKit.panel(Color(0.06, 0.10, 0.08, 0.94), 12, Color(1, 1, 1, 0.13), 1, 8, 6)
	_timeline_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_timeline_panel)
	var trow := UIKit.hbox(6)
	_timeline_panel.add_child(trow)
	trow.add_child(UIKit.label("Timeline", 10, UIKit.C_AMBER, "bold"))
	var slider := HSlider.new()
	slider.min_value = 1
	slider.max_value = 52
	slider.value = 20
	slider.custom_minimum_size.x = 220
	slider.value_changed.connect(func(v: float) -> void:
		var week := int(v)
		var year := int(Grow.project.get("planning_year", 2027))
		var day := (week - 1) * 7 + 1
		if day > 365:
			day = 365
		_scrub_date = GrowDates.from_ordinal(GrowDates.to_ordinal(year, 1, 1) + day - 1)
		queue_redraw()
	)
	trow.add_child(slider)
	var today_btn := UIKit.compact_button("Today", false, true, 60, 10)
	today_btn.pressed.connect(func() -> void:
		_scrub_date = Grow.today
		queue_redraw()
	)
	trow.add_child(today_btn)
	for key in ["overlays", "sun", "sqft"]:
		var b := UIKit.compact_button(key.capitalize(), false, true, 78, 10)
		b.toggle_mode = true
		b.toggled.connect(func(on: bool) -> void:
			if key == "overlays":
				_show_overlays = on
			elif key == "sun":
				_show_sun = on
			else:
				_show_square_foot = on
			queue_redraw()
		)
		trow.add_child(b)

	# Add-plant popup.
	_add_plant_popup = PopupPanel.new()
	_add_plant_popup.size = Vector2i(360, 220)
	add_child(_add_plant_popup)
	var apbox := UIKit.vbox(8)
	apbox.custom_minimum_size = Vector2(320, 0)
	_add_plant_popup.add_child(apbox)
	apbox.add_child(UIKit.label("Add plant to bed", 12, UIKit.C_INK, "bold"))
	apbox.add_child(UIKit.label("Plant", 10, UIKit.C_INK_SOFT, "bold"))
	_add_plant_plant_ob = UIKit.option([])
	apbox.add_child(_add_plant_plant_ob)
	apbox.add_child(UIKit.label("Bed", 10, UIKit.C_INK_SOFT, "bold"))
	_add_plant_bed_ob = UIKit.option([])
	apbox.add_child(_add_plant_bed_ob)
	var place_btn := UIKit.button("Place plant", "primary", "sm", 12)
	place_btn.pressed.connect(_on_place_plant)
	apbox.add_child(place_btn)

	# AI plan popup.
	_ai_plan_popup = PopupPanel.new()
	_ai_plan_popup.size = Vector2i(420, 260)
	add_child(_ai_plan_popup)
	var aibox := UIKit.vbox(8)
	aibox.custom_minimum_size = Vector2(380, 0)
	_ai_plan_popup.add_child(aibox)
	aibox.add_child(UIKit.label("AI plan bed", 12, UIKit.C_INK, "bold"))
	aibox.add_child(UIKit.label("Goal", 10, UIKit.C_INK_SOFT, "bold"))
	_ai_goal_edit = UIKit.field("e.g. 4x8 salsa garden with fall brassica succession")
	aibox.add_child(_ai_goal_edit)
	var gen_btn := UIKit.button("Generate", "primary", "sm", 12)
	gen_btn.pressed.connect(_run_ai_plan)
	aibox.add_child(gen_btn)
	var apply_btn := UIKit.button("Apply plan", "primary", "sm", 12)
	apply_btn.pressed.connect(_apply_ai_plan)
	aibox.add_child(apply_btn)
	var discard_btn := UIKit.compact_button("Discard", false, true, 80, 10)
	discard_btn.pressed.connect(_discard_ai_plan)
	aibox.add_child(discard_btn)

	_conflict_panel = UIKit.panel(Color(0.20, 0.14, 0.07, 0.95), 12, Color(0.86, 0.62, 0.28, 0.55), 1, 14, 10)
	_conflict_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_conflict_panel.visible = false
	add_child(_conflict_panel)
	_conflict_box = UIKit.vbox(4)
	_conflict_panel.add_child(_conflict_box)

func _add_tool_button(key: String, text: String, width: float, tooltip: String) -> void:
	var b := UIKit.compact_button(text, false, true, width, 11)
	b.tooltip_text = tooltip
	b.pressed.connect(_on_tool_pressed.bind(key))
	_toolbar_row.add_child(b)
	_btn_map[key] = b

func _legend_dot(color: Color, text: String, ring: bool) -> Control:
	var row := UIKit.hbox(6)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(11, 11)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ring:
		dot.add_theme_stylebox_override("panel", UIKit.stylebox(Color.TRANSPARENT, 6, color, 2, 0, 0))
	else:
		dot.add_theme_stylebox_override("panel", UIKit.stylebox(color, 3, Color.TRANSPARENT, 0, 0, 0))
	row.add_child(dot)
	row.add_child(UIKit.label(text, 10, UIKit.C_DARK_TEXT_SOFT, "regular"))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return row

func _layout_overlays() -> void:
	if _toolbar == null:
		return
	_toolbar.position = Vector2(18, 16)
	_toolbar.reset_size()
	_legend.reset_size()
	_legend.position = Vector2(18, maxf(80.0, size.y - _legend.size.y - 16.0))
	_conflict_panel.reset_size()
	_conflict_panel.position = Vector2(maxf(18.0, size.x - _conflict_panel.size.x - 18.0), maxf(80.0, size.y - _conflict_panel.size.y - 16.0))
	if _timeline_panel != null:
		_timeline_panel.reset_size()
		_timeline_panel.position = Vector2(18, size.y - _timeline_panel.size.y - 16.0)

func _update_overlay_text() -> void:
	if _selection_label == null:
		return
	var info := GrowSchema.find_object_display(Grow.project, Grow.selected_id, Grow.pack) if Grow.selected_id != "" else {}
	if info.is_empty():
		_selection_label.text = "Selected: none" if Grow.selected_id == "" else "Selected: missing item"
	else:
		_selection_label.text = "Selected: %s" % str(info.get("label", Grow.selected_id))
		_selection_label.tooltip_text = str(info.get("label", ""))
	_update_remove_button()
	# Conflict panel contents.
	for c in _conflict_box.get_children():
		_conflict_box.remove_child(c)
		c.queue_free()
	var conflicts := find_conflicts(Grow.project)
	if conflicts.is_empty():
		_conflict_panel.visible = false
		return
	_conflict_panel.visible = true
	_conflict_box.add_child(UIKit.label("PLACEMENT WARNINGS · KEPT", 9, UIKit.C_AMBER, "bold"))
	var shown := mini(4, conflicts.size())
	for i in shown:
		var line := UIKit.wrapped_label(str(conflicts[i].get("message", "")), 11, Color("#F6E9D2"), "regular", 292.0)
		_conflict_box.add_child(line)
	if conflicts.size() > shown:
		_conflict_box.add_child(UIKit.label("+ %d more warning%s" % [conflicts.size() - shown, "" if conflicts.size() - shown == 1 else "s"], 10, UIKit.C_DARK_TEXT_SOFT, "regular"))
	_conflict_box.add_child(UIKit.label("Warnings explain the conflict. Your placement is not erased.", 10, Color("#D8C3A2"), "italic"))

func _has_selection() -> bool:
	return Grow.selected_id != "" and not GrowSchema.find_object_display(Grow.project, Grow.selected_id, Grow.pack).is_empty()

func _update_remove_button() -> void:
	if _btn_remove == null:
		return
	var armed := Time.get_ticks_msec() < _remove_armed_until and _has_selection()
	_btn_remove.text = "Confirm remove" if armed else "Remove selected"
	_btn_remove.disabled = not _enabled or not _has_selection()

func _process(_delta: float) -> void:
	if _remove_armed_until > 0 and Time.get_ticks_msec() >= _remove_armed_until:
		_remove_armed_until = 0
		_update_remove_button()

# ---------------------------------------------------------------------------
# Toolbar actions
# ---------------------------------------------------------------------------

func _on_tool_pressed(key: String) -> void:
	if not _enabled:
		return
	match key:
		"add_bed":
			_add_at_free_spot("beds", {"name": "New cedar raised bed", "kind": "raised_bed", "width_m": 2.0, "depth_m": 1.0, "height_m": 0.35, "x": 0.0, "z": 0.0, "material": "cedar"})
		"add_path":
			_add_at_free_spot("hardscape", {"type": "path", "name": "New gravel path", "width_m": 0.9, "depth_m": 2.5, "height_m": 0.035, "x": 0.0, "z": 0.0, "material": "gravel"})
		"add_trellis":
			_add_at_free_spot("hardscape", {"type": "trellis", "name": "New cedar trellis", "width_m": 2.0, "depth_m": 0.09, "height_m": 2.0, "x": 0.0, "z": 0.0, "material": "cedar"})
		"add_fence":
			_add_at_free_spot("hardscape", {"type": "fence", "name": "New cedar fence", "width_m": 2.4, "depth_m": 0.12, "height_m": 1.8, "x": 0.0, "z": 0.0, "material": "cedar"})
		"fit":
			fit_view()
		"add_plant":
			_open_add_plant_popup()
		"ai_plan":
			_open_ai_plan_popup()
		"library":
			Grow.open_library_search("")

func _find_free_spot(template: Dictionary, collection: String) -> Dictionary:
	## Scans a 0.25 m grid for a spot where the new object does not overlap beds/hardscape.
	var w := float(template.get("width_m", 1.0))
	var d := float(template.get("depth_m", 1.0))
	var margin := 0.25
	for z in range(-16, 17):
		for x in range(-20, 21):
			var cx := snap_to_grid(float(x) * 0.25, SNAP_GRID)
			var cz := snap_to_grid(float(z) * 0.25, SNAP_GRID)
			if absf(cx) + w * 0.5 > YARD_HALF_W - 0.15 or absf(cz) + d * 0.5 > YARD_HALF_D - 0.15:
				continue
			var candidate: Dictionary = template.duplicate(true)
			candidate["x"] = cx
			candidate["z"] = cz
			var ok := true
			for b in Grow.project.get("beds", []):
				if obb_overlap(candidate, b) or _too_close(candidate, b, margin):
					ok = false
					break
			if ok:
				for h in Grow.project.get("hardscape", []):
					if obb_overlap(candidate, h) or _too_close(candidate, h, margin):
						ok = false
						break
			if ok:
				return {"x": cx, "z": cz}
	return {}

func _too_close(a: Dictionary, b: Dictionary, margin: float) -> bool:
	var expanded: Dictionary = a.duplicate(true)
	expanded["width_m"] = float(a.get("width_m", 1.0)) + margin * 2.0
	expanded["depth_m"] = float(a.get("depth_m", 1.0)) + margin * 2.0
	return obb_overlap(expanded, b)

func _add_at_free_spot(collection: String, template: Dictionary) -> void:
	var spot := _find_free_spot(template, collection)
	if spot.is_empty():
		Grow.show_toast("warning", "No free spot for that item. Move or remove something first.")
		return
	var obj: Dictionary = template.duplicate(true)
	obj["id"] = GrowSchema.new_id("bed" if collection == "beds" else "hard")
	obj["x"] = spot["x"]
	obj["z"] = spot["z"]
	var res: Dictionary = Grow.execute([{"op": "add_object", "collection": collection, "object": obj}], "Add %s" % str(template.get("name", "object")).to_lower())
	if bool(res.get("ok", false)):
		Grow.set_selection(str(obj["id"]), "bed" if collection == "beds" else "hardscape")
		edit_committed.emit("Add object")
		Grow.show_toast("success", "%s placed. Drag it to arrange, or press Ctrl+Z to undo." % str(template.get("name", "Item")))
	else:
		Grow.show_toast("error", str(res.get("message", "The object could not be added.")))

func _open_add_plant_popup() -> void:
	if _add_plant_popup == null:
		return
	# Refresh plant options.
	_add_plant_plant_ids.clear()
	_add_plant_plant_ob.clear()
	for pdef in Grow.pack_plants():
		if not (pdef is Dictionary):
			continue
		var pid := str(pdef.get("id", ""))
		if pid == "":
			continue
		var nm := str(pdef.get("common_name", pid))
		var cult := str(pdef.get("cultivar", ""))
		if cult != "":
			nm += " ‘" + cult + "’"
		_add_plant_plant_ids.append(pid)
		_add_plant_plant_ob.add_item(nm)
	# Refresh bed options.
	_add_plant_bed_ids.clear()
	_add_plant_bed_ob.clear()
	for b in Grow.project.get("beds", []):
		if not (b is Dictionary):
			continue
		_add_plant_bed_ids.append(str(b.get("id", "")))
		_add_plant_bed_ob.add_item(str(b.get("name", b.get("id", "Bed"))))
	if _add_plant_plant_ids.is_empty() or _add_plant_bed_ids.is_empty():
		Grow.show_toast("warning", "Add a bed and ensure the plant pack is loaded first.")
		return
	_add_plant_popup.popup_centered(Vector2i(360, 220))

func _open_ai_plan_popup() -> void:
	if _ai_plan_popup != null:
		_ai_plan_popup.popup_centered()

func _run_ai_plan() -> void:
	var goal := _ai_goal_edit.text.strip_edges()
	if goal == "":
		Grow.show_toast("warning", "Enter a goal first.")
		return
	var bed_id := ""
	if Grow.selected_kind == "bed":
		bed_id = Grow.selected_id
	# build a simple bed list for context
	var beds_info := []
	for b in Grow.project.get("beds", []):
		beds_info.append({"id": str(b.get("id","")), "name": str(b.get("name","")), "width_m": b.get("width_m",0), "depth_m": b.get("depth_m",0)})
	var prompt := "Generate a bed layout for goal: %s. Beds: %s. Return JSON with summary and plantings (plant_id, bed_id, x_ft, y_ft, start_date, end_date, notes)." % [goal, JSON.stringify(beds_info)]
	var schema := GrowAIActions.schema_bed_layout_proposal()
	var messages := [{"role": "user", "content": prompt}]
	var svc = get_node_or_null("/root/AIService")
	if svc == null:
		Grow.show_toast("warning", "AI service unavailable.")
		return
	Grow.show_toast("info", "Generating plan…")
	var res = await svc.request_structured_json("ai_plan", schema, messages)
	if not bool(res.get("ok", false)):
		Grow.show_toast("error", str(res.get("error", "AI request failed")))
		return
	var v := GrowAIActions.validate_bed_layout(Grow.project, Grow.pack, res.get("data", {}))
	if not bool(v.get("ok", false)):
		Grow.show_toast("error", str(v.get("error", "invalid plan")))
		return
	_ai_pending_plan = v.get("plantings", [])
	# set previews
	var previews := []
	for pl in _ai_pending_plan:
		if not (pl is Dictionary):
			continue
		var pid := str(pl.get("plant_id", ""))
		var bid := str(pl.get("bed_id", bed_id))
		var bed := GrowSchema.find_bed(Grow.project, bid)
		if bed.is_empty():
			continue
		var x_ft := float(pl.get("x_ft", 0.0))
		var y_ft := float(pl.get("y_ft", 0.0))
		var w_ft := float(bed.get("width_m", 1.0)) * 3.28084
		var d_ft := float(bed.get("depth_m", 1.0)) * 3.28084
		var x_m := float(bed.get("x", 0.0)) + (x_ft - w_ft * 0.5) * 0.3048
		var z_m := float(bed.get("z", 0.0)) + (y_ft - d_ft * 0.5) * 0.3048
		var year := int(Grow.project.get("planning_year", 2027))
		previews.append(GrowSchema.make_plant_instance(pid, bid, x_m, z_m, year, {"status": "planned", "added_via": "ai_preview"}))
	Grow.set_preview_instances(previews)
	Grow.show_toast("success", "Preview ready. Apply or discard.")

func _apply_ai_plan() -> void:
	if _ai_pending_plan.is_empty():
		Grow.show_toast("warning", "No pending plan.")
		return
	var res := Grow.execute([{"op": "apply_ai_bed_plan", "plantings": _ai_pending_plan}], "Apply AI bed plan")
	if bool(res.get("ok", false)):
		_ai_pending_plan = []
		Grow.clear_preview_instances()
		Grow.show_toast("success", "AI plan applied.")
		if _ai_plan_popup != null:
			_ai_plan_popup.hide()
	else:
		Grow.show_toast("error", str(res.get("message", "Could not apply.")))

func _discard_ai_plan() -> void:
	_ai_pending_plan = []
	Grow.clear_preview_instances()
	Grow.show_toast("info", "AI plan discarded.")
	if _ai_plan_popup != null:
		_ai_plan_popup.hide()

func _on_place_plant() -> void:
	var pi := _add_plant_plant_ob.selected
	var bi := _add_plant_bed_ob.selected
	if pi < 0 or pi >= _add_plant_plant_ids.size():
		return
	if bi < 0 or bi >= _add_plant_bed_ids.size():
		return
	var plant_id := str(_add_plant_plant_ids[pi])
	var bed_id := str(_add_plant_bed_ids[bi])
	var bed := GrowSchema.find_bed(Grow.project, bed_id)
	if bed.is_empty():
		Grow.show_toast("error", "That bed no longer exists.")
		return
	var cx := float(bed.get("x", 0.0))
	var cz := float(bed.get("z", 0.0))
	var year := int(Grow.project.get("planning_year", 2027))
	var inst := GrowSchema.make_plant_instance(plant_id, bed_id, cx, cz, year)
	var res: Dictionary = Grow.execute([{"op": "add_plant_instance", "instance": inst}], "Add plant")
	if bool(res.get("ok", false)):
		Grow.set_selection(str(inst["id"]), "plant_instance")
		edit_committed.emit("Add plant")
		Grow.show_toast("success", "Plant placed at bed center. Drag to arrange.")
		if _add_plant_popup != null:
			_add_plant_popup.hide()
	else:
		Grow.show_toast("error", str(res.get("message", "Could not add the plant.")))

func _arm_remove() -> void:
	if not _enabled or not _has_selection():
		return
	var info := GrowSchema.find_object_display(Grow.project, Grow.selected_id, Grow.pack)
	if Time.get_ticks_msec() > _remove_armed_until:
		_remove_armed_until = Time.get_ticks_msec() + 4000
		_update_remove_button()
		Grow.show_toast("warning", "Press “Confirm remove” again to remove %s. Journal entries are kept." % str(info.get("label", "this item")))
		return
	_remove_armed_until = 0
	var id := Grow.selected_id
	var kind := str(info.get("kind", ""))
	var cmd := {"op": "remove_plant_instance", "id": id} if kind == "plant_instance" else {"op": "remove_object", "id": id}
	var res: Dictionary = Grow.execute([cmd], "Remove %s" % str(info.get("label", "item")))
	if bool(res.get("ok", false)):
		Grow.clear_selection()
		edit_committed.emit("Remove item")
		Grow.show_toast("info", "Removed %s. Undo with Ctrl+Z; journal entries were preserved." % str(info.get("label", "item")))
	else:
		Grow.show_toast("error", str(res.get("message", "Could not remove that item.")))

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if not _enabled:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.12)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.12)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				grab_focus()
				_panning = true
				_pan_mouse_start = mb.position
				_pan_start = _pan
				mouse_default_cursor_shape = Control.CURSOR_DRAG
				accept_event()
			elif _panning:
				_panning = false
				mouse_default_cursor_shape = Control.CURSOR_ARROW
				accept_event()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				grab_focus()
				if Input.is_key_pressed(KEY_SPACE):
					_panning = true
					_pan_mouse_start = mb.position
					_pan_start = _pan
					mouse_default_cursor_shape = Control.CURSOR_DRAG
				else:
					_handle_press(mb.position)
				accept_event()
			else:
				if _panning:
					_panning = false
					mouse_default_cursor_shape = Control.CURSOR_ARROW
					accept_event()
				elif _drag_id != "":
					_finish_drag()
					accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			_pan = _pan_start + (mm.position - _pan_mouse_start)
			_update_geometry()
			_layout_overlays()
			queue_redraw()
			accept_event()
		elif _drag_id != "":
			_update_drag(mm.position)
			accept_event()
		else:
			_update_hover(mm.position)
	elif event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		match key.keycode:
			KEY_LEFT, KEY_A:
				_nudge(-1.0, 0.0, key.shift_pressed)
				accept_event()
			KEY_RIGHT, KEY_D:
				_nudge(1.0, 0.0, key.shift_pressed)
				accept_event()
			KEY_UP, KEY_W:
				_nudge(0.0, -1.0, key.shift_pressed)
				accept_event()
			KEY_DOWN, KEY_S:
				_nudge(0.0, 1.0, key.shift_pressed)
				accept_event()
			KEY_R:
				_rotate_selected(45.0 if key.shift_pressed else 15.0)
				accept_event()
			KEY_ESCAPE:
				if _drag_id != "":
					_cancel_drag()
				else:
					Grow.clear_selection()
				accept_event()
			KEY_F:
				fit_view()
				accept_event()

func _zoom_at(pos: Vector2, factor: float) -> void:
	var before := screen_to_world(pos)
	_zoom = clampf(_zoom * factor, MIN_ZOOM, MAX_ZOOM)
	_update_geometry()
	var after := world_to_screen(before.x, before.y)
	_pan += pos - after
	_update_geometry()
	_layout_overlays()
	queue_redraw()

func _update_hover(pos: Vector2) -> void:
	var hit := _hit_test(pos)
	var new_hover := str(hit.get("id", ""))
	if new_hover != _hover_id:
		_hover_id = new_hover
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover_id != "" else Control.CURSOR_ARROW
		queue_redraw()

func _hit_test(pos: Vector2) -> Dictionary:
	if Grow.project.is_empty():
		return {}
	for i in range(Grow.project.get("plant_instances", []).size() - 1, -1, -1):
		var inst: Dictionary = Grow.project["plant_instances"][i]
		if world_to_screen(float(inst.get("x", 0.0)), float(inst.get("z", 0.0))).distance_to(pos) <= 13.0:
			return {"id": str(inst.get("id", "")), "kind": "plant_instance"}
	var w := screen_to_world(pos)
	for i in range(Grow.project.get("beds", []).size() - 1, -1, -1):
		var b: Dictionary = Grow.project["beds"][i]
		if point_in_object(w.x, w.y, b, 2.0 / maxf(1.0, _scale)):
			return {"id": str(b.get("id", "")), "kind": "bed"}
	for i in range(Grow.project.get("hardscape", []).size() - 1, -1, -1):
		var h: Dictionary = Grow.project["hardscape"][i]
		var extra := 5.0 / maxf(1.0, _scale)
		if point_in_object(w.x, w.y, h, extra):
			return {"id": str(h.get("id", "")), "kind": "hardscape"}
	return {}

func _handle_press(pos: Vector2) -> void:
	_remove_armed_until = 0
	_update_remove_button()
	var hit := _hit_test(pos)
	if hit.is_empty():
		Grow.clear_selection()
		return
	var id := str(hit.get("id", ""))
	var kind := str(hit.get("kind", ""))
	Grow.set_selection(id, kind)
	selection_made.emit(id, kind)
	# Start a drag; it commits only on release if the pointer really moved.
	var obj: Dictionary = {}
	if kind == "plant_instance":
		obj = GrowSchema.find_instance(Grow.project, id)
	else:
		obj = GrowSchema.find_object(Grow.project, id).get("object", {})
	if obj.is_empty():
		return
	_drag_id = id
	_drag_kind = kind
	_drag_mouse_start = pos
	_drag_orig_x = float(obj.get("x", 0.0))
	_drag_orig_z = float(obj.get("z", 0.0))
	_drag_target_x = _drag_orig_x
	_drag_target_z = _drag_orig_z
	_drag_moved = false
	queue_redraw()

func _grid_for_drag() -> float:
	if _drag_kind == "plant_instance":
		return PLANT_GRID
	var obj := GrowSchema.find_object(Grow.project, _drag_id)
	if not obj.is_empty() and obj["object"].get("snap", true) == false:
		return 0.01
	return SNAP_GRID

func _update_drag(mouse_pos: Vector2) -> void:
	if _drag_id == "":
		return
	if mouse_pos.distance_to(_drag_mouse_start) > 3.0:
		_drag_moved = true
	var delta := (mouse_pos - _drag_mouse_start) / _scale
	var grid := _grid_for_drag()
	_drag_target_x = snap_to_grid(_drag_orig_x + delta.x, grid)
	_drag_target_z = snap_to_grid(_drag_orig_z + delta.y, grid)
	queue_redraw()

func _finish_drag() -> void:
	var id := _drag_id
	var kind := _drag_kind
	var tx := _drag_target_x
	var tz := _drag_target_z
	var moved := _drag_moved
	_drag_id = ""
	_drag_kind = ""
	_drag_moved = false
	if not moved:
		queue_redraw()
		return
	if absf(tx - _drag_orig_x) < 0.0005 and absf(tz - _drag_orig_z) < 0.0005:
		queue_redraw()
		return
	var info := GrowSchema.find_object_display(Grow.project, id, Grow.pack)
	var label := "Move %s" % str(info.get("label", "item"))
	var cmd := {"op": "move_plant_instance", "id": id, "to": {"x": tx, "z": tz}} if kind == "plant_instance" else {"op": "move_object", "id": id, "to": {"x": tx, "z": tz}}
	var res: Dictionary = Grow.execute([cmd], label)
	if bool(res.get("ok", false)):
		edit_committed.emit(label)
		_warn_after_edit(id)
	else:
		Grow.show_toast("error", str(res.get("message", "The move could not be applied.")))
	refresh()

func _cancel_drag() -> void:
	_drag_id = ""
	_drag_kind = ""
	_drag_moved = false
	queue_redraw()

func _nudge(dx: float, dz: float, big: bool) -> void:
	if not _has_selection():
		return
	var id := Grow.selected_id
	var kind := Grow.selected_kind
	var obj: Dictionary = {}
	if kind == "plant_instance" or GrowSchema.find_instance(Grow.project, id).size() > 0:
		kind = "plant_instance"
		obj = GrowSchema.find_instance(Grow.project, id)
	else:
		var hit := GrowSchema.find_object(Grow.project, id)
		if hit.is_empty():
			return
		obj = hit["object"]
		kind = str(hit["kind"])
	var grid := PLANT_GRID if kind == "plant_instance" else (SNAP_GRID if obj.get("snap", true) != false else 0.01)
	var mult := 4.0 if big else 1.0
	var nx := snap_to_grid(float(obj.get("x", 0.0)) + dx * grid * mult, grid)
	var nz := snap_to_grid(float(obj.get("z", 0.0)) + dz * grid * mult, grid)
	var info := GrowSchema.find_object_display(Grow.project, id, Grow.pack)
	var label := "Nudge %s" % str(info.get("label", "item"))
	var cmd := {"op": "move_plant_instance", "id": id, "to": {"x": nx, "z": nz}} if kind == "plant_instance" else {"op": "move_object", "id": id, "to": {"x": nx, "z": nz}}
	var res: Dictionary = Grow.execute([cmd], label)
	if bool(res.get("ok", false)):
		edit_committed.emit(label)
		_warn_after_edit(id)
	else:
		Grow.show_toast("error", str(res.get("message", "Could not move the selection.")))
	refresh()

func _rotate_selected(delta_deg: float) -> void:
	if not _has_selection():
		return
	var id := Grow.selected_id
	var hit := GrowSchema.find_object(Grow.project, id)
	if hit.is_empty():
		Grow.show_toast("info", "Select a bed, path, patio, fence or trellis to rotate it.")
		return
	var obj: Dictionary = hit["object"]
	var new_rot := fposmod(float(obj.get("rotation_deg", 0.0)) + delta_deg, 360.0)
	new_rot = snappedf(new_rot, 0.5)
	var info := GrowSchema.find_object_display(Grow.project, id, Grow.pack)
	var label := "Rotate %s" % str(info.get("label", "object"))
	var res: Dictionary = Grow.execute([{"op": "update_object", "id": id, "fields": {"rotation_deg": new_rot}}], label)
	if bool(res.get("ok", false)):
		edit_committed.emit(label)
		_warn_after_edit(id)
	else:
		Grow.show_toast("error", str(res.get("message", "Could not rotate the selection.")))
	refresh()

func _warn_after_edit(id: String) -> void:
	for c in find_conflicts(Grow.project):
		if c.get("ids", []).has(id):
			Grow.show_toast("warning", "%s Your placement is kept." % str(c.get("message", "Placement warning.")))
			return

# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), C_BOARD, true)
	if Grow.project.is_empty() or size.x < 20.0 or size.y < 20.0:
		return
	_update_geometry()
	var yr := _yard_rect()
	# Soft board shadow, yard surface and grid.
	draw_rect(Rect2(yr.position + Vector2(5, 6), yr.size), Color(0.1, 0.08, 0.04, 0.13), true)
	draw_rect(yr, C_YARD, true)
	var gx := 0
	while gx <= int(YARD_W):
		var x_screen := yr.position.x + float(gx) * _scale
		draw_line(Vector2(x_screen, yr.position.y), Vector2(x_screen, yr.end.y), C_GRID_MAJOR if gx % 2 == 0 else C_GRID, 1.0)
		gx += 1
	var gz := 0
	while gz <= int(YARD_D):
		var y_screen := yr.position.y + float(gz) * _scale
		draw_line(Vector2(yr.position.x, y_screen), Vector2(yr.end.x, y_screen), C_GRID_MAJOR if gz % 2 == 0 else C_GRID, 1.0)
		gz += 1
	# Soft afternoon-sun wash from the south-west corner (visual only).
	draw_circle(yr.position + Vector2(24.0, yr.size.y - 24.0), 58.0, Color(0.95, 0.78, 0.45, 0.10))
	draw_circle(yr.position + Vector2(24.0, yr.size.y - 24.0), 34.0, Color(0.95, 0.78, 0.45, 0.11))

	var conflicts := find_conflicts(Grow.project)
	var warned: Dictionary = {}
	for c in conflicts:
		for cid in c.get("ids", []):
			warned[str(cid)] = true

	# Hardscape under beds.
	for h in Grow.project.get("hardscape", []):
		var hx := float(h.get("x", 0.0))
		var hz := float(h.get("z", 0.0))
		if _drag_id == str(h.get("id", "")):
			hx = _drag_target_x
			hz = _drag_target_z
		_draw_hardscape(h, hx, hz, warned.has(str(h.get("id", ""))))
	# Beds.
	for b in Grow.project.get("beds", []):
		var bx := float(b.get("x", 0.0))
		var bz := float(b.get("z", 0.0))
		if _drag_id == str(b.get("id", "")):
			bx = _drag_target_x
			bz = _drag_target_z
		_draw_bed(b, bx, bz, warned.has(str(b.get("id", ""))))
	# Plants, then transient A/B previews.
	for inst in Grow.project.get("plant_instances", []):
		var px := float(inst.get("x", 0.0))
		var pz := float(inst.get("z", 0.0))
		if _drag_id == str(inst.get("id", "")):
			px = _drag_target_x
			pz = _drag_target_z
		_draw_plant(inst, px, pz, warned.has(str(inst.get("id", ""))), false)
	for pv in Grow.preview_instances:
		if pv is Dictionary:
			_draw_plant(pv, float(pv.get("x", 0.0)), float(pv.get("z", 0.0)), false, true)

	# Yard outline, north compass and scale bar.
	draw_rect(yr, Color("#173B2C"), false, 2.0)
	_draw_compass(yr)
	_draw_scale_bar(yr)
	# Bottom hint line.
	var hint := "Click to select  ·  Drag to move  ·  Arrows nudge  ·  R rotates  ·  Space/middle-drag pans  ·  Wheel zooms"
	if _drag_id != "":
		hint = "Drag to move — release to commit. Esc cancels."
	var hint_y := minf(size.y - 10.0, yr.end.y + 30.0)
	_draw_text_centered(hint, size.x * 0.5, hint_y, 10, UIKit.C_INK_SOFT, "regular")

func _draw_text_centered(text: String, center_x: float, baseline_y: float, font_size: int, color: Color, font_name: String = "bold") -> void:
	var f := UIKit.font(font_name)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(f, Vector2(center_x - w * 0.5, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)

func _draw_text_badge(text: String, at: Vector2, font_size: int, color: Color, bg: Color, font_name: String = "bold") -> void:
	var f := UIKit.font(font_name)
	var sz := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var rect := Rect2(at - Vector2(4.0, sz.y - 2.0), Vector2(sz.x + 8.0, sz.y + 3.0))
	draw_rect(rect, bg, true)
	draw_string(f, Vector2(at.x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)

func _draw_hardscape(h: Dictionary, wx: float, wz: float, warned: bool) -> void:
	var c := world_to_screen(wx, wz)
	var w := float(h.get("width_m", 1.0)) * _scale
	var d := float(h.get("depth_m", 1.0)) * _scale
	var typ := str(h.get("type", "path"))
	var rot := deg_to_rad(float(h.get("rotation_deg", 0.0)))
	var selected := Grow.selected_id == str(h.get("id", "")) and _drag_id == ""
	var alpha := 0.92 if _drag_id == str(h.get("id", "")) else 1.0
	draw_set_transform(c + Vector2(2.5, 3.0), rot, Vector2.ONE)
	if typ in ["path", "patio"]:
		draw_rect(Rect2(-w * 0.5, -d * 0.5, w, d), Color(0.1, 0.08, 0.05, 0.12 * alpha), true)
	else:
		draw_rect(Rect2(-w * 0.5 + 2.0, -d * 0.5 + 3.0, w, maxf(d, 4.0)), Color(0.1, 0.08, 0.05, 0.12 * alpha), true)
	draw_set_transform(c, rot, Vector2.ONE)
	match typ:
		"path":
			draw_rect(Rect2(-w * 0.5, -d * 0.5, w, d), Color(0.85, 0.79, 0.69, alpha), true)
			draw_rect(Rect2(-w * 0.5, -d * 0.5, w, d), Color("#A38F72"), false, 1.3)
			# Gravel speckles: deterministic positions, clipped to the path rectangle.
			var cols := maxi(2, int(w / 13.0))
			var rows := maxi(2, int(d / 11.0))
			for ix in cols:
				for iz in rows:
					var fx := -w * 0.5 + (float(ix) + 0.25 + 0.5 * fposmod(sin(float(ix * 7 + iz * 13)) * 0.5 + 0.5, 1.0)) * (w / float(cols))
					var fz := -d * 0.5 + (float(iz) + 0.2 + 0.6 * fposmod(sin(float(ix * 3 + iz * 11)) * 0.5 + 0.5, 1.0)) * (d / float(rows))
					var rr := 0.8 + 1.3 * fposmod(sin(float(ix * 5 + iz * 17)) * 0.5 + 0.5, 1.0)
					var tone := 0.42 + 0.22 * fposmod(sin(float(ix * 2 + iz * 3)) * 0.5 + 0.5, 1.0)
					draw_circle(Vector2(clampf(fx, -w * 0.5 + 3.0, w * 0.5 - 3.0), clampf(fz, -d * 0.5 + 3.0, d * 0.5 - 3.0)), rr, Color(tone + 0.2, tone + 0.14, tone + 0.05, 0.65))
		"patio":
			draw_rect(Rect2(-w * 0.5, -d * 0.5, w, d), Color(0.77, 0.71, 0.62, alpha), true)
			draw_rect(Rect2(-w * 0.5, -d * 0.5, w, d), Color("#8E7C66"), false, 1.5)
			var step := 0.5 * _scale
			var sx := -w * 0.5
			while sx <= w * 0.5 + 0.1:
				draw_line(Vector2(sx, -d * 0.5), Vector2(sx, d * 0.5), Color(0.45, 0.39, 0.31, 0.3), 1.0)
				sx += step
			var sz := -d * 0.5
			while sz <= d * 0.5 + 0.1:
				draw_line(Vector2(-w * 0.5, sz), Vector2(w * 0.5, sz), Color(0.45, 0.39, 0.31, 0.3), 1.0)
				sz += step
		"fence":
			draw_line(Vector2(-w * 0.5, 0), Vector2(w * 0.5, 0), C_CEDAR_DARK, 9.0, true)
			draw_line(Vector2(-w * 0.5, 0), Vector2(w * 0.5, 0), C_CEDAR_LIGHT, 5.5, true)
			var posts := maxi(2, int(round(w / maxf(26.0, 0.65 * _scale))) + 1)
			for i in posts:
				var px := -w * 0.5 + (w * float(i) / float(posts - 1))
				draw_rect(Rect2(px - 4.0, -6.0, 8.0, 12.0), C_CEDAR, true)
				draw_rect(Rect2(px - 4.0, -6.0, 8.0, 12.0), C_CEDAR_DARK, false, 1.0)
		"trellis":
			draw_rect(Rect2(-w * 0.5, -maxf(d * 0.5, 5.0), w, maxf(d, 10.0)), Color(1, 0.97, 0.9, 0.55), true)
			draw_rect(Rect2(-w * 0.5, -maxf(d * 0.5, 5.0), w, maxf(d, 10.0)), C_CEDAR_DARK, false, 1.6)
			var stepx := maxf(11.0, 0.24 * _scale)
			var tx := -w * 0.5 + stepx * 0.5
			while tx < w * 0.5:
				draw_line(Vector2(tx, -maxf(d * 0.5, 5.0)), Vector2(tx, maxf(d * 0.5, 5.0)), Color(0.72, 0.47, 0.27, 0.85), 1.4)
				tx += stepx
			var half_h := maxf(d * 0.5, 5.0)
			var stepy := maxf(8.0, 0.2 * _scale)
			var ty := -half_h + stepy * 0.5
			while ty < half_h:
				draw_line(Vector2(-w * 0.5, ty), Vector2(w * 0.5, ty), Color(0.72, 0.47, 0.27, 0.7), 1.1)
				ty += stepy
		_:
			draw_rect(Rect2(-w * 0.5, -d * 0.5, w, d), Color(0.8, 0.75, 0.65, alpha), true)
	if selected:
		draw_rect(Rect2(-w * 0.5 - 5.0, -d * 0.5 - 5.0, w + 10.0, d + 10.0), C_LILAC_DARK, false, 2.6)
	if warned:
		draw_rect(Rect2(-w * 0.5 - 7.0, -d * 0.5 - 7.0, w + 14.0, d + 14.0), C_AMBER, false, 3.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_bed(b: Dictionary, wx: float, wz: float, warned: bool) -> void:
	var c := world_to_screen(wx, wz)
	var w := float(b.get("width_m", 1.0)) * _scale
	var d := float(b.get("depth_m", 1.0)) * _scale
	var rot := deg_to_rad(float(b.get("rotation_deg", 0.0)))
	var selected := Grow.selected_id == str(b.get("id", "")) and _drag_id == ""
	var kind := str(b.get("kind", "raised_bed"))
	var rect := Rect2(-w * 0.5, -d * 0.5, w, d)
	draw_set_transform(c + Vector2(3.0, 4.0), rot, Vector2.ONE)
	draw_rect(rect, Color(0.08, 0.07, 0.05, 0.16), true)
	draw_set_transform(c, rot, Vector2.ONE)
	if kind == "raised_bed":
		# Cedar frame with wood grain slats.
		draw_rect(rect, C_CEDAR, true)
		draw_rect(rect, C_CEDAR_DARK, false, 1.6)
		var frame := clampf(minf(w, d) * 0.105, 5.0, 10.0)
		var inner := rect.grow(-frame)
		draw_rect(inner, Color("#5B4637"), true)
		draw_rect(inner, Color("#3F3025"), false, 1.2)
		# Slats along top and bottom boards.
		var slat := maxf(14.0, 0.3 * _scale)
		var sx := rect.position.x + slat
		while sx < rect.end.x - 2.0:
			draw_line(Vector2(sx, rect.position.y), Vector2(sx, rect.position.y + frame), Color(0.45, 0.27, 0.15, 0.35), 1.0)
			draw_line(Vector2(sx, rect.end.y - frame), Vector2(sx, rect.end.y), Color(0.45, 0.27, 0.15, 0.35), 1.0)
			sx += slat
		# Soil texture dots.
		var cols := maxi(2, int(inner.size.x / 22.0))
		var rows := maxi(1, int(inner.size.y / 20.0))
		for ix in cols:
			for iz in rows:
				var fx := inner.position.x + (float(ix) + 0.25 + 0.5 * fposmod(sin(float(ix * 5 + iz * 9)) * 0.5 + 0.5, 1.0)) * inner.size.x / float(cols)
				var fz := inner.position.y + (float(iz) + 0.25 + 0.5 * fposmod(cos(float(ix * 3 + iz * 7)) * 0.5 + 0.5, 1.0)) * inner.size.y / float(rows)
				draw_circle(Vector2(fx, fz), 1.4, Color(0.3, 0.22, 0.16, 0.55))
	else:
		# In-ground border / bed: soil with soft green groundcover flecks.
		draw_rect(rect, C_SOIL_BORDER, true)
		draw_rect(rect, Color("#4B3D31"), false, 1.4)
		var inner2 := rect.grow(-2.0)
		var cols2 := maxi(3, int(inner2.size.x / 16.0))
		var rows2 := maxi(2, int(inner2.size.y / 14.0))
		for ix in cols2:
			for iz in rows2:
				var fx2 := inner2.position.x + fposmod(sin(float(ix * 13 + iz * 5)) * 43758.5, 1.0) * inner2.size.x
				var fz2 := inner2.position.y + fposmod(cos(float(ix * 7 + iz * 11)) * 43758.5, 1.0) * inner2.size.y
				var green := Color(0.38, 0.48, 0.33, 0.32)
				draw_line(Vector2(fx2, fz2), Vector2(fx2 + 3.0, fz2 - 4.0), green, 1.2)
	if selected:
		var ring := rect.grow(7.0)
		draw_rect(ring, C_LILAC_DARK, false, 2.8)
		for corner in [ring.position, Vector2(ring.end.x, ring.position.y), ring.end, Vector2(ring.position.x, ring.end.y)]:
			draw_rect(Rect2(corner - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), C_LILAC_DARK, true)
			draw_rect(Rect2(corner - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), C_YARD, false, 1.2)
	if warned:
		draw_rect(rect.grow(4.0), C_AMBER, false, 3.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Labels and dimensions (never rotated; always readable).
	var label_y := c.y + d * 0.5 + 17.0
	var name_text := str(b.get("name", b.get("id", "Bed")))
	var f := UIKit.font("bold")
	var name_w := f.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	draw_string(f, Vector2(c.x - name_w * 0.5, label_y), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, C_LILAC_DARK if selected else UIKit.C_INK)
	if selected:
		var dims := _format_dims(float(b.get("width_m", 0.0)), float(b.get("depth_m", 0.0)))
		if absf(float(b.get("rotation_deg", 0.0))) > 0.01:
			dims += "  ·  %.0f°" % float(b.get("rotation_deg", 0.0))
		_draw_text_centered(dims, c.x, label_y + 15.0, 10, C_LILAC_DARK, "bold")

func _plant_category(plant_id: String) -> String:
	var pdef := Grow.pack_plant(plant_id)
	if pdef.is_empty():
		return "unknown"
	return str(pdef.get("category", "unknown"))

func _plant_color(category: String) -> Color:
	match category:
		"vegetable":
			return C_VEG
		"herb":
			return C_HERB
		"perennial":
			return C_LILAC
		"grass":
			return C_GRASS
		_:
			return C_UNKNOWN

func _draw_plant(inst: Dictionary, wx: float, wz: float, warned: bool, preview: bool) -> void:
	var pos := world_to_screen(wx, wz)
	var plant_id := str(inst.get("plant_id", ""))
	var category := _plant_category(plant_id)
	var col := _plant_color(category)
	var selected := (not preview) and Grow.selected_id == str(inst.get("id", "")) and _drag_id == ""
	var alpha := 0.78 if preview else 1.0
	# Spacing guide under the marker for the selected planting.
	if selected:
		var radius_m := _plant_spacing_radius_m(plant_id)
		if radius_m > 0.0:
			_draw_dashed_circle(pos, maxf(15.0, radius_m * _scale), Color(C_LILAC_DARK, 0.9), 1.8)
	# Marker.
	draw_circle(pos + Vector2(1.0, 2.0), 8.5, Color(0.05, 0.06, 0.05, 0.18 * alpha))
	draw_circle(pos, 8.0, Color(col, alpha), true)
	draw_circle(pos, 8.0, Color(0.1, 0.14, 0.11, 0.65 * alpha), false, 1.3)
	draw_circle(pos, 3.0, Color(0.96, 0.93, 0.86, alpha), true)
	if category == "perennial":
		# Lilac bloom marker ring.
		draw_arc(pos, 11.2, 0.0, TAU, 24, Color(C_LILAC_DARK if selected else C_LILAC, alpha), 1.8, true)
	if preview:
		_draw_dashed_circle(pos, 13.0, Color(C_LILAC_DARK, 0.95), 2.0)
	elif warned:
		draw_arc(pos, 12.5, 0.0, TAU, 26, C_AMBER, 2.8, true)
	if selected:
		draw_arc(pos, 13.4, 0.0, TAU, 28, C_LILAC_DARK, 3.0, true)
		draw_arc(pos, 15.6, 0.0, TAU, 28, Color(C_YARD, 0.95), 1.4, true)
		# Name and spacing badge above the marker.
		var pdef := Grow.pack_plant(plant_id)
		var pname := _plant_display_name(pdef, plant_id)
		var badge_y := pos.y - (maxf(18.0, _plant_spacing_radius_m(plant_id) * _scale) if _plant_spacing_radius_m(plant_id) > 0.0 else 18.0) - 10.0
		badge_y = maxf(20.0, badge_y)
		var spacing_text := _spacing_text(pdef)
		var f := UIKit.font("bold")
		var tw := f.get_string_size(pname, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var bx := clampf(pos.x - tw * 0.5 - 6.0, 4.0, maxf(4.0, size.x - tw - 16.0))
		_draw_text_badge(pname, Vector2(bx + 4.0, badge_y), 11, UIKit.C_INK, Color(0.98, 0.96, 0.90, 0.96))
		if spacing_text != "":
			var f2 := UIKit.font("regular")
			var tw2 := f2.get_string_size(spacing_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			var bx2 := clampf(pos.x - tw2 * 0.5 - 6.0, 4.0, maxf(4.0, size.x - tw2 - 16.0))
			_draw_text_badge(spacing_text, Vector2(bx2 + 4.0, badge_y + 15.0), 10, C_LILAC_DARK, Color(0.98, 0.96, 0.90, 0.96), "regular")
	if preview:
		_draw_text_badge("PREVIEW ONLY", Vector2(clampf(pos.x - 32.0, 4.0, size.x - 80.0), maxf(20.0, pos.y - 24.0)), 9, C_LILAC_DARK, Color(0.98, 0.96, 0.90, 0.96))

func _plant_display_name(pdef: Dictionary, plant_id: String) -> String:
	if pdef.is_empty():
		return plant_id.replace("plant_", "").replace("_", " ").capitalize()
	var nm := str(pdef.get("common_name", plant_id))
	if pdef.get("cultivar") != null and str(pdef.get("cultivar", "")) != "":
		nm += " ‘" + str(pdef["cultivar"]) + "’"
	return nm

func _plant_spacing_radius_m(plant_id: String) -> float:
	var pdef := Grow.pack_plant(plant_id)
	if pdef.is_empty():
		return 0.0
	var spacing = pdef.get("spacing_in")
	var inches := 0.0
	if spacing is Dictionary:
		inches = maxf(float(spacing.get("max", 0.0)) if typeof(spacing.get("max")) in [TYPE_INT, TYPE_FLOAT] else 0.0, float(spacing.get("min", 0.0)) if typeof(spacing.get("min")) in [TYPE_INT, TYPE_FLOAT] else 0.0)
		if spacing.get("unknown", false) == true:
			inches = 0.0
	if inches <= 0.0:
		var ms = pdef.get("mature_size")
		if ms is Dictionary and ms.get("unknown", false) != true:
			var spread = ms.get("spread_in")
			if spread is Dictionary and typeof(spread.get("max")) in [TYPE_INT, TYPE_FLOAT]:
				inches = float(spread["max"])
	if inches <= 0.0:
		return 0.0
	return inches * 0.0254 * 0.5

func _spacing_text(pdef: Dictionary) -> String:
	if pdef.is_empty():
		return "Spacing unknown"
	var spacing = pdef.get("spacing_in")
	if not (spacing is Dictionary) or spacing.get("unknown", false) == true:
		return "Spacing unknown"
	var lo = spacing.get("min")
	var hi = spacing.get("max")
	var lo_ok := typeof(lo) in [TYPE_INT, TYPE_FLOAT]
	var hi_ok := typeof(hi) in [TYPE_INT, TYPE_FLOAT]
	if not lo_ok and not hi_ok:
		return "Spacing unknown"
	var lo_in := float(lo) if lo_ok else float(hi)
	var hi_in := float(hi) if hi_ok else float(lo)
	if Grow.units == "metric":
		if is_equal_approx(lo_in, hi_in):
			return "Spacing %.0f cm" % (lo_in * 2.54)
		return "Spacing %.0f–%.0f cm" % [lo_in * 2.54, hi_in * 2.54]
	if is_equal_approx(lo_in, hi_in):
		return "Spacing %.0f in" % lo_in
	return "Spacing %.0f–%.0f in" % [lo_in, hi_in]

func _format_dims(w: float, d: float) -> String:
	if Grow.units == "metric":
		return "%.2f × %.2f m" % [w, d]
	return "%s × %s" % [_fmt_feet(w), _fmt_feet(d)]

func _fmt_feet(m: float) -> String:
	var feet := m * 3.28084
	if feet < 1.0:
		return "%.0f in" % (m * 39.3701)
	return "%.1f ft" % feet

func _draw_dashed_circle(center: Vector2, radius: float, color: Color, width: float) -> void:
	var dashes := maxi(16, int(radius / 3.5))
	var step := TAU / float(dashes)
	for i in dashes:
		if i % 2 == 0:
			var a0 := float(i) * step
			var a1 := a0 + step * 0.95
			draw_arc(center, radius, a0, a1, 4, color, width, true)

func _draw_compass(yr: Rect2) -> void:
	var c := Vector2(yr.end.x - 30.0, yr.position.y + 32.0)
	draw_circle(c, 19.0, Color(0.98, 0.96, 0.91, 0.92), true)
	draw_arc(c, 19.0, 0.0, TAU, 32, Color(0.09, 0.23, 0.17, 0.55), 1.3, true)
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -13), c + Vector2(-5, 4), c + Vector2(0, 1), c + Vector2(5, 4)]), Color("#173B2C"))
	var f := UIKit.font("bold")
	draw_string(f, c + Vector2(-4.5, 31.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 11, Color("#173B2C"))

func _draw_scale_bar(yr: Rect2) -> void:
	# 1 m scale bar in the top-left inside the yard, below the toolbar area if needed.
	var x0 := yr.position.x + 14.0
	var y0 := yr.position.y + 16.0
	var len_px := 1.0 * _scale
	draw_line(Vector2(x0, y0), Vector2(x0 + len_px, y0), Color(0.09, 0.23, 0.17, 0.75), 2.0)
	draw_line(Vector2(x0, y0 - 4.0), Vector2(x0, y0 + 4.0), Color(0.09, 0.23, 0.17, 0.75), 1.5)
	draw_line(Vector2(x0 + len_px, y0 - 4.0), Vector2(x0 + len_px, y0 + 4.0), Color(0.09, 0.23, 0.17, 0.75), 1.5)
	var label := "1 m" if Grow.units == "metric" else "3.3 ft"
	draw_string(UIKit.font("bold"), Vector2(x0 + len_px + 6.0, y0 + 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, Color(0.09, 0.23, 0.17, 0.8))
