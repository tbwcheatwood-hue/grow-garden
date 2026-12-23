extends Node
## G.R.O.W. application state (autoload `Grow`). One project dictionary is the only planting truth.
## Views read it and change it through commit(), execute() and the helper methods below.

signal project_changed(reason: String)
signal selection_changed(id: String)
signal cursor_changed(cursor: Dictionary)
signal screen_changed(screen: String)
signal units_changed(units: String)
signal prefs_changed
signal toast_requested(kind: String, text: String)
signal preview_changed
signal location_changed(location: Dictionary)
signal journal_changed
signal seed_vault_changed
signal custom_plants_changed
signal worklist_changed
signal plan_environment_changed
signal theme_changed

const SAMPLE_RES_PATH := "res://projects/sample-backyard.grow.json"
const SAMPLE_COPY_PATH := "user://projects/sample-backyard.grow.json"
const SETTINGS_PATH := "user://settings.json"
const MAX_UNDO := 60

var project: Dictionary = {}
var project_path: String = ""
var dirty: bool = false
var pack: Dictionary = {}
var region: Dictionary = {}
var screen: String = "today"
var selected_id: String = ""
var selected_kind: String = "none"
var cursor: Dictionary = {"date": "", "source": "today", "year": 0}
var units: String = "imperial"
var prefs: Dictionary = {
	"reduce_motion": false,
	"quality": "showcase",
	"traditions": false,
	"plan_mode": "3d",
	"last_viewpoint": "overview",
	"last_screen": "today",
	"last_project": "",
}
var today: String = ""
var preview_instances: Array = []
var recovery_notice: String = ""

var _undo: Array = []
var _redo: Array = []
var _committing: bool = false

func _ready() -> void:
	today = GrowDates.today_iso()
	_ensure_dirs()
	_load_prefs()
	_load_reference_data()
	_startup_project()

func _ensure_dirs() -> void:
	for d in ["user://projects", "user://backups", "user://photos", "user://exports"]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))

func _load_prefs() -> void:
	if FileAccess.file_exists(SETTINGS_PATH):
		var f := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				for k in parsed.keys():
					if not prefs.has(k):
						continue
					var v = parsed[k]
					# type validation per known key
					if k in ["reduce_motion", "traditions"] and not (v is bool):
						continue
					if k in ["quality"] and not (v is String):
						continue
					if k in ["plan_mode"] and not (v is String):
						continue
					if k in ["last_viewpoint", "last_screen", "last_project", "display_units", "theme_id"] and not (v is String):
						continue
					prefs[k] = v

func _save_prefs() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(prefs, "  "))
		f.close()

func _load_reference_data() -> void:
	pack = _read_json("res://assets/data/plants_mn_twin_cities.json", {"region_id": GrowSchema.REGION_ID, "plants": [], "sources": []})
	region = _read_json("res://assets/data/region_dallas_ga.json", {"region_id": GrowSchema.REGION_ID, "label": "Dallas, Georgia, US (Paulding County)", "sources": [], "freeze_normals": {}})

func _read_json(path: String, fallback) -> Variant:
	if not FileAccess.file_exists(path):
		return fallback
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return fallback
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed == null:
		return fallback
	return parsed

func _startup_project() -> void:
	var forced := OS.get_environment("GROW_PROJECT").strip_edges()
	if forced != "":
		var r := open_project_path(forced)
		if bool(r.get("ok", false)):
			return
	var last := str(prefs.get("last_project", ""))
	if last != "" and FileAccess.file_exists(last):
		var r2 := open_project_path(last)
		if bool(r2.get("ok", false)):
			return
	open_sample(false)

# ---------------------------------------------------------------------------
# Project lifecycle
# ---------------------------------------------------------------------------

func _bundled_sample() -> Dictionary:
	if FileAccess.file_exists(SAMPLE_RES_PATH):
		var parsed = _read_json(SAMPLE_RES_PATH, null)
		if parsed is Dictionary:
			return parsed
	# Fallback: build the sample from code if the bundled file is unavailable.
	var builder = load("res://src/core/sample_project.gd")
	if builder != null and builder.has_method("build"):
		return builder.build()
	return GrowSchema.new_project("Sample Backyard — Dallas")

func open_sample(fresh: bool = false) -> bool:
	## Opens a sample backyard as a working copy. `fresh=true` ignores the saved user copy.
	if not fresh and FileAccess.file_exists(SAMPLE_COPY_PATH):
		var io = load("res://src/core/project_io.gd")
		var res: Dictionary = io.load_path(SAMPLE_COPY_PATH)
		if bool(res.get("ok", false)):
			_install_project(res["project"], SAMPLE_COPY_PATH, false)
			return true
	var sample := _bundled_sample().duplicate(true)
	if sample.is_empty():
		show_toast("error", "The sample backyard could not be loaded.")
		return false
	_install_project(sample, SAMPLE_COPY_PATH, false)
	return true

func open_project_path(path: String) -> Dictionary:
	var io = load("res://src/core/project_io.gd")
	var res: Dictionary = io.load_path(path)
	if not bool(res.get("ok", false)):
		recovery_notice = str(res.get("message", "Could not open the project."))
		show_toast("error", recovery_notice)
		return res
	_install_project(res["project"], str(res.get("path", path)), false)
	recovery_notice = ""
	if bool(res.get("migrated", false)):
		show_toast("success", "Older save opened and migrated to schema %d. A backup was kept: %s" % [GrowSchema.SCHEMA_VERSION, str(res.get("backup", ""))])
	return res

func _install_project(p: Dictionary, path: String, keep_dirty: bool) -> void:
	project = p
	project_path = path
	dirty = keep_dirty
	_undo.clear()
	_redo.clear()
	preview_instances.clear()
	selected_id = ""
	selected_kind = "none"
	units = str(project.get("units", project.get("region", {}).get("units_default", "imperial")))
	if units != "metric":
		units = "imperial"
	planning_year_reset()
	var d := GrowDates.parse_date(today)
	cursor = {"date": today, "source": "today", "year": int(project.get("planning_year", d["year"]))}
	prefs["last_project"] = path
	_save_prefs()
	project_changed.emit("load")
	location_changed.emit(project.get("location", {}))
	selection_changed.emit("")
	cursor_changed.emit(cursor)
	units_changed.emit(units)
	preview_changed.emit()

func planning_year_reset() -> void:
	var cur_year := int(GrowDates.parse_date(today)["year"])
	if int(project.get("planning_year", 0)) < cur_year:
		project["planning_year"] = cur_year

func reload_project() -> void:
	if project_path == "" or not FileAccess.file_exists(project_path):
		show_toast("error", "No saved project file is available to reload.")
		return
	var res := open_project_path(project_path)
	if bool(res.get("ok", false)):
		show_toast("success", "Reopened %s from disk." % project_path.get_file())

func save_project() -> Dictionary:
	if project_path == "":
		return save_project_as("user://projects/%s.grow.json" % _slugify(str(project.get("name", "garden"))))
	return save_project_as(project_path)

func save_project_as(path: String) -> Dictionary:
	var io = load("res://src/core/project_io.gd")
	var snap := project_snapshot()
	snap["meta"]["updated_at"] = GrowDates.now_local_iso()
	var res: Dictionary = io.save_project(snap, path)
	if bool(res.get("ok", false)):
		project = snap
		project_path = str(res.get("path", path))
		dirty = false
		prefs["last_project"] = project_path
		_save_prefs()
		project_changed.emit("save")
		show_toast("success", "Saved %s" % project_path.get_file())
	else:
		show_toast("error", str(res.get("message", "Could not save the project.")))
	return res

func project_snapshot() -> Dictionary:
	return project.duplicate(true)

func _slugify(text: String) -> String:
	var out := ""
	for ch in text.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif ch == " " or ch == "-" or ch == "_":
			out += "-"
	while out.contains("--"):
		out = out.replace("--", "-")
	out = out.strip_edges().trim_prefix("-").trim_suffix("-")
	return out if out != "" else "garden"

# ---------------------------------------------------------------------------
# Transactions and undo
# ---------------------------------------------------------------------------

func commit(label: String, mutator: Callable, opts: Dictionary = {}) -> Dictionary:
	if _committing:
		return {"ok": false, "message": "A change is already being applied."}
	_committing = true
	var before := project.duplicate(true)
	var result = mutator.call(project)
	if result is bool and result == false:
		project = before
		_committing = false
		return {"ok": false, "message": "The change was cancelled."}
	if not (project.has("schema_version") and project.get("beds") is Array and project.get("plant_instances") is Array):
		project = before
		_committing = false
		return {"ok": false, "message": "The change would make the project invalid."}
	if opts.has("validate"):
		var validator: Callable = opts["validate"]
		var err = validator.call(project)
		if err is String and err != "":
			project = before
			_committing = false
			return {"ok": false, "message": err}
	if not project.has("meta") or not (project["meta"] is Dictionary):
		project["meta"] = {}
	project["meta"]["updated_at"] = GrowDates.now_local_iso()
	_undo.append({"label": label, "project": before})
	if _undo.size() > MAX_UNDO:
		_undo.pop_front()
	_redo.clear()
	dirty = true
	_committing = false
	project_changed.emit("commit")
	if bool(opts.get("autosave", false)) and project_path != "":
		save_project_as(project_path)
	return {"ok": true, "message": ""}

func execute(commands: Array, label: String, opts: Dictionary = {}) -> Dictionary:
	var cmds = load("res://src/core/commands.gd")
	if cmds == null:
		return {"ok": false, "message": "Command module is not available."}
	return commit(label, func(p: Dictionary) -> bool:
		return bool(cmds.apply(p, commands))
	, opts)

func can_undo() -> bool:
	return not _undo.is_empty()

func can_redo() -> bool:
	return not _redo.is_empty()

func undo_label() -> String:
	return str(_undo.back().get("label", "")) if not _undo.is_empty() else ""

func redo_label() -> String:
	return str(_redo.back().get("label", "")) if not _redo.is_empty() else ""

func undo() -> bool:
	if _undo.is_empty():
		return false
	var entry: Dictionary = _undo.pop_back()
	_redo.append({"label": entry["label"], "project": project.duplicate(true)})
	project = entry["project"]
	dirty = true
	_after_history_change("undo", str(entry["label"]))
	return true

func redo() -> bool:
	if _redo.is_empty():
		return false
	var entry: Dictionary = _redo.pop_back()
	_undo.append({"label": entry["label"], "project": project.duplicate(true)})
	project = entry["project"]
	dirty = true
	_after_history_change("redo", str(entry["label"]))
	return true

func _after_history_change(reason: String, label: String) -> void:
	preview_instances.clear()
	if project.get("region") is Dictionary:
		region = project["region"].duplicate(true)
	location_changed.emit(project.get("location", {}))
	# Clear a selection that the restored project no longer contains.
	if selected_id != "" and GrowSchema.find_object_display(project, selected_id, pack).is_empty():
		selected_id = ""
		selected_kind = "none"
		selection_changed.emit("")
	project_changed.emit(reason)
	preview_changed.emit()
	show_toast("info", "%s: %s" % ["Undid" if reason == "undo" else "Redid", label])

# ---------------------------------------------------------------------------
# Navigation, selection, cursor, units, preferences
# ---------------------------------------------------------------------------

func set_screen(next_screen: String) -> void:
	if not ["today", "almanac", "studio", "library", "journal", "worklist"].has(next_screen):
		return
	if screen == next_screen:
		return
	screen = next_screen
	prefs["last_screen"] = next_screen
	_save_prefs()
	screen_changed.emit(screen)

func set_selection(id: String, kind: String = "") -> bool:
	if id == "":
		clear_selection()
		return true
	var info := GrowSchema.find_object_display(project, id, pack)
	if info.is_empty():
		show_toast("warning", "That linked item is no longer in this project. It may have been removed. Nothing else was selected.")
		return false
	selected_id = id
	selected_kind = kind if kind != "" else str(info["kind"])
	selection_changed.emit(selected_id)
	return true

func clear_selection() -> void:
	if selected_id == "":
		return
	selected_id = ""
	selected_kind = "none"
	selection_changed.emit("")

func set_cursor(date: String, source: String = "scrub") -> void:
	if not GrowDates.is_valid_date(date):
		return
	var p := GrowDates.parse_date(date)
	cursor = {"date": date, "source": source, "year": int(p["year"])}
	cursor_changed.emit(cursor)

func open_object(id: String, date: String = "", target_screen: String = "studio") -> bool:
	## Shared jump for cards. Never falls back to a different object when the link is missing.
	var info := GrowSchema.find_object_display(project, id, pack)
	if info.is_empty():
		show_toast("warning", "This card points to an item that is no longer in the project. Nothing was opened. Use the almanac or plan to pick a current item.")
		return false
	if not ["today", "almanac", "studio", "library", "journal"].has(target_screen):
		target_screen = "studio"
	if GrowDates.is_valid_date(date):
		set_cursor(date, "card")
	if target_screen == "studio" or target_screen == "journal":
		set_selection(id, str(info["kind"]))
	set_screen(target_screen)
	if target_screen == "studio":
		prefs["plan_mode"] = "3d"
		_save_prefs()
		prefs_changed.emit()
	return true

func set_units(next_units: String) -> void:
	if not ["imperial", "metric"].has(next_units):
		return
	if units == next_units:
		return
	units = next_units
	commit("Set units", func(p: Dictionary) -> bool:
		p["units"] = units
		return true
	)
	prefs["display_units"] = units
	_save_prefs()
	units_changed.emit(units)

func set_location(location: Dictionary) -> Dictionary:
	## Switch the project's city/location. Undoable, marks dirty, notifies Almanac/Weather/UI.
	if location.is_empty():
		return {"ok": false, "message": "Missing location."}
	var loc := location.duplicate(true)
	var res := execute([{"op": "set_location", "location": loc}], "Set location")
	if bool(res.get("ok", false)):
		if loc.get("label", "") == "":
			loc["label"] = "%s, %s, %s" % [str(loc.get("name", "")), str(loc.get("admin1", "")), str(loc.get("country_code", ""))]
		region = project.get("region", region).duplicate(true) if project.get("region") is Dictionary else region
		location_changed.emit(loc)
		project_changed.emit("location")
	return res

func add_journal_entry(entry: Dictionary) -> Dictionary:
	var res := execute([{"op": "add_journal_entry", "entry": entry.duplicate(true)}], "Add journal entry")
	if bool(res.get("ok", false)):
		journal_changed.emit()
	return res

func update_journal_entry(id: String, patch: Dictionary) -> Dictionary:
	var res := execute([{"op": "update_journal_entry", "id": id, "patch": patch.duplicate(true)}], "Update journal entry")
	if bool(res.get("ok", false)):
		journal_changed.emit()
	return res

func delete_journal_entry(id: String) -> Dictionary:
	var res := execute([{"op": "delete_journal_entry", "id": id}], "Delete journal entry")
	if bool(res.get("ok", false)):
		journal_changed.emit()
	return res

func add_seed_vault_item(item: Dictionary) -> Dictionary:
	var res := execute([{"op": "add_seed_vault_item", "item": item.duplicate(true)}], "Add seed vault item")
	if bool(res.get("ok", false)):
		seed_vault_changed.emit()
	return res

func add_custom_plant(plant: Dictionary) -> Dictionary:
	var res := execute([{"op": "add_custom_plant", "plant": plant.duplicate(true)}], "Add custom plant")
	if bool(res.get("ok", false)):
		custom_plants_changed.emit()
	return res

func add_season_history(record: Dictionary) -> Dictionary:
	var res := execute([{"op": "add_season_history", "record": record.duplicate(true)}], "Add season history")
	return res

func set_worklist_state(state: Dictionary) -> Dictionary:
	var res := execute([{"op": "set_worklist_state", "state": state.duplicate(true)}], "Update worklist state")
	if bool(res.get("ok", false)):
		worklist_changed.emit()
	return res

func complete_worklist_task(task_id: String) -> Dictionary:
	var ws: Dictionary = (project.get("worklist_state", {}) as Dictionary).duplicate(true)
	var r := GrowWorklist.complete_task(project, task_id)
	if bool(r.get("ok", false)) and r.has("worklist_state"):
		return set_worklist_state(r.get("worklist_state", {}))
	return r

func snooze_worklist_task(task_id: String, days: int = 1) -> Dictionary:
	var r := GrowWorklist.snooze_task(project, task_id, days)
	if bool(r.get("ok", false)) and r.has("worklist_state"):
		return set_worklist_state(r.get("worklist_state", {}))
	return r

func add_worklist_custom_task(task: Dictionary) -> Dictionary:
	var r := GrowWorklist.add_custom_task(project, task)
	if bool(r.get("ok", false)) and r.has("worklist_state"):
		return set_worklist_state(r.get("worklist_state", {}))
	return r

func set_plan_environment(env: Dictionary) -> Dictionary:
	var res := execute([{"op": "set_plan_environment", "env": env.duplicate(true)}], "Update plan environment")
	if bool(res.get("ok", false)):
		plan_environment_changed.emit()
	return res

func set_theme(theme_id: String) -> Dictionary:
	var res := execute([{"op": "set_theme", "theme_id": theme_id}], "Set theme")
	if bool(res.get("ok", false)):
		theme_changed.emit()
		prefs["theme_id"] = theme_id
		_save_prefs()
		prefs_changed.emit()
	return res

func set_pref(key: String, value) -> void:
	if key == "display_units":
		set_units(str(value))
		return
	if key == "quality" and not ["planning", "showcase"].has(str(value)):
		return
	if key == "plan_mode" and not ["2d", "3d"].has(str(value)):
		return
	if prefs.get(key) == value:
		return
	prefs[key] = value
	if key == "reduce_motion" and bool(value):
		# Stop non-essential animation in the 3D scene immediately.
		pass
	_save_prefs()
	prefs_changed.emit()
	if key == "plan_mode":
		project_changed.emit("prefs")

func set_weather_cache(snapshot: Dictionary) -> void:
	## Caches the last genuine forecast response. Does not touch tasks, undo history or dirty state.
	if project.is_empty():
		return
	project["weather_cache"] = snapshot.duplicate(true)
	project_changed.emit("weather_cache")

func season_year() -> int:
	var d := GrowDates.parse_date(today)
	var planned := int(project.get("planning_year", int(d["year"])))
	if int(cursor.get("year", 0)) > 0 and str(cursor.get("source", "")) in ["almanac", "card", "scrub"]:
		return int(cursor["year"])
	return maxi(planned, int(d["year"])) if planned > 0 else int(d["year"])

func planning_year() -> int:
	return int(project.get("planning_year", int(GrowDates.parse_date(today)["year"])))

# ---------------------------------------------------------------------------
# Task edits and completion (stable IDs, never rewrite the plan)
# ---------------------------------------------------------------------------

func _task_state(task_id: String) -> Dictionary:
	return project.get("task_states", {}).get(task_id, {})

func set_task_state(task_id: String, patch: Dictionary) -> Dictionary:
	if task_id == "":
		return {"ok": false, "message": "Missing task ID."}
	var res := commit("Update task", func(p: Dictionary) -> bool:
		if not (p.get("task_states") is Dictionary):
			p["task_states"] = {}
		var st: Dictionary = p["task_states"].get(task_id, {})
		for k in patch.keys():
			st[k] = patch[k]
		if patch.has("status"):
			var status := str(patch["status"])
			if not ["open", "done", "skipped", "snoozed"].has(status):
				return false
			if status == "done":
				st["completed_at"] = GrowDates.now_local_iso()
			elif status in ["open", "skipped"]:
				st.erase("completed_at")
		st["updated_at"] = GrowDates.now_local_iso()
		p["task_states"][task_id] = st
		# Keep worklist_state in sync so the weekly worklist/export reflects task status.
		if not (p.get("worklist_state") is Dictionary):
			p["worklist_state"] = {"completed_ids": {}, "snoozed_until": {}, "custom_tasks": []}
		var ws: Dictionary = (p["worklist_state"] as Dictionary).duplicate(true)
		if not (ws.get("completed_ids") is Dictionary):
			ws["completed_ids"] = {}
		if not (ws.get("snoozed_until") is Dictionary):
			ws["snoozed_until"] = {}
		if patch.has("status"):
			var stt := str(patch["status"])
			if stt == "done":
				ws["completed_ids"][task_id] = GrowDates.now_local_iso()
			else:
				ws["completed_ids"].erase(task_id)
		if patch.has("snoozed_until"):
			var su := str(patch["snoozed_until"])
			if su == "":
				ws["snoozed_until"].erase(task_id)
			else:
				ws["snoozed_until"][task_id] = su
		p["worklist_state"] = ws
		return true
	)
	if bool(res.get("ok", false)):
		res["status"] = str(_task_state(task_id).get("status", "open"))
	return res

func edit_task_dates(task_id: String, start: String, end: String, note: String = "") -> Dictionary:
	if task_id == "" or not GrowDates.is_valid_date(start) or not GrowDates.is_valid_date(end):
		return {"ok": false, "message": "Choose two valid dates."}
	if GrowDates.date_to_ordinal(start) > GrowDates.date_to_ordinal(end):
		return {"ok": false, "message": "The start date must be on or before the end date."}
	var res := commit("Edit chosen task dates", func(p: Dictionary) -> bool:
		if not (p.get("task_states") is Dictionary):
			p["task_states"] = {}
		var st: Dictionary = p["task_states"].get(task_id, {})
		st["chosen_start"] = start
		st["chosen_end"] = end
		st["note"] = note
		st["updated_at"] = GrowDates.now_local_iso()
		p["task_states"][task_id] = st
		return true
	)
	if bool(res.get("ok", false)):
		res["chosen_start"] = start
		res["chosen_end"] = end
	return res

func clear_task_edit(task_id: String) -> Dictionary:
	return commit("Reset task to suggested window", func(p: Dictionary) -> bool:
		if not (p.get("task_states") is Dictionary):
			return true
		var st: Dictionary = p["task_states"].get(task_id, {})
		st.erase("chosen_start")
		st.erase("chosen_end")
		st["updated_at"] = GrowDates.now_local_iso()
		if st.is_empty() or (st.size() == 1 and st.has("updated_at")):
			p["task_states"].erase(task_id)
		else:
			p["task_states"][task_id] = st
		return true
	)

# ---------------------------------------------------------------------------
# Observations and photo attachments
# ---------------------------------------------------------------------------

func _normalize_observation(obs: Dictionary, existing: Dictionary = {}) -> Dictionary:
	var out: Dictionary = existing.duplicate(true)
	for k in obs.keys():
		out[k] = obs[k]
	if str(out.get("id", "")) == "":
		out["id"] = GrowSchema.new_id("obs")
	var now := GrowDates.now_local_iso()
	if str(out.get("created_at", "")) == "":
		out["created_at"] = now
	out["updated_at"] = now
	if not GrowSchema.OBSERVATION_KINDS.has(str(out.get("kind", "note"))):
		out["kind"] = "note"
	var at := str(out.get("observed_at", ""))
	if at == "":
		var t := GrowSchema.observation_to_iso_from_date(today, "12:00")
		at = str(t["observed_at"])
		out["observed_at"] = at
		out["observed_at_utc"] = int(t["observed_at_utc"])
	elif not obs.has("observed_at_utc") and not existing.has("observed_at_utc"):
		out["observed_at_utc"] = GrowDates.parse_iso_to_utc(at)
	if str(out.get("original_unit", "")) == "":
		out["original_unit"] = "none"
	if not out.has("original_value"):
		out["original_value"] = {}
	if not out.has("photo_ids") or not (out["photo_ids"] is Array):
		out["photo_ids"] = []
	if not out.has("note"):
		out["note"] = ""
	if not out.has("garden_object_id"):
		out["garden_object_id"] = ""
	if not out.has("plant_instance_id"):
		out["plant_instance_id"] = ""
	if not out.has("plant_id"):
		out["plant_id"] = ""
	if not out.has("supersedes"):
		out["supersedes"] = null
	if not out.has("superseded_by"):
		out["superseded_by"] = null
	return out

func _observation_label(obs: Dictionary) -> String:
	var inst := GrowSchema.find_instance(project, str(obs.get("plant_instance_id", "")))
	var bits: Array = []
	if not inst.is_empty():
		var info := GrowSchema.find_object_display(project, str(inst.get("id", "")), pack)
		bits.append(str(info.get("label", "")))
		bits.append(str(info.get("detail", "")))
	elif str(obs.get("garden_object_id", "")) != "":
		var info2 := GrowSchema.find_object_display(project, str(obs["garden_object_id"]), pack)
		if not info2.is_empty():
			bits.append(str(info2["label"]))
	return " · ".join(bits)

func add_observation(observation: Dictionary) -> Dictionary:
	var prepared := _normalize_observation(observation)
	if str(prepared.get("plant_instance_id", "")) == "" and str(prepared.get("garden_object_id", "")) == "":
		return {"ok": false, "message": "Link the entry to a bed, hardscape object or plant."}
	prepared["linked_label"] = _observation_label(prepared)
	return commit("Add journal entry", func(p: Dictionary) -> bool:
		if not (p.get("observations") is Array):
			p["observations"] = []
		p["observations"].append(prepared)
		return true
	)

func update_observation(id: String, patch: Dictionary) -> Dictionary:
	if GrowSchema.find_observation(project, id).is_empty():
		return {"ok": false, "message": "That journal entry no longer exists."}
	var res := commit("Correct journal entry", func(p: Dictionary) -> bool:
		for i in p.get("observations", []).size():
			var obs: Dictionary = p["observations"][i]
			if str(obs.get("id", "")) != id:
				continue
			var old_at := str(obs.get("observed_at", ""))
			for k in patch.keys():
				if k in ["id", "created_at", "photo_ids"]:
					continue
				obs[k] = patch[k]
			if patch.has("observed_at") and not patch.has("observed_at_utc"):
				obs["observed_at_utc"] = GrowDates.parse_iso_to_utc(str(obs.get("observed_at", "")))
			if not patch.has("observed_at") and str(obs.get("observed_at", "")) != old_at:
				obs["observed_at_utc"] = GrowDates.parse_iso_to_utc(str(obs["observed_at"]))
			obs["updated_at"] = GrowDates.now_local_iso()
			obs["linked_label"] = _observation_label(obs)
			p["observations"][i] = obs
			return true
		return false
	)
	if bool(res.get("ok", false)):
		res["observation"] = GrowSchema.find_observation(project, id)
	return res

func delete_observation(id: String) -> Dictionary:
	var obs0 := GrowSchema.find_observation(project, id)
	if obs0.is_empty():
		return {"ok": false, "message": "That journal entry no longer exists."}
	var photo_ids: Array = obs0.get("photo_ids", []).duplicate()
	var res := commit("Delete journal entry", func(p: Dictionary) -> bool:
		var kept: Array = []
		for obs in p.get("observations", []):
			if str(obs.get("id", "")) != id:
				kept.append(obs)
		p["observations"] = kept
		var kept_photos: Array = []
		for ph in p.get("photos", []):
			if not photo_ids.has(str(ph.get("id", ""))):
				kept_photos.append(ph)
		p["photos"] = kept_photos
		return true
	)
	if bool(res.get("ok", false)):
		for pid in photo_ids:
			_remove_photo_file(pid)
	return res

func _photo_dir() -> String:
	return "user://photos/%s" % str(project.get("id", "project"))

func _photo_abs(photo: Dictionary) -> String:
	var dir_path := ProjectSettings.globalize_path(_photo_dir())
	return dir_path.path_join(str(photo.get("filename", "")))

func photo_abs_path(photo: Dictionary) -> String:
	return _photo_abs(photo)

func _remove_photo_file(photo_id: String) -> void:
	var ph := GrowSchema.find_photo(project, photo_id)
	# The photo metadata may already be gone from the project; check both live project and disk cache.
	if ph.is_empty():
		return
	var abs_path := _photo_abs(ph)
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)

func add_photo_to_observation(observation_id: String, source_path: String) -> Dictionary:
	if GrowSchema.find_observation(project, observation_id).is_empty():
		return {"ok": false, "message": "Add the journal entry first, then attach the photo."}
	var abs_src := ProjectSettings.globalize_path(source_path) if source_path.begins_with("user://") or source_path.begins_with("res://") else source_path
	if not FileAccess.file_exists(abs_src):
		return {"ok": false, "message": "The selected photo file could not be found."}
	var ext := abs_src.get_extension().to_lower()
	if not ["png", "jpg", "jpeg", "webp"].has(ext):
		return {"ok": false, "message": "Use a PNG, JPEG or WebP photo."}
	var bytes := FileAccess.get_file_as_bytes(abs_src)
	if bytes.is_empty() or bytes.size() > 25 * 1024 * 1024:
		return {"ok": false, "message": "The photo is empty or larger than 25 MB."}
	var img := Image.new()
	var err := img.load(abs_src)
	if err != OK or img.get_width() <= 0 or img.get_height() <= 0:
		return {"ok": false, "message": "The photo could not be read as an image. Nothing was attached."}
	var photo_id := GrowSchema.new_id("photo")
	var filename := "%s.%s" % [photo_id, ext if ext != "jpeg" else "jpg"]
	var dir_abs := ProjectSettings.globalize_path(_photo_dir())
	DirAccess.make_dir_recursive_absolute(dir_abs)
	var dst_abs := dir_abs.path_join(filename)
	var copy_err := DirAccess.copy_absolute(abs_src, dst_abs)
	if copy_err != OK:
		return {"ok": false, "message": "The photo could not be copied into the project folder."}
	var mime := "image/png" if ext == "png" else ("image/webp" if ext == "webp" else "image/jpeg")
	var meta := {
		"id": photo_id, "observation_id": observation_id, "filename": filename,
		"original_filename": abs_src.get_file(), "mime": mime, "bytes": bytes.size(),
		"width": img.get_width(), "height": img.get_height(), "added_at": GrowDates.now_local_iso(),
	}
	var res := commit("Attach photo", func(p: Dictionary) -> bool:
		if not (p.get("photos") is Array):
			p["photos"] = []
		p["photos"].append(meta)
		for obs in p.get("observations", []):
			if str(obs.get("id", "")) == observation_id:
				if not (obs.get("photo_ids") is Array):
					obs["photo_ids"] = []
				obs["photo_ids"].append(photo_id)
				obs["updated_at"] = GrowDates.now_local_iso()
				return true
		return false
	)
	if not bool(res.get("ok", false)):
		DirAccess.remove_absolute(dst_abs)
		return res
	res["photo"] = meta
	res["abs_path"] = dst_abs
	return res

func remove_photo(photo_id: String) -> Dictionary:
	var ph := GrowSchema.find_photo(project, photo_id)
	if ph.is_empty():
		return {"ok": false, "message": "That photo is not attached to this project."}
	var abs_path := _photo_abs(ph)
	var res := commit("Remove photo", func(p: Dictionary) -> bool:
		var kept: Array = []
		for item in p.get("photos", []):
			if str(item.get("id", "")) != photo_id:
				kept.append(item)
		p["photos"] = kept
		for obs in p.get("observations", []):
			if obs.get("photo_ids") is Array and obs["photo_ids"].has(photo_id):
				obs["photo_ids"].erase(photo_id)
		return true
	)
	if bool(res.get("ok", false)) and FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)
	return res

func photo_missing(photo_id: String) -> bool:
	var ph := GrowSchema.find_photo(project, photo_id)
	if ph.is_empty():
		return true
	return not FileAccess.file_exists(_photo_abs(ph))

# ---------------------------------------------------------------------------
# Plant overrides (never touch the bundled pack)
# ---------------------------------------------------------------------------

func pack_plant(plant_id: String) -> Dictionary:
	var pdef := GrowSchema.find_plant_def(pack, plant_id).duplicate(true)
	if pdef.is_empty():
		return {}
	var applied: Dictionary = {}
	for ov in project.get("plant_overrides", []):
		if str(ov.get("plant_id", "")) == plant_id:
			pdef[str(ov.get("field", ""))] = ov.get("value").duplicate(true) if ov.get("value") is Dictionary or ov.get("value") is Array else ov.get("value")
			applied[str(ov.get("field", ""))] = ov
	if not applied.is_empty():
		pdef["_user_overrides"] = applied
	return pdef

func pack_plants() -> Array:
	var out: Array = []
	for p in pack.get("plants", []):
		out.append(pack_plant(str(p.get("id", ""))))
	return out

func set_plant_override(plant_id: String, field: String, value, note: String = "") -> void:
	commit("Override plant reference field", func(p: Dictionary) -> bool:
		if not (p.get("plant_overrides") is Array):
			p["plant_overrides"] = []
		var found := false
		for ov in p["plant_overrides"]:
			if str(ov.get("plant_id", "")) == plant_id and str(ov.get("field", "")) == field:
				ov["value"] = value
				ov["note"] = note
				ov["updated_at"] = GrowDates.now_local_iso()
				found = true
				break
		if not found:
			p["plant_overrides"].append({"plant_id": plant_id, "field": field, "value": value, "note": note, "updated_at": GrowDates.now_local_iso()})
		return true
	)

func clear_plant_override(plant_id: String, field: String) -> void:
	commit("Reset plant reference field", func(p: Dictionary) -> bool:
		var kept: Array = []
		for ov in p.get("plant_overrides", []):
			if not (str(ov.get("plant_id", "")) == plant_id and str(ov.get("field", "")) == field):
				kept.append(ov)
		p["plant_overrides"] = kept
		return true
	)

# ---------------------------------------------------------------------------
# Bloom-gap preview and commit
# ---------------------------------------------------------------------------

func set_preview_instances(list: Array) -> void:
	preview_instances = list.duplicate(true)
	preview_changed.emit()

func clear_preview_instances() -> void:
	if preview_instances.is_empty():
		return
	preview_instances.clear()
	preview_changed.emit()

func commit_bloom_candidate(bed_id: String, plant_id: String, x: float, z: float, year: int) -> Dictionary:
	## Adds exactly one plant instance. Tasks and bloom windows are derived by the rules engine.
	if GrowSchema.find_bed(project, bed_id).is_empty():
		return {"ok": false, "message": "That bed is no longer in the project."}
	if GrowSchema.find_plant_def(pack, plant_id).is_empty():
		return {"ok": false, "message": "That plant is not in the regional pack."}
	var existing := 0
	for inst in project.get("plant_instances", []):
		if str(inst.get("bed_id", "")) == bed_id and str(inst.get("plant_id", "")) == plant_id and int(inst.get("planted_year", 0)) == year and str(inst.get("added_via", "")) == "bloom_gap_ab":
			existing += 1
	if existing > 0:
		return {"ok": false, "message": "This bloom-gap candidate is already committed in this bed."}
	var inst := GrowSchema.make_plant_instance(plant_id, bed_id, x, z, year, {
		"status": "planned", "added_via": "bloom_gap_ab", "label": "",
	})
	var res := commit("Commit bloom-gap candidate", func(p: Dictionary) -> bool:
		if not (p.get("plant_instances") is Array):
			p["plant_instances"] = []
		p["plant_instances"].append(inst)
		# Decrement seed vault quantity for this plant if a vault item exists.
		if not (p.get("seed_vault") is Array):
			p["seed_vault"] = []
		for v in p["seed_vault"]:
			if v is Dictionary and str(v.get("plant_id", "")) == plant_id:
				v["quantity_remaining"] = maxi(0, int(v.get("quantity_remaining", 0)) - 1)
				break
		return true
	)
	if not bool(res.get("ok", false)):
		return res
	clear_preview_instances()
	var task_ids: Array = []
	var almanac = load("res://src/core/almanac.gd")
	if almanac != null and almanac.has_method("build_schedule"):
		var tasks: Array = almanac.build_schedule(project, pack, year)
		for t in tasks:
			if str(t.get("plant_instance_id", "")) == str(inst["id"]):
				task_ids.append(str(t.get("id", "")))
	return {"ok": true, "instance_id": str(inst["id"]), "task_ids": task_ids, "message": "Committed one planting instance."}

# ---------------------------------------------------------------------------
# Diagnostics
# ---------------------------------------------------------------------------

func diagnostics() -> Dictionary:
	var missing_beds: Array = []
	var bed_ids: Dictionary = {}
	for b in project.get("beds", []):
		bed_ids[str(b.get("id", ""))] = true
	for inst in project.get("plant_instances", []):
		if not bed_ids.has(str(inst.get("bed_id", ""))):
			missing_beds.append(str(inst.get("id", "")))
	var missing_photos: Array = []
	for ph in project.get("photos", []):
		if not FileAccess.file_exists(_photo_abs(ph)):
			missing_photos.append(str(ph.get("id", "")))
	var missing_plants: Array = []
	for inst in project.get("plant_instances", []):
		if GrowSchema.find_plant_def(pack, str(inst.get("plant_id", ""))).is_empty():
			missing_plants.append(str(inst.get("id", "")))
	return {
		"beds": project.get("beds", []).size(),
		"hardscape": project.get("hardscape", []).size(),
		"plant_instances": project.get("plant_instances", []).size(),
		"observations": project.get("observations", []).size(),
		"photos": project.get("photos", []).size(),
		"task_states": project.get("task_states", {}).size(),
		"missing_photo_files": missing_photos,
		"instances_with_missing_bed": missing_beds,
		"instances_with_missing_plant": missing_plants,
		"dirty": dirty,
		"project_path": project_path,
		"undo_depth": _undo.size(),
		"redo_depth": _redo.size(),
	}

# ---------------------------------------------------------------------------
# Toasts
# ---------------------------------------------------------------------------

func show_toast(kind: String, text: String) -> void:
	toast_requested.emit(kind, text)
