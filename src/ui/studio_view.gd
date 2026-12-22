extends Control
## Studio (2D plan + plant placement) — wraps the shared GrowPlanEditor.

const UIKit = preload("res://src/ui/uikit.gd")
const PlanEditor = preload("res://src/plan/plan_editor.gd")

var _editor: GrowPlanEditor = null

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_editor = PlanEditor.new()
	UIKit.full_rect(_editor)
	add_child(_editor)

func refresh() -> void:
	if _editor != null and _editor.has_method("refresh"):
		_editor.refresh()