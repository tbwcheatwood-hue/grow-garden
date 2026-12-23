extends SceneTree
## Headless validator for the offline Library data packs.
## Usage: godot --headless --path . -s res://scripts/validate_library.gd

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	await process_frame
	var db = load("res://src/core/library_db.gd")
	var schema = load("res://src/core/library_schema.gd")
	if db == null or schema == null:
		print("FAIL could not load library modules")
		quit(1)
		return
	db.ensure_all_loaded()
	var all = db.all_entries()
	var manifest = db.load_manifest()
	var cats = manifest.get("categories", [])
	print("== Library validation ==")
	print("Categories:", cats.size())
	var total := 0
	var by_cat := {}
	for c in cats:
		var cid := str(c.get("id", ""))
		var entries = db.load_category(cid)
		by_cat[cid] = entries.size()
		total += entries.size()
		print("  %s: %d" % [cid, entries.size()])
	print("Total entries:", total)

	# unique ids
	var ids := {}
	var dup := 0
	for e in all:
		var id := str(e.get("id", ""))
		if ids.has(id):
			dup += 1
		ids[id] = true
	# schema
	var bad := 0
	for e in all:
		var err = schema.validate_entry(e)
		if err != "":
			bad += 1
			print("  SCHEMA FAIL", str(e.get("id", "")), err)
	# cross links
	var broken := 0
	for e in all:
		for rid in e.get("related_ids", []):
			if not ids.has(str(rid)):
				broken += 1
				print("  BROKEN LINK", str(e.get("id", "")), "->", str(rid))
	# empty fields
	var empty := 0
	for e in all:
		if str(e.get("summary", "")).strip_edges() == "": empty += 1
		if (e.get("sections", []) as Array).is_empty(): empty += 1
		if (e.get("tags", []) as Array).is_empty(): empty += 1
		if (e.get("actionable_steps", []) as Array).is_empty(): empty += 1
	# calculator_id validity
	var valid_calc := {"raised_bed_soil":1,"raised_bed_volume":1,"compost_cn":1,"fertilizer_rate":1,"cover_crop_seed":1,"cover_crop_seed_rate":1,"irrigation_rainwater":1,"irrigation_runtime":1,"rainwater_catchment":1,"poultry_space_feed":1,"poultry_space":1,"":1}
	var bad_calc := 0
	for e in all:
		var cid := str(e.get("calculator_id", ""))
		if not valid_calc.has(cid):
			bad_calc += 1
			print("  BAD CALCULATOR", str(e.get("id", "")), cid)

	var ok := dup == 0 and bad == 0 and broken == 0 and empty == 0 and bad_calc == 0 and total >= 100
	print("Duplicates:", dup, "Schema failures:", bad, "Broken links:", broken, "Empty fields:", empty)
	if ok:
		print("VALIDATION PASSED")
		quit(0)
	else:
		print("VALIDATION FAILED")
		quit(1)
