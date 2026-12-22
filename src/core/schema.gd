extends RefCounted
class_name GrowSchema
## G.R.O.W. shared data contract helpers. See docs/CONTRACTS.md.
## One GardenProject dictionary is the only planting truth. Views and engines never own copies.

const BRAND := "G.R.O.W."
const SUBTITLE := "Garden Resource and Organization Workspace"
const SLUG := "grow-garden"
const APP_VERSION := "0.2.0"
const SCHEMA_VERSION := 3
const REGION_ID := "dallas_ga"

const TASK_KINDS := ["start_indoors", "harden_off", "transplant", "direct_sow", "succession_sow", "harvest", "care", "bloom"]
const OBSERVATION_KINDS := ["sow", "transplant", "first_bloom", "harvest", "frost", "soil", "note"]
const JOURNAL_CATEGORIES := ["observation", "harvest", "germination", "pest_disease", "amendment"]
const THEME_IDS := ["dark", "daylight"]
const SEED_UNITS := ["count", "g", "oz", "lb", "kg"]
const EVIDENCE_KINDS := ["forecast", "historical_estimate", "growing_guide", "user_plan", "observation", "model"]
const HARDSCAPE_TYPES := ["path", "patio", "fence", "trellis"]
const BED_KINDS := ["raised_bed", "border", "ground_bed"]

const TASK_KIND_LABELS := {
	"start_indoors": "Start indoors",
	"harden_off": "Harden off",
	"transplant": "Transplant",
	"direct_sow": "Direct sow",
	"succession_sow": "Succession sow",
	"harvest": "Harvest",
	"care": "Care",
	"bloom": "Bloom window",
}

const EVIDENCE_LABELS := {
	"forecast": "Forecast",
	"historical_estimate": "Historical estimate",
	"growing_guide": "Growing guide",
	"user_plan": "User plan",
	"observation": "Observation",
	"model": "Model estimate",
}

const OBSERVATION_LABELS := {
	"sow": "Sowing",
	"transplant": "Transplant",
	"first_bloom": "First bloom",
	"harvest": "Harvest",
	"frost": "Frost",
	"soil": "Soil reading",
	"note": "Garden note",
}

static var _id_counter: int = 0

static func new_id(prefix: String) -> String:
	_id_counter += 1
	var stamp := int(Time.get_unix_time_from_system() * 1000.0)
	return "%s_%d_%d_%04d" % [prefix, stamp, Time.get_ticks_usec() % 100000, _id_counter % 10000]

static func evidence_label(kind: String) -> String:
	return str(EVIDENCE_LABELS.get(kind, kind.capitalize()))

static func task_kind_label(kind: String) -> String:
	return str(TASK_KIND_LABELS.get(kind, kind.capitalize()))

static func observation_label(kind: String) -> String:
	return str(OBSERVATION_LABELS.get(kind, kind.capitalize()))

static func new_project(project_name: String = "Untitled garden") -> Dictionary:
	var now := GrowDates.now_local_iso()
	return {
		"schema_version": SCHEMA_VERSION,
		"id": new_id("proj"),
		"name": project_name,
		"is_sample": false,
		"brand": {"app": BRAND, "subtitle": SUBTITLE},
		"region": {
			"id": REGION_ID, "label": "Dallas, Georgia, US (Paulding County)", "hardiness_zone": "8a",
			"latitude": 33.9237, "longitude": -84.8408, "timezone": "America/New_York", "units_default": "imperial",
			"admin1": "Georgia", "country_code": "US",
		},
		"location": {
			"mode": "demo", "label": "Dallas, Georgia, US (Paulding County)",
			"latitude": 33.9237, "longitude": -84.8408,
			"timezone": "America/New_York",
			"usda_zone": "8a",
			"last_spring_frost_md": "04-10",
			"first_fall_frost_md": "11-05",
			"climate_source": "preset",
			"user_overrides": null,
			"manual_freeze_baseline": null,
		},
		"units": "imperial",
		"planning_year": int(GrowDates.parse_date(GrowDates.today_iso())["year"]),
		"beds": [],
		"hardscape": [],
		"plant_instances": [],
		"plant_overrides": [],
		"task_states": {},
		"observations": [],
		"photos": [],
		"journal_entries": [],
		"seed_vault": [],
		"custom_plants": [],
		"season_history": [],
		"worklist_state": {"completed_ids": {}, "snoozed_until": {}, "custom_tasks": []},
		"plan_environment": {"north_angle_deg": 0.0, "shade_obstacles": [], "drip_zones": []},
		"preferences": {"theme_id": "daylight", "units": "imperial"},
		"weather_cache": null,
		"provenance": [],
		"settings": {"sun_shade_modeled_only": true, "offsite_objects": "not modeled"},
		"meta": {
			"created_at": now, "updated_at": now, "app_version": APP_VERSION,
			"original_schema": SCHEMA_VERSION, "migration_notes": [],
		},
	}

static func all_objects(project: Dictionary) -> Array:
	var out: Array = []
	for b in project.get("beds", []):
		out.append(b)
	for h in project.get("hardscape", []):
		out.append(h)
	return out

static func find_bed(project: Dictionary, id: String) -> Dictionary:
	for b in project.get("beds", []):
		if str(b.get("id", "")) == id:
			return b
	return {}

static func find_hardscape(project: Dictionary, id: String) -> Dictionary:
	for h in project.get("hardscape", []):
		if str(h.get("id", "")) == id:
			return h
	return {}

static func find_object(project: Dictionary, id: String) -> Dictionary:
	## Returns {"object": Dictionary, "kind": "bed"|"hardscape"} or {}.
	var b := find_bed(project, id)
	if not b.is_empty():
		return {"object": b, "kind": "bed"}
	var h := find_hardscape(project, id)
	if not h.is_empty():
		return {"object": h, "kind": "hardscape"}
	return {}

static func find_instance(project: Dictionary, id: String) -> Dictionary:
	for inst in project.get("plant_instances", []):
		if str(inst.get("id", "")) == id:
			return inst
	return {}

static func find_observation(project: Dictionary, id: String) -> Dictionary:
	for obs in project.get("observations", []):
		if str(obs.get("id", "")) == id:
			return obs
	return {}

static func find_photo(project: Dictionary, id: String) -> Dictionary:
	for photo in project.get("photos", []):
		if str(photo.get("id", "")) == id:
			return photo
	return {}

static func find_journal_entry(project: Dictionary, id: String) -> Dictionary:
	for je in project.get("journal_entries", []):
		if str(je.get("id", "")) == id:
			return je
	return {}

static func find_seed_vault_item(project: Dictionary, id: String) -> Dictionary:
	for sv in project.get("seed_vault", []):
		if str(sv.get("id", "")) == id:
			return sv
	return {}

static func find_custom_plant(project: Dictionary, id: String) -> Dictionary:
	for cp in project.get("custom_plants", []):
		if str(cp.get("id", "")) == id:
			return cp
	return {}

static func find_custom_plant_in_pack(project: Dictionary, pack: Dictionary, id: String) -> Dictionary:
	var cp := find_custom_plant(project, id)
	if not cp.is_empty():
		return cp
	return GrowSchema.find_plant_def(pack, id)

static func find_plant_def(pack: Dictionary, plant_id: String) -> Dictionary:
	for plant in pack.get("plants", []):
		if str(plant.get("id", "")) == plant_id:
			return plant
	return {}

static func find_source(pack: Dictionary, region: Dictionary, source_id: String) -> Dictionary:
	for s in pack.get("sources", []):
		if str(s.get("id", "")) == source_id:
			return s
	for s in region.get("sources", []):
		if str(s.get("id", "")) == source_id:
			return s
	return {}

static func make_plant_instance(plant_id: String, bed_id: String, x: float, z: float, planted_year: int, extras: Dictionary = {}) -> Dictionary:
	var now := GrowDates.now_local_iso()
	var inst := {
		"id": new_id("inst"),
		"plant_id": plant_id,
		"bed_id": bed_id,
		"x": snappedf(x, 0.01),
		"z": snappedf(z, 0.01),
		"planted_year": planted_year,
		"status": "planned",
		"label": "",
		"added_via": "user",
		"created_at": now,
		"updated_at": now,
	}
	for k in extras.keys():
		inst[k] = extras[k]
	return inst

static func find_object_display(project: Dictionary, id: String, pack: Dictionary = {}) -> Dictionary:
	## Resolves any physical object or instance to a display name and kind. Empty when missing.
	var inst := find_instance(project, id)
	if not inst.is_empty():
		var pdef := find_plant_def(pack, str(inst.get("plant_id", "")))
		var bed := find_bed(project, str(inst.get("bed_id", "")))
		var cname := str(pdef.get("common_name", inst.get("plant_id", "Plant")))
		var cultivar := str(pdef.get("cultivar", "")) if pdef.get("cultivar") != null else ""
		var nm := cname + ((" ‘" + cultivar + "’") if cultivar != "" else "")
		return {"id": id, "kind": "plant_instance", "label": nm, "detail": str(bed.get("name", "Missing bed")), "object": inst}
	var hit := find_object(project, id)
	if not hit.is_empty():
		var obj: Dictionary = hit["object"]
		return {"id": id, "kind": str(hit["kind"]), "label": str(obj.get("name", id)), "detail": str(obj.get("kind", obj.get("type", ""))).capitalize(), "object": obj}
	return {}

static func count_instances_in_bed(project: Dictionary, bed_id: String) -> int:
	var n := 0
	for inst in project.get("plant_instances", []):
		if str(inst.get("bed_id", "")) == bed_id:
			n += 1
	return n

static func pack_source(pack: Dictionary, source_id: String) -> Dictionary:
	for s in pack.get("sources", []):
		if str(s.get("id", "")) == source_id:
			return s
	return {}

static func observation_to_iso_from_date(date_iso: String, time_hhmm: String = "12:00") -> Dictionary:
	## Builds a timestamp with the local timezone bias for date-only journal entry fallbacks.
	var offset_min := int(Time.get_time_zone_from_system().get("bias", 0))
	var sign_str := "+" if offset_min >= 0 else "-"
	var abs_min: int = absi(offset_min)
	var stamp := "%sT%s:00%s%02d:%02d" % [date_iso, time_hhmm, sign_str, int(abs_min / 60), abs_min % 60]
	return {"observed_at": stamp, "observed_at_utc": GrowDates.parse_iso_to_utc(stamp)}
