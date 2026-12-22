extends Control
## G.R.O.W. location search & climate settings. Calls Grow.set_location on selection.

const UIKit = preload("res://src/ui/uikit.gd")

var _search: LineEdit
var _results: VBoxContainer
var _status: Label
var _zone_field: LineEdit
var _spring_field: LineEdit
var _fall_field: LineEdit
var _freeze_label: Label

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var panel := UIKit.panel(UIKit.C_PANEL, 14, UIKit.C_LINE, 1, 18, 14)
	panel.custom_minimum_size = Vector2(520, 420)
	panel.position = Vector2(40, 40)
	add_child(panel)
	var box := UIKit.vbox(8)
	panel.add_child(box)
	box.add_child(UIKit.section_label("LOCATION & CLIMATE", UIKit.C_LILAC_DARK))
	box.add_child(UIKit.label("Search city, or enter lat, lon", 16, UIKit.C_INK, "display"))
	_search = UIKit.field("Search…")
	_search.custom_minimum_size.x = 480
	box.add_child(_search)
	_status = UIKit.label("Type to search. Results use Open-Meteo when online; presets offline.", 10, UIKit.C_INK_SOFT, "regular")
	box.add_child(_status)
	var scroll := UIKit.scroll_box()
	scroll.custom_minimum_size = Vector2(480, 180)
	box.add_child(scroll)
	_results = UIKit.vbox(4)
	scroll.add_child(_results)
	box.add_child(UIKit.divider())
	box.add_child(UIKit.section_label("MICROCLIMATE OVERRIDES", UIKit.C_FOREST_2))
	var row := UIKit.hbox(6)
	row.add_child(UIKit.label("Zone", 10, UIKit.C_INK_SOFT, "bold"))
	_zone_field = UIKit.field("8a")
	_zone_field.custom_minimum_size.x = 60
	row.add_child(_zone_field)
	row.add_child(UIKit.label("Spring frost MM-DD", 10, UIKit.C_INK_SOFT, "bold"))
	_spring_field = UIKit.field("04-10")
	_spring_field.custom_minimum_size.x = 90
	row.add_child(_spring_field)
	row.add_child(UIKit.label("Fall frost MM-DD", 10, UIKit.C_INK_SOFT, "bold"))
	_fall_field = UIKit.field("11-05")
	_fall_field.custom_minimum_size.x = 90
	row.add_child(_fall_field)
	box.add_child(row)
	var apply := UIKit.button("Apply overrides", "primary", "sm", 12)
	apply.pressed.connect(_apply_overrides)
	box.add_child(apply)
	box.add_child(UIKit.divider())
	box.add_child(UIKit.section_label("FREEZE RISK (historical)", UIKit.C_FOREST_2))
	_freeze_label = UIKit.wrapped_label("", 10, UIKit.C_INK_SOFT, "regular", 480.0)
	box.add_child(_freeze_label)
	_update_freeze_curve()

	_search.text_changed.connect(_on_search)
	LocationService.search_completed.connect(_on_results)

func _on_search(text: String) -> void:
	LocationService.search(text)

func _on_results(results: Array) -> void:
	for c in _results.get_children():
		_results.remove_child(c)
		c.queue_free()
	if results.is_empty():
		_status.text = "No results. Try a different name or \"lat, lon\"."
		return
	_status.text = "%d results" % results.size()
	for r in results:
		if not (r is Dictionary):
			continue
		var b := UIKit.compact_button(str(r.get("label", r.get("name", "Location"))), false, true, 460, 11)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var loc: Dictionary = r.duplicate(true)
		b.pressed.connect(func() -> void: _choose(loc))
		_results.add_child(b)

func _choose(loc: Dictionary) -> void:
	Grow.set_location(loc)
	_status.text = "Set location: %s" % str(loc.get("label", loc.get("name", "")))
	_update_freeze_curve()

func _apply_overrides() -> void:
	var loc: Dictionary = Grow.project.get("location", {}).duplicate(true)
	loc["usda_zone"] = _zone_field.text.strip_edges()
	loc["last_spring_frost_md"] = _spring_field.text.strip_edges()
	loc["first_fall_frost_md"] = _fall_field.text.strip_edges()
	loc["climate_source"] = "custom"
	loc["user_overrides"] = {"usda_zone": loc["usda_zone"], "last_spring_frost_md": loc["last_spring_frost_md"], "first_fall_frost_md": loc["first_fall_frost_md"]}
	Grow.set_location(loc)
	_update_freeze_curve()

func _update_freeze_curve() -> void:
	if _freeze_label == null:
		return
	var fn: Dictionary = Grow.region.get("freeze_normals", {}) if Grow.region.get("freeze_normals") is Dictionary else {}
	var spring: Dictionary = fn.get("spring", {}) if fn.get("spring") is Dictionary else {}
	var fall: Dictionary = fn.get("fall", {}) if fn.get("fall") is Dictionary else {}
	var text := "Spring last freeze (p10/p50/p90): %s / %s / %s. Fall first freeze (p10/p50/p90): %s / %s / %s. Median freeze-free days: %s." % [
		str(spring.get("p10", "—")), str(spring.get("p50", "—")), str(spring.get("p90", "—")),
		str(fall.get("p10", "—")), str(fall.get("p50", "—")), str(fall.get("p90", "—")),
		str(fn.get("freeze_free_days_median", "—"))
	]
	_freeze_label.text = text