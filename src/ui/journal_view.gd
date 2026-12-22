extends Control
## Garden Journal.

const UIKit = preload("res://src/ui/uikit.gd")
const GrowAIActions = preload("res://src/core/ai_actions.gd")

var _root: VBoxContainer
var _category: OptionButton
var _entries_box: VBoxContainer

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root = UIKit.vbox(8)
	var margin := UIKit.margin(24, 16, 24, 12)
	margin.add_child(_root)
	add_child(margin)
	UIKit.full_rect(margin)
	_build_header()
	_build_quick_log()
	_build_add_bar()
	_entries_box = UIKit.vbox(6)
	var scroll := UIKit.scroll_box()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_entries_box)
	_root.add_child(scroll)
	refresh()

func _build_header() -> void:
	var top := UIKit.hbox(8)
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(UIKit.section_label("GARDEN JOURNAL", UIKit.C_LILAC_DARK))
	top.add_child(UIKit.spacer())
	var y := GrowJournal.yield_rollup(Grow.project)
	var total_g := float(y.get("total_g", 0.0))
	top.add_child(UIKit.label("Season yield: %.0f g" % total_g, 11, UIKit.C_INK_SOFT, "bold"))
	_root.add_child(top)

func _build_quick_log() -> void:
	var row := UIKit.hbox(6)
	var input := UIKit.field("Quick-log: \"pulled 3 lbs Cherokee Purple from Bed 1, spotted hornworms\"")
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(input)
	var parse_btn := UIKit.button("Parse with AI", "primary", "sm", 12)
	parse_btn.pressed.connect(func() -> void:
		var text := input.text.strip_edges()
		if text == "":
			Grow.show_toast("warning", "Enter text first.")
			return
		var schema := GrowAIActions.schema_journal_quick_log()
		var messages := [{"role": "user", "content": text}]
		var svc = get_node_or_null("/root/AIService")
		if svc == null:
			Grow.show_toast("warning", "AI unavailable.")
			return
		Grow.show_toast("info", "Parsing…")
		var res = await svc.request_structured_json("journal_quick_log", schema, messages)
		if not bool(res.get("ok", false)):
			Grow.show_toast("error", str(res.get("error", "parse failed")))
			return
		var v := GrowAIActions.validate_journal_quick_log(Grow.project, res.get("data", {}))
		if not bool(v.get("ok", false)):
			Grow.show_toast("error", str(v.get("error", "invalid")))
			return
		var n = v.get("normalized", {})
		var entry := {
			"category": str(n.get("category", "observation")),
			"notes": str(n.get("notes", text)),
			"date_iso": GrowDates.today_iso(),
			"bed_id": str(n.get("bed_id", "")),
			"planting_id": str(n.get("planting_id", "")),
			"harvest_weight_g": n.get("harvest_weight_g", null),
			"germination_pct": n.get("germination_pct", null),
			"photo_paths": [],
			"weather_snapshot": {},
		}
		var r2 := Grow.add_journal_entry(entry)
		if bool(r2.get("ok", false)):
			input.text = ""
			Grow.show_toast("success", "Journal entry added from AI parse.")
			refresh()
		else:
			Grow.show_toast("error", str(r2.get("message", "Could not add.")))
	)
	row.add_child(parse_btn)
	# Vision triage button
	var vision_btn := UIKit.compact_button("Diagnose photo", false, true, 120, 10)
	vision_btn.pressed.connect(func() -> void:
		Grow.show_toast("info", "Vision triage requires a photo path; use journal entry photos.")
	)
	row.add_child(vision_btn)
	_root.add_child(row)

func _build_add_bar() -> void:
	var row := UIKit.hbox(6)
	_category = OptionButton.new()
	for c in GrowSchema.JOURNAL_CATEGORIES:
		_category.add_item(str(c).capitalize().replace("_", " "))
	_category.custom_minimum_size.x = 140
	row.add_child(_category)
	var note := UIKit.field("Quick note…")
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(note)
	var add := UIKit.button("Add entry", "primary", "sm", 12)
	add.pressed.connect(func() -> void:
		var cat_idx: int = _category.selected
		var cat: String = str(GrowSchema.JOURNAL_CATEGORIES[cat_idx])
		var n: String = note.text.strip_edges()
		if n == "":
			Grow.show_toast("warning", "Write a note first.")
			return
		var entry := {"category": cat, "notes": n, "date_iso": GrowDates.today_iso(), "bed_id": "", "planting_id": "", "plant_id": "", "harvest_weight_g": null, "germination_pct": null, "photo_paths": [], "weather_snapshot": {}}
		var res := Grow.add_journal_entry(entry)
		if bool(res.get("ok", false)):
			note.text = ""
			Grow.show_toast("success", "Journal entry added.")
			refresh()
		else:
			Grow.show_toast("error", str(res.get("message", "Could not add.")))
	)
	row.add_child(add)
	_root.add_child(row)

func refresh() -> void:
	if _entries_box == null:
		return
	for c in _entries_box.get_children():
		_entries_box.remove_child(c)
		c.queue_free()
	var entries: Array = GrowJournal.search(Grow.project, {})
	if entries.is_empty():
		_entries_box.add_child(UIKit.wrapped_label("No journal entries yet.", 12, UIKit.C_INK_SOFT, "regular", 700.0))
		return
	for je in entries:
		var card := UIKit.panel(UIKit.C_CARD, 10, UIKit.C_LINE, 1, 12, 10)
		var box := UIKit.vbox(3)
		card.add_child(box)
		var title := str(je.get("category", "observation")).capitalize().replace("_", " ") + " · " + str(je.get("date_iso", "")).substr(0, 10)
		box.add_child(UIKit.label(title, 13, UIKit.C_INK, "bold"))
		var notes := str(je.get("notes", ""))
		if notes != "":
			box.add_child(UIKit.wrapped_label(notes, 11, UIKit.C_INK_SOFT, "regular", 700.0))
		var w = je.get("harvest_weight_g", null)
		if w != null:
			box.add_child(UIKit.label("Harvest: %s g" % str(w), 10, UIKit.C_INK_FAINT, "regular"))
		var g = je.get("germination_pct", null)
		if g != null:
			box.add_child(UIKit.label("Germination: %s%%" % str(g), 10, UIKit.C_INK_FAINT, "regular"))
		var ws = je.get("weather_snapshot", {})
		if ws is Dictionary and not ws.is_empty():
			var wlabel := str(ws.get("label", ws.get("state", "")))
			if wlabel != "":
				box.add_child(UIKit.label("Weather: %s" % wlabel, 10, UIKit.C_INK_FAINT, "regular"))
		var del := UIKit.compact_button("Delete", false, true, 70, 10)
		del.pressed.connect(func() -> void:
			var res := Grow.delete_journal_entry(str(je.get("id", "")))
			if bool(res.get("ok", false)):
				Grow.show_toast("info", "Entry deleted.")
				refresh()
			else:
				Grow.show_toast("error", str(res.get("message", "Could not delete.")))
		)
		box.add_child(del)
		_entries_box.add_child(card)