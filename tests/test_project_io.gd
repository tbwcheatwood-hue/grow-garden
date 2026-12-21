extends RefCounted
## Agent 1 tests: project IO, atomic saves/backups, migration, recovery and schema stability.

const IO = preload("res://src/core/project_io.gd")

func _rm_rf(path: String) -> void:
	var abs_path := IO.global_path(path)
	if not DirAccess.dir_exists_absolute(abs_path):
		return
	var d := DirAccess.open(abs_path)
	if d == null:
		return
	d.list_dir_begin()
	var name := d.get_next()
	while name != "":
		if name != "." and name != "..":
			var child := abs_path.path_join(name)
			if d.current_is_dir():
				_rm_rf(child)
			else:
				DirAccess.remove_absolute(child)
		name = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_path)

func _write_text(path: String, text: String) -> void:
	var abs_path := IO.global_path(path)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _read_text(path: String) -> String:
	return FileAccess.get_file_as_string(IO.global_path(path))

func run(report: Callable) -> void:
	var root := "user://agent1_tests_io"
	_rm_rf(root)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root))
	var sample: Dictionary = GrowSample.build()

	# --- Validation basics.
	report.call("validate: sample project is valid", IO.validate_project(sample) == "", IO.validate_project(sample))
	var broken: Dictionary = sample.duplicate(true)
	broken["beds"] = "not a list"
	report.call("validate: bad beds list rejected", IO.validate_project(broken) != "", IO.validate_project(broken))
	var broken2: Dictionary = sample.duplicate(true)
	broken2["plant_instances"][0]["bed_id"] = "bed_missing"
	report.call("validate: planting pointing to missing bed rejected", IO.validate_project(broken2) != "", IO.validate_project(broken2))
	var broken3: Dictionary = sample.duplicate(true)
	broken3["schema_version"] = 99
	report.call("validate: newer schema is refused, not downgraded", str(IO.validate_project(broken3)).contains("newer"), IO.validate_project(broken3))

	# --- Save / reopen, backup before overwrite, no temp left behind.
	var p1 := root.path_join("save-reopen.grow.json")
	var r1: Dictionary = IO.save_project(sample, p1)
	report.call("save: first save succeeds", bool(r1.get("ok", false)), str(r1.get("message", "")))
	report.call("save: no temp file left behind", not FileAccess.file_exists(IO.global_path(p1 + ".tmp")))
	report.call("save: no backup on first save", not FileAccess.file_exists(IO.global_path(p1 + ".bak")))
	var l1: Dictionary = IO.load_path(p1)
	report.call("load: saved project reopens", bool(l1.get("ok", false)), str(l1.get("message", "")))
	report.call("load: IDs survive save/reopen", bool(l1.get("ok", false)) and str(l1["project"]["beds"][0]["id"]) == "bed_1" and not GrowSchema.find_instance(l1["project"], "inst_border_dropseed_1").is_empty() and l1["project"]["plant_instances"].size() == 22)
	report.call("load: fresh schema 2 is not flagged migrated", bool(l1.get("ok", false)) and bool(l1.get("migrated", true)) == false)
	var changed: Dictionary = sample.duplicate(true)
	changed["name"] = "Renamed For Backup Test"
	var r2: Dictionary = IO.save_project(changed, p1)
	report.call("save: overwrite succeeds", bool(r2.get("ok", false)), str(r2.get("message", "")))
	report.call("save: backup kept before overwrite", FileAccess.file_exists(IO.global_path(p1 + ".bak")))
	var bak_parsed = JSON.parse_string(_read_text(p1 + ".bak"))
	report.call("save: backup contains the previous version", bak_parsed is Dictionary and str(bak_parsed.get("name")) == "Sample Backyard — Twin Cities", str(bak_parsed.get("name")) if bak_parsed is Dictionary else "bad backup")
	var l2: Dictionary = IO.load_path(p1)
	report.call("load: reopened file has the new name", bool(l2.get("ok", false)) and str(l2["project"]["name"]) == "Renamed For Backup Test")

	# --- Unknown fields are preserved through save/reopen.
	var extra: Dictionary = sample.duplicate(true)
	extra["future_extension"] = {"kept": true, "levels": [1, 2, 3]}
	extra["beds"][0]["custom_wood_stain"] = "warm cedar"
	var p_extra := root.path_join("extra.grow.json")
	IO.save_project(extra, p_extra)
	var l_extra: Dictionary = IO.load_path(p_extra)
	report.call("unknown fields: top-level future field preserved", bool(l_extra.get("ok", false)) and l_extra["project"].get("future_extension", {}).get("kept", false) == true)
	report.call("unknown fields: nested bed field preserved", bool(l_extra.get("ok", false)) and str(l_extra["project"]["beds"][0].get("custom_wood_stain", "")) == "warm cedar")

	# --- Refuse unsafe save targets.
	var res_ref: Dictionary = IO.save_project(sample, "res://should-not-write.grow.json")
	report.call("save: refuses app bundle path", bool(res_ref.get("ok", true)) == false)

	# --- Corrupt and missing files: explicit recovery, never overwrite, never create.
	var p_corrupt := root.path_join("corrupt.grow.json")
	_write_text(p_corrupt, "{ this is not json")
	var lc: Dictionary = IO.load_path(p_corrupt)
	report.call("recovery: corrupt file returns ok=false", bool(lc.get("ok", true)) == false)
	report.call("recovery: corrupt file flagged recovery", bool(lc.get("recovery", false)) == true)
	report.call("recovery: corrupt file left byte-for-byte untouched", _read_text(p_corrupt) == "{ this is not json")
	report.call("recovery: corrupt file gets no backup/no write", not FileAccess.file_exists(IO.global_path(p_corrupt + ".bak")) and not FileAccess.file_exists(IO.global_path(p_corrupt + ".tmp")))
	var p_struct := root.path_join("invalid-structure.grow.json")
	_write_text(p_struct, JSON.stringify({"schema_version": 2, "name": "Broken", "beds": [], "plant_instances": [], "task_states": {}}))
	var before_struct := _read_text(p_struct)
	var ls: Dictionary = IO.load_path(p_struct)
	report.call("recovery: structurally invalid file is refused", bool(ls.get("ok", true)) == false and bool(ls.get("recovery", false)) == true)
	report.call("recovery: invalid file is not rewritten", _read_text(p_struct) == before_struct)
	var p_missing := root.path_join("does-not-exist.grow.json")
	var lm: Dictionary = IO.load_path(p_missing)
	report.call("recovery: missing file returns ok=false with recovery state", bool(lm.get("ok", true)) == false and bool(lm.get("recovery", false)) == true)
	report.call("recovery: missing file is not created", not FileAccess.file_exists(IO.global_path(p_missing)))
	var p_future := root.path_join("future.grow.json")
	var future_project: Dictionary = sample.duplicate(true)
	future_project["schema_version"] = 7
	_write_text(p_future, JSON.stringify(future_project))
	var before_future := _read_text(p_future)
	var lf: Dictionary = IO.load_path(p_future)
	report.call("recovery: future schema refused", bool(lf.get("ok", true)) == false and bool(lf.get("recovery", false)) == true)
	report.call("recovery: future schema file untouched", _read_text(p_future) == before_future)

	# --- Legacy schema 1 migration (old development-name save).
	var p_legacy := root.path_join("legacy-rootglass-v1.grow.json")
	var legacy_text := FileAccess.get_file_as_string("res://tests/fixtures/legacy_grow_v1.json")
	_write_text(p_legacy, legacy_text)
	var mig: Dictionary = IO.load_path(p_legacy)
	report.call("migration: legacy save opens", bool(mig.get("ok", false)), str(mig.get("message", "")))
	report.call("migration: flagged migrated", bool(mig.get("migrated", false)) == true)
	var mp: Dictionary = mig.get("project", {})
	report.call("migration: schema is now 2", int(mp.get("schema_version", 0)) == 2)
	report.call("migration: brand is G.R.O.W.", str(mp.get("brand", {}).get("app", "")) == "G.R.O.W." and str(mp.get("brand", {}).get("subtitle", "")) == "Garden Resource and Organization Workspace")
	report.call("migration: old brand remembered in meta", str(mp.get("meta", {}).get("legacy_brand", "")) == "Rootglass")
	report.call("migration: original schema remembered", int(mp.get("meta", {}).get("original_schema", 0)) == 1)
	report.call("migration: migration note recorded", mp.get("meta", {}).get("migration_notes", []).size() >= 1)
	report.call("migration: beds moved from layout", mp.get("beds", []).size() == 1 and str(mp["beds"][0]["id"]) == "bed_kitchen" and str(mp["beds"][0]["name"]) == "Old Kitchen Bed")
	report.call("migration: bed user field preserved", str(mp.get("beds", [{}])[0].get("legacy_tag", "")) == "keep_me")
	var htypes: Array = []
	for h in mp.get("hardscape", []):
		htypes.append(str(h.get("type", "")))
	htypes.sort()
	report.call("migration: paths, patios, fences and trellises become hardscape", htypes == ["fence", "path", "patio", "trellis"], str(htypes))
	var fence_ok := false
	for h in mp.get("hardscape", []):
		if str(h.get("type", "")) == "fence" and str(h.get("name", "")) == "Back fence" and str(h.get("id", "")) != "":
			fence_ok = true
	report.call("migration: unnamed legacy fence gets a stable ID", fence_ok)
	report.call("migration: plantings become plant_instances", mp.get("plant_instances", []).size() == 2 and str(mp["plant_instances"][0]["id"]) == "planting_tomato_old" and str(mp["plant_instances"][0]["plant_id"]) == "plant_tomato_early_girl")
	report.call("migration: planting custom field preserved", str(mp.get("plant_instances", [{}, {}])[0].get("custom_note", "")) == "heirloom from neighbor")
	var bean_ok := false
	for inst in mp.get("plant_instances", []):
		if str(inst.get("id", "")) == "planting_bean_old":
			bean_ok = is_equal_approx(float(inst.get("x", 0.0)), -1.5) and is_equal_approx(float(inst.get("z", 0.0)), -0.8)
	report.call("migration: bed-relative planting offset resolves to absolute x/z", bean_ok)
	report.call("migration: journal becomes observations", mp.get("observations", []).size() == 1 and str(mp["observations"][0]["kind"]) == "first_bloom" and str(mp["observations"][0]["plant_instance_id"]) == "planting_tomato_old")
	report.call("migration: old journal 'type' field preserved", str(mp.get("observations", [{}])[0].get("type", "")) == "first_bloom")
	report.call("migration: journal note and unit preserved", str(mp.get("observations", [{}])[0].get("note", "")).contains("old kitchen tomato") and str(mp.get("observations", [{}])[0].get("original_unit", "")) == "count")
	report.call("migration: weather_overrides becomes weather_cache", mp.get("weather_cache", {}).get("mode", "") == "manual")
	report.call("migration: task states preserved", str(mp.get("task_states", {}).get("task:old:done", {}).get("status", "")) == "done")
	report.call("migration: photos preserved", mp.get("photos", []).size() == 1 and str(mp["photos"][0]["filename"]) == "photo_old_1.jpg")
	report.call("migration: unknown legacy top-level field preserved", mp.get("legacy_extra", {}).get("kept", false) == true)
	report.call("migration: units and planning year preserved", str(mp.get("units", "")) == "metric" and int(mp.get("planning_year", 0)) == 2026)
	report.call("migration: legacy key layout is kept for safety", mp.has("layout") and mp.has("plantings") and mp.has("journal"))
	report.call("migration: backup returned and exists", str(mig.get("backup", "")) != "" and FileAccess.file_exists(IO.global_path(str(mig.get("backup", "")))))
	var bak_text := _read_text(str(mig.get("backup", "")))
	report.call("migration: backup is the original schema 1 file", bak_text == legacy_text)
	var now_parsed = JSON.parse_string(_read_text(p_legacy))
	report.call("migration: migrated project written atomically to disk", now_parsed is Dictionary and int(now_parsed.get("schema_version", 0)) == 2 and str(now_parsed.get("brand", {}).get("app", "")) == "G.R.O.W.")
	report.call("migration: no temp file after migration", not FileAccess.file_exists(IO.global_path(p_legacy + ".tmp")))
	var second: Dictionary = IO.load_path(p_legacy)
	report.call("migration: second open does not re-migrate", bool(second.get("ok", false)) and bool(second.get("migrated", true)) == false)
	report.call("migration: second open keeps data and IDs", bool(second.get("ok", false)) and str(second["project"]["beds"][0]["id"]) == "bed_kitchen" and int(second["project"]["plant_instances"][0]["planted_year"]) == 2026)

	# --- Leap-year date values survive storage unchanged (no date rewriting in IO).
	var leap: Dictionary = sample.duplicate(true)
	leap["meta"]["leap_check"] = ["2028-02-29", "2027-02-28", "2028-12-31", "2029-01-01"]
	var p_leap := root.path_join("leap.grow.json")
	var rl: Dictionary = IO.save_project(leap, p_leap)
	var ll: Dictionary = IO.load_path(p_leap)
	report.call("leap year: Feb 29 and year-boundary date strings survive save/reopen", bool(rl.get("ok", false)) and bool(ll.get("ok", false)) and ll["project"]["meta"]["leap_check"] == ["2028-02-29", "2027-02-28", "2028-12-31", "2029-01-01"])

	# --- Clean up disposable test folder.
	_rm_rf(root)
	report.call("cleanup: disposable test folder removed", not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(root)))
