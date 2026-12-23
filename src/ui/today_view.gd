extends Control
class_name GrowTodayView
## Today in My Garden — the landing workspace. Cards come from GrowAlmanac.build_today;
## this view never keeps its own copy of tasks, dates or planting state.

const UIKit = preload("res://src/ui/uikit.gd")
const GrowAIConfig = preload("res://src/core/ai_config.gd")
const GrowAIContext = preload("res://src/core/ai_context.gd")
const FOOTER_NOTE := "Model estimates use reviewed regional rules. Missing readings prompt a check; they are not treated as zero."

var _root: MarginContainer
var _edit_overlay: Control
var _weather_overlay: Control
var _edit_task_id := ""
var _edit_start: LineEdit
var _edit_end: LineEdit
var _edit_note: Control
var _edit_error: Label
var _edit_clear_btn: Button
var _weather_was_requested := false
var _last_weather_build_ms := 0

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root = UIKit.margin(34, 20, 34, 14)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	UIKit.full_rect(_root)
	if not WeatherService.snapshot_changed.is_connected(_on_weather_changed):
		WeatherService.snapshot_changed.connect(_on_weather_changed)
	refresh()
	call_deferred("_initial_weather")

func _initial_weather() -> void:
	if _weather_was_requested:
		return
	_weather_was_requested = true
	if is_visible_in_tree():
		WeatherService.refresh(false)
		call_deferred("_refresh_if_visible")

func _refresh_if_visible() -> void:
	if is_visible_in_tree():
		refresh()

func _on_weather_changed(_snapshot: Dictionary) -> void:
	if is_visible_in_tree():
		refresh()

func _process(_delta: float) -> void:
	## The weather service has no separate loading signal; if it is still loading after the
	## strip was built, rebuild once when it settles so the "Refreshing" hint clears.
	if not is_visible_in_tree() or _root == null:
		return
	if WeatherService.loading and Time.get_ticks_msec() - _last_weather_build_ms > 350:
		refresh()

# ---------------------------------------------------------------------------
# Refresh and page frame
# ---------------------------------------------------------------------------

func refresh() -> void:
	if _root == null:
		return
	if Grow.project.is_empty():
		UIKit.clear_children(_root)
		_root.add_child(UIKit.wrapped_label("No project loaded.", 12, UIKit.C_INK_SOFT, "regular", 300.0))
		return
	_last_weather_build_ms = Time.get_ticks_msec()
	var weather: Dictionary = WeatherService.snapshot if WeatherService.snapshot is Dictionary else {}
	var data: Dictionary = {}
	if GrowAlmanac != null:
		data = GrowAlmanac.build_today(Grow.project, Grow.pack, weather, Grow.today)
	_build(data if data is Dictionary else {}, weather)
	if _weather_overlay != null and _weather_overlay.visible:
		_fill_weather_overlay(weather)

func _build(data: Dictionary, weather: Dictionary) -> void:
	UIKit.clear_children(_root)
	var page := UIKit.vbox(11)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root.add_child(page)

	page.add_child(_build_header())
	page.add_child(_build_ai_briefing(weather))
	page.add_child(_build_weather_strip(weather))

	var columns: Dictionary = data.get("columns", {}) if data.get("columns") is Dictionary else {}
	var cols := UIKit.hbox(20)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(_build_column("do_today", "Do today", "Act now", "Concrete work for today. Finish one, skip it, or move it to another day.", UIKit.C_SAGE, UIKit.C_INK, UIKit.C_FOREST, columns.get("do_today", []), 3))
	cols.add_child(_build_column("watch_this_week", "Watch this week", "Look outside", "Weather-dependent checks. A refresh can change these cards; it never rewrites your plan.", UIKit.C_PANEL, UIKit.C_CARD, UIKit.C_LILAC, columns.get("watch_this_week", []), 3))
	cols.add_child(_build_column("plan_ahead", "Plan ahead", "Look forward", "Coming windows, chosen dates and modeled gaps in the garden.", UIKit.C_CEDAR_SOFT, UIKit.C_INK, UIKit.C_CEDAR, columns.get("plan_ahead", []), 4))
	page.add_child(cols)
	page.add_child(_build_footer())

func _build_ai_briefing(weather: Dictionary) -> Control:
	var card := UIKit.panel(UIKit.C_CARD, 12, UIKit.C_LINE, 1, 16, 10)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cfg := GrowAIConfig.load()
	if not bool(cfg.get("enabled", false)):
		card.visible = false
		return card
	var box := UIKit.vbox(4)
	card.add_child(box)
	box.add_child(UIKit.label("Morning Briefing", 14, UIKit.C_INK, "bold"))
	var cache_path := "user://ai_briefing_cache.json"
	var hashv := GrowAIContext.compute_briefing_hash(Grow.project, weather, [])
	var cache_key := str(Grow.project.get("id", "")) + "|" + GrowDates.today_iso() + "|" + hashv
	var cached_text := ""
	if FileAccess.file_exists(cache_path):
		var f := FileAccess.open(cache_path, FileAccess.READ)
		if f != null:
			var p = JSON.parse_string(f.get_as_text())
			f.close()
			if p is Dictionary and str(p.get("key", "")) == cache_key:
				cached_text = str(p.get("text", ""))
	var label := UIKit.wrapped_label(cached_text if cached_text != "" else "No briefing yet. Click Refresh.", 11, UIKit.C_INK_SOFT, "regular", 1100.0)
	box.add_child(label)
	var btns := UIKit.hbox(6)
	box.add_child(btns)
	var refresh_btn := UIKit.compact_button("Refresh", false, true, 80, 10)
	refresh_btn.pressed.connect(func() -> void:
		_generate_briefing(label, cache_key, cache_path, weather)
	)
	btns.add_child(refresh_btn)
	return card

func _generate_briefing(label: Label, cache_key: String, cache_path: String, weather: Dictionary) -> void:
	var cfg := GrowAIConfig.load()
	var svc = get_node_or_null("/root/AIService")
	if svc == null:
		label.text = "AI unavailable."
		return
	var snap := GrowAIContext.build_snapshot(Grow.project, Grow.pack, Grow.region, weather, [], Grow.project.get("journal_entries", []), cfg)
	var sp := JSON.stringify(snap)
	var libctx := GrowAIContext.library_context("garden tasks today", 3, 800)
	var sys := "You are a garden assistant. Give a 3-sentence game plan for today."
	if libctx != "":
		sys += "\nReference:\n" + libctx
	var messages := [{"role": "system", "content": sys}, {"role": "user", "content": sp}]
	var res = await svc.request_structured_json("briefing", {"type":"object","properties":{"text":{"type":"string"}},"required":["text"]}, messages)
	var text := ""
	if bool(res.get("ok", false)) and res.get("data") is Dictionary:
		text = str(res.get("data", {}).get("text", ""))
	if text == "":
		text = "No briefing generated."
	label.text = text
	# cache
	var f := FileAccess.open(cache_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"key": cache_key, "text": text}))
		f.close()

func _build_header() -> Control:
	var header := UIKit.hbox(20)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var left := UIKit.vbox(1)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(UIKit.section_label("TODAY IN MY GARDEN", UIKit.C_LILAC_DARK))
	left.add_child(UIKit.label(GrowDates.format_long(Grow.today), 37, UIKit.C_INK, "display"))
	left.add_child(UIKit.wrapped_label("Open G.R.O.W. before walking outside. In ten seconds, know what to do today, what to watch this week, and what can wait.", 13, UIKit.C_INK_SOFT, "regular", 900.0))
	header.add_child(left)

	var right := UIKit.vbox(5)
	right.size_flags_horizontal = Control.SIZE_SHRINK_END
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	var chips := UIKit.hbox(6)
	chips.alignment = BoxContainer.ALIGNMENT_END
	if bool(Grow.project.get("is_sample", false)):
		chips.add_child(UIKit.tag("SAMPLE BACKYARD", UIKit.C_SAGE, UIKit.C_FOREST, 9))
	if GrowDates.demo_clock_active():
		chips.add_child(UIKit.tag("DEMO CLOCK · %s" % GrowDates.format_short(Grow.today).to_upper(), UIKit.C_AMBER_SOFT, UIKit.C_INK, 9))
	var wk := GrowDates.iso_week(Grow.today)
	chips.add_child(UIKit.tag("WEEK %d · %d" % [int(wk.get("week", 1)), int(wk.get("year", 2027))], UIKit.C_CARD, UIKit.C_INK_SOFT, 9))
	right.add_child(chips)
	var loc := UIKit.label(str(Grow.project.get("name", "Garden")), 12, UIKit.C_INK, "bold")
	loc.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(loc)
	# Biodiversity chip: distinct cultivars in the plan.
	var distinct := {}
	for inst in Grow.project.get("plant_instances", []):
		if inst is Dictionary:
			distinct[str(inst.get("plant_id", ""))] = true
	var bio := UIKit.tag("%d cultivars" % distinct.size(), UIKit.C_SAGE, UIKit.C_FOREST, 9)
	bio.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bio.tooltip_text = "Distinct cultivars currently in the garden plan."
	right.add_child(bio)
	var truth := UIKit.label("One garden, one source of truth. Every card opens the real bed, plant, date or forecast.", 10, UIKit.C_INK_FAINT, "regular")
	truth.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(truth)
	header.add_child(right)
	return header

# ---------------------------------------------------------------------------
# Weather strip
# ---------------------------------------------------------------------------

func _weather_state_info(weather: Dictionary) -> Dictionary:
	var state := str(weather.get("state", "unavailable"))
	var scenario := str(weather.get("scenario", ""))
	if state == "live":
		return {"chip": "LIVE NWS FORECAST", "kind": "live", "title": "National Weather Service forecast", "loading": false}
	if state == "cached":
		return {"chip": "CACHED NWS FORECAST", "kind": "forecast", "title": "Cached National Weather Service forecast", "loading": false}
	if state == "stale":
		return {"chip": "STALE FORECAST — REFRESH", "kind": "stale", "title": "Stale cached forecast", "loading": false}
	if state == "sample":
		if scenario == "cold_snap":
			return {"chip": "OFFLINE COLD-SNAP DEMO — NOT A FORECAST", "kind": "sample", "title": "Offline cold-snap demonstration", "loading": false}
		return {"chip": "OFFLINE SAMPLE — NOT A FORECAST", "kind": "sample", "title": "Offline sample weather", "loading": false}
	return {"chip": "WEATHER UNAVAILABLE", "kind": "warning", "title": "Forecast unavailable", "loading": false}

func _weather_summary(weather: Dictionary, state: String) -> String:
	var periods: Array = weather.get("periods", []) if weather.get("periods") is Array else []
	if state == "unavailable":
		return "No forecast is available. G.R.O.W. does not invent one."
	if state == "sample":
		if periods.is_empty():
			return "Sample weather only — an illustration for the demo, not a forecast."
		var p0s: Dictionary = periods[0]
		return "Sample only: %s, %s°%s. Not a forecast." % [str(p0s.get("short_forecast", "sample period")), str(p0s.get("temp_f", "—")), str(p0s.get("temp_unit", "F"))]
	if periods.is_empty():
		return "No forecast periods were returned."
	var parts: Array = []
	var first: Dictionary = periods[0]
	parts.append("%s: %s, %s°%s" % [str(first.get("name", "Now")), str(first.get("short_forecast", "")), str(first.get("temp_f", "—")), str(first.get("temp_unit", "F"))])
	for i in range(1, mini(periods.size(), 4)):
		var p: Dictionary = periods[i]
		if bool(p.get("is_daytime", false)):
			parts.append("%s %s°%s · %s" % [str(p.get("name", "")), str(p.get("temp_f", "—")), str(p.get("temp_unit", "F")), str(p.get("short_forecast", ""))])
			break
	if weather.get("min_low_f") != null and state in ["live", "cached", "stale"]:
		parts.append("low %s°F" % str(weather.get("min_low_f")))
	var summary := " · ".join(parts)
	if state == "stale":
		summary = "STALE DATA. " + summary
	return summary

func _build_weather_strip(weather: Dictionary) -> Control:
	var info := _weather_state_info(weather)
	var state := str(weather.get("state", "unavailable"))
	var panel := UIKit.panel(UIKit.C_CARD, 14, UIKit.C_LINE, 1, 18, 11)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var outer := UIKit.vbox(6)
	panel.add_child(outer)
	var row := UIKit.hbox(12)
	outer.add_child(row)

	var chip_wrap := UIKit.vbox(0)
	chip_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip_wrap.add_child(UIKit.chip(str(info["chip"]), str(info["kind"]), 9))
	row.add_child(chip_wrap)

	var text_box := UIKit.vbox(1)
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var headline := _weather_summary(weather, state)
	text_box.add_child(UIKit.label(headline, 13, UIKit.C_INK, "bold"))
	var loc := str(Grow.project.get("location", {}).get("label", Grow.project.get("region", {}).get("label", "Sample location")))
	var detail_bits: Array = [str(info["title"]), loc]
	var issued := str(weather.get("issued_at", ""))
	var fetched := str(weather.get("fetched_at", ""))
	var age_txt := _age_text(weather)
	if issued != "":
		detail_bits.append("issued %s" % issued.replace("T", " ").replace("+00:00", " UTC"))
	if age_txt != "":
		detail_bits.append(age_txt)
	if fetched != "" and issued == "":
		detail_bits.append("snapshot %s" % fetched.replace("T", " ").replace("Z", " UTC"))
	if WeatherService.loading:
		detail_bits.append("refreshing forecast…")
	text_box.add_child(UIKit.label(" · ".join(detail_bits), 10, UIKit.C_INK_SOFT, "regular"))
	row.add_child(text_box)

	var controls := UIKit.hbox(6)
	controls.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var refresh_btn := UIKit.compact_button("Refreshing…" if WeatherService.loading else "Refresh", false, false, 72, 10)
	refresh_btn.tooltip_text = "Fetch a fresh National Weather Service forecast. Never substitutes sample weather silently."
	refresh_btn.disabled = WeatherService.loading
	refresh_btn.pressed.connect(_on_refresh_pressed)
	controls.add_child(refresh_btn)

	var scenario_opts := UIKit.option(["Weather: Live NWS", "Weather: Offline sample", "Weather: Cold-snap demo", "Weather: Unavailable"], _scenario_index(weather))
	scenario_opts.custom_minimum_size.x = 190
	scenario_opts.tooltip_text = "Choose the labeled weather source. Demo scenarios never write to the garden plan."
	scenario_opts.item_selected.connect(_on_scenario_selected)
	controls.add_child(scenario_opts)

	var prov_btn := UIKit.compact_button("Weather & sources", false, false, 116, 10)
	prov_btn.pressed.connect(_open_weather_overlay)
	controls.add_child(prov_btn)
	row.add_child(controls)

	var alerts: Array = weather.get("alerts", []) if weather.get("alerts") is Array else []
	for i in mini(alerts.size(), 2):
		var a: Dictionary = alerts[i]
		var arow := UIKit.hbox(8)
		arow.add_child(UIKit.chip("OFFICIAL ALERT", "warning", 9))
		var atext := str(a.get("event", "Alert")) + (": " + str(a.get("headline", "")) if str(a.get("headline", "")) != "" else "")
		if str(a.get("expires", "")) != "":
			atext += " · expires " + str(a.get("expires", "")).replace("T", " ")
		arow.add_child(UIKit.wrapped_label(atext, 11, UIKit.C_ERROR, "bold", 1200.0))
		outer.add_child(arow)
	if str(weather.get("error", "")) != "" and state in ["live", "cached", "stale"]:
		outer.add_child(UIKit.wrapped_label("Last refresh problem: %s" % str(weather.get("error", "")), 10, UIKit.C_ERROR, "regular", 1200.0))
	return panel

func _age_text(weather: Dictionary) -> String:
	if str(weather.get("age_label", "")) != "":
		return str(weather.get("age_label", ""))
	if weather.get("age_minutes") != null:
		return "about %s old" % GrowDates.format_age(int(weather.get("age_minutes", 0)))
	return ""

func _scenario_index(weather: Dictionary) -> int:
	var state := str(weather.get("state", "unavailable"))
	var scenario := str(weather.get("scenario", ""))
	if scenario == "cold_snap":
		return 2
	if scenario == "unavailable" or state == "unavailable":
		return 3
	if scenario == "sample" or state == "sample":
		return 1
	return 0

func _on_refresh_pressed() -> void:
	WeatherService.refresh(true)
	refresh()
	call_deferred("_refresh_if_visible")

func _on_scenario_selected(index: int) -> void:
	match index:
		0:
			WeatherService.restore_live_scenario()
			Grow.show_toast("info", "Weather: requesting the live National Weather Service forecast.")
		1:
			WeatherService.apply_scenario("sample")
			Grow.show_toast("info", "Weather is now the labeled offline sample. It is not a forecast.")
		2:
			WeatherService.apply_scenario("cold_snap")
			Grow.show_toast("info", "Weather is now the labeled offline cold-snap demo. Only the watch card changes.")
		3:
			WeatherService.apply_scenario("unavailable")
			Grow.show_toast("info", "Weather is now shown as unavailable. No values are invented.")
	refresh()
	call_deferred("_refresh_if_visible")

# ---------------------------------------------------------------------------
# Weather & sources overlay
# ---------------------------------------------------------------------------

func _open_weather_overlay() -> void:
	if _weather_overlay == null:
		_weather_overlay = _make_overlay_base(60)
		add_child(_weather_overlay)
	_fill_weather_overlay(WeatherService.snapshot if WeatherService.snapshot is Dictionary else {})
	_weather_overlay.visible = true

func _close_weather_overlay() -> void:
	if _weather_overlay != null:
		_weather_overlay.visible = false

func _fill_weather_overlay(weather: Dictionary) -> void:
	if _weather_overlay == null:
		return
	UIKit.clear_children(_weather_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.05, 0.04, 0.66)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.full_rect(dim)
	_weather_overlay.add_child(dim)
	var center := CenterContainer.new()
	UIKit.full_rect(center)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weather_overlay.add_child(center)
	var card := UIKit.panel(UIKit.C_PAPER, 18, Color(0.85, 0.65, 0.38, 0.55), 1, 28, 22)
	card.custom_minimum_size = Vector2(790, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)
	var box := UIKit.vbox(9)
	card.add_child(box)
	box.add_child(UIKit.section_label("WEATHER & SOURCES", UIKit.C_LILAC_DARK))
	box.add_child(UIKit.label("What the forecast can — and cannot — tell you", 28, UIKit.C_INK, "display"))
	box.add_child(UIKit.wrapped_label("Forecast, historical climate, growing rules and your own readings are different kinds of evidence. G.R.O.W. keeps them separate and labels every one.", 12, UIKit.C_INK_SOFT, "regular", 720.0))
	box.add_child(UIKit.divider())

	var info := _weather_state_info(weather)
	var state := str(weather.get("state", "unavailable"))
	var prov: Dictionary = weather.get("provenance", {}) if weather.get("provenance") is Dictionary else {}
	box.add_child(UIKit.label("Current weather snapshot", 13, UIKit.C_INK, "bold"))
	box.add_child(UIKit.chip(str(info["chip"]), str(info["kind"]), 9))
	var lines: Array = []
	lines.append("What it is: %s" % str(info["title"]))
	lines.append("Authority: %s" % str(prov.get("authority", "No live authority — sample or unavailable")))
	lines.append("Coverage: %s" % str(prov.get("coverage", str(Grow.project.get("location", {}).get("label", "Sample location")))))
	if str(weather.get("issued_at", "")) != "":
		lines.append("Issued: %s" % str(weather.get("issued_at", "")))
	if str(weather.get("fetched_at", "")) != "":
		lines.append("Fetched / snapshot time: %s" % str(weather.get("fetched_at", "")))
	if weather.get("age_minutes") != null:
		lines.append("Age: %s (stale after %s minutes)" % [GrowDates.format_age(int(weather.get("age_minutes", 0))), str(weather.get("stale_after_minutes", 120))])
	if str(prov.get("url", "")) != "":
		lines.append("Source: %s" % str(prov.get("url", "")))
	if str(weather.get("error", "")) != "":
		lines.append("Last error: %s" % str(weather.get("error", "")))
	for ln in lines:
		box.add_child(UIKit.wrapped_label(str(ln), 11, UIKit.C_INK_SOFT, "regular", 720.0))
	if state == "sample":
		box.add_child(UIKit.wrapped_label("This sample is a bundled illustration for the offline demo. It is not a forecast, not an observation and not used to schedule planting dates.", 11, UIKit.C_ERROR, "bold", 720.0))
	elif state == "unavailable":
		box.add_child(UIKit.wrapped_label("No forecast is shown because none could be retrieved and no cache exists. Values are left blank instead of guessed.", 11, UIKit.C_ERROR, "bold", 720.0))
	elif state == "stale":
		box.add_child(UIKit.wrapped_label("This cached forecast is older than the freshness limit. Treat it as out of date until it refreshes.", 11, UIKit.C_ERROR, "bold", 720.0))
	var assumptions: Array = prov.get("assumptions", []) if prov.get("assumptions") is Array else []
	for a in assumptions:
		box.add_child(UIKit.wrapped_label("Assumption: %s" % str(a), 10, UIKit.C_INK_FAINT, "regular", 720.0))

	box.add_child(UIKit.divider())
	box.add_child(UIKit.label("Historical freeze statistics — not a forecast", 13, UIKit.C_INK, "bold"))
	var fn: Dictionary = Grow.region.get("freeze_normals", {}) if Grow.region.get("freeze_normals") is Dictionary else {}
	var station: Dictionary = Grow.region.get("station", {}) if Grow.region.get("station") is Dictionary else {}
	var spring: Dictionary = fn.get("spring", {}) if fn.get("spring") is Dictionary else {}
	var fall: Dictionary = fn.get("fall", {}) if fn.get("fall") is Dictionary else {}
	var ftext := "%s · station %s (%s) · period %s · threshold %s°F." % [str(fn.get("dataset", "NOAA NCEI U.S. Climate Normals")), str(station.get("name", "Minneapolis/St Paul AP")), str(station.get("id", "USW00014922")), str(fn.get("period", "1991–2020")), str(fn.get("threshold_f", 32))]
	if str(spring.get("p50", "")) != "" or str(fall.get("p50", "")) != "":
		ftext += " Median last spring freeze: %s; median first fall freeze: %s. These are historical probabilities, not a prediction for this year." % [str(spring.get("p50", "unknown")), str(fall.get("p50", "unknown"))]
	box.add_child(UIKit.wrapped_label(ftext, 11, UIKit.C_INK_SOFT, "regular", 720.0))

	box.add_child(UIKit.label("Growing rules and your observations", 13, UIKit.C_INK, "bold"))
	box.add_child(UIKit.wrapped_label("Planting windows come from the regional plant pack and its cited extension sources; a weather refresh never rewrites a chosen date, a completed task or a planting. Soil temperature, rainfall and frost readings are observations you enter in the Field Journal. Air temperature is never treated as soil temperature, and rain probability is never treated as a moisture reading.", 11, UIKit.C_INK_SOFT, "regular", 720.0))

	var row := UIKit.hbox(8)
	row.add_child(UIKit.spacer())
	var close := UIKit.button("Close", "primary", "sm", 12)
	close.pressed.connect(_close_weather_overlay)
	row.add_child(close)
	box.add_child(row)

func _make_overlay_base(z: int) -> Control:
	var ov := Control.new()
	ov.z_index = z
	ov.mouse_filter = Control.MOUSE_FILTER_STOP
	ov.visible = false
	UIKit.full_rect(ov)
	return ov

# ---------------------------------------------------------------------------
# Columns and cards
# ---------------------------------------------------------------------------

func _build_column(key: String, title: String, overline: String, subtitle: String, head_bg: Color, head_fg: Color, accent: Color, cards_in, limit: int) -> Control:
	var col := UIKit.vbox(9)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var cards: Array = cards_in if cards_in is Array else []
	var shown: Array = cards.slice(0, limit)

	var head := PanelContainer.new()
	head.add_theme_stylebox_override("panel", UIKit.stylebox(head_bg, 14, Color.TRANSPARENT, 0, 18, 11))
	var hrow := UIKit.hbox(10)
	head.add_child(hrow)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(10, 10)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.add_theme_stylebox_override("panel", UIKit.stylebox(accent, 5, Color.TRANSPARENT, 0, 0, 0))
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hrow.add_child(dot)
	var hv := UIKit.vbox(0)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var over := UIKit.section_label(overline + " · " + key.replace("_", " ").to_upper(), Color(head_fg.r, head_fg.g, head_fg.b, 0.62))
	hv.add_child(over)
	hv.add_child(UIKit.label(title, 25, head_fg, "display"))
	hrow.add_child(hv)
	var count_tag := UIKit.tag("%d %s" % [shown.size(), "card" if shown.size() == 1 else "cards"], Color(1, 1, 1, 0.14) if head_bg == UIKit.C_PANEL else Color(1, 1, 1, 0.55), head_fg, 10)
	count_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hrow.add_child(count_tag)
	col.add_child(head)

	var sub := UIKit.wrapped_label(subtitle, 11, UIKit.C_INK_SOFT, "regular", 380.0)
	col.add_child(sub)

	var scroll := UIKit.scroll_box()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	var list := UIKit.vbox(10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	if shown.is_empty():
		var calm := UIKit.panel(Color(0.98, 0.96, 0.91, 0.8), 14, UIKit.C_LINE, 1, 18, 20)
		var msg := ""
		match key:
			"do_today":
				msg = "Nothing is due today. Walk the garden, or look ahead to this week."
			"watch_this_week":
				msg = "No frost, heat or official-alert card for this week. Weather cards appear only when the forecast calls for attention."
			_:
				msg = "No upcoming windows or modeled gaps in the next three weeks."
		var calm_box := UIKit.vbox(5)
		calm_box.add_child(UIKit.label("A calm page", 20, UIKit.C_INK_SOFT, "display"))
		calm_box.add_child(UIKit.wrapped_label(msg, 11, UIKit.C_INK_SOFT, "regular", 380.0))
		calm.add_child(calm_box)
		list.add_child(calm)
	else:
		for c in shown:
			if c is Dictionary:
				list.add_child(_build_card(c, key))
	return col

func _card_border(column_key: String, card: Dictionary) -> Color:
	if _is_bloom_gap(card):
		return UIKit.C_LILAC_DARK
	match column_key:
		"do_today":
			return Color("#B6C5AB")
		"watch_this_week":
			return Color("#BFA9CF")
		_:
			return Color("#D7B38B")

func _is_bloom_gap(card: Dictionary) -> bool:
	var cid := str(card.get("id", ""))
	var title := str(card.get("title", "")).to_lower()
	return cid.begins_with("watch:bloom_gap:") or (str(card.get("evidence_kind", "")) == "model" and title.contains("bloom gap"))

func _meta_row(tag_text: String, value: String, value_color: Color = UIKit.C_INK, bold: bool = false) -> Control:
	var row := UIKit.hbox(8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t := UIKit.label(tag_text, 8, UIKit.C_INK_FAINT, "bold")
	t.custom_minimum_size.x = 42
	t.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(t)
	var v := UIKit.wrapped_label(value, 12, value_color, "bold" if bold else "regular")
	row.add_child(v)
	return row

func _build_card(card: Dictionary, column_key: String) -> PanelContainer:
	var is_gap := _is_bloom_gap(card)
	var card_panel := PanelContainer.new()
	card_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	card_panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card_panel.tooltip_text = "Click to open this card's bed, plant, date or weather detail."
	var sb := UIKit.stylebox(UIKit.C_CARD if not is_gap else Color("#FAF3EE"), 14, _card_border(column_key, card), 2 if is_gap else 1, 15, 12)
	sb.shadow_color = Color(0.1, 0.13, 0.11, 0.07)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0, 2)
	card_panel.add_theme_stylebox_override("panel", sb)
	card_panel.gui_input.connect(_on_card_gui_input.bind(card))

	var body := UIKit.vbox(5)
	card_panel.add_child(body)

	var cid := str(card.get("id", ""))
	var status := str(card.get("status", "open"))
	var is_fixed := bool(card.get("fixed", false))
	var tid := _card_task_id(card)
	var evidence_kind := str(card.get("evidence_kind", "growing_guide"))
	var top := UIKit.hbox(6)
	var evidence_label := str(card.get("evidence_label", GrowSchema.evidence_label(evidence_kind)))
	top.add_child(UIKit.chip(evidence_label, evidence_kind, 9))
	if is_gap:
		top.add_child(UIKit.chip("LATE-SUMMER GAP", "model", 9))
	if status == "done":
		top.add_child(UIKit.chip("DONE", "live", 9))
	elif status == "skipped":
		top.add_child(UIKit.chip("DISMISSED" if is_fixed else "SKIPPED", "sample", 9))
	elif status == "snoozed":
		top.add_child(UIKit.chip("SNOOZED", "stale", 9))
	top.add_child(UIKit.spacer())
	var target: Dictionary = card.get("target", {}) if card.get("target") is Dictionary else {}
	var target_screen := str(target.get("screen", "studio")).to_upper()
	top.add_child(UIKit.label(target_screen, 8, UIKit.C_INK_FAINT, "bold"))
	body.add_child(top)

	var title_color := UIKit.C_INK if status in ["open", "info"] else UIKit.C_INK_SOFT
	var title := UIKit.wrapped_label(str(card.get("title", "Garden card")), 21 if is_gap else 19, title_color, "display")
	body.add_child(title)

	var what := str(card.get("what", ""))
	if what != "" and what != str(card.get("title", "")):
		body.add_child(UIKit.wrapped_label(what, 11, UIKit.C_INK_SOFT, "regular"))

	var where := str(card.get("where", ""))
	if where != "":
		body.add_child(_meta_row("WHERE", where))
	var when_label := str(card.get("when_label", ""))
	if when_label == "" and str(card.get("start_date", "")) != "":
		when_label = GrowDates.format_range(str(card.get("start_date", "")), str(card.get("end_date", card.get("start_date", ""))))
	if when_label != "":
		body.add_child(_meta_row("WHEN", when_label, UIKit.C_INK, true))
	var why := str(card.get("why", ""))
	if why != "":
		body.add_child(_meta_row("WHY", why))

	var detail := str(card.get("evidence_detail", ""))
	var issued := str(card.get("issued_at", ""))
	var age_label := str(card.get("age_label", ""))
	var extra: Array = []
	if detail != "":
		extra.append(detail)
	if issued != "":
		extra.append("Issued %s%s" % [issued.replace("T", " "), (" · " + age_label) if age_label != "" else ""])
	elif age_label != "":
		extra.append(age_label)
	if not extra.is_empty():
		body.add_child(UIKit.wrapped_label("  ·  ".join(extra), 10, UIKit.C_INK_FAINT, "regular"))

	var actions := UIKit.hbox(6)
	actions.add_child(UIKit.spacer())
	var target_label := "Almanac" if target_screen == "ALMANAC" else ("Journal" if target_screen == "JOURNAL" else "Studio")
	var open_btn := UIKit.compact_button(("Open gap in Studio  →" if is_gap else "Open %s  →" % target_label), is_gap, false, 0, 10)
	open_btn.custom_minimum_size.y = 28
	open_btn.tooltip_text = "Open the linked %s at this date." % target_label.to_lower()
	open_btn.pressed.connect(_jump.bind(card))
	actions.add_child(open_btn)

	if tid != "":
		if status in ["done", "skipped", "snoozed"]:
			var reopen := UIKit.compact_button("Reopen", false, false, 0, 10)
			reopen.custom_minimum_size.y = 28
			reopen.pressed.connect(_on_card_action.bind("reopen", card))
			actions.add_child(reopen)
		elif is_fixed:
			var snooze_f := UIKit.compact_button("Snooze 1 day", false, false, 0, 10)
			snooze_f.custom_minimum_size.y = 28
			snooze_f.pressed.connect(_on_card_action.bind("snooze", card))
			actions.add_child(snooze_f)
			var dismiss := UIKit.compact_button("Dismiss", false, false, 0, 10)
			dismiss.custom_minimum_size.y = 28
			dismiss.pressed.connect(_on_card_action.bind("skip", card))
			actions.add_child(dismiss)
		else:
			var complete := UIKit.compact_button("Complete", true, false, 0, 10)
			complete.custom_minimum_size.y = 28
			complete.pressed.connect(_on_card_action.bind("complete", card))
			actions.add_child(complete)
			var skip := UIKit.compact_button("Skip", false, false, 0, 10)
			skip.custom_minimum_size.y = 28
			skip.pressed.connect(_on_card_action.bind("skip", card))
			actions.add_child(skip)
			var snooze := UIKit.compact_button("Snooze", false, false, 0, 10)
			snooze.custom_minimum_size.y = 28
			snooze.pressed.connect(_on_card_action.bind("snooze", card))
			actions.add_child(snooze)
			if bool(card.get("editable", true)):
				var edit := UIKit.compact_button("Edit dates", false, false, 0, 10)
				edit.custom_minimum_size.y = 28
				edit.pressed.connect(_open_edit.bind(card))
				actions.add_child(edit)
	body.add_child(actions)
	return card_panel

func _card_task_id(card: Dictionary) -> String:
	var tid := str(card.get("task_id", ""))
	if tid != "":
		return tid
	var cid := str(card.get("id", ""))
	if cid.begins_with("watch:"):
		return cid
	return ""

func _on_card_gui_input(event: InputEvent, card: Dictionary) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_jump(card)
			accept_event()

func _jump(card: Dictionary) -> void:
	var target: Dictionary = card.get("target", {}) if card.get("target") is Dictionary else {}
	var screen := str(target.get("screen", "studio"))
	var oid := str(target.get("object_id", ""))
	var date := str(target.get("date", ""))
	if not GrowDates.is_valid_date(date):
		date = str(card.get("start_date", ""))
	if oid == "":
		Grow.show_toast("warning", "This card has no linked garden object. Nothing was opened.")
		return
	if screen == "almanac":
		if GrowDates.is_valid_date(date):
			Grow.set_cursor(date, "card")
		Grow.set_screen("almanac")
	else:
		Grow.open_object(oid, date, screen if screen in ["studio", "journal"] else "studio")

func _on_card_action(action: String, card: Dictionary) -> void:
	var tid := _card_task_id(card)
	if tid == "":
		Grow.show_toast("warning", "This card has no stored task to update.")
		return
	var res: Dictionary = {}
	match action:
		"complete":
			res = Grow.set_task_state(tid, {"status": "done"})
		"skip":
			res = Grow.set_task_state(tid, {"status": "skipped"})
		"snooze":
			res = Grow.set_task_state(tid, {"status": "snoozed", "snoozed_until": GrowDates.add_days(Grow.today, 1)})
		"reopen":
			res = Grow.set_task_state(tid, {"status": "open", "snoozed_until": ""})
	if bool(res.get("ok", false)):
		var what := "Card"
		match action:
			"complete":
				what = "Marked done"
			"skip":
				what = "Dismissed" if bool(card.get("fixed", false)) else "Skipped"
				# Impact preview: count downstream open tasks after this card's window.
				var end_d := str(card.get("end_date", card.get("start_date", "")))
				var downstream := 0
				var sched: Array = GrowAlmanac.build_schedule(Grow.project, Grow.pack, Grow.planning_year())
				for t in sched:
					if not (t is Dictionary):
						continue
					if str(t.get("status", "open")) != "open":
						continue
					var cs := str(t.get("chosen_start", t.get("suggested_start", "")))
					if cs != "" and end_d != "" and cs > end_d:
						downstream += 1
				if downstream > 0:
					Grow.show_toast("info", "%d later task(s) may shift because of this skip." % downstream)
			"snooze":
				what = "Snoozed until tomorrow"
			"reopen":
				what = "Reopened"
		Grow.show_toast("success", "%s: %s" % [what, str(card.get("title", "Garden card"))])
	else:
		Grow.show_toast("error", str(res.get("message", "The task could not be updated.")))
	refresh()

func _build_footer() -> Control:
	var foot := UIKit.hbox(10)
	foot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var legend_items := [
		["forecast", "Forecast"],
		["growing_guide", "Growing guide"],
		["historical_estimate", "Historical estimate"],
		["user_plan", "User plan"],
		["model", "Model estimate"],
		["observation", "Observation"],
	]
	for pair in legend_items:
		foot.add_child(UIKit.chip(str(pair[1]), str(pair[0]), 8))
	foot.add_child(UIKit.spacer())
	foot.add_child(UIKit.label(FOOTER_NOTE + "  Shade covers modeled objects only.", 9, UIKit.C_INK_FAINT, "regular"))
	return foot

# ---------------------------------------------------------------------------
# Edit chosen dates overlay
# ---------------------------------------------------------------------------

func _open_edit(card: Dictionary) -> void:
	var tid := _card_task_id(card)
	if tid == "":
		Grow.show_toast("warning", "Only scheduled tasks have editable chosen dates.")
		return
	_edit_task_id = tid
	if _edit_overlay != null:
		_edit_overlay.queue_free()
		_edit_overlay = null
	_edit_overlay = _make_overlay_base(70)
	add_child(_edit_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.05, 0.04, 0.66)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.full_rect(dim)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_close_edit()
	)
	_edit_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full_rect(center)
	_edit_overlay.add_child(center)
	var card_panel := UIKit.panel(UIKit.C_PAPER, 18, Color(0.85, 0.65, 0.38, 0.55), 1, 26, 22)
	card_panel.custom_minimum_size = Vector2(600, 0)
	card_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card_panel)
	var box := UIKit.vbox(9)
	card_panel.add_child(box)
	box.add_child(UIKit.section_label("EDIT CHOSEN DATES", UIKit.C_LILAC_DARK))
	box.add_child(UIKit.label(str(card.get("title", "Task")), 23, UIKit.C_INK, "display"))
	var sug_start := str(card.get("suggested_start", card.get("start_date", "")))
	var sug_end := str(card.get("suggested_end", card.get("end_date", sug_start)))
	var chosen_start := str(card.get("chosen_start", sug_start))
	var chosen_end := str(card.get("chosen_end", sug_end))
	box.add_child(UIKit.wrapped_label("Suggested window: %s. Your chosen dates override only this task. The suggestion stays unchanged, a weather refresh never rewrites your choice, and other tasks keep their own dates." % GrowDates.format_range(sug_start, sug_end), 11, UIKit.C_INK_SOFT, "regular", 540.0))
	var dates := UIKit.hbox(10)
	var sbox := UIKit.vbox(3)
	sbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sbox.add_child(UIKit.label("Chosen start (YYYY-MM-DD)", 10, UIKit.C_INK_SOFT, "bold"))
	_edit_start = UIKit.field("2027-05-26", chosen_start)
	sbox.add_child(_edit_start)
	dates.add_child(sbox)
	var ebox := UIKit.vbox(3)
	ebox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ebox.add_child(UIKit.label("Chosen end (YYYY-MM-DD)", 10, UIKit.C_INK_SOFT, "bold"))
	_edit_end = UIKit.field("2027-05-26", chosen_end)
	ebox.add_child(_edit_end)
	dates.add_child(ebox)
	box.add_child(dates)
	box.add_child(UIKit.label("Note for this task (optional)", 10, UIKit.C_INK_SOFT, "bold"))
	_edit_note = UIKit.field("Why are you moving it?", str(card.get("note", "")), true, 64)
	box.add_child(_edit_note)
	_edit_error = UIKit.wrapped_label("", 11, UIKit.C_ERROR, "bold", 540.0)
	_edit_error.visible = false
	box.add_child(_edit_error)
	var row := UIKit.hbox(8)
	_edit_clear_btn = UIKit.compact_button("Reset to suggested", false, false, 0, 10)
	_edit_clear_btn.pressed.connect(_on_edit_clear)
	row.add_child(_edit_clear_btn)
	row.add_child(UIKit.spacer())
	var cancel := UIKit.button("Cancel", "light", "sm", 12)
	cancel.pressed.connect(_close_edit)
	row.add_child(cancel)
	var save := UIKit.button("Save chosen dates", "primary", "sm", 12)
	save.pressed.connect(_on_edit_save)
	row.add_child(save)
	box.add_child(row)
	_edit_overlay.visible = true
	_edit_start.call_deferred("grab_focus")

func _close_edit() -> void:
	if _edit_overlay != null:
		_edit_overlay.visible = false
	_edit_task_id = ""

func _on_edit_clear() -> void:
	if _edit_task_id == "":
		return
	var res: Dictionary = Grow.clear_task_edit(_edit_task_id)
	if bool(res.get("ok", false)):
		Grow.show_toast("info", "Reset this task to its suggested window.")
		_close_edit()
		refresh()
	else:
		_show_edit_error(str(res.get("message", "Could not reset the task.")))

func _on_edit_save() -> void:
	if _edit_task_id == "":
		return
	var start := _edit_start.text.strip_edges()
	var end := _edit_end.text.strip_edges()
	if not GrowDates.is_valid_date(start) or not GrowDates.is_valid_date(end):
		_show_edit_error("Use dates in YYYY-MM-DD form, for example %s." % Grow.today)
		return
	if GrowDates.date_to_ordinal(start) > GrowDates.date_to_ordinal(end):
		_show_edit_error("The start date must be on or before the end date.")
		return
	var note := ""
	if _edit_note is TextEdit:
		note = (_edit_note as TextEdit).text.strip_edges()
	var res: Dictionary = Grow.edit_task_dates(_edit_task_id, start, end, note)
	if bool(res.get("ok", false)):
		Grow.show_toast("success", "Chosen dates saved: %s." % GrowDates.format_range(start, end))
		_close_edit()
		refresh()
	else:
		_show_edit_error(str(res.get("message", "The dates could not be saved.")))

func _show_edit_error(msg: String) -> void:
	if _edit_error != null:
		_edit_error.text = msg
		_edit_error.visible = true

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if (event as InputEventKey).keycode != KEY_ESCAPE:
		return
	if _edit_overlay != null and _edit_overlay.visible:
		_close_edit()
		get_viewport().set_input_as_handled()
	elif _weather_overlay != null and _weather_overlay.visible:
		_close_weather_overlay()
		get_viewport().set_input_as_handled()
