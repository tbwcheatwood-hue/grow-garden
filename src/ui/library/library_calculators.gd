extends RefCounted
class_name GrowLibraryCalculators
## Interactive field calculators used by the Library tab (standalone + embedded).

static func make(calculator_id: String) -> Control:
\tmatch calculator_id:
\t\t"raised_bed_soil":
\t\t\treturn _raised_bed()
\t\t"compost_cn":
\t\t\treturn _compost_cn()
\t\t"fertilizer_rate":
\t\t\treturn _fertilizer()
\t\t"cover_crop_seed":
\t\t\treturn _cover_crop()
\t\t"irrigation_rainwater":
\t\t\treturn _irrigation()
\t\t"poultry_space_feed":
\t\t\treturn _poultry()
\t\t_:
\t\t\treturn null

static func _panel(title: String) -> VBoxContainer:
\tvar box := VBoxContainer.new()
\tbox.add_theme_constant_override("separation", 6)
\tbox.add_child(UIKit.section_label(title, UIKit.C_LILAC_DARK))
\treturn box

static func _row(label_text: String, field: LineEdit) -> HBoxContainer:
\tvar h := UIKit.hbox(6)
\th.add_child(UIKit.label(label_text, 11, UIKit.C_INK, "regular"))
\tfield.size_flags_horizontal = Control.SIZE_EXPAND_FILL
\th.add_child(field)
\treturn h

static func _result(box: VBoxContainer) -> Label:
\tvar l := UIKit.wrapped_label("", 12, UIKit.C_INK, "bold", 0.0)
\tbox.add_child(l)
\treturn l

static func _raised_bed() -> Control:
\tvar box := _panel("Raised Bed Soil & Mulch Volume")
\tvar l := UIKit.field("Length (ft)", "4")
\tvar w := UIKit.field("Width (ft)", "4")
\tvar d := UIKit.field("Depth (ft)", "1")
\tbox.add_child(_row("Length (ft)", l))
\tbox.add_child(_row("Width (ft)", w))
\tbox.add_child(_row("Depth (ft)", d))
\tvar res := _result(box)
\tvar update := func() -> void:
\t\tvar L := float(l.text) if l.text.is_valid_float() else 0.0
\t\tvar W := float(w.text) if w.text.is_valid_float() else 0.0
\t\tvar D := float(d.text) if d.text.is_valid_float() else 0.0
\t\tif L <= 0 or W <= 0 or D <= 0:
\t\t\tres.text = "Enter positive dimensions."
\t\t\treturn
\t\tvar cuft := L * W * D
\t\tvar cuyd := cuft / 27.0
\t\tvar bags15 := ceil(cuft / 1.5)
\t\tvar bags2 := ceil(cuft / 2.0)
\t\tres.text = "Volume: %.2f cu ft (%.3f cu yd). Bags (1.5 cu ft): %d. Bags (2.0 cu ft): %d. Mel's Mix thirds: %.2f cu ft each of peat, vermiculite, compost." % [cuft, cuyd, int(bags15), int(bags2), cuft / 3.0]
\tfor f in [l, w, d]:
\t\tf.text_changed.connect(func(_t): update.call())
\tupdate.call()
\treturn box

static func _compost_cn() -> Control:
\tvar box := _panel("Compost C:N Ratio Balancer")
\tvar brown := UIKit.field("Brown buckets", "3")
\tvar green := UIKit.field("Green buckets", "1")
\tvar brown_cn := UIKit.field("Brown C:N (e.g. leaves 60)", "60")
\tvar green_cn := UIKit.field("Green C:N (e.g. grass 15)", "15")
\tbox.add_child(_row("Brown buckets", brown))
\tbox.add_child(_row("Green buckets", green))
\tbox.add_child(_row("Brown C:N", brown_cn))
\tbox.add_child(_row("Green C:N", green_cn))
\tvar res := _result(box)
\tvar update := func() -> void:
\t\tvar b := float(brown.text) if brown.text.is_valid_float() else 0.0
\t\tvar g := float(green.text) if green.text.is_valid_float() else 0.0
\t\tvar bcn := float(brown_cn.text) if brown_cn.text.is_valid_float() else 0.0
\t\tvar gcn := float(green_cn.text) if green_cn.text.is_valid_float() else 0.0
\t\tif b <= 0 or g <= 0 or bcn <= 0 or gcn <= 0:
\t\t\tres.text = "Enter positive values."
\t\t\treturn
\t\tvar total_c := b * bcn + g * gcn
\t\tvar total_n := b + g
\t\tvar ratio := total_c / total_n
\t\tvar status := "in sweet spot (25-30:1)" if ratio >= 25 and ratio <= 30 else ("too nitrogen-rich" if ratio < 25 else "too carbon-rich")
\t\tres.text = "Blended C:N = %.1f:1 — %s." % [ratio, status]
\tfor f in [brown, green, brown_cn, green_cn]:
\t\tf.text_changed.connect(func(_t): update.call())
\tupdate.call()
\treturn box

static func _fertilizer() -> Control:
\tvar box := _panel("Fertilizer & Amendment Rate")
\tvar area := UIKit.field("Bed area (sq ft)", "100")
\tvar rec := UIKit.field("Recommendation (lbs/1000 sq ft)", "2")
\tvar pct := UIKit.field("Product N% (e.g. 10 for 10-10-10)", "10")
\tbox.add_child(_row("Area (sq ft)", area))
\tbox.add_child(_row("Rec lbs/1000sqft", rec))
\tbox.add_child(_row("Product N%", pct))
\tvar res := _result(box)
\tvar update := func() -> void:
\t\tvar a := float(area.text) if area.text.is_valid_float() else 0.0
\t\tvar r := float(rec.text) if rec.text.is_valid_float() else 0.0
\t\tvar p := float(pct.text) if pct.text.is_valid_float() else 0.0
\t\tif a <= 0 or r < 0 or p <= 0:
\t\t\tres.text = "Enter valid values."
\t\t\treturn
\t\tvar lbs := r * a / 1000.0
\t\tvar product_lbs := lbs / (p / 100.0)
\t\tvar oz := product_lbs * 16.0
\t\tvar cups := oz / 8.0
\t\tres.text = "Nitrogen needed: %.3f lbs. Product to apply: %.3f lbs (%.1f oz, ~%.2f cups)." % [lbs, product_lbs, oz, cups]
\tfor f in [area, rec, pct]:
\t\tf.text_changed.connect(func(_t): update.call())
\tupdate.call()
\treturn box

static func _cover_crop() -> Control:
\tvar box := _panel("Cover Crop & Seed Rate")
\tvar area := UIKit.field("Area (sq ft)", "1000")
\tvar rate := UIKit.field("Seed rate (lbs/1000 sq ft)", "2")
\tvar acres := UIKit.field("Or area (acres)", "0")
\tbox.add_child(_row("Area (sq ft)", area))
\tbox.add_child(_row("Rate lbs/1000sqft", rate))
\tbox.add_child(_row("Area (acres)", acres))
\tvar res := _result(box)
\tvar update := func() -> void:
\t\tvar a := float(area.text) if area.text.is_valid_float() else 0.0
\t\tvar r := float(rate.text) if rate.text.is_valid_float() else 0.0
\t\tvar ac := float(acres.text) if acres.text.is_valid_float() else 0.0
\t\tvar sqft := a
\t\tif ac > 0:
\t\t\tsqft = ac * 43560.0
\t\tif sqft <= 0 or r < 0:
\t\t\tres.text = "Enter valid values."
\t\t\treturn
\t\tvar lbs := r * sqft / 1000.0
\t\tvar oz := lbs * 16.0
\t\tres.text = "Seed needed: %.3f lbs (%.1f oz) for %.0f sq ft." % [lbs, oz, sqft]
\tfor f in [area, rate, acres]:
\t\tf.text_changed.connect(func(_t): update.call())
\tupdate.call()
\treturn box

static func _irrigation() -> Control:
\tvar box := _panel("Irrigation & Rainwater Catchment")
\tvar roof := UIKit.field("Roof area (sq ft)", "1000")
\tvar rain := UIKit.field("Rainfall (inches)", "1")
\tvar bed := UIKit.field("Bed area (sq ft)", "100")
\tvar target := UIKit.field("Target (inches/week)", "1")
\tvar gph := UIKit.field("Emitter GPH", "0.5")
\tbox.add_child(_row("Roof (sq ft)", roof))
\tbox.add_child(_row("Rain (in)", rain))
\tbox.add_child(_row("Bed (sq ft)", bed))
\tbox.add_child(_row("Target (in/wk)", target))
\tbox.add_child(_row("Emitter GPH", gph))
\tvar res := _result(box)
\tvar update := func() -> void:
\t\tvar r := float(roof.text) if roof.text.is_valid_float() else 0.0
\t\tvar rn := float(rain.text) if rain.text.is_valid_float() else 0.0
\t\tvar b := float(bed.text) if bed.text.is_valid_float() else 0.0
\t\tvar t := float(target.text) if target.text.is_valid_float() else 0.0
\t\tvar g := float(gph.text) if gph.text.is_valid_float() else 0.0
\t\tvar captured := r * rn * 0.623
\t\tvar bedgal := b * t * 0.623
\t\tvar minutes := 0.0
\t\tif g > 0 and bedgal > 0:
\t\t\tvar emitters := b / 12.0
\t\t\tif emitters < 1: emitters = 1
\t\t\tminutes = bedgal / (emitters * g) * 60.0
\t\tres.text = "Captured: %.1f gal. Bed need: %.1f gal/wk. Drip runtime: %.0f min (approx)." % [captured, bedgal, minutes]
\tfor f in [roof, rain, bed, target, gph]:
\t\tf.text_changed.connect(func(_t): update.call())
\tupdate.call()
\treturn box

static func _poultry() -> Control:
\tvar box := _panel("Poultry / Livestock Space & Feed")
\tvar count := UIKit.field("Bird count", "6")
\tvar feed := UIKit.field("Feed lbs/bird/week", "1.5")
\tbox.add_child(_row("Bird count", count))
\tbox.add_child(_row("Feed lbs/bird/wk", feed))
\tvar res := _result(box)
\tvar update := func() -> void:
\t\tvar c := float(count.text) if count.text.is_valid_float() else 0.0
\t\tvar f := float(feed.text) if feed.text.is_valid_float() else 0.0
\t\tif c <= 0:
\t\t\tres.text = "Enter a positive count."
\t\t\treturn
\t\tvar coop := c * 4.0
\t\tvar run := c * 10.0
\t\tvar nests := ceil(c / 4.0)
\t\tvar weekly := c * f
\t\tres.text = "Coop: %.0f sq ft. Run: %.0f sq ft. Nest boxes: %d. Weekly feed: %.2f lbs." % [coop, run, int(nests), weekly]
\tfor fld in [count, feed]:
\t\tfld.text_changed.connect(func(_t): update.call())
\tupdate.call()
\treturn box