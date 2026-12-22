extends RefCounted
class_name GrowLibraryTests

const GrowLibraryDB = preload("res://src/core/library_db.gd")
const GrowLibrarySchema = preload("res://src/core/library_schema.gd")

func run(report: Callable) -> void:
	# manifest
	var m = GrowLibraryDB.load_manifest()
	report.call("library manifest loads", m is Dictionary and m.has("categories"), "")
	report.call("library has 10 categories", (m.get("categories", []) as Array).size() == 10, str((m.get("categories", []) as Array).size()))

	# lazy load + cache
	var before = GrowLibraryDB.load_category("soil_amendments")
	report.call("category loads", before is Array and before.size() > 0, str(before.size()))
	var after = GrowLibraryDB.load_category("soil_amendments")
	report.call("category cached", after.size() == before.size(), "")

	GrowLibraryDB.ensure_all_loaded()
	var all = GrowLibraryDB.all_entries()
	report.call("library has 100+ entries", all.size() >= 100, str(all.size()))

	# unique ids
	var ids := {}
	var dup := false
	for e in all:
		var id := str(e.get("id", ""))
		if ids.has(id):
			dup = true
		ids[id] = true
	report.call("library ids unique", not dup, "")

	# schema conformance
	var bad_schema := 0
	for e in all:
		var err := GrowLibrarySchema.validate_entry(e)
		if err != "":
			bad_schema += 1
	report.call("library schema conformance", bad_schema == 0, str(bad_schema))

	# cross-link integrity
	var idset := {}
	for e in all:
		idset[str(e.get("id", ""))] = true
	var broken := 0
	for e in all:
		for rid in e.get("related_ids", []):
			if not idset.has(str(rid)):
				broken += 1
	report.call("library cross-links resolve", broken == 0, str(broken))

	# non-empty summary/sections/tags
	var empty := 0
	for e in all:
		if str(e.get("summary", "")).strip_edges() == "": empty += 1
		if (e.get("sections", []) as Array).is_empty(): empty += 1
		if (e.get("tags", []) as Array).is_empty(): empty += 1
	report.call("library no stub entries", empty == 0, str(empty))

	# search exact title
	var res = GrowLibraryDB.search("crimson clover", {})
	report.call("search finds crimson clover", res.size() > 0 and str(res[0].get("id", "")) == "cover.crimson_clover", str(res.size()))

	# symptom diagnosis
	var diag = GrowLibraryDB.diagnose_by_symptoms("blossom end black spot", "")
	report.call("diagnose returns results", diag.size() > 0, str(diag.size()))

	# scientific name match
	var sci = GrowLibraryDB.search("Trifolium incarnatum", {})
	report.call("search scientific name", sci.size() > 0, str(sci.size()))

	# faceted filtering scale
	var sc = GrowLibraryDB.search("", {"scale": "container"})
	var ok_scale := true
	for e in sc:
		if not (e.get("scale", []) as Array).has("container"):
			ok_scale = false
	report.call("filter by scale", ok_scale and sc.size() > 0, str(sc.size()))

	# bookmark round trip
	var first_id := str(all[0].get("id", ""))
	GrowLibraryDB.set_bookmark(first_id, true)
	report.call("bookmark set", GrowLibraryDB.is_bookmarked(first_id), "")
	GrowLibraryDB.set_bookmark(first_id, false)
	report.call("bookmark unset", not GrowLibraryDB.is_bookmarked(first_id), "")

	# notes round trip
	GrowLibraryDB.set_notes(first_id, "my note")
	report.call("notes save", GrowLibraryDB.get_notes(first_id) == "my note", "")
	GrowLibraryDB.set_notes(first_id, "")

	# recently viewed
	GrowLibraryDB.recently_viewed(first_id)
	report.call("recently viewed", (GrowLibraryDB.get_recent() as Array).has(first_id), "")

	# pin to bed
	GrowLibraryDB.pin_to_bed("bed_1", first_id)
	report.call("pin to bed", (GrowLibraryDB.pins_for_bed("bed_1") as Array).has(first_id), "")
	GrowLibraryDB.unpin_from_bed("bed_1", first_id)

	# search_for_ai_context
	var ctx = GrowLibraryDB.search_for_ai_context("compost", 2, 500)
	report.call("ai context returns text", ctx is String and ctx.length() > 0, str(ctx.length()))

	# entry lookup
	var e = GrowLibraryDB.get_entry(first_id)
	report.call("get_entry works", not e.is_empty(), "")
