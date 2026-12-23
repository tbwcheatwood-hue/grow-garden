extends RefCounted
class_name GrowLibraryDB
## Offline-first library database: lazy packs, inverted search index, bookmarks/notes.

const MANIFEST_PATH := "res://assets/data/library/library_manifest.json"
const USER_DATA_PATH := "user://library_user_data.json"

static var _manifest: Dictionary = {}
static var _manifest_loaded: bool = false
static var _packs: Dictionary = {}  # category -> Array[entry]
static var _all_loaded: bool = false
static var _index: Dictionary = {}  # token -> Array[{id, weight}]
static var _index_built: bool = false
static var _user_data: Dictionary = {}
static var _user_loaded: bool = false

static func _read_json(path: String) -> Variant:
	if path.begins_with("res://") or path.begins_with("user://"):
		if not FileAccess.file_exists(path):
			return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var t := f.get_as_text()
	f.close()
	var p = JSON.parse_string(t)
	if not (p is Dictionary or p is Array):
		return null
	return p

static func _write_json(path: String, data: Variant) -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data, "  "))
	f.flush()
	f.close()
	# verify
	var check = JSON.parse_string(FileAccess.get_file_as_string(tmp))
	if not (check is Dictionary or check is Array):
		DirAccess.remove_absolute(tmp)
		return
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path + ".bak")
		DirAccess.copy_absolute(path, path + ".bak")
	DirAccess.remove_absolute(path)
	DirAccess.rename_absolute(tmp, path)

static func load_manifest() -> Dictionary:
	if _manifest_loaded:
		return _manifest.duplicate(true)
	var p = _read_json(MANIFEST_PATH)
	if p is Dictionary:
		_manifest = p
	else:
		_manifest = {"version": 1, "categories": []}
	_manifest_loaded = true
	return _manifest.duplicate(true)

static func _ensure_manifest() -> void:
	if not _manifest_loaded:
		load_manifest()

static func categories() -> Array:
	_ensure_manifest()
	var out: Array = []
	for c in _manifest.get("categories", []):
		if c is Dictionary:
			out.append(c.duplicate(true))
	return out

static func load_category(cat: String) -> Array:
	if _packs.has(cat):
		return (_packs[cat] as Array).duplicate(true)
	_ensure_manifest()
	var pack_path := ""
	for c in _manifest.get("categories", []):
		if c is Dictionary and str(c.get("id", "")) == cat:
			pack_path = str(c.get("pack_path", ""))
			break
	if pack_path == "":
		pack_path = "res://assets/data/library/%s.json" % cat
	var p = _read_json(pack_path)
	var entries: Array = []
	if p is Dictionary:
		var arr = p.get("entries", p.get("items", []))
		if arr is Array:
			for e in arr:
				if e is Dictionary:
					entries.append(GrowLibrarySchema.normalize_entry(e.duplicate(true)))
	elif p is Array:
		for e in p:
			if e is Dictionary:
				entries.append(GrowLibrarySchema.normalize_entry(e.duplicate(true)))
	_packs[cat] = entries
	_index_built = false
	return entries.duplicate(true)

static func ensure_all_loaded() -> void:
	if _all_loaded:
		return
	_ensure_manifest()
	for c in _manifest.get("categories", []):
		if c is Dictionary:
			load_category(str(c.get("id", "")))
	_all_loaded = true

static func all_entries() -> Array:
	ensure_all_loaded()
	var out: Array = []
	for cat in _packs.keys():
		for e in (_packs[cat] as Array):
			out.append(e.duplicate(true))
	return out

static func get_entry(id: String) -> Dictionary:
	if id == "":
		return {}
	ensure_all_loaded()
	for cat in _packs.keys():
		for e in (_packs[cat] as Array):
			if str(e.get("id", "")) == id:
				return (e as Dictionary).duplicate(true)
	return {}

static func _tokenize(s: String) -> Array:
	var out: Array = []
	var cur := ""
	for ch in s.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			cur += ch
		else:
			if cur != "" and cur.length() >= 2:
				out.append(cur)
			cur = ""
	if cur != "" and cur.length() >= 2:
		out.append(cur)
	return out

static func _build_index() -> void:
	if _index_built:
		return
	ensure_all_loaded()
	_index.clear()
	for cat in _packs.keys():
		for e in (_packs[cat] as Array):
			var eid := str(e.get("id", ""))
			var pairs: Array = []
			# title weight 3
			for t in _tokenize(str(e.get("title", ""))):
				pairs.append([t, 3])
			for t in _tokenize(str(e.get("scientific_name", ""))):
				pairs.append([t, 2])
			for a in e.get("aliases", []):
				for t in _tokenize(str(a)):
					pairs.append([t, 2])
			for s in e.get("symptoms", []):
				for t in _tokenize(str(s)):
					pairs.append([t, 3])
			for t in e.get("tags", []):
				for tok in _tokenize(str(t)):
					pairs.append([tok, 2])
			for t in _tokenize(str(e.get("summary", ""))):
				pairs.append([t, 1])
			for sec in e.get("sections", []):
				if sec is Dictionary:
					for t in _tokenize(str(sec.get("heading", ""))):
						pairs.append([t, 1])
					for t in _tokenize(str(sec.get("body", ""))):
						pairs.append([t, 1])
					for b in sec.get("bullets", []):
						for t in _tokenize(str(b)):
							pairs.append([t, 1])
			for p in pairs:
				var tok := str(p[0])
				var w := int(p[1])
				if not _index.has(tok):
					_index[tok] = []
				# accumulate weight per entry
				var arr: Array = _index[tok]
				var found := -1
				for i in range(arr.size()):
					if str(arr[i].get("id", "")) == eid:
						found = i
						break
				if found >= 0:
					arr[found]["w"] = int(arr[found].get("w", 0)) + w
				else:
					arr.append({"id": eid, "w": w})
	_index_built = true

static func _usda_zone(location: Dictionary) -> String:
	if location is Dictionary:
		return str(location.get("usda_zone", ""))
	return ""

static func _zone_number(z: String) -> int:
	# "8a" -> 8, "4-9" range handled by caller.
	var s := z.strip_edges().to_lower()
	var n := ""
	for ch in s:
		if ch >= "0" and ch <= "9":
			n += ch
		else:
			break
	return int(n) if n != "" else 0

static func _zone_matches(zones: Array, user_zone: String) -> bool:
	var umaj := _zone_number(user_zone)
	var usub := user_zone.strip_edges().to_lower()
	if usub.length() > 1 and usub[usub.length() - 1] in ["a", "b"]:
		usub = usub.substr(usub.length() - 1, 1)
	else:
		usub = ""
	for z in zones:
		var zs := str(z).strip_edges()
		if zs.to_lower() == "all":
			return true
		if "-" in zs:
			var parts := zs.split("-")
			if parts.size() == 2:
				var lo := _zone_number(str(parts[0]))
				var hi := _zone_number(str(parts[1]))
				if umaj >= lo and umaj <= hi:
					return true
				continue
		# exact or major match
		if zs.to_lower() == user_zone.to_lower():
			return true
		if _zone_number(zs) == umaj and umaj > 0:
			# sub-zone tie-break: 8a matches 8a/8b? allow major match
			return true
	return false

static func search(query: String, filters: Dictionary = {}) -> Array:
	_build_index()
	var qtokens := _tokenize(query)
	var cat_filter := str(filters.get("category", ""))
	var sub_filter := str(filters.get("subcategory", ""))
	var scale_filter := str(filters.get("scale", ""))
	var season_filter := str(filters.get("season", ""))
	var tier_filter := str(filters.get("evidence_tier", ""))
	var match_zone := bool(filters.get("match_active_zone", false))
	var bookmarked_only := bool(filters.get("bookmarked_only", false))
	var location: Dictionary = filters.get("location", {}) if filters.get("location") is Dictionary else {}
	var zone := _usda_zone(location) if match_zone else ""

	# candidate scoring
	var scores: Dictionary = {}  # id -> int
	if qtokens.is_empty():
		# no query: all entries pass with base score
		for e in all_entries():
			scores[str(e.get("id", ""))] = 1
	else:
		for tok in qtokens:
			if _index.has(tok):
				for hit in (_index[tok] as Array):
					var id := str(hit.get("id", ""))
					scores[id] = int(scores.get(id, 0)) + int(hit.get("w", 0))
	# also substring match on title for partial
	if not qtokens.is_empty():
		var ql := query.strip_edges().to_lower()
		for e in all_entries():
			var title := str(e.get("title", "")).to_lower()
			if title.find(ql) >= 0:
				var id := str(e.get("id", ""))
				scores[id] = int(scores.get(id, 0)) + 5

	# filter + collect
	var out: Array = []
	for e in all_entries():
		var eid := str(e.get("id", ""))
		if not scores.has(eid):
			continue
		if cat_filter != "" and str(e.get("category", "")) != cat_filter:
			continue
		if sub_filter != "" and str(e.get("subcategory", "")) != sub_filter:
			continue
		if scale_filter != "" and not (e.get("scale", []) as Array).has(scale_filter):
			continue
		if season_filter != "" and not (e.get("seasons", []) as Array).has(season_filter):
			continue
		if tier_filter != "" and str(e.get("evidence_tier", "")) != tier_filter:
			continue
		if bookmarked_only and not is_bookmarked(eid):
			continue
		if match_zone and zone != "":
			var zones: Array = e.get("usda_zones", [])
			if not zones.is_empty() and not zones.has("all"):
				if not _zone_matches(zones, zone):
					continue
		out.append({"entry": e, "score": int(scores.get(eid, 0))})

	out.sort_custom(func(a, b):
		return int(b.get("score", 0)) < int(a.get("score", 0))
	)
	var res: Array = []
	for r in out:
		res.append((r as Dictionary).get("entry"))
	return res

static func diagnose_by_symptoms(query: String, crop_filter: String = "") -> Array:
	_build_index()
	var qtokens := _tokenize(query)
	var scores: Dictionary = {}
	for tok in qtokens:
		if _index.has(tok):
			for hit in (_index[tok] as Array):
				var id := str(hit.get("id", ""))
				# boost entries that have symptoms
				var e := get_entry(id)
				var boost := 1
				if e is Dictionary and not (e.get("symptoms", []) as Array).is_empty():
					boost = 2
				scores[id] = int(scores.get(id, 0)) + int(hit.get("w", 0)) * boost
	# also substring on symptoms
	var ql := query.strip_edges().to_lower()
	for e in all_entries():
		for s in e.get("symptoms", []):
			if str(s).to_lower().find(ql) >= 0:
				var id := str(e.get("id", ""))
				scores[id] = int(scores.get(id, 0)) + 6
	var out: Array = []
	for eid in scores.keys():
		var e := get_entry(str(eid))
		if e.is_empty():
			continue
		if crop_filter != "" and not (e.get("linked_plant_ids", []) as Array).has(crop_filter):
			# allow general pest/disease entries without linked plants
			if not (e.get("linked_plant_ids", []) as Array).is_empty():
				continue
		out.append({"entry": e, "score": int(scores.get(eid, 0))})
	out.sort_custom(func(a, b):
		return int(b.get("score", 0)) < int(a.get("score", 0))
	)
	var res: Array = []
	for r in out:
		res.append((r as Dictionary).get("entry"))
	return res

static func search_for_ai_context(query: String, limit: int = 3, max_chars: int = 2400) -> String:
	var res := search(query, {})
	var parts: Array = []
	var total := 0
	var count := 0
	for e in res:
		if count >= limit:
			break
		var title := str(e.get("title", ""))
		var summary := str(e.get("summary", ""))
		var block := "## %s\n%s\n" % [title, summary]
		# add first section body maybe
		var secs: Array = e.get("sections", [])
		if not secs.is_empty() and secs[0] is Dictionary:
			var body := str((secs[0] as Dictionary).get("body", ""))
			if body != "":
				block += body + "\n"
		if total + block.length() > max_chars:
			break
		parts.append(block)
		total += block.length()
		count += 1
	return "\n".join(parts)

# ---- user data ----
static func _load_user() -> void:
	if _user_loaded:
		return
	var p = _read_json(USER_DATA_PATH)
	if p is Dictionary:
		_user_data = p
	else:
		_user_data = {"bookmarks": [], "recent": [], "notes": {}, "pinned_by_bed": {}}
	if not _user_data.has("bookmarks"): _user_data["bookmarks"] = []
	if not _user_data.has("recent"): _user_data["recent"] = []
	if not _user_data.has("notes"): _user_data["notes"] = {}
	if not _user_data.has("pinned_by_bed"): _user_data["pinned_by_bed"] = {}
	_user_loaded = true

static func _save_user() -> void:
	_load_user()
	_write_json(USER_DATA_PATH, _user_data)

static func is_bookmarked(id: String) -> bool:
	_load_user()
	return (_user_data.get("bookmarks", []) as Array).has(id)

static func list_bookmarks() -> Array:
	_load_user()
	return (_user_data.get("bookmarks", []) as Array).duplicate(true)

static func set_bookmark(id: String, value: bool) -> void:
	_load_user()
	var bm: Array = _user_data.get("bookmarks", [])
	if value:
		if not bm.has(id):
			bm.append(id)
	else:
		bm.erase(id)
	_user_data["bookmarks"] = bm
	_save_user()

static func recently_viewed(id: String) -> void:
	_load_user()
	var rec: Array = _user_data.get("recent", [])
	rec.erase(id)
	rec.push_front(id)
	if rec.size() > 50:
		rec = rec.slice(0, 50)
	_user_data["recent"] = rec
	_save_user()

static func get_recent() -> Array:
	_load_user()
	return (_user_data.get("recent", []) as Array).duplicate(true)

static func get_notes(id: String) -> String:
	_load_user()
	var n = _user_data.get("notes", {})
	if n is Dictionary:
		return str(n.get(id, ""))
	return ""

static func set_notes(id: String, text: String) -> void:
	_load_user()
	var n: Dictionary = _user_data.get("notes", {})
	n[id] = text
	_user_data["notes"] = n
	_save_user()

static func pin_to_bed(bed_id: String, entry_id: String) -> void:
	_load_user()
	var m: Dictionary = _user_data.get("pinned_by_bed", {})
	if not m.has(bed_id):
		m[bed_id] = []
	var arr: Array = m[bed_id]
	if not arr.has(entry_id):
		arr.append(entry_id)
	m[bed_id] = arr
	_user_data["pinned_by_bed"] = m
	_save_user()

static func unpin_from_bed(bed_id: String, entry_id: String) -> void:
	_load_user()
	var m: Dictionary = _user_data.get("pinned_by_bed", {})
	if m.has(bed_id):
		var arr: Array = m[bed_id]
		arr.erase(entry_id)
		m[bed_id] = arr
		_user_data["pinned_by_bed"] = m
		_save_user()

static func pins_for_bed(bed_id: String) -> Array:
	_load_user()
	var m: Dictionary = _user_data.get("pinned_by_bed", {})
	if m.has(bed_id):
		return (m[bed_id] as Array).duplicate(true)
	return []