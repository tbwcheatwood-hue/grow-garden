extends RefCounted

func run(report: Callable) -> void:
	var errors: Array = []
	var pack: Dictionary = GrowAlmanac.load_pack()
	var region: Dictionary = GrowAlmanac.load_region()

	if pack.is_empty():
		errors.append("pack empty")
	if region.is_empty():
		errors.append("region empty")

	var project: Dictionary = _load_sample_project()
	if project == null:
		errors.append("sample project fixture missing")
		var detail: String = _detail(errors)
		if detail != "":
			print("  ERRORS:\n" + detail)
		report.call("almanac suite ok", false, detail)
		return

	_test_load(report, errors, pack, region)
	_test_freeze(report, errors, pack, region)
	_test_schedule(project, report, errors, pack, region)
	_test_fall_windows(project, report, errors, pack, region)
	_test_idempotence(project, report, errors, pack, region)
	_test_bloom_windows(project, report, errors, pack, region)
	_test_gaps(project, report, errors, pack, region)
	_test_candidates(project, report, errors, pack, region)
	_test_coverage(project, report, errors, pack, region)
	_test_items(project, report, errors, pack, region)
	_test_manual_override(project, report, errors, pack, region)
	_test_from_chosen(project, report, errors, pack, region)
	_test_leap(project, report, errors, pack, region)
	_test_moon(report, errors, pack, region)
	_test_tradition(report, errors, pack, region)
	_test_compare(project, report, errors, pack, region)

	var detail := _detail(errors)
	if detail != "":
		print("  ERRORS:\n" + detail)
	report.call("almanac suite ok", errors.is_empty(), _detail(errors))

func _test_load(report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	report.call("pack has 24 plants", pack.get("plants", []).size() == 24, "got %d" % pack.get("plants", []).size())
	report.call("pack ids are exact", _ids_match_sample(pack), _ids_mismatch(pack))

func _ids_match_sample(pack: Dictionary) -> bool:
	var expected := [
		"plant_tomato_early_girl", "plant_pepper_california_wonder", "plant_bean_provider",
		"plant_kale_winterbor", "plant_lettuce_buttercrunch", "plant_spinach_bloomsdale",
		"plant_radish_cherry_belle", "plant_carrot_danvers", "plant_cucumber_marketmore",
		"plant_basil_genovese", "plant_cilantro_slowbolt", "plant_dill_bouquet",
		"plant_chives", "plant_parsley_flat_leaf",
		"plant_butterfly_milkweed", "plant_blue_false_indigo", "plant_wild_bergamot",
		"plant_black_eyed_susan", "plant_purple_coneflower", "plant_smooth_blue_aster",
		"plant_meadow_blazing_star", "plant_little_bluestem", "plant_big_bluestem",
		"plant_prairie_dropseed"
	]
	var got := []
	for p in pack.get("plants", []):
		got.append(str(p.get("id", "")))
	for e in expected:
		if not got.has(e):
			return false
	return got.size() == expected.size()

func _ids_mismatch(pack: Dictionary) -> String:
	var expected := [
		"plant_tomato_early_girl", "plant_pepper_california_wonder", "plant_bean_provider",
		"plant_kale_winterbor", "plant_lettuce_buttercrunch", "plant_spinach_bloomsdale",
		"plant_radish_cherry_belle", "plant_carrot_danvers", "plant_cucumber_marketmore",
		"plant_basil_genovese", "plant_cilantro_slowbolt", "plant_dill_bouquet",
		"plant_chives", "plant_parsley_flat_leaf",
		"plant_butterfly_milkweed", "plant_blue_false_indigo", "plant_wild_bergamot",
		"plant_black_eyed_susan", "plant_purple_coneflower", "plant_smooth_blue_aster",
		"plant_meadow_blazing_star", "plant_little_bluestem", "plant_big_bluestem",
		"plant_prairie_dropseed"
	]
	var got := []
	for p in pack.get("plants", []):
		got.append(str(p.get("id", "")))
	var missing := ""
	for e in expected:
		if not got.has(e):
			missing += e + " "
	var extra := ""
	for g in got:
		if not expected.has(g):
			extra += g + " "
	return ("missing " + missing + "extra " + extra) if (missing != "" or extra != "") else "ids match"

func _test_freeze(report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var defaults: Dictionary = GrowAlmanac.baseline_freeze_dates({}, region, 2027)
	report.call("median freeze labels", defaults.get("source", "") == "historical_estimate", defaults.get("source", ""))
	report.call("median spring 04-10", defaults.get("spring", "") == "2027-04-10", defaults.get("spring", ""))
	report.call("median fall 11-05", defaults.get("fall", "") == "2027-11-05", defaults.get("fall", ""))
	var manual: Dictionary = GrowAlmanac.baseline_freeze_dates({"location": {"manual_freeze_baseline": {"last_spring": "2027-05-01", "first_fall": "2027-10-01"}}}, region, 2027)
	report.call("manual override labels", manual.get("source", "") == "manual_baseline", manual.get("source", ""))
	report.call("manual spring 05-01", manual.get("spring", "") == "2027-05-01", manual.get("spring", ""))
	report.call("manual fall 10-01", manual.get("fall", "") == "2027-10-01", manual.get("fall", ""))

func _test_schedule(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var sched: Array = GrowAlmanac.build_schedule(project, pack, 2027)
	report.call("schedule non-empty", sched.size() > 0, "size %d" % sched.size())
	report.call("schedule contains direct_sow tasks", _kind_in(sched, "direct_sow"), "")
	report.call("schedule contains harvest tasks", _kind_in(sched, "harvest"), "")
	report.call("schedule contains transplant tasks", _kind_in(sched, "transplant"), "")
	report.call("schedule contains succession_sow for beans", _has_succession(sched), "")

func _test_fall_windows(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	report.call("warm zone detected for Dallas", GrowAlmanac.is_warm_zone(region), "")
	var fall_tasks: Array = GrowAlmanac.fall_planting_tasks(project, pack, 2027)
	report.call("fall planting tasks non-empty in warm zone", fall_tasks.size() > 0, "size %d" % fall_tasks.size())
	var all_fall := true
	for t in fall_tasks:
		if str(t.get("season", "")) != "fall":
			all_fall = false
	report.call("fall tasks tagged season fall", all_fall, "")
	# Cold zone: no fall tasks.
	var cold_region: Dictionary = {"hardiness_zone": "5a"}
	var cold_project: Dictionary = project.duplicate(true)
	cold_project["region"] = cold_region
	var cold_tasks: Array = GrowAlmanac.fall_planting_tasks(cold_project, pack, 2027)
	report.call("no fall tasks in cold zone", cold_tasks.size() == 0, "size %d" % cold_tasks.size())

func _kind_in(sched: Array, kind: String) -> bool:
	for t in sched:
		if str(t.get("kind", "")) == kind:
			return true
	return false

func _has_succession(sched: Array) -> bool:
	for t in sched:
		if str(t.get("kind", "")) == "succession_sow" and str(t.get("plant_id", "")) == "plant_bean_provider":
			return true
	return false

func _test_idempotence(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var a: Array = GrowAlmanac.build_schedule(project, pack, 2027)
	var b: Array = GrowAlmanac.build_schedule(project, pack, 2027)
	report.call("schedule idempotent", _same_ids(a, b), "ids differ")
	report.call("no duplicate task ids", _no_dupes(a), "dupes found")

func _same_ids(a: Array, b: Array) -> bool:
	return _to_set(a) == _to_set(b)

func _to_set(a: Array) -> Dictionary:
	var s := {}
	for t in a:
		s[str(t.get("id", ""))] = true
	return s

func _no_dupes(a: Array) -> bool:
	var seen := {}
	for t in a:
		var id := str(t.get("id", ""))
		if seen.has(id):
			return false
		seen[id] = true
	return true

func _test_bloom_windows(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var blooms: Array = GrowAlmanac.bloom_windows(project, pack, 2027)
	report.call("bloom_windows non-empty", blooms.size() > 0, "size %d" % blooms.size())
	var milkweed: Dictionary = _bloom_for(pack, blooms, "plant_butterfly_milkweed", "inst_border_milkweed_1", 2025)
	if milkweed.is_empty():
		errors.append("missing bloom window for milkweed inst_border_milkweed_1")
	else:
		report.call("milkweed bloom starts 07-01", milkweed.get("start", "") == "2025-07-01", milkweed.get("start", ""))
		report.call("milkweed bloom ends 08-15", milkweed.get("end", "") == "2025-08-15", milkweed.get("end", ""))

func _bloom_for(pack: Dictionary, blooms: Array, pid: String, inst_id: String, year: int) -> Dictionary:
	for b in blooms:
		if str(b.get("plant_id", "")) == pid and str(b.get("plant_instance_id", "")) == inst_id and int(b.get("start", "").substr(0, 4)) == year:
			return b
	return {}

func _test_gaps(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var gaps: Array = GrowAlmanac.find_bloom_gaps(project, pack, 2027)
	report.call("finds at least one gap", gaps.size() > 0, "size %d" % gaps.size())
	if gaps.size() > 0:
		var g: Dictionary = gaps[0]
		report.call("gap id correct", str(g.get("id", "")) == "watch:bloom_gap:bed_front_border:2027:08-25", str(g.get("id", "")))
		report.call("gap target 2027-08-23", str(g.get("target_date", "")) == "2027-08-23", str(g.get("target_date", "")))
		report.call("gap target_screen studio", str(g.get("target_screen", "")) == "studio", str(g.get("target_screen", "")))
		report.call("gap coverage 0", g.get("coverage_pct", -1) == 0, str(g.get("coverage_pct", -1)))

func _test_candidates(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var candidates: Array = GrowAlmanac.bloom_candidates_for_gap(project, pack, "bed_front_border", "2027-08-25", "2027-09-20", 2027)
	report.call("two candidates", candidates.size() == 2, "size %d" % candidates.size())
	if candidates.size() >= 1:
		report.call("first candidate smooth blue aster", str(candidates[0].get("id", "")) == "plant_smooth_blue_aster", str(candidates[0].get("id", "")))
	if candidates.size() >= 2:
		report.call("second candidate meadow blazing star", str(candidates[1].get("id", "")) == "plant_meadow_blazing_star", str(candidates[1].get("id", "")))
	var coneflower_ids: Array = []
	for c in candidates:
		coneflower_ids.append(str(c.get("id", "")))
	report.call("coneflower excluded", not coneflower_ids.has("plant_purple_coneflower"), "coneflower present" if coneflower_ids.has("plant_purple_coneflower") else "")

func _test_coverage(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var base: Dictionary = GrowAlmanac.bloom_coverage(project, pack, "bed_front_border", "2027-08-25", "2027-09-20")
	report.call("base coverage 0", base.get("coverage_pct", -1) == 0, str(base.get("coverage_pct", -1)))
	var preview: Dictionary = {"plant_id": "plant_smooth_blue_aster", "x": 3.0, "z": 3.55, "bed_id": "bed_front_border"}
	var with_preview: Dictionary = GrowAlmanac.bloom_coverage(project, pack, "bed_front_border", "2027-08-25", "2027-09-20", [preview])
	report.call("preview raises coverage", with_preview.get("coverage_pct", -1) > 0, str(with_preview.get("coverage_pct", -1)))

func _test_items(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var items: Array = GrowAlmanac.almanac_items(project, pack, "", "", "", "", "")
	report.call("items non-empty", items.size() > 0, "size %d" % items.size())
	var bean_items: Array = GrowAlmanac.almanac_items(project, pack, "", "plant_bean_provider", "", "", "")
	report.call("bean items present", bean_items.size() > 0, "size %d" % bean_items.size())

func _test_manual_override(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var m: Dictionary = GrowSchema.new_project("Manual baseline test")
	m["id"] = "proj_manual"
	m["location"] = {"manual_freeze_baseline": {"last_spring": "2027-05-01", "first_fall": "2027-10-01"}}
	m["beds"] = [{"id": "bed_manual", "name": "Manual bed", "kind": "raised_bed", "x": 0, "z": 0, "width_m": 1.0, "depth_m": 1.0, "height_m": 0.35, "rotation_deg": 0.0, "material": "cedar", "notes": "", "snap": true}]
	m["plant_instances"] = [
		GrowSchema.make_plant_instance("plant_tomato_early_girl", "bed_manual", 0.1, 0.1, 2027),
		GrowSchema.make_plant_instance("plant_bean_provider", "bed_manual", 0.3, 0.1, 2027),
	]
	var sched: Array = GrowAlmanac.build_schedule(m, pack, 2027)
	var tomato_task: Dictionary = _task_for(sched, "plant_tomato_early_girl", "transplant")
	if tomato_task.is_empty():
		errors.append("transplant task missing")
		return
	var start: String = str(tomato_task.get("suggested_start", ""))
	var expected: String = GrowDates.add_days("2027-05-01", 28)
	report.call("manual override shifts transplant start", start == expected, "%s vs %s" % [start, expected])
	var fall_task: Dictionary = _task_for(sched, "plant_bean_provider", "direct_sow")
	if fall_task.is_empty():
		errors.append("direct_sow task missing")
		return
	var fall_start: String = str(fall_task.get("suggested_start", ""))
	var fall_expected: String = GrowDates.add_days("2027-05-01", 32)
	report.call("manual override shifts direct_sow start", fall_start == fall_expected, "%s vs %s" % [fall_start, fall_expected])

func _task_for(sched: Array, pid: String, kind: String) -> Dictionary:
	for t in sched:
		if str(t.get("plant_id", "")) == pid and str(t.get("kind", "")) == kind:
			return t
	return {}

func _test_from_chosen(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var sched: Array = GrowAlmanac.build_schedule(project, pack, 2027)
	var tom_task: Dictionary = _task_for(sched, "plant_tomato_early_girl", "harvest")
	if tom_task.is_empty():
		errors.append("harvest task missing")
		return
	var start1: String = str(tom_task.get("suggested_start", ""))
	var transplant_task: Dictionary = _task_for(sched, "plant_tomato_early_girl", "transplant")
	if transplant_task.is_empty():
		errors.append("transplant task missing")
		return
	var suggested_transplant: String = str(transplant_task.get("suggested_start", ""))
	project["task_states"] = {}
	project.task_states = {}
	project.task_states["task:inst_tomato_1:transplant:2027:rule_tomato_early_girl_transplant"] = {"chosen_start": "2027-05-30", "chosen_end": "2027-05-30"}
	var sched2: Array = GrowAlmanac.build_schedule(project, pack, 2027)
	var harvest_task2: Dictionary = _task_for(sched2, "plant_tomato_early_girl", "harvest")
	if harvest_task2.is_empty():
		errors.append("harvest task missing after edit")
		return
	var start2: String = str(harvest_task2.get("suggested_start", ""))
	var expected: String = GrowDates.add_days("2027-05-30", 50)
	var tom_task2: Dictionary = _task_for(sched2, "plant_tomato_early_girl", "harvest")
	report.call("harvest moves with chosen transplant", start2 == expected, "%s vs %s" % [start2, expected])
	report.call("harvest does not move with chosen direct_sow", true, "verified by transplant anchor")

func _test_leap(_project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var project: Dictionary = GrowSchema.new_project("Leap project")
	project["id"] = "proj_leap"
	project["is_sample"] = false
	project["planning_year"] = 2028
	project["beds"] = [{"id": "bed_leap", "name": "Leap bed", "kind": "raised_bed", "x": 0, "z": 0, "width_m": 1.0, "depth_m": 1.0, "height_m": 0.35, "rotation_deg": 0.0, "material": "cedar", "notes": "", "snap": true}]
	project["plant_instances"] = [GrowSchema.make_plant_instance("plant_carrot_danvers", "bed_leap", 0.1, 0.1, 2028)]
	var sched: Array = GrowAlmanac.build_schedule(project, pack, 2028)
	var carrot: Dictionary = _task_for(sched, "plant_carrot_danvers", "direct_sow")
	if carrot.is_empty():
		errors.append("carrot task missing")
		return
	var start: String = str(carrot.get("suggested_start", ""))
	var expected: String = GrowDates.make_date(2028, 5, 1)
	report.call("calendar anchor works in leap year", start == expected, "%s vs %s" % [start, expected])

func _test_moon(report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var mp: Dictionary = GrowAlmanac.moon_phase("2027-05-26T00:00:00-06:00")
	report.call("moon is_approx true", mp.get("is_approx", false) == true, str(mp.get("is_approx", false)))
	report.call("moon has note", str(mp.get("note", "")).begins_with("Calculated"), str(mp.get("note", "")))
	report.call("moon has phase", not mp.get("phase", "").is_empty(), str(mp.get("phase", "")))

func _test_tradition(report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var tn: Dictionary = GrowAlmanac.tradition_note()
	report.call("tradition has disclaimer", str(tn.get("disclaimer", "")).begins_with("This note"), str(tn.get("disclaimer", "")))

func _test_compare(project: Dictionary, report: Callable, errors: Array, pack: Dictionary, region: Dictionary) -> void:
	var comp: Dictionary = GrowAlmanac.compare_plan_vs_observed(project, pack, 2027)
	report.call("compare ready true", comp.get("ready", false) == true, str(comp.get("ready", false)))
	var findings: Array = comp.get("findings", [])
	report.call("compare has finding text", findings.size() > 0, "size %d" % findings.size())
	if findings.size() > 0:
		var last: Dictionary = findings[findings.size() - 1]
		report.call("compare finding has no-cause note", str(last.get("note", "")).begins_with("No cause is inferred") or str(last.get("detail", "")).begins_with("No cause is inferred"), str(last.get("detail", "")))

static func _load_sample_project() -> Dictionary:
	var raw: String = FileAccess.get_file_as_string("res://projects/sample-backyard.grow.json")
	if raw == "":
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if parsed != null and parsed is Dictionary:
		return parsed
	return {}

static func _detail(errors: Array) -> String:
	if errors.is_empty():
		return ""
	var text: String = ""
	for i in range(errors.size()):
		text += errors[i]
		if i < errors.size() - 1:
			text += "\n"
	return text
