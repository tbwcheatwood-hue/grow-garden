extends Control
class_name GrowWorklistView
## Daily worklist: rule-driven tasks with complete / skip / snooze / custom add.
## Reads GrowWorklist.generate; persists through Grow store methods.

const UIKit = preload("res://src/ui/uikit.gd")

var _root: MarginContainer
var _list: VBoxContainer
var _filter_priority := ""

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root = UIKit.margin(24, 16, 24, 16)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	UIKit.full_rect(_root)
	if not Grow.project_changed.is_connected(_on_changed):
		Grow.project_changed.connect(_on_changed)
	if not Grow.worklist_changed.is_connected(_on_changed):
		Grow.worklist_changed.connect(_on_changed)
	refresh()

func _on_changed(_r = null) -> void:
	if is_visible_in_tree():
		refresh()

func refresh() -> void:
	if _root == null:
		return
	if Grow.project.is_empty():
		UIKit.clear_children(_root)
		_root.add_child(UIKit.wrapped_label("No project loaded.", 12, UIKit.C_INK_SOFT, "regular", 300.0))
		return
	UIKit.clear_children(_root)
	var page := UIKit.vbox(10)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root.add_child(page)
	page.add_child(UIKit.section_label("DAILY WORKLIST", UIKit.C_LILAC_DARK))
	page.add_child(UIKit.label("Rule-driven tasks for today and this week.", 26, UIKit.C_INK, "display"))

	var weather: Dictionary = WeatherService.snapshot if WeatherService.snapshot is Dictionary else {}
	var items: Array = GrowWorklist.daily_tasks(Grow.project, Grow.pack, weather, Grow.today)
	# filter
	var filtered: Array = []
	for it in items:
		if not (it is Dictionary):
			continue
		if _filter_priority != "" and str(it.get("priority", "")) != _filter_priority:
			continue
		filtered.append(it)

	# filter bar
	var fbar := UIKit.hbox(6)
	page.add_child(fbar)
	for p in ["", "urgent", "today", "this_week"]:
		var lbl: String = "All" if p == "" else p.replace("_", " ").capitalize()
		var b := UIKit.compact_button(lbl, _filter_priority == p, false, 70, 10)
		b.pressed.connect(func() -> void:
			_filter_priority = p
			refresh()
		)
		fbar.add_child(b)
	fbar.add_child(UIKit.spacer())

	# add custom task
	var add_row := UIKit.hbox(6)
	page.add_child(add_row)
	var custom_field := UIKit.field("Custom task title")
	add_row.add_child(custom_field)
	var add_btn := UIKit.button("Add task", "primary", "sm", 12)
	add_btn.pressed.connect(func() -> void:
		var t = custom_field.text.strip_edges()
		if t == "":
			Grow.show_toast("warning", "Enter a task title.")
			return
		var res := Grow.add_worklist_custom_task({"title": t, "kind": "task", "status": "open", "priority": "this_week"})
		if bool(res.get("ok", false)):
			Grow.show_toast("success", "Custom task added.")
			custom_field.text = ""
		else:
			Grow.show_toast("error", str(res.get("message", "Could not add.")))
	)
	add_row.add_child(add_btn)

	var scroll := UIKit.scroll_box()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	_list = UIKit.vbox(8)
	scroll.add_child(_list)

	if filtered.is_empty():
		_list.add_child(UIKit.wrapped_label("No tasks for this filter.", 12, UIKit.C_INK_SOFT, "regular", 600.0))
		return
	for it in filtered:
		_list.add_child(_build_item(it))

func _build_item(it: Dictionary) -> Control:
	var card := UIKit.panel(UIKit.C_CARD, 10, UIKit.C_LINE, 1, 14, 10)
	var box := UIKit.vbox(4)
	card.add_child(box)
	var title := str(it.get("title", "Task"))
	var status := str(it.get("status", "open"))
	var prio := str(it.get("priority", "this_week"))
	box.add_child(hbox_with([UIKit.chip(prio, "model", 9), UIKit.label(title, 14, UIKit.C_INK, "bold")]))
	var detail := str(it.get("detail", ""))
	if detail != "":
		box.add_child(UIKit.wrapped_label(detail, 10, UIKit.C_INK_SOFT, "regular", 900.0))
	var tid := str(it.get("id", ""))
	var actions := UIKit.hbox(6)
	actions.add_child(UIKit.spacer())
	if tid != "" and status == "open":
		var cbtn := UIKit.compact_button("Complete", true, false, 0, 10)
		cbtn.pressed.connect(func() -> void:
			var r := Grow.complete_worklist_task(tid)
			if bool(r.get("ok", false)):
				Grow.show_toast("success", "Task completed.")
			else:
				Grow.show_toast("error", str(r.get("message", "Could not complete.")))
		)
		actions.add_child(cbtn)
		var sbtn := UIKit.compact_button("Skip", false, false, 0, 10)
		sbtn.pressed.connect(func() -> void:
			# mark skipped via set_task_state if possible; else snooze 0
			var r := Grow.snooze_worklist_task(tid, 1)
			if bool(r.get("ok", false)):
				Grow.show_toast("info", "Task snoozed.")
		)
		actions.add_child(sbtn)
	elif status in ["done", "snoozed", "skipped"]:
		box.add_child(UIKit.label("Status: " + status, 10, UIKit.C_INK_SOFT, "regular"))
	box.add_child(actions)
	return card

func hbox_with(nodes: Array) -> HBoxContainer:
	var h := UIKit.hbox(6)
	for n in nodes:
		h.add_child(n)
	return h