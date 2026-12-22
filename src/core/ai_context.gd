extends RefCounted
class_name GrowAIContext
## Builds a clamped JSON context snapshot for the AI.

static func build_snapshot(project: Dictionary, pack: Dictionary, region: Dictionary, weather: Dictionary, worklist_items: Array, journal_entries: Array, cfg: Dictionary, loaded_context_length: int = 0) -> Dictionary:
	var max_tokens := int(cfg.get("max_context_tokens", 2200))
	var loaded_ctx := loaded_context_length
	if loaded_ctx <= 0:
		loaded_ctx = int(cfg.get("loaded_context_length", 0))
	if loaded_ctx > 0:
		var reserve := int(loaded_ctx * 0.4)
		var budget := loaded_ctx - reserve
		if budget < max_tokens:
			max_tokens = budget
		if max_tokens < 400:
			max_tokens = 400
	var snap := {
		"location": {
			"label": str(project.get("location", {}).get("label", "")),
			"lat": project.get("location", {}).get("lat", null),
			"lon": project.get("location", {}).get("lon", null),
			"usda_zone": str(project.get("location", {}).get("usda_zone", "")),
			"last_spring_frost_md": str(project.get("location", {}).get("last_spring_frost_md", "")),
			"first_fall_frost_md": str(project.get("location", {}).get("first_fall_frost_md", "")),
		},
		"date": GrowDates.today_iso(),
		"planning_year": int(project.get("planning_year", 0)),
		"weather": _weather_summary(weather),
		"alerts": _alerts(weather),
		"beds": [],
		"plantings": [],
		"worklist": [],
		"journal": [],
	}
	# beds
	for b in project.get("beds", []):
		snap["beds"].append({
			"id": str(b.get("id","")),
			"name": str(b.get("name","")),
			"width_m": b.get("width_m",0),
			"depth_m": b.get("depth_m",0),
			"sun": str(b.get("sun","")),
		})
	# plantings
	for inst in project.get("plant_instances", []):
		snap["plantings"].append({
			"planting_id": str(inst.get("id","")),
			"plant_id": str(inst.get("plant_id","")),
			"bed_id": str(inst.get("bed_id","")),
			"status": str(inst.get("status","")),
			"planted_year": inst.get("planted_year", null),
		})
	# worklist top 10
	var wl := worklist_items.duplicate()
	if wl.size() > 10:
		wl = wl.slice(0, 10)
	for t in wl:
		if t is Dictionary:
			snap["worklist"].append({"id": str(t.get("id","")), "title": str(t.get("title","")), "status": str(t.get("status",""))})
	# journal last 5
	var je := journal_entries.duplicate()
	if je.size() > 5:
		je = je.slice(je.size() - 5, je.size())
	for j in je:
		if j is Dictionary:
			snap["journal"].append({"date": str(j.get("date_iso","")), "category": str(j.get("category","")), "notes": str(j.get("notes","")).substr(0, 200)})
	# prune if too large: trim journal then worklist
	while _estimate_tokens(snap) > max_tokens and snap["journal"].size() > 0:
		snap["journal"].pop_front()
	while _estimate_tokens(snap) > max_tokens and snap["worklist"].size() > 0:
		snap["worklist"].pop_front()
	return snap

static func _weather_summary(w: Dictionary) -> Dictionary:
	return {
		"state": str(w.get("state","")),
		"min_low_f": w.get("min_low_f", null),
		"next_frost": w.get("next_frost", null),
	}

static func _alerts(w: Dictionary) -> Array:
	var out: Array = []
	for a in w.get("alerts", []):
		if a is Dictionary:
			out.append({"event": str(a.get("event","")), "severity": str(a.get("severity",""))})
	return out

static func _estimate_tokens(snap: Dictionary) -> int:
	var txt := JSON.stringify(snap)
	return int(txt.length() / 4.0)

static func trim_stateless_history(system_prompt: String, history: Array, max_turns: int = 8) -> Array:
	var out: Array = []
	# strip reasoning from history entries
	var cleaned: Array = []
	for h in history:
		if not (h is Dictionary):
			continue
		var c = h.duplicate(true)
		if c.has("reasoning_text"):
			c.erase("reasoning_text")
		if c.has("reasoning"):
			c.erase("reasoning")
		# strip think blocks from content
		if c.has("content") and c["content"] is String:
			c["content"] = _strip_think(str(c["content"]))
		cleaned.append(c)
	# keep last max_turns
	if cleaned.size() > max_turns:
		cleaned = cleaned.slice(cleaned.size() - max_turns, cleaned.size())
	out.append({"role": "system", "content": system_prompt})
	for c in cleaned:
		out.append(c)
	return out

static func _strip_think(s: String) -> String:
	var out := s
	while true:
		var i := out.find("<think>")
		if i < 0:
			break
		var j := out.find("</think>", i)
		if j < 0:
			out = out.substr(0, i)
			break
		out = out.substr(0, i) + out.substr(j + 8)
	return out

static func library_context(query: String, limit: int = 3, max_chars: int = 2400) -> String:
	var db = load("res://src/core/library_db.gd")
	if db == null:
		return ""
	if db.has_method("search_for_ai_context"):
		return str(db.search_for_ai_context(query, limit, max_chars))
	return ""

static func compute_briefing_hash(project: Dictionary, weather_state: Dictionary, worklist_items: Array) -> String:
	var key := str(project.get("id","")) + "|" + GrowDates.today_iso() + "|" + JSON.stringify(weather_state) + "|" + str(worklist_items.size())
	# simple hash via Godot's hash? Use md5
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(key.to_utf8_buffer())
	return ctx.finish().hex_encode()
