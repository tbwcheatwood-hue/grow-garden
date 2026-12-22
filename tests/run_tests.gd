extends SceneTree
## G.R.O.W. headless test runner. Each tests/test_*.gd extends RefCounted:
##     func run(report: Callable) -> void
## and calls report.call("short test name", condition, "optional detail").

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await process_frame
	var dir := DirAccess.open("res://tests")
	var files: Array = []
	if dir != null:
		for f in dir.get_files():
			if f.begins_with("test_") and f.ends_with(".gd"):
				files.append(f)
	files.sort()
	var stats := {"total": 0, "failed": 0, "files": 0}
	var report := func(test_name: String, ok: bool, detail: String = "") -> void:
		stats["total"] += 1
		if ok:
			print("  PASS  ", test_name)
		else:
			stats["failed"] += 1
			print("  FAIL  ", test_name, ("  — " + detail) if detail != "" else "")
	print("== G.R.O.W. tests ==")
	for f in files:
		print("[", f, "]")
		var script = load("res://tests/" + f)
		if script == null:
			stats["total"] += 1
			stats["failed"] += 1
			print("  FAIL  could not load ", f)
			continue
		stats["files"] += 1
		var script_resource = load("res://tests/" + f)
		if script_resource == null:
			stats["total"] += 1
			stats["failed"] += 1
			print("  FAIL  could not load ", f)
			continue
		var inst: RefCounted = script_resource.new()
		if not inst.has_method("run"):
			stats["total"] += 1
			stats["failed"] += 1
			print("  FAIL  ", f, " has no run(report) method")
			continue
		inst.run(report)
	print("== %d tests, %d failed, %d files ==" % [stats["total"], stats["failed"], stats["files"]])
	quit(1 if stats["failed"] > 0 else 0)
