extends Control
## Original G.R.O.W. leaf mark: two leaves and a growth line inside an ink-green roundel.

func _ready() -> void:
	custom_minimum_size = Vector2(40, 40)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	draw_circle(c, r, Color("#173B2C"))
	draw_arc(c, r - 1.0, 0.0, TAU, 48, Color(0.85, 0.65, 0.38, 0.85), 1.5, true)
	# Stem.
	var stem := PackedVector2Array([c + Vector2(-0.22 * r, 0.5 * r), c + Vector2(-0.02 * r, -0.36 * r)])
	draw_polyline(stem, Color("#F2EBDD"), 2.4, true)
	# Left leaf (cedar / amber).
	var l1 := PackedVector2Array([
		c + Vector2(-0.05 * r, 0.16 * r),
		c + Vector2(-0.52 * r, 0.14 * r),
		c + Vector2(-0.62 * r, -0.36 * r),
		c + Vector2(-0.18 * r, -0.2 * r),
	])
	draw_colored_polygon(l1, Color("#D9A15B"))
	# Right leaf (lilac bloom marker).
	var l2 := PackedVector2Array([
		c + Vector2(0.0 * r, -0.04 * r),
		c + Vector2(0.12 * r, -0.56 * r),
		c + Vector2(0.62 * r, -0.62 * r),
		c + Vector2(0.46 * r, -0.12 * r),
	])
	draw_colored_polygon(l2, Color("#B58BC9"))
	# Vein.
	draw_line(c + Vector2(0.02 * r, -0.08 * r), c + Vector2(0.42 * r, -0.48 * r), Color("#173B2C"), 1.2, true)
	# Seed dot.
	draw_circle(c + Vector2(0.24 * r, 0.42 * r), 2.6, Color("#F2EBDD"))
