extends RefCounted
class_name GrowExports
## Production exporters: ICS calendar, seed shopping list (MD+CSV), bed maps (SVG+PNG).

static func _slug(text: String) -> String:
	var out := ""
	for ch in text.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif ch == " " or ch == "-" or ch == "_":
			out += "-"
	while out.contains("--"):
		out = out.replace("--", "-")
	return out.strip_edges().trim_prefix("-").trim_suffix("-")

static func _escape_ics(text: String) -> String:
	var t := text.replace("\\", "\\\\").replace(";", "\\;").replace(",", "\\,").replace("\n", "\\n")
	return t

static func _fold_line(line: String) -> String:
	# RFC 5545: lines max 75 octets; fold with CRLF + space.
	var out := ""
	var i := 0
	var first := true
	var chunk := 75
	while i < line.length():
		var take := chunk if first else 74
		if i + take > line.length():
			take = line.length() - i
		if i == 0:
			out += line.substr(i, take)
		else:
			out += "\r\n " + line.substr(i, take)
		i += take
		first = false
	return out

static func export_ics(project: Dictionary, pack: Dictionary, path: String) -> Dictionary:
	if path.strip_edges() == "":
		return {"ok": false, "message": "Choose a file path."}
	var year := int(project.get("planning_year", 2027))
	var region_label := str(project.get("region", {}).get("label", ""))
	var lines: Array = []
	lines.append("BEGIN:VCALENDAR")
	lines.append("VERSION:2.0")
	lines.append("PRODID:-//GROW//Garden Calendar//EN")
	lines.append("CALSCALE:GREGORIAN")
	lines.append("METHOD:PUBLISH")
	var now_stamp := GrowDates.now_local_iso().replace("-", "").replace(":", "").substr(0, 15) + "Z"
	# Frost dates
	var baseline := GrowAlmanac.baseline_freeze_dates(project, project.get("region", {}), year)
	var spring := str(baseline.get("spring", ""))
	var fall := str(baseline.get("fall", ""))
	if spring != "":
		lines.append_array(_vevent("frost-spring-" + str(year), "Last spring frost (median)", spring, spring, "Historical estimate frost date.", now_stamp))
	if fall != "":
		lines.append_array(_vevent("frost-fall-" + str(year), "First fall frost (median)", fall, fall, "Historical estimate frost date.", now_stamp))
	# Schedule tasks
	var schedule: Array = GrowAlmanac.build_schedule(project, pack, year)
	for t in schedule:
		var s := str(t.get("chosen_start", t.get("suggested_start", "")))
		var e := str(t.get("chosen_end", t.get("suggested_end", "")))
		if s == "" or e == "":
			continue
		var uid := "task-" + _slug(str(t.get("id", "")))
		var title := str(t.get("title", "Task"))
		var desc := str(t.get("what", "")) + "\\n" + str(t.get("why", ""))
		lines.append_array(_vevent(uid, title, s, e, desc, now_stamp))
	# Bloom gaps
	var gaps := GrowAlmanac.find_bloom_gaps(project, pack, year)
	for g in gaps:
		var td := str(g.get("target_date", ""))
		if td == "":
			continue
		lines.append_array(_vevent("gap-" + _slug(str(g.get("id", ""))), str(g.get("title", "Bloom gap")), td, td, str(g.get("detail", "")), now_stamp))
	lines.append("END:VCALENDAR")
	var text := ""
	for l in lines:
		text += _fold_line(l) + "\r\n"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "message": "Could not write file: " + path}
	f.store_string(text)
	f.close()
	return {"ok": true, "path": path, "message": ""}

static func _vevent(uid: String, title: String, start: String, end: String, desc: String, stamp: String) -> Array:
	var sdate := start.replace("-", "")
	var edate := end.replace("-", "")
	# If same day, make end next day for all-day event
	if sdate == edate:
		edate = GrowDates.add_days(end, 1).replace("-", "")
	return [
		"BEGIN:VEVENT",
		"UID:" + uid + "@grow-garden",
		"DTSTAMP:" + stamp,
		"DTSTART;VALUE=DATE:" + sdate,
		"DTEND;VALUE=DATE:" + edate,
		"SUMMARY:" + _escape_ics(title),
		"DESCRIPTION:" + _escape_ics(desc),
		"END:VEVENT",
	]

static func export_shopping_list(project: Dictionary, pack: Dictionary, path: String, format: String = "md") -> Dictionary:
	if path.strip_edges() == "":
		return {"ok": false, "message": "Choose a file path."}
	# Aggregate required plants across beds
	var required: Dictionary = {}  # plant_id -> count
	for inst in project.get("plant_instances", []):
		var pid := str(inst.get("plant_id", ""))
		if pid == "":
			continue
		required[pid] = int(required.get(pid, 0)) + 1
	# Seed vault lookup
	var vault: Array = project.get("seed_vault", [])
	var vault_map: Dictionary = {}
	for v in vault:
		if v is Dictionary:
			vault_map[str(v.get("plant_id", ""))] = v
	var rows: Array = []
	for pid in required.keys():
		var plant := GrowSchema.find_plant_def(pack, pid)
		var name := str(plant.get("common_name", pid))
		var cultivar := str(plant.get("cultivar", ""))
		if cultivar != "":
			name += " '" + cultivar + "'"
		var need := int(required.get(pid, 0))
		var have := 0
		var viability := 100
		var status := "Need to Buy"
		if vault_map.has(pid):
			var v: Dictionary = vault_map[pid]
			have = int(v.get("quantity_remaining", 0))
			viability = int(v.get("viability_override_pct", 100))
			# age decay
			var pack_year := int(v.get("pack_year", 0))
			var shelf := int(plant.get("seed_viability_years", 3))
			if shelf <= 0:
				shelf = 3
			var age := int(project.get("planning_year", 2027)) - pack_year
			if age > shelf:
				viability = mini(viability, 20)
			elif age >= shelf - 1:
				viability = mini(viability, 60)
			if have >= need and viability >= 60:
				status = "Have"
			elif have > 0:
				status = "Low/Expired"
			else:
				status = "Need to Buy"
		else:
			status = "Need to Buy"
		rows.append({"plant": name, "need": need, "have": have, "viability": viability, "status": status})
	# Write
	var text := ""
	if format == "csv":
		text += "Plant,Need,Have,Viability%,Status\n"
		for r in rows:
			var pname := _csv_field(str(r.plant))
			var pstatus := _csv_field(str(r.status))
			text += "%s,%d,%d,%d,%s\n" % [pname, r.need, r.have, r.viability, pstatus]
	else:
		text += "# Seed & Transplant Shopping List\n\n"
		text += "| Plant | Need | Have | Viability | Status |\n"
		text += "|---|---|---|---|---|\n"
		for r in rows:
			text += "| %s | %d | %d | %d%% | %s |\n" % [r.plant, r.need, r.have, r.viability, r.status]
		text += "\n"
		text += "## Summary\n"
		var need_buy := 0
		for r in rows:
			if r.status == "Need to Buy":
				need_buy += 1
		text += "- %d of %d cultivars need purchasing.\n" % [need_buy, rows.size()]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "message": "Could not write file: " + path}
	f.store_string(text)
	f.close()
	return {"ok": true, "path": path, "rows": rows.size(), "message": ""}

static func export_bed_map_svg(project: Dictionary, path: String) -> Dictionary:
	if path.strip_edges() == "":
		return {"ok": false, "message": "Choose a file path."}
	var beds: Array = project.get("beds", [])
	var hardscape: Array = project.get("hardscape", [])
	var scale := 30.0  # px per metre
	var minx := -10.0; var maxx := 10.0; var minz := -10.0; var maxz := 10.0
	for b in beds:
		minx = minf(minx, float(b.get("x", 0)) - float(b.get("width_m", 1)) / 2)
		maxx = maxf(maxx, float(b.get("x", 0)) + float(b.get("width_m", 1)) / 2)
		minz = minf(minz, float(b.get("z", 0)) - float(b.get("depth_m", 1)) / 2)
		maxz = maxf(maxz, float(b.get("z", 0)) + float(b.get("depth_m", 1)) / 2)
	var pad := 2.0
	minx -= pad; maxx += pad; minz -= pad; maxz += pad
	var w := int((maxx - minx) * scale)
	var h := int((maxz - minz) * scale)
	var svg := "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%d\" height=\"%d\" viewBox=\"0 0 %d %d\">\n" % [w, h, w, h]
	svg += "<rect width=\"100%\" height=\"100%\" fill=\"#f5f1e8\"/>\n"
	# Grid 1ft ~ 0.3048m
	var grid_m := 0.3048
	var gx := minx
	while gx <= maxx:
		var px := int((gx - minx) * scale)
		svg += "<line x1=\"%d\" y1=\"0\" x2=\"%d\" y2=\"%d\" stroke=\"#ddd\" stroke-width=\"1\"/>\n" % [px, px, h]
		gx += grid_m
	var gz := minz
	while gz <= maxz:
		var pz := int((gz - minz) * scale)
		svg += "<line x1=\"0\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"#ddd\" stroke-width=\"1\"/>\n" % [pz, w, pz]
		gz += grid_m
	# Beds
	for b in beds:
		var bx := float(b.get("x", 0)); var bz := float(b.get("z", 0))
		var bw := float(b.get("width_m", 1)); var bd := float(b.get("depth_m", 1))
		var rx := int((bx - bw / 2 - minx) * scale)
		var ry := int((bz - bd / 2 - minz) * scale)
		var rw := int(bw * scale); var rh := int(bd * scale)
		svg += "<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#8b6f47\" stroke=\"#3a2a1a\" stroke-width=\"2\" rx=\"4\"/>\n" % [rx, ry, rw, rh]
		svg += "<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#fff\" text-anchor=\"middle\">%s</text>\n" % [rx + rw / 2, ry + rh / 2 + 4, _escape_xml(str(b.get("name", "bed")))]
	# Hardscape
	for hh in hardscape:
		var hx := float(hh.get("x", 0)); var hz := float(hh.get("z", 0))
		var hw := float(hh.get("width_m", 1)); var hd := float(hh.get("depth_m", 1))
		var rx := int((hx - hw / 2 - minx) * scale)
		var ry := int((hz - hd / 2 - minz) * scale)
		var rw := int(hw * scale); var rh := int(hd * scale)
		svg += "<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#999\" stroke=\"#555\" stroke-width=\"1\"/>\n" % [rx, ry, rw, rh]
	# North arrow
	svg += "<polygon points=\"%d,%d %d,%d %d,%d\" fill=\"#222\"/>\n" % [w - 30, 20, w - 20, 40, w - 40, 40]
	svg += "<text x=\"%d\" y=\"%d\" font-size=\"12\" fill=\"#222\">N</text>\n" % [w - 24, 16]
	# Scale bar
	svg += "<line x1=\"10\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"#222\" stroke-width=\"2\"/>\n" % [h - 20, 10 + int(1.0 * scale), h - 20]
	svg += "<text x=\"10\" y=\"%d\" font-size=\"10\" fill=\"#222\">1 m</text>\n" % [h - 24]
	svg += "</svg>\n"
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "message": "Could not write file: " + path}
	f.store_string(svg)
	f.close()
	return {"ok": true, "path": path, "message": ""}

static func _escape_xml(t: String) -> String:
	return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&apos;")

static func export_bed_map_png(project: Dictionary, path: String, viewport_size: Vector2i = Vector2i(1200, 900)) -> Dictionary:
	# Render via SubViewport; safe cleanup. In headless, may produce empty; still attempt.
	if path.strip_edges() == "":
		return {"ok": false, "message": "Choose a file path."}
	var vp := SubViewport.new()
	vp.size = viewport_size
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Build a simple scene: ColorRect background + draw beds as ColorRects via a node tree
	var root := Control.new()
	root.size = Vector2(viewport_size)
	vp.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.96, 0.95, 0.9)
	bg.size = Vector2(viewport_size)
	root.add_child(bg)
	# We can't easily draw text without labels; use labels.
	var beds: Array = project.get("beds", [])
	for b in beds:
		var r := ColorRect.new()
		r.color = Color(0.55, 0.43, 0.28)
		var sx := float(b.get("x", 0)) * 40.0 + viewport_size.x / 2.0
		var sz := float(b.get("z", 0)) * 40.0 + viewport_size.y / 2.0
		var sw := float(b.get("width_m", 1)) * 40.0
		var sh := float(b.get("depth_m", 1)) * 40.0
		r.position = Vector2(sx - sw / 2, sz - sh / 2)
		r.size = Vector2(sw, sh)
		root.add_child(r)
		var lbl := Label.new()
		lbl.text = str(b.get("name", ""))
		lbl.position = Vector2(sx - sw / 2, sz - sh / 2)
		root.add_child(lbl)
	# Add to scene tree temporarily to render
	var tree := Engine.get_main_loop()
	if not (tree is SceneTree):
		vp.queue_free()
		root.queue_free()
		return {"ok": false, "message": "Not in a scene tree; cannot render PNG."}
	tree.root.add_child(vp)
	await tree.process_frame
	await tree.process_frame
	var img := vp.get_texture().get_image()
	# cleanup
	if vp.get_parent() != null:
		vp.get_parent().remove_child(vp)
	vp.queue_free()
	root.queue_free()
	if img == null:
		return {"ok": false, "message": "Could not capture viewport image."}
	var err := img.save_png(path)
	if err != OK:
		return {"ok": false, "message": "Could not save PNG: " + str(err)}
	return {"ok": true, "path": path, "message": ""}

# --- Worklist HTML (moved from almanac_view) ---
static func _esc(text: String) -> String:
	return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

static func _csv_field(text: String) -> String:
	# Quote field and neutralize formula injection.
	var t := text
	if t != "" and t[0] in ["=", "+", "-", "@", "\t", "\r"]:
		t = "'" + t
	t = t.replace("\"", "\"\"")
	return "\"" + t + "\""

static func _html_range(a: String, b: String) -> String:
	if not GrowDates.is_valid_date(a):
		return "—"
	if not GrowDates.is_valid_date(b) or b == "":
		b = a
	if a == b:
		return GrowDates.format_short(a) + ", " + str(GrowDates.parse_date(a).get("year", ""))
	return GrowDates.format_range(a, b, true)

static func build_worklist_html(wl: Dictionary) -> String:
	## Self-contained, print-friendly HTML. Includes region, units, generated date/time, forecast
	## label and issue time when used, suggested/chosen/actual dates, evidence and limitations.
	var week_start := str(wl.get("week_start", GrowDates.today_iso()))
	var week_end := str(wl.get("week_end", GrowDates.add_days(week_start, 6)))
	var region := str(wl.get("region_label", "Region not set"))
	var units := str(wl.get("units", "imperial"))
	var units_label := "Imperial (ft/in, °F)" if units == "imperial" else "Metric (m/cm, °C)"
	var generated := str(wl.get("generated_at", ""))
	if generated == "":
		generated = GrowDates.now_local_iso()
	var title := str(wl.get("title", "G.R.O.W. weekly worklist"))
	var weather: Dictionary = wl.get("weather", {}) if wl.get("weather") is Dictionary else {}
	var w_label := str(weather.get("label", weather.get("state_label", "")))
	var w_state := str(weather.get("state", "unavailable"))
	var w_issued := str(weather.get("issued_at", ""))
	var w_age := str(weather.get("age_label", ""))
	var w_fetched := str(weather.get("fetched_at", ""))
	var items: Array = wl.get("items", []) if wl.get("items") is Array else []
	var notes: Array = wl.get("notes", []) if wl.get("notes") is Array else []

	var out: Array = []
	out.append("<!doctype html>")
	out.append("<html lang=\"en\"><head><meta charset=\"utf-8\">")
	out.append("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">")
	out.append("<title>G.R.O.W. weekly worklist — %s</title>" % _esc(GrowDates.format_week_range(week_start)))
	out.append("<style>")
	out.append(":root{--ink:#1E2A22;--soft:#5E665B;--faint:#8A8F84;--paper:#F7F2E8;--card:#FFFDF8;--line:#D8CCB6;--lilac:#6D4A86;--cedar:#B97845;--forest:#173B2C;}")
	out.append("*{box-sizing:border-box}html,body{margin:0;padding:0;background:var(--paper);color:var(--ink)}")
	out.append("body{font-family:'Lato','Segoe UI',Arial,sans-serif;font-size:10.5pt;line-height:1.45}")
	out.append(".sheet{max-width:190mm;margin:0 auto;padding:16mm 12mm 14mm}")
	out.append(".brand{display:flex;align-items:baseline;justify-content:space-between;border-bottom:2px solid var(--forest);padding-bottom:6px}")
	out.append(".brand strong{font-family:Georgia,'Times New Roman',serif;font-size:24pt;letter-spacing:.02em;color:var(--forest)}")
	out.append(".brand span{font-size:8pt;letter-spacing:.12em;text-transform:uppercase;color:var(--soft)}")
	out.append("h1{font-family:Georgia,'Times New Roman',serif;font-weight:normal;font-size:26pt;line-height:1.1;margin:14px 0 2px}")
	out.append(".meta{display:grid;grid-template-columns:1fr 1fr;gap:2px 18px;margin:8px 0 12px;font-size:9pt;color:var(--soft)}")
	out.append(".meta b{color:var(--ink)}")
	out.append(".weather{border:1px solid var(--line);background:var(--card);border-radius:8px;padding:8px 10px;margin:0 0 12px;font-size:9pt}")
	out.append(".weather b{display:block;font-size:10pt;margin-bottom:2px}")
	out.append("table{width:100%;border-collapse:collapse;margin-top:6px}")
	out.append("th{font-size:8pt;letter-spacing:.08em;text-transform:uppercase;color:var(--soft);text-align:left;border-bottom:1.5px solid var(--forest);padding:6px 5px;vertical-align:bottom}")
	out.append("td{border-bottom:1px solid var(--line);padding:7px 5px;vertical-align:top;font-size:9.5pt}")
	out.append("tr{page-break-inside:avoid}")
	out.append(".chip{display:inline-block;border:1px solid var(--line);border-radius:10px;padding:1px 7px;font-size:8pt;font-weight:bold;white-space:nowrap}")
	out.append(".kind{display:inline-block;min-width:18px;height:18px;line-height:18px;text-align:center;border-radius:4px;color:#fff;font-size:8pt;font-weight:bold;margin-right:4px}")
	out.append(".title{font-weight:bold}")
	out.append(".sub{color:var(--soft);font-size:8.5pt}")
	out.append(".dates{white-space:nowrap;font-variant-numeric:tabular-nums}")
	out.append(".basis{color:var(--soft);font-size:8.5pt}")
	out.append(".gap{color:#7A4E1B;font-weight:bold}")
	out.append(".notes{border-top:1px solid var(--line);margin-top:14px;padding-top:8px;font-size:8.5pt;color:var(--soft)}")
	out.append(".notes li{margin-bottom:3px}")
	out.append(".foot{margin-top:14px;border-top:1.5px solid var(--forest);padding-top:6px;font-size:8pt;color:var(--soft)}")
	out.append("@media print{@page{size:A4;margin:12mm}body{background:#fff}.sheet{max-width:none;padding:0}a{color:inherit;text-decoration:none}}")
	out.append("</style></head><body><div class=\"sheet\">")
	out.append("<div class=\"brand\"><strong>G.R.O.W.</strong><span>Garden Resource and Organization Workspace</span></div>")
	out.append("<h1>%s</h1>" % _esc(title))
	out.append("<div class=\"meta\">")
	out.append("<div><b>Week:</b> %s</div>" % _esc(GrowDates.format_week_range(week_start)))
	out.append("<div><b>Region:</b> %s</div>" % _esc(region))
	out.append("<div><b>Units:</b> %s</div>" % _esc(units_label))
	out.append("<div><b>Generated:</b> %s</div>" % _esc(generated))
	out.append("</div>")
	out.append("<div class=\"weather\"><b>Weather used on this worklist: %s</b>")
	if w_label != "":
		out.append("%s<br>" % _esc(w_label))
	if w_state == "sample":
		out.append("Sample weather — not a forecast. It is shown only as a labeled demo and does not change planting dates.")
	elif w_state == "unavailable":
		out.append("Weather is unavailable. No forecast values are invented for this worklist.")
	elif w_state == "stale":
		out.append("Stale cached forecast. Refresh before relying on it.")
	elif w_state in ["live", "cached"]:
		out.append("Official National Weather Service forecast data.")
	else:
		out.append("No forecast was attached to this worklist.")
	if w_issued != "":
		out.append(" Issued: %s." % _esc(w_issued))
	if w_age != "":
		out.append(" Age: %s." % _esc(w_age))
	if w_fetched != "" and w_issued == "":
		out.append(" Fetched / snapshot: %s." % _esc(w_fetched))
	out.append("</div>")
	out.append("<table><thead><tr><th style=\"width:22%\">Window</th><th>Task / window</th><th style=\"width:14%\">Evidence</th><th style=\"width:22%\">Dates</th></tr></thead><tbody>")
	if items.is_empty():
		out.append("<tr><td colspan=\"4\">No scheduled tasks, bloom windows or watch items in this week for the current filters.</td></tr>")
	for raw in items:
		if not (raw is Dictionary):
			continue
		var it: Dictionary = raw
		var kind := GrowAlmanac.item_kind(it)
		var title_s := GrowAlmanac.item_title(it)
		var where_s := GrowAlmanac.item_where(it)
		var sug_s := str(it.get("suggested_start", it.get("start_date", "")))
		var sug_e := str(it.get("suggested_end", it.get("end_date", sug_s)))
		var cho_s := str(it.get("chosen_start", ""))
		var cho_e := str(it.get("chosen_end", ""))
		var act_s := str(it.get("actual_date", ""))
		var evidence := str(it.get("evidence_label", ""))
		var basis := str(it.get("timing_basis", it.get("why", "")))
		var limits := str(it.get("limitations", ""))
		var status := str(it.get("status", ""))
		if kind in ["bloom", "bloom_gap", "watch", "frost", "heat"]:
			sug_s = GrowAlmanac.item_start(it)
			sug_e = GrowAlmanac.item_end(it)
			cho_s = ""
			cho_e = ""
		var date_bits: Array = []
		if kind == "bloom":
			date_bits.append("Expected window: " + _html_range(sug_s, sug_e))
		elif kind in ["bloom_gap", "watch", "frost", "heat"]:
			date_bits.append(_html_range(GrowAlmanac.item_start(it), GrowAlmanac.item_end(it)))
		else:
			date_bits.append("Suggested: " + _html_range(sug_s, sug_e))
			if cho_s != "" and GrowDates.is_valid_date(cho_s):
				date_bits.append("Chosen: " + _html_range(cho_s, cho_e if GrowDates.is_valid_date(cho_e) else cho_s))
			date_bits.append("Actual: " + (_html_range(act_s, act_s) if GrowDates.is_valid_date(act_s) else "not recorded"))
		var tcell := "<span class=\"kind\" style=\"background:%s\">%s</span><span class=\"title\">%s</span>" % [GrowAlmanac.kind_color(kind).to_html(false), _esc(GrowAlmanac.kind_initial(kind)), _esc(title_s)]
		if where_s != "":
			tcell += "<div class=\"sub\">%s</div>" % _esc(where_s)
		if basis != "":
			tcell += "<div class=\"basis\">%s</div>" % _esc(basis)
		if limits != "":
			tcell += "<div class=\"basis gap\">Guidance gap: %s</div>" % _esc(limits)
		var status_html := ""
		if status != "" and status != "open" and status != "info":
			status_html = "<div class=\"sub\">Status: %s</div>" % _esc(status.capitalize())
		out.append("<tr><td>%s%s</td><td>%s</td><td><span class=\"chip\">%s</span></td><td class=\"dates\">%s</td></tr>" % [
			_esc(GrowAlmanac.kind_label(kind)), status_html, tcell, _esc(evidence if evidence != "" else GrowSchema.evidence_label(str(it.get("evidence_kind", "")))), "<br>".join(date_bits),
		])
	out.append("</tbody></table>")
	if not notes.is_empty():
		out.append("<div class=\"notes\"><b>Notes and limits</b><ul>")
		for n in notes:
			out.append("<li>%s</li>" % _esc(str(n)))
		out.append("</ul></div>")
	out.append("<div class=\"foot\">G.R.O.W. — Garden Resource and Organization Workspace. Planting windows come from reviewed regional growing rules. Bloom windows and bloom-gap results are model estimates, not a bloom forecast. Historical freeze statistics are not a forecast. A living garden can differ from any guide.</div>")
	out.append("</div></body></html>")
	return "\n".join(out) + "\n"

static func write_worklist_html(wl: Dictionary, path: String = "") -> Dictionary:
	var target := path
	if target == "":
		target = "user://exports/grow-weekly-worklist-%s.html" % str(wl.get("week_start", GrowDates.today_iso()))
	var abs_path := target if target.is_absolute_path() else ProjectSettings.globalize_path(target)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "message": "Could not write the print file.", "path": target}
	var html := build_worklist_html(wl)
	f.store_string(html)
	f.close()
	return {"ok": true, "path": target, "abs_path": abs_path, "html": html, "message": ""}


static func export_year_review(project: Dictionary, pack: Dictionary, path: String = "") -> Dictionary:
	var target := path
	if target == "":
		target = "user://exports/grow-year-review-%d.md" % int(project.get("planning_year", 2027))
	var abs_path := target if target.is_absolute_path() else ProjectSettings.globalize_path(target)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var year := int(project.get("planning_year", 2027))
	var lines: Array = []
	lines.append("# Garden Year in Review — %d" % year)
	lines.append("")
	lines.append("Project: %s" % str(project.get("name", "Garden")))
	lines.append("Region: %s" % str(project.get("region", {}).get("label", "")))
	lines.append("")
	# Harvest entries (prefer journal_entries, fall back to observations)
	var harvests: Array = []
	var source := project.get("journal_entries", [])
	if not (source is Array) or source.is_empty():
		source = project.get("observations", [])
	for obs in source:
		if obs is Dictionary and (str(obs.get("kind", "")) == "harvest" or str(obs.get("category", "")) == "harvest"):
			harvests.append(obs)
	lines.append("## Harvests (%d)" % harvests.size())
	for h in harvests:
		lines.append("- %s — %s (weight %s g)" % [str(h.get("observed_at", "")), str(h.get("linked_label", "")), str(h.get("original_value", {}).get("number", "—"))])
	lines.append("")
	# Bloom gaps
	var gaps: Array = GrowAlmanac.find_bloom_gaps(project, pack, year) if (GrowAlmanac != null) else []
	lines.append("## Bloom gaps (%d)" % gaps.size())
	for g in gaps:
		lines.append("- %s: %s" % [str(g.get("bed_name", "")), str(g.get("detail", ""))])
	lines.append("")
	# Season history / rotation
	var hist: Array = project.get("season_history", [])
	lines.append("## Season history entries (%d)" % hist.size())
	for h in hist:
		if h is Dictionary:
			lines.append("- %s: %s in %s" % [str(h.get("year", "")), str(h.get("plant_id", "")), str(h.get("bed_id", ""))])
	lines.append("")
	lines.append("Generated by G.R.O.W. from the project model. No values are invented.")
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "message": "Could not write file: " + target}
	f.store_string("\n".join(lines) + "\n")
	f.close()
	return {"ok": true, "path": target, "abs_path": abs_path, "message": ""}
