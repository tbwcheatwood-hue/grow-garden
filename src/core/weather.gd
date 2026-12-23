extends RefCounted
class_name GrowWeather
## Weather contracts for G.R.O.W.: NWS parsing, cache age, labeled scenarios and the weather watch.
##
## Honesty rules enforced here:
## - Only a fresh NWS response can be `state = "live"` (`source = "nws"`, `is_live = true`).
## - A stored NWS response is `cached` (<= 120 min) or `stale` (> 120 min), and is never live.
## - Sample / cold-snap / unavailable snapshots have `source = "sample"` or `"none"`, `is_live = false`,
##   and a label that says they are not a forecast.
## - Forecast air temperature is never soil temperature. Sample data is never silently substituted.
##
## Age rules: `classify_age` returns "live" when age < LIVE_AFTER_MINUTES (5), "cached" when
## 5 <= age <= STALE_AFTER_MINUTES (120), and "stale" when age > 120 minutes.

const LIVE_AFTER_MINUTES := 5
const STALE_AFTER_MINUTES := 120
const FROST_NIGHT_THRESHOLD_F := 36
const HEAT_DAY_THRESHOLD_F := 90
const USER_AGENT := "grow-garden/0.1 (local desktop app; contact: support@grow-garden.app)"
const NWS_ACCEPT := "application/geo+json"
const NWS_POINTS_BASE := "https://api.weather.gov"
const SAMPLE_OFFLINE_LABEL := "Offline sample — not a forecast"
const SAMPLE_COLD_LABEL := "Demo cold-snap scenario — not a live forecast"
const SAMPLE_STALE_LABEL := "Stale cached forecast — refresh failed (demo)"
const UNAVAILABLE_LABEL := "Weather unavailable"

static func _str(value) -> String:
	if value == null:
		return ""
	return str(value)

static func _to_int(value, fallback: int = 0) -> int:
	if value == null:
		return fallback
	if value is bool:
		return 1 if value else 0
	if value is int or value is float:
		return int(round(float(value)))
	if value is String and value.strip_edges() != "":
		var t: String = str(value).strip_edges()
		if t.is_valid_int():
			return int(t)
		if t.is_valid_float():
			return int(round(float(t)))
	return fallback

static func _to_float(value, fallback: float = 0.0) -> float:
	if value == null:
		return fallback
	if value is bool:
		return 1.0 if value else 0.0
	if value is int or value is float:
		return float(value)
	if value is String and value.strip_edges().is_valid_float():
		return float(value.strip_edges())
	return fallback

static func _to_epoch(value) -> int:
	## now_utc may be an epoch number or an ISO 8601 string. Returns 0 when unknown.
	if value == null:
		return 0
	if value is int or value is float:
		return int(value)
	if value is String:
		var s: String = str(value).strip_edges()
		if s == "":
			return 0
		if s.is_valid_int():
			return int(s)
		if s.is_valid_float():
			return int(float(s))
		return GrowDates.parse_iso_to_utc(s)
	return 0

static func _parse_json_arg(data, raw_text: String = ""):
	if data is Dictionary or data is Array:
		return data
	if data is String and data.strip_edges() != "":
		var r1 = JSON.parse_string(data)
		if r1 is Dictionary or r1 is Array:
			return r1
		return null
	if raw_text.strip_edges() != "":
		var r2 = JSON.parse_string(raw_text)
		if r2 is Dictionary or r2 is Array:
			return r2
		return null
	return null

static func _nws_error_message(doc) -> String:
	if doc is Dictionary:
		var props = doc.get("properties", {})
		if props is Dictionary:
			for key in ["detail", "title", "message"]:
				if props.has(key) and _str(props[key]) != "":
					return _str(props[key])
		for key in ["detail", "title", "message", "correlationId"]:
			if doc.has(key) and _str(doc[key]) != "":
				return _str(doc[key])
	if doc is String and doc.strip_edges() != "":
		return doc.strip_edges().substr(0, 240)
	return ""

static func _extract_properties(doc) -> Dictionary:
	if doc is Dictionary:
		var props = doc.get("properties", null)
		if props is Dictionary:
			return props
		if doc.has("periods") or doc.has("updateTime") or doc.has("generatedAt"):
			return doc
	return {}

static func normalize_temp_f(value, unit: String) -> Variant:
	## Converts a forecast temperature to °F. Returns null when the value is missing or invalid.
	if value == null:
		return null
	if not (value is int or value is float or (value is String and value.strip_edges().is_valid_float())):
		return null
	var t := float(value)
	var u := unit.strip_edges().to_upper()
	if u == "C" or u == "CELSIUS" or u.begins_with("WMOUNIT:DEGC") or u == "°C":
		t = t * 9.0 / 5.0 + 32.0
	elif u != "" and u != "F" and not u.begins_with("WMOUNIT:DEGF") and u != "°F":
		# Unknown unit: do not guess a conversion.
		return null
	return int(round(t))

static func parse_nws_forecast(data, raw_text: String = "", fetched_at: String = "") -> Dictionary:
	## Parses a `gridpoints/.../forecast` response. Returns:
	## {ok, error, periods, issued_at, updated_at, generated_at, valid_times, fetched_at}
	## Period fields: number, name, start_time, end_time, is_daytime, temp_f, temp_unit,
	## precip_prob_pct, wind, wind_direction, short_forecast, detailed_forecast.
	var fetched := fetched_at if fetched_at != "" else ""
	var out := {
		"ok": false, "error": "", "periods": [], "issued_at": "", "updated_at": "",
		"generated_at": "", "valid_times": "", "fetched_at": fetched,
	}
	var doc = _parse_json_arg(data, raw_text)
	if doc == null:
		out["error"] = "The weather response could not be read as JSON."
		return out
	if not (doc is Dictionary):
		out["error"] = "The weather response has an unexpected shape."
		return out
	var props := _extract_properties(doc)
	if props.is_empty():
		var detail := _nws_error_message(doc)
		out["error"] = "NWS forecast error: " + (detail if detail != "" else "no properties were returned.")
		return out
	var raw_periods = props.get("periods", null)
	if not (raw_periods is Array):
		var detail2 := _nws_error_message(doc)
		out["error"] = "NWS forecast error: " + (detail2 if detail2 != "" else "no forecast periods were returned.")
		return out
	var periods: Array = []
	var idx := 0
	for raw in raw_periods:
		idx += 1
		if not (raw is Dictionary):
			continue
		var unit := _str(raw.get("temperatureUnit", "F")).strip_edges()
		var temp_f = normalize_temp_f(raw.get("temperature", null), unit)
		if temp_f == null:
			continue
		var precip = raw.get("probabilityOfPrecipitation", null)
		var precip_pct = null
		if precip is Dictionary and precip.get("value", null) != null:
			precip_pct = _to_int(precip.get("value"), 0)
		var wind_speed := _str(raw.get("windSpeed", "")).strip_edges()
		var wind_dir := _str(raw.get("windDirection", "")).strip_edges()
		var wind := wind_speed
		if wind_dir != "":
			wind = (wind_speed + " " + wind_dir).strip_edges()
		periods.append({
			"number": _to_int(raw.get("number", idx), idx),
			"name": _str(raw.get("name", "Period %d" % idx)),
			"start_time": _str(raw.get("startTime", "")),
			"end_time": _str(raw.get("endTime", "")),
			"is_daytime": bool(raw.get("isDaytime", false)),
			"temp_f": temp_f,
			"temp_unit": "F",
			"precip_prob_pct": precip_pct,
			"wind": wind,
			"wind_speed": wind_speed,
			"wind_direction": wind_dir,
			"short_forecast": _str(raw.get("shortForecast", "")),
			"detailed_forecast": _str(raw.get("detailedForecast", "")),
		})
	if periods.is_empty():
		out["error"] = "NWS forecast error: no usable temperature periods were returned."
		return out
	var updated := _str(props.get("updated", ""))
	var update_time := _str(props.get("updateTime", ""))
	var generated := _str(props.get("generatedAt", ""))
	var issued := updated if updated != "" else (update_time if update_time != "" else generated)
	out["ok"] = true
	out["periods"] = periods
	out["issued_at"] = issued
	out["updated_at"] = updated
	out["generated_at"] = generated
	out["update_time"] = update_time
	out["valid_times"] = _str(props.get("validTimes", ""))
	return out

static func parse_nws_alerts(data, _fetched_at: String = "") -> Array:
	## Parses `alerts/active`. Returns a normalized array (empty when none or unreadable).
	var doc = _parse_json_arg(data, "")
	if not (doc is Dictionary):
		return []
	if doc.has("features") and not (doc["features"] is Array):
		return []
	var features = doc.get("features", [])
	if not (features is Array):
		return []
	var alerts: Array = []
	for feature in features:
		if not (feature is Dictionary):
			continue
		var props = feature.get("properties", {})
		if not (props is Dictionary):
			continue
		var event := _str(props.get("event", "")).strip_edges()
		if event == "":
			continue
		alerts.append({
			"id": _str(props.get("id", feature.get("id", ""))),
			"event": event,
			"severity": _str(props.get("severity", "Unknown")),
			"status": _str(props.get("status", "")),
			"message_type": _str(props.get("messageType", "")),
			"headline": _str(props.get("headline", "")),
			"description": _str(props.get("description", "")),
			"instruction": _str(props.get("instruction", "")),
			"onset": _str(props.get("onset", "")),
			"effective": _str(props.get("effective", "")),
			"expires": _str(props.get("expires", "")),
			"ends": _str(props.get("ends", "")),
			"sender_name": _str(props.get("senderName", "")),
			"area_desc": _str(props.get("areaDesc", "")),
			"web": _str(props.get("web", "")),
		})
	return alerts

static func _period_date(period: Dictionary) -> String:
	var s := _str(period.get("start_time", ""))
	if s.length() >= 10 and GrowDates.is_valid_date(s.substr(0, 10)):
		return s.substr(0, 10)
	return ""

static func _forecast_valid_range(periods: Array) -> Array:
	var first := ""
	var last := ""
	for p in periods:
		if not (p is Dictionary):
			continue
		var st := _str(p.get("start_time", ""))
		var en := _str(p.get("end_time", ""))
		if first == "" and st != "":
			first = st
		if en != "":
			last = en
	return [first, last]

static func _low_high(periods: Array, today: String = "") -> Dictionary:
	## Minimum overnight low and maximum daytime high across the next 7 periods.
	var day_high = null
	var night_low = null
	var night_date := ""
	var night_name := ""
	var limited: Array = periods.slice(0, mini(periods.size(), 7))
	for p in limited:
		if not (p is Dictionary):
			continue
		var temp = p.get("temp_f", null)
		if temp == null:
			continue
		var t := _to_int(temp, 0)
		if bool(p.get("is_daytime", false)):
			if day_high == null or t > int(day_high):
				day_high = t
		else:
			if night_low == null or t < int(night_low):
				night_low = t
				night_date = _period_date(p)
				night_name = _str(p.get("name", ""))
	# If NWS returned only daytime periods, keep highs and report no overnight low.
	if night_low == null:
		for p in limited:
			if p is Dictionary and p.get("temp_f", null) != null and not bool(p.get("is_daytime", false)):
				night_low = _to_int(p.get("temp_f", 0), 0)
				break
	return {"low_f": night_low, "low_date": night_date, "low_name": night_name, "high_f": day_high, "today": today}

static func _next_frost_in(periods: Array, today: String = "") -> Variant:
	## First nighttime period (within the next 7 days) with a forecast low at or below 36°F.
	for p in periods:
		if not (p is Dictionary):
			continue
		if bool(p.get("is_daytime", true)):
			continue
		var temp = p.get("temp_f", null)
		if temp == null:
			continue
		var t := _to_int(temp, 999)
		if t > FROST_NIGHT_THRESHOLD_F:
			continue
		var d := _period_date(p)
		if today != "" and d != "" and d < today:
			continue
		if today != "" and d != "" and GrowDates.diff_days(today, d) > 6:
			continue
		return {"date": d, "low_f": t, "period_name": _str(p.get("name", ""))}
	return null

static func _clock_label(minutes: int) -> String:
	if minutes < 0:
		return ""
	return GrowDates.format_age(minutes)

static func _age_label_for_state(state: String, age_min: int) -> String:
	if state == "unavailable":
		return "Unavailable"
	if state == "sample":
		return "Not a forecast"
	if state == "stale":
		return "Stale · " + _clock_label(age_min)
	if state == "cached":
		return "Cached · " + _clock_label(age_min)
	return "Updated " + _clock_label(age_min)

static func age_minutes(snapshot: Dictionary, now_utc = 0) -> int:
	## Whole minutes since the snapshot was fetched. Returns -1 when there is no fetch time.
	if snapshot.is_empty():
		return -1
	var fetched := _to_epoch(snapshot.get("fetched_at", ""))
	if fetched <= 0:
		return -1
	var now_epoch := 0
	if now_utc is int or now_utc is float:
		now_epoch = _to_epoch(now_utc) if int(now_utc) != 0 else int(Time.get_unix_time_from_system())
	elif now_utc is String and str(now_utc).strip_edges() != "":
		now_epoch = _to_epoch(now_utc)
	else:
		now_epoch = int(Time.get_unix_time_from_system())
	return maxi(0, int((now_epoch - fetched) / 60))

static func classify_age(snapshot: Dictionary, now_utc = 0) -> String:
	## Age-only classification for an NWS-sourced snapshot: live (<5 min), cached (<=120 min), stale (>120).
	var age := age_minutes(snapshot, now_utc)
	if age < 0:
		return "stale"
	if age < LIVE_AFTER_MINUTES:
		return "live"
	if age <= STALE_AFTER_MINUTES:
		return "cached"
	return "stale"

static func prepare_cached_snapshot(snapshot: Dictionary, now_utc = 0, error: String = "") -> Dictionary:
	## Turns a stored NWS response into an honestly labeled cached or stale snapshot.
	## A cache is never presented as live, even when it is only a few minutes old.
	if snapshot.is_empty() or not (snapshot.get("periods", null) is Array) or snapshot.get("source", "") != "nws":
		return {}
	var s := snapshot.duplicate(true)
	var age := age_minutes(s, now_utc)
	var state := "cached" if (age >= 0 and age <= STALE_AFTER_MINUTES) else "stale"
	if s.get("state", "") == "stale" and age < 0:
		state = "stale"
	s["state"] = state
	s["is_live"] = false
	s["scenario"] = "live"
	s["age_minutes"] = age
	s["age_label"] = _age_label_for_state(state, age)
	if state == "cached":
		s["label"] = "Cached National Weather Service forecast"
		s["error"] = error
	else:
		s["label"] = "Stale cached forecast — refresh failed"
		var base := "Showing a cached forecast from %s." % (GrowDates.format_age(age) if age >= 0 else "an unknown time")
		s["error"] = (error + " " if error != "" else "") + base
	return s

static func merge_snapshot(forecast: Dictionary, alerts: Array, fetched_at: String, today: String) -> Dictionary:
	## Builds a complete WeatherSnapshot from a parsed forecast and parsed alerts.
	## `today` is kept for callers and scenario context; valid_from/valid_until come from real periods.
	var fetched := fetched_at if fetched_at != "" else _str(forecast.get("fetched_at", GrowDates.now_utc_iso()))
	if not bool(forecast.get("ok", false)) or not (forecast.get("periods", null) is Array) or forecast.get("periods", []).is_empty():
		var err := _str(forecast.get("error", ""))
		return {
			"state": "unavailable", "source": "none", "is_live": false, "scenario": "unavailable",
			"label": UNAVAILABLE_LABEL, "location_key": _str(forecast.get("location_key", GrowSchema.REGION_ID)),
			"fetched_at": fetched, "issued_at": "", "valid_from": "", "valid_until": "",
			"age_minutes": -1, "age_label": "Unavailable", "stale_after_minutes": STALE_AFTER_MINUTES,
			"periods": [], "alerts": [], "min_low_f": null, "next_frost": null, "units": "F",
			"provenance": {
				"kind": "forecast", "authority": "NOAA National Weather Service", "url": _str(forecast.get("source_url", "")),
				"coverage": _str(forecast.get("coverage", "")), "issued_at": "", "fetched_at": fetched,
				"assumptions": ["No usable forecast response was available."],
			},
			"error": err if err != "" else "No forecast periods were returned.",
		}
	var periods: Array = forecast.get("periods", [])
	var issued := _str(forecast.get("issued_at", ""))
	if issued == "":
		issued = fetched
	var vr := _forecast_valid_range(periods)
	var lh := _low_high(periods, today)
	var alert_list: Array = alerts.duplicate(true) if alerts is Array else []
	var now_epoch := int(Time.get_unix_time_from_system())
	var age := maxi(0, int((now_epoch - _to_epoch(fetched)) / 60)) if _to_epoch(fetched) > 0 else 0
	var state := classify_age({"fetched_at": fetched}, now_epoch)
	var label := "National Weather Service forecast"
	if state == "cached":
		label = "Cached National Weather Service forecast"
	elif state == "stale":
		label = "Stale cached forecast — refresh failed"
	var coverage := _str(forecast.get("coverage", ""))
	if coverage == "":
		coverage = "NWS gridpoint forecast for the selected location"
	var url := _str(forecast.get("forecast_url", ""))
	if url == "":
		url = _str(forecast.get("source_url", "https://api.weather.gov"))
	var assumptions: Array = [
		"Forecast periods are National Weather Service gridpoint predictions, not measured conditions.",
		"Air temperature is not soil temperature; forecast rain is not a soil-moisture reading.",
	]
	if forecast.has("alerts_error") and _str(forecast.get("alerts_error", "")) != "":
		assumptions.append("Official alerts could not be checked during this refresh.")
	return {
		"state": state,
		"source": "nws",
		"is_live": state == "live",
		"scenario": "live",
		"label": label,
		"location_key": _str(forecast.get("location_key", GrowSchema.REGION_ID)),
		"fetched_at": fetched,
		"issued_at": issued,
		"valid_from": vr[0],
		"valid_until": vr[1],
		"age_minutes": age,
		"age_label": _age_label_for_state(state, age),
		"stale_after_minutes": STALE_AFTER_MINUTES,
		"periods": periods.duplicate(true),
		"alerts": alert_list,
		"min_low_f": lh["low_f"],
		"next_frost": _next_frost_in(periods, today),
		"units": "F",
		"alerts_status": "unavailable" if _str(forecast.get("alerts_error", "")) != "" else "ok",
		"alerts_error": _str(forecast.get("alerts_error", "")),
		"provenance": {
			"kind": "forecast",
			"authority": "NOAA National Weather Service",
			"url": url,
			"coverage": coverage,
			"issued_at": issued,
			"fetched_at": fetched,
			"assumptions": assumptions,
		},
		"error": "",
	}

# ---------------------------------------------------------------------------
# Labeled sample scenarios
# ---------------------------------------------------------------------------

static func _location_key(location: Dictionary) -> String:
	if location.has("region_id") and _str(location["region_id"]) != "":
		return _str(location["region_id"])
	if location.get("region", null) is Dictionary and _str(location["region"].get("id", "")) != "":
		return _str(location["region"]["id"])
	if location.has("location_key") and _str(location["location_key"]) != "":
		return _str(location["location_key"])
	return GrowSchema.REGION_ID

static func _sample_place(location: Dictionary) -> String:
	if location.has("label") and _str(location["label"]) != "":
		return _str(location["label"])
	var lat := _to_float(location.get("latitude", 33.9237), 33.9237)
	var lon := _to_float(location.get("longitude", -84.8408), -84.8408)
	if absf(lat - 33.9237) < 0.05 and absf(lon - -84.8408) < 0.05:
		return "Dallas, GA (sample location)"
	return "the selected location (%.4f, %.4f)" % [lat, lon]

static func _sample_offset(location: Dictionary) -> String:
	## Sample periods are illustrative. The sample location uses U.S. Eastern time;
	## other locations use the computer's current local offset so dates stay consistent.
	var tz := _str(location.get("timezone", ""))
	if tz == "America/New_York" or _location_key(location) == GrowSchema.REGION_ID:
		# These demo scenarios are spring/summer-like; daylight time is the honest display offset for the illustration.
		return "-05:00"
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var sign_str := "+" if bias >= 0 else "-"
	var abs_min: int = absi(bias)
	return "%s%02d:%02d" % [sign_str, int(abs_min / 60), abs_min % 60]

static func _sample_periods(location: Dictionary, today: String, highs: Array, lows: Array, precip: Array, day_text: Array, night_text: Array) -> Array:
	var periods: Array = []
	var off := _sample_offset(location)
	var n := highs.size()
	for i in n:
		var d := GrowDates.add_days(today, i)
		var wd := GrowDates.weekday_name(d)
		var wd_short := GrowDates.weekday_name(d, true)
		var day_num := 6 + i * 0
		periods.append({
			"number": periods.size() + 1,
			"name": wd if i > 0 else "Today",
			"start_time": "%sT06:00:00%s" % [d, off],
			"end_time": "%sT18:00:00%s" % [d, off],
			"is_daytime": true,
			"temp_f": int(highs[i]),
			"temp_unit": "F",
			"precip_prob_pct": int(precip[i]),
			"wind": "6 to 12 mph SW",
			"wind_speed": "6 to 12 mph",
			"wind_direction": "SW",
			"short_forecast": str(day_text[i]),
			"detailed_forecast": "Demo scenario, not a live forecast. %s %s. High near %d. Southwest wind 6 to 12 mph." % [wd, str(day_text[i]).to_lower(), int(highs[i])],
		})
		periods.append({
			"number": periods.size() + 1,
			"name": ("Tonight" if i == 0 else wd_short + " Night"),
			"start_time": "%sT18:00:00%s" % [d, off],
			"end_time": "%sT06:00:00%s" % [GrowDates.add_days(d, 1), off],
			"is_daytime": false,
			"temp_f": int(lows[i]),
			"temp_unit": "F",
			"precip_prob_pct": int(precip[i]),
			"wind": "4 to 10 mph NW",
			"wind_speed": "4 to 10 mph",
			"wind_direction": "NW",
			"short_forecast": str(night_text[i]),
			"detailed_forecast": "Demo scenario, not a live forecast. %s Night, low around %d. %s." % [wd, int(lows[i]), str(night_text[i])],
		})
	return periods

static func _scenario_periods(location: Dictionary, today: String, scenario: String) -> Array:
	if scenario == "cold_snap":
		return _sample_periods(
			location, today,
			[78, 75, 67, 58, 61],
			[59, 56, 34, 38, 42],
			[10, 20, 60, 30, 10],
			["Mostly Sunny", "Partly Cloudy", "Cloudy", "Showers Likely", "Partly Sunny"],
			["Partly Cloudy", "Increasing Clouds", "Rain Likely then Cold", "Chance Showers", "Partly Cloudy"]
		)
	return _sample_periods(
		location, today,
		[72, 75, 69, 73, 76],
		[52, 54, 49, 51, 55],
		[10, 15, 30, 20, 10],
		["Mostly Sunny", "Sunny", "Partly Cloudy", "Mostly Cloudy", "Mostly Sunny"],
		["Partly Cloudy", "Mostly Clear", "Slight Chance Showers", "Partly Cloudy", "Clear"]
	)

static func sample_snapshot(location: Dictionary, today: String = "", scenario: String = "sample") -> Dictionary:
	## Builds a deterministic, clearly labeled scenario snapshot. Never live.
	## Scenarios: sample (offline sample), cold_snap (third night low 34°F), stale (demo stale cache),
	## unavailable (no forecast at all). Unknown scenario names fall back to sample.
	var loc: Dictionary = location.duplicate(true) if location is Dictionary else {}
	var day := today if GrowDates.is_valid_date(today) else GrowDates.today_iso()
	var sc := scenario.strip_edges().to_lower()
	if not ["sample", "cold_snap", "stale", "unavailable"].has(sc):
		sc = "sample"
	var key := _location_key(loc)
	var now_iso := GrowDates.now_utc_iso()
	var now_epoch := int(Time.get_unix_time_from_system())
	var place := _sample_place(loc)
	if sc == "unavailable":
		return {
			"state": "unavailable", "source": "none", "is_live": false, "scenario": "unavailable",
			"label": UNAVAILABLE_LABEL, "location_key": key,
			"fetched_at": "", "issued_at": "", "valid_from": day, "valid_until": day,
			"age_minutes": -1, "age_label": "Unavailable", "stale_after_minutes": STALE_AFTER_MINUTES,
			"periods": [], "alerts": [], "min_low_f": null, "next_frost": null, "units": "F",
			"alerts_status": "unavailable", "alerts_error": "",
			"provenance": {
				"kind": "illustration", "authority": "G.R.O.W.", "url": "", "coverage": place,
				"issued_at": "", "fetched_at": "", "is_illustration": true,
				"assumptions": ["No forecast is available. Garden rules and the journal still work offline.", "No sample weather is shown in place of a forecast."],
			},
			"error": "Weather could not be refreshed and no cached forecast is available.",
		}
	var periods := _scenario_periods(loc, day, sc)
	var vr := _forecast_valid_range(periods)
	var lh := _low_high(periods, day)
	var state := "sample"
	var label := SAMPLE_OFFLINE_LABEL
	var fetched := now_iso
	var issued := ""
	var age_min := -1
	var age_label := "Not a forecast"
	var err := ""
	var authority := "G.R.O.W. bundled offline sample"
	var scenario_name := "sample"
	var note := "Illustrative sample periods for an offline first launch. This is not a weather forecast and does not come from the National Weather Service."
	if sc == "cold_snap":
		scenario_name = "cold_snap"
		label = SAMPLE_COLD_LABEL
		authority = "G.R.O.W. bundled cold-snap demo scenario"
		note = "Illustrative late-spring cold-snap scenario with a low of 34°F on the third night. It is not a live forecast, not an NWS product and not a warning. Use it only to test how a colder forecast changes watch cards."
		issued = ""
	elif sc == "stale":
		scenario_name = "stale"
		state = "stale"
		label = SAMPLE_STALE_LABEL
		authority = "G.R.O.W. demo stale-cache scenario"
		note = "Illustrative stale-cache scenario. It is not a current forecast or an NWS product."
		age_min = 300
		var old_epoch := now_epoch - age_min * 60
		fetched = Time.get_datetime_string_from_unix_time(old_epoch, true) + "Z"
		issued = fetched
		age_label = "Stale · " + GrowDates.format_age(age_min)
		err = "Refresh failed; showing an older cached forecast."
	return {
		"state": state, "source": "sample", "is_live": false, "scenario": scenario_name,
		"label": label, "location_key": key,
		"fetched_at": fetched, "issued_at": issued,
		"valid_from": vr[0], "valid_until": vr[1],
		"age_minutes": age_min, "age_label": age_label, "stale_after_minutes": STALE_AFTER_MINUTES,
		"periods": periods, "alerts": [], "min_low_f": lh["low_f"], "next_frost": _next_frost_in(periods, day),
		"units": "F", "alerts_status": "not_applicable", "alerts_error": "",
		"provenance": {
			"kind": "illustration", "authority": authority, "url": "", "coverage": place + " — illustrative only",
			"issued_at": issued, "fetched_at": fetched, "is_illustration": true,
			"assumptions": [note, "Air temperature is not soil temperature.", "No official alerts are included in this scenario."],
		},
		"error": err,
	}

static func is_sample_or_scenario(snapshot: Dictionary) -> bool:
	if snapshot.is_empty():
		return true
	return snapshot.get("source", "") != "nws" or snapshot.get("scenario", "live") != "live" or not bool(snapshot.get("is_live", false))

static func _watch_base(weather: Dictionary) -> Dictionary:
	return {
		"has": false, "kind": "none", "date": "", "low_f": null, "high_f": null,
		"title": "", "detail": "", "issued_at": _str(weather.get("issued_at", "")),
		"age_label": _age_label(weather), "weather_state": _str(weather.get("state", "")),
		"is_live": bool(weather.get("is_live", false)), "evidence_kind": "forecast",
	}

static func _age_label(weather: Dictionary) -> String:
	var state := _str(weather.get("state", ""))
	if state == "unavailable":
		return "Unavailable"
	if state == "sample":
		return "Not a forecast"
	var age := age_minutes(weather, 0)
	if age < 0:
		return _str(weather.get("age_label", ""))
	return _age_label_for_state(state, age)

static func _periods_for_week(periods: Array, today: String) -> Array:
	var out: Array = []
	for p in periods:
		if not (p is Dictionary):
			continue
		var d := _period_date(p)
		if d == "":
			continue
		if d < today:
			continue
		if GrowDates.diff_days(today, d) > 6:
			continue
		out.append(p)
	return out

static func cold_watch(weather: Dictionary, today: String = "") -> Dictionary:
	## Derives the single weather watch for Today. Priority: official alert > frost night > heat day.
	## `weather` may be live, cached, stale, sample or a labeled demo scenario; the returned detail
	## always makes non-live/sample status clear. Never treats air temperature as soil temperature.
	var base := _watch_base(weather if weather is Dictionary else {})
	var day := today if GrowDates.is_valid_date(today) else GrowDates.today_iso()
	if weather.is_empty():
		base["detail"] = "No weather snapshot is loaded."
		return base
	var state := _str(weather.get("state", ""))
	var prefix := ""
	if state == "sample":
		prefix = "Demo scenario — not a live forecast. "
	elif state == "stale":
		prefix = "Stale forecast — not current. "
	elif state == "cached":
		prefix = "Cached forecast. "
	# Official alerts win even when the forecast periods are outside the week.
	var alerts = weather.get("alerts", [])
	if state != "unavailable" and alerts is Array and not alerts.is_empty():
		var a = alerts[0]
		if a is Dictionary:
			var event := _str(a.get("event", "Weather alert")).strip_edges()
			var onset := _str(a.get("onset", ""))
			if onset == "":
				onset = _str(a.get("effective", ""))
			if onset == "":
				onset = _str(a.get("expires", ""))
			var adate := onset.substr(0, 10) if onset.length() >= 10 and GrowDates.is_valid_date(onset.substr(0, 10)) else day
			var headline := _str(a.get("headline", "")).strip_edges()
			if headline == "":
				headline = _str(a.get("description", "")).strip_edges()
			if headline.length() > 260:
				headline = headline.substr(0, 257) + "…"
			base["has"] = true
			base["kind"] = "alert"
			base["date"] = adate
			base["title"] = "Official alert: " + event
			base["detail"] = prefix + (headline if headline != "" else "An official National Weather Service alert is active for this location. Check weather.gov for the full text.")
			base["event"] = event
			base["severity"] = _str(a.get("severity", ""))
			return base
	var periods_all = weather.get("periods", [])
	var periods: Array = _periods_for_week(periods_all, day) if periods_all is Array else []
	if state == "unavailable" or periods.is_empty():
		base["detail"] = "No usable forecast is available. No weather watch was issued."
		return base
	var low_all = null
	var high_all = null
	for p in periods:
		if p.get("temp_f", null) == null:
			continue
		var t := _to_int(p.get("temp_f", 0), 0)
		if bool(p.get("is_daytime", false)):
			if high_all == null or t > int(high_all):
				high_all = t
		else:
			if low_all == null or t < int(low_all):
				low_all = t
	base["low_f"] = low_all
	base["high_f"] = high_all

	# 2. Frost: first forecast night within the next 7 days at or below 36°F.
	for p in periods:
		if bool(p.get("is_daytime", true)):
			continue
		var temp = p.get("temp_f", null)
		if temp == null:
			continue
		var low := _to_int(temp, 999)
		if low > FROST_NIGHT_THRESHOLD_F:
			continue
		var d := _period_date(p)
		if d == "":
			d = day
		var wd := GrowDates.weekday_name(d)
		var hard := low <= 28
		base["has"] = true
		base["kind"] = "frost"
		base["date"] = d
		base["low_f"] = low
		base["title"] = "Cold night forecast %s; review tender plants" % wd
		var detail := "Forecast low %d°F for %s. This is forecast air temperature, not a soil reading. " % [low, GrowDates.format_short(d)]
		if hard:
			detail += "At or below 28°F is a hard freeze: bring in or cover tender plants and hold off planting frost-tender crops."
		else:
			detail += "Cover or move frost-tender plants and hold off setting out warm-season crops until the nights warm."
		detail += " Source: %s." % _str(weather.get("label", "weather snapshot"))
		base["detail"] = prefix + detail
		return base

	# 3. Heat: first forecast daytime period at or above 90°F.
	for p in periods:
		if not bool(p.get("is_daytime", false)):
			continue
		var temp2 = p.get("temp_f", null)
		if temp2 == null:
			continue
		var high := _to_int(temp2, 0)
		if high < HEAT_DAY_THRESHOLD_F:
			continue
		var d2 := _period_date(p)
		if d2 == "":
			d2 = day
		var wd2 := GrowDates.weekday_name(d2)
		base["has"] = true
		base["kind"] = "heat"
		base["date"] = d2
		base["high_f"] = high
		base["title"] = "Heat forecast %s; water and shade tender plants" % wd2
		base["detail"] = prefix + ("Forecast high %d°F for %s. Check soil moisture by hand before watering; forecast air temperature is not a soil or moisture reading. Source: %s." % [high, GrowDates.format_short(d2), _str(weather.get("label", "weather snapshot"))])
		return base

	base["detail"] = "No frost, heat or official alert is flagged in the next 7 days of this snapshot."
	return base


# ---------------------------------------------------------------------------
# Agronomy telemetry (Open-Meteo) helpers
# ---------------------------------------------------------------------------

static func parse_open_meteo_agronomy(data, raw_text: String = "", fetched_at: String = "") -> Dictionary:
	## Parses an Open-Meteo forecast response containing soil temp/moisture, ET0, VPD, etc.
	## Returns a normalized agronomy telemetry dictionary (empty on failure).
	var out := {"ok": false, "error": "", "fetched_at": fetched_at, "soil_temp_0cm": [], "soil_temp_6cm": [], "soil_temp_18cm": [],
		"soil_moisture_0_1cm": [], "soil_moisture_1_3cm": [], "soil_moisture_3_9cm": [], "soil_moisture_9_27cm": [], "soil_moisture_27_81cm": [],
		"et0_mm": [], "vpd_kpa": [], "humidity_pct": [], "precip_mm": [], "tmax_c": [], "tmin_c": [], "leaf_wetness_proxy": []}
	var doc = _parse_json_arg(data, raw_text)
	if not (doc is Dictionary):
		out["error"] = "Open-Meteo response could not be read as JSON."
		return out
	var daily: Dictionary = doc.get("daily", {}) if doc.get("daily", null) is Dictionary else {}
	var hourly: Dictionary = doc.get("hourly", {}) if doc.get("hourly", null) is Dictionary else {}
	# Prefer hourly soil data when available; fall back to daily aggregates.
	var st0 = hourly.get("soil_temperature_0cm", daily.get("soil_temperature_0cm", []))
	var st6 = hourly.get("soil_temperature_6cm", daily.get("soil_temperature_6cm", []))
	var st18 = hourly.get("soil_temperature_18cm", daily.get("soil_temperature_18cm", []))
	var sm01 = hourly.get("soil_moisture_0_to_1cm", daily.get("soil_moisture_0_to_1cm", []))
	var sm13 = hourly.get("soil_moisture_1_to_3cm", daily.get("soil_moisture_1_to_3cm", []))
	var sm39 = hourly.get("soil_moisture_3_to_9cm", daily.get("soil_moisture_3_to_9cm", []))
	var sm927 = hourly.get("soil_moisture_9_to_27cm", daily.get("soil_moisture_9_to_27cm", []))
	var sm2781 = hourly.get("soil_moisture_27_to_81cm", daily.get("soil_moisture_27_to_81cm", []))
	var et0 = daily.get("et0_fao_evapotranspiration", hourly.get("et0_fao_evapotranspiration", []))
	var vpd = hourly.get("vapour_pressure_deficit", daily.get("vapour_pressure_deficit", []))
	var rh = hourly.get("relative_humidity_2m", daily.get("relative_humidity_2m", []))
	var prec = daily.get("precipitation_sum", hourly.get("precipitation", []))
	var tmax = daily.get("temperature_2m_max", [])
	var tmin = daily.get("temperature_2m_min", [])
	out["soil_temp_0cm"] = _to_float_array(st0)
	out["soil_temp_6cm"] = _to_float_array(st6)
	out["soil_temp_18cm"] = _to_float_array(st18)
	out["soil_moisture_0_1cm"] = _to_float_array(sm01)
	out["soil_moisture_1_3cm"] = _to_float_array(sm13)
	out["soil_moisture_3_9cm"] = _to_float_array(sm39)
	out["soil_moisture_9_27cm"] = _to_float_array(sm927)
	out["soil_moisture_27_81cm"] = _to_float_array(sm2781)
	out["et0_mm"] = _to_float_array(et0)
	out["vpd_kpa"] = _to_float_array(vpd)
	out["humidity_pct"] = _to_float_array(rh)
	out["precip_mm"] = _to_float_array(prec)
	out["tmax_c"] = _to_float_array(tmax)
	out["tmin_c"] = _to_float_array(tmin)
	# Leaf wetness proxy: high humidity (>85) + low VPD (<0.4) + night duration.
	var lw: Array = []
	var n := maxi(out["humidity_pct"].size(), out["vpd_kpa"].size())
	for i in n:
		var h := _arr_get(out["humidity_pct"], i, 0.0)
		var v := _arr_get(out["vpd_kpa"], i, 1.0)
		var score := 0.0
		if h >= 85.0:
			score += 0.4
		if v < 0.4:
			score += 0.4
		if h >= 90.0 and v < 0.2:
			score += 0.2
		lw.append(clampf(score, 0.0, 1.0))
	out["leaf_wetness_proxy"] = lw
	out["ok"] = true
	out["fetched_at"] = fetched_at if fetched_at != "" else str(doc.get("current_weather", {}).get("time", ""))
	return out

static func _to_float_array(v) -> Array:
	var out: Array = []
	if v is Array:
		for x in v:
			out.append(_to_float(x, 0.0))
	return out

static func _arr_get(arr: Array, i: int, fallback: float) -> float:
	if i >= 0 and i < arr.size():
		return _to_float(arr[i], fallback)
	return fallback

static func watering_deficit(snapshot: Dictionary) -> Dictionary:
	## Computes daily bed watering deficit: ET0 (mm) minus effective rainfall (mm).
	## Returns {deficit_mm, deficit_in, guidance: "Skip watering"|"Light water"|"Deep water"}.
	var agr = snapshot.get("agronomy", snapshot) if (snapshot.get("agronomy", null) is Dictionary or snapshot.has("et0_mm") or snapshot.has("precip_mm")) else {}
	if agr.is_empty():
		agr = snapshot
	var et0: Array = agr.get("et0_mm", [])
	var precip: Array = agr.get("precip_mm", [])
	var et0_val := 0.0
	for x in et0:
		et0_val += maxf(0.0, _to_float(x, 0.0))
	var rain_val := 0.0
	for x in precip:
		rain_val += maxf(0.0, _to_float(x, 0.0))
	var deficit_mm := maxf(0.0, et0_val - rain_val * 0.7)  # 70% effective rainfall
	var deficit_in := deficit_mm / 25.4
	var guidance := "Deep water"
	if deficit_mm < 2.0:
		guidance = "Skip watering"
	elif deficit_mm < 6.0:
		guidance = "Light water"
	return {"deficit_mm": deficit_mm, "deficit_in": deficit_in, "et0_mm": et0_val, "rain_mm": rain_val, "guidance": guidance}

static func fungal_risk(snapshot: Dictionary) -> Array:
	## Returns array of disease-pressure alerts derived from humidity/VPD/leaf wetness/overnight temp.
	var alerts: Array = []
	var agr = snapshot.get("agronomy", snapshot) if (snapshot.get("agronomy", null) is Dictionary or snapshot.has("humidity_pct")) else snapshot
	var humidity: Array = agr.get("humidity_pct", [])
	var vpd: Array = agr.get("vpd_kpa", [])
	var lw: Array = agr.get("leaf_wetness_proxy", [])
	var tmin: Array = agr.get("tmin_c", [])
	# High humidity + low VPD sustained.
	var high_hum_hours := 0
	var low_vpd_hours := 0
	for h in humidity:
		if _to_float(h, 0.0) >= 85.0:
			high_hum_hours += 1
	for v in vpd:
		if _to_float(v, 1.0) < 0.4:
			low_vpd_hours += 1
	var max_lw := 0.0
	for w in lw:
		max_lw = maxf(max_lw, _to_float(w, 0.0))
	var warm_night := false
	for t in tmin:
		if _to_float(t, 0.0) * 9.0 / 5.0 + 32.0 >= 60.0:
			warm_night = true
	if high_hum_hours >= 6 or max_lw >= 0.7:
		alerts.append({"type": "powdery_mildew", "title": "Powdery mildew risk", "detail": "Prolonged high humidity / leaf wetness window. Inspect leaves and improve airflow."})
	if warm_night and max_lw >= 0.6:
		alerts.append({"type": "blight", "title": "Blight risk", "detail": "Warm overnight temps with leaf wetness. Avoid overhead watering."})
	if max_lw >= 0.8:
		alerts.append({"type": "damping_off", "title": "Damping-off risk", "detail": "High leaf wetness. Watch seedlings."})
	return alerts

static func soil_germination_readiness(soil_temp_f: float, plant: Dictionary) -> String:
	## Compares live 6cm soil temp vs plant min/opt soil temps.
	var min_t := _to_float(plant.get("min_soil_temp_f", plant.get("min_soil_temp", 0.0)), 0.0)
	var opt_t := _to_float(plant.get("opt_soil_temp_f", plant.get("opt_soil_temp", 0.0)), 0.0)
	if min_t <= 0.0:
		min_t = 50.0
	if opt_t <= 0.0:
		opt_t = 70.0
	if soil_temp_f < min_t - 2.0:
		return "Too Cold"
	if soil_temp_f < min_t + 5.0:
		return "Marginal"
	if opt_t > 0 and soil_temp_f > opt_t + 8.0:
		return "Too Hot/Bolt Risk"
	return "Optimal"

static func soil_temp_f_from_c(c: float) -> float:
	return c * 9.0 / 5.0 + 32.0

# ---------------------------------------------------------------------------
# GDD helpers
# ---------------------------------------------------------------------------

static func gdd_daily(tmax_c: float, tmin_c: float, tbase_c: float) -> float:
	# Clamp tmin to tbase (and tmax to at least tbase) before averaging, per standard GDD method.
	var tmin_clamped := maxf(tmin_c, tbase_c)
	var tmax_clamped := maxf(tmax_c, tmin_clamped)
	var avg := (tmax_clamped + tmin_clamped) / 2.0
	return maxf(0.0, avg - tbase_c)

static func gdd_accumulate_series(tmax: Array, tmin: Array, tbase_c: float) -> float:
	var total := 0.0
	var n := mini(tmax.size(), tmin.size())
	for i in n:
		total += gdd_daily(_to_float(tmax[i], 0.0), _to_float(tmin[i], 0.0), tbase_c)
	return total
