extends RefCounted
class_name GrowPlanCanvas
## Coordinate transforms shared by the plan editor. Pure functions.

static func world_to_screen(wx: float, wz: float, zoom: float, pan: Vector2, scale: float, center: Vector2, size: Vector2) -> Vector2:
	return center + pan + Vector2(wx, wz) * scale * zoom

static func screen_to_world(pos: Vector2, zoom: float, pan: Vector2, scale: float, center: Vector2) -> Vector2:
	return (pos - center - pan) / (scale * zoom)

static func yard_rect_px(center: Vector2, yard_w_m: float, yard_d_m: float, scale: float, zoom: float) -> Rect2:
	var hw := yard_w_m * 0.5 * scale * zoom
	var hd := yard_d_m * 0.5 * scale * zoom
	return Rect2(center - Vector2(hw, hd), Vector2(hw*2, hd*2))