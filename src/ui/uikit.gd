extends RefCounted
class_name GrowUIKit
## G.R.O.W. visual language: deep ink-green panels, parchment surfaces, lilac bloom markers,
## warm cedar accents, botanical field-guide type (DM Serif Display + Lato).
## Every control is built in code. Buttons keep keyboard focus with a visible lilac focus ring.

const FONT_PATHS := {
	"display": "res://assets/fonts/dmserif/DMSerifDisplay-Regular.ttf",
	"display_italic": "res://assets/fonts/dmserif/DMSerifDisplay-Italic.ttf",
	"regular": "res://assets/fonts/lato/Lato-Regular.ttf",
	"medium": "res://assets/fonts/lato/Lato-Medium.ttf",
	"bold": "res://assets/fonts/lato/Lato-Bold.ttf",
	"italic": "res://assets/fonts/lato/Lato-Italic.ttf",
}

const C_INK := Color("#1E2A22")
const C_INK_SOFT := Color("#5E665B")
const C_INK_FAINT := Color("#8A8F84")
const C_FOREST := Color("#173B2C")
const C_FOREST_2 := Color("#22513D")
const C_FOREST_3 := Color("#0F2A1F")
const C_PANEL := Color("#12241C")
const C_PANEL_2 := Color("#1B3328")
const C_PAPER := Color("#F2EBDD")
const C_PAPER_DEEP := Color("#E7DDC9")
const C_CARD := Color("#FBF7EE")
const C_LINE := Color("#D8CCB6")
const C_LILAC := Color("#B58BC9")
const C_LILAC_SOFT := Color("#E9DDF0")
const C_LILAC_DARK := Color("#6D4A86")
const C_CEDAR := Color("#B97845")
const C_CEDAR_SOFT := Color("#F0DFCB")
const C_AMBER := Color("#D9A15B")
const C_AMBER_SOFT := Color("#F6E7CC")
const C_SAGE := Color("#DDE6D5")
const C_SAGE_DARK := Color("#6F8B6F")
const C_ERROR := Color("#A84632")
const C_ERROR_SOFT := Color("#F4DED8")
const C_OK := Color("#3F7A55")
const C_TEAL := Color("#3E7370")
const C_DARK_TEXT := Color("#F4EFE4")
const C_DARK_TEXT_SOFT := Color("#B9C4B7")

static var _fonts: Dictionary = {}

static func font(font_name: String = "regular") -> Font:
	if not _fonts.has(font_name):
		var path: String = FONT_PATHS.get(font_name, FONT_PATHS["regular"])
		_fonts[font_name] = load(path)
	return _fonts[font_name]

static func label(text: String, size: int = 15, color: Color = C_INK, font_name: String = "regular") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(font_name))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

static func wrapped_label(text: String, size: int = 13, color: Color = C_INK_SOFT, font_name: String = "regular", wrap_width: float = 0.0) -> Label:
	var l := label(text, size, color, font_name)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if wrap_width > 0.0:
		l.custom_minimum_size.x = wrap_width
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

static func stylebox(bg: Color, radius: int = 12, border: Color = Color.TRANSPARENT, border_width: int = 0, pad_h: float = 0.0, pad_v: float = 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.border_color = border
	sb.border_width_left = border_width
	sb.border_width_top = border_width
	sb.border_width_right = border_width
	sb.border_width_bottom = border_width
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	sb.anti_aliasing = true
	return sb

static func panel(bg: Color = C_CARD, radius: int = 14, border: Color = Color.TRANSPARENT, border_width: int = 0, pad_h: float = 16.0, pad_v: float = 14.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", stylebox(bg, radius, border, border_width, pad_h, pad_v))
	return p

static func focus_ring(radius: int = 10, color: Color = C_LILAC_DARK) -> StyleBoxFlat:
	var sb := stylebox(Color.TRANSPARENT, radius + 2, color, 2, 0, 0)
	sb.draw_center = false
	sb.expand_margin_left = 2.0
	sb.expand_margin_right = 2.0
	sb.expand_margin_top = 2.0
	sb.expand_margin_bottom = 2.0
	return sb

static func tag(text: String, bg: Color = C_SAGE, fg: Color = C_INK, size: int = 11) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", stylebox(bg, 20, Color.TRANSPARENT, 0, 10, 4))
	var l := label(text, size, fg, "bold")
	p.add_child(l)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p

static func chip(text: String, kind: String = "guide", size: int = 10) -> PanelContainer:
	var bg := C_SAGE
	var fg := C_FOREST
	match kind:
		"forecast":
			bg = Color("#D6E4EC"); fg = Color("#254B63")
		"historical_estimate":
			bg = C_CEDAR_SOFT; fg = Color("#6B4226")
		"growing_guide":
			bg = C_SAGE; fg = C_FOREST
		"user_plan":
			bg = C_AMBER_SOFT; fg = Color("#66491F")
		"observation":
			bg = Color("#DCE7E2"); fg = Color("#234C43")
		"model":
			bg = C_LILAC_SOFT; fg = C_LILAC_DARK
		"warning":
			bg = C_ERROR_SOFT; fg = C_ERROR
		"sample":
			bg = Color("#ECE6D6"); fg = Color("#5C533F")
		"live":
			bg = Color("#D8E9D8"); fg = Color("#285C36")
		"stale":
			bg = Color("#F3E2C8"); fg = Color("#7A4E1B")
	return tag(text, bg, fg, size)

static func button(text: String, kind: String = "light", size: String = "md", font_size: int = -1) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	match size:
		"xs":
			b.custom_minimum_size.y = 26
			if font_size < 0: font_size = 11
		"sm":
			b.custom_minimum_size.y = 32
			if font_size < 0: font_size = 12
		"lg":
			b.custom_minimum_size.y = 46
			if font_size < 0: font_size = 15
		_:
			b.custom_minimum_size.y = 38
			if font_size < 0: font_size = 13
	b.add_theme_font_override("font", font("bold"))
	b.add_theme_font_size_override("font_size", font_size)
	style_button(b, kind)
	return b

static func style_button(b: Button, kind: String) -> void:
	var radius := 10
	var pad_h := 15.0
	var normal: Color
	var hover: Color
	var pressed: Color
	var fg: Color
	var border := Color.TRANSPARENT
	var bw := 0
	var focus_col := C_LILAC_DARK
	match kind:
		"primary":
			normal = C_FOREST; hover = C_FOREST_2; pressed = C_FOREST_3; fg = C_CARD
			focus_col = C_LILAC
		"lilac":
			normal = Color("#7B5796"); hover = Color("#8C66A8"); pressed = Color("#654579"); fg = Color.WHITE
			focus_col = C_FOREST
		"cedar":
			normal = C_CEDAR; hover = Color("#C98A57"); pressed = Color("#9C6236"); fg = Color.WHITE
		"amber":
			normal = C_AMBER; hover = Color("#E5B274"); pressed = Color("#BF8845"); fg = C_INK
		"light":
			normal = Color("#FFFDF8"); hover = Color("#FFFFFF"); pressed = C_PAPER_DEEP; fg = C_INK; border = C_LINE; bw = 1
		"ghost":
			normal = Color(0, 0, 0, 0); hover = Color(0.12, 0.17, 0.14, 0.07); pressed = Color(0.12, 0.17, 0.14, 0.13); fg = C_INK
		"ghost_dark":
			normal = Color(1, 1, 1, 0.0); hover = Color(1, 1, 1, 0.10); pressed = Color(1, 1, 1, 0.18); fg = C_DARK_TEXT
			focus_col = C_LILAC
		"dark":
			normal = Color(0.07, 0.12, 0.10, 0.92); hover = Color(0.11, 0.19, 0.15, 0.96); pressed = Color(0.17, 0.28, 0.22, 0.98); fg = C_DARK_TEXT
			border = Color(1, 1, 1, 0.14); bw = 1; focus_col = C_LILAC
		"dark_pill":
			normal = Color(0.055, 0.075, 0.064, 0.86); hover = Color(0.11, 0.16, 0.13, 0.94); pressed = C_AMBER; fg = C_DARK_TEXT
			radius = 20; pad_h = 16.0; focus_col = C_LILAC
		"danger":
			normal = Color(0.66, 0.27, 0.2, 0.08); hover = Color(0.66, 0.27, 0.2, 0.15); pressed = Color(0.66, 0.27, 0.2, 0.24); fg = C_ERROR
			border = Color(0.66, 0.27, 0.2, 0.35); bw = 1
		_:
			normal = C_CARD; hover = Color("#FFFFFF"); pressed = C_PAPER_DEEP; fg = C_INK; border = C_LINE; bw = 1
	b.add_theme_stylebox_override("normal", stylebox(normal, radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("hover", stylebox(hover, radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("pressed", stylebox(pressed, radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("hover_pressed", stylebox(pressed, radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("disabled", stylebox(Color(normal.r, normal.g, normal.b, 0.35), radius, border, bw, pad_h, 7))
	b.add_theme_stylebox_override("focus", focus_ring(radius, focus_col))
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg)
	b.add_theme_color_override("font_pressed_color", fg if kind != "dark_pill" else C_INK)
	b.add_theme_color_override("font_hover_pressed_color", fg if kind != "dark_pill" else C_INK)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_disabled_color", Color(fg.r, fg.g, fg.b, 0.4))

static func compact_button(text: String, active: bool = false, dark: bool = true, min_w: float = 0.0, font_size: int = 11) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(min_w, 28)
	b.clip_text = true
	b.add_theme_font_override("font", font("bold"))
	b.add_theme_font_size_override("font_size", font_size)
	retint_compact(b, active, dark)
	return b

static func retint_compact(b: Button, active: bool, dark: bool = true) -> void:
	var normal: Color
	var hover: Color
	var pressed: Color
	var fg: Color
	var border := Color.TRANSPARENT
	var focus_col := C_LILAC_DARK
	if dark:
		focus_col = C_LILAC
		if active:
			normal = C_AMBER; hover = Color("#E5B274"); pressed = Color("#BF8845"); fg = C_INK
		else:
			normal = Color(1, 1, 1, 0.07); hover = Color(1, 1, 1, 0.15); pressed = Color(1, 1, 1, 0.22); fg = Color("#ECE8DD")
			border = Color(1, 1, 1, 0.12)
	else:
		if active:
			normal = C_FOREST; hover = C_FOREST_2; pressed = C_FOREST_3; fg = C_CARD
		else:
			normal = Color(1, 1, 1, 0.78); hover = Color(1, 1, 1, 1); pressed = C_PAPER_DEEP; fg = C_INK; border = C_LINE
	var bw := 1 if border.a > 0.0 else 0
	b.add_theme_stylebox_override("normal", stylebox(normal, 8, border, bw, 8, 4))
	b.add_theme_stylebox_override("hover", stylebox(hover, 8, border, bw, 8, 4))
	b.add_theme_stylebox_override("pressed", stylebox(pressed, 8, border, bw, 8, 4))
	b.add_theme_stylebox_override("hover_pressed", stylebox(pressed, 8, border, bw, 8, 4))
	b.add_theme_stylebox_override("disabled", stylebox(Color(normal.r, normal.g, normal.b, 0.3), 8, border, bw, 8, 4))
	b.add_theme_stylebox_override("focus", focus_ring(8, focus_col))
	for cn in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(cn, fg)
	b.add_theme_color_override("font_disabled_color", Color(fg.r, fg.g, fg.b, 0.35))

static func hbox(sep: int = 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func vbox(sep: int = 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

static func spacer(expand_h: bool = true, expand_v: bool = false, min_size: Vector2 = Vector2.ZERO) -> Control:
	var s := Control.new()
	if expand_h:
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if expand_v:
		s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size = min_size
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s

static func divider(color: Color = Color(0.12, 0.17, 0.14, 0.12), vertical: bool = false, thickness: float = 1.0) -> ColorRect:
	var d := ColorRect.new()
	d.color = color
	d.custom_minimum_size = Vector2(thickness, thickness)
	if vertical:
		d.custom_minimum_size.y = 0
		d.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		d.custom_minimum_size.x = 0
		d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d

static func margin(left: int, top: int, right: int, bottom: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", left)
	m.add_theme_constant_override("margin_top", top)
	m.add_theme_constant_override("margin_right", right)
	m.add_theme_constant_override("margin_bottom", bottom)
	return m

static func full_rect(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

static func scroll_box() -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.follow_focus = true
	return sc

static func spacer_box(height: float = 8.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func slider_style(s: HSlider, dark: bool = false) -> void:
	s.focus_mode = Control.FOCUS_ALL
	s.custom_minimum_size.y = 26
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.18) if dark else Color(0.12, 0.17, 0.14, 0.12)
	track.corner_radius_top_left = 3
	track.corner_radius_top_right = 3
	track.corner_radius_bottom_left = 3
	track.corner_radius_bottom_right = 3
	track.content_margin_top = 2.0
	track.content_margin_bottom = 2.0
	var fill := track.duplicate()
	fill.bg_color = C_LILAC if dark else C_FOREST
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill)
	s.add_theme_icon_override("grabber", _circle_tex(18, C_AMBER if dark else C_FOREST, C_CARD))
	s.add_theme_icon_override("grabber_highlight", _circle_tex(20, C_LILAC, C_CARD))
	s.add_theme_icon_override("grabber_disabled", _circle_tex(16, Color(0.6, 0.6, 0.6), C_FOREST))

static var _circle_cache: Dictionary = {}

static func _circle_tex(diameter: int, fill_color: Color, ring_color: Color) -> ImageTexture:
	var key := "%d_%s_%s" % [diameter, fill_color.to_html(), ring_color.to_html()]
	if _circle_cache.has(key):
		return _circle_cache[key]
	if _circle_cache.size() > 64:
		_circle_cache.clear()
	var img := Image.create(diameter, diameter, false, Image.FORMAT_RGBA8)
	var c := (diameter - 1) * 0.5
	for y in diameter:
		for x in diameter:
			var d := Vector2(x - c, y - c).length()
			var col := Color(0, 0, 0, 0)
			if d <= c - 0.5:
				col = fill_color
			if d <= c - 0.5 and d >= c - 2.8:
				col = ring_color
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_circle_cache[key] = tex
	return tex

static func field(placeholder: String = "", text: String = "", multiline: bool = false, min_height: float = 38.0) -> Control:
	if multiline:
		var te := TextEdit.new()
		te.text = text
		te.placeholder_text = placeholder
		te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		te.custom_minimum_size = Vector2(80, min_height)
		te.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		te.add_theme_font_override("font", font("regular"))
		te.add_theme_font_size_override("font_size", 13)
		te.add_theme_color_override("font_color", C_INK)
		te.add_theme_color_override("font_placeholder_color", C_INK_FAINT)
		te.add_theme_stylebox_override("normal", stylebox(Color("#FFFDF8"), 8, C_LINE, 1, 10, 8))
		te.add_theme_stylebox_override("focus", stylebox(Color("#FFFFFF"), 8, C_LILAC_DARK, 2, 9, 7))
		return te
	var le := LineEdit.new()
	le.placeholder_text = placeholder
	le.text = text
	le.custom_minimum_size.y = min_height
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.add_theme_font_override("font", font("regular"))
	le.add_theme_font_size_override("font_size", 13)
	le.add_theme_color_override("font_color", C_INK)
	le.add_theme_color_override("font_placeholder_color", C_INK_FAINT)
	le.add_theme_color_override("caret_color", C_FOREST)
	le.add_theme_stylebox_override("normal", stylebox(Color("#FFFDF8"), 8, C_LINE, 1, 10, 7))
	le.add_theme_stylebox_override("focus", stylebox(Color("#FFFFFF"), 8, C_LILAC_DARK, 2, 9, 6))
	return le

static func option(items: Array, selected_index: int = 0) -> OptionButton:
	var ob := OptionButton.new()
	ob.focus_mode = Control.FOCUS_ALL
	ob.custom_minimum_size.y = 34
	ob.add_theme_font_override("font", font("regular"))
	ob.add_theme_font_size_override("font_size", 12)
	ob.add_theme_color_override("font_color", C_INK)
	ob.add_theme_stylebox_override("normal", stylebox(Color("#FFFDF8"), 8, C_LINE, 1, 10, 6))
	ob.add_theme_stylebox_override("hover", stylebox(Color("#FFFFFF"), 8, C_LILAC_DARK, 1, 10, 6))
	ob.add_theme_stylebox_override("pressed", stylebox(C_PAPER_DEEP, 8, C_LILAC_DARK, 1, 10, 6))
	ob.add_theme_stylebox_override("focus", stylebox(Color.TRANSPARENT, 8, C_LILAC_DARK, 2, 10, 6))
	for item in items:
		ob.add_item(str(item))
	if selected_index >= 0 and selected_index < items.size():
		ob.select(selected_index)
	return ob

static func section_label(text: String, color: Color = C_INK_SOFT) -> Label:
	## Small uppercase overline used above headings and cards.
	var l := label(text.to_upper(), 10, color, "bold")
	return l

static func clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()

static func ink_panel(pad_h: float = 22.0, pad_v: float = 18.0, radius: int = 16) -> PanelContainer:
	return panel(C_PANEL, radius, Color(1, 1, 1, 0.08), 1, pad_h, pad_v)
