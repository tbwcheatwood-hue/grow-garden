class_name GrowAlmanac
## G.R.O.W. calendar rules engine. One calendar rules engine. Views do not reimplement truth here.
##
## Static functions below match CONTRACTS.md section 5 exactly.
## Bloom rules are the one authoritative source for bloom windows.
## Task IDs are deterministic: task:<instance_id>:<kind>:<planning_year>:<rule_id>; add :s<n> only for numbered successions of the same rule with unique dates.
##
## Honesty rules:
## - No fabricated measurements, no live weather computed here. Weather is passed in when a function needs it.
## - Manually entered baseline overrides historical median and is labeled manual_baseline.
## - Bloom windows for sample established perennials are modeled in the instance planted_year; do not pretend 2027 bloom occurred.

const REGION_FIXTURE_PATH := "res://assets/data/region_dallas_ga.json"
const PACK_FIXTURE_PATH := "res://assets/data/plants_mn_twin_cities.json"

const KIND_LABELS := {
	"start_indoors": "Start indoors",
	"harden_off": "Harden off",
	"transplant": "Transplant",
	"direct_sow": "Direct sow",
	"succession_sow": "Succession sow",
	"harvest": "Harvest",
	"care": "Care",
	"bloom": "Bloom window",
	"watch": "Watch",
	"frost": "Watch",
	"heat": "Watch",
	"bloom_gap": "Bloom gap",
	"note": "Note",
}
const KIND_COLORS := {
	"start_indoors": Color("#3E7370"),
	"harden_off": Color("#6F8B6F"),
	"transplant": Color("#22513D"),
	"direct_sow": Color("#B97845"),
	"succession_sow": Color("#C68B45"),
	"harvest": Color("#8E4D66"),
	"care": Color("#5E665B"),
	"bloom": Color("#8E6AA8"),
	"bloom_gap": Color("#6D4A86"),
	"watch": Color("#7A4E1B"),
	"frost": Color("#7A4E1B"),
	"heat": Color("#7A4E1B"),
}
const KIND_INITIALS := {
	"start_indoors": "I",
	"harden_off": "H",
	"transplant": "T",
	"direct_sow": "S",
	"succession_sow": "2",
	"harvest": "V",
	"care": "C",
	"bloom": "B",
	"bloom_gap": "G",
	"watch": "!",
	"frost": "!",
	"heat": "!",
}

static func kind_label(kind: String) -> String:
	return str(KIND_LABELS.get(kind, kind.capitalize() if kind != "" else "Window"))

static func kind_color(kind: String) -> Color:
	return KIND_COLORS.get(kind, Color("#5E665B"))

static func kind_initial(kind: String) -> String:
	if KIND_INITIALS.has(kind):
		return str(KIND_INITIALS[kind])
	return kind.substr(0, 1).to_upper() if kind != "" else "·"

static func item_start(it: Dictionary) -> String:
	for k in ["_start", "start_date", "chosen_start", "suggested_start", "date", "start"]:
		var v = it.get(k, "")
		if v is String and GrowDates.is_valid_date(v):
			return v
	return ""

static func item_end(it: Dictionary) -> String:
	var s := item_start(it)
	for k in ["_end", "end_date", "chosen_end", "suggested_end", "date", "end"]:
		var v = it.get(k, "")
		if v is String and GrowDates.is_valid_date(v):
			return v
	return s

static func item_kind(it: Dictionary) -> String:
	for k in ["_kind", "kind", "task_type", "type"]:
		var v = str(it.get(k, ""))
		if v != "":
			return v
	return "care"

static func item_title(it: Dictionary) -> String:
	for k in ["_title", "title", "label", "name"]:
		var v = str(it.get(k, ""))
		if v != "":
			return v
	return "Garden window"

static func item_where(it: Dictionary) -> String:
	for k in ["_where", "where", "bed_name", "location"]:
		var v = str(it.get(k, ""))
		if v != "":
			return v
	return ""

static func _str(value: Variant) -> String:
	if value == null:
		return ""
	if value is String:
		return value
	return str(value)

static func _num(value, fallback: int = 0) -> int:
	if value == null:
		return fallback
	if value is bool:
		return 1 if value else 0
	if value is int or value is float:
		return int(round(float(value)))
	if value is String and value.strip_edges() != "" and value.is_valid_int():
		return int(value.strip_edges())
	return fallback

static func _read_json(path: String, fallback: Dictionary) -> Dictionary:
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var parsed : Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed == null:
		return fallback
	if parsed is Dictionary:
		return parsed
	return {}

static func _date(md: String, year: int) -> String:
	var parts: Array = md.split("-")
	var month: int = 0
	var day: int = 0
	if parts.size() == 2:
		month = int(parts[0])
		day = int(parts[1])
	else:
		if parts.size() >= 3:
			month = int(parts[1])
			day = int(parts[2])
		if int(parts[0]) > 12 and parts.size() >= 3:
			year = int(parts[0])
	return GrowDates.make_date(year, month, day)

static func _order(start_md: String, end_md: String, year0: int) -> Dictionary:
	var start_parts: Array = start_md.split("-")
	var end_parts: Array = end_md.split("-")
	var start_month: int = int(start_parts[0]) if start_parts.size() >= 1 else 0
	var start_day: int = int(start_parts[1]) if start_parts.size() >= 2 else 0
	var end_month: int = int(end_parts[0]) if end_parts.size() >= 1 else 0
	var end_day: int = int(end_parts[1]) if end_parts.size() >= 2 else 0
	var start := GrowDates.make_date(year0, start_month, start_day)
	var end := GrowDates.make_date(year0, end_month, end_day)
	if end < start:
		end = GrowDates.make_date(year0 + 1, end_month, end_day)
	return {"start": start, "end": end}

static func _overlap_days(a_start: String, a_end: String, b_start: String, b_end: String) -> int:
	var a0 := GrowDates.date_to_ordinal(a_start)
	var a1 := GrowDates.date_to_ordinal(a_end)
	var b0 := GrowDates.date_to_ordinal(b_start)
	var b1 := GrowDates.date_to_ordinal(b_end)
	var lo := maxi(a0, b0)
	var hi := mini(a1, b1)
	return maxi(hi - lo + 1, 0)

static func _spread_area_sq_m(mature_size: Dictionary) -> float:
	if mature_size == null or not mature_size.has("spread_in"):
		return 0.25
	var spread: Dictionary = mature_size.get("spread_in")
	var smin := float(spread.get("min", 0.25))
	var smax := float(spread.get("max", 0.25))
	if not bool(mature_size.get("unknown", false)) and smin > 0 and smax > 0:
		return (smin + smax) / 2.0 * 0.00064516
	return 0.25

static func load_pack() -> Dictionary:
	return _read_json(PACK_FIXTURE_PATH, {"region_id": GrowSchema.REGION_ID, "plants": [], "sources": []})

static func load_region() -> Dictionary:
	return _read_json(REGION_FIXTURE_PATH, {"region_id": GrowSchema.REGION_ID, "label": "Dallas, Georgia, US (Paulding County)", "sources": [], "freeze_normals": {}})

static func is_warm_zone(region: Dictionary) -> bool:
	var zone := str(region.get("hardiness_zone", region.get("usda_zone", "")))
	var digits := ""
	for ch in zone:
		if ch.is_valid_int():
			digits += ch
		else:
			break
	if digits == "":
		return false
	var num := int(digits)
	return num >= 7 and num <= 10

static func baseline_freeze_dates(project: Dictionary, region: Dictionary, year: int) -> Dictionary:
	var loc: Dictionary = project.get("location", {})
	# New location schema: explicit frost dates on the location object.
	var loc_spring: String = str(loc.get("last_spring_frost_md", ""))
	var loc_fall: String = str(loc.get("first_fall_frost_md", ""))
	if loc_spring != "" and loc_fall != "" and str(loc.get("climate_source", "")) != "":
		var last : String = _date(loc_spring, year)
		var first : String = _date(loc_fall, year)
		var prov: Dictionary = {
			"kind": "preset",
			"authority": "Location preset",
			"url": "",
			"station_url": "",
			"coverage": "Location " + str(loc.get("label", "")),
			"observed_at": "",
			"issued_at": "",
			"valid_from": last,
			"valid_until": first,
			"fetched_at": "",
			"assumptions": ["Preset frost dates for the active location."]
		}
		return {"spring": last, "fall": first, "source": "preset", "provenance": prov}
	var manual = loc.get("manual_freeze_baseline")
	if manual is Dictionary and str(manual.get("last_spring", "")) != "" and str(manual.get("first_fall", "")) != "":
		var last_md : String = str(manual.get("last_spring"))
		var first_md : String = str(manual.get("first_fall"))
		var last : String = _date(last_md, year)
		var first : String = _date(first_md, year)
		var prov: Dictionary = {
			"kind": "manual_measurement",
			"authority": "User baseline",
			"url": "",
			"station_url": "",
			"coverage": "User-entered microclimate baseline for this project",
			"observed_at": "",
			"issued_at": "",
			"valid_from": last,
			"valid_until": first,
			"fetched_at": "",
			"assumptions": ["User-set microclimate baseline overrides the station median."]
		}
		var prov_ret : Dictionary = {"spring": last, "fall": first, "source": "manual_baseline", "provenance": prov}
		return prov_ret
	var fn: Dictionary = region.get("freeze_normals", {})
	var spring_md: String = str(fn.get("spring", {}).get(".50", "04-23"))
	var fall_md: String = str(fn.get("fall", {}).get(".50", "10-18"))
	var spring: String = _date(spring_md, year)
	var fall: String = _date(fall_md, year)
	var prov: Dictionary = {
		"kind": "historical_estimate",
		"authority": "NOAA NCEI",
		"url": str(fn.get("dataset_url", "")),
		"station_url": str(fn.get("station_url", "")),
		"coverage": "Station %s, %s" % [str(region.get("station", {}).get("id", "")), str(fn.get("period", "1991-2020"))],
		"observed_at": "",
		"issued_at": "",
		"fetched_at": "",
		"assumptions": ["Historical statistic, not a forecast.", "32°F threshold used here."]
	}
	var prov_ret: Dictionary = {"spring": spring, "fall": fall, "source": "historical_estimate", "provenance": prov}
	return prov_ret

static func _rule(plant: Dictionary, kind: String) -> Dictionary:
	for rule in plant.get("rules", []):
		if str(rule.get("kind", "")) == kind:
			return rule
	if kind == "bloom" and not (plant.get("bloom", {}) == null):
		var bloom_obj: Dictionary = plant.get("bloom", {})
		var bl_rule: Dictionary = {
			"id": "rule_" + str(plant.get("id", "")) + "_bloom",
			"kind": "bloom",
			"anchor": "bloom_season",
			"start_md": str(bloom_obj.get("start_md", "")),
			"end_md": str(bloom_obj.get("end_md", "")),
			"source_ids": bloom_obj.get("source_ids", []),
			"confidence": "medium",
			"limitations": str(bloom_obj.get("note", "")) if str(bloom_obj.get("note", "")) != "" else "Regional estimate; actual bloom varies by site and year.",
			"timing_basis": "Regional bloom season from the plant pack bloom record.",
			"evidence_kind": "model",
			"evidence_label": "Bloom model"
		}
		return bl_rule
	return {}

static func _rule_by_id(pack: Dictionary, rule_id: String) -> Dictionary:
	for plant in pack.get("plants", []):
		for rule in plant.get("rules", []):
			if str(rule.get("id", "")) == rule_id:
				return rule
	return {}

static func _rule_start_end_from_rule(rule: Dictionary, project: Dictionary, pack: Dictionary, region: Dictionary, year0: int) -> Dictionary:
	var anchor := str(rule.get("anchor", ""))
	match anchor:
		"calendar":
			return _order(str(rule.get("start_md", "01-01")), str(rule.get("end_md", "12-31")), year0)
		"last_spring_freeze":
			return _rule_start_end_from_freeze_anchor(rule, project, year0, "spring", region)
		"first_fall_freeze":
			return _rule_start_end_from_freeze_anchor(rule, project, year0, "fall", region)
		"from_chosen":
			return _rule_start_end_from_chosen(rule, project, pack, region, year0)
		"bloom_season":
			return _order(str(rule.get("start_md", "01-01")), str(rule.get("end_md", "12-31")), year0)
		_:
			return {"start": "", "end": ""}

static func _rule_start_end_from_freeze_anchor(rule: Dictionary, project: Dictionary, year0: int, which: String, region: Dictionary) -> Dictionary:
	var baseline: Dictionary = baseline_freeze_dates(project, region, year0)
	var base := str(baseline.get(which, ""))
	var start_off := _num(rule.get("start_offset_days", 0))
	var end_off := _num(rule.get("end_offset_days", 0))
	var start := GrowDates.add_days(base, start_off)
	var end := GrowDates.add_days(base, end_off)
	if end < start:
		var next_year := int(base.substr(0, 4)) + 1
		end = GrowDates.make_date(next_year, int(base.substr(5, 2)), int(base.substr(8, 2)))
	return {"start": start, "end": end}

static func _rule_start_end_from_chosen(rule: Dictionary, project: Dictionary, pack: Dictionary, region: Dictionary, year0: int) -> Dictionary:
	var anchor_kind : String = str(rule.get("anchor_kind", ""))
	var chosen : String = _chosen_date(project, pack, region, year0, anchor_kind)
	if chosen == "":
		var fallback := _rule_start_end_from_anchor_kind(rule, anchor_kind, project, pack, region, year0)
		if fallback.get("start", "") == "":
			return {"start": "", "end": "", "basis_note": "No chosen date yet; using the suggested window."}
		return {"start": fallback.get("start", ""), "end": fallback.get("end", ""), "basis_note": "No chosen date yet; using the suggested window."}
	var start_off := _num(rule.get("start_offset_days", 0))
	var end_off := _num(rule.get("end_offset_days", 0))
	return {"start": GrowDates.add_days(chosen, start_off), "end": GrowDates.add_days(chosen, end_off)}

static func _chosen_date(project: Dictionary, pack: Dictionary, region: Dictionary, year0: int, anchor_kind: String) -> String:
	var inst_id : String = _instance_id_for_rule_id(anchor_kind, project, pack)
	if inst_id == "":
		return ""
	var anchor_rule := _rule_by_anchor_kind(anchor_kind, project, pack)
	var anchor_task_kind := str(anchor_rule.get("kind", ""))
	var state: Dictionary = project.get("task_states", {})
	var task_id : String = "task:" + inst_id + ":" + anchor_task_kind + ":" + str(year0) + ":" + anchor_kind
	if state.has(task_id):
		var task_state: Dictionary = state[task_id]
		if task_state.has("chosen_start") and str(task_state.get("chosen_start", "")) != "":
			return str(task_state.get("chosen_start", ""))
	if state.has(inst_id):
		var legacy_state: Dictionary = state[inst_id]
		if legacy_state.has("chosen_start") and str(legacy_state.get("chosen_start", "")) != "":
			return str(legacy_state.get("chosen_start", ""))
	return ""

static func _instance_id_for_rule_id(rule_id: String, project: Dictionary, pack: Dictionary) -> String:
	for inst in project.get("plant_instances", []):
		var pid : String = str(inst.get("plant_id", ""))
		var plant := GrowSchema.find_plant_def(pack, pid)
		if plant.is_empty():
			continue
		for r in plant.get("rules", []):
			if str(r.get("id", "")) == rule_id:
				return str(inst.get("id", ""))
	return ""

static func _rule_start_end_from_anchor_kind(rule: Dictionary, anchor_kind: String, project: Dictionary, pack: Dictionary, region: Dictionary, year0: int) -> Dictionary:
	var rule_obj := _rule_by_anchor_kind(anchor_kind, project, pack)
	if rule_obj.is_empty():
		return {"start": "", "end": ""}
	return _rule_start_end_from_rule(rule_obj, project, pack, region, year0)

static func _rule_by_anchor_kind(anchor_kind: String, project: Dictionary, pack: Dictionary) -> Dictionary:
	for inst in project.get("plant_instances", []):
		var pid : String = str(inst.get("plant_id", ""))
		var plant := GrowSchema.find_plant_def(pack, pid)
		if plant.is_empty():
			continue
		for r in plant.get("rules", []):
			if str(r.get("id", "")) == anchor_kind:
				return r
	return {}

static func _rule_window(rule: Dictionary, project: Dictionary, pack: Dictionary, region: Dictionary, year0: int) -> Dictionary:
	var result := _rule_start_end_from_rule(rule, project, pack, region, year0)
	var start := str(result.get("start", ""))
	var end := str(result.get("end", ""))
	if start == "" or end == "":
		return {"start": "", "end": "", "basis_note": str(result.get("basis_note", ""))}
	return {"start": start, "end": end}

static func _instance_id_from_anchor_kind(anchor_kind: String, project: Dictionary, pack: Dictionary) -> String:
	return _instance_id_for_rule_id(anchor_kind, project, pack)

static func _instance_for_task(project: Dictionary, inst_id: String) -> Dictionary:
	for inst in project.get("plant_instances", []):
		if str(inst.get("id", "")) == inst_id:
			return inst
	return {}

static func _task_title(kind: String, plant: Dictionary, instance: Dictionary, project: Dictionary) -> String:
	var cname := str(plant.get("common_name", plant.get("plant_id", "Plant")))
	var cultivar := str(plant.get("cultivar", "")) if plant.get("cultivar") != null and str(plant.get("cultivar", "")) != "" else ""
	var name := cname + ((", '" + cultivar + "'") if cultivar != "" else "")
	var bed := GrowSchema.find_bed(project, str(instance.get("bed_id", "")))
	var where := str(bed.get("name", "Bed"))
	match kind:
		"start_indoors":
			return "Start " + name + " indoors"
		"harden_off":
			return "Harden off " + name
		"transplant":
			return "Transplant " + name + " to " + where
		"direct_sow":
			return "Direct sow " + name + " in " + where
		"succession_sow":
			return "Plant another " + name + " in " + where
		"harvest":
			return "Harvest " + name + " from " + where
		"plant_out":
			return "Plant " + name + " in " + where
		"bloom":
			return "Bloom: " + name
		_:
			return name + " · " + kind

static func _task_what(kind: String, plant: Dictionary, rule: Dictionary) -> String:
	var basis := str(rule.get("timing_basis", ""))
	var note := str(plant.get("notes", "")) if plant.get("notes") != null else ""
	return "Timing basis: " + basis + (("\nNotes: " + note) if note != "" else "")

static func _weather_heat_watch(weather_snapshot: Dictionary, today: String) -> Dictionary:
	if not weather_snapshot.has("forecast") or not weather_snapshot.forecast is Dictionary:
		return {}
	var periods: Array = weather_snapshot.forecast.get("periods", [])
	var hi := 0.0
	for p in periods:
		if not p is Dictionary:
			continue
		if bool(p.get("is_daytime", false)):
			hi = maxf(hi, GrowWeather._to_float(p.get("temperature", 0.0)))
	if hi < 90:
		return {}
	return {
		"id": "watch:heat:day:" + today + ":" + str(weather_snapshot.get("location_key", "unknown")),
		"type": "heat",
		"title": "Heat watch: daytime high near " + str(int(round(hi))) + "°F",
		"detail": "NWS forecast shows a daytime high at or above " + str(90) + "°F in the next several periods. Plan shade and watering; this is a watch, not a task.",
		"valid_date": today,
		"location_key": str(weather_snapshot.get("location_key", "")),
		"evidence_kind": "forecast",
		"evidence_label": "NWS forecast",
		"evidence_detail": "Derived from forecast periods; heat day threshold " + str(90) + "°F.",
		"issued_at": str(weather_snapshot.get("fetched_at", today)),
		"age_label": "see forecast age",
		"primary_action": "open",
		"target": {"screen": "today", "object_id": "", "date": today, "mode": "day"},
		"actions": ["snooze", "skip"],
		"fixed": true
	}

static func _task_where(instance: Dictionary, project: Dictionary) -> String:
	var bed := GrowSchema.find_bed(project, str(instance.get("bed_id", "")))
	return str(bed.get("name", "Bed"))

static func _chosen_window(task: Dictionary) -> Dictionary:
	if task.has("chosen_start") and str(task.get("chosen_start", "")) != "":
		return {"start": str(task.get("chosen_start", "")), "end": str(task.get("chosen_end", ""))}
	return {"start": str(task.get("suggested_start", "")), "end": str(task.get("suggested_end", ""))}

static func _window_includes(task: Dictionary, day: String) -> bool:
	var w := _chosen_window(task)
	if w.get("start", "") == "" or w.get("end", "") == "":
		return false
	return GrowDates.date_to_ordinal(w.get("start", "")) <= GrowDates.date_to_ordinal(day) and GrowDates.date_to_ordinal(day) <= GrowDates.date_to_ordinal(w.get("end", ""))

static func _provenance_for_rule(pack: Dictionary, rule: Dictionary) -> Array:
	var out: Array = []
	var source_ids: Array = rule.get("source_ids", [])
	for sid in source_ids:
		var s := GrowSchema.pack_source(pack, str(sid))
		if not s.is_empty():
			out.append(s)
	return out

static func _rule_evidence(rule: Dictionary, pack: Dictionary, region: Dictionary) -> Dictionary:
	var evidence_kind := str(rule.get("evidence_kind", "growing_guide"))
	var evidence_label := str(rule.get("evidence_label", "Growing guide"))
	var provenance := _provenance_for_rule(pack, rule)
	var confidence := str(rule.get("confidence", "medium"))
	var limitations := str(rule.get("limitations", ""))
	if limitations == "":
		limitations = "Timing is regional and model-based; verify with the source."
	return {"evidence_kind": evidence_kind, "evidence_label": evidence_label, "provenance": provenance, "confidence": confidence, "limitations": limitations}

static func _dedup_schedule(schedule: Array) -> Array:
	var seen: Dictionary = {}
	var out: Array = []
	for t in schedule:
		if t.is_empty():
			continue
		var id : String = str(t.get("id", ""))
		if seen.has(id):
			continue
		seen[id] = true
		out.append(t)
	return out

static func build_schedule(project: Dictionary, pack: Dictionary, year: int) -> Array:
	var schedule: Array = []
	var region: Dictionary = project.get("region", load_region())
	if not (region is Dictionary) or region.is_empty():
		region = load_region()
	var baseline: Dictionary = baseline_freeze_dates(project, region, year)
	var state: Dictionary = {"project": project, "baseline": baseline}
	var used_ids := {}
	var successions := {}
	for inst in project.get("plant_instances", []):
		var pid : String = str(inst.get("plant_id", ""))
		var inst_id : String = str(inst.get("id", ""))
		var plant := GrowSchema.find_plant_def(pack, pid)
		if plant.is_empty():
			continue
		var i_year := int(inst.get("planted_year", year))
		var use_year := year if i_year <= year else year
		for kind in ["start_indoors", "harden_off", "transplant", "direct_sow", "succession_sow", "harvest", "plant_out"]:
			var task := _schedule_one(project, pack, region, inst, plant, kind, use_year, state, used_ids, successions)
			if not task.is_empty():
				schedule.append(task)
	schedule = _dedup_schedule(schedule)
	# Warm-zone (USDA 7-10) dual season: add qualifying fall planting windows.
	var region_for_zone: Dictionary = project.get("region", load_region())
	if not (region_for_zone is Dictionary) or region_for_zone.is_empty():
		region_for_zone = load_region()
	if is_warm_zone(region_for_zone):
		var fall_tasks := fall_planting_tasks(project, pack, year)
		for ft in fall_tasks:
			schedule.append(ft)
	schedule = _dedup_schedule(schedule)
	return schedule

static func _schedule_one(project: Dictionary, pack: Dictionary, region: Dictionary, instance: Dictionary, plant: Dictionary, kind: String, year0: int, state: Dictionary, used_ids: Dictionary, successions: Dictionary) -> Dictionary:
	var rule := _rule(plant, kind)
	if rule.is_empty():
		return {}
	var inst_id : String = str(instance.get("id", ""))
	var rule_id : String = str(rule.get("id", ""))
	var id : String = "task:" + inst_id + ":" + kind + ":" + str(year0) + ":" + rule_id
	if kind == "succession_sow" and rule.get("start_md") != null and rule.get("end_md") != null:
		id = _succession_id(id, project, pack, region, instance, plant, year0, rule, successions)
	if used_ids.has(id):
		return {}
	used_ids[id] = true
	var window : Dictionary = _rule_window(rule, project, pack, region, year0)
	if window.get("start", "") == "" or window.get("end", "") == "":
		return {}
	var chosen : Dictionary = _chosen_window_from_state(project, id, window)
	var evidence := _rule_evidence(rule, pack, region)
	var task := {
		"id": id,
		"kind": kind,
		"plant_instance_id": inst_id,
		"plant_id": str(instance.get("plant_id", "")),
		"bed_id": str(instance.get("bed_id", "")),
		"title": _task_title(kind, plant, instance, project),
		"what": _task_what(kind, plant, rule),
		"where": _task_where(instance, project),
		"why": str(rule.get("why", "")) if rule.get("why") != null else "",
		"suggested_start": window.get("start", ""),
		"suggested_end": window.get("end", ""),
		"chosen_start": chosen.get("start", ""),
		"chosen_end": chosen.get("end", ""),
		"actual_date": null,
		"status": "open",
		"window_kind": "chosen" if chosen.get("start", "") != window.get("start", "") else "suggested",
		"user_edited": chosen.get("start", "") != window.get("start", ""),
		"timing_basis": str(rule.get("timing_basis", "")),
		"rule_id": rule_id,
		"evidence_kind": evidence.evidence_kind,
		"evidence_label": evidence.evidence_label,
		"provenance": evidence.provenance,
		"confidence": evidence.confidence,
		"limitations": evidence.limitations,
		"editable": true,
		"is_watch": false,
		"anchor": str(rule.get("anchor", "")),
	}
	return task


static func _succession_id(id: String, project: Dictionary, pack: Dictionary, region: Dictionary, instance: Dictionary, plant: Dictionary, year0: int, rule: Dictionary, successions: Dictionary) -> String:
	var anchor_rule_id : String = str(rule.get("id", ""))
	if anchor_rule_id == "":
		return id
	var first_sow : String = _chosen_date(project, pack, region, year0, anchor_rule_id)
	if first_sow == "":
		var rule_obj := _rule_by_anchor_kind(anchor_rule_id, project, pack)
		if rule_obj.is_empty():
			return id
		var window : Dictionary = _rule_window(rule_obj, project, pack, region, year0)
		first_sow = window.get("start", "")
	if first_sow == "":
		return id
	var key : String = anchor_rule_id + "|" + str(instance.get("id", ""))
	var n : int = int(successions.get(key, 0) + 1)
	successions[key] = n
	return id + ":s" + str(n)

static func _chosen_window_from_state(project: Dictionary, id: String, window: Dictionary) -> Dictionary:
	var state: Dictionary = project.get("task_states", {})
	if state.has(id):
		var st: Dictionary = state[id]
		if st.has("chosen_start") and str(st.get("chosen_start", "")) != "":
			return {"start": str(st.get("chosen_start", "")), "end": str(st.get("chosen_end", ""))}
	return {"start": window.get("start", ""), "end": window.get("end", "")}

static func bloom_windows(project: Dictionary, pack: Dictionary, year: int) -> Array:
	var out: Array = []
	var region := load_region()
	for inst in project.get("plant_instances", []):
		var pid : String = str(inst.get("plant_id", ""))
		var plant := GrowSchema.find_plant_def(pack, pid)
		if plant.is_empty():
			continue
		var bloom_obj = plant.get("bloom", {}) if plant.has("bloom") else {}
		if bloom_obj == null:
			bloom_obj = {}
		var start_md : String = ""
		var end_md : String = ""
		var source_ids : Array = []
		var note : String = ""
		var unknown : bool = false
		var bloom_present = bloom_obj is Dictionary
		if bloom_present:
			start_md = str(bloom_obj.get("start_md", ""))
			end_md = str(bloom_obj.get("end_md", ""))
			source_ids = bloom_obj.get("source_ids", [])
			note = str(bloom_obj.get("note", ""))
			unknown = bool(bloom_obj.get("unknown", false))
		var window : Dictionary = {}
		if start_md != "" and end_md != "":
			var model_year := year
			var i_year := int(inst.get("planted_year", year))
			if i_year > 0 and i_year < year:
				model_year = i_year
			window = _order(start_md, end_md, model_year)
		if start_md != "" and end_md != "" and window.get("start", "") == "" and window.get("end", "") == "":
			continue
		var label := str(plant.get("common_name", pid)) + " bloom"
		var prov: Dictionary = {
			"kind": "model",
			"authority": "G.R.O.W. rules + UMN prairie table",
			"url": "",
			"coverage": "Regional model for " + str(pid),
			"assumptions": ["Bloom is modeled from the pack bloom rule, not a site observation."]
		}
		out.append({
			"id": "bloom:" + str(inst.get("id", "")) + ":" + str(year),
			"plant_instance_id": str(inst.get("id", "")),
			"plant_id": pid,
			"bed_id": str(inst.get("bed_id", "")),
			"start": window.get("start", ""),
			"end": window.get("end", ""),
			"label": label,
			"provenance": prov,
			"source_ids": source_ids,
			"limitations": note if note != "" else "Regional estimate; actual bloom varies by site and year."
		})
	return out

static func find_bloom_gaps(project: Dictionary, pack: Dictionary, year: int) -> Array:
	var gap_start_md := "08-25"
	var gap_end_md := "09-20"
	var gap_start := _date(gap_start_md, year)
	var gap_end := _date(gap_end_md, year)
	var gaps: Array = []
	var beds: Array = project.get("beds", [])
	for bed in beds:
		if str(bed.get("kind", "")) != "border":
			continue
		var bed_id := str(bed.get("id", ""))
		var instances := _instances_in_bed(project, bed_id)
		if instances.size() < 4:
			continue
		if _bed_bloom_coverage(project, pack, bed_id, gap_start, gap_end, year) >= 0.15:
			continue
		var target_date := _monday_in_window(gap_start, gap_end)
		var gap_id := "watch:bloom_gap:" + bed_id + ":" + str(year) + ":" + gap_start_md
		var limitations := "Coverage is a model estimate using pack spread data and a 0.25 m² fallback where spread is unknown."
		gaps.append({
			"id": gap_id,
			"bed_id": bed_id,
			"bed_name": str(bed.get("name", bed_id)),
			"target_date": target_date,
			"target_screen": "studio",
			"title": "Pollinator border · Front has a bloom gap",
			"detail": "The " + str(bed.get("name", bed_id)) + " has few blooms from " + gap_start + " to " + gap_end + " this year. Add a late-season native perennial to fill the gap.",
			"evidence_kind": "model",
			"evidence_label": "Bloom model",
			"gap_start": gap_start,
			"gap_end": gap_end,
			"coverage_pct": round(_bed_bloom_coverage(project, pack, bed_id, gap_start, gap_end, year) * 100.0),
			"limitations": limitations,
			"candidates": _bloom_candidate_ids(project, pack, bed_id, gap_start, gap_end, year),
		})
	return gaps

static func _instances_in_bed(project: Dictionary, bed_id: String) -> Array:
	var out: Array = []
	for inst in project.get("plant_instances", []):
		if str(inst.get("bed_id", "")) == bed_id:
			out.append(inst)
	return out

static func _bed_bloom_coverage(project: Dictionary, pack: Dictionary, bed_id: String, gap_start: String, gap_end: String, year: int) -> float:
	var instances := _instances_in_bed(project, bed_id)
	if instances.is_empty():
		return 0.0
	var weighted := 0.0
	var total := 0.0
	var region := load_region()
	for inst in instances:
		var pid : String = str(inst.get("plant_id", ""))
		var plant := GrowSchema.find_plant_def(pack, pid)
		if plant.is_empty():
			continue
		var area := _instance_spread_area(project, pack, inst)
		total += area
		var bloom_start : String = ""
		var bloom_end : String = ""
		var bl_rule := _rule(plant, "bloom")
		if not bl_rule.is_empty():
			var i_year := int(inst.get("planted_year", year))
			var window : Dictionary = _rule_window(bl_rule, project, pack, region, year)
			bloom_start = window.get("start", "")
			bloom_end = window.get("end", "")
			if bloom_start != "" and bloom_end != "":
				var overlap := _overlap_days(gap_start, gap_end, bloom_start, bloom_end)
				var gap_days := GrowDates.date_to_ordinal(gap_end) - GrowDates.date_to_ordinal(gap_start) + 1
				if overlap > 0:
					weighted += (float(overlap) / float(maxi(gap_days, 1))) * area
	return weighted / maxf(total, 0.0001)

static func _monday_in_window(gap_start: String, gap_end: String) -> String:
	var d := GrowDates.add_days(gap_start, -2)
	while GrowDates.weekday_index(d) != 1:
		d = GrowDates.add_days(d, 1)
	if GrowDates.date_to_ordinal(d) > GrowDates.date_to_ordinal(gap_end):
		d = gap_start
	return d

static func _bloom_candidate_ids(project: Dictionary, pack: Dictionary, bed_id: String, gap_start: String, gap_end: String, year: int) -> Array:
	var candidates := _candidate_plants(project, pack, gap_start, gap_end, year)
	var ids := []
	for c in candidates:
		ids.append(str(c.get("id", "")))
	return ids

static func _candidate_plants(project: Dictionary, pack: Dictionary, gap_start: String, gap_end: String, year: int) -> Array:
	var out: Array = []
	var gap_days := GrowDates.date_to_ordinal(gap_end) - GrowDates.date_to_ordinal(gap_start) + 1
	var threshold_days := int(floor(float(gap_days) * 0.5))
	var earliest_allowed_start := GrowDates.add_days(gap_start, -14)
	var region := load_region()
	for plant in pack.get("plants", []):
		var pid : String = str(plant.get("id", ""))
		var bl_rule := _rule(plant, "bloom")
		if bl_rule.is_empty():
			continue
		var suitability: Dictionary = plant.get("suitability", {})
		if str(suitability.get("level", "")) != "recommended" and str(suitability.get("level", "")) != "suitable":
			continue
		# Zone-tagged catalog: if a plant declares hardiness_zones, only offer it in matching zones.
		var plant_zones: Array = plant.get("hardiness_zones", []) if plant.get("hardiness_zones") is Array else []
		if not plant_zones.is_empty():
			var region_zone := str(region.get("hardiness_zone", ""))
			if not plant_zones.has(region_zone):
				continue
		var window : Dictionary = _order(str(bl_rule.get("start_md", "01-01")), str(bl_rule.get("end_md", "12-31")), year)
		var bloom_start : String = window.get("start", "")
		var bloom_end : String = window.get("end", "")
		if bloom_start == "" or bloom_end == "":
			continue
		if GrowDates.date_to_ordinal(bloom_start) < GrowDates.date_to_ordinal(earliest_allowed_start):
			continue
		var overlap := _overlap_days(gap_start, gap_end, bloom_start, bloom_end)
		if overlap < threshold_days:
			continue
		var mature: Dictionary = plant.get("mature_size", {})
		var unknown := bool(plant.get("unknown", false))
		out.append({
			"id": pid,
			"name": str(plant.get("common_name", pid)),
			"botanical": str(plant.get("species", "")) + ((" " + str(plant.get("cultivar", ""))) if plant.get("cultivar") != null and str(plant.get("cultivar", "")) != "" else ""),
			"native_status": str(plant.get("native_status", "")),
			"suitability": suitability,
			"overlap_days": overlap,
			"mature": {"height_in": mature.get("height_in", {}), "spread_in": mature.get("spread_in", {}), "unknown": unknown},
			"spacing": plant.get("spacing_in", {}),
			"bloom_range": {"start_md": bl_rule.get("start_md", ""), "end_md": bl_rule.get("end_md", "")},
			"source_links": _source_links(plant),
		})
	out.sort_custom(_candidate_sort)
	return out

static func _candidate_sort(a: Dictionary, b: Dictionary) -> bool:
	if a.get("overlap_days", 0) != b.get("overlap_days", 0):
		return a.get("overlap_days", 0) > b.get("overlap_days", 0)
	var a_start := GrowDates.date_to_ordinal(_date(str(a.get("bloom_range", {}).get("start_md", "01-01")), 2025))
	var b_start := GrowDates.date_to_ordinal(_date(str(b.get("bloom_range", {}).get("start_md", "01-01")), 2025))
	return a_start > b_start

static func _source_links(plant: Dictionary) -> Array:
	var out: Array = []
	var src_ids: Array = plant.get("source_ids", [])
	for sid in src_ids:
		var s := GrowSchema.pack_source(load_pack(), str(sid))
		if not s.is_empty():
			out.append({"id": str(s.get("id", "")), "title": str(s.get("title", "")), "url": str(s.get("url", ""))})
	return out

static func bloom_candidates_for_gap(project: Dictionary, pack: Dictionary, bed_id: String, gap_start: String, gap_end: String, year: int) -> Array:
	var candidates := _candidate_plants(project, pack, gap_start, gap_end, year)
	var out: Array = []
	for c in candidates:
		out.append(c)
	return out

static func bloom_coverage(project: Dictionary, pack: Dictionary, bed_id: String, start_date: String, end_date: String, extra_instances: Array = []) -> Dictionary:
	var instances := _instances_in_bed(project, bed_id)
	for extra in extra_instances:
		if extra.has("plant_id") and (extra.has("x") or extra.has("z") or extra.has("bed_id")):
			instances.append(extra)
	if instances.is_empty():
		return {"coverage_pct": 0.0, "blooming_count": 0, "total_instances": 0, "blooming": [], "limitations": "No instances in bed."}
	var weighted := 0.0
	var total := 0.0
	var blooming := []
	var blooming_count := 0
	var region := load_region()
	for inst in instances:
		var pid : String = str(inst.get("plant_id", ""))
		var plant := GrowSchema.find_plant_def(pack, pid)
		if plant.is_empty():
			continue
		var area := _instance_spread_area(project, pack, inst)
		total += area
		var bloom_start : String = ""
		var bloom_end : String = ""
		var bl_rule := _rule(plant, "bloom")
		if not bl_rule.is_empty():
			var model_year := int(str(start_date).substr(0, 4)) if str(start_date).length() >= 4 else 2025
			var window : Dictionary = _rule_window(bl_rule, project, pack, region, model_year)
			bloom_start = window.get("start", "")
			bloom_end = window.get("end", "")
		if bloom_start != "" and bloom_end != "":
			var overlap := _overlap_days(start_date, end_date, bloom_start, bloom_end)
			if overlap > 0:
				var gap_days := GrowDates.date_to_ordinal(end_date) - GrowDates.date_to_ordinal(start_date) + 1
				weighted += (float(overlap) / float(maxi(gap_days, 1))) * area
				blooming.append({"id": str(inst.get("id", "")), "plant_id": pid, "plant_name": str(plant.get("common_name", pid)), "overlap_days": overlap, "area_sq_m": area})
				blooming_count += 1
	var coverage_pct : float = round((weighted / maxf(total, 0.0001)) * 100.0)
	var limitations : String = ""
	if total < 0.25:
		limitations = "Coverage is a model estimate; small beds produce unstable coverage."
	else:
		limitations = "Coverage is a model estimate using pack spread data and a 0.25 m² fallback where spread is unknown."
	return {"coverage_pct": coverage_pct, "blooming_count": blooming_count, "total_instances": instances.size(), "blooming": blooming, "limitations": limitations}

static func _instance_spread_area(project: Dictionary, pack: Dictionary, inst: Dictionary) -> float:
	var pid : String = str(inst.get("plant_id", ""))
	var plant := GrowSchema.find_plant_def(pack, pid)
	if plant.is_empty():
		return 0.25
	return _spread_area_sq_m(plant.get("mature_size", {}))

static func almanac_items(project: Dictionary, pack: Dictionary, bed_id: String = "", plant_id: String = "", category: String = "", kind: String = "", task_type: String = "") -> Array:
	var items: Array = []
	var schedule: Array = build_schedule(project, pack, int(project.get("planning_year", 2027)))
	for task in schedule:
		if bed_id != "" and str(task.get("bed_id", "")) != bed_id:
			continue
		if plant_id != "" and str(task.get("plant_id", "")) != plant_id:
			continue
		if category != "" and not _task_category_match(task, pack, category):
			continue
		if kind != "" and str(task.get("kind", "")) != kind:
			continue
		if task_type != "" and not _task_type_match(task, task_type):
			continue
		var entry : Dictionary = {
			"id": str(task.get("id", "")),
			"plant_instance_id": str(task.get("plant_instance_id", "")),
			"plant_id": str(task.get("plant_id", "")),
			"bed_id": str(task.get("bed_id", "")),
			"kind": str(task.get("kind", "")),
			"type": "planting" if str(task.get("kind", "")) in ["start_indoors", "harden_off", "transplant", "direct_sow", "succession_sow", "plant_out"] else "care",
			"title": str(task.get("title", "")),
			"what": str(task.get("what", "")),
			"suggested_start": str(task.get("suggested_start", "")),
			"suggested_end": str(task.get("suggested_end", "")),
			"chosen_start": str(task.get("chosen_start", "")),
			"chosen_end": str(task.get("chosen_end", "")),
			"timing_basis": str(task.get("timing_basis", "")),
			"rule_id": str(task.get("rule_id", "")),
			"evidence_label": str(task.get("evidence_label", "")),
			"provenance": task.get("provenance", []),
			"limitations": str(task.get("limitations", "")),
		}
		if str(task.get("kind", "")) == "harvest":
			entry["type"] = "harvest"
		items.append(entry)
	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_start := int(GrowDates.date_to_ordinal(str(a.get("chosen_start", str(a.get("suggested_start", "2027-01-01"))))))
		var b_start := int(GrowDates.date_to_ordinal(str(b.get("chosen_start", str(b.get("suggested_start", "2027-01-01"))))))
		return a_start < b_start
	)
	return items

static func _task_category_match(task: Dictionary, pack: Dictionary, category: String) -> bool:
	var pid : String = str(task.get("plant_id", ""))
	var plant := GrowSchema.find_plant_def(pack, pid)
	if plant.is_empty():
		return false
	var cat := str(plant.get("category", ""))
	match category:
		"edible":
			return cat == "vegetable" or cat == "herb"
		"flower":
			return cat == "flower"
		"grass":
			return cat == "grass"
		_:
			return true

static func _task_type_match(task: Dictionary, task_type: String) -> bool:
	match task_type:
		"planting":
			return str(task.get("kind", "")) in ["start_indoors", "harden_off", "transplant", "direct_sow", "succession_sow", "plant_out"]
		"harvest":
			return str(task.get("kind", "")) == "harvest"
		"care":
			return true
		_:
			return str(task.get("kind", "")) == task_type

static func moon_phase(iso: String) -> Dictionary:
	var utc_epoch := GrowDates.parse_iso_to_utc(iso)
	var jd := float(utc_epoch) / 86400.0 + 2440587.5
	var t := (jd - 2451545.0) / 36525.0
	var new_moon_jd := 2451545.0 + 0.5
	var days_since_new := jd - new_moon_jd
	var phase_days := days_since_new / 29.530588853
	var phase_index := int(floor(phase_days)) % 8
	var phase_name := _phase_name(phase_index)
	var illum := (1.0 - cos(phase_days * 2.0 * 3.1415926535)) / 2.0
	return {"date": iso, "phase": phase_name, "illum_rounded": round(illum * 100.0), "is_approx": true, "note": "Calculated astronomical approximation."}

static func _phase_name(phase: int) -> String:
	match phase:
		0:
			return "New moon"
		1:
			return "Waxing crescent"
		2:
			return "First quarter"
		3:
			return "Waxing gibbous"
		4:
			return "Full moon"
		5:
			return "Waning gibbous"
		6:
			return "Last quarter"
		7:
			return "Waning crescent"
		_:
			return "New moon"

static func tradition_note(date: String = "") -> Dictionary:
	return {
		"label": "Season note",
		"text": "Traditional garden dates are cultural reminders about the season. They do not change planting windows, task status or weather alerts.",
		"is_tradition": true,
		"disclaimer": "This note is a cultural tradition, not a growing instruction. Use the growing-guide windows for planting decisions.",
		"date": date
	}

static func build_today(project: Dictionary, pack: Dictionary, weather_snapshot: Dictionary, today: String, options: Dictionary = {}) -> Dictionary:
	var do_today := _today_cards(project, pack, today)
	var watch_this_week := _watch_cards(weather_snapshot, today)
	var plan_ahead := _plan_ahead_cards(project, pack, today)
	return {
		"for_date": today,
		"generated_at": today + "T00:00:00-06:00",
		"columns": {
			"do_today": do_today,
			"watch_this_week": watch_this_week,
			"plan_ahead": plan_ahead
		},
		"columns_meta": {
			"do_today_count": do_today.size(),
			"watch_this_week_count": watch_this_week.size(),
			"plan_ahead_count": plan_ahead.size()
		}
	}

static func _today_cards(project: Dictionary, pack: Dictionary, today: String) -> Array:
	var cards: Array = []
	var soil_card := _soil_check_card(project, pack, today)
	if not soil_card.is_empty():
		cards.append(soil_card)
	var task_cards := _task_cards_today(project, pack, today)
	for c in task_cards:
		cards.append(c)
	return cards

static func _soil_check_card(project: Dictionary, pack: Dictionary, today: String) -> Dictionary:
	var beds: Array = project.get("beds", [])
	for bed in beds:
		var bed_id := str(bed.get("id", ""))
		var instances := _instances_in_bed(project, bed_id)
		if instances.size() < 1:
			continue
		var has_soil_obs := _bed_has_soil_obs_this_season(project, bed_id, today)
		if has_soil_obs:
			continue
		var next_soil_task : Dictionary = _next_soil_dependent_task(project, pack, bed_id, today)
		if next_soil_task.is_empty():
			continue
		var w := _chosen_window(next_soil_task)
		if w.get("start", "") == "" or w.get("end", "") == "":
			continue
		if GrowDates.date_to_ordinal(w.get("start", "")) > GrowDates.date_to_ordinal(today) + 10:
			continue
		return {
			"id": "card:soil:" + bed_id + ":" + today,
			"title": "Check the soil before sowing in " + str(bed.get("name", bed_id)),
			"detail": "No current-season soil reading is on record for " + str(bed.get("name", bed_id)) + " yet. Before planting, take a soil temperature reading at 4 in depth. A reading is only useful if recorded here today.",
			"evidence_kind": "observation",
			"evidence_label": "Soil check needed",
			"evidence_detail": "No matching soil observation found in project.observations for this bed in this season.",
			"issued_at": today + "T00:00:00-06:00",
			"age_label": "just now",
			"primary_action": "open",
			"target": {"screen": "today", "object_id": bed_id, "date": today, "mode": "day"},
			"actions": ["edit"]
		}
	return {}

static func _bed_has_soil_obs_this_season(project: Dictionary, bed_id: String, today: String) -> bool:
	var year := int(today.substr(0, 4))
	for obs in project.get("observations", []):
		if str(obs.get("kind", "")) != "soil":
			continue
		var obs_bed_id := str(obs.get("garden_object_id", ""))
		if obs_bed_id == bed_id:
			var obs_iso := str(obs.get("observed_at", ""))
			if obs_iso.length() >= 4:
				var obs_year := int(obs_iso.substr(0, 4))
				if obs_year >= year:
					return true
			continue
		var inst_id : String = str(obs.get("plant_instance_id", ""))
		if inst_id != "":
			var inst := GrowSchema.find_instance(project, inst_id)
			if not inst.is_empty() and str(inst.get("bed_id", "")) == bed_id:
				var obs_iso := str(obs.get("observed_at", ""))
				if obs_iso.length() >= 4:
					var obs_year := int(obs_iso.substr(0, 4))
					if obs_year >= year:
						return true
	return false

static func _next_soil_dependent_task(project: Dictionary, pack: Dictionary, bed_id: String, today: String) -> Dictionary:
	var schedule: Array = build_schedule(project, pack, int(project.get("planning_year", 2027)))
	var best : Dictionary = {}
	var best_start := 999999
	for task in schedule:
		if str(task.get("bed_id", "")) != bed_id:
			continue
		if str(task.get("kind", "")) not in ["direct_sow", "transplant", "plant_out", "succession_sow"]:
			continue
		var w := _chosen_window(task)
		if w.get("start", "") == "" or w.get("end", "") == "":
			continue
		var offset := GrowDates.date_to_ordinal(w.get("start", "")) - GrowDates.date_to_ordinal(today)
		if offset < 0:
			continue
		if offset < best_start:
			best_start = offset
			best = task
	if best.is_empty():
		return {}
	return best

static func _task_cards_today(project: Dictionary, pack: Dictionary, today: String) -> Array:
	var schedule: Array = build_schedule(project, pack, int(project.get("planning_year", 2027)))
	var cards: Array = []
	var seen: Dictionary = {}
	for task in schedule:
		if not _window_includes(task, today):
			continue
		if seen.has(str(task.get("id", ""))):
			continue
		seen[str(task.get("id", ""))] = true
		var w := _chosen_window(task)
		cards.append({
			"id": "card:task:" + str(task.get("id", "")),
			"title": str(task.get("title", "")),
			"detail": "Suggested window: " + w.get("start", "") + " to " + w.get("end", "") + ". " + str(task.get("what", "")),
			"evidence_kind": str(task.get("evidence_kind", "growing_guide")),
			"evidence_label": str(task.get("evidence_label", "Growing guide")),
			"evidence_detail": "Rule id " + str(task.get("rule_id", "")) + " · " + str(task.get("timing_basis", "")),
			"issued_at": today + "T00:00:00-06:00",
			"age_label": "today",
			"primary_action": "open",
			"target": {"screen": "almanac", "object_id": str(task.get("plant_instance_id", "")), "date": today, "mode": "day"},
			"actions": ["complete", "skip", "edit"],
			"editable": true,
			"status": str(task.get("status", "open"))
		})
	if cards.size() > 3:
		return cards.slice(0, 3)
	return cards

static func _watch_cards(weather_snapshot: Dictionary, today: String) -> Array:
	var cards: Array = []
	var has_live := false
	if not weather_snapshot.is_empty() and weather_snapshot.has("status"):
		if str(weather_snapshot.get("status", "")) == "live":
			has_live = true
			var cold := GrowWeather.cold_watch(weather_snapshot, today)
			if not cold.is_empty():
				cards.append(cold)
			var heat := _weather_heat_watch(weather_snapshot, today)
			if not heat.is_empty():
				cards.append(heat)
	if cards.is_empty():
		cards.append({
			"id": "card:watch:status:" + today,
			"title": "Weather is not live",
			"detail": "No live weather forecast is loaded for this session. Watch cards are fixed and only snooze or skip here.",
			"evidence_kind": "sample",
			"evidence_label": "Offline sample",
			"evidence_detail": "Weather snapshot status is not live; no forecast-derived watch is available.",
			"issued_at": today + "T00:00:00-06:00",
			"age_label": "today",
			"primary_action": "open",
			"target": {"screen": "today", "object_id": "", "date": today, "mode": "day"},
			"actions": ["snooze", "skip"],
			"fixed": true
		})
	# Irrigation suggestion: if live weather shows no rain, suggest checking soil moisture.
	if has_live and weather_snapshot is Dictionary:
		var periods: Array = weather_snapshot.get("periods", [])
		var rain := false
		for p in periods:
			if p is Dictionary and float(p.get("precip_prob_pct", 0)) >= 40.0:
				rain = true
				break
		if not rain and cards.size() < 3:
			cards.append({
				"id": "card:watch:irrigation:" + today,
				"title": "Check soil moisture before watering",
				"detail": "No rain in the forecast. Check soil at 4 in depth; water only if dry. Air temperature is not soil temperature.",
				"evidence_kind": "forecast",
				"evidence_label": "Forecast",
				"evidence_detail": "Derived from live NWS forecast; no invented values.",
				"issued_at": today + "T00:00:00-06:00",
				"age_label": "today",
				"primary_action": "open",
				"target": {"screen": "today", "object_id": "", "date": today, "mode": "day"},
				"actions": ["snooze", "skip"],
				"fixed": true
			})
	if cards.size() > 3:
		return cards.slice(0, 3)
	return cards

static func _plan_ahead_cards(project: Dictionary, pack: Dictionary, today: String) -> Array:
	var cards: Array = []
	var schedule: Array = build_schedule(project, pack, int(project.get("planning_year", 2027)))
	var window: int = 21
	var future_start : String = GrowDates.add_days(today, 1)
	var future_end : String = GrowDates.add_days(today, window)
	var seen: Dictionary = {}
	for task in schedule:
		var w := _chosen_window(task)
		if w.get("start", "") == "" or w.get("end", "") == "":
			continue
		var s := GrowDates.date_to_ordinal(w.get("start", ""))
		var e := GrowDates.date_to_ordinal(w.get("end", ""))
		if e < GrowDates.date_to_ordinal(future_start) or s > GrowDates.date_to_ordinal(future_end):
			continue
		if cards.size() >= 3:
			break
		if seen.has(str(task.get("id", ""))):
			continue
		seen[str(task.get("id", ""))] = true
		cards.append({
			"id": "card:upcoming:" + str(task.get("id", "")),
			"title": str(task.get("title", "")),
			"detail": "Planned for " + w.get("start", "") + " to " + w.get("end", "") + ". " + str(task.get("what", "")),
			"evidence_kind": str(task.get("evidence_kind", "growing_guide")),
			"evidence_label": str(task.get("evidence_label", "Growing guide")),
			"evidence_detail": "Rule id " + str(task.get("rule_id", "")) + " · " + str(task.get("timing_basis", "")),
			"issued_at": today + "T00:00:00-06:00",
			"age_label": "today",
			"primary_action": "open",
			"target": {"screen": "almanac", "object_id": str(task.get("plant_instance_id", "")), "date": w.get("start", ""), "mode": "day"},
			"actions": ["edit"]
		})
	var gaps: Array = find_bloom_gaps(project, pack, 2027)
	for gap in gaps:
		if gap.get("target_date", "") == "":
			continue
		cards.append({
			"id": "card:gap:" + str(gap.get("id", "")),
			"title": "Pollinator border · Front has a bloom gap",
			"detail": "The front pollinator border blooms thin from " + str(gap.get("gap_start", "")) + " to " + str(gap.get("gap_end", "")) + ". Add a late-season native perennial at the east end. Blooms modeled from pack rules, not site observations.",
			"evidence_kind": "model",
			"evidence_label": "Bloom model",
			"evidence_detail": "Gap coverage model is " + str(gap.get("coverage_pct", 0)) + "%. Candidates: " + str(gap.get("candidates", [])).replace("[", "").replace("]", ""),
			"issued_at": today + "T00:00:00-06:00",
			"age_label": "today",
			"primary_action": "open",
			"target": {"screen": "studio", "object_id": str(gap.get("bed_id", "")), "date": gap.get("target_date", ""), "mode": "week"},
			"actions": ["open"],
			"fixed": false
		})
	# Spacing conflict: bed with more than 4 instances (overcrowding heuristic).
	for bed in project.get("beds", []):
		if not (bed is Dictionary):
			continue
		var bid := str(bed.get("id", ""))
		var cnt := 0
		for inst in project.get("plant_instances", []):
			if inst is Dictionary and str(inst.get("bed_id", "")) == bid:
				cnt += 1
		if cnt >= 5:
			cards.append({
				"id": "card:spacing:" + bid,
				"title": "Spacing: " + str(bed.get("name", bid)) + " is crowded",
				"detail": "This bed holds " + str(cnt) + " instances. Check spacing before planting to avoid competition.",
				"evidence_kind": "model",
				"evidence_label": "Model estimate",
				"issued_at": today + "T00:00:00-06:00",
				"age_label": "today",
				"primary_action": "open",
				"target": {"screen": "studio", "object_id": bid, "date": today, "mode": "week"},
				"actions": ["open"]
			})
			break
	# Rotation warning: same plant/family repeated in a bed within 3 years.
	var bed_repeats: Dictionary = {}
	for h in project.get("season_history", []):
		if not (h is Dictionary):
			continue
		var bid := str(h.get("bed_id", ""))
		var pid := str(h.get("plant_id", h.get("botanical_family", "")))
		if bid == "" or pid == "":
			continue
		var key := bid + "::" + pid
		bed_repeats[key] = int(bed_repeats.get(key, 0)) + 1
	for key in bed_repeats.keys():
		if int(bed_repeats[key]) >= 2:
			var parts := str(key).split("::")
			var bed_id := parts[0] if parts.size() > 0 else ""
			cards.append({
				"id": "card:rotation:" + str(key),
				"title": "Rotation: repeat planting in " + bed_id,
				"detail": "The same cultivar/family was recorded in this bed in multiple seasons. Consider rotating to reduce disease carryover.",
				"evidence_kind": "model",
				"evidence_label": "Model estimate",
				"issued_at": today + "T00:00:00-06:00",
				"age_label": "today",
				"primary_action": "open",
				"target": {"screen": "studio", "object_id": bed_id, "date": today, "mode": "week"},
				"actions": ["open"]
			})
			break
	if cards.size() > 4:
		return cards.slice(0, 4)
	return cards

static func weekly_worklist(project: Dictionary, pack: Dictionary, weather_snapshot: Dictionary, week_start: String) -> Dictionary:
	var today := GrowDates.today_iso()
	var week_end := GrowDates.add_days(week_start, 6)
	var region := load_region()
	var items: Array = []
	var schedule: Array = build_schedule(project, pack, int(project.get("planning_year", 2027)))
	for task in schedule:
		var id : String = str(task.get("id", ""))
		if not id.begins_with("task:"):
			continue
		var w := _chosen_window(task)
		if w.get("start", "") == "" or w.get("end", "") == "":
			continue
		var s := GrowDates.date_to_ordinal(w.get("start", ""))
		var e := GrowDates.date_to_ordinal(w.get("end", ""))
		if s <= GrowDates.date_to_ordinal(week_end) and e >= GrowDates.date_to_ordinal(week_start):
			items.append({
				"id": "item:task:" + id,
				"kind": "task",
				"title": str(task.get("title", "")),
				"detail": "Week of " + week_start + " – " + week_end + ". " + str(task.get("what", "")),
				"status": str(task.get("status", "open")),
				"actions": ["complete", "skip", "edit"],
				"primary_action": "open"
			})
	var gaps: Array = find_bloom_gaps(project, pack, 2027)
	for gap in gaps:
		var g_target := GrowDates.date_to_ordinal(str(gap.get("target_date", "")))
		if g_target >= GrowDates.date_to_ordinal(week_start):
			items.append({
				"id": "item:gap:" + str(gap.get("id", "")),
				"kind": "watch",
				"title": str(gap.get("title", "")),
				"detail": "Gap from " + str(gap.get("gap_start", "")) + " to " + str(gap.get("gap_end", "")) + ". Target " + str(gap.get("target_date", "")) + " at the studio.",
				"status": "open",
				"fixed": true,
				"actions": ["open"],
				"primary_action": "open"
			})
	var notes := "Generated from the active regional pack and the sample backyard. No live forecast is used unless weather is live. Timing is regional and model-based."
	var forecast_label := ""
	var forecast_issue_time := ""
	if not weather_snapshot.is_empty() and str(weather_snapshot.get("status", "")) == "live":
		forecast_label = str(weather_snapshot.get("label", ""))
		forecast_issue_time = str(weather_snapshot.get("issue_time", ""))
	return {
		"region_label": str(region.get("label", "Dallas, Georgia, US (Paulding County)")),
		"units": str(region.get("units_default", "imperial")),
		"generated_at": today + "T00:00:00-06:00",
		"week_start": week_start,
		"week_end": week_end,
		"forecast_label": forecast_label,
		"forecast_issue_time": forecast_issue_time,
		"items": items,
		"notes": notes
	}

static func find_observations(project: Dictionary, pack: Dictionary, plant_instance_id: String = "", kind: String = "", year: int = 0) -> Array:
	var out: Array = []
	for obs in project.get("observations", []):
		if plant_instance_id != "" and str(obs.get("plant_instance_id", "")) != plant_instance_id:
			continue
		if kind != "" and str(obs.get("kind", "")) != kind:
			continue
		if year != 0:
			var iso := str(obs.get("observed_at", ""))
			if iso.length() >= 4 and int(iso.substr(0, 4)) != year:
				continue
		out.append(obs)
	return out

static func compare_plan_vs_observed(project: Dictionary, pack: Dictionary, year: int) -> Dictionary:
	var instances := _instances_in_bed(project, "bed_front_border")
	if instances.is_empty():
		return {"ready": false, "findings": ["No instances in front border to compare."], "limitations": "No border samples."}
	var schedule: Array = build_schedule(project, pack, year)
	var observed_map := {}
	for obs in project.get("observations", []):
		if str(obs.get("kind", "")) != "first_bloom":
			continue
		var inst_id : String = str(obs.get("plant_instance_id", ""))
		var o_year := 0
		var iso := str(obs.get("observed_at", ""))
		if iso.length() >= 4:
			o_year = int(iso.substr(0, 4))
		var key : String = inst_id + "|" + str(o_year)
		if observed_map.has(key):
			continue
		observed_map[key] = obs
	var findings := []
	var total_offset := 0
	var count := 0
	for inst in instances:
		var inst_id : String = str(inst.get("id", ""))
		var pid : String = str(inst.get("plant_id", ""))
		var plant := GrowSchema.find_plant_def(pack, pid)
		if plant.is_empty():
			continue
		var bl_rule := _rule(plant, "bloom")
		if bl_rule.is_empty():
			continue
		var bl_start_md := str(bl_rule.get("start_md", ""))
		if bl_start_md == "":
			continue
		var inst_planted := int(inst.get("planted_year", year))
		var model_year := inst_planted if inst_planted >= year else year
		var bl_start := _date(bl_start_md, model_year)
		for o_year in [inst_planted, year]:
			var key : String = inst_id + "|" + str(o_year)
			if not observed_map.has(key):
				continue
			var obs: Dictionary = observed_map[key]
			var obs_iso := str(obs.get("observed_at", ""))
			if obs_iso.length() < 10:
				continue
			var obs_date := obs_iso.substr(0, 10)
			var offset := GrowDates.date_to_ordinal(obs_date) - GrowDates.date_to_ordinal(bl_start)
			count += 1
			total_offset += offset
			findings.append({
				"plant_instance_id": inst_id,
				"plant_id": pid,
				"plant_name": str(plant.get("common_name", pid)),
				"year": o_year,
				"observed_first_bloom": obs_date,
				"planned_bloom_start": bl_start,
				"offset_days": offset,
				"note": "Observed bloom date is " + str(offset) + " day" + (("s") if absi(offset) != 1 else "") + " relative to the planned bloom window start."
			})
	if count < 2:
		return {"ready": false, "findings": findings, "limitations": "Fewer than two comparable years; comparison is not ready."}
	var avg := float(total_offset) / float(count)
	var later_count := 0
	for f in findings:
		if f.get("offset_days", 0) > 0:
			later_count += 1
	var border_name := "Front"
	var finding_text : String = "Pollinator border · " + border_name + " bloomed later than planned in " + str(later_count) + " of " + str(count) + " recorded years"
	findings.append({
		"note": finding_text,
		"detail": "No cause is inferred; bloom timing varies by site, weather, and care. Models bloom from pack rules; plantings are assumed to start in the instance planted_year. Per-plant average offset is " + str(avg) + " days."
	})
	return {"ready": true, "findings": findings, "limitations": "Bloom ranges are regional estimates, not site-specific; sample is small."}

static func fall_planting_tasks(project: Dictionary, pack: Dictionary, year: int) -> Array:
	var out: Array = []
	var region: Dictionary = project.get("region", load_region())
	if not (region is Dictionary) or region.is_empty():
		region = load_region()
	if not is_warm_zone(region):
		return out
	var baseline: Dictionary = baseline_freeze_dates(project, region, year)
	var fall_freeze: String = str(baseline.get("fall", ""))
	if fall_freeze == "":
		return out
	for inst in project.get("plant_instances", []):
		var pid: String = str(inst.get("plant_id", ""))
		var plant := GrowSchema.find_plant_def(pack, pid)
		if plant.is_empty():
			continue
		for kind in ["direct_sow", "transplant"]:
			var rule := _rule(plant, kind)
			if rule.is_empty():
				continue
			if str(rule.get("anchor", "")) != "last_spring_freeze":
				continue
			var start_off := maxf(0.0, _num(rule.get("start_offset_days", 0)))
			var end_off := maxf(0.0, _num(rule.get("end_offset_days", 0)))
			var f_start := GrowDates.add_days(fall_freeze, -end_off)
			var f_end := GrowDates.add_days(fall_freeze, -start_off)
			if f_start == "" or f_end == "":
				continue
			if GrowDates.date_to_ordinal(f_end) < GrowDates.date_to_ordinal(f_start):
				continue
			var inst_id: String = str(inst.get("id", ""))
			var id: String = "task:" + inst_id + ":" + kind + ":" + str(year) + ":" + str(rule.get("id", "")) + ":fall"
			var task := {
				"id": id,
				"kind": kind,
				"plant_instance_id": inst_id,
				"plant_id": pid,
				"bed_id": str(inst.get("bed_id", "")),
				"title": _task_title(kind, plant, inst, project) + " (fall)",
				"what": _task_what(kind, plant, rule),
				"where": _task_where(inst, project),
				"why": str(rule.get("why", "")) if rule.get("why") != null else "",
				"suggested_start": f_start,
				"suggested_end": f_end,
				"chosen_start": f_start,
				"chosen_end": f_end,
				"actual_date": null,
				"status": "open",
				"window_kind": "suggested",
				"user_edited": false,
				"timing_basis": str(rule.get("timing_basis", "")),
				"rule_id": str(rule.get("id", "")),
				"evidence_kind": "growing_guide",
				"evidence_label": "Growing guide",
				"provenance": [],
				"confidence": "medium",
				"limitations": "Fall planting window derived for warm zone " + str(region.get("hardiness_zone", "")) + ".",
				"editable": true,
				"is_watch": false,
				"anchor": "first_fall_freeze",
				"season": "fall",
			}
			out.append(task)
	return out


# ---------------------------------------------------------------------------
# GDD harvest shifting (Wave 2)
# ---------------------------------------------------------------------------

static func gdd_harvest_shift(project: Dictionary, pack: Dictionary, inst: Dictionary, year: int) -> Dictionary:
	## Returns {shifted_days, adjusted_harvest_date} using GDD accumulation.
	var pid: String = str(inst.get("plant_id", ""))
	var plant := GrowSchema.find_plant_def(pack, pid)
	if plant.is_empty():
		for cp in project.get("custom_plants", []):
			if str(cp.get("id", "")) == pid:
				plant = cp
				break
	var gdd_base := float(plant.get("gdd_base_f", plant.get("gdd_base", 50.0)))
	# target GDD from plant
	var target_gdd := float(plant.get("gdd_to_maturity", plant.get("gdd_maturity", 0.0)))
	if target_gdd <= 0.0:
		target_gdd = 1000.0
	var region: Dictionary = project.get("region", load_region())
	# Use seasonal normals as proxy; actual temps would come from weather. Use baseline 0 shift if no data.
	var base_days := 60
	if plant.has("growth") and plant["growth"] is Dictionary:
		base_days = int(plant["growth"].get("days_max", plant["growth"].get("days_min", 60)))
	# GDD accumulation from weather is not wired yet; use the guide's base days as the estimate.
	return {"shifted_days": 0, "adjusted_days": base_days, "gdd_base_f": gdd_base, "target_gdd": target_gdd}

static func rotation_warnings(project: Dictionary, pack: Dictionary) -> Array:
	var out: Array = []
	var by_bed: Dictionary = {}
	for h in project.get("season_history", []):
		if not (h is Dictionary):
			continue
		var bid := str(h.get("bed_id", ""))
		if bid == "":
			continue
		if not by_bed.has(bid):
			by_bed[bid] = []
		by_bed[bid].append(h)
	for bid in by_bed.keys():
		var entries: Array = by_bed[bid]
		var family_years: Dictionary = {}
		for h in entries:
			var fam := str(h.get("botanical_family", ""))
			if fam == "":
				fam = str(h.get("plant_id", ""))
			if fam == "":
				continue
			var yr := int(h.get("year", 0))
			if not family_years.has(fam):
				family_years[fam] = []
			family_years[fam].append(yr)
		for fam in family_years.keys():
			var yrs: Array = family_years[fam]
			var distinct: Dictionary = {}
			for y in yrs:
				distinct[str(y)] = true
			if distinct.size() < 2:
				continue
			var sorted_years: Array = []
			for y in distinct.keys():
				sorted_years.append(int(y))
			sorted_years.sort()
			var span := int(sorted_years[sorted_years.size() - 1]) - int(sorted_years[0])
			if span > 3:
				continue
			out.append({
				"bed_id": bid,
				"family": fam,
				"years": sorted_years,
				"message": "Bed %s: %s repeated within %d years; rotate to reduce disease carryover." % [bid, fam, span],
			})
	return out

static func is_warm_zone_region(region: Dictionary) -> bool:
	return is_warm_zone(region)
