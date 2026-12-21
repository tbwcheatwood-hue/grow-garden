extends RefCounted
class_name GrowSample
## Builds the original labeled sample backyard for the Twin Cities regional pack.
## The bundled copy lives at res://projects/sample-backyard.grow.json.
## Yard coordinates: 12 m (east-west) x 9 m (north-south). +X east, +Z south. North is -Z.

const CREATED_AT := "2026-12-20T12:00:00-06:00"

static func _inst(id: String, plant_id: String, bed_id: String, x: float, z: float, planted_year: int, status: String, extras: Dictionary = {}) -> Dictionary:
	var inst := {
		"id": id, "plant_id": plant_id, "bed_id": bed_id,
		"x": x, "z": z, "planted_year": planted_year, "status": status,
		"label": "", "added_via": "sample", "created_at": CREATED_AT, "updated_at": CREATED_AT,
	}
	for k in extras.keys():
		inst[k] = extras[k]
	return inst

static func _obs(id: String, kind: String, inst_id: String, plant_id: String, at: String, note: String, value = {}, unit: String = "none") -> Dictionary:
	return {
		"id": id, "kind": kind, "garden_object_id": "bed_front_border", "plant_instance_id": inst_id, "plant_id": plant_id,
		"linked_label": "", "observed_at": at, "observed_at_utc": GrowDates.parse_iso_to_utc(at),
		"original_value": value, "original_unit": unit, "note": note, "photo_ids": [],
		"created_at": CREATED_AT, "updated_at": CREATED_AT, "supersedes": null, "superseded_by": null,
	}

static func build() -> Dictionary:
	var p: Dictionary = GrowSchema.new_project("Sample Backyard — Twin Cities")
	p["id"] = "proj_sample_twincities"
	p["is_sample"] = true
	p["planning_year"] = 2027
	p["provenance"] = [
		{"kind": "model", "authority": "G.R.O.W. sample", "title": "Original sample backyard", "url": "", "coverage": "Twin Cities metro, Minnesota", "assumptions": ["A 12 m x 9 m yard designed for this app. It is not a survey of a real property."]},
		{"kind": "historical_estimate", "authority": "NOAA NCEI U.S. Climate Normals 1991–2020", "title": "Annual/seasonal normals, station USW00014922", "url": "https://www.ncei.noaa.gov/data/normals-annualseasonal/1991-2020/access/USW00014922.csv", "coverage": "Minneapolis/St Paul AP, 1991–2020", "assumptions": ["Freeze statistics are historical probabilities, not forecasts."]},
	]

	p["beds"] = [
		{
			"id": "bed_1", "name": "Cedar Bed 1 · Kitchen", "kind": "raised_bed",
			"x": -3.4, "z": -2.5, "width_m": 2.6, "depth_m": 1.2, "height_m": 0.35, "rotation_deg": 0.0,
			"material": "cedar", "notes": "Two tomatoes, two sweet peppers and one basil. Soil sample logged May 2026.", "snap": true,
		},
		{
			"id": "bed_2", "name": "Cedar Bed 2 · Greens & Herbs", "kind": "raised_bed",
			"x": -3.4, "z": -0.4, "width_m": 2.6, "depth_m": 1.2, "height_m": 0.35, "rotation_deg": 0.0,
			"material": "cedar", "notes": "Bush beans, kale, lettuce and cilantro. No soil reading logged for this bed yet.", "snap": true,
		},
		{
			"id": "bed_front_border", "name": "Pollinator border · Front", "kind": "border",
			"x": -0.55, "z": 3.55, "width_m": 8.5, "depth_m": 1.15, "height_m": 0.06, "rotation_deg": 0.0,
			"material": "soil_mulch", "notes": "Mixed native pollinator border along the south fence. Open spot at the east end for one more perennial.", "snap": true,
		},
	]

	p["hardscape"] = [
		{
			"id": "hard_trellis", "type": "trellis", "name": "Cedar trellis behind Bed 1",
			"x": -3.4, "z": -3.35, "width_m": 2.6, "depth_m": 0.09, "height_m": 2.05, "rotation_deg": 0.0,
			"material": "cedar", "notes": "Open cedar lattice. Casts the long afternoon shadows across Bed 1.", "snap": true,
		},
		{
			"id": "hard_patio", "type": "patio", "name": "Flagstone patio",
			"x": 3.4, "z": -3.0, "width_m": 2.8, "depth_m": 2.0, "height_m": 0.08, "rotation_deg": 0.0,
			"material": "flagstone", "notes": "Small seating patio by the house. A chair and side table sit here.", "snap": true, "chairs": 2,
		},
		{
			"id": "hard_path", "type": "path", "name": "Gravel path",
			"x": 4.15, "z": 0.5, "width_m": 0.9, "depth_m": 5.0, "height_m": 0.035, "rotation_deg": 0.0,
			"material": "gravel", "notes": "Runs from the patio to the front border.", "snap": true,
		},
		{
			"id": "hard_fence_south", "type": "fence", "name": "South cedar privacy fence",
			"x": 0.0, "z": 4.35, "width_m": 11.2, "depth_m": 0.12, "height_m": 1.85, "rotation_deg": 0.0,
			"material": "cedar", "notes": "Board fence behind the pollinator border.", "snap": true,
		},
		{
			"id": "hard_fence_west", "type": "fence", "name": "West cedar fence",
			"x": -5.7, "z": 0.25, "width_m": 8.2, "depth_m": 0.12, "height_m": 1.85, "rotation_deg": 90.0,
			"material": "cedar", "notes": "Side fence.", "snap": true,
		},
		{
			"id": "hard_fence_east", "type": "fence", "name": "East cedar fence",
			"x": 5.7, "z": 0.25, "width_m": 8.2, "depth_m": 0.12, "height_m": 1.85, "rotation_deg": 90.0,
			"material": "cedar", "notes": "Side fence.", "snap": true,
		},
	]

	var instances: Array = [
		# Cedar Bed 1 — Kitchen.
		_inst("inst_tomato_1", "plant_tomato_early_girl", "bed_1", -4.2, -2.65, 2027, "planned"),
		_inst("inst_tomato_2", "plant_tomato_early_girl", "bed_1", -3.35, -2.65, 2027, "planned"),
		_inst("inst_pepper_1", "plant_pepper_california_wonder", "bed_1", -2.55, -2.62, 2027, "planned"),
		_inst("inst_pepper_2", "plant_pepper_california_wonder", "bed_1", -2.55, -2.14, 2027, "planned"),
		_inst("inst_basil_1", "plant_basil_genovese", "bed_1", -4.15, -2.12, 2027, "planned"),
		# Cedar Bed 2 — Greens & Herbs.
		_inst("inst_bean_1", "plant_bean_provider", "bed_2", -4.35, -0.7, 2027, "planned"),
		_inst("inst_bean_2", "plant_bean_provider", "bed_2", -3.8, -0.7, 2027, "planned"),
		_inst("inst_bean_3", "plant_bean_provider", "bed_2", -3.25, -0.7, 2027, "planned"),
		_inst("inst_kale_1", "plant_kale_winterbor", "bed_2", -2.55, -0.66, 2027, "planned"),
		_inst("inst_lettuce_1", "plant_lettuce_buttercrunch", "bed_2", -4.35, -0.05, 2027, "planned"),
		_inst("inst_lettuce_2", "plant_lettuce_buttercrunch", "bed_2", -3.85, -0.05, 2027, "planned"),
		_inst("inst_lettuce_3", "plant_lettuce_buttercrunch", "bed_2", -3.35, -0.05, 2027, "planned"),
		_inst("inst_cilantro_1", "plant_cilantro_slowbolt", "bed_2", -2.75, -0.1, 2027, "planned"),
		_inst("inst_cilantro_2", "plant_cilantro_slowbolt", "bed_2", -2.35, -0.1, 2027, "planned"),
		# Pollinator border — established in 2025, early and mid-season only.
		_inst("inst_border_baptisia_1", "plant_blue_false_indigo", "bed_front_border", -4.2, 3.55, 2025, "established"),
		_inst("inst_border_milkweed_1", "plant_butterfly_milkweed", "bed_front_border", -3.25, 3.55, 2025, "established"),
		_inst("inst_border_bergamot_1", "plant_wild_bergamot", "bed_front_border", -2.3, 3.55, 2025, "established"),
		_inst("inst_border_rudbeckia_1", "plant_black_eyed_susan", "bed_front_border", -1.35, 3.55, 2025, "established"),
		_inst("inst_border_baptisia_2", "plant_blue_false_indigo", "bed_front_border", -0.4, 3.55, 2025, "established"),
		_inst("inst_border_milkweed_2", "plant_butterfly_milkweed", "bed_front_border", 0.55, 3.55, 2025, "established"),
		_inst("inst_border_bergamot_2", "plant_wild_bergamot", "bed_front_border", 1.5, 3.55, 2025, "established"),
		_inst("inst_border_dropseed_1", "plant_prairie_dropseed", "bed_front_border", 2.45, 3.55, 2025, "established"),
	]
	p["plant_instances"] = instances

	p["observations"] = [
		_obs("obs_2025_bergamot_bloom", "first_bloom", "inst_border_bergamot_1", "plant_wild_bergamot", "2025-07-13T09:10:00-05:00", "First wild bergamot flowers open on the east side of the plant.", {"number": 1, "text": "", "low": null, "high": null}, "count"),
		_obs("obs_2026_bergamot_bloom", "first_bloom", "inst_border_bergamot_1", "plant_wild_bergamot", "2026-07-14T08:40:00-05:00", "First wild bergamot flowers open. Same plant as 2025.", {"number": 1, "text": "", "low": null, "high": null}, "count"),
		_obs("obs_2025_rudbeckia_bloom", "first_bloom", "inst_border_rudbeckia_1", "plant_black_eyed_susan", "2025-07-09T10:00:00-05:00", "First black-eyed Susan open.", {"number": 1, "text": "", "low": null, "high": null}, "count"),
		_obs("obs_2026_rudbeckia_bloom", "first_bloom", "inst_border_rudbeckia_1", "plant_black_eyed_susan", "2026-07-10T09:30:00-05:00", "First black-eyed Susan open.", {"number": 1, "text": "", "low": null, "high": null}, "count"),
		{
			"id": "obs_2026_bed1_soil", "kind": "soil", "garden_object_id": "bed_1", "plant_instance_id": "", "plant_id": "",
			"linked_label": "Cedar Bed 1 · Kitchen", "observed_at": "2026-05-20T17:30:00-05:00", "observed_at_utc": GrowDates.parse_iso_to_utc("2026-05-20T17:30:00-05:00"),
			"original_value": {"number": 64, "text": "4 in depth, afternoon sun", "low": null, "high": null}, "original_unit": "F",
			"note": "Soil thermometer at 4 in depth. Recorded for the 2026 season, not this season.", "photo_ids": [],
			"created_at": CREATED_AT, "updated_at": CREATED_AT, "supersedes": null, "superseded_by": null,
		},
	]

	p["task_states"] = {}
	p["photos"] = []
	p["plant_overrides"] = []
	return p
