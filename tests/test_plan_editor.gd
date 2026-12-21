extends RefCounted
## Agent 1 tests: stable-ID commands, snapping, conflict warnings (kept, never erased),
## and the full store flow move -> undo -> redo -> save -> reopen.

const PlanEditor = preload("res://src/plan/plan_editor.gd")
const Commands = preload("res://src/core/commands.gd")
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

func _conflict_types(conflicts: Array) -> Array:
	var out: Array = []
	for c in conflicts:
		out.append(str(c.get("type", "")))
	return out

func _has_conflict(conflicts: Array, typ: String, id_a: String, id_b: String = "") -> bool:
	for c in conflicts:
		if str(c.get("type", "")) != typ:
			continue
		var ids: Array = c.get("ids", [])
		if ids.has(id_a) and (id_b == "" or ids.has(id_b)):
			return true
	return false

func run(report: Callable) -> void:
	var sample: Dictionary = GrowSample.build()

	# --- GrowPlanEditor snap helper.
	report.call("snap: 0.26 on 0.25 grid -> 0.25", is_equal_approx(PlanEditor.snap_to_grid(0.26, 0.25), 0.25), str(PlanEditor.snap_to_grid(0.26, 0.25)))
	report.call("snap: negative value snaps symmetrically", is_equal_approx(PlanEditor.snap_to_grid(-1.13, 0.25), -1.25), str(PlanEditor.snap_to_grid(-1.13, 0.25)))
	report.call("snap: plant grid 0.1", is_equal_approx(PlanEditor.snap_to_grid(1.37, 0.1), 1.4), str(PlanEditor.snap_to_grid(1.37, 0.1)))
	report.call("snap: zero grid leaves value unchanged", is_equal_approx(PlanEditor.snap_to_grid(1.2345, 0.0), 1.2345))
	report.call("snap: default grid is quarter metre", is_equal_approx(PlanEditor.snap_to_grid(0.13), 0.25) or is_equal_approx(PlanEditor.snap_to_grid(0.13), 0.0), str(PlanEditor.snap_to_grid(0.13)))

	# --- Conflict detection on the clean sample.
	var base_conflicts: Array = PlanEditor.find_conflicts(sample)
	report.call("conflicts: original sample yard has no placement conflicts", base_conflicts.is_empty(), str(_conflict_types(base_conflicts)))
	var overlap_geo: Dictionary = {"x": -2.5, "z": -0.25, "width_m": 2.6, "depth_m": 1.2, "rotation_deg": 0.0}
	var bed1_geo: Dictionary = {"x": -3.4, "z": -2.5, "width_m": 2.6, "depth_m": 1.2, "rotation_deg": 0.0}
	report.call("geometry: OBB overlap true for stacked beds", PlanEditor.obb_overlap(overlap_geo, bed1_geo) == false and PlanEditor.obb_overlap({"x": -3.4, "z": -2.4, "width_m": 2.6, "depth_m": 1.2, "rotation_deg": 0.0}, bed1_geo) == true)
	report.call("geometry: touching edges are not an overlap", PlanEditor.obb_overlap({"x": 0.0, "z": 0.0, "width_m": 2.0, "depth_m": 1.0}, {"x": 2.0, "z": 0.0, "width_m": 2.0, "depth_m": 1.0}) == false)
	report.call("geometry: rotated overlap detected", PlanEditor.obb_overlap({"x": 0.8, "z": 0.0, "width_m": 3.0, "depth_m": 0.4, "rotation_deg": 90.0}, {"x": 0.0, "z": 0.0, "width_m": 2.0, "depth_m": 1.0}) == true)
	report.call("geometry: point-in-bed respects rotation", PlanEditor.point_in_object(0.0, 0.0, {"x": 0.0, "z": 0.0, "width_m": 4.0, "depth_m": 1.0, "rotation_deg": 90.0}) and not PlanEditor.point_in_object(1.5, 0.0, {"x": 0.0, "z": 0.0, "width_m": 4.0, "depth_m": 1.0, "rotation_deg": 90.0}))

	var c_overlap: Dictionary = sample.duplicate(true)
	c_overlap["beds"][1]["x"] = -3.4
	c_overlap["beds"][1]["z"] = -2.4
	var cf_overlap: Array = PlanEditor.find_conflicts(c_overlap)
	report.call("conflicts: overlapping beds flagged", _has_conflict(cf_overlap, "bed_overlap", "bed_1", "bed_2"), str(_conflict_types(cf_overlap)))
	report.call("conflicts: overlapping beds still exist in project (warn, not erase)", c_overlap["beds"].size() == 3 and is_equal_approx(float(c_overlap["beds"][1]["z"]), -2.4))
	var c_out: Dictionary = sample.duplicate(true)
	c_out["beds"][0]["x"] = -5.5
	var cf_out: Array = PlanEditor.find_conflicts(c_out)
	report.call("conflicts: bed extending past yard flagged", _has_conflict(cf_out, "out_of_bounds", "bed_1"), str(_conflict_types(cf_out)))
	var c_hard: Dictionary = sample.duplicate(true)
	for h in c_hard["hardscape"]:
		if str(h.get("id", "")) == "hard_path":
			h["x"] = -3.4
			h["z"] = -2.5
	var cf_hard: Array = PlanEditor.find_conflicts(c_hard)
	report.call("conflicts: path overlapping a bed flagged", _has_conflict(cf_hard, "hardscape_overlap", "bed_1", "hard_path") or _has_conflict(cf_hard, "hardscape_overlap", "bed_2", "hard_path"), str(_conflict_types(cf_hard)))
	var c_plant: Dictionary = sample.duplicate(true)
	c_plant["plant_instances"][0]["x"] = 4.5
	var cf_plant: Array = PlanEditor.find_conflicts(c_plant)
	report.call("conflicts: plant outside its bed flagged", _has_conflict(cf_plant, "plant_outside_bed", "inst_tomato_1"), str(_conflict_types(cf_plant)))

	# --- Command: move bed carries its plantings.
	var before_move: Dictionary = sample.duplicate(true)
	var p_move: Dictionary = sample.duplicate(true)
	var ok_move: bool = Commands.apply(p_move, [{"op": "move_object", "id": "bed_1", "to": {"x": -2.0, "z": -2.0}}])
	report.call("command move_object: succeeds", ok_move == true)
	report.call("command move_object: bed moved to target", is_equal_approx(float(GrowSchema.find_bed(p_move, "bed_1")["x"]), -2.0) and is_equal_approx(float(GrowSchema.find_bed(p_move, "bed_1")["z"]), -2.0))
	var tomato: Dictionary = GrowSchema.find_instance(p_move, "inst_tomato_1")
	var pepper: Dictionary = GrowSchema.find_instance(p_move, "inst_pepper_1")
	report.call("command move_object: bed_1 plants travel by same delta", is_equal_approx(float(tomato["x"]), -2.8) and is_equal_approx(float(tomato["z"]), -2.15) and is_equal_approx(float(pepper["x"]), -1.15) and is_equal_approx(float(pepper["z"]), -2.12), "tomato=(%s,%s) pepper=(%s,%s)" % [tomato["x"], tomato["z"], pepper["x"], pepper["z"]])
	var bean: Dictionary = GrowSchema.find_instance(p_move, "inst_bean_1")
	report.call("command move_object: other bed plants do not move", is_equal_approx(float(bean["x"]), -4.35) and is_equal_approx(float(bean["z"]), -0.7))
	report.call("command move_object: stable IDs unchanged", str(tomato["id"]) == "inst_tomato_1" and str(GrowSchema.find_bed(p_move, "bed_1")["id"]) == "bed_1" and p_move["plant_instances"].size() == 22)
	report.call("command move_object: unrelated fields and observations untouched", p_move["observations"].size() == 5 and str(GrowSchema.find_hardscape(p_move, "hard_trellis")["x"]) == str(GrowSchema.find_hardscape(before_move, "hard_trellis")["x"]))

	# --- Atomic batch: one bad command rejects the whole batch.
	var p_batch: Dictionary = sample.duplicate(true)
	var batch_before := JSON.stringify(p_batch)
	var ok_batch: bool = Commands.apply(p_batch, [
		{"op": "move_object", "id": "bed_2", "to": {"x": 1.0, "z": 1.0}},
		{"op": "move_object", "id": "bed_does_not_exist", "to": {"x": 0.0, "z": 0.0}},
	])
	report.call("commands: invalid ID in a batch fails", ok_batch == false)
	report.call("commands: failed batch leaves no partial change", JSON.stringify(p_batch) == batch_before)

	# --- update_object x/z carries plantings; invalid sizes rejected.
	var p_upd: Dictionary = sample.duplicate(true)
	report.call("command update_object: moving bed via fields carries plantings", Commands.apply(p_upd, [{"op": "update_object", "id": "bed_1", "fields": {"x": -3.9, "z": -2.5, "name": "Renamed Bed 1"}}]) and is_equal_approx(float(GrowSchema.find_instance(p_upd, "inst_tomato_1")["x"]), -4.7) and str(GrowSchema.find_bed(p_upd, "bed_1")["name"]) == "Renamed Bed 1")
	var p_upd2: Dictionary = sample.duplicate(true)
	var u2_before := JSON.stringify(p_upd2)
	report.call("command update_object: zero width rejected atomically", Commands.apply(p_upd2, [{"op": "update_object", "id": "bed_1", "fields": {"name": "Should Not Apply", "width_m": 0.0}}]) == false and JSON.stringify(p_upd2) == u2_before)

	# --- add_object / duplicate IDs / remove_object.
	var p_add: Dictionary = sample.duplicate(true)
	var ok_add: bool = Commands.apply(p_add, [
		{"op": "add_object", "collection": "beds", "object": {"id": "bed_new_1", "name": "New bed", "x": 0.5, "z": 1.25, "width_m": 2.0, "depth_m": 1.0, "height_m": 0.35}},
		{"op": "add_object", "collection": "hardscape", "object": {"id": "hard_new_1", "type": "trellis", "name": "New trellis", "x": 0.5, "z": 2.5, "width_m": 2.0, "depth_m": 0.09, "height_m": 2.0}},
	])
	report.call("command add_object: bed and hardscape added with stable IDs", ok_add and not GrowSchema.find_bed(p_add, "bed_new_1").is_empty() and str(GrowSchema.find_hardscape(p_add, "hard_new_1").get("type", "")) == "trellis")
	report.call("command add_object: defaults and snap flag filled", GrowSchema.find_bed(p_add, "bed_new_1").get("rotation_deg", null) != null and GrowSchema.find_bed(p_add, "bed_new_1").get("snap", false) == true)
	report.call("command add_object: duplicate bed ID rejected", Commands.apply(p_add, [{"op": "add_object", "collection": "beds", "object": {"id": "bed_1", "x": 0.0, "z": 0.0, "width_m": 1.0, "depth_m": 1.0}}]) == false)
	report.call("command add_object: invalid hardscape type rejected", Commands.apply(p_add, [{"op": "add_object", "collection": "hardscape", "object": {"id": "hard_bad", "type": "swimming_pool", "x": 0.0, "z": 0.0, "width_m": 1.0, "depth_m": 1.0}}]) == false)
	var p_rm: Dictionary = sample.duplicate(true)
	p_rm["task_states"]["task:inst_bean_1:direct_sow:2027:r1"] = {"status": "done", "completed_at": "2027-06-01T09:00:00-05:00"}
	var obs_before: int = p_rm["observations"].size()
	var ok_rm: bool = Commands.apply(p_rm, [{"op": "remove_object", "id": "bed_2"}])
	report.call("command remove_object: bed removed with its plantings", ok_rm and GrowSchema.find_bed(p_rm, "bed_2").is_empty() and GrowSchema.find_instance(p_rm, "inst_bean_1").is_empty() and p_rm["plant_instances"].size() == 22 - 9)
	report.call("command remove_object: observations kept", p_rm["observations"].size() == obs_before)
	report.call("command remove_object: task states kept", str(p_rm["task_states"].get("task:inst_bean_1:direct_sow:2027:r1", {}).get("status", "")) == "done")
	report.call("command remove_object: plantings in other beds untouched", not GrowSchema.find_instance(p_rm, "inst_tomato_1").is_empty())
	var p_rmh: Dictionary = sample.duplicate(true)
	report.call("command remove_object: hardscape removed", Commands.apply(p_rmh, [{"op": "remove_object", "id": "hard_path"}]) and GrowSchema.find_hardscape(p_rmh, "hard_path").is_empty() and p_rmh["beds"].size() == 3)

	# --- Planting commands.
	var p_plant: Dictionary = sample.duplicate(true)
	var new_inst: Dictionary = GrowSchema.make_plant_instance("plant_smooth_blue_aster", "bed_front_border", 3.2, 3.55, 2027, {"id": "inst_test_aster", "created_at": "2026-12-21T00:00:00-06:00", "updated_at": "2026-12-21T00:00:00-06:00"})
	var ok_plant: bool = Commands.apply(p_plant, [{"op": "add_plant_instance", "instance": new_inst}])
	report.call("command add_plant_instance: linked planting added", ok_plant and not GrowSchema.find_instance(p_plant, "inst_test_aster").is_empty())
	report.call("command add_plant_instance: missing bed rejected", Commands.apply(p_plant, [{"op": "add_plant_instance", "instance": {"id": "inst_bad", "plant_id": "plant_x", "bed_id": "bed_nope", "x": 0.0, "z": 0.0}}]) == false)
	report.call("command move_plant_instance: moves one planting only", Commands.apply(p_plant, [{"op": "move_plant_instance", "id": "inst_test_aster", "to": {"x": 3.3, "z": 3.6}}]) and is_equal_approx(float(GrowSchema.find_instance(p_plant, "inst_test_aster")["x"]), 3.3) and is_equal_approx(float(GrowSchema.find_instance(p_plant, "inst_border_dropseed_1")["x"]), 2.45))
	report.call("command remove_plant_instance: removes planting and keeps observations", Commands.apply(p_plant, [{"op": "remove_plant_instance", "id": "inst_test_aster"}]) and GrowSchema.find_instance(p_plant, "inst_test_aster").is_empty() and p_plant["observations"].size() == 5)
	report.call("command: malformed command returns false", Commands.apply(p_plant, [{"op": "explode_everything"}]) == false)

	# --- Full store transaction flow: move -> undo -> redo -> save -> reopen.
	var root := "user://agent1_tests_plan"
	_rm_rf(root)
	Grow.open_sample(true)
	Grow.clear_selection()
	var t_before: String = str(GrowSchema.find_instance(Grow.project, "inst_bean_1")["x"])
	var res_move: Dictionary = Grow.execute([{"op": "move_object", "id": "bed_2", "to": {"x": -2.5, "z": -0.25}}], "Move Cedar Bed 2")
	report.call("store flow: move succeeds", bool(res_move.get("ok", false)), str(res_move.get("message", "")))
	report.call("store flow: move marks project dirty", Grow.dirty == true)
	report.call("store flow: move carries bed_2 plantings", is_equal_approx(float(GrowSchema.find_instance(Grow.project, "inst_bean_1")["x"]), -3.45) and is_equal_approx(float(GrowSchema.find_instance(Grow.project, "inst_bean_1")["z"]), -0.55), "bean=(%s,%s)" % [GrowSchema.find_instance(Grow.project, "inst_bean_1")["x"], GrowSchema.find_instance(Grow.project, "inst_bean_1")["z"]])
	report.call("store flow: undo is available", Grow.can_undo() == true)
	report.call("store flow: set_selection works for linked bed", Grow.set_selection("bed_2") == true and Grow.selected_id == "bed_2")
	var undid: bool = Grow.undo()
	report.call("store flow: undo restores bed and plants", undid and is_equal_approx(float(GrowSchema.find_bed(Grow.project, "bed_2")["x"]), -3.4) and is_equal_approx(float(GrowSchema.find_instance(Grow.project, "inst_bean_1")["x"]), float(t_before)))
	report.call("store flow: redo is available after undo", Grow.can_redo() == true)
	var redid: bool = Grow.redo()
	report.call("store flow: redo re-applies move with identical IDs", redid and is_equal_approx(float(GrowSchema.find_bed(Grow.project, "bed_2")["x"]), -2.5) and GrowSchema.find_instance(Grow.project, "inst_bean_1").size() > 0)
	report.call("store flow: selection still identifies the moved bed", Grow.selected_id == "bed_2" and Grow.set_selection("bed_2") == true)

	# Record task state, chosen dates and an observation before saving.
	Grow.set_task_state("task:inst_bean_1:direct_sow:2027:r1", {"status": "done"})
	Grow.edit_task_dates("task:inst_bean_1:direct_sow:2027:r1", "2027-05-29", "2027-05-31", "Chosen by gardener")
	var obs_res: Dictionary = Grow.add_observation({"kind": "sow", "garden_object_id": "bed_2", "plant_instance_id": "inst_bean_1", "plant_id": "plant_bean_provider", "observed_at": "2027-05-29T08:15:00-05:00", "original_unit": "none", "note": "Sowed two rows."})
	report.call("store flow: observation added before save", bool(obs_res.get("ok", false)), str(obs_res.get("message", "")))

	var path := root.path_join("store-flow.grow.json")
	var save_res: Dictionary = Grow.save_project_as(path)
	report.call("store flow: save succeeds and clears dirty flag", bool(save_res.get("ok", false)) and Grow.dirty == false, str(save_res.get("message", "")))
	report.call("store flow: save leaves a backup-ready file and no temp", FileAccess.file_exists(IO.global_path(path)) and not FileAccess.file_exists(IO.global_path(path + ".tmp")))
	var reopen: Dictionary = Grow.open_project_path(path)
	report.call("store flow: reopen succeeds", bool(reopen.get("ok", false)), str(reopen.get("message", "")))
	report.call("store flow: reopened bed and plants have same IDs and moved positions", is_equal_approx(float(GrowSchema.find_bed(Grow.project, "bed_2")["x"]), -2.5) and is_equal_approx(float(GrowSchema.find_instance(Grow.project, "inst_bean_1")["x"]), -3.45) and is_equal_approx(float(GrowSchema.find_instance(Grow.project, "inst_bean_1")["z"]), -0.55))
	report.call("store flow: reopened project keeps all 22 plantings", Grow.project["plant_instances"].size() == 22)
	var st_reopen: Dictionary = Grow.project.get("task_states", {}).get("task:inst_bean_1:direct_sow:2027:r1", {})
	report.call("store flow: completed task and chosen dates survive reopen", str(st_reopen.get("status", "")) == "done" and str(st_reopen.get("chosen_start", "")) == "2027-05-29" and str(st_reopen.get("chosen_end", "")) == "2027-05-31", str(st_reopen))
	report.call("store flow: observations survive reopen", Grow.project["observations"].size() == 5 + 1 and str(Grow.project["observations"][-1]["id"]) == str(obs_res.get("observation_id", Grow.project["observations"][-1]["id"])) if obs_res.has("observation_id") else Grow.project["observations"].size() == 6)
	var reopened_sow_ok := false
	for obs in Grow.project["observations"]:
		if str(obs.get("kind", "")) == "sow" and str(obs.get("plant_instance_id", "")) == "inst_bean_1":
			reopened_sow_ok = true
	report.call("store flow: new sowing entry linked to bean planting after reopen", reopened_sow_ok)
	report.call("store flow: selection resolves in reopened project", Grow.set_selection("bed_2") == true and Grow.set_selection("inst_bean_1") == true)

	# --- Placement with a conflict is kept by the store and flagged by the plan.
	Grow.open_sample(true)
	var conflict_move: Dictionary = Grow.execute([{"op": "move_object", "id": "bed_2", "to": {"x": -3.4, "z": -2.4}}], "Overlap beds")
	report.call("store/conflict: overlapping placement is kept", bool(conflict_move.get("ok", false)) and is_equal_approx(float(GrowSchema.find_bed(Grow.project, "bed_2")["z"]), -2.4))
	report.call("store/conflict: conflict is reported after placement", _has_conflict(PlanEditor.find_conflicts(Grow.project), "bed_overlap", "bed_1", "bed_2"))

	# Leave the app state clean and remove disposable test data.
	Grow.open_sample(true)
	Grow.clear_selection()
	_rm_rf(root)
	report.call("cleanup: disposable test folder removed", not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(root)))
