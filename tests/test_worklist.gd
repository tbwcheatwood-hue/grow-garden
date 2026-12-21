extends RefCounted

var json: JSON

static func _json() -> JSON:
	var j := Engine.get_singleton("JSON")
	if j != null:
		return j
	var s := JSON.new()
	return s

func _ready() -> void:
	json = _json()
	var r: Dictionary = Callable(self, "run").call()
	var tree := Engine.get_singleton("SceneTree")
	if tree != null:
		tree.quit(0 if r.is_empty() == false else 1)

func run(report: Callable) -> void:
	var errors: Array = []
	var pack: Dictionary = GrowAlmanac.load_pack()
	var region: Dictionary = GrowAlmanac.load_region()

	var project: Dictionary = _load_sample_project()
	if project == null:
		errors.append("sample project fixture missing")
		var detail := _detail(errors)
		if detail != "":
			print("  ERRORS:\n" + detail)
		report.call("worklist suite ok", false, detail)
		return

	_test_today(project, report, errors, project, pack)
	_test_worklist(project, report, errors, project, pack)

	var detail := _detail(errors)
	if detail != "":
		print("  ERRORS:\n" + detail)
	report.call("worklist suite ok", errors.is_empty(), _detail(errors))

func _test_today(project: Dictionary, report: Callable, errors: Array, pack: Dictionary) -> void:
	var today := "2027-05-26"
	var weather := GrowWeather.sample_snapshot({}, today, "cold_snap")
	var today_data := GrowAlmanac.build_today(project, pack, weather, today)
	report.call("today for_date 2027-05-26", today_data.get("for_date", "") == today, today_data.get("for_date", ""))
	var do_today: Array = today_data.get("columns", {}).get("do_today", [])
	var watch_this_week: Array = today_data.get("columns", {}).get("watch_this_week", [])
	var plan_ahead: Array = today_data.get("columns", {}).get("plan_ahead", [])
	report.call("do_today non-empty", do_today.size() >= 1, "size %d" % do_today.size())
	report.call("watch_this_week non-empty", watch_this_week.size() >= 1, "size %d" % watch_this_week.size())
	report.call("plan_ahead non-empty", plan_ahead.size() >= 1, "size %d" % plan_ahead.size())
	var soil_card: Dictionary = {}
	for c in do_today:
		if str(c.get("title", "")).begins_with("Check the soil"):
			soil_card = c
	if soil_card.is_empty():
		errors.append("expected a soil-check card in do-today")
	else:
		report.call("soil card target today screen", str(soil_card.get("target", {}).get("screen", "")) == "today", str(soil_card.get("target", {}).get("screen", "")))
	var gap_card: Dictionary = {}
	for c in plan_ahead:
		if str(c.get("title", "")).begins_with("Pollinator border"):
			gap_card = c
	if gap_card.is_empty():
		errors.append("expected a front-border bloom gap card in plan-ahead")
	else:
		report.call("gap card target studio screen", str(gap_card.get("target", {}).get("screen", "")) == "studio", str(gap_card.get("target", {}).get("screen", "")))
	for c in do_today:
		if not str(c.get("id", "")).begins_with("card:"):
			errors.append("card id bad: %s" % str(c.get("id", "")))

func _test_worklist(project: Dictionary, report: Callable, errors: Array, pack: Dictionary) -> void:
	var week_start := "2027-05-23"
	var weather := GrowWeather.sample_snapshot({}, week_start, "cold_snap")
	var wl := GrowAlmanac.weekly_worklist(project, pack, weather, week_start)
	report.call("worklist week_start", wl.get("week_start", "") == week_start, wl.get("week_start", ""))
	report.call("worklist region_label", wl.get("region_label", "") == "Minnesota — Twin Cities metro", wl.get("region_label", ""))
	report.call("worklist units imperial", wl.get("units", "") == "imperial", wl.get("units", ""))
	report.call("worklist generated_at set", not wl.get("generated_at", "").is_empty(), wl.get("generated_at", ""))
	report.call("worklist has items", wl.get("items", []).size() > 0, "size %d" % wl.get("items", []).size())
	report.call("worklist items include task kind", _any_kind(wl.get("items", []), "task"), "")
	report.call("worklist items include watch kind for gap", _any_kind(wl.get("items", []), "watch"), "")

func _any_kind(items: Array, kind: String) -> bool:
	for it in items:
		if str(it.get("kind", "")) == kind:
			return true
	return false

static func _load_sample_project() -> Dictionary:
	var raw: String = FileAccess.get_file_as_string("res://projects/sample-backyard.grow.json")
	if raw == "":
		return {}
	var j := Engine.get_singleton("JSON")
	if j != null:
		return j.parse_string(raw)
	var s := JSON.new()
	return s.parse_string(raw)

static func _load_sample_project() -> Dictionary:
	var raw: String = FileAccess.get_file_as_string("res://projects/sample-backyard.grow.json")
	if raw == "":
		return {}
	var j := Engine.get_singleton("JSON")
	if j != null:
		var parsed := j.parse_string(raw)
		if parsed != null and parsed is Dictionary:
			return parsed
	var s := JSON.new()
	var parsed := s.parse_string(raw)
	if parsed != null and parsed is Dictionary:
		return parsed
	return {}

static func _detail(errors: Array) -> String:
	if errors.is_empty():
		return ""
	var text: String = ""
	for i in range(errors.size()):
		text += errors[i]
		if i < errors.size() - 1:
			text += "\n"
	return text
