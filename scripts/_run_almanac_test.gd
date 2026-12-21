extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	await process_frame
	var dir := DirAccess.open("res://tests")
	var files := []
	for f in dir.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			files.append(f)
	files.sort()
	for f in files:
		var s := load("res://tests/" + f)
		if s != null and s.new().has_method("run"):
			var t := s.new() as RefCounted
			if t != null:
				var ok := true
				t.run(func(n:String, ok2:bool, d:String="")->void: print("%s %s" % [n, (ok2 and ok) and "PASS" or "FAIL"]))
				print("== %s tests ==" % [f])
				break
	print("loaded and ran")
	quit(0)
