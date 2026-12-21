extends SceneTree
## Writes the bundled sample backyard to projects/sample-backyard.grow.json.
## Run: godot --headless --path . -s res://scripts/export_sample.gd

func _initialize() -> void:
	var builder = load("res://src/core/sample_project.gd")
	var p: Dictionary = builder.build()
	var out_path := "res://projects/sample-backyard.grow.json"
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		printerr("Could not write ", out_path)
		quit(1)
		return
	f.store_string(JSON.stringify(p, "  ") + "\n")
	f.close()
	print("Wrote ", out_path, " with ", p["beds"].size(), " beds, ", p["hardscape"].size(), " hardscape objects, ", p["plant_instances"].size(), " plant instances and ", p["observations"].size(), " observations.")
	quit(0)
