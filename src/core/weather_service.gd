extends Node
## G.R.O.W. weather autoload (`WeatherService`).
## Fetches the National Weather Service forecast + active alerts, caches responses honestly,
## and applies clearly labeled sample scenarios. It never touches tasks, dates, observations
## or plantings; the only project field it writes is `weather_cache`.

signal snapshot_changed(snapshot: Dictionary)
signal loading_changed(is_loading: bool)

const WEATHER_DIR := "user://weather"
const USER_CACHE_BASE := "user://weather_cache"

func _user_cache_path(loc: Dictionary) -> String:
	var key := _safe_key(loc)
	if key == "":
		key = "default"
	return USER_CACHE_BASE + "_" + key + ".json"
const POINTS_TIMEOUT_SEC := 8.0
const FORECAST_TIMEOUT_SEC := 8.0
const OPEN_METEO_BASE := "https://api.open-meteo.com/v1/forecast"
const MIN_REFRESH_GAP_SEC := 45
const VALID_SCENARIOS := ["sample", "cold_snap", "stale", "unavailable"]

var snapshot: Dictionary = {}
var loading: bool = false

var _scenario: String = ""
var _refreshing: bool = false
var _pending_force: bool = false
var _last_refresh_epoch: int = 0
var _last_attempt_error: String = ""

func _ready() -> void:
	_ensure_weather_dir()
	_scenario = ""
	# No network on startup. Today view (or the Refresh button) asks for a refresh.
	load_cached()
	var forced := _forced_scenario()
	if forced != "":
		_apply_scenario_now(forced)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func load_cached(location_override: Dictionary = {}) -> void:
	## Loads the best available local data without any network call:
	## valid NWS cache (cached/stale) -> labeled offline sample.
	var loc: Dictionary = location_override.duplicate(true) if not location_override.is_empty() else _location()
	var forced := _forced_scenario()
	if forced != "":
		_set_loading(false)
		_set_snapshot(GrowWeather.sample_snapshot(loc, GrowDates.today_iso(), forced))
		return
	var cache := _read_best_cache(loc)
	if not cache.is_empty():
		var prepared := GrowWeather.prepare_cached_snapshot(cache, 0, "Loaded from local cache. Refresh to check for a newer forecast.")
		if not prepared.is_empty():
			_set_snapshot(prepared)
			return
	var sample := GrowWeather.sample_snapshot(loc, GrowDates.today_iso(), "sample")
	if _is_offline():
		sample["error"] = "Offline mode — no network request was made. This is the labeled offline sample, not a forecast."
	else:
		sample["error"] = "No live forecast has been loaded yet. This is the labeled offline sample, not a forecast."
	_set_snapshot(sample)

func refresh(force: bool = false) -> void:
	## Fetches a fresh NWS forecast unless offline, forced to a scenario, or already refreshing.
	## Callers may `await` this function or call it without awaiting.
	var forced := _forced_scenario()
	if forced != "":
		_last_refresh_epoch = _now_epoch()
		_apply_scenario_now(forced)
		return
	if _refreshing:
		_pending_force = _pending_force or force
		return
	var now := _now_epoch()
	if not force and _last_refresh_epoch > 0 and now - _last_refresh_epoch < MIN_REFRESH_GAP_SEC:
		if snapshot.get("source", "") == "nws" and ["live", "cached"].has(str(snapshot.get("state", ""))):
			return
	var loc := _location()
	if _is_offline():
		_last_refresh_epoch = now
		_finish_failure(loc, "Offline mode — no network request was made.")
		return
	_refreshing = true
	_pending_force = false
	_last_refresh_epoch = now
	_set_loading(true)
	var result: Dictionary = await _fetch_live(loc)
	_refreshing = false
	_set_loading(false)
	if bool(result.get("ok", false)):
		var fresh: Dictionary = result["snapshot"]
		_set_snapshot(fresh)
		if ["live", "cached"].has(str(fresh.get("state", ""))):
			_persist_cache(fresh)
		else:
			# A stale response is shown honestly but does not replace a better stored cache.
			pass
		_last_attempt_error = ""
		var pending := _pending_force
		_pending_force = false
		# While a refresh was running another forced refresh was requested. One retry is enough
		# to debounce rapid forecast updates; failure states never loop.
		if pending and str(fresh.get("state", "")) == "stale":
			refresh(true)
		return
	_pending_force = false
	_finish_failure(loc, str(result.get("error", "Weather refresh failed.")))

func apply_scenario(name: String) -> Dictionary:
	## Forces a labeled scenario for demos/tests. Never writes the project cache.
	var sc := name.strip_edges().to_lower()
	if sc == "live":
		_scenario = ""
		refresh(true)
		return snapshot
	if not VALID_SCENARIOS.has(sc):
		sc = "sample"
	_scenario = sc
	return _apply_scenario_now(sc)

func restore_live_scenario() -> void:
	## Leaves the forced scenario and tries a real refresh. Offline, this falls back honestly.
	_scenario = ""
	_pending_force = false
	_last_refresh_epoch = 0
	var forced := _forced_scenario()
	if forced != "":
		_apply_scenario_now(forced)
		return
	refresh(true)

func set_snapshot(s: Dictionary) -> void:
	## Used by tests or an external producer. Only marks live when the snapshot itself is an
	## honest fresh NWS snapshot; sample and unavailable snapshots keep their own labels.
	_set_snapshot(s.duplicate(true))

func current_scenario() -> String:
	return str(snapshot.get("scenario", ""))

# ---------------------------------------------------------------------------
# Internal: forced scenario and snapshot emission
# ---------------------------------------------------------------------------

func _apply_scenario_now(sc: String) -> Dictionary:
	var s := GrowWeather.sample_snapshot(_location(), GrowDates.today_iso(), sc)
	if sc == "unavailable":
		s["error"] = "Weather unavailable. No forecast or cached weather is shown."
	elif sc == "sample":
		s["error"] = "Showing the bundled offline sample. It is not a forecast and did not come from the National Weather Service."
	elif sc == "cold_snap":
		s["error"] = "Showing the cold-snap demo scenario. Watch cards respond to it; your dates, completed tasks and observations do not change."
	elif sc == "stale":
		s["error"] = "Showing the stale-cache demo scenario. It is not a current forecast."
	_set_snapshot(s)
	return snapshot

func _forced_scenario() -> String:
	if _scenario != "" and VALID_SCENARIOS.has(_scenario):
		return _scenario
	var env := OS.get_environment("GROW_WEATHER_SCENARIO").strip_edges().to_lower()
	if VALID_SCENARIOS.has(env):
		return env
	return ""

func _set_snapshot(s: Dictionary) -> void:
	snapshot = s.duplicate(true)
	snapshot_changed.emit(snapshot)

func _set_loading(value: bool) -> void:
	if loading == value:
		return
	loading = value
	loading_changed.emit(loading)

func _grow() -> Node:
	return get_node_or_null("/root/Grow")

func _location() -> Dictionary:
	var g := _grow()
	if g != null and not g.project.is_empty():
		var loc: Dictionary = g.project.get("location", {}).duplicate(true)
		var reg: Dictionary = g.project.get("region", {})
		loc["region_id"] = str(reg.get("id", GrowSchema.REGION_ID))
		loc["timezone"] = str(loc.get("timezone", reg.get("timezone", "America/New_York")))
		if not loc.has("latitude"):
			loc["latitude"] = reg.get("latitude", 33.9237)
		if not loc.has("longitude"):
			loc["longitude"] = reg.get("longitude", -84.8408)
		if not loc.has("label"):
			loc["label"] = reg.get("label", "Selected location")
		return loc
	return {
		"region_id": GrowSchema.REGION_ID, "label": "Dallas, GA (sample location)",
		"latitude": 33.9237, "longitude": -84.8408, "timezone": "America/New_York", "mode": "demo",
	}

func _is_offline() -> bool:
	var env := OS.get_environment("GROW_OFFLINE").strip_edges().to_lower()
	return env == "1" or env == "true" or env == "yes"

func _now_epoch() -> int:
	return int(Time.get_unix_time_from_system())

func _now_iso() -> String:
	return GrowDates.now_utc_iso()

# ---------------------------------------------------------------------------
# Internal: cache handling
# ---------------------------------------------------------------------------

func _to_float(v, fallback: float = 0.0) -> float:
	if v is int or v is float:
		return float(v)
	if v is String and str(v).strip_edges().is_valid_float():
		return float(str(v).strip_edges())
	return fallback

func _persist_agronomy_cache(loc: Dictionary, agr: Dictionary) -> void:
	_ensure_weather_dir()
	var path := "%s/agronomy_%s.json" % [WEATHER_DIR, _safe_key(loc)]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"location_key": _loc_key(loc), "fetched_at": str(agr.get("fetched_at", "")), "agronomy": agr}, "  ") + "\n")
		f.close()

func _read_agronomy_cache(loc: Dictionary) -> Dictionary:
	var path := "%s/agronomy_%s.json" % [WEATHER_DIR, _safe_key(loc)]
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return {}
	if parsed.get("agronomy", null) is Dictionary:
		return parsed["agronomy"].duplicate(true)
	return {}

func _ensure_weather_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(WEATHER_DIR))

func _loc_key(loc: Dictionary) -> String:
	if loc.has("region_id") and str(loc["region_id"]) != "":
		return str(loc["region_id"])
	return GrowSchema.REGION_ID

func _is_valid_nws_cache(cache, loc: Dictionary) -> bool:
	if not (cache is Dictionary):
		return false
	if str(cache.get("source", "")) != "nws":
		return false
	if not (cache.get("periods", null) is Array) or cache.get("periods", []).is_empty():
		return false
	if str(cache.get("location_key", "")) != _loc_key(loc):
		return false
	if GrowDates.parse_iso_to_utc(str(cache.get("fetched_at", ""))) <= 0:
		return false
	return true

func _read_project_cache(loc: Dictionary) -> Dictionary:
	var g := _grow()
	if g == null or g.project.is_empty():
		return {}
	var cache = g.project.get("weather_cache", null)
	if _is_valid_nws_cache(cache, loc):
		return cache.duplicate(true)
	return {}

func _read_user_cache(loc: Dictionary) -> Dictionary:
	var cache_path := _user_cache_path(loc)
	if not FileAccess.file_exists(cache_path):
		# Legacy single-file cache fallback.
		if FileAccess.file_exists(USER_CACHE_BASE + ".json"):
			cache_path = USER_CACHE_BASE + ".json"
	if not FileAccess.file_exists(cache_path):
		return {}
	var f := FileAccess.open(cache_path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if _is_valid_nws_cache(parsed, loc):
		return parsed.duplicate(true)
	return {}

func _read_best_cache(loc: Dictionary) -> Dictionary:
	var project_cache := _read_project_cache(loc)
	var user_cache := _read_user_cache(loc)
	if project_cache.is_empty():
		return user_cache
	if user_cache.is_empty():
		return project_cache
	# Both are valid for this location. Prefer the newer fetch; the older may be a testing cache.
	var pa := GrowDates.parse_iso_to_utc(str(project_cache.get("fetched_at", "")))
	var ua := GrowDates.parse_iso_to_utc(str(user_cache.get("fetched_at", "")))
	return project_cache if pa >= ua else user_cache

func _persist_cache(fresh: Dictionary) -> void:
	## Writes only the weather snapshot. In the project this touches `weather_cache` only;
	## Grow.set_weather_cache does not change tasks, observations, dates or dirty state.
	var g := _grow()
	if g != null and not g.project.is_empty():
		g.set_weather_cache(fresh)
	_ensure_weather_dir()
	var lk := str(fresh.get("location_key", ""))
	if lk == "":
		lk = "default"
	var safe := ""
	for ch in lk.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			safe += ch
	if safe == "":
		safe = "default"
	var cache_path := USER_CACHE_BASE + "_" + safe + ".json"
	var f := FileAccess.open(cache_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(fresh, "  ") + "\n")
		f.close()

func _finish_failure(loc: Dictionary, error_message: String) -> void:
	## Network failed or offline. Never show sample data as live and never erase a usable cache.
	_last_attempt_error = error_message
	_set_loading(false)
	var cache := _read_best_cache(loc)
	if not cache.is_empty():
		var prepared := GrowWeather.prepare_cached_snapshot(cache, 0, error_message)
		if not prepared.is_empty():
			_set_snapshot(prepared)
			return
	var sample := GrowWeather.sample_snapshot(loc, GrowDates.today_iso(), "sample")
	sample["error"] = error_message + " Showing the labeled offline sample, not a live forecast."
	_set_snapshot(sample)

# ---------------------------------------------------------------------------
# Internal: NWS network path
# ---------------------------------------------------------------------------

func _points_url(loc: Dictionary) -> String:
	var lat := float(loc.get("latitude", 33.9237))
	var lon := float(loc.get("longitude", -84.8408))
	return "%s/points/%.4f,%.4f" % [GrowWeather.NWS_POINTS_BASE, lat, lon]

func _alerts_url(loc: Dictionary) -> String:
	var lat := float(loc.get("latitude", 33.9237))
	var lon := float(loc.get("longitude", -84.8408))
	return "%s/alerts/active?point=%.4f,%.4f" % [GrowWeather.NWS_POINTS_BASE, lat, lon]

func _safe_key(loc: Dictionary) -> String:
	var raw := "%s_%.4f_%.4f" % [_loc_key(loc), float(loc.get("latitude", 33.9237)), float(loc.get("longitude", -84.8408))]
	var out := ""
	for ch in raw.to_lower():
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_":
			out += ch
		else:
			out += "_"
	return out

func _points_cache_path(loc: Dictionary) -> String:
	return "%s/points_%s.json" % [WEATHER_DIR, _safe_key(loc)]

func _read_points_cache(loc: Dictionary) -> Dictionary:
	var path := _points_cache_path(loc)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return {}
	if str(parsed.get("forecast_url", "")) == "" or not str(parsed.get("forecast_url", "")).begins_with("https://"):
		return {}
	if int(parsed.get("gridX", -1)) < 0 or int(parsed.get("gridY", -1)) < 0:
		return {}
	return parsed

func _write_points_cache(loc: Dictionary, points: Dictionary) -> void:
	_ensure_weather_dir()
	var f := FileAccess.open(_points_cache_path(loc), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(points, "  ") + "\n")
		f.close()

func _resolve_grid(loc: Dictionary) -> Dictionary:
	## Resolves the NWS grid through /points first. If /points fails, a previously resolved
	## points cache for the same coordinates is used. No hard-coded grid is silently substituted.
	var url := _points_url(loc)
	var res: Dictionary = await _get_json(url)
	if bool(res.get("ok", false)):
		var doc = res.get("data", null)
		var props: Dictionary = {}
		if doc is Dictionary and doc.get("properties", null) is Dictionary:
			props = doc["properties"]
		elif doc is Dictionary:
			props = doc
		var grid_id := str(props.get("gridId", "")).strip_edges()
		var gx := int(props.get("gridX", -1))
		var gy := int(props.get("gridY", -1))
		var forecast_url := str(props.get("forecast", "")).strip_edges()
		if grid_id != "" and gx >= 0 and gy >= 0 and forecast_url.begins_with("https://"):
			var points := {
				"gridId": grid_id, "gridX": gx, "gridY": gy,
				"forecast_url": forecast_url,
				"forecast_hourly_url": str(props.get("forecastHourly", "")),
				"forecast_zone": str(props.get("forecastZone", "")),
				"points_url": url, "fetched_at": _now_iso(),
			}
			_write_points_cache(loc, points)
			points["resolved_from"] = "network"
			return {"ok": true, "points": points, "error": ""}
		var detail_s := GrowWeather._nws_error_message(doc)
		var cached := _read_points_cache(loc)
		if not cached.is_empty():
			cached["resolved_from"] = "points_cache"
			cached["points_error"] = "NWS points lookup returned an unusable response" + ((": " + detail_s) if detail_s != "" else ".")
			return {"ok": true, "points": cached, "error": ""}
		return {"ok": false, "error": "NWS points lookup failed: " + (detail_s if detail_s != "" else "unusable grid response.")}
	# Network / HTTP failure on /points.
	var cached2 := _read_points_cache(loc)
	if not cached2.is_empty():
		cached2["resolved_from"] = "points_cache"
		cached2["points_error"] = str(res.get("error", "NWS points lookup failed."))
		return {"ok": true, "points": cached2, "error": ""}
	return {"ok": false, "error": str(res.get("error", "NWS points lookup failed."))}

func _get_json(url: String, timeout_sec: float = 8.0) -> Dictionary:
	## One short-timeout HTTPS GET. Returns {ok, status, data, text, error}. Never called offline.
	if _is_offline():
		return {"ok": false, "status": 0, "data": null, "text": "", "error": "Offline mode — no network request was made."}
	var last_result: Dictionary = {"ok": false, "status": 0, "data": null, "text": "", "error": ""}
	for attempt in range(3):
		var req := HTTPRequest.new()
		req.timeout = clampf(timeout_sec, 1.0, 8.0)
		req.accept_gzip = true
		add_child(req)
		var headers := PackedStringArray([
			"User-Agent: " + GrowWeather.USER_AGENT,
			"Accept: " + GrowWeather.NWS_ACCEPT,
		])
		var err := req.request(url, headers, HTTPClient.METHOD_GET)
		if err != OK:
			req.queue_free()
			last_result = {"ok": false, "status": 0, "data": null, "text": "", "error": "Could not start the weather request (%s)." % error_string(err)}
			break
		var res: Array = await req.request_completed
		req.queue_free()
		var result_code := int(res[0])
		var status := int(res[1])
		var body = res[3] if res.size() > 3 else PackedByteArray()
		var text := ""
		if body is PackedByteArray:
			text = body.get_string_from_utf8()
		elif body is String:
			text = body
		if result_code != HTTPRequest.RESULT_SUCCESS:
			var reason := "request failed"
			match result_code:
				HTTPRequest.RESULT_TIMEOUT:
					reason = "request timed out"
				HTTPRequest.RESULT_CANT_CONNECT:
					reason = "could not connect"
				HTTPRequest.RESULT_CANT_RESOLVE:
					reason = "could not resolve the host"
				HTTPRequest.RESULT_CONNECTION_ERROR:
					reason = "connection error"
				HTTPRequest.RESULT_NO_RESPONSE:
					reason = "no response"
				HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
					reason = "secure connection failed"
				HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
					reason = "response was too large"
			last_result = {"ok": false, "status": status, "data": null, "text": text, "error": "NWS %s: %s." % [url.get_file(), reason]}
			break
		var parsed = JSON.parse_string(text) if text.strip_edges() != "" else null
		if status in [429, 500, 502, 503, 504] and attempt < 2:
			await get_tree().create_timer(0.5 * float(attempt + 1)).timeout
			last_result = {"ok": false, "status": status, "data": parsed, "text": text, "error": "NWS returned HTTP %d." % status}
			continue
		if status < 200 or status >= 300:
			var detail := GrowWeather._nws_error_message(parsed) if parsed != null else ""
			var msg := "NWS returned HTTP %d" % status
			if detail != "":
				msg += ": " + detail.substr(0, 180)
			else:
				msg += "."
			last_result = {"ok": false, "status": status, "data": parsed, "text": text, "error": msg}
			break
		if parsed == null:
			last_result = {"ok": false, "status": status, "data": null, "text": text, "error": "NWS returned a response that was not valid JSON."}
			break
		last_result = {"ok": true, "status": status, "data": parsed, "text": text, "error": ""}
		break
	return last_result

func _fetch_open_meteo(loc: Dictionary) -> Dictionary:
	var lat := float(loc.get("latitude", 0.0))
	var lon := float(loc.get("longitude", 0.0))
	var url := ("%s?latitude=%.4f&longitude=%.4f"
		+ "&daily=temperature_2m_max,temperature_2m_min,precipitation_sum,et0_fao_evapotranspiration"
		+ "&hourly=soil_temperature_0cm,soil_temperature_6cm,soil_temperature_18cm,soil_moisture_0_to_1cm,soil_moisture_1_to_3cm,soil_moisture_3_to_9cm,soil_moisture_9_to_27cm,soil_moisture_27_to_81cm,vapour_pressure_deficit,relative_humidity_2m,precipitation,temperature_2m"
		+ "&timezone=auto&forecast_days=7") % [OPEN_METEO_BASE, lat, lon]
	var res: Dictionary = await _get_json(url, FORECAST_TIMEOUT_SEC)
	if not bool(res.get("ok", false)):
		return {"ok": false, "error": str(res.get("error", "Open-Meteo request failed."))}
	var data = res.get("data", null)
	if not (data is Dictionary):
		return {"ok": false, "error": "Open-Meteo returned an unusable response."}
	var agr: Dictionary = GrowWeather.parse_open_meteo_agronomy(data, str(res.get("text", "")), _now_iso())
	# Build a basic snapshot periods from daily temps for weather display.
	var daily: Dictionary = data.get("daily", {}) if data.get("daily", null) is Dictionary else {}
	var times: Array = daily.get("time", [])
	var tmax: Array = daily.get("temperature_2m_max", [])
	var tmin: Array = daily.get("temperature_2m_min", [])
	var prec: Array = daily.get("precipitation_sum", [])
	var periods: Array = []
	for i in times.size():
		var hi_c := _to_float(tmax[i] if i < tmax.size() else 0.0, 0.0)
		var lo_c := _to_float(tmin[i] if i < tmin.size() else 0.0, 0.0)
		var hi_f := int(round(hi_c * 9.0 / 5.0 + 32.0))
		var lo_f := int(round(lo_c * 9.0 / 5.0 + 32.0))
		var pp: Variant = null
		if i < prec.size() and prec[i] != null:
			pp = int(round(float(prec[i])))
		periods.append({"number": i*2+1, "name": str(times[i]), "start_time": str(times[i]) + "T06:00:00", "end_time": str(times[i]) + "T18:00:00", "is_daytime": true, "temp_f": hi_f, "temp_unit": "F", "precip_prob_pct": pp, "wind": "", "short_forecast": "", "detailed_forecast": ""})
		periods.append({"number": i*2+2, "name": str(times[i]) + " Night", "start_time": str(times[i]) + "T18:00:00", "end_time": str(times[i]) + "T06:00:00", "is_daytime": false, "temp_f": lo_f, "temp_unit": "F", "precip_prob_pct": pp, "wind": "", "short_forecast": "", "detailed_forecast": ""})
	var fetched_at := _now_iso()
	var snap := {
		"state": "live", "source": "open-meteo", "is_live": true, "scenario": "live",
		"label": "Open-Meteo forecast", "location_key": _loc_key(loc),
		"fetched_at": fetched_at, "issued_at": fetched_at,
		"valid_from": str(times[0]) if times.size() > 0 else "",
		"valid_until": str(times[times.size()-1]) if times.size() > 0 else "",
		"age_minutes": 0, "stale_after_minutes": 120, "periods": periods,
		"alerts": [], "min_low_f": (periods[1].get("temp_f", 0) if periods.size() > 1 else 0),
		"next_frost": null, "units": "F", "error": "", "agronomy": agr,
		"provenance": {"kind": "forecast", "authority": "Open-Meteo", "url": url, "coverage": "point %.4f,%.4f" % [lat, lon], "issued_at": fetched_at, "fetched_at": fetched_at, "assumptions": ["Forecast, not an observation."]},
	}
	# Cache agronomy telemetry to user://
	_persist_agronomy_cache(loc, agr)
	return {"ok": true, "snapshot": snap, "error": ""}

func _fetch_live(loc: Dictionary) -> Dictionary:
	## Points -> forecast + active alerts. Alerts failure does not discard a valid forecast,
	## but is recorded so the UI can say official alerts could not be checked.
	var grid_res: Dictionary = await _resolve_grid(loc)
	if not bool(grid_res.get("ok", false)):
		# Non-US or out-of-bounds coordinates: fall back to Open-Meteo so weather still works worldwide.
		var om := await _fetch_open_meteo(loc)
		if bool(om.get("ok", false)):
			return om
		return {"ok": false, "error": str(grid_res.get("error", "NWS points lookup failed."))}
	var points: Dictionary = grid_res["points"]
	var forecast_url := str(points.get("forecast_url", ""))
	var points_error := str(points.get("points_error", ""))
	if _is_offline():
		return {"ok": false, "error": "Offline mode — no network request was made."}
	var f_res: Dictionary = await _get_json(forecast_url, FORECAST_TIMEOUT_SEC)
	if not bool(f_res.get("ok", false)):
		var ferr := str(f_res.get("error", "NWS forecast request failed."))
		if points_error != "":
			ferr = points_error + " " + ferr
		return {"ok": false, "error": ferr}
	var fetched_at := _now_iso()
	var parsed: Dictionary = GrowWeather.parse_nws_forecast(f_res.get("data", null), str(f_res.get("text", "")), fetched_at)
	if not bool(parsed.get("ok", false)):
		return {"ok": false, "error": str(parsed.get("error", "NWS forecast could not be parsed."))}
	var lat := float(loc.get("latitude", 33.9237))
	var lon := float(loc.get("longitude", -84.8408))
	parsed["location_key"] = _loc_key(loc)
	parsed["forecast_url"] = forecast_url
	parsed["source_url"] = forecast_url
	parsed["coverage"] = "point %.4f,%.4f; NWS grid %s %d,%d (%.0f km grid cell)" % [lat, lon, str(points.get("gridId", "")), int(points.get("gridX", 0)), int(points.get("gridY", 0)), 2.5]
	var alerts_url := _alerts_url(loc)
	var a_res: Dictionary = await _get_json(alerts_url, 6.0)
	var alerts: Array = []
	var alerts_error := ""
	if bool(a_res.get("ok", false)):
		alerts = GrowWeather.parse_nws_alerts(a_res.get("data", null), fetched_at)
	else:
		alerts_error = str(a_res.get("error", "NWS alerts request failed."))
	parsed["alerts_url"] = alerts_url
	parsed["alerts_error"] = alerts_error
	var snap: Dictionary = GrowWeather.merge_snapshot(parsed, alerts, fetched_at, GrowDates.today_iso())
	snap["location_key"] = _loc_key(loc)
	snap["points_url"] = _points_url(loc)
	snap["forecast_url"] = forecast_url
	snap["alerts_url"] = alerts_url
	snap["grid"] = {"id": str(points.get("gridId", "")), "x": int(points.get("gridX", 0)), "y": int(points.get("gridY", 0)), "resolved_from": str(points.get("resolved_from", "network"))}
	if snap.get("provenance", null) is Dictionary:
		snap["provenance"]["url"] = forecast_url
		snap["provenance"]["coverage"] = str(parsed.get("coverage", ""))
		if points_error != "":
			var assumptions: Array = snap["provenance"].get("assumptions", [])
			assumptions.append("The NWS /points lookup failed, so the last grid resolved for these coordinates was used.")
			snap["provenance"]["assumptions"] = assumptions
	if alerts_error != "":
		snap["alerts_status"] = "unavailable"
		snap["alerts_error"] = alerts_error
	else:
		snap["alerts_status"] = "ok"
		snap["alerts_error"] = ""
	# Agronomy telemetry (soil temp/moisture, ET0, VPD) comes from Open-Meteo even for US
	# coordinates, so the default Dallas project gets soil/ET0/fungal data.
	var om := await _fetch_open_meteo(loc)
	if bool(om.get("ok", false)):
		var om_snap: Dictionary = om.get("snapshot", {})
		var agr: Variant = om_snap.get("agronomy", null)
		if agr is Dictionary and not (agr as Dictionary).is_empty():
			snap["agronomy"] = (agr as Dictionary).duplicate(true)
			_persist_agronomy_cache(loc, agr as Dictionary)
	return {"ok": true, "snapshot": snap, "error": ""}
