extends RefCounted
class_name GrowLibraryCalculators
const UIKit = preload("res://src/ui/uikit.gd")
## Interactive field calculators used by the Library tab (standalone + embedded).

static func make(calculator_id: String) -> Control:
	# Alias map: data may use alternate ids.
	var cid := calculator_id
	match cid:
		"cover_crop_seed_rate":
			cid = "cover_crop_seed"
		"raised_bed_volume":
			cid = "raised_bed_soil"
		"irrigation_runtime", "rainwater_catchment":
			cid = "irrigation_rainwater"
		"poultry_space":
			cid = "poultry_space_feed"
		_:
			pass
	match cid:
		"raised_bed_soil":
			return _raised_bed()
		"compost_cn":
			return _compost_cn()
		"fertilizer_rate":
			return _fertilizer()
		"cover_crop_seed":
			return _cover_crop()
		"irrigation_rainwater":
			return _irrigation()
		"poultry_space_feed":
			return _poultry()
		_:
			return null

static func _panel(title: String) -> VBoxContainer:
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(UIKit.section_label(title, UIKit.C_LILAC_DARK))
	return box

static func _row(label_text: String, field: LineEdit) -> HBoxContainer:
	var h = UIKit.hbox(6)
	h.add_child(UIKit.label(label_text, 11, UIKit.C_INK, "regular"))
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(field)
	return h

static func _result(box: VBoxContainer) -> Label:
	var l = UIKit.wrapped_label("", 12, UIKit.C_INK, "bold", 0.0)
	box.add_child(l)
	return l

static func _raised_bed() -> Control:
	var box = _panel("Raised Bed Soil & Mulch Volume")
	var l = UIKit.field("Length (ft)", "4")
	var w = UIKit.field("Width (ft)", "4")
	var d = UIKit.field("Depth (ft)", "1")
	box.add_child(_row("Length (ft)", l))
	box.add_child(_row("Width (ft)", w))
	box.add_child(_row("Depth (ft)", d))
	var res = _result(box)
	var update = func() -> void:
		var L = float(l.text) if l.text.is_valid_float() else 0.0
		var W = float(w.text) if w.text.is_valid_float() else 0.0
		var D = float(d.text) if d.text.is_valid_float() else 0.0
		if L <= 0 or W <= 0 or D <= 0:
			res.text = "Enter positive dimensions."
			return
		var cuft = L * W * D
		var cuyd = cuft / 27.0
		var bags15 = ceil(cuft / 1.5)
		var bags2 = ceil(cuft / 2.0)
		res.text = "Volume: %.2f cu ft (%.3f cu yd). Bags (1.5 cu ft): %d. Bags (2.0 cu ft): %d. Mel's Mix thirds: %.2f cu ft each of peat, vermiculite, compost." % [cuft, cuyd, int(bags15), int(bags2), cuft / 3.0]
	for f in [l, w, d]:
		f.text_changed.connect(func(_t): update.call())
	update.call()
	return box

static func _compost_cn() -> Control:
	var box = _panel("Compost C:N Ratio Balancer")
	var brown = UIKit.field("Brown buckets", "3")
	var green = UIKit.field("Green buckets", "1")
	var brown_cn = UIKit.field("Brown C:N (e.g. leaves 60)", "60")
	var green_cn = UIKit.field("Green C:N (e.g. grass 15)", "15")
	box.add_child(_row("Brown buckets", brown))
	box.add_child(_row("Green buckets", green))
	box.add_child(_row("Brown C:N", brown_cn))
	box.add_child(_row("Green C:N", green_cn))
	var res = _result(box)
	var update = func() -> void:
		var b = float(brown.text) if brown.text.is_valid_float() else 0.0
		var g = float(green.text) if green.text.is_valid_float() else 0.0
		var bcn = float(brown_cn.text) if brown_cn.text.is_valid_float() else 0.0
		var gcn = float(green_cn.text) if green_cn.text.is_valid_float() else 0.0
		if b <= 0 or g <= 0 or bcn <= 0 or gcn <= 0:
			res.text = "Enter positive values."
			return
		var total_c = b * bcn + g * gcn
		var total_n = b + g
		var ratio = total_c / total_n
		var status = "in sweet spot (25-30:1)" if ratio >= 25 and ratio <= 30 else ("too nitrogen-rich" if ratio < 25 else "too carbon-rich")
		res.text = "Blended C:N = %.1f:1 — %s." % [ratio, status]
	for f in [brown, green, brown_cn, green_cn]:
		f.text_changed.connect(func(_t): update.call())
	update.call()
	return box

static func _fertilizer() -> Control:
	var box = _panel("Fertilizer & Amendment Rate")
	var area = UIKit.field("Bed area (sq ft)", "100")
	var rec = UIKit.field("Recommendation (lbs/1000 sq ft)", "2")
	var pct = UIKit.field("Product N% (e.g. 10 for 10-10-10)", "10")
	box.add_child(_row("Area (sq ft)", area))
	box.add_child(_row("Rec lbs/1000sqft", rec))
	box.add_child(_row("Product N%", pct))
	var res = _result(box)
	var update = func() -> void:
		var a = float(area.text) if area.text.is_valid_float() else 0.0
		var r = float(rec.text) if rec.text.is_valid_float() else 0.0
		var p = float(pct.text) if pct.text.is_valid_float() else 0.0
		if a <= 0 or r < 0 or p <= 0:
			res.text = "Enter valid values."
			return
		var lbs = r * a / 1000.0
		var product_lbs = lbs / (p / 100.0)
		var oz = product_lbs * 16.0
		var cups = oz / 8.0
		res.text = "Nitrogen needed: %.3f lbs. Product to apply: %.3f lbs (%.1f oz, ~%.2f cups)." % [lbs, product_lbs, oz, cups]
	for f in [area, rec, pct]:
		f.text_changed.connect(func(_t): update.call())
	update.call()
	return box

static func _cover_crop() -> Control:
	var box = _panel("Cover Crop & Seed Rate")
	var area = UIKit.field("Area (sq ft)", "1000")
	var rate = UIKit.field("Seed rate (lbs/1000 sq ft)", "2")
	var acres = UIKit.field("Or area (acres)", "0")
	box.add_child(_row("Area (sq ft)", area))
	box.add_child(_row("Rate lbs/1000sqft", rate))
	box.add_child(_row("Area (acres)", acres))
	var res = _result(box)
	var update = func() -> void:
		var a = float(area.text) if area.text.is_valid_float() else 0.0
		var r = float(rate.text) if rate.text.is_valid_float() else 0.0
		var ac = float(acres.text) if acres.text.is_valid_float() else 0.0
		var sqft = a
		if ac > 0:
			sqft = ac * 43560.0
		if sqft <= 0 or r < 0:
			res.text = "Enter valid values."
			return
		var lbs = r * sqft / 1000.0
		var oz = lbs * 16.0
		res.text = "Seed needed: %.3f lbs (%.1f oz) for %.0f sq ft." % [lbs, oz, sqft]
	for f in [area, rate, acres]:
		f.text_changed.connect(func(_t): update.call())
	update.call()
	return box

static func _irrigation() -> Control:
	var box = _panel("Irrigation & Rainwater Catchment")
	var roof = UIKit.field("Roof area (sq ft)", "1000")
	var rain = UIKit.field("Rainfall (inches)", "1")
	var bed = UIKit.field("Bed area (sq ft)", "100")
	var target = UIKit.field("Target (inches/week)", "1")
	var gph = UIKit.field("Emitter GPH", "0.5")
	box.add_child(_row("Roof (sq ft)", roof))
	box.add_child(_row("Rain (in)", rain))
	box.add_child(_row("Bed (sq ft)", bed))
	box.add_child(_row("Target (in/wk)", target))
	box.add_child(_row("Emitter GPH", gph))
	var res = _result(box)
	var update = func() -> void:
		var r = float(roof.text) if roof.text.is_valid_float() else 0.0
		var rn = float(rain.text) if rain.text.is_valid_float() else 0.0
		var b = float(bed.text) if bed.text.is_valid_float() else 0.0
		var t = float(target.text) if target.text.is_valid_float() else 0.0
		var g = float(gph.text) if gph.text.is_valid_float() else 0.0
		if r < 0 or rn < 0 or b < 0 or t < 0 or g < 0:
			res.text = "Enter non-negative values."
			return
		var captured = r * rn * 0.623
		var bedgal = b * t * 0.623
		var minutes = 0.0
		if g > 0 and bedgal > 0:
			var emitters = b / 12.0
			if emitters < 1: emitters = 1
			minutes = bedgal / (emitters * g) * 60.0
		res.text = "Captured: %.1f gal. Bed need: %.1f gal/wk. Drip runtime: %.0f min (approx)." % [captured, bedgal, minutes]
	for f in [roof, rain, bed, target, gph]:
		f.text_changed.connect(func(_t): update.call())
	update.call()
	return box

static func _poultry() -> Control:
	var box = _panel("Poultry / Livestock Space & Feed")
	var count = UIKit.field("Bird count", "6")
	var feed = UIKit.field("Feed lbs/bird/week", "1.5")
	box.add_child(_row("Bird count", count))
	box.add_child(_row("Feed lbs/bird/wk", feed))
	var res = _result(box)
	var update = func() -> void:
		var c = float(count.text) if count.text.is_valid_float() else 0.0
		var f = float(feed.text) if feed.text.is_valid_float() else 0.0
		if c <= 0:
			res.text = "Enter a positive count."
			return
		var coop = c * 4.0
		var run = c * 10.0
		var nests = ceil(c / 4.0)
		var weekly = c * f
		res.text = "Coop: %.0f sq ft. Run: %.0f sq ft. Nest boxes: %d. Weekly feed: %.2f lbs." % [coop, run, int(nests), weekly]
	for fld in [count, feed]:
		fld.text_changed.connect(func(_t): update.call())
	update.call()
	return box