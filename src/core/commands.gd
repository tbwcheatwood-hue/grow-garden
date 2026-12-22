extends RefCounted
class_name GrowCommands
## Stable-ID project commands. Grow.execute() wraps apply() in a full-project undo transaction.
## apply() works on a deep copy and only copies back when every command succeeds, so a failed
## batch never leaves a half-applied project behind.
##
## Supported ops:
##   move_object(id, to:{x,z})            moves a bed or hardscape object; a bed carries its plantings
##   update_object(id, fields:{...})       edits fields (x/z on a bed also carries its plantings)
##   add_object(collection, object)        collection is "beds" or "hardscape"
##   remove_object(id)                     removes an object; removing a bed also removes its plantings
##                                         (journal entries keep their snapshot and are never deleted)
##   add_plant_instance(instance)          adds one planting linked to an existing bed
##   move_plant_instance(id, to:{x,z})     moves one planting inside its bed
##   remove_plant_instance(id)             removes one planting; journal entries stay

static func apply(project: Dictionary, commands: Array) -> bool:
	if not (project.get("beds") is Array) or not (project.get("hardscape") is Array) or not (project.get("plant_instances") is Array):
		return false
	if not (commands is Array):
		return false
	var work: Dictionary = project.duplicate(true)
	for cmd in commands:
		if not (cmd is Dictionary):
			return false
		var ok := _apply_one(work, cmd)
		if not ok:
			return false
	# Copy back into the caller's dictionary only after every command succeeded.
	project.clear()
	for k in work.keys():
		project[k] = work[k]
	return true

static func _finite(v) -> bool:
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		return false
	return is_finite(float(v))

static func _now() -> String:
	return GrowDates.now_local_iso()

static func _apply_one(p: Dictionary, cmd: Dictionary) -> bool:
	var op := str(cmd.get("op", ""))
	match op:
		"move_object":
			return _move_object(p, str(cmd.get("id", "")), cmd.get("to", {}))
		"update_object":
			return _update_object(p, str(cmd.get("id", "")), cmd.get("fields", {}))
		"add_object":
			return _add_object(p, str(cmd.get("collection", "")), cmd.get("object", {}))
		"remove_object":
			return _remove_object(p, str(cmd.get("id", "")))
		"add_plant_instance":
			return _add_plant_instance(p, cmd.get("instance", {}))
		"move_plant_instance":
			return _move_plant_instance(p, str(cmd.get("id", "")), cmd.get("to", {}))
		"remove_plant_instance":
			return _remove_plant_instance(p, str(cmd.get("id", "")))
		"set_location":
			return _set_location(p, cmd.get("location", {}))
		"add_journal_entry":
			return _add_journal_entry(p, cmd.get("entry", {}))
		"update_journal_entry":
			return _update_journal_entry(p, str(cmd.get("id", "")), cmd.get("patch", {}))
		"delete_journal_entry":
			return _delete_journal_entry(p, str(cmd.get("id", "")))
		"add_seed_vault_item":
			return _add_seed_vault_item(p, cmd.get("item", {}))
		"add_custom_plant":
			return _add_custom_plant(p, cmd.get("plant", {}))
		"add_season_history":
			return _add_season_history(p, cmd.get("record", {}))
		"set_worklist_state":
			return _set_worklist_state(p, cmd.get("state", {}))
		"set_plan_environment":
			return _set_plan_environment(p, cmd.get("env", {}))
		"set_theme":
			return _set_theme(p, str(cmd.get("theme_id", "")))
		"apply_ai_bed_plan":
			return _apply_ai_bed_plan(p, cmd.get("plantings", []), str(cmd.get("bed_id", "")))
		_:
			return false

# ---------------------------------------------------------------------------
# Object commands
# ---------------------------------------------------------------------------

static func _move_object(p: Dictionary, id: String, to) -> bool:
	if id == "" or not (to is Dictionary):
		return false
	if not to.has("x") or not to.has("z") or not _finite(to["x"]) or not _finite(to["z"]):
		return false
	var hit := GrowSchema.find_object(p, id)
	if hit.is_empty():
		return false
	var obj: Dictionary = hit["object"]
	var dx := float(to["x"]) - float(obj.get("x", 0.0))
	var dz := float(to["z"]) - float(obj.get("z", 0.0))
	obj["x"] = float(to["x"])
	obj["z"] = float(to["z"])
	if obj.has("updated_at"):
		obj["updated_at"] = _now()
	if str(hit["kind"]) == "bed":
		_move_bed_plantings(p, id, dx, dz)
	return true

static func _move_bed_plantings(p: Dictionary, bed_id: String, dx: float, dz: float) -> void:
	if dx == 0.0 and dz == 0.0:
		return
	for inst in p.get("plant_instances", []):
		if str(inst.get("bed_id", "")) == bed_id:
			inst["x"] = snappedf(float(inst.get("x", 0.0)) + dx, 0.001)
			inst["z"] = snappedf(float(inst.get("z", 0.0)) + dz, 0.001)
			if inst.has("updated_at"):
				inst["updated_at"] = _now()

static func _update_object(p: Dictionary, id: String, fields) -> bool:
	if id == "" or not (fields is Dictionary) or fields.is_empty():
		return false
	if fields.has("id") and str(fields["id"]) != id:
		return false
	var hit := GrowSchema.find_object(p, id)
	if hit.is_empty():
		return false
	var obj: Dictionary = hit["object"]
	# Validate before changing anything.
	if fields.has("x") and not _finite(fields["x"]):
		return false
	if fields.has("z") and not _finite(fields["z"]):
		return false
	for dim in ["width_m", "depth_m"]:
		if fields.has(dim) and (not _finite(fields[dim]) or float(fields[dim]) <= 0.0):
			return false
	if fields.has("height_m") and (not _finite(fields["height_m"]) or float(fields["height_m"]) < 0.0):
		return false
	if fields.has("rotation_deg") and not _finite(fields["rotation_deg"]):
		return false
	if fields.has("kind") and str(hit["kind"]) == "bed" and not GrowSchema.BED_KINDS.has(str(fields["kind"])):
		return false
	if fields.has("type") and str(hit["kind"]) == "hardscape" and not GrowSchema.HARDSCAPE_TYPES.has(str(fields["type"])):
		return false
	var dx := 0.0
	var dz := 0.0
	if fields.has("x"):
		dx = float(fields["x"]) - float(obj.get("x", 0.0))
	if fields.has("z"):
		dz = float(fields["z"]) - float(obj.get("z", 0.0))
	for k in fields.keys():
		if k == "id":
			continue
		obj[k] = fields[k]
	if obj.has("updated_at"):
		obj["updated_at"] = _now()
	if str(hit["kind"]) == "bed" and (dx != 0.0 or dz != 0.0):
		_move_bed_plantings(p, id, dx, dz)
	return true

static func _all_id_exists(p: Dictionary, id: String) -> bool:
	if GrowSchema.find_instance(p, id).size() > 0:
		return true
	return not GrowSchema.find_object(p, id).is_empty()

static func _add_object(p: Dictionary, collection: String, raw) -> bool:
	if not (raw is Dictionary):
		return false
	if collection == "beds":
		var b: Dictionary = raw.duplicate(true)
		if str(b.get("id", "")) == "":
			b["id"] = GrowSchema.new_id("bed")
		b["id"] = str(b["id"])
		if _all_id_exists(p, b["id"]):
			return false
		if str(b.get("name", "")) == "":
			b["name"] = "New raised bed"
		b["kind"] = str(b.get("kind", "raised_bed"))
		if not GrowSchema.BED_KINDS.has(b["kind"]):
			return false
		b["x"] = b.get("x", 0.0)
		b["z"] = b.get("z", 0.0)
		b["width_m"] = b.get("width_m", 2.0)
		b["depth_m"] = b.get("depth_m", 1.0)
		b["height_m"] = b.get("height_m", 0.35 if b["kind"] == "raised_bed" else 0.06)
		b["rotation_deg"] = b.get("rotation_deg", 0.0)
		if not _valid_object_numbers(b, false):
			return false
		if not b.has("material"):
			b["material"] = "cedar" if b["kind"] == "raised_bed" else "soil_mulch"
		if not b.has("notes"):
			b["notes"] = ""
		if not b.has("snap"):
			b["snap"] = true
		b["created_at"] = _now()
		b["updated_at"] = _now()
		p["beds"].append(b)
		p["meta"]["updated_at"] = _now()
		return true
	if collection == "hardscape":
		var h: Dictionary = raw.duplicate(true)
		if str(h.get("id", "")) == "":
			h["id"] = GrowSchema.new_id("hard")
		h["id"] = str(h["id"])
		if _all_id_exists(p, h["id"]):
			return false
		h["type"] = str(h.get("type", ""))
		if not GrowSchema.HARDSCAPE_TYPES.has(h["type"]):
			return false
		if str(h.get("name", "")) == "":
			h["name"] = "%s %s" % [h["type"].capitalize(), h["id"].replace("hard_", "")]
		h["x"] = h.get("x", 0.0)
		h["z"] = h.get("z", 0.0)
		h["width_m"] = h.get("width_m", 2.0 if h["type"] in ["fence", "trellis"] else 0.9)
		h["depth_m"] = h.get("depth_m", 0.12 if h["type"] in ["fence", "trellis"] else 1.0)
		h["height_m"] = h.get("height_m", 2.0 if h["type"] == "trellis" else (1.85 if h["type"] == "fence" else 0.05))
		h["rotation_deg"] = h.get("rotation_deg", 0.0)
		if not _valid_object_numbers(h, true):
			return false
		if not h.has("material"):
			h["material"] = "cedar" if h["type"] in ["fence", "trellis"] else str(h["type"])
		if not h.has("notes"):
			h["notes"] = ""
		if not h.has("snap"):
			h["snap"] = true
		h["created_at"] = _now()
		h["updated_at"] = _now()
		p["hardscape"].append(h)
		p["meta"]["updated_at"] = _now()
		return true
	return false

static func _valid_object_numbers(o: Dictionary, hardscape: bool) -> bool:
	for f in ["x", "z", "rotation_deg"]:
		if not _finite(o.get(f)):
			return false
	for f in ["width_m", "depth_m"]:
		if not _finite(o.get(f)) or float(o[f]) <= 0.0:
			return false
	if not _finite(o.get("height_m")) or float(o["height_m"]) < 0.0:
		return false
	return true

static func _remove_object(p: Dictionary, id: String) -> bool:
	if id == "":
		return false
	var bed_found := false
	var kept_beds: Array = []
	for b in p["beds"]:
		if str(b.get("id", "")) == id:
			bed_found = true
		else:
			kept_beds.append(b)
	if bed_found:
		p["beds"] = kept_beds
		var kept_inst: Array = []
		for inst in p["plant_instances"]:
			if str(inst.get("bed_id", "")) != id:
				kept_inst.append(inst)
		p["plant_instances"] = kept_inst
		# Journal entries keep their linked_label snapshot and instance/bed IDs. Task states stay.
		p["meta"]["updated_at"] = _now()
		return true
	var kept_hard: Array = []
	for h in p["hardscape"]:
		if str(h.get("id", "")) != id:
			kept_hard.append(h)
	if kept_hard.size() != p["hardscape"].size():
		p["hardscape"] = kept_hard
		p["meta"]["updated_at"] = _now()
		return true
	return false

# ---------------------------------------------------------------------------
# Planting commands
# ---------------------------------------------------------------------------

static func _add_plant_instance(p: Dictionary, raw) -> bool:
	if not (raw is Dictionary):
		return false
	var inst: Dictionary = raw.duplicate(true)
	if str(inst.get("id", "")) == "":
		inst["id"] = GrowSchema.new_id("inst")
	inst["id"] = str(inst["id"])
	if _all_id_exists(p, inst["id"]):
		return false
	var bed_id := str(inst.get("bed_id", ""))
	if GrowSchema.find_bed(p, bed_id).is_empty():
		return false
	if str(inst.get("plant_id", "")) == "":
		return false
	if not _finite(inst.get("x")) or not _finite(inst.get("z")):
		return false
	if not _finite(inst.get("planted_year")):
		inst["planted_year"] = int(p.get("planning_year", int(GrowDates.parse_date(GrowDates.today_iso())["year"])))
	else:
		inst["planted_year"] = int(inst["planted_year"])
	if not inst.has("status"):
		inst["status"] = "planned"
	if not inst.has("label"):
		inst["label"] = ""
	if not inst.has("added_via"):
		inst["added_via"] = "user"
	if not inst.has("created_at"):
		inst["created_at"] = _now()
	if not inst.has("updated_at"):
		inst["updated_at"] = _now()
	p["plant_instances"].append(inst)
	p["meta"]["updated_at"] = _now()
	return true

static func _move_plant_instance(p: Dictionary, id: String, to) -> bool:
	if id == "" or not (to is Dictionary):
		return false
	if not to.has("x") or not to.has("z") or not _finite(to["x"]) or not _finite(to["z"]):
		return false
	for inst in p["plant_instances"]:
		if str(inst.get("id", "")) == id:
			inst["x"] = float(to["x"])
			inst["z"] = float(to["z"])
			if inst.has("updated_at"):
				inst["updated_at"] = _now()
			p["meta"]["updated_at"] = _now()
			return true
	return false

static func _remove_plant_instance(p: Dictionary, id: String) -> bool:
	if id == "":
		return false
	var kept: Array = []
	for inst in p["plant_instances"]:
		if str(inst.get("id", "")) != id:
			kept.append(inst)
	if kept.size() == p["plant_instances"].size():
		return false
	p["plant_instances"] = kept
	p["meta"]["updated_at"] = _now()
	return true

# ---------------------------------------------------------------------------
# Location
# ---------------------------------------------------------------------------

static func _set_location(p: Dictionary, loc) -> bool:
	if not (loc is Dictionary) or loc.is_empty():
		return false
	var l: Dictionary = loc.duplicate(true)
	if not l.has("id") or str(l.get("id", "")) == "":
		return false
	if not _finite_or_str(l.get("lat", 0.0)):
		return false
	if not _finite_or_str(l.get("lon", 0.0)):
		return false
	p["location"] = l
	var label := str(l.get("label", ""))
	if label == "":
		label = "%s, %s, %s" % [str(l.get("name", "")), str(l.get("admin1", "")), str(l.get("country_code", ""))]
	var region: Dictionary = {
		"id": str(l.get("id", "")),
		"label": label,
		"hardiness_zone": str(l.get("usda_zone", l.get("hardiness_zone", ""))),
		"latitude": float(l.get("lat", 0.0)),
		"longitude": float(l.get("lon", 0.0)),
		"timezone": str(l.get("timezone", "UTC")),
		"units_default": str(p.get("region", {}).get("units_default", "imperial")),
		"admin1": str(l.get("admin1", "")),
		"country_code": str(l.get("country_code", "")),
	}
	p["region"] = region
	if not (p.get("meta") is Dictionary):
		p["meta"] = {}
	p["meta"]["updated_at"] = _now()
	return true

static func _finite_or_str(v) -> bool:
	if typeof(v) == TYPE_STRING:
		return str(v).is_valid_float()
	return _finite(v)

# --------------------------------------------------------------------------- 
# Foundation (schema 3) commands
# ---------------------------------------------------------------------------

static func _add_journal_entry(p: Dictionary, raw) -> bool:
	if not (raw is Dictionary):
		return false
	var e: Dictionary = raw.duplicate(true)
	if str(e.get("id", "")) == "":
		e["id"] = GrowSchema.new_id("je")
	e["id"] = str(e["id"])
	for je in p.get("journal_entries", []):
		if str(je.get("id", "")) == e["id"]:
			return false
	if not (p.get("journal_entries") is Array):
		p["journal_entries"] = []
	if str(e.get("category", "")) == "" or not GrowSchema.JOURNAL_CATEGORIES.has(str(e.get("category", ""))):
		e["category"] = "observation"
	if not e.has("date_iso"):
		e["date_iso"] = GrowDates.today_iso()
	if not (e.get("photo_paths") is Array):
		e["photo_paths"] = []
	if not (e.get("weather_snapshot") is Dictionary):
		e["weather_snapshot"] = {}
	if not e.has("notes"):
		e["notes"] = ""
	if not e.has("harvest_weight_g"):
		e["harvest_weight_g"] = null
	if not e.has("germination_pct"):
		e["germination_pct"] = null
	if not e.has("bed_id"):
		e["bed_id"] = ""
	if not e.has("planting_id"):
		e["planting_id"] = ""
	p["journal_entries"].append(e)
	p["meta"]["updated_at"] = _now()
	return true

static func _update_journal_entry(p: Dictionary, id: String, patch) -> bool:
	if id == "" or not (patch is Dictionary):
		return false
	if not (p.get("journal_entries") is Array):
		return false
	for je in p["journal_entries"]:
		if str(je.get("id", "")) == id:
			for k in patch.keys():
				je[k] = patch[k]
			je["updated_at"] = _now() if je.has("updated_at") else je.get("updated_at", _now())
			p["meta"]["updated_at"] = _now()
			return true
	return false

static func _delete_journal_entry(p: Dictionary, id: String) -> bool:
	if id == "":
		return false
	if not (p.get("journal_entries") is Array):
		return false
	var kept: Array = []
	var found := false
	for je in p["journal_entries"]:
		if str(je.get("id", "")) == id:
			found = true
		else:
			kept.append(je)
	if not found:
		return false
	p["journal_entries"] = kept
	p["meta"]["updated_at"] = _now()
	return true

static func _add_seed_vault_item(p: Dictionary, raw) -> bool:
	if not (raw is Dictionary):
		return false
	var item: Dictionary = raw.duplicate(true)
	if str(item.get("id", "")) == "":
		item["id"] = GrowSchema.new_id("sv")
	item["id"] = str(item["id"])
	if not (p.get("seed_vault") is Array):
		p["seed_vault"] = []
	for sv in p["seed_vault"]:
		if str(sv.get("id", "")) == item["id"]:
			return false
	if str(item.get("plant_id", "")) == "":
		return false
	if not item.has("cultivar_name"):
		item["cultivar_name"] = ""
	if not item.has("brand"):
		item["brand"] = ""
	if not _is_num(item.get("pack_year")):
		item["pack_year"] = int(GrowDates.parse_date(GrowDates.today_iso())["year"])
	if not _is_num(item.get("quantity_remaining")):
		item["quantity_remaining"] = 0
	if not item.has("unit"):
		item["unit"] = "count"
	if not item.has("viability_override_pct"):
		item["viability_override_pct"] = null
	if not item.has("notes"):
		item["notes"] = ""
	p["seed_vault"].append(item)
	p["meta"]["updated_at"] = _now()
	return true

static func _add_custom_plant(p: Dictionary, raw) -> bool:
	if not (raw is Dictionary):
		return false
	var plant: Dictionary = raw.duplicate(true)
	if str(plant.get("id", "")) == "":
		plant["id"] = GrowSchema.new_id("plant")
	plant["id"] = str(plant["id"])
	if not (p.get("custom_plants") is Array):
		p["custom_plants"] = []
	for cp in p["custom_plants"]:
		if str(cp.get("id", "")) == plant["id"]:
			return false
	if str(plant.get("common_name", "")) == "":
		return false
	p["custom_plants"].append(plant)
	p["meta"]["updated_at"] = _now()
	return true

static func _add_season_history(p: Dictionary, raw) -> bool:
	if not (raw is Dictionary):
		return false
	var rec: Dictionary = raw.duplicate(true)
	if not (p.get("season_history") is Array):
		p["season_history"] = []
	for key in ["year", "bed_id", "plant_id", "botanical_family", "planted_start", "planted_end"]:
		if not rec.has(key):
			rec[key] = null
	p["season_history"].append(rec)
	p["meta"]["updated_at"] = _now()
	return true

static func _set_worklist_state(p: Dictionary, raw) -> bool:
	if not (raw is Dictionary):
		return false
	var st: Dictionary = raw.duplicate(true)
	if not (st.get("completed_ids") is Dictionary):
		st["completed_ids"] = {}
	if not (st.get("snoozed_until") is Dictionary):
		st["snoozed_until"] = {}
	if not (st.get("custom_tasks") is Array):
		st["custom_tasks"] = []
	if not (p.get("worklist_state") is Dictionary):
		p["worklist_state"] = {}
	for k in st.keys():
		p["worklist_state"][k] = st[k]
	p["meta"]["updated_at"] = _now()
	return true

static func _set_plan_environment(p: Dictionary, raw) -> bool:
	if not (raw is Dictionary):
		return false
	var env: Dictionary = raw.duplicate(true)
	if not (p.get("plan_environment") is Dictionary):
		p["plan_environment"] = {}
	for k in env.keys():
		p["plan_environment"][k] = env[k]
	if not p["plan_environment"].has("north_angle_deg"):
		p["plan_environment"]["north_angle_deg"] = 0.0
	if not (p["plan_environment"].get("shade_obstacles") is Array):
		p["plan_environment"]["shade_obstacles"] = []
	if not (p["plan_environment"].get("drip_zones") is Array):
		p["plan_environment"]["drip_zones"] = []
	p["meta"]["updated_at"] = _now()
	return true

static func _set_theme(p: Dictionary, theme_id: String) -> bool:
	if not GrowSchema.THEME_IDS.has(theme_id):
		return false
	if not (p.get("preferences") is Dictionary):
		p["preferences"] = {}
	p["preferences"]["theme_id"] = theme_id
	if not (p.get("preferences") is Dictionary):
		pass
	p["meta"]["updated_at"] = _now()
	return true

static func _is_num(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT

# --------------------------------------------------------------------------- 
# AI bed plan (composite, undoable as one transaction)
# --------------------------------------------------------------------------- 

static func _apply_ai_bed_plan(p: Dictionary, plantings, bed_id: String) -> bool:
	if not (plantings is Array) or plantings.is_empty():
		return false
	var target_bed := bed_id
	for pl in plantings:
		if not (pl is Dictionary):
			return false
		var inst_bed := str(pl.get("bed_id", target_bed))
		if inst_bed == "":
			inst_bed = target_bed
		if GrowSchema.find_bed(p, inst_bed).is_empty():
			return false
		var pid := str(pl.get("plant_id", ""))
		if pid == "":
			return false
		var x := float(pl.get("x", 0.0)) if _is_num(pl.get("x", null)) else 0.0
		var z := float(pl.get("z", 0.0)) if _is_num(pl.get("z", null)) else 0.0
		# If ft provided, convert
		if pl.has("x_ft") and _is_num(pl.get("x_ft")):
			x = float(pl["x_ft"]) / 3.28084
		if pl.has("y_ft") and _is_num(pl.get("y_ft")):
			z = float(pl["y_ft"]) / 3.28084
		var year := int(p.get("planning_year", int(GrowDates.parse_date(GrowDates.today_iso())["year"])))
		if _is_num(pl.get("planted_year")):
			year = int(pl["planted_year"])
		var inst := GrowSchema.make_plant_instance(pid, inst_bed, x, z, year, {})
		if pl.has("status"):
			inst["status"] = str(pl["status"])
		if pl.has("notes"):
			inst["label"] = str(pl["notes"])
		var ok := _add_plant_instance(p, inst)
		if not ok:
			return false
	return true
