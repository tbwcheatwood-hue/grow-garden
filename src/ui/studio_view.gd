extends Control
## Studio: plan editor + seed vault + cultivar studio.

const UIKit = preload("res://src/ui/uikit.gd")
const PlanEditor = preload("res://src/plan/plan_editor.gd")

var _tabs: TabContainer
var _plan: Control
var _seed_box: VBoxContainer
var _cultivar_box: VBoxContainer

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tabs = TabContainer.new()
	UIKit.full_rect(_tabs)
	add_child(_tabs)

	# Plan tab
	var plan_tab := Control.new()
	UIKit.full_rect(plan_tab)
	_plan = PlanEditor.new()
	UIKit.full_rect(_plan)
	plan_tab.add_child(_plan)
	_tabs.add_child(plan_tab)
	_tabs.set_tab_title(0, "Plan")

	# Seed Vault tab
	var seed_tab := Control.new()
	UIKit.full_rect(seed_tab)
	var sm := UIKit.margin(16, 12, 16, 12)
	UIKit.full_rect(sm)
	seed_tab.add_child(sm)
	var svbox := UIKit.vbox(6)
	svbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sm.add_child(svbox)
	svbox.add_child(UIKit.section_label("SEED VAULT", UIKit.C_LILAC_DARK))
	_seed_box = UIKit.vbox(4)
	var sscroll := UIKit.scroll_box()
	sscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sscroll.add_child(_seed_box)
	svbox.add_child(sscroll)
	_tabs.add_child(seed_tab)
	_tabs.set_tab_title(1, "Seed Vault")

	# Cultivar Studio tab
	var cult_tab := Control.new()
	UIKit.full_rect(cult_tab)
	var cm := UIKit.margin(16, 12, 16, 12)
	UIKit.full_rect(cm)
	cult_tab.add_child(cm)
	var cbox := UIKit.vbox(6)
	cbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cm.add_child(cbox)
	cbox.add_child(UIKit.section_label("CULTIVAR STUDIO", UIKit.C_LILAC_DARK))
	_cultivar_box = UIKit.vbox(4)
	cbox.add_child(_cultivar_box)
	_build_cultivar_form(cbox)
	_tabs.add_child(cult_tab)
	_tabs.set_tab_title(2, "Cultivar Studio")

	refresh()

func refresh() -> void:
	_refresh_seed_vault()
	if _plan != null and _plan.has_method("refresh"):
		_plan.refresh()

func _refresh_seed_vault() -> void:
	if _seed_box == null:
		return
	for c in _seed_box.get_children():
		_seed_box.remove_child(c)
		c.queue_free()
	var items: Array = Grow.project.get("seed_vault", [])
	if items.is_empty():
		_seed_box.add_child(UIKit.wrapped_label("No seed vault items yet. Add cultivars in the Cultivar Studio tab; they will appear here.", 11, UIKit.C_INK_SOFT, "regular", 700.0))
		return
	for it in items:
		if not (it is Dictionary):
			continue
		var card := UIKit.panel(UIKit.C_CARD, 8, UIKit.C_LINE, 1, 10, 8)
		var box := UIKit.vbox(2)
		card.add_child(box)
		var name := str(it.get("cultivar_name", it.get("plant_id", "Seed")))
		box.add_child(UIKit.label(name, 12, UIKit.C_INK, "bold"))
		box.add_child(UIKit.label("Brand: %s · Pack year: %s · Qty: %s" % [str(it.get("brand", "")), str(it.get("pack_year", "")), str(it.get("quantity_remaining", 0))], 10, UIKit.C_INK_SOFT, "regular"))
		_seed_box.add_child(card)

func _build_cultivar_form(parent: VBoxContainer) -> void:
	parent.add_child(UIKit.label("Cultivar name", 10, UIKit.C_INK_SOFT, "bold"))
	var name_field := UIKit.field("Common name")
	parent.add_child(name_field)
	parent.add_child(UIKit.label("Botanical family", 10, UIKit.C_INK_SOFT, "bold"))
	var family_field := UIKit.field("Botanical family")
	parent.add_child(family_field)
	var save := UIKit.button("Save custom cultivar", "primary", "sm", 12)
	save.pressed.connect(func() -> void:
		var nm: String = name_field.text.strip_edges()
		if nm == "":
			Grow.show_toast("warning", "Enter a name.")
			return
		var plant := {"common_name": nm, "botanical_family": family_field.text.strip_edges(), "id": ""}
		var res := Grow.add_custom_plant(plant)
		if bool(res.get("ok", false)):
			Grow.show_toast("success", "Custom cultivar saved.")
			name_field.text = ""
			family_field.text = ""
		else:
			Grow.show_toast("error", str(res.get("message", "Could not save.")))
	)
	parent.add_child(save)