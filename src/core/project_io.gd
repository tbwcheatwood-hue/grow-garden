extends RefCounted
class_name GrowProjectIO
## G.R.O.W. project IO: validation, atomic saves, backups, migrations and explicit recovery.
##
## Rules:
## - A missing or corrupt file is NEVER treated as a new blank project and is never overwritten.
## - Saves write a temp file, parse it back, keep a .bak of the previous file, then rename.
## - Schema 1 saves from older development builds are migrated in memory, the original file is
##   copied to <file>.pre-migration.bak before anything is written, and unknown fields are kept.

const CURRENT_SCHEMA := 3

# ---------------------------------------------------------------------------
# Small value helpers (JSON numbers arrive as floats)
# ---------------------------------------------------------------------------

static func _is_num(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT

static func _to_float(v, fallback: float = 0.0) -> float:
	return float(v) if _is_num(v) else fallback

static func _to_int(v, fallback: int = 0) -> int:
	return int(v) if _is_num(v) else fallback

static func _as_text(v, fallback: String = "") -> String:
	if v == null:
		return fallback
	if v is String:
		return v
	return str(v)

static func _first(d: Dictionary, keys: Array, fallback):
	for k in keys:
		if d.has(k) and d[k] != null:
			return d[k]
	return fallback

static func _is_integer_like(v) -> bool:
	if not _is_num(v):
		return false
	return is_equal_approx(float(v), round(float(v)))

static func global_path(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	return path

static func _now() -> String:
	return GrowDates.now_local_iso()

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------

static func validate_project(p: Dictionary) -> String:
	## Returns "" when valid. Schema 1 projects are validated after a dry-run migration.
	if p.is_empty():
		return "The project is empty."
	if not p.has("schema_version") or not _is_integer_like(p.get("schema_version")):
		if p.has("layout") or p.has("plantings"):
			var dry := _migrate_v1(p.duplicate(true))
			return _validate_v2(dry)
		return "The project is missing its schema version."
	var version := _to_int(p.get("schema_version"), 0)
	if version < 1:
		return "The project has an invalid schema version."
	if version > CURRENT_SCHEMA:
		return "This project was saved by a newer version of G.R.O.W. (schema %d). It was not opened or changed." % version
	if version == 1:
		var dry_v1 := _migrate_v1(p.duplicate(true))
		return _validate_v2(dry_v1)
	return _validate_v2(p)

static func _validate_v2(p: Dictionary) -> String:
	const MAX_ARRAY := 100000
	for key in ["beds", "hardscape", "plant_instances", "observations", "photos", "plant_overrides", "provenance", "journal_entries", "seed_vault", "custom_plants", "season_history"]:
		if p.has(key) and p.get(key) is Array and (p.get(key) as Array).size() > MAX_ARRAY:
			return "The project's '%s' list is too large." % key
	for key in ["beds", "hardscape", "plant_instances", "observations", "photos", "plant_overrides", "provenance"]:
		if not (p.get(key) is Array):
			return "The project is missing a valid '%s' list." % key
	if not (p.get("task_states") is Dictionary):
		return "The project has an invalid task_states map."
	if not (p.get("meta") is Dictionary):
		return "The project is missing its meta record."
	if not (p.get("brand") is Dictionary):
		return "The project is missing its brand record."
	if not (p.get("region") is Dictionary):
		return "The project is missing its region record."
	if not (p.get("location") is Dictionary):
		return "The project is missing its location record."
	if not ["imperial", "metric"].has(str(p.get("units", "imperial"))):
		return "The project has an unknown unit system."

	var seen_ids: Dictionary = {}
	for b in p["beds"]:
		if not (b is Dictionary):
			return "A bed record is not an object."
		var bid := str(b.get("id", ""))
		if bid == "":
			return "A bed is missing its stable ID."
		if seen_ids.has(bid):
			return "Duplicate garden object ID: %s" % bid
		seen_ids[bid] = true
		if not (b.get("name") is String and b["name"] != ""):
			return "Bed %s is missing its name." % bid
		for f in ["x", "z", "width_m", "depth_m"]:
			if not _is_num(b.get(f)):
				return "Bed %s has a non-numeric %s." % [bid, f]
		if _to_float(b.get("width_m")) <= 0.0 or _to_float(b.get("depth_m")) <= 0.0:
			return "Bed %s has a zero or negative size." % bid
		if not GrowSchema.BED_KINDS.has(str(b.get("kind", "raised_bed"))):
			return "Bed %s has an unknown kind." % bid

	for h in p["hardscape"]:
		if not (h is Dictionary):
			return "A hardscape record is not an object."
		var hid := str(h.get("id", ""))
		if hid == "":
			return "A hardscape object is missing its stable ID."
		if seen_ids.has(hid):
			return "Duplicate garden object ID: %s" % hid
		seen_ids[hid] = true
		if not GrowSchema.HARDSCAPE_TYPES.has(str(h.get("type", ""))):
			return "Hardscape object %s has an unknown type." % hid
		for f in ["x", "z", "width_m", "depth_m"]:
			if not _is_num(h.get(f)):
				return "Hardscape object %s has a non-numeric %s." % [hid, f]
		if _to_float(h.get("width_m")) <= 0.0 or _to_float(h.get("depth_m")) <= 0.0:
			return "Hardscape object %s has a zero or negative size." % hid

	var bed_ids: Dictionary = {}
	for b in p["beds"]:
		bed_ids[str(b.get("id", ""))] = true
	var inst_ids: Dictionary = {}
	for inst in p["plant_instances"]:
		if not (inst is Dictionary):
			return "A planting record is not an object."
		var iid := str(inst.get("id", ""))
		if iid == "":
			return "A planting is missing its stable ID."
		if inst_ids.has(iid):
			return "Duplicate planting ID: %s" % iid
		inst_ids[iid] = true
		if str(inst.get("plant_id", "")) == "":
			return "Planting %s has no plant reference." % iid
		if str(inst.get("bed_id", "")) == "":
			return "Planting %s has no bed reference." % iid
		if not bed_ids.has(str(inst.get("bed_id", ""))):
			return "Planting %s points to bed '%s', which is not in the project." % [iid, str(inst.get("bed_id", ""))]
		if not _is_num(inst.get("x")) or not _is_num(inst.get("z")):
			return "Planting %s has non-numeric coordinates." % iid

	for st_key in p["task_states"].keys():
		if not (p["task_states"][st_key] is Dictionary):
			return "Task state %s is not an object." % str(st_key)

	for obs in p["observations"]:
		if not (obs is Dictionary):
			return "A journal entry is not an object."
		if str(obs.get("id", "")) == "":
			return "A journal entry is missing its stable ID."
		if not GrowSchema.OBSERVATION_KINDS.has(str(obs.get("kind", "note"))):
			return "Journal entry %s has an unknown kind." % str(obs.get("id", ""))
		if str(obs.get("plant_instance_id", "")) != "" and not inst_ids.has(str(obs.get("plant_instance_id", ""))):
			# Journal links are snapshots: a removed planting is allowed and must stay readable.
			pass

	for ph in p["photos"]:
		if not (ph is Dictionary) or str(ph.get("id", "")) == "" or str(ph.get("filename", "")) == "":
			return "A photo record is missing its ID or filename."

	for ov in p["plant_overrides"]:
		if not (ov is Dictionary) or str(ov.get("plant_id", "")) == "" or str(ov.get("field", "")) == "":
			return "A plant override is missing its plant or field."

	if p["provenance"].size() > 0:
		for prov in p["provenance"]:
			if not (prov is Dictionary):
				return "A provenance record is not an object."
	return ""

# ---------------------------------------------------------------------------
# Save (atomic, backup before overwrite)
# ---------------------------------------------------------------------------

static func save_project(p: Dictionary, path: String) -> Dictionary:
	if path.strip_edges() == "":
		return {"ok": false, "message": "Choose a file name for the project."}
	if path.begins_with("res://"):
		return {"ok": false, "message": "Save into your own folder, not the bundled app files."}
	var err := validate_project(p)
	if err != "":
		return {"ok": false, "message": err}
	return _atomic_write(p, global_path(path), path, true)

static func _atomic_write(p: Dictionary, abs_path: String, display_path: String, make_backup: bool) -> Dictionary:
	var dir_abs := abs_path.get_base_dir()
	if dir_abs != "":
		var dir_err := DirAccess.make_dir_recursive_absolute(dir_abs)
		if dir_err != OK and dir_err != ERR_ALREADY_EXISTS:
			return {"ok": false, "message": "Could not create the project folder: %s" % dir_abs}
	var tmp_path := abs_path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "message": "Could not write the temporary project file. The saved project was not changed."}
	f.store_string(JSON.stringify(p, "  ") + "\n")
	f.flush()
	f.close()

	# Verify the temp file before it can replace anything.
	var check_text := FileAccess.get_file_as_string(tmp_path)
	var check = JSON.parse_string(check_text)
	if not (check is Dictionary):
		DirAccess.remove_absolute(tmp_path)
		return {"ok": false, "message": "The written file failed its read-back check. The saved project was not changed."}
	var check_err := validate_project(check)
	if check_err != "":
		DirAccess.remove_absolute(tmp_path)
		return {"ok": false, "message": "The written file failed validation (%s). The saved project was not changed." % check_err}

	var backup_display := ""
	if make_backup and FileAccess.file_exists(abs_path):
		var bak_path := abs_path + ".bak"
		if FileAccess.file_exists(bak_path):
			DirAccess.remove_absolute(bak_path)
		var copy_err := DirAccess.copy_absolute(abs_path, bak_path)
		if copy_err == OK:
			backup_display = display_path + ".bak"

	var rename_err := DirAccess.rename_absolute(tmp_path, abs_path)
	if rename_err != OK:
		# On platforms where rename cannot replace an existing file, retry after a safe backup copy.
		if FileAccess.file_exists(abs_path) and FileAccess.file_exists(abs_path + ".bak"):
			DirAccess.remove_absolute(abs_path)
			rename_err = DirAccess.rename_absolute(tmp_path, abs_path)
		if rename_err != OK:
			if FileAccess.file_exists(tmp_path):
				DirAccess.remove_absolute(tmp_path)
			return {"ok": false, "message": "Could not replace the project file. The previous file is still in place."}
	return {"ok": true, "path": display_path, "abs_path": abs_path, "backup": backup_display, "message": ""}

# ---------------------------------------------------------------------------
# Load (explicit recovery, never overwrite corrupt/missing files)
# ---------------------------------------------------------------------------

static func load_path(path: String) -> Dictionary:
	if path.strip_edges() == "":
		return _recovery("No project file was chosen.", path, true, "missing")
	var abs_path := global_path(path)
	if not FileAccess.file_exists(abs_path):
		return _recovery("Project file not found: %s. It was not created. Choose another file or open the sample backyard." % path.get_file(), path, true, "missing")
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return _recovery("The project file could not be opened for reading: %s. It was left untouched." % path.get_file(), path, true, "unreadable")
	var text := f.get_as_text()
	f.close()
	if text.strip_edges() == "":
		return _recovery("The project file is empty. It was left untouched. Restore a backup or open another project.", path, true, "corrupt")
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return _recovery("The project file is not valid project JSON. It was left untouched. Restore a backup or open another project.", path, true, "corrupt")
	var p: Dictionary = parsed
	if not p.has("schema_version") or not _is_integer_like(p.get("schema_version")):
		if p.has("layout") or p.has("plantings"):
			p["schema_version"] = 1
		else:
			return _recovery("The project file has no schema version. It was left untouched.", path, true, "corrupt")
	var version := _to_int(p.get("schema_version"), 0)
	if version > CURRENT_SCHEMA:
		return _recovery("This project was saved by a newer version of G.R.O.W. (schema %d). It was not opened or changed." % version, path, true, "newer_schema")
	if version < 1:
		return _recovery("The project file has an invalid schema version. It was left untouched.", path, true, "corrupt")

	if version == 1:
		return _load_and_migrate_v1(p, abs_path, path)

	# A schema 2 file must contain its core collections. Optional maps may get defaults, but a
	# truncated JSON object that only happens to parse must not become a blank project.
	for core in ["beds", "hardscape", "plant_instances", "observations"]:
		if not (p.get(core) is Array):
			return _recovery("The project file is incomplete: its '%s' list is missing. It was left untouched." % core, path, true, "invalid")
	if not (p.get("task_states") is Dictionary):
		return _recovery("The project file is incomplete: its task state map is missing. It was left untouched.", path, true, "invalid")

	var normalized := _normalize_v2(p.duplicate(true))
	var err := _validate_v2(normalized)
	if err != "":
		return _recovery("The project file is not a valid G.R.O.W. project: %s It was left untouched." % err, path, true, "invalid")
	return {"ok": true, "project": normalized, "path": path, "abs_path": abs_path, "migrated": false, "backup": "", "recovery": false, "state": "ok", "message": ""}

static func _recovery(message: String, path: String, recovery: bool, state: String) -> Dictionary:
	return {"ok": false, "project": {}, "path": path, "migrated": false, "backup": "", "recovery": recovery, "state": state, "message": message}

static func _load_and_migrate_v1(raw: Dictionary, abs_path: String, display_path: String) -> Dictionary:
	var migrated := _migrate_v1(raw.duplicate(true))
	var err := _validate_v2(migrated)
	if err != "":
		return _recovery("This older save could not be migrated safely: %s The original file was left untouched." % err, display_path, true, "invalid")
	# Back up the original bytes before any write.
	var backup_abs := abs_path + ".pre-migration.bak"
	var copy_err := DirAccess.copy_absolute(abs_path, backup_abs)
	if copy_err != OK:
		return _recovery("A backup of the older save could not be written, so it was not migrated. The original file is untouched.", display_path, true, "backup_failed")
	var backup_display := display_path + ".pre-migration.bak"
	var write_res := _atomic_write(migrated, abs_path, display_path, false)
	if not bool(write_res.get("ok", false)):
		# The backup is safe and the original is untouched. The app can still open the migrated copy in memory.
		return {"ok": true, "project": migrated, "path": display_path, "abs_path": abs_path, "migrated": true, "migration_saved": false, "backup": backup_display, "recovery": false, "state": "migrated_in_memory", "message": "Older save migrated in memory. %s" % str(write_res.get("message", ""))}
	return {"ok": true, "project": migrated, "path": display_path, "abs_path": abs_path, "migrated": true, "migration_saved": true, "backup": backup_display, "recovery": false, "state": "migrated", "message": "Older save migrated to schema %d. Original kept at %s." % [CURRENT_SCHEMA, backup_display]}

# ---------------------------------------------------------------------------
# Normalization and migration
# ---------------------------------------------------------------------------

static func _normalize_v2(p: Dictionary) -> Dictionary:
	var out: Dictionary = p.duplicate(true)
	out["schema_version"] = CURRENT_SCHEMA
	if not (out.get("id") is String and str(out["id"]) != ""):
		out["id"] = GrowSchema.new_id("proj")
	if not (out.get("name") is String and str(out["name"]) != ""):
		out["name"] = "Untitled garden"
	# Brand is always G.R.O.W. User data is never touched by the rename.
	var old_brand = out.get("brand")
	if not (out.get("brand") is Dictionary) or str(out["brand"].get("app", "")) != GrowSchema.BRAND:
		out["brand"] = {"app": GrowSchema.BRAND, "subtitle": GrowSchema.SUBTITLE}
	elif str(out["brand"].get("subtitle", "")) == "":
		out["brand"]["subtitle"] = GrowSchema.SUBTITLE
	if old_brand is String and old_brand != GrowSchema.BRAND:
		if not (out.get("meta") is Dictionary):
			out["meta"] = {}
		out["meta"]["legacy_brand"] = old_brand
	elif old_brand is Dictionary and old_brand.has("app") and str(old_brand["app"]) != GrowSchema.BRAND:
		if not (out.get("meta") is Dictionary):
			out["meta"] = {}
		out["meta"]["legacy_brand"] = str(old_brand["app"])

	var template: Dictionary = GrowSchema.new_project(str(out.get("name", "Garden")))
	for key in ["region", "location", "settings", "meta"]:
		if not (out.get(key) is Dictionary):
			out[key] = template[key].duplicate(true)
		else:
			for sub in template[key].keys():
				if not out[key].has(sub):
					out[key][sub] = template[key][sub].duplicate(true) if (template[key][sub] is Dictionary or template[key][sub] is Array) else template[key][sub]
	# Region/location defaults from the Twin Cities pack; preserve existing values.
	for sub in template["region"].keys():
		if not out["region"].has(sub):
			out["region"][sub] = template["region"][sub]
	for sub in template["location"].keys():
		if not out["location"].has(sub):
			out["location"][sub] = template["location"][sub]
	# Climate-aware defaults for legacy Twin Cities projects.
	if str(out.get("region", {}).get("id", "")) == "mn_twin_cities":
		if not (out.get("location") is Dictionary):
			out["location"] = {}
		out["location"]["last_spring_frost_md"] = "04-23"
		out["location"]["first_fall_frost_md"] = "10-18"
		out["location"]["usda_zone"] = str(out.get("region", {}).get("hardiness_zone", "5a"))
		out["location"]["climate_source"] = "preset"
	if not (out.get("units") is String) or not ["imperial", "metric"].has(str(out.get("units", ""))):
		out["units"] = "imperial"
	if not _is_num(out.get("planning_year")):
		out["planning_year"] = int(GrowDates.parse_date(GrowDates.today_iso())["year"])
	else:
		out["planning_year"] = _to_int(out["planning_year"])
	out["is_sample"] = bool(out.get("is_sample", false))
	for key in ["beds", "hardscape", "plant_instances", "plant_overrides", "observations", "photos", "provenance"]:
		if not (out.get(key) is Array):
			out[key] = []
	if not (out.get("task_states") is Dictionary):
		out["task_states"] = {}
	if not out.has("weather_cache"):
		out["weather_cache"] = null
	# Schema 3 collections.
	for key in ["journal_entries", "seed_vault", "custom_plants", "season_history"]:
		if not (out.get(key) is Array):
			out[key] = []
	if not (out.get("worklist_state") is Dictionary):
		out["worklist_state"] = {"completed_ids": {}, "snoozed_until": {}, "custom_tasks": []}
	else:
		if not (out["worklist_state"].get("completed_ids") is Dictionary):
			out["worklist_state"]["completed_ids"] = {}
		if not (out["worklist_state"].get("snoozed_until") is Dictionary):
			out["worklist_state"]["snoozed_until"] = {}
		if not (out["worklist_state"].get("custom_tasks") is Array):
			out["worklist_state"]["custom_tasks"] = []
	if not (out.get("plan_environment") is Dictionary):
		out["plan_environment"] = {"north_angle_deg": 0.0, "shade_obstacles": [], "drip_zones": []}
	else:
		if not out["plan_environment"].has("north_angle_deg"):
			out["plan_environment"]["north_angle_deg"] = 0.0
		if not (out["plan_environment"].get("shade_obstacles") is Array):
			out["plan_environment"]["shade_obstacles"] = []
		if not (out["plan_environment"].get("drip_zones") is Array):
			out["plan_environment"]["drip_zones"] = []
	if not (out.get("preferences") is Dictionary):
		out["preferences"] = {"theme_id": "daylight", "units": "imperial"}
	else:
		if not out["preferences"].has("theme_id"):
			out["preferences"]["theme_id"] = "daylight"
		if not out["preferences"].has("units"):
			out["preferences"]["units"] = str(out.get("units", "imperial"))
	var now := _now()
	if not out["meta"].has("created_at"):
		out["meta"]["created_at"] = now
	if not out["meta"].has("updated_at"):
		out["meta"]["updated_at"] = now
	if not out["meta"].has("app_version"):
		out["meta"]["app_version"] = GrowSchema.APP_VERSION
	if not _is_num(out["meta"].get("original_schema")):
		out["meta"]["original_schema"] = CURRENT_SCHEMA
	else:
		out["meta"]["original_schema"] = _to_int(out["meta"]["original_schema"])
	if not (out["meta"].get("migration_notes") is Array):
		out["meta"]["migration_notes"] = []
	# Defaults for partially written v2 records. Unknown fields stay exactly where they were.
	for b in out["beds"]:
		if not (b is Dictionary):
			continue
		if not b.has("kind"):
			b["kind"] = "raised_bed"
		if not _is_num(b.get("height_m")):
			b["height_m"] = 0.35 if str(b.get("kind", "")) == "raised_bed" else 0.06
		if not _is_num(b.get("rotation_deg")):
			b["rotation_deg"] = 0.0
		if not b.has("material"):
			b["material"] = "cedar" if str(b.get("kind", "")) == "raised_bed" else "soil_mulch"
		if not b.has("notes"):
			b["notes"] = ""
		if not b.has("snap"):
			b["snap"] = true
	for h in out["hardscape"]:
		if not (h is Dictionary):
			continue
		if not _is_num(h.get("height_m")):
			h["height_m"] = 0.08
		if not _is_num(h.get("rotation_deg")):
			h["rotation_deg"] = 0.0
		if not h.has("material"):
			h["material"] = "cedar" if str(h.get("type", "")) in ["fence", "trellis"] else str(h.get("type", "path"))
		if not h.has("notes"):
			h["notes"] = ""
		if not h.has("snap"):
			h["snap"] = true
	for inst in out["plant_instances"]:
		if not (inst is Dictionary):
			continue
		if not inst.has("status"):
			inst["status"] = "planned"
		if not _is_num(inst.get("planted_year")):
			inst["planted_year"] = int(out.get("planning_year", int(GrowDates.parse_date(GrowDates.today_iso())["year"])))
		else:
			inst["planted_year"] = _to_int(inst["planted_year"])
		if not inst.has("label"):
			inst["label"] = ""
		if not inst.has("added_via"):
			inst["added_via"] = "legacy_migration"
		if not inst.has("created_at"):
			inst["created_at"] = now
		if not inst.has("updated_at"):
			inst["updated_at"] = now
	for obs in out["observations"]:
		if not (obs is Dictionary):
			continue
		if not obs.has("kind") or not GrowSchema.OBSERVATION_KINDS.has(str(obs["kind"])):
			obs["kind"] = _map_observation_kind(str(obs.get("kind", "note")))
		if not obs.has("original_unit"):
			obs["original_unit"] = "none"
		if not obs.has("original_value"):
			obs["original_value"] = {}
		if not (obs.get("photo_ids") is Array):
			obs["photo_ids"] = []
		if not obs.has("note"):
			obs["note"] = ""
		if not obs.has("garden_object_id"):
			obs["garden_object_id"] = ""
		if not obs.has("plant_instance_id"):
			obs["plant_instance_id"] = ""
		if not obs.has("plant_id"):
			obs["plant_id"] = ""
		if not obs.has("supersedes"):
			obs["supersedes"] = null
		if not obs.has("superseded_by"):
			obs["superseded_by"] = null
		if obs.has("observed_at") and not obs.has("observed_at_utc"):
			obs["observed_at_utc"] = GrowDates.parse_iso_to_utc(str(obs["observed_at"]))
		if not obs.has("observed_at"):
			obs["observed_at"] = now
		if not obs.has("created_at"):
			obs["created_at"] = now
		if not obs.has("updated_at"):
			obs["updated_at"] = obs.get("created_at", now)
	return out

static func _map_observation_kind(kind: String) -> String:
	match kind.to_lower():
		"sowing", "seeding", "seed", "sowed":
			return "sow"
		"first_bloom", "bloom", "flowering", "first_flower":
			return "first_bloom"
		"planted", "plant_out", "transplanted":
			return "transplant"
		"picked", "harvested":
			return "harvest"
		"freeze", "first_frost":
			return "frost"
		"soil_test", "soil_temperature", "soil_moisture":
			return "soil"
		_:
			return "note"

static func _migrate_v1(raw: Dictionary) -> Dictionary:
	## Migrates schema 1 saves, including old development-name saves written by Rootglass/Plotcraft-era
	## builds. Starts from a deep copy so unknown fields survive. Does not touch the source file.
	var out: Dictionary = raw.duplicate(true)
	var now := _now()
	var notes: Array = []
	var legacy_brand := ""
	if out.get("brand") is Dictionary:
		legacy_brand = str(out["brand"].get("app", ""))
	elif out.get("brand") != null:
		legacy_brand = str(out["brand"])
	if legacy_brand == "":
		legacy_brand = str(_first(out, ["app", "legacy_app", "product"], ""))
	if legacy_brand != "" and legacy_brand != GrowSchema.BRAND:
		notes.append("Migrated from schema 1 (%s) to G.R.O.W. schema %d; user garden data was preserved." % [legacy_brand, CURRENT_SCHEMA])
	else:
		notes.append("Migrated from schema 1 to G.R.O.W. schema %d; user garden data was preserved." % CURRENT_SCHEMA)

	var template: Dictionary = GrowSchema.new_project(_as_text(_first(out, ["name", "title"], "Migrated garden")))
	for key in template.keys():
		if not out.has(key):
			out[key] = template[key].duplicate(true) if (template[key] is Dictionary or template[key] is Array) else template[key]
	for key in ["region", "location", "settings", "meta"]:
		if not (out.get(key) is Dictionary):
			out[key] = template[key].duplicate(true)
		else:
			for sub in template[key].keys():
				if not out[key].has(sub):
					out[key][sub] = template[key][sub].duplicate(true) if (template[key][sub] is Dictionary or template[key][sub] is Array) else template[key][sub]
	out["schema_version"] = CURRENT_SCHEMA
	out["brand"] = {"app": GrowSchema.BRAND, "subtitle": GrowSchema.SUBTITLE}
	if legacy_brand != "":
		out["meta"]["legacy_brand"] = legacy_brand
	if str(out.get("id", "")) == "":
		out["id"] = GrowSchema.new_id("proj")
	out["name"] = _as_text(_first(out, ["name", "title"], "Migrated garden"))
	out["is_sample"] = bool(out.get("is_sample", false))
	if not ["imperial", "metric"].has(str(out.get("units", ""))):
		out["units"] = "imperial"
	var planning_year := _to_int(_first(out, ["planning_year", "year"], int(GrowDates.parse_date(GrowDates.today_iso())["year"])), int(GrowDates.parse_date(GrowDates.today_iso())["year"]))
	out["planning_year"] = planning_year

	var layout: Dictionary = out.get("layout") if out.get("layout") is Dictionary else {}
	# --- Beds.
	var raw_beds: Array = []
	if out.get("beds") is Array and out["beds"].size() > 0:
		raw_beds = out["beds"]
	elif layout.get("beds") is Array:
		raw_beds = layout["beds"]
	var beds: Array = []
	var bed_ids: Dictionary = {}
	for i in raw_beds.size():
		var rb = raw_beds[i]
		if not (rb is Dictionary):
			continue
		var b: Dictionary = rb.duplicate(true)
		if str(b.get("id", "")) == "":
			b["id"] = "bed_legacy_%02d" % (i + 1)
		b["id"] = str(b["id"])
		b["name"] = _as_text(_first(b, ["name", "title", "label"], "Migrated bed %d" % (i + 1)))
		b["kind"] = str(_first(b, ["kind", "bed_type"], "raised_bed"))
		if not GrowSchema.BED_KINDS.has(b["kind"]):
			b["kind"] = "raised_bed"
		b["x"] = _to_float(_first(b, ["x", "cx", "center_x"], 0.0))
		b["z"] = _to_float(_first(b, ["z", "cz", "center_z"], 0.0))
		b["width_m"] = _to_float(_first(b, ["width_m", "width", "w"], 2.4), 2.4)
		b["depth_m"] = _to_float(_first(b, ["depth_m", "depth", "d", "length_m"], 1.2), 1.2)
		b["height_m"] = _to_float(_first(b, ["height_m", "height"], 0.35 if b["kind"] == "raised_bed" else 0.06))
		b["rotation_deg"] = _to_float(_first(b, ["rotation_deg", "rotation", "angle_deg"], 0.0))
		if not b.has("material"):
			b["material"] = "cedar" if b["kind"] == "raised_bed" else "soil_mulch"
		if not b.has("notes"):
			b["notes"] = _as_text(b.get("description", ""))
		if not b.has("snap"):
			b["snap"] = true
		beds.append(b)
		bed_ids[b["id"]] = true
	out["beds"] = beds

	# --- Hardscape: new key or old layout groups (paths, patios, fences, trellises, hardscape).
	var hardscape: Array = []
	var hard_ids: Dictionary = {}
	var groups := [["path", "paths"], ["patio", "patios"], ["fence", "fences"], ["trellis", "trellises"]]
	if out.get("hardscape") is Array and out["hardscape"].size() > 0:
		for j in out["hardscape"].size():
			var rh = out["hardscape"][j]
			if rh is Dictionary:
				var hcopy: Dictionary = rh.duplicate(true)
				hcopy["id"] = str(_first(hcopy, ["id", "legacy_id"], "hard_legacy_%02d" % (j + 1)))
				hcopy["type"] = str(_first(hcopy, ["type", "kind"], "path"))
				hardscape.append(hcopy)
				hard_ids[hcopy["id"]] = true
	else:
		var counter := 0
		for grp in groups:
			var typ: String = grp[0]
			var arr = layout.get(grp[1], [])
			if not (arr is Array):
				continue
			for raw_item in arr:
				if not (raw_item is Dictionary):
					continue
				counter += 1
				var h: Dictionary = raw_item.duplicate(true)
				var hid := str(_first(h, ["id", "legacy_id"], "hard_legacy_%02d" % counter))
				if bed_ids.has(hid) or hard_ids.has(hid):
					hid = "hard_legacy_%02d" % counter
				h["id"] = hid
				h["type"] = typ
				h["name"] = _as_text(_first(h, ["name", "title", "label"], "%s %d" % [typ.capitalize(), counter]))
				h["x"] = _to_float(_first(h, ["x", "cx", "center_x"], 0.0))
				h["z"] = _to_float(_first(h, ["z", "cz", "center_z"], 0.0))
				h["width_m"] = _to_float(_first(h, ["width_m", "width", "w", "length_m"], 0.9 if typ == "path" else 2.0), 1.0)
				h["depth_m"] = _to_float(_first(h, ["depth_m", "depth", "d", "thickness_m"], 0.12 if typ in ["fence", "trellis"] else 0.9), 0.9)
				h["height_m"] = _to_float(_first(h, ["height_m", "height"], 2.0 if typ == "trellis" else (1.85 if typ == "fence" else 0.05)))
				h["rotation_deg"] = _to_float(_first(h, ["rotation_deg", "rotation", "angle_deg"], 0.0))
				if not h.has("material"):
					h["material"] = "cedar" if typ in ["fence", "trellis"] else str(typ)
				if not h.has("notes"):
					h["notes"] = _as_text(h.get("description", ""))
				if not h.has("snap"):
					h["snap"] = true
				hardscape.append(h)
				hard_ids[hid] = true
	out["hardscape"] = hardscape

	# --- Plantings.
	var raw_instances: Array = []
	if out.get("plant_instances") is Array and out["plant_instances"].size() > 0:
		raw_instances = out["plant_instances"]
	elif out.get("plantings") is Array:
		raw_instances = out["plantings"]
	var beds_by_id: Dictionary = {}
	for b in beds:
		beds_by_id[str(b["id"])] = b
	var instances: Array = []
	var seen_inst: Dictionary = {}
	for i in raw_instances.size():
		var ri = raw_instances[i]
		if not (ri is Dictionary):
			continue
		var inst: Dictionary = ri.duplicate(true)
		if str(inst.get("id", "")) == "":
			inst["id"] = "inst_legacy_%02d" % (i + 1)
		inst["id"] = str(inst["id"])
		if seen_inst.has(inst["id"]):
			inst["id"] = "%s_%d" % [inst["id"], i + 1]
		seen_inst[inst["id"]] = true
		inst["plant_id"] = _as_text(_first(inst, ["plant_id", "crop_id", "crop", "species_id"], ""))
		inst["bed_id"] = str(_first(inst, ["bed_id", "bed", "bed_ref"], ""))
		var bed_obj: Dictionary = beds_by_id.get(inst["bed_id"], {})
		if inst.has("offset_x") or inst.has("offset_z"):
			inst["x"] = _to_float(bed_obj.get("x", 0.0)) + _to_float(inst.get("offset_x", 0.0))
			inst["z"] = _to_float(bed_obj.get("z", 0.0)) + _to_float(inst.get("offset_z", 0.0))
			inst.erase("offset_x")
			inst.erase("offset_z")
		else:
			inst["x"] = _to_float(_first(inst, ["x", "pos_x"], 0.0))
			inst["z"] = _to_float(_first(inst, ["z", "pos_z"], 0.0))
		inst["planted_year"] = _to_int(_first(inst, ["planted_year", "year"], planning_year), planning_year)
		inst["status"] = str(_first(inst, ["status"], "established" if inst.get("added_via", "") == "" and _to_int(inst["planted_year"], planning_year) < planning_year else "planned"))
		if not inst.has("label"):
			inst["label"] = _as_text(inst.get("nickname", ""))
		if not inst.has("added_via"):
			inst["added_via"] = "legacy_migration"
		if not inst.has("created_at"):
			inst["created_at"] = now
		if not inst.has("updated_at"):
			inst["updated_at"] = now
		instances.append(inst)
	out["plant_instances"] = instances
	if raw_instances.size() > 0 and raw_instances != out.get("plant_instances", []):
		pass
	# The old key is intentionally kept alongside the new one so no legacy field is lost.

	# --- Journal.
	var raw_journal: Array = []
	if out.get("observations") is Array and out["observations"].size() > 0:
		raw_journal = out["observations"]
	elif out.get("journal") is Array:
		raw_journal = out["journal"]
	var observations: Array = []
	for i in raw_journal.size():
		var ro = raw_journal[i]
		if not (ro is Dictionary):
			continue
		var o: Dictionary = ro.duplicate(true)
		if str(o.get("id", "")) == "":
			o["id"] = "obs_legacy_%02d" % (i + 1)
		o["kind"] = _map_observation_kind(str(_first(o, ["kind", "type", "event"], "note")))
		o["plant_instance_id"] = str(_first(o, ["plant_instance_id", "instance", "instance_id", "planting_id"], ""))
		o["garden_object_id"] = str(_first(o, ["garden_object_id", "garden_object", "bed_id", "bed"], ""))
		if o["garden_object_id"] == "" and o["plant_instance_id"] != "":
			for inst in instances:
				if str(inst.get("id", "")) == o["plant_instance_id"]:
					o["garden_object_id"] = str(inst.get("bed_id", ""))
					if str(o.get("plant_id", "")) == "":
						o["plant_id"] = str(inst.get("plant_id", ""))
					break
		if not o.has("plant_id"):
			o["plant_id"] = ""
		var at := _as_text(_first(o, ["observed_at", "at", "timestamp"], ""))
		if at == "":
			var d := _as_text(_first(o, ["date", "observed_on"], GrowDates.today_iso()))
			var tm := _as_text(_first(o, ["time"], "12:00"))
			if tm.length() == 5:
				tm = tm + ":00"
			at = "%sT%s%s" % [d, tm, _local_offset_suffix()]
		o["observed_at"] = at
		o["observed_at_utc"] = _to_int(o.get("observed_at_utc", 0)) if _is_num(o.get("observed_at_utc")) else GrowDates.parse_iso_to_utc(at)
		if not o.has("original_value"):
			var val = _first(o, ["value", "reading", "measurement"], null)
			o["original_value"] = {"number": val, "text": _as_text(o.get("value_text", "")), "low": o.get("low"), "high": o.get("high")}
		elif not (o["original_value"] is Dictionary):
			o["original_value"] = {"number": o["original_value"], "text": "", "low": null, "high": null}
		o["original_unit"] = _as_text(_first(o, ["original_unit", "units", "unit"], "none"))
		o["note"] = _as_text(_first(o, ["note", "text", "body"], ""))
		o["photo_ids"] = o["photo_ids"] if o.get("photo_ids") is Array else []
		if not o.has("linked_label"):
			o["linked_label"] = ""
		if not o.has("supersedes"):
			o["supersedes"] = null
		if not o.has("superseded_by"):
			o["superseded_by"] = null
		if not o.has("created_at"):
			o["created_at"] = now
		if not o.has("updated_at"):
			o["updated_at"] = now
		observations.append(o)
	out["observations"] = observations

	# --- Other maps.
	if out.get("weather_overrides") != null and out.get("weather_cache") == null:
		out["weather_cache"] = out["weather_overrides"]
	if not out.has("weather_cache"):
		out["weather_cache"] = null
	if out.get("overrides") is Array and (not out.get("plant_overrides") is Array or out["plant_overrides"].is_empty()):
		out["plant_overrides"] = out["overrides"].duplicate(true)
	if not (out.get("plant_overrides") is Array):
		out["plant_overrides"] = []
	if out.get("tasks") is Dictionary and (not out.get("task_states") is Dictionary or out["task_states"].is_empty()):
		out["task_states"] = out["tasks"].duplicate(true)
	if not (out.get("task_states") is Dictionary):
		out["task_states"] = {}
	if not (out.get("photos") is Array):
		out["photos"] = []
	if not (out.get("provenance") is Array):
		out["provenance"] = []
	if not (out.get("settings") is Dictionary):
		out["settings"] = {"sun_shade_modeled_only": true, "offsite_objects": "not modeled"}
	else:
		if not out["settings"].has("sun_shade_modeled_only"):
			out["settings"]["sun_shade_modeled_only"] = true
		if not out["settings"].has("offsite_objects"):
			out["settings"]["offsite_objects"] = "not modeled"
	out["meta"]["original_schema"] = 1
	if not (out["meta"].get("migration_notes") is Array):
		out["meta"]["migration_notes"] = []
	for note in notes:
		if not out["meta"]["migration_notes"].has(note):
			out["meta"]["migration_notes"].append(note)
	out["meta"]["updated_at"] = now
	if not out["meta"].has("created_at"):
		out["meta"]["created_at"] = now
	if not out["meta"].has("app_version"):
		out["meta"]["app_version"] = GrowSchema.APP_VERSION
	# Older top-level keys (layout, plantings, journal, weather_overrides, legacy_extra, ...) stay.
	return _normalize_v2(out)

static func _local_offset_suffix() -> String:
	var offset_min := int(Time.get_time_zone_from_system().get("bias", 0))
	var sign_str := "+" if offset_min >= 0 else "-"
	var abs_min: int = absi(offset_min)
	return "%s%02d:%02d" % [sign_str, int(abs_min / 60), abs_min % 60]

static func apply_offsets_to_project(p: Dictionary) -> Dictionary:
	## Moves pre-v2 layout beds' plantings when legacy files stored bed-relative offsets only.
	## Kept as a public helper for callers that migrate without going through load_path.
	return _migrate_v1(p.duplicate(true))
