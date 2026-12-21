extends SceneTree
func _initialize() -> void:
	var uikit := load("res://src/ui/uikit.gd")
	if uikit == null:
		printerr("HWUIKit failed to load.")
		quit(1)
		return
	var display_font: Font = uikit.font("display")
	if display_font == null:
		printerr("Display font failed to load.")
		quit(1)
		return
	print("HWUIKit loaded OK; display font loaded OK.")
	quit(0)
