extends Node
## G.R.O.W. location search and climate resolver.
## Online: Open-Meteo geocoding. Offline: bundled presets + compact US index. No paid keys.

signal search_completed(results: Array)
signal search_failed(message: String)

const PRESETS_PATH := "res://assets/data/region_presets.json"
const CLIMATE_PATH := "res://assets/data/us_climate_normals.json"
const CACHE_PATH := "user://location_cache.json"
const GEOCODE_URL := "https://geocoding-api.open-meteo.com/v1/search"
const TIMEOUT_SEC := 6.0

var _http: HTTPRequest = null
var _pending_query: String = ""
var _cache: Dictionary = {}
var _anchors: Array = []

func _ready() -> void:
	_load_cache()
	_load_anchors()

func _load_anchors() -> void:
	var doc = _read_json(CLIMATE_PATH)
	if doc is Dictionary:
		var arr = doc.get("anchors", [])
		if arr is Array:
			_anchors = arr

func _load_cache() -> void:
	if FileAccess.file_exists(CACHE_PATH):
		var f := FileAccess.open(CACHE_PATH, FileAccess.READ)
		if f != null:
			var parsed = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				_cache = parsed

func _save_cache() -> void:
	var f := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_cache, "  "))
		f.close()

func search(query: String) -> void:
	## Debounced callers should cancel prior searches by calling cancel().
	cancel()
	var q := query.strip_edges()
	if q == "":
		search_completed.emit([])
		return
	# Offline fallback first for instant results.
	var offline := _offline_search(q)
	if _is_offline():
		search_completed.emit(offline)
		return
	_pending_query = q
	_http = HTTPRequest.new()
	_http.timeout = TIMEOUT_SEC
	add_child(_http)
	var url := "%s?name=%s&count=10&language=en&format=json" % [GEOCODE_URL, q.uri_encode()]
	var headers := PackedStringArray(["Accept: application/json", "User-Agent: G.R.O.W./1.0"])
	var err := _http.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_http.queue_free()
		_http = null
		search_completed.emit(offline)
		return
	_http.request_completed.connect(_on_completed.bind(q, offline))

func cancel() -> void:
	if _http != null:
		_http.cancel_request()
		_http.queue_free()
		_http = null
	_pending_query = ""

func _on_completed(result: int, status: int, _headers: PackedStringArray, body: PackedByteArray, query: String, offline: Array) -> void:
	if _http != null:
		_http.queue_free()
		_http = null
	if result != HTTPRequest.RESULT_SUCCESS or status < 200 or status >= 300:
		search_completed.emit(offline)
		return
	var text := body.get_string_from_utf8()
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		search_completed.emit(offline)
		return
	var results: Array = []
	var arr = parsed.get("results", [])
	if arr is Array:
		for r in arr:
			if not (r is Dictionary):
				continue
			results.append(_to_location(r))
	_cache_results(results)
	search_completed.emit(results if not results.is_empty() else offline)

func _to_location(r: Dictionary) -> Dictionary:
	var lat := float(r.get("latitude", 0.0))
	var lon := float(r.get("longitude", 0.0))
	var nm := str(r.get("name", ""))
	var ad := str(r.get("admin1", ""))
	var cc := str(r.get("country_code", ""))
	var lbl := nm
	if ad != "":
		lbl += ", " + ad
	if cc != "":
		lbl += ", " + cc
	return {
		"id": "resolved_%s" % str(r.get("id", "")),
		"name": nm,
		"label": lbl,
		"admin1": ad,
		"country_code": cc,
		"lat": lat,
		"lon": lon,
		"timezone": str(r.get("timezone", "UTC")),
		"usda_zone": _estimate_zone(lat, lon),
		"last_spring_frost_md": _estimate_spring(lat, lon),
		"first_fall_frost_md": _estimate_fall(lat, lon),
		"climate_source": "resolved",
		"user_overrides": null,
	}

func _nearest_anchor(lat: float, lon: float) -> Dictionary:
	if _anchors.is_empty():
		_load_anchors()
	var best: Dictionary = {}
	var best_d := INF
	for a in _anchors:
		if not (a is Dictionary):
			continue
		var d := _haversine(lat, lon, float(a.get("lat", 0.0)), float(a.get("lon", 0.0)))
		if d < best_d:
			best_d = d
			best = a
	return best

func _haversine(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
	const R := 3958.8 # miles
	var p1 := deg_to_rad(lat1)
	var p2 := deg_to_rad(lat2)
	var dphi := deg_to_rad(lat2 - lat1)
	var dlmb := deg_to_rad(lon2 - lon1)
	var a := sin(dphi * 0.5) * sin(dphi * 0.5) + cos(p1) * cos(p2) * sin(dlmb * 0.5) * sin(dlmb * 0.5)
	return 2.0 * R * atan2(sqrt(a), sqrt(1.0 - a))

func _estimate_zone(lat: float, lon: float) -> String:
	var a := _nearest_anchor(lat, lon)
	if a.is_empty():
		return "8a"
	return str(a.get("usda_zone", "8a"))

func _estimate_spring(lat: float, lon: float) -> String:
	var a := _nearest_anchor(lat, lon)
	if a.is_empty():
		return "04-01"
	return str(a.get("last_spring_frost_md", "04-01"))

func _estimate_fall(lat: float, lon: float) -> String:
	var a := _nearest_anchor(lat, lon)
	if a.is_empty():
		return "10-15"
	return str(a.get("first_fall_frost_md", "10-15"))

func _offline_search(query: String) -> Array:
	var out: Array = []
	var q := query.to_lower()
	# Presets.
	var presets_doc: Variant = _read_json(PRESETS_PATH)
	var presets: Array = []
	if presets_doc is Dictionary:
		presets = presets_doc.get("presets", [])
	for p in presets:
		if not (p is Dictionary):
			continue
		var name := str(p.get("name", "")).to_lower()
		var admin := str(p.get("admin1", "")).to_lower()
		if name.contains(q) or admin.contains(q) or str(p.get("id", "")).contains(q):
			out.append(_preset_to_location(p))
	# Direct lat, lon entry.
	var parts := query.split(",")
	if parts.size() == 2 and parts[0].strip_edges().is_valid_float() and parts[1].strip_edges().is_valid_float():
		var lat := float(parts[0].strip_edges())
		var lon := float(parts[1].strip_edges())
		out.append({
			"id": "custom_coords", "name": "Custom location", "label": "Custom location", "admin1": "", "country_code": "",
			"lat": lat, "lon": lon, "timezone": "UTC", "usda_zone": _estimate_zone(lat, lon),
			"last_spring_frost_md": _estimate_spring(lat, lon), "first_fall_frost_md": _estimate_fall(lat, lon),
			"climate_source": "resolved", "user_overrides": null,
		})
	return out

func _preset_to_location(p: Dictionary) -> Dictionary:
	var nm2 := str(p.get("name", ""))
	var ad2 := str(p.get("admin1", ""))
	var cc2 := str(p.get("country_code", ""))
	var lbl2 := nm2
	if ad2 != "":
		lbl2 += ", " + ad2
	if cc2 != "":
		lbl2 += ", " + cc2
	return {
		"id": str(p.get("id", "")),
		"name": nm2,
		"label": lbl2,
		"admin1": ad2,
		"country_code": cc2,
		"lat": float(p.get("lat", 0.0)),
		"lon": float(p.get("lon", 0.0)),
		"timezone": str(p.get("timezone", "UTC")),
		"usda_zone": str(p.get("usda_zone", "8a")),
		"last_spring_frost_md": str(p.get("last_spring_frost_md", "04-01")),
		"first_fall_frost_md": str(p.get("first_fall_frost_md", "10-15")),
		"climate_source": str(p.get("climate_source", "preset")),
		"user_overrides": null,
	}

func _cache_results(results: Array) -> void:
	for r in results:
		if r is Dictionary:
			_cache[str(r.get("id", ""))] = r
	_save_cache()

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary or parsed is Array):
		return {}
	return parsed if parsed != null else {}

func _is_offline() -> bool:
	var env := OS.get_environment("GROW_OFFLINE").strip_edges().to_lower()
	return env == "1" or env == "true" or env == "yes"