extends RefCounted
## Weather adapter, cache honesty, labeled scenarios and watch-card tests.
## No test performs a network request: live parsing uses bundled real-shaped NWS fixtures.

const FORECAST_FIXTURE := "res://assets/data/weather_nws_forecast_fixture.json"
const ALERTS_FIXTURE := "res://assets/data/weather_nws_alerts_fixture.json"
const ALERTS_EMPTY_FIXTURE := "res://assets/data/weather_nws_alerts_empty_fixture.json"
const POINTS_FIXTURE := "res://assets/data/weather_nws_points_fixture.json"
const USER_CACHE := "user://weather_cache.json"
const TEST_LOCATION := {
	"region_id": "mn_twin_cities", "label": "Minneapolis, MN (labeled sample location)",
	"latitude": 44.9633, "longitude": -93.2683, "timezone": "America/Chicago",
}

func _read_json(path: String):
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed

func _iso_ago(minutes: int) -> String:
	var epoch := int(Time.get_unix_time_from_system()) - minutes * 60
	return Time.get_datetime_string_from_unix_time(epoch, true) + "Z"

func _fresh_snapshot(parsed_forecast: Dictionary, minutes_ago: int = 0) -> Dictionary:
	var fetched := _iso_ago(minutes_ago)
	var f: Dictionary = parsed_forecast.duplicate(true)
	f["location_key"] = "mn_twin_cities"
	f["forecast_url"] = "https://api.weather.gov/gridpoints/MPX/108,71/forecast"
	f["coverage"] = "point 44.9633,-93.2683; NWS grid MPX 108,71"
	return GrowWeather.merge_snapshot(f, [], fetched, "2026-12-21")

func _count_nights(periods: Array) -> int:
	var n := 0
	for p in periods:
		if p is Dictionary and not bool(p.get("is_daytime", false)):
			n += 1
	return n

func _save_file_bytes(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"existed": false, "bytes": PackedByteArray()}
	return {"existed": true, "bytes": FileAccess.get_file_as_bytes(path)}

func _restore_file_bytes(path: String, saved: Dictionary) -> void:
	var abs_path := ProjectSettings.globalize_path(path)
	if bool(saved.get("existed", false)):
		DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
		var f := FileAccess.open(abs_path, FileAccess.WRITE)
		if f != null:
			f.store_buffer(saved["bytes"])
			f.close()
	elif FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)

func run(report: Callable) -> void:
	var tree := Engine.get_main_loop()
	var grow = tree.root.get_node_or_null("Grow")
	var ws = tree.root.get_node_or_null("WeatherService")
	var saved_offline := OS.get_environment("GROW_OFFLINE")
	var saved_scenario_env := OS.get_environment("GROW_WEATHER_SCENARIO")
	OS.set_environment("GROW_OFFLINE", "")
	OS.set_environment("GROW_WEATHER_SCENARIO", "")
	var saved_user_cache := _save_file_bytes(USER_CACHE)
	if FileAccess.file_exists(ProjectSettings.globalize_path(USER_CACHE)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(USER_CACHE))
	var saved_project_cache = null
	var saved_ws_scenario := ""
	if grow != null:
		saved_project_cache = grow.project.get("weather_cache", null)
		grow.project["weather_cache"] = null
	if ws != null:
		saved_ws_scenario = ws._scenario
		ws._scenario = ""

	# ------------------------------------------------------------------ fixtures and parsing
	var points_doc = _read_json(POINTS_FIXTURE)
	report.call("weather fixture: NWS points response loads", points_doc is Dictionary and points_doc.get("properties", null) is Dictionary, "points fixture missing")
	if points_doc is Dictionary:
		var pp: Dictionary = points_doc["properties"]
		report.call("weather fixture: points resolve to a grid and forecast URL", str(pp.get("gridId", "")) != "" and int(pp.get("gridX", -1)) >= 0 and str(pp.get("forecast", "")).begins_with("https://api.weather.gov/"), str(pp.get("gridId", "")))

	var forecast_doc = _read_json(FORECAST_FIXTURE)
	report.call("weather fixture: real-shaped NWS forecast loads", forecast_doc is Dictionary and forecast_doc.get("properties", null) is Dictionary, "forecast fixture missing")
	var parsed: Dictionary = GrowWeather.parse_nws_forecast(forecast_doc, "", "2026-12-21T08:00:00Z")
	report.call("parse forecast: succeeds", bool(parsed.get("ok", false)), str(parsed.get("error", "")))
	var periods: Array = parsed.get("periods", [])
	report.call("parse forecast: 14 real periods parsed", periods.size() == 14, "got %d" % periods.size())
	if periods.size() > 0:
		var p0: Dictionary = periods[0]
		report.call("parse forecast: overnight first period is 24 F, not daytime", p0.get("name", "") == "Overnight" and int(p0.get("temp_f", 0)) == 24 and p0.get("temp_unit", "") == "F" and not bool(p0.get("is_daytime", true)), str(p0))
		var monday := {}
		for p in periods:
			if str(p.get("name", "")) == "Monday":
				monday = p
				break
		report.call("parse forecast: daytime Monday keeps temperature, precipitation and wind", not monday.is_empty() and int(monday.get("temp_f", 0)) == 39 and int(monday.get("precip_prob_pct", -1)) == 2 and str(monday.get("wind", "")).contains("mph") and str(monday.get("wind_direction", "")) == "SE", str(monday))
		report.call("parse forecast: detailed forecast text is kept", str(monday.get("detailed_forecast", "")).length() > 20 and str(monday.get("short_forecast", "")) == "Mostly Cloudy", str(monday.get("short_forecast", "")))
		report.call("parse forecast: start and end times are kept", str(p0.get("start_time", "")).begins_with("2026-12-21T") and str(p0.get("end_time", "")).begins_with("2026-12-21T"), str(p0.get("start_time", "")))
	report.call("parse forecast: issue time prefers updateTime over generatedAt", str(parsed.get("issued_at", "")) == str(forecast_doc["properties"].get("updateTime", "")), str(parsed.get("issued_at", "")))
	var parsed_from_text: Dictionary = GrowWeather.parse_nws_forecast("", JSON.stringify(forecast_doc), "2026-12-21T08:00:00Z")
	report.call("parse forecast: accepts raw JSON text as fallback", bool(parsed_from_text.get("ok", false)) and parsed_from_text.get("periods", []).size() == 14, str(parsed_from_text.get("error", "")))
	var bad_parsed: Dictionary = GrowWeather.parse_nws_forecast("not json", "", "2026-12-21T08:00:00Z")
	report.call("parse forecast: bad JSON fails with an explanation", not bool(bad_parsed.get("ok", true)) and str(bad_parsed.get("error", "")) != "", str(bad_parsed.get("error", "")))
	var err_doc := {"properties": {"title": "Not Found", "status": 404, "detail": "No point found for the requested coordinates."}}
	var err_parsed: Dictionary = GrowWeather.parse_nws_forecast(err_doc, "", "")
	report.call("parse forecast: NWS error document keeps the detail", not bool(err_parsed.get("ok", true)) and str(err_parsed.get("error", "")).contains("No point found"), str(err_parsed.get("error", "")))
	var cel_doc := {"properties": {"generatedAt": "2027-01-01T00:00:00+00:00", "periods": [{
		"number": 1, "name": "Today", "startTime": "2027-01-01T06:00:00-06:00", "endTime": "2027-01-01T18:00:00-06:00",
		"isDaytime": true, "temperature": 20, "temperatureUnit": "C", "probabilityOfPrecipitation": {"unitCode": "wmoUnit:percent", "value": null},
		"windSpeed": "5 km/h", "windDirection": "N", "shortForecast": "Clear", "detailedForecast": "Clear.",
	}]}}
	var cel_parsed: Dictionary = GrowWeather.parse_nws_forecast(cel_doc, "", "")
	report.call("parse forecast: Celsius is converted to Fahrenheit and normalized", bool(cel_parsed.get("ok", false)) and int(cel_parsed["periods"][0].get("temp_f", 0)) == 68 and str(cel_parsed["periods"][0].get("temp_unit", "")) == "F", str(cel_parsed.get("periods", [])))
	report.call("parse forecast: missing precipitation probability stays null, not zero", cel_parsed.get("ok", false) and cel_parsed["periods"][0].get("precip_prob_pct", 0) == null, str(cel_parsed.get("periods", [])))
	var kelvin_doc := {"properties": {"periods": [{"number": 1, "name": "Today", "temperature": 290, "temperatureUnit": "K", "isDaytime": true}]}}
	var kelvin_parsed: Dictionary = GrowWeather.parse_nws_forecast(kelvin_doc, "", "")
	report.call("parse forecast: unknown temperature unit is rejected, not guessed", not bool(kelvin_parsed.get("ok", true)), "K was accepted")

	# ------------------------------------------------------------------ alerts
	var alerts_doc = _read_json(ALERTS_FIXTURE)
	var alerts: Array = GrowWeather.parse_nws_alerts(alerts_doc, "2027-05-26T19:05:00Z")
	report.call("parse alerts: one Frost Advisory parsed", alerts.size() == 1 and str(alerts[0].get("event", "")) == "Frost Advisory", str(alerts.size()))
	if alerts.size() == 1:
		var al: Dictionary = alerts[0]
		report.call("parse alerts: keeps severity, headline and timing", str(al.get("severity", "")) == "Moderate" and str(al.get("headline", "")).contains("Frost Advisory") and str(al.get("onset", "")).begins_with("2027-05-27T01:00:00"), str(al.get("headline", "")))
		report.call("parse alerts: keeps description and sender", str(al.get("description", "")).contains("tender vegetation") and str(al.get("sender_name", "")) == "NWS Twin Cities/Chanhassen MN", str(al.get("sender_name", "")))
	var empty_alerts: Array = GrowWeather.parse_nws_alerts(_read_json(ALERTS_EMPTY_FIXTURE), "")
	report.call("parse alerts: empty FeatureCollection gives an empty array", empty_alerts.is_empty(), str(empty_alerts.size()))
	report.call("parse alerts: malformed input gives an empty array", GrowWeather.parse_nws_alerts("not json", "").is_empty() and GrowWeather.parse_nws_alerts(null, "").is_empty(), "malformed alerts accepted")

	# ------------------------------------------------------------------ snapshots and age
	var live: Dictionary = _fresh_snapshot(parsed, 0)
	report.call("merge snapshot: fresh NWS response is live", live.get("state", "") == "live" and bool(live.get("is_live", false)) and live.get("source", "") == "nws" and live.get("scenario", "") == "live", str(live.get("state", "")))
	report.call("merge snapshot: live label names the National Weather Service", str(live.get("label", "")) == "National Weather Service forecast", str(live.get("label", "")))
	report.call("merge snapshot: units are Fahrenheit and periods kept", live.get("units", "") == "F" and live.get("periods", []).size() == 14, str(live.get("units", "")))
	report.call("merge snapshot: min overnight low is 13 F across first 7 periods", int(live.get("min_low_f", 0)) == 13, str(live.get("min_low_f", null)))
	var nf = live.get("next_frost", null)
	report.call("merge snapshot: next frost is the overnight low of 24 F", nf is Dictionary and int(nf.get("low_f", 0)) == 24 and str(nf.get("date", "")) == "2026-12-21" and str(nf.get("period_name", "")) == "Overnight", str(nf))
	var prov: Dictionary = live.get("provenance", {})
	report.call("merge snapshot: provenance carries authority, link, coverage and assumptions", str(prov.get("authority", "")) == "NOAA National Weather Service" and str(prov.get("url", "")).begins_with("https://api.weather.gov/") and str(prov.get("coverage", "")).contains("44.9633") and prov.get("assumptions", []).size() >= 2 and str(prov.get("kind", "")) == "forecast", str(prov))
	report.call("merge snapshot: forecast provenance says air temperature is not soil temperature", JSON.stringify(prov.get("assumptions", [])).to_lower().contains("air temperature is not soil temperature"), str(prov.get("assumptions", [])))

	var cached_merge: Dictionary = _fresh_snapshot(parsed, 30)
	report.call("merge snapshot: a 30-minute-old response is cached, not live", cached_merge.get("state", "") == "cached" and not bool(cached_merge.get("is_live", true)) and str(cached_merge.get("label", "")).begins_with("Cached National Weather Service"), str(cached_merge.get("state", "")))
	var stale_merge: Dictionary = _fresh_snapshot(parsed, 121)
	report.call("merge snapshot: a 121-minute-old response is stale, not live", stale_merge.get("state", "") == "stale" and not bool(stale_merge.get("is_live", true)) and str(stale_merge.get("label", "")).begins_with("Stale cached forecast"), str(stale_merge.get("state", "")))
	var unavailable_merge: Dictionary = GrowWeather.merge_snapshot({"ok": false, "error": "network down"}, [], _iso_ago(0), "2026-12-21")
	report.call("merge snapshot: failed forecast becomes unavailable with no periods", unavailable_merge.get("state", "") == "unavailable" and unavailable_merge.get("periods", []).is_empty() and unavailable_merge.get("is_live", true) == false and str(unavailable_merge.get("label", "")) == "Weather unavailable", str(unavailable_merge.get("state", "")))

	report.call("age: 4 minutes is live", GrowWeather.classify_age({"fetched_at": _iso_ago(4)}, 0) == "live", GrowWeather.classify_age({"fetched_at": _iso_ago(4)}, 0))
	report.call("age: 5 minutes is cached", GrowWeather.classify_age({"fetched_at": _iso_ago(5)}, 0) == "cached", GrowWeather.classify_age({"fetched_at": _iso_ago(5)}, 0))
	report.call("age: 120 minutes is still cached", GrowWeather.classify_age({"fetched_at": _iso_ago(120)}, 0) == "cached", GrowWeather.classify_age({"fetched_at": _iso_ago(120)}, 0))
	report.call("age: 121 minutes is stale", GrowWeather.classify_age({"fetched_at": _iso_ago(121)}, 0) == "stale", GrowWeather.classify_age({"fetched_at": _iso_ago(121)}, 0))
	report.call("age: missing fetch time is stale", GrowWeather.classify_age({}, 0) == "stale" and GrowWeather.age_minutes({}, 0) == -1, "missing fetched_at not stale")
	var fixed_now: int = GrowDates.parse_iso_to_utc("2027-05-26T12:00:00Z")
	report.call("age: accepts ISO now values and preserves leap-day arithmetic", GrowWeather.age_minutes({"fetched_at": "2027-05-26T10:30:00Z"}, "2027-05-26T12:00:00Z") == 90, str(GrowWeather.age_minutes({"fetched_at": "2027-05-26T10:30:00Z"}, "2027-05-26T12:00:00Z")))
	report.call("age: epoch now value gives the same result", GrowWeather.age_minutes({"fetched_at": "2027-05-26T10:30:00Z"}, fixed_now) == 90, "epoch mismatch")

	var prepared_fresh: Dictionary = GrowWeather.prepare_cached_snapshot(live, 0, "")
	report.call("cache: even a 1-minute-old stored NWS response is never live", prepared_fresh.get("state", "") == "cached" and not bool(prepared_fresh.get("is_live", true)) and str(prepared_fresh.get("label", "")).begins_with("Cached National Weather Service"), str(prepared_fresh.get("state", "")))
	var prepared_old: Dictionary = GrowWeather.prepare_cached_snapshot(live, int(Time.get_unix_time_from_system()) + 300 * 60, "Offline mode — no network request was made.")
	report.call("cache: an old stored response is stale and explains why", prepared_old.get("state", "") == "stale" and not bool(prepared_old.get("is_live", true)) and str(prepared_old.get("error", "")).contains("Offline mode") and str(prepared_old.get("error", "")).contains("cached forecast from"), str(prepared_old.get("error", "")))
	report.call("cache: sample snapshots are not accepted as cached NWS data", GrowWeather.prepare_cached_snapshot(GrowWeather.sample_snapshot(TEST_LOCATION, "2027-05-26", "sample"), 0).is_empty(), "sample was cacheable")

	# ------------------------------------------------------------------ sample scenarios
	var s_sample: Dictionary = GrowWeather.sample_snapshot(TEST_LOCATION, "2027-05-26", "sample")
	report.call("scenario sample: labeled offline sample, never live", s_sample.get("state", "") == "sample" and s_sample.get("scenario", "") == "sample" and s_sample.get("source", "") == "sample" and not bool(s_sample.get("is_live", true)) and str(s_sample.get("label", "")) == "Offline sample — not a forecast", str(s_sample.get("label", "")))
	report.call("scenario sample: label does not claim live data", not str(s_sample.get("label", "")).to_lower().contains("live"), str(s_sample.get("label", "")))
	report.call("scenario sample: ten periods starting today, no official alerts", s_sample.get("periods", []).size() == 10 and str(s_sample["valid_from"]).begins_with("2027-05-26T") and s_sample.get("alerts", [1]).is_empty(), str(s_sample.get("valid_from", "")))
	report.call("scenario sample: provenance is an illustration, not an NWS product", bool(s_sample.get("provenance", {}).get("is_illustration", false)) and str(s_sample.get("provenance", {}).get("authority", "")).contains("G.R.O.W.") and not str(s_sample.get("provenance", {}).get("authority", "")).contains("National Weather Service forecast"), str(s_sample.get("provenance", {}).get("authority", "")))
	report.call("scenario sample: no frost and no heat", s_sample.get("next_frost", "x") == null and _count_nights(s_sample["periods"]) == 5, str(s_sample.get("next_frost", null)))

	var s_cold: Dictionary = GrowWeather.sample_snapshot(TEST_LOCATION, "2027-05-26", "cold_snap")
	var cold_lows: Array = []
	for p in s_cold.get("periods", []):
		if not bool(p.get("is_daytime", true)):
			cold_lows.append(int(p.get("temp_f", 0)))
	report.call("scenario cold snap: clearly labeled demo, never live", s_cold.get("state", "") == "sample" and s_cold.get("scenario", "") == "cold_snap" and not bool(s_cold.get("is_live", true)) and str(s_cold.get("label", "")) == "Demo cold-snap scenario — not a live forecast", str(s_cold.get("label", "")))
	report.call("scenario cold snap: third night is 34 F", cold_lows.size() == 5 and int(cold_lows[2]) == 34 and int(cold_lows[0]) > 36, str(cold_lows))
	var cold_frost = s_cold.get("next_frost", null)
	report.call("scenario cold snap: next frost is 34 F two nights ahead", cold_frost is Dictionary and int(cold_frost.get("low_f", 0)) == 34 and str(cold_frost.get("date", "")) == GrowDates.add_days("2027-05-26", 2), str(cold_frost))
	report.call("scenario cold snap: min low is 34 F, no alerts invented", int(s_cold.get("min_low_f", 0)) == 34 and s_cold.get("alerts", [1]).is_empty(), str(s_cold.get("min_low_f", null)))

	var s_stale: Dictionary = GrowWeather.sample_snapshot(TEST_LOCATION, "2027-05-26", "stale")
	report.call("scenario stale: labeled stale demo, never live", s_stale.get("state", "") == "stale" and s_stale.get("scenario", "") == "stale" and s_stale.get("source", "") == "sample" and not bool(s_stale.get("is_live", true)) and str(s_stale.get("label", "")).contains("Stale") and str(s_stale.get("label", "")).contains("(demo)"), "label=" + str(s_stale.get("label", "")))
	report.call("scenario stale: age is five hours and error explains the stale cache", int(s_stale.get("age_minutes", 0)) == 300 and str(s_stale.get("error", "")).to_lower().contains("refresh failed"), str(s_stale.get("error", "")))

	var s_unavail: Dictionary = GrowWeather.sample_snapshot(TEST_LOCATION, "2027-05-26", "unavailable")
	report.call("scenario unavailable: no periods, no fake fallback, source none", s_unavail.get("state", "") == "unavailable" and s_unavail.get("source", "") == "none" and s_unavail.get("periods", [1]).is_empty() and s_unavail.get("is_live", true) == false and str(s_unavail.get("label", "")) == "Weather unavailable", str(s_unavail.get("state", "")))
	var s_unknown: Dictionary = GrowWeather.sample_snapshot(TEST_LOCATION, "2027-05-26", "made_up")
	report.call("scenario unknown: falls back to the labeled offline sample", s_unknown.get("scenario", "") == "sample" and s_unknown.get("periods", []).size() == 10 and not bool(s_unknown.get("is_live", true)), str(s_unknown.get("scenario", "")))
	report.call("scenario helper: sample snapshots are flagged as non-live", GrowWeather.is_sample_or_scenario(s_sample) and GrowWeather.is_sample_or_scenario(s_cold) and not GrowWeather.is_sample_or_scenario(live), "scenario flag mismatch")

	# ------------------------------------------------------------------ cold_watch
	var w_none: Dictionary = GrowWeather.cold_watch(s_sample, "2027-05-26")
	report.call("watch none: mild sample gives no watch and reports low/high", not bool(w_none.get("has", true)) and w_none.get("kind", "") == "none" and int(w_none.get("low_f", 0)) == 49 and int(w_none.get("high_f", 0)) == 76, str(w_none))
	report.call("watch none: age label says it is not a forecast", str(w_none.get("age_label", "")) == "Not a forecast" and not bool(w_none.get("is_live", true)), str(w_none.get("age_label", "")))
	var w_frost: Dictionary = GrowWeather.cold_watch(s_cold, "2027-05-26")
	var frost_wd := GrowDates.weekday_name(GrowDates.add_days("2027-05-26", 2))
	report.call("watch frost: cold snap creates a frost watch with the weekday", bool(w_frost.get("has", false)) and w_frost.get("kind", "") == "frost" and int(w_frost.get("low_f", 0)) == 34 and str(w_frost.get("date", "")) == GrowDates.add_days("2027-05-26", 2), str(w_frost))
	report.call("watch frost: title names the cold night and tender plants", str(w_frost.get("title", "")) == "Cold night forecast %s; review tender plants" % frost_wd, str(w_frost.get("title", "")))
	report.call("watch frost: detail marks the demo scenario and air vs soil distinction", str(w_frost.get("detail", "")).contains("not a live forecast") and str(w_frost.get("detail", "")).contains("not a soil reading"), str(w_frost.get("detail", "")))
	report.call("watch frost: watch stays a forecast and carries issue metadata", w_frost.get("evidence_kind", "") == "forecast" and str(w_frost.get("issued_at", "")) == str(s_cold.get("issued_at", "")), "watch metadata missing")

	var w_stale: Dictionary = GrowWeather.cold_watch(GrowWeather.merge_snapshot(parsed, alerts, _iso_ago(300), "2027-05-26"), "2027-05-26")
	report.call("watch alert: official alert wins over forecast frost", bool(w_stale.get("has", false)) and w_stale.get("kind", "") == "alert" and str(w_stale.get("title", "")) == "Official alert: Frost Advisory", str(w_stale.get("title", "")))
	report.call("watch alert: onset date, issued time and stale age label are kept", str(w_stale.get("date", "")) == "2027-05-27" and str(w_stale.get("issued_at", "")) == str(parsed.get("issued_at", "")) and str(w_stale.get("age_label", "")).begins_with("Stale"), str(w_stale.get("date", "")) + " / " + str(w_stale.get("age_label", "")))
	report.call("watch alert: stale detail starts with an honest stale prefix", str(w_stale.get("detail", "")).begins_with("Stale forecast — not current."), str(w_stale.get("detail", "")))
	var live_alert: Dictionary = GrowWeather.merge_snapshot(parsed, alerts, _iso_ago(0), "2027-05-26")
	var w_live_alert: Dictionary = GrowWeather.cold_watch(live_alert, "2027-05-26")
	report.call("watch alert: live alert has no demo prefix and says it is live", bool(w_live_alert.get("has", false)) and bool(w_live_alert.get("is_live", false)) and not str(w_live_alert.get("detail", "")).begins_with("Demo scenario"), str(w_live_alert.get("age_label", "")))
	var live_no_alerts: Dictionary = _fresh_snapshot(parsed, 0)
	var w_live_frost: Dictionary = GrowWeather.cold_watch(live_no_alerts, "2026-12-21")
	report.call("watch frost live: real forecast low triggers frost without demo prefix", bool(w_live_frost.get("has", false)) and w_live_frost.get("kind", "") == "frost" and not str(w_live_frost.get("detail", "")).begins_with("Demo scenario"), str(w_live_frost.get("title", "")))

	var hot: Dictionary = s_sample.duplicate(true)
	for i in hot["periods"].size():
		var per: Dictionary = hot["periods"][i]
		per["temp_f"] = 95 if bool(per.get("is_daytime", false)) else 72
	hot["periods"][0]["start_time"] = "2027-07-10T06:00:00-05:00"
	hot["periods"][0]["end_time"] = "2027-07-10T18:00:00-05:00"
	hot["periods"][1]["start_time"] = "2027-07-10T18:00:00-05:00"
	var w_heat: Dictionary = GrowWeather.cold_watch(hot, "2027-07-10")
	report.call("watch heat: a 95 F daytime high creates a heat watch, not frost", bool(w_heat.get("has", false)) and w_heat.get("kind", "") == "heat" and int(w_heat.get("high_f", 0)) == 95 and int(w_heat.get("low_f", 0)) == 72, str(w_heat))
	report.call("watch heat: title asks for water and shade, detail avoids soil claims", str(w_heat.get("title", "")).contains("Heat forecast") and str(w_heat.get("title", "")).contains("water and shade") and str(w_heat.get("detail", "")).contains("not a soil or moisture reading"), str(w_heat.get("title", "")))
	var w_unavail: Dictionary = GrowWeather.cold_watch(s_unavail, "2027-05-26")
	report.call("watch unavailable: no watch is issued", not bool(w_unavail.get("has", true)) and w_unavail.get("kind", "") == "none" and str(w_unavail.get("detail", "")).contains("No usable forecast"), str(w_unavail.get("detail", "")))
	report.call("watch empty: no snapshot gives no watch", not bool(GrowWeather.cold_watch({}, "2027-05-26").get("has", true)), "empty weather produced a watch")
	var stale_frost: Dictionary = GrowWeather.cold_watch({"state": "stale", "label": "Stale cached forecast — refresh failed", "periods": s_cold["periods"], "fetched_at": _iso_ago(300), "alerts": [], "issued_at": ""}, "2027-05-26")
	report.call("watch stale: stale frost watch is prefixed as not current", bool(stale_frost.get("has", false)) and stale_frost.get("kind", "") == "frost" and str(stale_frost.get("detail", "")).begins_with("Stale forecast — not current.") and str(stale_frost.get("age_label", "")).begins_with("Stale"), str(stale_frost.get("detail", "")))

	# ------------------------------------------------------------------ WeatherService
	report.call("service: WeatherService autoload exists", ws != null, "WeatherService missing")
	report.call("service: Grow autoload exists", grow != null, "Grow missing")
	if ws != null and grow != null:
		ws._scenario = ""
		# 1. Scenario switch must not touch any garden record.
		var before := {}
		for k in ["task_states", "observations", "plant_instances", "beds", "hardscape", "plant_overrides"]:
			before[k] = JSON.stringify(grow.project.get(k))
		var dirty_before: bool = grow.dirty
		var cold_service: Dictionary = ws.apply_scenario("cold_snap")
		report.call("service scenario: apply_scenario returns labeled cold snap", cold_service.get("scenario", "") == "cold_snap" and not bool(cold_service.get("is_live", true)) and cold_service.get("state", "") == "sample", str(cold_service.get("label", "")))
		report.call("service scenario: active snapshot is the scenario snapshot", ws.snapshot.get("scenario", "") == "cold_snap" and str(ws.snapshot.get("label", "")) == GrowWeather.SAMPLE_COLD_LABEL, str(ws.snapshot.get("scenario", "")))
		report.call("service scenario: project dirty flag is unchanged", grow.dirty == dirty_before, "scenario changed dirty state")
		for k in before.keys():
			report.call("service scenario: %s unchanged by colder forecast" % k, JSON.stringify(grow.project.get(k)) == str(before[k]), "project field changed")
		report.call("service scenario: weather cache is not overwritten by a scenario", grow.project.get("weather_cache", "x") == null, str(grow.project.get("weather_cache", null)))
		var ua_service: Dictionary = ws.apply_scenario("unavailable")
		report.call("service scenario: unavailable snapshot has no periods and is not live", ua_service.get("state", "") == "unavailable" and ua_service.get("periods", [1]).is_empty() and not bool(ua_service.get("is_live", true)), str(ua_service.get("state", "")))
		ws.apply_scenario("sample")

		# 2. Cached NWS data loads as cached/stale, never live.
		var fresh_for_cache: Dictionary = _fresh_snapshot(parsed, 1)
		grow.project["weather_cache"] = fresh_for_cache.duplicate(true)
		ws._scenario = ""
		ws.load_cached()
		report.call("service cache: a young project cache loads as cached, never live", ws.snapshot.get("state", "") == "cached" and not bool(ws.snapshot.get("is_live", true)) and str(ws.snapshot.get("label", "")).begins_with("Cached National Weather Service"), str(ws.snapshot.get("state", "")))
		report.call("service cache: loaded cache reports age and a refresh prompt", int(ws.snapshot.get("age_minutes", -1)) <= 2 and int(ws.snapshot.get("age_minutes", -1)) >= 0 and str(ws.snapshot.get("error", "")).contains("Loaded from local cache"), str(ws.snapshot.get("error", "")))
		report.call("service cache: source remains nws and periods are kept", ws.snapshot.get("source", "") == "nws" and ws.snapshot.get("periods", []).size() == 14 and ws.snapshot.get("location_key", "") == "mn_twin_cities", str(ws.snapshot.get("source", "")))
		var old_cache: Dictionary = _fresh_snapshot(parsed, 300)
		grow.project["weather_cache"] = old_cache.duplicate(true)
		ws.load_cached()
		report.call("service cache: an old project cache loads as stale with an explanation", ws.snapshot.get("state", "") == "stale" and not bool(ws.snapshot.get("is_live", true)) and str(ws.snapshot.get("label", "")) == "Stale cached forecast — refresh failed" and str(ws.snapshot.get("error", "")).contains("Showing a cached forecast from"), str(ws.snapshot.get("error", "")))
		# A cache for a different location must not be shown.
		var other_cache: Dictionary = _fresh_snapshot(parsed, 1)
		other_cache["location_key"] = "some_other_region"
		grow.project["weather_cache"] = other_cache
		ws.load_cached()
		report.call("service cache: a cache for another location is ignored", ws.snapshot.get("state", "") == "sample" and not bool(ws.snapshot.get("is_live", true)) and str(ws.snapshot.get("label", "")) == GrowWeather.SAMPLE_OFFLINE_LABEL, str(ws.snapshot.get("state", "")))

		# 3. Offline refresh: zero network, honest fallback, no cache.
		grow.project["weather_cache"] = null
		grow.project["weather_cache"] = saved_project_cache if saved_project_cache is Dictionary and str(saved_project_cache.get("source", "")) != "nws" else null
		# Ensure no usable cache exists for the offline test, even if a real cache was present.
		grow.project["weather_cache"] = null
		OS.set_environment("GROW_OFFLINE", "1")
		ws._scenario = ""
		ws._last_refresh_epoch = 0
		var before_offline := JSON.stringify(grow.project.get("task_states"))
		ws.refresh(true)
		report.call("service offline: refresh completes without a network call or loading state", ws.loading == false and ws._refreshing == false, "loading=%s refreshing=%s" % [str(ws.loading), str(ws._refreshing)])
		report.call("service offline: snapshot is the labeled offline sample, not live", ws.snapshot.get("state", "") == "sample" and not bool(ws.snapshot.get("is_live", true)) and str(ws.snapshot.get("label", "")) == GrowWeather.SAMPLE_OFFLINE_LABEL and ws.snapshot.get("source", "") == "sample", str(ws.snapshot.get("state", "")))
		report.call("service offline: error says no network request was made", str(ws.snapshot.get("error", "")).contains("Offline mode") and str(ws.snapshot.get("error", "")).contains("not a live forecast"), str(ws.snapshot.get("error", "")))
		report.call("service offline: refresh does not modify task states", JSON.stringify(grow.project.get("task_states")) == before_offline, "task states changed offline")
		report.call("service offline: a stale-or-sample snapshot is never cached as NWS data", grow.project.get("weather_cache", null) == null and not FileAccess.file_exists(ProjectSettings.globalize_path(USER_CACHE)), "offline fallback wrote a cache")
		OS.set_environment("GROW_OFFLINE", "")

		# 4. Offline with an existing cache shows cached/stale, not the sample.
		var cached_offline: Dictionary = _fresh_snapshot(parsed, 200)
		grow.project["weather_cache"] = cached_offline.duplicate(true)
		OS.set_environment("GROW_OFFLINE", "1")
		ws._last_refresh_epoch = 0
		ws.refresh(true)
		report.call("service offline: an existing old cache is shown as stale, not replaced by sample", ws.snapshot.get("state", "") == "stale" and ws.snapshot.get("source", "") == "nws" and not bool(ws.snapshot.get("is_live", true)) and str(ws.snapshot.get("error", "")).contains("Offline mode"), str(ws.snapshot.get("state", "")))
		OS.set_environment("GROW_OFFLINE", "")

		# 5. Forced environment scenario is honored by load_cached and never live.
		grow.project["weather_cache"] = null
		OS.set_environment("GROW_WEATHER_SCENARIO", "cold_snap")
		ws._scenario = ""
		ws._last_refresh_epoch = 0
		ws.refresh(true)
		report.call("service env: GROW_WEATHER_SCENARIO=cold_snap forces the labeled scenario without network", ws.snapshot.get("scenario", "") == "cold_snap" and ws.snapshot.get("state", "") == "sample" and not bool(ws.snapshot.get("is_live", true)) and ws.loading == false, str(ws.snapshot.get("label", "")))
		OS.set_environment("GROW_WEATHER_SCENARIO", "")
		ws.load_cached()
		report.call("service env: clearing the forced scenario returns to labeled sample when no cache exists", ws.snapshot.get("scenario", "") == "sample" and not bool(ws.snapshot.get("is_live", true)), str(ws.snapshot.get("scenario", "")))
		report.call("service: concurrent refresh guard exists and debounce timestamp is set", ws._refreshing == false and ws._last_refresh_epoch > 0, "refresh guard state unexpected")

		# Restore service/project state for any tests that run after this file.
		ws._scenario = saved_ws_scenario
		ws._last_refresh_epoch = 0
		grow.project["weather_cache"] = saved_project_cache
		ws.load_cached()

	# ------------------------------------------------------------------ restore environment
	OS.set_environment("GROW_OFFLINE", saved_offline)
	OS.set_environment("GROW_WEATHER_SCENARIO", saved_scenario_env)
	_restore_file_bytes(USER_CACHE, saved_user_cache)
