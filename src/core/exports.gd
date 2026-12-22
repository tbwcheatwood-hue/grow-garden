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
			text += "\"%s\",%d,%d,%d,%s\n" % [str(r.plant).replace("\"", "\"\""), r.need, r.have, r.viability, r.status]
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
	return t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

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
	if tree is SceneTree:
		tree.root.add_child(vp)
	var img := vp.get_texture().get_image()
	# cleanup
	if tree is SceneTree and vp.get_parent() != null:
		vp.get_parent().remove_child(vp)
	vp.queue_free()
	root.queue_free()
	if img == null:
		return {"ok": false, "message": "Could not capture viewport image."}
	var err := img.save_png(path)
	if err != OK:
		return {"ok": false, "message": "Could not save PNG: " + str(err)}
	return {"ok": true, "path": path, "message": ""}
