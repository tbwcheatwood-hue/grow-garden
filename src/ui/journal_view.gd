extends Control
## Field Journal & Plant Library.

const UIKit = preload("res://src/ui/uikit.gd")

var _mode := "journal"
var _root: VBoxContainer

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root = UIKit.vbox(8)
	var margin := UIKit.margin(24, 16, 24, 12)
	margin.add_child(_root)
	add_child(margin)
	UIKit.full_rect(margin)
	_build_header()
	refresh()

func _build_header() -> void:
	var top := UIKit.hbox(8)
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(UIKit.section_label("FIELD JOURNAL & PLANT LIBRARY", UIKit.C_LILAC_DARK))
	top.add_child(UIKit.spacer())
	var jbtn := UIKit.compact_button("Journal", _mode == "journal", false, 90, 11)
	jbtn.pressed.connect(func() -> void: _set_mode("journal"))
	top.add_child(jbtn)
	var lbtn := UIKit.compact_button("Library", _mode == "library", false, 90, 11)
	lbtn.pressed.connect(func() -> void: _set_mode("library"))
	top.add_child(lbtn)
	_root.add_child(top)

func _set_mode(m: String) -> void:
	_mode = m
	refresh()

func refresh() -> void:
	if _root == null:
		return
	# remove content after header
	var children := _root.get_children()
	for i in range(1, children.size()):
		_root.remove_child(children[i])
		children[i].queue_free()
	if _mode == "journal":
		_build_journal()
	else:
		_build_library()

func _build_journal() -> void:
	var add_btn := UIKit.button("New entry", "primary", "sm", 12)
	add_btn.pressed.connect(_add_entry)
	_root.add_child(add_btn)
	var obs: Array = Grow.project.get("observations", [])
	if obs.is_empty():
		_root.add_child(UIKit.wrapped_label("No journal entries yet. Add an observation linked to a bed or plant.", 12, UIKit.C_INK_SOFT, "regular", 700.0))
		return
	for o in obs:
		if not (o is Dictionary):
			continue
		var card := UIKit.panel(UIKit.C_CARD, 10, UIKit.C_LINE, 1, 12, 10)
		var box := UIKit.vbox(3)
		card.add_child(box)
		var title := str(o.get("kind", "note")).capitalize() + " · " + str(o.get("observed_at", "")).substr(0, 10)
		box.add_child(UIKit.label(title, 13, UIKit.C_INK, "bold"))
		var note := str(o.get("note", ""))
		if note != "":
			box.add_child(UIKit.wrapped_label(note, 11, UIKit.C_INK_SOFT, "regular", 700.0))
		var link := str(o.get("linked_label", ""))
		if link != "":
			box.add_child(UIKit.label(link, 10, UIKit.C_INK_FAINT, "regular"))
		var del := UIKit.compact_button("Delete", false, true, 70, 10)
		del.pressed.connect(_delete_entry.bind(str(o.get("id", ""))))
		box.add_child(del)
		_root.add_child(card)

func _add_entry() -> void:
	var beds: Array = Grow.project.get("beds", [])
	var bed_id := ""
	if not beds.is_empty() and beds[0] is Dictionary:
		bed_id = str(beds[0].get("id", ""))
	if bed_id == "":
		Grow.show_toast("warning", "Add a bed first to link an observation.")
		return
	var obs := {"kind": "note", "note": "New observation", "garden_object_id": bed_id}
	var res: Dictionary = Grow.add_observation(obs)
	if bool(res.get("ok", false)):
		Grow.show_toast("success", "Journal entry added.")
		refresh()
	else:
		Grow.show_toast("error", str(res.get("message", "Could not add entry.")))

func _delete_entry(id: String) -> void:
	var res: Dictionary = Grow.delete_observation(id)
	if bool(res.get("ok", false)):
		Grow.show_toast("info", "Entry deleted.")
		refresh()
	else:
		Grow.show_toast("error", str(res.get("message", "Could not delete.")))

func _build_library() -> void:
	var plants: Array = Grow.pack_plants()
	if plants.is_empty():
		_root.add_child(UIKit.wrapped_label("No plants in the regional pack.", 12, UIKit.C_INK_SOFT, "regular", 700.0))
		return
	for p in plants:
		if not (p is Dictionary):
			continue
		var card := UIKit.panel(UIKit.C_CARD, 10, UIKit.C_LINE, 1, 12, 10)
		var box := UIKit.vbox(3)
		card.add_child(box)
		var name := str(p.get("common_name", p.get("id", "Plant")))
		var cultivar := str(p.get("cultivar", ""))
		if cultivar != "":
			name += " ‘" + cultivar + "’"
		box.add_child(UIKit.label(name, 13, UIKit.C_INK, "bold"))
		var cat := str(p.get("category", ""))
		box.add_child(UIKit.label(cat.capitalize(), 10, UIKit.C_INK_SOFT, "regular"))
		var spacing: Variant = p.get("spacing_in", {})
		if spacing is Dictionary:
			var lo: Variant = spacing.get("min", "")
			var hi: Variant = spacing.get("max", "")
			box.add_child(UIKit.label("Spacing: %s–%s in" % [str(lo), str(hi)], 10, UIKit.C_INK_FAINT, "regular"))
		_root.add_child(card)