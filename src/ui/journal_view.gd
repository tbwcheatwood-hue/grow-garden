extends Control
## Field Journal & Plant Library is not wired in yet in this build.
## This view is a placeholder so the tab is not blank.

func _ready() -> void:
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.anchor_left = 0.5
	box.anchor_top = 0.5
	box.anchor_right = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = -260
	box.offset_top = -60
	box.offset_right = 260
	box.offset_bottom = 60
	add_child(box)
	var title := Label.new()
	title.text = "Journal & Library"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	box.add_child(title)
	var msg := Label.new()
	msg.text = "Recording observations and the plant library are not implemented in this build yet."
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.custom_minimum_size = Vector2(520, 0)
	box.add_child(msg)

func refresh() -> void:
	pass
