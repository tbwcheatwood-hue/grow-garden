extends RefCounted
class_name GrowAIActions
## Structured action schemas and validators for untrusted LLM output.

static func schema_bed_layout_proposal() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"summary": {"type": "string"},
			"plantings": {
				"type": "array",
				"items": {
					"type": "object",
					"properties": {
						"plant_id": {"type": "string"},
						"bed_id": {"type": "string"},
						"x_ft": {"type": "number"},
						"y_ft": {"type": "number"},
						"start_date": {"type": "string"},
						"end_date": {"type": "string"},
						"succession_group": {"type": "string"},
						"notes": {"type": "string"},
					},
					"required": ["plant_id", "bed_id", "x_ft", "y_ft"],
				}
			}
		},
		"required": ["summary", "plantings"],
	}

static func schema_journal_quick_log() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"category": {"type": "string"},
			"bed_id": {},
			"planting_id": {},
			"notes": {"type": "string"},
			"harvest_weight_g": {},
			"germination_pct": {},
			"pest_tags": {"type": "array", "items": {"type": "string"}},
			"confidence": {"type": "number"},
		},
		"required": ["category", "notes"],
	}

static func schema_vision_triage() -> Dictionary:
	return {
		"type": "object",
		"properties": {
			"diagnosis": {"type": "string"},
			"confidence": {"type": "string", "enum": ["low","medium","high"]},
			"severity": {"type": "string", "enum": ["low","medium","high","critical"]},
			"likely_causes": {"type": "array", "items": {"type": "string"}},
			"organic_treatments": {"type": "array", "items": {"type": "string"}},
			"prevention_tips": {"type": "array", "items": {"type": "string"}},
			"suggested_worklist_task_or_null": {},
		},
		"required": ["diagnosis", "confidence", "severity"],
	}

static func validate_bed_layout(project: Dictionary, pack: Dictionary, data: Dictionary) -> Dictionary:
	# returns {"ok": bool, "error": String, "plantings": Array}
	if not (data is Dictionary):
		return {"ok": false, "error": "not an object", "plantings": []}
	var plantings = data.get("plantings", [])
	if not (plantings is Array):
		return {"ok": false, "error": "plantings must be array", "plantings": []}
	if (plantings as Array).size() > 200:
		return {"ok": false, "error": "too many plantings (max 200)", "plantings": []}
	var out: Array = []
	for p in plantings:
		if not (p is Dictionary):
			return {"ok": false, "error": "bad planting entry", "plantings": []}
		var plant_id := str(p.get("plant_id", ""))
		var bed_id := str(p.get("bed_id", ""))
		if plant_id == "" or GrowSchema.find_plant_def(pack, plant_id).is_empty() and GrowSchema.find_custom_plant(project, plant_id).is_empty():
			# allow custom plants in project
			if GrowSchema.find_custom_plant(project, plant_id).is_empty():
				return {"ok": false, "error": "unknown plant_id " + plant_id, "plantings": []}
		var bed := GrowSchema.find_bed(project, bed_id)
		if bed.is_empty():
			return {"ok": false, "error": "unknown bed_id " + bed_id, "plantings": []}
		if not (p.get("x_ft") is float or p.get("x_ft") is int):
			return {"ok": false, "error": "x_ft missing", "plantings": []}
		if not (p.get("y_ft") is float or p.get("y_ft") is int):
			return {"ok": false, "error": "y_ft missing", "plantings": []}
		var x_ft := float(p.get("x_ft", 0))
		var y_ft := float(p.get("y_ft", 0))
		var w_ft := float(bed.get("width_m", 1.0)) * 3.28084
		var d_ft := float(bed.get("depth_m", 1.0)) * 3.28084
		if w_ft <= 0.0 or d_ft <= 0.0:
			return {"ok": false, "error": "bed has invalid dimensions", "plantings": []}
		if is_nan(x_ft) or is_nan(y_ft) or is_inf(x_ft) or is_inf(y_ft):
			return {"ok": false, "error": "coords must be finite", "plantings": []}
		if x_ft < 0 or y_ft < 0 or x_ft > w_ft or y_ft > d_ft:
			return {"ok": false, "error": "coords out of bed bounds", "plantings": []}
		# date validation
		var sd := str(p.get("start_date", ""))
		var ed := str(p.get("end_date", ""))
		if sd != "" and not GrowDates.is_valid_date(sd):
			return {"ok": false, "error": "bad start_date", "plantings": []}
		if ed != "" and not GrowDates.is_valid_date(ed):
			return {"ok": false, "error": "bad end_date", "plantings": []}
		out.append(p.duplicate(true))
	return {"ok": true, "error": "", "plantings": out}

static func validate_journal_quick_log(project: Dictionary, data: Dictionary) -> Dictionary:
	if not (data is Dictionary):
		return {"ok": false, "error": "not object"}
	var cat := str(data.get("category", "observation"))
	if not GrowSchema.JOURNAL_CATEGORIES.has(cat):
		cat = "observation"
	var bed_id := str(data.get("bed_id", "")) if data.get("bed_id") != null else ""
	if bed_id != "" and GrowSchema.find_bed(project, bed_id).is_empty():
		bed_id = ""
	var planting_id := str(data.get("planting_id", "")) if data.get("planting_id") != null else ""
	if planting_id != "" and GrowSchema.find_instance(project, planting_id).is_empty():
		planting_id = ""
	var hw = data.get("harvest_weight_g", null)
	if hw != null and not (hw is float or hw is int):
		hw = null
	if hw != null and (is_nan(float(hw)) or is_inf(float(hw)) or float(hw) < 0.0):
		hw = null
	var gp = data.get("germination_pct", null)
	if gp != null and not (gp is float or gp is int):
		gp = null
	if gp != null:
		var gpv := float(gp)
		if is_nan(gpv) or is_inf(gpv) or gpv < 0.0 or gpv > 100.0:
			gp = null
	var conf := float(data.get("confidence", 0.5))
	if is_nan(conf) or is_inf(conf):
		conf = 0.5
	conf = clampf(conf, 0.0, 1.0)
	return {"ok": true, "error": "", "normalized": {
		"category": cat,
		"bed_id": bed_id,
		"planting_id": planting_id,
		"notes": str(data.get("notes", "")),
		"harvest_weight_g": hw,
		"germination_pct": gp,
		"pest_tags": data.get("pest_tags", []) if data.get("pest_tags") is Array else [],
		"confidence": conf,
	}}

static func validate_vision_triage(data: Dictionary) -> Dictionary:
	if not (data is Dictionary):
		return {"ok": false, "error": "not object"}
	var sev := str(data.get("severity", "medium"))
	if not ["low","medium","high","critical"].has(sev):
		sev = "medium"
	var conf := str(data.get("confidence", "medium"))
	if not ["low","medium","high"].has(conf):
		conf = "medium"
	return {"ok": true, "error": "", "normalized": {
		"diagnosis": str(data.get("diagnosis", "")),
		"confidence": conf,
		"severity": sev,
		"likely_causes": data.get("likely_causes", []) if data.get("likely_causes") is Array else [],
		"organic_treatments": data.get("organic_treatments", []) if data.get("organic_treatments") is Array else [],
		"prevention_tips": data.get("prevention_tips", []) if data.get("prevention_tips") is Array else [],
		"suggested_worklist_task_or_null": (data.get("suggested_worklist_task_or_null", null) if (data.get("suggested_worklist_task_or_null", null) == null or data.get("suggested_worklist_task_or_null", null) is String) else null),
	}}
