extends RefCounted
class_name GrowJournal
## Garden journal core. Wraps project.journal_entries with search/filter, yield rollups,
## germination averages and safe local photo copying. All writes go through Grow store commands.

static func entries(project: Dictionary) -> Array:
	return project.get("journal_entries", []).duplicate(true)

static func find(project: Dictionary, id: String) -> Dictionary:
	for je in project.get("journal_entries", []):
		if str(je.get("id", "")) == id:
			return je.duplicate(true)
	return {}

static func search(project: Dictionary, filters: Dictionary = {}) -> Array:
	var out: Array = []
	var bed_id := str(filters.get("bed_id", ""))
	var planting_id := str(filters.get("planting_id", ""))
	var category := str(filters.get("category", ""))
	var plant_id := str(filters.get("plant_id", ""))
	var date_from := str(filters.get("date_from", ""))
	var date_to := str(filters.get("date_to", ""))
	var season := int(filters.get("season", 0))
	for je in project.get("journal_entries", []):
		if not (je is Dictionary):
			continue
		if bed_id != "" and str(je.get("bed_id", "")) != bed_id:
			continue
		if planting_id != "" and str(je.get("planting_id", "")) != planting_id:
			continue
		if category != "" and str(je.get("category", "")) != category:
			continue
		if plant_id != "" and str(je.get("plant_id", "")) != plant_id:
			continue
		var d := str(je.get("date_iso", ""))
		if date_from != "" and d < date_from:
			continue
		if date_to != "" and d > date_to:
			continue
		if season > 0 and d.substr(0, 4) != str(season):
			continue
		out.append(je.duplicate(true))
	out.sort_custom(func(a, b): return str(a.get("date_iso", "")) > str(b.get("date_iso", "")))
	return out

static func yield_rollup(project: Dictionary) -> Dictionary:
	var by_crop: Dictionary = {}
	var by_bed: Dictionary = {}
	var by_year: Dictionary = {}
	var total_g: float = 0.0
	for je in project.get("journal_entries", []):
		if not (je is Dictionary):
			continue
		if str(je.get("category", "")) != "harvest":
			continue
		var w = je.get("harvest_weight_g", null)
		if w == null:
			continue
		var weight := float(w)
		total_g += weight
		var pid := str(je.get("plant_id", ""))
		var bid := str(je.get("bed_id", ""))
		var yr := str(je.get("date_iso", "")).substr(0, 4)
		if not by_crop.has(pid):
			by_crop[pid] = 0.0
		by_crop[pid] += weight
		if not by_bed.has(bid):
			by_bed[bid] = 0.0
		by_bed[bid] += weight
		if not by_year.has(yr):
			by_year[yr] = 0.0
		by_year[yr] += weight
	return {"by_crop": by_crop, "by_bed": by_bed, "by_year": by_year, "total_g": total_g}

static func germination_average(project: Dictionary) -> float:
	var sum := 0.0
	var n := 0
	for je in project.get("journal_entries", []):
		if not (je is Dictionary):
			continue
		if str(je.get("category", "")) != "germination":
			continue
		var g = je.get("germination_pct", null)
		if g == null:
			continue
		sum += float(g)
		n += 1
	if n == 0:
		return 0.0
	return sum / float(n)

static func copy_photo(project_id: String, source_path: String) -> Dictionary:
	var abs_src := ProjectSettings.globalize_path(source_path) if source_path.begins_with("user://") or source_path.begins_with("res://") else source_path
	if not FileAccess.file_exists(abs_src):
		return {"ok": false, "message": "Photo file not found."}
	var ext := abs_src.get_extension().to_lower()
	if not ["png", "jpg", "jpeg", "webp"].has(ext):
		return {"ok": false, "message": "Use PNG, JPEG or WebP."}
	var bytes := FileAccess.get_file_as_bytes(abs_src)
	if bytes.is_empty():
		return {"ok": false, "message": "Photo is empty."}
	var img := Image.new()
	var err := img.load(abs_src)
	if err != OK or img.get_width() <= 0 or img.get_height() <= 0:
		return {"ok": false, "message": "Photo could not be read."}
	var dir := "user://journal_media/%s" % project_id
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var photo_id := GrowSchema.new_id("jm")
	var filename := "%s.%s" % [photo_id, ("jpg" if ext == "jpeg" else ext)]
	var dst := dir.path_join(filename)
	var copy_err := DirAccess.copy_absolute(abs_src, ProjectSettings.globalize_path(dst))
	if copy_err != OK:
		return {"ok": false, "message": "Could not copy photo."}
	return {"ok": true, "path": dst, "width": img.get_width(), "height": img.get_height()}