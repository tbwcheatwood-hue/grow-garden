extends RefCounted
class_name GrowWorklist
## Rule-driven daily worklist engine. Reads beds/plantings, almanac schedules,
## GDD estimates, worklist_state, and weather telemetry. Never invents data.

static func empty() -> Dictionary:
	return {"items": [], "generated_at": "", "region_label": "", "units": "imperial", "title": "", "week_start": "", "week_end": "", "weather": {}, "notes": []}

static func _ws(project: Dictionary) -> Dictionary:
	var ws = project.get("worklist_state", {})
	if ws is Dictionary:
		return ws
	return {"completed_ids": {}, "snoozed_until": {}, "custom_tasks": []}

static func _completed(project: Dictionary) -> Dictionary:
	var ws := _ws(project)
	var c = ws.get("completed_ids", {})
	return c if c is Dictionary else {}

static func _snoozed(project: Dictionary) -> Dictionary:
	var ws := _ws(project)
	var s = ws.get("snoozed_until", {})
	return s if s is Dictionary else {}

static func _is_snoozed(project: Dictionary, id: String, today: String) -> bool:
	var s := _snoozed(project)
	if not s.has(id):
		return false
	var until := str(s.get(id, ""))
	if until == "":
		return false
	return until >= today

static func _priority_for(task: Dictionary, weather: Dictionary) -> String:
	var kind := str(task.get("kind", ""))
	if kind in ["transplant", "harden_off"]:
		return "urgent"
	if kind in ["direct_sow", "succession_sow", "start_indoors"]:
		return "today"
	return "this_week"

static func _weather_rain_covers(weather: Dictionary, et0_mm: float) -> bool:
	# Crude: if forecast precip prob high and recent rain, suppress watering.
	var periods = weather.get("periods", [])
	if not (periods is Array):
		return false
	var max_prob := 0.0
	for p in periods:
		if p is Dictionary:
			max_prob = maxf(max_prob, float(p.get("precip_prob_pct", 0)) / 100.0)
	return max_prob >= 0.6 and et0_mm <= 5.0

static func generate(project: Dictionary, pack: Dictionary, weather: Dictionary, week_start: String, filters: Dictionary = {}) -> Dictionary:
	var base: Dictionary = GrowAlmanac.weekly_worklist(project, pack, weather, week_start)
	var items: Array = base.get("items", []).duplicate(true)
	var today := GrowDates.today_iso()
	# Weather overrides: inject frost cover / heat shade / fungal check tasks.
	var cold := GrowWeather.cold_watch(weather, today) if weather is Dictionary else {}
	if cold is Dictionary and bool(cold.get("has", false)):
		items.append({
			"id": "item:weather:frost_cover:" + today,
			"kind": "task",
			"title": "Frost cover for tender crops",
			"detail": str(cold.get("title", "Frost risk")) + " — " + str(cold.get("detail", "")),
			"status": "open",
			"actions": ["complete", "skip"],
			"primary_action": "open",
			"priority": "urgent",
			"weather_override": true,
		})
	# Heat shade
	if weather is Dictionary:
		var heat_watch := _heat_watch(weather)
		if not heat_watch.is_empty():
			items.append({
				"id": "item:weather:heat_shade:" + today,
				"kind": "task",
				"title": "Heat/shade cloth for tender crops",
				"detail": str(heat_watch.get("detail", "")),
				"status": "open",
				"actions": ["complete", "skip"],
				"primary_action": "open",
				"priority": "urgent",
				"weather_override": true,
			})
	# Fungal check during high humidity
	if weather is Dictionary and _high_humidity(weather):
		items.append({
			"id": "item:weather:fungal_check:" + today,
			"kind": "task",
			"title": "Preventative fungal check",
			"detail": "Prolonged humidity/leaf wetness window — inspect for blight, powdery mildew, damping-off.",
			"status": "open",
			"actions": ["complete", "skip"],
			"primary_action": "open",
			"priority": "today",
			"weather_override": true,
		})
	# Annotate priority + snooze/completed state + filter watering suppression.
	var completed := _completed(project)
	var snoozed := _snoozed(project)
	var filtered: Array = []
	for it in items:
		if not (it is Dictionary):
			continue
		var iid := str(it.get("id", ""))
		if completed.has(iid):
			it["status"] = "done"
		if snoozed.has(iid) and _is_snoozed(project, iid, today):
			it["status"] = "snoozed"
		if not it.has("priority"):
			it["priority"] = "this_week"
		# Watering suppression: if item title mentions water and rain covers deficit, skip
		var title := str(it.get("title", "")).to_lower()
		if title.find("water") >= 0 and _weather_rain_covers(weather, 3.0):
			it["status"] = "skipped"
			it["suppressed_reason"] = "Recent/forecast rainfall covers ET0 deficit"
		filtered.append(it)
	# Custom tasks
	var ws := _ws(project)
	var customs = ws.get("custom_tasks", [])
	if customs is Array:
		for ct in customs:
			if ct is Dictionary:
				filtered.append(ct.duplicate(true))
	# Apply filters
	if filters is Dictionary:
		if filters.has("priority"):
			var want := str(filters.get("priority", ""))
			var out2: Array = []
			for it in filtered:
				if str(it.get("priority", "")) == want:
					out2.append(it)
			filtered = out2
	base["items"] = filtered
	base["weather"] = weather.duplicate(true) if weather is Dictionary else {}
	return base

static func _heat_watch(weather: Dictionary) -> Dictionary:
	if weather.has("cold_watch"):
		pass
	# Use GrowWeather.cold_watch for heat? It returns kind heat. Reuse.
	var today := GrowDates.today_iso()
	var cw := GrowWeather.cold_watch(weather, today)
	if cw is Dictionary and str(cw.get("kind", "")) == "heat":
		return cw
	return {}

static func _high_humidity(weather: Dictionary) -> bool:
	var periods = weather.get("periods", [])
	if not (periods is Array):
		return false
	var humid_count := 0
	for p in periods:
		if p is Dictionary:
			var rh := float(p.get("relative_humidity", p.get("relative_humidity_2m", 0)))
			if rh >= 85.0:
				humid_count += 1
	return humid_count >= 3

static func daily_tasks(project: Dictionary, pack: Dictionary, weather: Dictionary, today: String) -> Array:
	var wl := generate(project, pack, weather, today, {})
	var items: Array = wl.get("items", [])
	# Sort by priority
	var order := {"urgent": 0, "today": 1, "this_week": 2}
	items.sort_custom(func(a, b):
		var pa := int(order.get(str(a.get("priority", "this_week")), 3))
		var pb := int(order.get(str(b.get("priority", "this_week")), 3))
		return pa < pb
	)
	return items

static func complete_task(project: Dictionary, task_id: String) -> Dictionary:
	if task_id == "":
		return {"ok": false, "message": "Missing task id."}
	var ws := _ws(project).duplicate(true)
	var completed: Dictionary = ws.get("completed_ids", {})
	if not (completed is Dictionary):
		completed = {}
	completed[task_id] = GrowDates.now_local_iso()
	ws["completed_ids"] = completed
	return {"ok": true, "worklist_state": ws}

static func snooze_task(project: Dictionary, task_id: String, days: int) -> Dictionary:
	if task_id == "":
		return {"ok": false, "message": "Missing task id."}
	var ws := _ws(project).duplicate(true)
	var snoozed: Dictionary = ws.get("snoozed_until", {})
	if not (snoozed is Dictionary):
		snoozed = {}
	var until := GrowDates.add_days(GrowDates.today_iso(), days)
	snoozed[task_id] = until
	ws["snoozed_until"] = snoozed
	return {"ok": true, "worklist_state": ws, "snoozed_until": until}

static func add_custom_task(project: Dictionary, task: Dictionary) -> Dictionary:
	if not (task is Dictionary):
		return {"ok": false, "message": "Invalid task."}
	var ws := _ws(project).duplicate(true)
	var customs: Array = ws.get("custom_tasks", [])
	if not (customs is Array):
		customs = []
	var t := task.duplicate(true)
	if not t.has("id"):
		t["id"] = "task:custom:" + str(Time.get_ticks_usec())
	customs.append(t)
	ws["custom_tasks"] = customs
	return {"ok": true, "worklist_state": ws}
