extends Control
class_name GrowAlmanacView
## Living Almanac — Year, Month and Week views over GrowAlmanac.almanac_items().
## The calendar only draws windows returned by the shared rules engine. It never computes
## planting dates, text status or eligibility on its own.

const UIKit = preload("res://src/ui/uikit.gd")

const KIND_LABELS := {
	"start_indoors": "Start indoors",
	"harden_off": "Harden off",
	"transplant": "Transplant",
	"direct_sow": "Direct sow",
	"succession_sow": "Succession sow",
	"harvest": "Harvest",
	"care": "Care",
	"bloom": "Bloom window",
	"watch": "Watch",
	"frost": "Watch",
	"heat": "Watch",
	"bloom_gap": "Bloom gap",
	"note": "Note",
}
const KIND_COLORS := {
	"start_indoors": Color("#3E7370"),
	"harden_off": Color("#6F8B6F"),
	"transplant": Color("#22513D"),
	"direct_sow": Color("#B97845"),
	"succession_sow": Color("#C68B45"),
	"harvest": Color("#8E4D66"),
	"care": Color("#5E665B"),
	"bloom": Color("#8E6AA8"),
	"bloom_gap": Color("#6D4A86"),
	"watch": Color("#7A4E1B"),
	"frost": Color("#7A4E1B"),
	"heat": Color("#7A4E1B"),
}
const KIND_INITIALS := {
	"start_indoors": "I",
	"harden_off": "H",
	"transplant": "T",
	"direct_sow": "S",
	"succession_sow": "2",
	"harvest": "V",
	"care": "C",
	"bloom": "B",
	"bloom_gap": "G",
	"watch": "!",
	"frost": "!",
	"heat": "!",
}
const TASK_FILTER_KINDS := ["start_indoors", "harden_off", "transplant", "direct_sow", "succession_sow", "harvest", "care", "bloom"]
const MONTH_DAYS := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

var _root: MarginContainer
var _view_mode := "month"
var _anchor_date := ""
var _year := 2027
var _filter_bed := "all"
var _filter_plant := "all"
var _filter_category := "all"
var _filter_kind := "all"
var _selected_item_id := ""
var _items: Array = []
var _items_by_id: Dictionary = {}
var _window_items: Array = []
var _worklist: Dictionary = {}
var _canvas_items: Array = []
var _canvas_observations: Array = []
var _baseline: Dictionary = {}
var _focused_week_start := ""
var _canvas: AlmanacCanvas
var _side: VBoxContainer
var _side_scroll: ScrollContainer
var _last_project_id := ""
var _last_cursor_sig := ""
var _setting_cursor := false
var _edit_overlay: Control
var _edit_task_id := ""
var _edit_start: LineEdit
var _edit_end: LineEdit
var _edit_note: Control
var _edit_error: Label

# ---------------------------------------------------------------------------
# Static item helpers (also used by the canvas inner class and tests)
# ---------------------------------------------------------------------------

static func kind_label(kind: String) -> String:
	return str(KIND_LABELS.get(kind, kind.capitalize() if kind != "" else "Window"))

static func kind_color(kind: String) -> Color:
	return KIND_COLORS.get(kind, Color("#5E665B"))

static func kind_initial(kind: String) -> String:
	if KIND_INITIALS.has(kind):
		return str(KIND_INITIALS[kind])
	return kind.substr(0, 1).to_upper() if kind != "" else "·"

static func kind_text_color(kind: String) -> Color:
	## Pick dark ink for light fills (bloom, amber, sage) and cream for dark fills.
	var c := kind_color(kind)
	var lum := 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
	return Color("#1E2A22") if lum > 0.52 else Color("#FBF7EE")

static func item_start(it: Dictionary) -> String:
	for k in ["_start", "start_date", "chosen_start", "suggested_start", "date", "start"]:
		var v = it.get(k, "")
		if v is String and GrowDates.is_valid_date(v):
			return v
	return ""

static func item_end(it: Dictionary) -> String:
	var s := item_start(it)
	for k in ["_end", "end_date", "chosen_end", "suggested_end", "date", "end"]:
		var v = it.get(k, "")
		if v is String and GrowDates.is_valid_date(v):
			return v
	return s

static func item_kind(it: Dictionary) -> String:
	for k in ["_kind", "kind", "task_type", "type"]:
		var v = str(it.get(k, ""))
		if v != "":
			return v
	return "care"

static func item_title(it: Dictionary) -> String:
	for k in ["_title", "title", "label", "name"]:
		var v = str(it.get(k, ""))
		if v != "":
			return v
	return "Garden window"

static func item_where(it: Dictionary) -> String:
	for k in ["_where", "where", "bed_name", "location"]:
		var v = str(it.get(k, ""))
		if v != "":
			return v
	return ""

static func item_id(it: Dictionary) -> String:
	if str(it.get("_id", "")) != "":
		return str(it.get("_id", ""))
	for k in ["id", "task_id"]:
		var v := str(it.get(k, ""))
		if v != "":
			return v
	var s := item_start(it)
	return "item:%s:%s:%s:%s" % [str(it.get("plant_instance_id", "")), str(it.get("bed_id", "")), item_kind(it), s]

static func item_task_id(it: Dictionary) -> String:
	## Only real task windows can be edited or completed. Bloom windows and watch cards have no task ID.
	if str(it.get("_task_id", "")) != "":
		return str(it.get("_task_id", ""))
	var k := item_kind(it)
	if k in ["bloom", "watch", "bloom_gap", "frost", "heat"]:
		return ""
	for key in ["task_id", "id"]:
		var v := str(it.get(key, ""))
		if v.begins_with("task:"):
			return v
	return ""

static func _esc(text: String) -> String:
	return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

static func _html_range(a: String, b: String) -> String:
	if not GrowDates.is_valid_date(a):
		return "—"
	if not GrowDates.is_valid_date(b) or b == "":
		b = a
	if a == b:
		return GrowDates.format_short(a) + ", " + str(GrowDates.parse_date(a).get("year", ""))
	return GrowDates.format_range(a, b, true)

static func build_worklist_html(wl: Dictionary) -> String:
	## Self-contained, print-friendly HTML. Includes region, units, generated date/time, forecast
	## label and issue time when used, suggested/chosen/actual dates, evidence and limitations.
	var week_start := str(wl.get("week_start", GrowDates.today_iso()))
	var week_end := str(wl.get("week_end", GrowDates.add_days(week_start, 6)))
	var region := str(wl.get("region_label", "Region not set"))
	var units := str(wl.get("units", "imperial"))
	var units_label := "Imperial (ft/in, °F)" if units == "imperial" else "Metric (m/cm, °C)"
	var generated := str(wl.get("generated_at", ""))
	if generated == "":
		generated = GrowDates.now_local_iso()
	var title := str(wl.get("title", "G.R.O.W. weekly worklist"))
	var weather: Dictionary = wl.get("weather", {}) if wl.get("weather") is Dictionary else {}
	var w_label := str(weather.get("label", weather.get("state_label", "")))
	var w_state := str(weather.get("state", "unavailable"))
	var w_issued := str(weather.get("issued_at", ""))
	var w_age := str(weather.get("age_label", ""))
	var w_fetched := str(weather.get("fetched_at", ""))
	var items: Array = wl.get("items", []) if wl.get("items") is Array else []
	var notes: Array = wl.get("notes", []) if wl.get("notes") is Array else []

	var out: Array = []
	out.append("<!doctype html>")
	out.append("<html lang=\"en\"><head><meta charset=\"utf-8\">")
	out.append("<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">")
	out.append("<title>G.R.O.W. weekly worklist — %s</title>" % _esc(GrowDates.format_week_range(week_start)))
	out.append("<style>")
	out.append(":root{--ink:#1E2A22;--soft:#5E665B;--faint:#8A8F84;--paper:#F7F2E8;--card:#FFFDF8;--line:#D8CCB6;--lilac:#6D4A86;--cedar:#B97845;--forest:#173B2C;}")
	out.append("*{box-sizing:border-box}html,body{margin:0;padding:0;background:var(--paper);color:var(--ink)}")
	out.append("body{font-family:'Lato','Segoe UI',Arial,sans-serif;font-size:10.5pt;line-height:1.45}")
	out.append(".sheet{max-width:190mm;margin:0 auto;padding:16mm 12mm 14mm}")
	out.append(".brand{display:flex;align-items:baseline;justify-content:space-between;border-bottom:2px solid var(--forest);padding-bottom:6px}")
	out.append(".brand strong{font-family:Georgia,'Times New Roman',serif;font-size:24pt;letter-spacing:.02em;color:var(--forest)}")
	out.append(".brand span{font-size:8pt;letter-spacing:.12em;text-transform:uppercase;color:var(--soft)}")
	out.append("h1{font-family:Georgia,'Times New Roman',serif;font-weight:normal;font-size:26pt;line-height:1.1;margin:14px 0 2px}")
	out.append(".meta{display:grid;grid-template-columns:1fr 1fr;gap:2px 18px;margin:8px 0 12px;font-size:9pt;color:var(--soft)}")
	out.append(".meta b{color:var(--ink)}")
	out.append(".weather{border:1px solid var(--line);background:var(--card);border-radius:8px;padding:8px 10px;margin:0 0 12px;font-size:9pt}")
	out.append(".weather b{display:block;font-size:10pt;margin-bottom:2px}")
	out.append("table{width:100%;border-collapse:collapse;margin-top:6px}")
	out.append("th{font-size:8pt;letter-spacing:.08em;text-transform:uppercase;color:var(--soft);text-align:left;border-bottom:1.5px solid var(--forest);padding:6px 5px;vertical-align:bottom}")
	out.append("td{border-bottom:1px solid var(--line);padding:7px 5px;vertical-align:top;font-size:9.5pt}")
	out.append("tr{page-break-inside:avoid}")
	out.append(".chip{display:inline-block;border:1px solid var(--line);border-radius:10px;padding:1px 7px;font-size:8pt;font-weight:bold;white-space:nowrap}")
	out.append(".kind{display:inline-block;min-width:18px;height:18px;line-height:18px;text-align:center;border-radius:4px;color:#fff;font-size:8pt;font-weight:bold;margin-right:4px}")
	out.append(".title{font-weight:bold}")
	out.append(".sub{color:var(--soft);font-size:8.5pt}")
	out.append(".dates{white-space:nowrap;font-variant-numeric:tabular-nums}")
	out.append(".basis{color:var(--soft);font-size:8.5pt}")
	out.append(".gap{color:#7A4E1B;font-weight:bold}")
	out.append(".notes{border-top:1px solid var(--line);margin-top:14px;padding-top:8px;font-size:8.5pt;color:var(--soft)}")
	out.append(".notes li{margin-bottom:3px}")
	out.append(".foot{margin-top:14px;border-top:1.5px solid var(--forest);padding-top:6px;font-size:8pt;color:var(--soft)}")
	out.append("@media print{@page{size:A4;margin:12mm}body{background:#fff}.sheet{max-width:none;padding:0}a{color:inherit;text-decoration:none}}")
	out.append("</style></head><body><div class=\"sheet\">")
	out.append("<div class=\"brand\"><strong>G.R.O.W.</strong><span>Garden Resource and Organization Workspace</span></div>")
	out.append("<h1>%s</h1>" % _esc(title))
	out.append("<div class=\"meta\">")
	out.append("<div><b>Week:</b> %s</div>" % _esc(GrowDates.format_week_range(week_start)))
	out.append("<div><b>Region:</b> %s</div>" % _esc(region))
	out.append("<div><b>Units:</b> %s</div>" % _esc(units_label))
	out.append("<div><b>Generated:</b> %s</div>" % _esc(generated))
	out.append("</div>")
	out.append("<div class=\"weather\"><b>Weather used on this worklist: %s</b>")
	if w_label != "":
		out.append("%s<br>" % _esc(w_label))
	if w_state == "sample":
		out.append("Sample weather — not a forecast. It is shown only as a labeled demo and does not change planting dates.")
	elif w_state == "unavailable":
		out.append("Weather is unavailable. No forecast values are invented for this worklist.")
	elif w_state == "stale":
		out.append("Stale cached forecast. Refresh before relying on it.")
	elif w_state in ["live", "cached"]:
		out.append("Official National Weather Service forecast data.")
	else:
		out.append("No forecast was attached to this worklist.")
	if w_issued != "":
		out.append(" Issued: %s." % _esc(w_issued))
	if w_age != "":
		out.append(" Age: %s." % _esc(w_age))
	if w_fetched != "" and w_issued == "":
		out.append(" Fetched / snapshot: %s." % _esc(w_fetched))
	out.append("</div>")
	out.append("<table><thead><tr><th style=\"width:22%\">Window</th><th>Task / window</th><th style=\"width:14%\">Evidence</th><th style=\"width:22%\">Dates</th></tr></thead><tbody>")
	if items.is_empty():
		out.append("<tr><td colspan=\"4\">No scheduled tasks, bloom windows or watch items in this week for the current filters.</td></tr>")
	for raw in items:
		if not (raw is Dictionary):
			continue
		var it: Dictionary = raw
		var kind := item_kind(it)
		var title_s := item_title(it)
		var where_s := item_where(it)
		var sug_s := str(it.get("suggested_start", it.get("start_date", "")))
		var sug_e := str(it.get("suggested_end", it.get("end_date", sug_s)))
		var cho_s := str(it.get("chosen_start", ""))
		var cho_e := str(it.get("chosen_end", ""))
		var act_s := str(it.get("actual_date", ""))
		var evidence := str(it.get("evidence_label", ""))
		var basis := str(it.get("timing_basis", it.get("why", "")))
		var limits := str(it.get("limitations", ""))
		var status := str(it.get("status", ""))
		if kind in ["bloom", "bloom_gap", "watch", "frost", "heat"]:
			sug_s = item_start(it)
			sug_e = item_end(it)
			cho_s = ""
			cho_e = ""
		var date_bits: Array = []
		if kind == "bloom":
			date_bits.append("Expected window: " + _html_range(sug_s, sug_e))
		elif kind in ["bloom_gap", "watch", "frost", "heat"]:
			date_bits.append(_html_range(item_start(it), item_end(it)))
		else:
			date_bits.append("Suggested: " + _html_range(sug_s, sug_e))
			if cho_s != "" and GrowDates.is_valid_date(cho_s):
				date_bits.append("Chosen: " + _html_range(cho_s, cho_e if GrowDates.is_valid_date(cho_e) else cho_s))
			date_bits.append("Actual: " + (_html_range(act_s, act_s) if GrowDates.is_valid_date(act_s) else "not recorded"))
		var tcell := "<span class=\"kind\" style=\"background:%s\">%s</span><span class=\"title\">%s</span>" % [kind_color(kind).to_html(false), _esc(kind_initial(kind)), _esc(title_s)]
		if where_s != "":
			tcell += "<div class=\"sub\">%s</div>" % _esc(where_s)
		if basis != "":
			tcell += "<div class=\"basis\">%s</div>" % _esc(basis)
		if limits != "":
			tcell += "<div class=\"basis gap\">Guidance gap: %s</div>" % _esc(limits)
		var status_html := ""
		if status != "" and status != "open" and status != "info":
			status_html = "<div class=\"sub\">Status: %s</div>" % _esc(status.capitalize())
		out.append("<tr><td>%s%s</td><td>%s</td><td><span class=\"chip\">%s</span></td><td class=\"dates\">%s</td></tr>" % [
			_esc(kind_label(kind)), status_html, tcell, _esc(evidence if evidence != "" else GrowSchema.evidence_label(str(it.get("evidence_kind", "")))), "<br>".join(date_bits),
		])
	out.append("</tbody></table>")
	if not notes.is_empty():
		out.append("<div class=\"notes\"><b>Notes and limits</b><ul>")
		for n in notes:
			out.append("<li>%s</li>" % _esc(str(n)))
		out.append("</ul></div>")
	out.append("<div class=\"foot\">G.R.O.W. — Garden Resource and Organization Workspace. Planting windows come from reviewed regional growing rules. Bloom windows and bloom-gap results are model estimates, not a bloom forecast. Historical freeze statistics are not a forecast. A living garden can differ from any guide.</div>")
	out.append("</div></body></html>")
	return "\n".join(out) + "\n"

static func write_worklist_html(wl: Dictionary, path: String = "") -> Dictionary:
	var target := path
	if target == "":
		target = "user://exports/grow-weekly-worklist-%s.html" % str(wl.get("week_start", GrowDates.today_iso()))
	var abs_path := target if target.is_absolute_path() else ProjectSettings.globalize_path(target)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "message": "Could not write the print file.", "path": target}
	var html := build_worklist_html(wl)
	f.store_string(html)
	f.close()
	return {"ok": true, "path": target, "abs_path": abs_path, "html": html, "message": ""}

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root = UIKit.margin(28, 15, 28, 12)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	UIKit.full_rect(_root)
	_anchor_date = Grow.today
	if GrowDates.is_valid_date(str(Grow.cursor.get("date", ""))) and str(Grow.cursor.get("source", "")) in ["card", "almanac", "scrub", "today"]:
		_anchor_date = str(Grow.cursor["date"])
	if str(Grow.cursor.get("source", "")) == "card":
		_view_mode = "week"
	_last_cursor_sig = _cursor_sig()
	_last_project_id = str(Grow.project.get("id", ""))
	if not Grow.cursor_changed.is_connected(_on_cursor_changed):
		Grow.cursor_changed.connect(_on_cursor_changed)
	if not Grow.prefs_changed.is_connected(_on_prefs_changed):
		Grow.prefs_changed.connect(_on_prefs_changed)
	if not WeatherService.snapshot_changed.is_connected(_on_weather_changed):
		WeatherService.snapshot_changed.connect(_on_weather_changed)
	refresh()

func _cursor_sig() -> String:
	return "%s|%s" % [str(Grow.cursor.get("date", "")), str(Grow.cursor.get("source", ""))]

func _on_cursor_changed(_cursor: Dictionary) -> void:
	if _setting_cursor:
		return
	_last_cursor_sig = _cursor_sig()
	var src := str(Grow.cursor.get("source", ""))
	var d := str(Grow.cursor.get("date", ""))
	if GrowDates.is_valid_date(d) and src in ["card", "almanac"]:
		_anchor_date = d
		_year = int(GrowDates.parse_date(d)["year"])
		if src == "card":
			_view_mode = "week"
		if is_visible_in_tree():
			refresh()

func _on_prefs_changed() -> void:
	if is_visible_in_tree() and _root != null:
		refresh()

func _on_weather_changed(_snapshot: Dictionary) -> void:
	if is_visible_in_tree() and _root != null:
		refresh()

func _reset_for_project_if_needed() -> void:
	var pid := str(Grow.project.get("id", ""))
	if pid == _last_project_id:
		return
	_last_project_id = pid
	_anchor_date = Grow.today
	_view_mode = "month"
	_selected_item_id = ""
	_filter_bed = "all"
	_filter_plant = "all"
	_filter_category = "all"
	_filter_kind = "all"
	_last_cursor_sig = _cursor_sig()

func _apply_cursor_if_needed() -> void:
	var sig := _cursor_sig()
	if sig == _last_cursor_sig:
		return
	_last_cursor_sig = sig
	var src := str(Grow.cursor.get("source", ""))
	var d := str(Grow.cursor.get("date", ""))
	if GrowDates.is_valid_date(d) and src in ["card", "almanac"]:
		_anchor_date = d
		if src == "card":
			_view_mode = "week"

func _ensure_dates() -> void:
	if not GrowDates.is_valid_date(_anchor_date):
		_anchor_date = Grow.today if GrowDates.is_valid_date(Grow.today) else GrowDates.today_iso()
	_year = int(GrowDates.parse_date(_anchor_date)["year"])
	_focused_week_start = GrowDates.start_of_week(_anchor_date)

# ---------------------------------------------------------------------------
# Data and refresh
# ---------------------------------------------------------------------------

func _plant_label(plant_id: String) -> String:
	var pdef := Grow.pack_plant(plant_id)
	if pdef.is_empty():
		return plant_id
	var name := str(pdef.get("common_name", plant_id))
	var cultivar := str(pdef.get("cultivar", "")) if pdef.get("cultivar") != null else ""
	if cultivar != "":
		name += " ‘" + cultivar + "’"
	return name

func _filters_dict() -> Dictionary:
	var f: Dictionary = {}
	if _filter_bed != "all":
		f["bed_id"] = _filter_bed
	if _filter_plant != "all":
		f["plant_id"] = _filter_plant
	if _filter_category != "all":
		f["category"] = _filter_category
	if _filter_kind != "all":
		f["kind"] = _filter_kind
		f["task_type"] = _filter_kind
	return f

func _prepare_item(raw: Dictionary) -> Dictionary:
	var it: Dictionary = raw.duplicate(true)
	var id := item_id(it)
	it["_id"] = id
	var s := item_start(it)
	var e := item_end(it)
	if s == "" or not GrowDates.is_valid_date(s):
		s = ""
		e = ""
	elif e == "" or not GrowDates.is_valid_date(e) or GrowDates.date_to_ordinal(e) < GrowDates.date_to_ordinal(s):
		e = s
	it["_start"] = s
	it["_end"] = e
	var kind := item_kind(it)
	it["_kind"] = kind
	it["_title"] = item_title(it)
	var inst := GrowSchema.find_instance(Grow.project, str(it.get("plant_instance_id", "")))
	if str(it.get("bed_id", "")) == "" and not inst.is_empty():
		it["bed_id"] = str(inst.get("bed_id", ""))
	if str(it.get("plant_id", "")) == "" and not inst.is_empty():
		it["plant_id"] = str(inst.get("plant_id", ""))
	var pdef := Grow.pack_plant(str(it.get("plant_id", "")))
	it["_plant_category"] = str(pdef.get("category", ""))
	var raw_cat := str(it.get("category", ""))
	if raw_cat in ["edible", "flower"]:
		it["_category"] = raw_cat
	elif it["_plant_category"] in ["vegetable", "herb"]:
		it["_category"] = "edible"
	elif it["_plant_category"] in ["perennial", "flower"]:
		it["_category"] = "flower"
	else:
		it["_category"] = ""
	var where_s := item_where(it)
	if where_s == "":
		var bed := GrowSchema.find_bed(Grow.project, str(it.get("bed_id", "")))
		if not bed.is_empty():
			where_s = str(bed.get("name", ""))
	it["_where"] = where_s
	it["_task_id"] = item_task_id(it)
	return it

func _matches_filters(it: Dictionary) -> bool:
	if _filter_bed != "all":
		var bid := str(it.get("bed_id", ""))
		if bid == "":
			var inst := GrowSchema.find_instance(Grow.project, str(it.get("plant_instance_id", "")))
			bid = str(inst.get("bed_id", ""))
		if bid != _filter_bed:
			return false
	if _filter_plant != "all":
		var pid := str(it.get("plant_id", ""))
		if pid == "":
			var inst2 := GrowSchema.find_instance(Grow.project, str(it.get("plant_instance_id", "")))
			pid = str(inst2.get("plant_id", ""))
		if pid != _filter_plant:
			return false
	if _filter_category != "all" and str(it.get("_category", "")) != _filter_category:
		return false
	if _filter_kind != "all" and str(it.get("_kind", item_kind(it))) != _filter_kind:
		return false
	return true

func _window_as_item(w: Dictionary) -> Dictionary:
	var start := str(w.get("start_date", ""))
	var end := str(w.get("end_date", start))
	return {
		"id": "bloom:%s:%s" % [str(w.get("plant_instance_id", "")), start],
		"kind": "bloom",
		"title": "Bloom window · %s" % _plant_label(str(w.get("plant_id", ""))),
		"plant_instance_id": str(w.get("plant_instance_id", "")),
		"plant_id": str(w.get("plant_id", "")),
		"bed_id": str(w.get("bed_id", "")),
		"start_date": start, "end_date": end,
		"suggested_start": start, "suggested_end": end,
		"evidence_kind": str(w.get("evidence_kind", "model")),
		"evidence_label": str(w.get("evidence_label", GrowSchema.evidence_label(str(w.get("evidence_kind", "model"))))),
		"why": str(w.get("why", w.get("label", "Estimated bloom range from the cited regional rule."))),
		"timing_basis": str(w.get("timing_basis", "Estimated bloom range for established plants in this region.")),
		"limitations": str(w.get("limitations", "Estimated bloom range, not a bloom forecast. A living garden can differ.")),
		"provenance": w.get("provenance", []),
	}

func _prepare_observations() -> Array:
	var out: Array = []
	for raw in Grow.project.get("observations", []):
		if not (raw is Dictionary):
			continue
		var obs: Dictionary = raw
		var at := str(obs.get("observed_at", ""))
		if at.length() < 10 or not GrowDates.is_valid_date(at.substr(0, 10)):
			continue
		var date := at.substr(0, 10)
		if int(date.substr(0, 4)) != _year:
			continue
		var kind := str(obs.get("kind", "note"))
		if _filter_kind != "all":
			if _filter_kind == "bloom" and kind != "first_bloom":
				continue
			if _filter_kind != "bloom" and kind in ["first_bloom", "frost", "soil", "note"]:
				continue
		var inst := GrowSchema.find_instance(Grow.project, str(obs.get("plant_instance_id", "")))
		var bed_id := str(inst.get("bed_id", "")) if not inst.is_empty() else str(obs.get("garden_object_id", ""))
		var plant_id := str(obs.get("plant_id", "")) if str(obs.get("plant_id", "")) != "" else (str(inst.get("plant_id", "")) if not inst.is_empty() else "")
		if _filter_bed != "all" and bed_id != _filter_bed:
			continue
		if _filter_plant != "all" and plant_id != _filter_plant:
			continue
		if _filter_category != "all":
			var pdef := Grow.pack_plant(plant_id)
			var cat := str(pdef.get("category", ""))
			var mapped := "edible" if cat in ["vegetable", "herb"] else ("flower" if cat in ["perennial", "flower"] else "")
			if mapped != _filter_category:
				continue
		out.append({"date": date, "kind": kind})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a["date"]) < str(b["date"]))
	return out

func _weather_line() -> String:
	var w: Dictionary = WeatherService.snapshot if WeatherService.snapshot is Dictionary else {}
	var state := str(w.get("state", "unavailable"))
	if state == "sample":
		return "Weather on this page: offline sample — not a forecast. Sample data never changes planting windows."
	if state == "unavailable":
		return "Weather on this page: unavailable. The worklist does not invent forecast values."
	if state == "stale":
		return "Weather on this page: stale cache — refresh in Today before relying on it."
	if state == "cached":
		return "Weather on this page: cached NWS forecast — " + str(w.get("age_label", "age not stated"))
	if state == "live":
		return "Weather on this page: live NWS forecast" + (" — issued " + str(w.get("issued_at", "")) if str(w.get("issued_at", "")) != "" else "")
	return "Weather on this page: unavailable."

func _weather_for_worklist() -> Dictionary:
	var w: Dictionary = WeatherService.snapshot if WeatherService.snapshot is Dictionary else {}
	if w.is_empty():
		return {"state": "unavailable", "label": "Weather unavailable", "scenario": "unavailable"}
	return {
		"state": str(w.get("state", "unavailable")),
		"label": str(w.get("label", "Weather")),
		"issued_at": str(w.get("issued_at", "")),
		"fetched_at": str(w.get("fetched_at", "")),
		"age_label": str(w.get("age_label", "")),
		"scenario": str(w.get("scenario", "")),
	}

func refresh() -> void:
	if _root == null or Grow.project.is_empty():
		return
	_reset_for_project_if_needed()
	_apply_cursor_if_needed()
	_ensure_dates()
	_focused_week_start = GrowDates.start_of_week(_anchor_date)
	_year = int(GrowDates.parse_date(_anchor_date)["year"])
	var project: Dictionary = Grow.project
	var pack: Dictionary = Grow.pack
	var filters := _filters_dict()

	_baseline = GrowAlmanac.baseline_freeze_dates(project, Grow.region, _year)

	# Main calendar windows from the shared rules engine.
	var raw_items: Array = GrowAlmanac.almanac_items(project, pack, filters.get("bed_id", ""), filters.get("plant_id", ""), filters.get("category", ""), filters.get("kind", ""), filters.get("task_type", ""))
	var prepared_raw: Array = []
	var seen_ids: Dictionary = {}
	var seen_blooms: Dictionary = {}
	for raw in raw_items:
		if not (raw is Dictionary):
			continue
		var it := _prepare_item(raw)
		if str(it["_start"]) == "":
			continue
		seen_ids[str(it["_id"])] = true
		if str(it["_kind"]) == "bloom":
			seen_blooms[str(it.get("plant_instance_id", ""))] = true
		if _matches_filters(it):
			prepared_raw.append(it)

	# Bloom windows are always generated by the engine; add any that almanac_items did not include.
	var raw_windows: Array = GrowAlmanac.bloom_windows(project, pack, _year)
	var window_items: Array = []
	for w in raw_windows:
		if not (w is Dictionary):
			continue
		if seen_blooms.has(str(w.get("plant_instance_id", ""))):
			continue
		var wi := _prepare_item(_window_as_item(w))
		if str(wi["_start"]) == "":
			continue
		window_items.append(wi)
		if _matches_filters(wi):
			prepared_raw.append(wi)

	prepared_raw.sort_custom(_item_sort)
	_items = prepared_raw
	_items_by_id.clear()
	for it in _items:
		_items_by_id[str(it["_id"])] = it
	if _selected_item_id != "" and not _items_by_id.has(_selected_item_id):
		_selected_item_id = ""
	_window_items = window_items
	_canvas_observations = _prepare_observations()

	# Weekly worklist from the rules engine, then apply the same defensive filters.
	var week_start := _focused_week_start
	var raw_wl = GrowAlmanac.weekly_worklist(project, pack, WeatherService.snapshot if WeatherService.snapshot is Dictionary else {}, week_start)
	var wl: Dictionary = raw_wl.duplicate(true) if raw_wl is Dictionary else {}
	var wl_items_raw: Array = wl.get("items", []) if wl.get("items") is Array else []
	var wl_items: Array = []
	var wl_ids: Dictionary = {}
	for raw in wl_items_raw:
		if not (raw is Dictionary):
			continue
		var it2 := _prepare_item(raw)
		var key := str(it2["_id"])
		if wl_ids.has(key):
			continue
		wl_ids[key] = true
		if _matches_filters(it2):
			wl_items.append(it2)
	wl["items"] = wl_items
	wl["week_start"] = week_start
	wl["week_end"] = GrowDates.add_days(week_start, 6)
	if str(wl.get("region_label", "")) == "":
		wl["region_label"] = str(Grow.region.get("label", Grow.project.get("region", {}).get("label", "Region not set")))
	if str(wl.get("units", "")) == "":
		wl["units"] = Grow.units
	if str(wl.get("generated_at", "")) == "":
		wl["generated_at"] = GrowDates.now_local_iso()
	if str(wl.get("title", "")) == "":
		wl["title"] = "G.R.O.W. weekly worklist"
	if not (wl.get("weather") is Dictionary):
		wl["weather"] = _weather_for_worklist()
	_worklist = wl
	_canvas_items = _items
	_build()

func _item_sort(a: Dictionary, b: Dictionary) -> bool:
	var sa := str(a.get("_start", ""))
	var sb := str(b.get("_start", ""))
	if sa != sb:
		return sa < sb
	var ka := str(a.get("_kind", ""))
	var kb := str(b.get("_kind", ""))
	if ka != kb:
		return ka < kb
	return str(a.get("_id", "")) < str(b.get("_id", ""))

# ---------------------------------------------------------------------------
# Build page
# ---------------------------------------------------------------------------

func _units_label() -> String:
	return "Imperial (ft/in, °F)" if Grow.units == "imperial" else "Metric (m/cm, °C)"

func _generated_label() -> String:
	return GrowDates.format_long(Grow.today)

func _focus_title() -> String:
	match _view_mode:
		"year":
			return str(_year)
		"week":
			return GrowDates.format_week_range(_focused_week_start)
		_:
			var p := GrowDates.parse_date(_anchor_date)
			return "%s %d" % [GrowDates.month_name(int(p["month"])), int(p["year"])]

func _build() -> void:
	if _root == null:
		return
	UIKit.clear_children(_root)
	var page := UIKit.vbox(8)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root.add_child(page)

	page.add_child(_build_header())
	page.add_child(_build_toolbar())
	page.add_child(_build_filter_bar())

	var body := UIKit.hbox(14)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var left := UIKit.vbox(7)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var canvas_panel := UIKit.panel(UIKit.C_CARD, 14, UIKit.C_LINE, 1, 5, 5)
	canvas_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas = AlmanacCanvas.new()
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.custom_minimum_size = Vector2(640, 470)
	_canvas.item_clicked.connect(_on_canvas_item_clicked)
	_canvas.item_activated.connect(_jump_item)
	_canvas.date_selected.connect(_on_canvas_date)
	canvas_panel.add_child(_canvas)
	left.add_child(canvas_panel)
	left.add_child(_build_legend())
	body.add_child(left)

	_side_scroll = UIKit.scroll_box()
	_side_scroll.custom_minimum_size.x = 466
	_side_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_side = UIKit.vbox(9)
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side_scroll.add_child(_side)
	body.add_child(_side_scroll)
	page.add_child(body)

	_build_side()
	_configure_canvas()

func _configure_canvas() -> void:
	if _canvas == null:
		return
	_canvas.configure(_view_mode, _year, _anchor_date, _canvas_items, _canvas_observations, bool(Grow.prefs.get("traditions", false)), _selected_item_id, Grow.today)

func _build_header() -> Control:
	var top := UIKit.hbox(16)
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var left := UIKit.vbox(1)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(UIKit.section_label("LIVING ALMANAC", UIKit.C_LILAC_DARK))
	left.add_child(UIKit.label("The garden year, window by window", 34, UIKit.C_INK, "display"))
	var region_label := str(Grow.region.get("label", Grow.project.get("region", {}).get("label", "Region not set")))
	left.add_child(UIKit.wrapped_label("%s  ·  Planning year %d  ·  %s  ·  Generated %s" % [region_label, _year, _units_label(), _generated_label()], 11, UIKit.C_INK_SOFT, "regular", 880.0))
	top.add_child(left)

	var right := UIKit.vbox(4)
	right.size_flags_horizontal = Control.SIZE_SHRINK_END
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	var brow := UIKit.hbox(7)
	brow.alignment = BoxContainer.ALIGNMENT_END
	var base_source := str(_baseline.get("source", "historical_estimate"))
	brow.add_child(UIKit.chip("MANUAL BASELINE" if base_source == "manual_baseline" else "HISTORICAL BASELINE · NOAA NORMALS", "user_plan" if base_source == "manual_baseline" else "historical_estimate", 9))
	var trad_on := bool(Grow.prefs.get("traditions", false))
	var trad_btn := UIKit.compact_button("Moon & traditions: %s" % ("On" if trad_on else "Off"), trad_on, false, 0, 10)
	trad_btn.tooltip_text = "Optional visual layer: calculated Moon phases and labeled traditional notes. It never changes planting windows, readings or alerts."
	trad_btn.pressed.connect(_toggle_traditions)
	brow.add_child(trad_btn)
	right.add_child(brow)
	var bline := UIKit.label("Median baseline: last spring freeze %s · first fall freeze %s" % [GrowDates.format_day_month(str(_baseline.get("spring", ""))), GrowDates.format_day_month(str(_baseline.get("fall", "")))], 10, UIKit.C_INK_SOFT, "regular")
	bline.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(bline)
	var hard := UIKit.label("Hardiness zone %s · perennial winter suitability only" % str(Grow.region.get("hardiness_zone", Grow.project.get("region", {}).get("hardiness_zone", "unknown"))), 9, UIKit.C_INK_FAINT, "regular")
	hard.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(hard)
	top.add_child(right)
	return top

func _vline() -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(0.12, 0.17, 0.14, 0.13)
	d.custom_minimum_size = Vector2(1, 26)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d

func _build_toolbar() -> Control:
	var bar := UIKit.hbox(7)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for mode in ["year", "month", "week"]:
		var b := UIKit.compact_button(mode.capitalize(), _view_mode == mode, false, 66, 11)
		b.tooltip_text = "Show the %s view" % mode
		b.pressed.connect(_set_mode.bind(mode))
		bar.add_child(b)
	bar.add_child(_vline())
	var prev := UIKit.compact_button("< Prev", false, false, 62, 10)
	prev.tooltip_text = "Previous %s" % _view_mode
	prev.pressed.connect(_nav.bind(-1))
	bar.add_child(prev)
	var focus := UIKit.label(_focus_title(), 19, UIKit.C_INK, "display")
	focus.custom_minimum_size.x = 158
	focus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bar.add_child(focus)
	var next := UIKit.compact_button("Next >", false, false, 58, 10)
	next.tooltip_text = "Next %s" % _view_mode
	next.pressed.connect(_nav.bind(1))
	bar.add_child(next)
	var today_btn := UIKit.compact_button("Today", false, false, 58, 10)
	today_btn.pressed.connect(_go_today)
	bar.add_child(today_btn)
	bar.add_child(UIKit.spacer())
	var hint := UIKit.label("Click a window to inspect it · double-click to open it in Studio", 10, UIKit.C_INK_FAINT, "regular")
	bar.add_child(hint)
	bar.add_child(_vline())
	var print_btn := UIKit.button("Print weekly worklist", "primary", "sm", 12)
	print_btn.tooltip_text = "Write a print-ready HTML worklist for the focused week and open it."
	print_btn.pressed.connect(_print_worklist)
	bar.add_child(print_btn)
	return bar

func _build_filter_bar() -> Control:
	var bar := UIKit.hbox(8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(UIKit.label("BED", 8, UIKit.C_INK_FAINT, "bold"))
	var bed_items: Array = ["All beds"]
	var bed_ids: Array = ["all"]
	for b in Grow.project.get("beds", []):
		if b is Dictionary:
			bed_items.append(str(b.get("name", b.get("id", "Bed"))))
			bed_ids.append(str(b.get("id", "")))
	var bed_idx := maxi(0, bed_ids.find(_filter_bed))
	var bed_opt := UIKit.option(bed_items, bed_idx)
	bed_opt.custom_minimum_size.x = 188
	for i in bed_ids.size():
		bed_opt.set_item_metadata(i, bed_ids[i])
	bed_opt.item_selected.connect(func(idx: int) -> void: _set_filter("bed", str(bed_opt.get_item_metadata(idx))))
	bar.add_child(bed_opt)
	bar.add_child(UIKit.label("PLANT", 8, UIKit.C_INK_FAINT, "bold"))
	var plant_items: Array = ["All plants"]
	var plant_ids: Array = ["all"]
	var seen_plants: Dictionary = {}
	var plant_pairs: Array = []
	for inst in Grow.project.get("plant_instances", []):
		if not (inst is Dictionary):
			continue
		var pid := str(inst.get("plant_id", ""))
		if pid != "" and not seen_plants.has(pid):
			seen_plants[pid] = true
			plant_pairs.append([_plant_label(pid), pid])
	plant_pairs.sort_custom(func(a: Array, b: Array) -> bool: return str(a[0]).to_lower() < str(b[0]).to_lower())
	for pair in plant_pairs:
		plant_items.append(str(pair[0]))
		plant_ids.append(str(pair[1]))
	var plant_idx := maxi(0, plant_ids.find(_filter_plant))
	var plant_opt := UIKit.option(plant_items, plant_idx)
	plant_opt.custom_minimum_size.x = 192
	for i in plant_ids.size():
		plant_opt.set_item_metadata(i, plant_ids[i])
	plant_opt.item_selected.connect(func(idx: int) -> void: _set_filter("plant", str(plant_opt.get_item_metadata(idx))))
	bar.add_child(plant_opt)
	bar.add_child(UIKit.label("SHOW", 8, UIKit.C_INK_FAINT, "bold"))
	for pair2 in [["all", "All"], ["edible", "Edibles"], ["flower", "Flowers"]]:
		var cb := UIKit.compact_button(str(pair2[1]), _filter_category == str(pair2[0]), false, 62, 10)
		cb.tooltip_text = "Filter windows by plant use: %s" % str(pair2[1]).to_lower()
		cb.pressed.connect(_set_filter.bind("category", str(pair2[0])))
		bar.add_child(cb)
	bar.add_child(UIKit.label("TASK TYPE", 8, UIKit.C_INK_FAINT, "bold"))
	var kind_items: Array = ["All task types"]
	var kind_ids: Array = ["all"]
	for k in GrowSchema.TASK_KINDS:
		kind_items.append(GrowSchema.task_kind_label(k))
		kind_ids.append(k)
	var kind_idx := maxi(0, kind_ids.find(_filter_kind))
	var kind_opt := UIKit.option(kind_items, kind_idx)
	kind_opt.custom_minimum_size.x = 158
	for i in kind_ids.size():
		kind_opt.set_item_metadata(i, kind_ids[i])
	kind_opt.item_selected.connect(func(idx: int) -> void: _set_filter("kind", str(kind_opt.get_item_metadata(idx))))
	bar.add_child(kind_opt)
	bar.add_child(UIKit.spacer())
	var count_text := "%d windows" % _items.size()
	if not _canvas_observations.is_empty():
		count_text += " · %d observations" % _canvas_observations.size()
	bar.add_child(UIKit.label(count_text, 10, UIKit.C_INK_SOFT, "bold"))
	return bar

func _build_legend() -> Control:
	var row := UIKit.hbox(11)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var kinds := ["start_indoors", "harden_off", "transplant", "direct_sow", "succession_sow", "harvest", "care", "bloom"]
	for k in kinds:
		var item := UIKit.hbox(4)
		var badge := Panel.new()
		badge.custom_minimum_size = Vector2(16, 16)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.add_theme_stylebox_override("panel", UIKit.stylebox(kind_color(k), 4, Color.TRANSPARENT, 0, 0, 0))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(badge)
		item.add_child(UIKit.label("%s %s" % [kind_initial(k), kind_label(k)], 9, UIKit.C_INK_SOFT, "bold"))
		row.add_child(item)
	var obs := UIKit.hbox(4)
	var diamond := Panel.new()
	diamond.custom_minimum_size = Vector2(9, 9)
	diamond.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	diamond.add_theme_stylebox_override("panel", UIKit.stylebox(Color("#2F5D62"), 2, Color.TRANSPARENT, 0, 0, 0))
	diamond.mouse_filter = Control.MOUSE_FILTER_IGNORE
	obs.add_child(diamond)
	obs.add_child(UIKit.label("Recorded observation", 9, UIKit.C_INK_SOFT, "bold"))
	row.add_child(obs)
	row.add_child(UIKit.spacer())
	row.add_child(UIKit.label("Bars and marks show suggested windows. Chosen and actual dates stay separate in the details.", 9, UIKit.C_INK_FAINT, "regular"))
	return row

# ---------------------------------------------------------------------------
# Side panels
# ---------------------------------------------------------------------------

func _build_side() -> void:
	if _side == null:
		return
	UIKit.clear_children(_side)
	_side.add_child(_build_focus_week_panel())
	_side.add_child(_build_selected_panel())
	if bool(Grow.prefs.get("traditions", false)):
		_side.add_child(_build_traditions_panel())
	_side.add_child(_build_basis_panel())

func _side_panel(bg: Color = UIKit.C_CARD, border: Color = UIKit.C_LINE) -> PanelContainer:
	return UIKit.panel(bg, 13, border, 1, 15, 12)

func _small_badge(kind: String, size: int = 22, font_size: int = 10) -> PanelContainer:
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(size, size)
	badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	badge.add_theme_stylebox_override("panel", UIKit.stylebox(kind_color(kind), 5, Color.TRANSPARENT, 0, 0, 0))
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UIKit.label(kind_initial(kind), font_size, kind_text_color(kind), "bold")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(l)
	return badge

func _window_short(it: Dictionary) -> String:
	var kind := str(it.get("_kind", item_kind(it)))
	var s := str(it.get("_start", item_start(it)))
	var e := str(it.get("_end", item_end(it)))
	if s == "":
		return "No date"
	if kind == "bloom":
		return "Expected bloom · " + GrowDates.format_range(s, e, false)
	if kind in ["bloom_gap", "watch"]:
		return GrowDates.format_range(s, e, false)
	var chosen_s := str(it.get("chosen_start", ""))
	var chosen_e := str(it.get("chosen_end", chosen_s))
	var out := GrowDates.format_range(s, e, false)
	if chosen_s != "" and GrowDates.is_valid_date(chosen_s):
		out += " · chosen " + GrowDates.format_range(chosen_s, chosen_e if GrowDates.is_valid_date(chosen_e) else chosen_s, false)
	if str(it.get("actual_date", "")) != "":
		out += " · recorded " + GrowDates.format_day_month(str(it.get("actual_date", "")))
	return out

func _build_focus_week_panel() -> Control:
	var panel := _side_panel()
	var box := UIKit.vbox(6)
	panel.add_child(box)
	var head := UIKit.hbox(6)
	head.add_child(UIKit.section_label("FOCUSED WEEK · WEEKLY WORKLIST", UIKit.C_LILAC_DARK))
	head.add_child(UIKit.spacer())
	var prev := UIKit.compact_button("<", false, false, 28, 11)
	prev.tooltip_text = "Previous week"
	prev.pressed.connect(_shift_focus_week.bind(-7))
	head.add_child(prev)
	var today_b := UIKit.compact_button("This week", false, false, 0, 9)
	today_b.pressed.connect(_focus_this_week)
	head.add_child(today_b)
	var next := UIKit.compact_button(">", false, false, 28, 11)
	next.tooltip_text = "Next week"
	next.pressed.connect(_shift_focus_week.bind(7))
	head.add_child(next)
	box.add_child(head)
	box.add_child(UIKit.label(GrowDates.format_week_range(_focused_week_start), 23, UIKit.C_INK, "display"))
	box.add_child(UIKit.wrapped_label(_weather_line(), 10, UIKit.C_INK_SOFT, "regular"))
	var items: Array = _worklist.get("items", []) if _worklist.get("items") is Array else []
	if items.is_empty():
		box.add_child(UIKit.wrapped_label("No tasks, bloom windows or watch items in this week for the current filters. Move to another week, or clear a filter above.", 11, UIKit.C_INK_SOFT, "regular"))
	for i in mini(items.size(), 9):
		if not (items[i] is Dictionary):
			continue
		box.add_child(_build_worklist_row(items[i]))
	if items.size() > 9:
		box.add_child(UIKit.label("+%d more items this week — browse the calendar or print the full worklist." % (items.size() - 9), 10, UIKit.C_INK_FAINT, "bold"))
	return panel

func _build_worklist_row(it: Dictionary) -> Control:
	var row := UIKit.hbox(8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var kind := str(it.get("_kind", item_kind(it)))
	row.add_child(_small_badge(kind))
	var v := UIKit.vbox(1)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := UIKit.wrapped_label(str(it.get("_title", item_title(it))), 12, UIKit.C_INK, "bold")
	v.add_child(title)
	var meta := UIKit.hbox(5)
	meta.add_child(UIKit.label(_window_short(it), 9, UIKit.C_INK_SOFT, "regular"))
	if str(it.get("status", "")) in ["done", "skipped", "snoozed"]:
		meta.add_child(UIKit.chip(str(it["status"]).to_upper(), "done" if str(it["status"]) == "done" else "sample", 8))
	v.add_child(meta)
	row.add_child(v)
	var details := UIKit.compact_button("Details", false, false, 0, 9)
	details.pressed.connect(_select_item.bind(str(it.get("_id", item_id(it)))))
	row.add_child(details)
	return row

func _build_selected_panel() -> Control:
	var panel := _side_panel()
	var box := UIKit.vbox(7)
	panel.add_child(box)
	box.add_child(UIKit.section_label("WINDOW DETAILS", UIKit.C_FOREST_2))
	if _selected_item_id == "" or not _items_by_id.has(_selected_item_id):
		box.add_child(UIKit.label("Click a window to inspect it", 22, UIKit.C_INK, "display"))
		box.add_child(UIKit.wrapped_label("Select any bar or marker on the calendar. Suggested windows, your chosen dates and recorded actual dates are always shown as separate values. Double-click a window, or use the Open button, to jump to the bed and date in Studio.", 11, UIKit.C_INK_SOFT, "regular"))
		var upcoming: Array = []
		for it in _items:
			if str(it.get("_start", "")) >= _anchor_date:
				upcoming.append(it)
		if upcoming.is_empty():
			upcoming = _items
		if not upcoming.is_empty():
			box.add_child(UIKit.divider(Color(0.12, 0.17, 0.14, 0.1)))
			box.add_child(UIKit.section_label("NEXT WINDOWS IN THIS VIEW", UIKit.C_INK_FAINT))
			for i in mini(upcoming.size(), 5):
				var it2: Dictionary = upcoming[i]
				var brow := UIKit.hbox(6)
				brow.add_child(_small_badge(str(it2.get("_kind", "care")), 18, 9))
				var b := UIKit.compact_button(str(it2.get("_title", "Window")) + "  ·  " + GrowDates.format_range(str(it2.get("_start", "")), str(it2.get("_end", it2.get("_start", ""))), false), false, false, 0, 9)
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b.alignment = HORIZONTAL_ALIGNMENT_LEFT
				b.clip_text = true
				b.pressed.connect(_select_item.bind(str(it2.get("_id", ""))))
				brow.add_child(b)
				box.add_child(brow)
		return panel

	var it: Dictionary = _items_by_id[_selected_item_id]
	var kind := str(it.get("_kind", item_kind(it)))
	var status := str(it.get("status", "open"))
	var ev_kind := str(it.get("evidence_kind", "growing_guide"))
	var ev_label := str(it.get("evidence_label", GrowSchema.evidence_label(ev_kind)))
	var top := UIKit.hbox(6)
	top.add_child(_small_badge(kind, 24, 11))
	top.add_child(UIKit.chip(kind_label(kind), ev_kind, 9))
	top.add_child(UIKit.chip(ev_label, ev_kind, 9))
	if status in ["done", "skipped", "snoozed"]:
		top.add_child(UIKit.chip(status.to_upper(), "live" if status == "done" else "sample", 9))
	top.add_child(UIKit.spacer())
	box.add_child(top)
	box.add_child(UIKit.wrapped_label(str(it.get("_title", item_title(it))), 22, UIKit.C_INK, "display"))
	var where_s := str(it.get("_where", item_where(it)))
	if where_s != "":
		box.add_child(UIKit.label("Where: " + where_s, 11, UIKit.C_INK_SOFT, "bold"))

	# Suggested, chosen and actual dates as separate rows.
	var dates_box := UIKit.vbox(3)
	dates_box.add_theme_stylebox_override("panel", UIKit.stylebox(Color(0.96, 0.94, 0.89), 8, Color.TRANSPARENT, 0, 0, 0))
	var start_s := str(it.get("_start", item_start(it)))
	var end_s := str(it.get("_end", item_end(it)))
	var sug_s := str(it.get("suggested_start", it.get("start_date", start_s)))
	var sug_e := str(it.get("suggested_end", it.get("end_date", end_s)))
	var cho_s := str(it.get("chosen_start", ""))
	var cho_e := str(it.get("chosen_end", cho_s))
	var act_s := str(it.get("actual_date", ""))
	if kind == "bloom":
		dates_box.add_child(_date_row("Expected bloom window", GrowDates.format_range(start_s, end_s), UIKit.C_LILAC_DARK))
		dates_box.add_child(_date_row("Status", "Model / growing-guide estimate — not an observed bloom and not a forecast", UIKit.C_INK_SOFT))
		var blooms: Array = []
		for obs in Grow.project.get("observations", []):
			if obs is Dictionary and str(obs.get("kind", "")) == "first_bloom" and str(obs.get("plant_instance_id", "")) == str(it.get("plant_instance_id", "")):
				var od := str(obs.get("observed_at", "")).substr(0, 10)
				if GrowDates.is_valid_date(od):
					blooms.append(od)
		blooms.sort()
		if blooms.is_empty():
			dates_box.add_child(_date_row("Observed first bloom", "Not recorded for this planting", UIKit.C_INK_FAINT))
		else:
			dates_box.add_child(_date_row("Observed first bloom (separate)", ", ".join(blooms), UIKit.C_TEAL))
	elif kind in ["watch", "bloom_gap"]:
		dates_box.add_child(_date_row("Watch period", GrowDates.format_range(start_s, end_s), UIKit.C_INK))
		dates_box.add_child(_date_row("Suggested / chosen", "Not a planting task. Watch cards never rewrite your dates.", UIKit.C_INK_FAINT))
	else:
		dates_box.add_child(_date_row("Suggested window", GrowDates.format_range(sug_s, sug_e), UIKit.C_INK))
		if cho_s != "" and GrowDates.is_valid_date(cho_s):
			dates_box.add_child(_date_row("Your chosen dates", GrowDates.format_range(cho_s, cho_e if GrowDates.is_valid_date(cho_e) else cho_s), UIKit.C_CEDAR if cho_s != sug_s or cho_e != sug_e else UIKit.C_INK))
		else:
			dates_box.add_child(_date_row("Your chosen dates", "Not edited — using the suggested window", UIKit.C_INK_FAINT))
		dates_box.add_child(_date_row("Actual / recorded", GrowDates.format_day_month(act_s) if GrowDates.is_valid_date(act_s) else "Not recorded", UIKit.C_TEAL if GrowDates.is_valid_date(act_s) else UIKit.C_INK_FAINT))
	var date_pad := UIKit.panel(Color(0.965, 0.945, 0.905), 8, Color.TRANSPARENT, 0, 10, 8)
	date_pad.add_child(dates_box)
	box.add_child(date_pad)

	var why := str(it.get("why", ""))
	var basis := str(it.get("timing_basis", ""))
	if why != "":
		box.add_child(UIKit.wrapped_label("Why: " + why, 11, UIKit.C_INK_SOFT, "regular"))
	if basis != "":
		box.add_child(UIKit.wrapped_label("Basis: " + basis, 11, UIKit.C_INK_SOFT, "regular"))
	var confidence := str(it.get("confidence", ""))
	if confidence != "" and confidence not in ["high", "medium"]:
		box.add_child(UIKit.wrapped_label("Confidence: %s." % confidence, 10, UIKit.C_ERROR, "bold"))
	var limitations := str(it.get("limitations", ""))
	if limitations != "" or confidence in ["low", "unknown"]:
		var gap_box := UIKit.vbox(2)
		gap_box.add_theme_stylebox_override("panel", UIKit.stylebox(UIKit.C_AMBER_SOFT, 8, Color(0.72, 0.5, 0.22, 0.35), 1, 10, 7))
		gap_box.add_child(UIKit.label("GUIDANCE GAP", 8, Color("#7A4E1B"), "bold"))
		gap_box.add_child(UIKit.wrapped_label(limitations if limitations != "" else "This rule has limited local support or lower confidence. Treat the window as a guide, not a precise date.", 10, Color("#6B4226"), "regular"))
		box.add_child(gap_box)

	var provs: Array = it.get("provenance", []) if it.get("provenance") is Array else []
	var prov_shown := 0
	for p in provs:
		if not (p is Dictionary) or prov_shown >= 2:
			continue
		var ptext := str(p.get("authority", p.get("title", "")))
		if str(p.get("title", "")) != "" and str(p.get("title", "")) != ptext:
			ptext += " — " + str(p.get("title", ""))
		if str(p.get("url", "")) != "":
			ptext += " · " + str(p.get("url", ""))
		if ptext != "":
			box.add_child(UIKit.wrapped_label(ptext, 9, UIKit.C_INK_FAINT, "regular"))
			prov_shown += 1

	var actions := UIKit.hbox(6)
	var open_btn := UIKit.button("Open in Studio  →", "primary", "sm", 11)
	open_btn.pressed.connect(_jump_item.bind(it))
	actions.add_child(open_btn)
	var tid := str(it.get("_task_id", item_task_id(it)))
	if tid != "" and kind not in ["bloom", "watch", "bloom_gap"]:
		var edit_btn := UIKit.button("Edit chosen dates", "light", "sm", 11)
		edit_btn.pressed.connect(_open_edit.bind(it))
		actions.add_child(edit_btn)
	actions.add_child(UIKit.spacer())
	var close_btn := UIKit.compact_button("Clear", false, false, 0, 9)
	close_btn.pressed.connect(_clear_selection)
	actions.add_child(close_btn)
	box.add_child(actions)
	return panel

func _date_row(label_text: String, value_text: String, value_color: Color) -> Control:
	var row := UIKit.hbox(8)
	var l := UIKit.label(label_text, 9, UIKit.C_INK_FAINT, "bold")
	l.custom_minimum_size.x = 140
	l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(l)
	row.add_child(UIKit.wrapped_label(value_text, 11, value_color, "bold"))
	return row

func _build_traditions_panel() -> Control:
	var panel := _side_panel(Color("#F4EEF7"), Color("#CDB9DA"))
	var box := UIKit.vbox(5)
	panel.add_child(box)
	var head := UIKit.hbox(6)
	head.add_child(UIKit.section_label("TRADITIONS — OPTIONAL LAYER", UIKit.C_LILAC_DARK))
	head.add_child(UIKit.spacer())
	head.add_child(UIKit.chip("CALCULATED APPROXIMATION", "model", 8))
	box.add_child(head)
	var info: Dictionary = GrowAlmanac.moon_phase(_anchor_date) if GrowAlmanac != null else {}
	var phase_text := str(info.get("phase", "Moon phase unavailable"))
	var illum := float(info.get("illumination", 0.0))
	var age_days := float(info.get("age_days", 0.0))
	box.add_child(UIKit.label("%s  ·  %s" % [phase_text, GrowDates.format_long(_anchor_date)], 20, UIKit.C_INK, "display"))
	box.add_child(UIKit.wrapped_label("Moon phase (calculated approximation): %d%% illuminated, about %.1f days into the lunar cycle. %s" % [int(round(illum * 100.0)), age_days, str(info.get("note", ""))], 10, UIKit.C_INK_SOFT, "regular"))
	var tn: Dictionary = GrowAlmanac.tradition_note(_anchor_date) if GrowAlmanac != null else {}
	box.add_child(UIKit.divider(Color(0.42, 0.29, 0.52, 0.18)))
	box.add_child(UIKit.label(str(tn.get("label", "Garden tradition")), 11, UIKit.C_LILAC_DARK, "bold"))
	box.add_child(UIKit.wrapped_label(str(tn.get("text", "Traditional notes are an optional visual layer.")), 11, UIKit.C_INK_SOFT, "regular"))
	box.add_child(UIKit.wrapped_label("This layer never changes planting windows, soil readings, weather alerts or eligibility. " + str(tn.get("disclaimer", "Traditional notes are not growing rules.")), 9, UIKit.C_LILAC_DARK, "bold"))
	return panel

func _build_basis_panel() -> Control:
	var panel := _side_panel(Color("#F7F2E8"), UIKit.C_LINE)
	var box := UIKit.vbox(5)
	panel.add_child(box)
	box.add_child(UIKit.section_label("BASES & LIMITS", UIKit.C_INK_SOFT))
	var src := str(_baseline.get("source", "historical_estimate"))
	var spring := str(_baseline.get("spring", ""))
	var fall := str(_baseline.get("fall", ""))
	var prov: Dictionary = _baseline.get("provenance", {}) if _baseline.get("provenance") is Dictionary else {}
	box.add_child(UIKit.wrapped_label("Freeze baseline: %s. Last spring freeze %s; first fall freeze %s. %s" % [
		"your manual baseline" if src == "manual_baseline" else "historical estimate from station medians",
		GrowDates.format_day_month(spring) if GrowDates.is_valid_date(spring) else "unknown",
		GrowDates.format_day_month(fall) if GrowDates.is_valid_date(fall) else "unknown",
		str(prov.get("authority", "NOAA NCEI U.S. Climate Normals 1991–2020")),
	], 10, UIKit.C_INK_SOFT, "regular"))
	box.add_child(UIKit.wrapped_label("Historical freeze statistics are not a forecast. Hardiness zone %s describes perennial winter survival only and is never used to infer annual planting dates." % str(Grow.region.get("hardiness_zone", "unknown")), 10, UIKit.C_INK_SOFT, "regular"))
	box.add_child(UIKit.wrapped_label("Gaps in guidance: if a rule has low confidence, no local support, or sources disagree, the window shows a Guidance gap note instead of claiming precision. Bloom windows are estimates, not forecasts. Weather alerts live in Today and never rewrite these windows.", 10, UIKit.C_INK_SOFT, "regular"))
	box.add_child(UIKit.label("Filters: bed, plant, edibles, flowers and task type. Printouts include region, units and generated date.", 9, UIKit.C_INK_FAINT, "regular"))
	return panel

# ---------------------------------------------------------------------------
# Interaction helpers
# ---------------------------------------------------------------------------

func _set_mode(mode: String) -> void:
	if mode not in ["year", "month", "week"] or mode == _view_mode:
		return
	_view_mode = mode
	refresh()

func _set_filter(key: String, value: String) -> void:
	match key:
		"bed":
			_filter_bed = value
		"plant":
			_filter_plant = value
		"category":
			_filter_category = value
		"kind":
			_filter_kind = value
	_selected_item_id = ""
	refresh()

func _go_to_date(date: String, source: String = "almanac") -> void:
	if not GrowDates.is_valid_date(date):
		return
	_anchor_date = date
	_year = int(GrowDates.parse_date(date)["year"])
	_focused_week_start = GrowDates.start_of_week(date)
	_setting_cursor = true
	Grow.set_cursor(date, source)
	_setting_cursor = false
	_last_cursor_sig = _cursor_sig()
	refresh()

func _go_today() -> void:
	_go_to_date(Grow.today, "almanac")

func _nav(delta: int) -> void:
	match _view_mode:
		"year":
			var p := GrowDates.parse_date(_anchor_date)
			var ny := clampi(_year + delta, 1900, 2200)
			var nd := mini(int(p["day"]), GrowDates.days_in_month(ny, int(p["month"])))
			_go_to_date(GrowDates.make_date(ny, int(p["month"]), nd), "almanac")
		"month":
			var p2 := GrowDates.parse_date(_anchor_date)
			var m0 := int(p2["year"]) * 12 + (int(p2["month"]) - 1) + delta
			var ny2 := int(floor(float(m0) / 12.0))
			var nm := posmod(m0, 12) + 1
			var nd2 := mini(int(p2["day"]), GrowDates.days_in_month(ny2, nm))
			_go_to_date(GrowDates.make_date(ny2, nm, nd2), "almanac")
		_:
			_go_to_date(GrowDates.add_days(_anchor_date, 7 * delta), "almanac")

func _shift_focus_week(days: int) -> void:
	_go_to_date(GrowDates.add_days(_anchor_date, days), "almanac")

func _focus_this_week() -> void:
	_go_to_date(Grow.today, "almanac")

func _toggle_traditions() -> void:
	Grow.set_pref("traditions", not bool(Grow.prefs.get("traditions", false)))
	refresh()

func _on_canvas_item_clicked(it: Dictionary) -> void:
	var id := str(it.get("_id", item_id(it)))
	_selected_item_id = id
	# Share a physical selection (plant instance, else bed) with the plan and 3D walk.
	var target_id := str(it.get("plant_instance_id", ""))
	if target_id == "":
		target_id = str(it.get("bed_id", ""))
	if target_id != "" and GrowDates.is_valid_date(str(it.get("_start", ""))):
		# Selecting a window does not move the date cursor; it only shares the object selection.
		Grow.set_selection(target_id)
	_update_side_and_canvas()

func _clear_selection() -> void:
	_selected_item_id = ""
	_update_side_and_canvas()

func _select_item(id: String) -> void:
	if not _items_by_id.has(id):
		return
	_selected_item_id = id
	var it: Dictionary = _items_by_id[id]
	var target_id := str(it.get("plant_instance_id", ""))
	if target_id == "":
		target_id = str(it.get("bed_id", ""))
	if target_id != "":
		Grow.set_selection(target_id)
	_update_side_and_canvas()

func _update_side_and_canvas() -> void:
	_build_side()
	if _canvas != null:
		_canvas.selected_id = _selected_item_id
		_canvas.queue_redraw()

func _on_canvas_date(date: String) -> void:
	if GrowDates.is_valid_date(date):
		_go_to_date(date, "almanac")

func _jump_item(it: Dictionary) -> void:
	var target: Dictionary = it.get("target", {}) if it.get("target") is Dictionary else {}
	var oid := str(target.get("object_id", ""))
	if oid == "":
		oid = str(it.get("plant_instance_id", ""))
	if oid == "":
		oid = str(it.get("bed_id", ""))
	if oid == "":
		Grow.show_toast("warning", "This window has no linked bed or plant to open in Studio.")
		return
	var date := str(target.get("date", ""))
	if not GrowDates.is_valid_date(date):
		date = item_start(it)
	if not GrowDates.is_valid_date(date):
		date = _anchor_date
	Grow.open_object(oid, date, "studio")

func _print_worklist() -> void:
	var wl := _worklist
	if wl.is_empty():
		return
	wl["week_start"] = _focused_week_start
	wl["week_end"] = GrowDates.add_days(_focused_week_start, 6)
	var res := write_worklist_html(wl)
	if not bool(res.get("ok", false)):
		Grow.show_toast("error", str(res.get("message", "Could not write the weekly worklist.")))
		return
	Grow.show_toast("success", "Weekly worklist saved: %s" % str(res.get("path", "")))
	if DisplayServer.get_name() != "headless":
		OS.shell_open(str(res.get("abs_path", "")))

# ---------------------------------------------------------------------------
# Edit chosen dates overlay
# ---------------------------------------------------------------------------

func _open_edit(it: Dictionary) -> void:
	var tid := str(it.get("_task_id", item_task_id(it)))
	if tid == "":
		Grow.show_toast("warning", "Only task windows have editable chosen dates.")
		return
	_edit_task_id = tid
	if _edit_overlay != null:
		_edit_overlay.queue_free()
		_edit_overlay = null
	_edit_overlay = Control.new()
	_edit_overlay.z_index = 70
	_edit_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_edit_overlay.visible = false
	add_child(_edit_overlay)
	UIKit.full_rect(_edit_overlay)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.05, 0.04, 0.66)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	UIKit.full_rect(dim)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_close_edit()
	)
	_edit_overlay.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UIKit.full_rect(center)
	_edit_overlay.add_child(center)
	var card := UIKit.panel(UIKit.C_PAPER, 18, Color(0.85, 0.65, 0.38, 0.55), 1, 26, 22)
	card.custom_minimum_size = Vector2(590, 0)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)
	var box := UIKit.vbox(9)
	card.add_child(box)
	box.add_child(UIKit.section_label("EDIT CHOSEN DATES", UIKit.C_LILAC_DARK))
	box.add_child(UIKit.label(str(it.get("_title", item_title(it))), 22, UIKit.C_INK, "display"))
	var sug_start := str(it.get("suggested_start", it.get("start_date", item_start(it))))
	var sug_end := str(it.get("suggested_end", it.get("end_date", sug_start)))
	var chosen_start := str(it.get("chosen_start", sug_start))
	var chosen_end := str(it.get("chosen_end", sug_end))
	if not GrowDates.is_valid_date(chosen_start):
		chosen_start = sug_start
	if not GrowDates.is_valid_date(chosen_end):
		chosen_end = sug_end
	box.add_child(UIKit.wrapped_label("Suggested window: %s. Your chosen dates apply only to this task. The suggested window stays unchanged, weather refreshes never rewrite your choice, and other tasks keep their own dates." % GrowDates.format_range(sug_start, sug_end), 11, UIKit.C_INK_SOFT, "regular", 530.0))
	var dates := UIKit.hbox(10)
	var sb := UIKit.vbox(3)
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb.add_child(UIKit.label("Chosen start (YYYY-MM-DD)", 10, UIKit.C_INK_SOFT, "bold"))
	_edit_start = UIKit.field("2027-05-26", chosen_start)
	sb.add_child(_edit_start)
	dates.add_child(sb)
	var eb := UIKit.vbox(3)
	eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	eb.add_child(UIKit.label("Chosen end (YYYY-MM-DD)", 10, UIKit.C_INK_SOFT, "bold"))
	_edit_end = UIKit.field("2027-05-26", chosen_end)
	eb.add_child(_edit_end)
	dates.add_child(eb)
	box.add_child(dates)
	box.add_child(UIKit.label("Note for this task (optional)", 10, UIKit.C_INK_SOFT, "bold"))
	_edit_note = UIKit.field("Why are you moving it?", str(it.get("note", "")), true, 62)
	box.add_child(_edit_note)
	_edit_error = UIKit.wrapped_label("", 11, UIKit.C_ERROR, "bold", 530.0)
	_edit_error.visible = false
	box.add_child(_edit_error)
	var row := UIKit.hbox(8)
	var clear_btn := UIKit.compact_button("Reset to suggested", false, false, 0, 10)
	clear_btn.pressed.connect(_on_edit_clear)
	row.add_child(clear_btn)
	row.add_child(UIKit.spacer())
	var cancel := UIKit.button("Cancel", "light", "sm", 12)
	cancel.pressed.connect(_close_edit)
	row.add_child(cancel)
	var save := UIKit.button("Save chosen dates", "primary", "sm", 12)
	save.pressed.connect(_on_edit_save)
	row.add_child(save)
	box.add_child(row)
	_edit_overlay.visible = true
	_edit_start.call_deferred("grab_focus")

func _close_edit() -> void:
	if _edit_overlay != null:
		_edit_overlay.visible = false
	_edit_task_id = ""

func _on_edit_clear() -> void:
	if _edit_task_id == "":
		return
	var res: Dictionary = Grow.clear_task_edit(_edit_task_id)
	if bool(res.get("ok", false)):
		Grow.show_toast("info", "Reset this task to its suggested window.")
		_close_edit()
		refresh()
	else:
		_show_edit_error(str(res.get("message", "Could not reset the task.")))

func _on_edit_save() -> void:
	if _edit_task_id == "":
		return
	var start := _edit_start.text.strip_edges()
	var end := _edit_end.text.strip_edges()
	if not GrowDates.is_valid_date(start) or not GrowDates.is_valid_date(end):
		_show_edit_error("Use dates in YYYY-MM-DD form, for example %s." % _anchor_date)
		return
	if GrowDates.date_to_ordinal(start) > GrowDates.date_to_ordinal(end):
		_show_edit_error("The start date must be on or before the end date.")
		return
	var note := ""
	if _edit_note is TextEdit:
		note = (_edit_note as TextEdit).text.strip_edges()
	var res: Dictionary = Grow.edit_task_dates(_edit_task_id, start, end, note)
	if bool(res.get("ok", false)):
		Grow.show_toast("success", "Chosen dates saved: %s." % GrowDates.format_range(start, end))
		_close_edit()
		refresh()
	else:
		_show_edit_error(str(res.get("message", "The dates could not be saved.")))

func _show_edit_error(msg: String) -> void:
	if _edit_error != null:
		_edit_error.text = msg
		_edit_error.visible = true

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if (event as InputEventKey).keycode == KEY_ESCAPE and _edit_overlay != null and _edit_overlay.visible:
		_close_edit()
		get_viewport().set_input_as_handled()

# ===========================================================================
# Calendar canvas (custom drawn, hit-tested)
# ===========================================================================

class AlmanacCanvas extends Control:
	signal item_clicked(item: Dictionary)
	signal item_activated(item: Dictionary)
	signal date_selected(date: String)

	var mode := "month"
	var year := 2027
	var anchor := ""
	var items: Array = []
	var observations: Array = []
	var show_moon := false
	var selected_id := ""
	var today := ""

	var _hit_items: Array = []
	var _hit_days: Array = []
	var _hit_year_rows: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		resized.connect(queue_redraw)

	func configure(new_mode: String, new_year: int, new_anchor: String, new_items: Array, new_obs: Array, moon_on: bool, sel_id: String, today_iso: String) -> void:
		mode = new_mode
		year = new_year
		anchor = new_anchor
		items = new_items
		observations = new_obs
		show_moon = moon_on
		selected_id = sel_id
		today = today_iso
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if not (event is InputEventMouseButton):
			return
		var mb: InputEventMouseButton = event
		if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
			return
		var pos := mb.position
		for i in range(_hit_items.size() - 1, -1, -1):
			var h: Dictionary = _hit_items[i]
			if (h["rect"] as Rect2).has_point(pos):
				if mb.double_click:
					item_activated.emit(h["item"])
				else:
					item_clicked.emit(h["item"])
				accept_event()
				return
		for hd in _hit_days:
			if (hd["rect"] as Rect2).has_point(pos):
				date_selected.emit(str(hd["date"]))
				accept_event()
				return
		if mode == "year" and not _hit_year_rows.is_empty():
			for yr in _hit_year_rows:
				if (yr["rect"] as Rect2).has_point(pos):
					var m := int(yr["month"])
					var left := 82.0
					var right := 14.0
					var days_year := 366 if GrowDates.is_leap_year(year) else 365
					var frac := clampf((pos.x - left) / maxf(1.0, size.x - left - right), 0.0, 0.9999)
					var doy: int = int(frac * float(days_year)) + 1
					var first_doy := GrowDates.day_of_year(GrowDates.make_date(year, m, 1))
					var last_doy := first_doy + GrowDates.days_in_month(year, m) - 1
					var clamped := clampi(doy, first_doy, last_doy)
					date_selected.emit(GrowDates.from_day_of_year(year, clamped))
					accept_event()
					return

	# --- drawing helpers ---------------------------------------------------

	func _draw() -> void:
		_hit_items.clear()
		_hit_days.clear()
		_hit_year_rows.clear()
		if size.x < 80.0 or size.y < 80.0:
			return
		draw_rect(Rect2(Vector2.ZERO, size), GrowUIKit.C_CARD)
		match mode:
			"year":
				_draw_year()
			"week":
				_draw_week()
			_:
				_draw_month()

	func _txt(font_name: String, pos: Vector2, text: String, px: int, color: Color, max_w: float = -1.0, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> void:
		draw_string(GrowUIKit.font(font_name), pos, text, align, max_w, px, color)

	func _rrect(rect: Rect2, bg: Color, radius: int = 6, border_col: Color = Color.TRANSPARENT, bw: int = 0) -> void:
		if rect.size.x <= 0.0 or rect.size.y <= 0.0:
			return
		if rect.size.x < 2.0 or rect.size.y < 2.0:
			draw_rect(rect, bg)
			return
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		var rr := mini(radius, int(minf(rect.size.x, rect.size.y) * 0.5))
		sb.corner_radius_top_left = rr
		sb.corner_radius_top_right = rr
		sb.corner_radius_bottom_left = rr
		sb.corner_radius_bottom_right = rr
		sb.border_color = border_col
		sb.border_width_left = bw
		sb.border_width_top = bw
		sb.border_width_right = bw
		sb.border_width_bottom = bw
		sb.anti_aliasing = true
		draw_style_box(sb, rect)

	func _truncate(text: String, font_name: String, px: int, max_width: float) -> String:
		if max_width <= 4.0:
			return ""
		var f := GrowUIKit.font(font_name)
		if f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_width:
			return text
		var s := text
		while s.length() > 2 and f.get_string_size(s + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > max_width:
			s = s.substr(0, s.length() - 1)
		return s.rstrip(" ,·-") + "…"

	func _draw_moon(center: Vector2, r: float, date: String) -> void:
		## Small calculated Moon glyph: dark disc plus the lit fraction, drawn as a polygon.
		var info: Dictionary = GrowAlmanac.moon_phase(date) if GrowAlmanac != null else {}
		var age := float(info.get("age_days", 0.0))
		var f := fposmod(age / 29.530588, 1.0)
		draw_circle(center, r, Color("#263A4A"))
		var pts := PackedVector2Array()
		var steps := 10
		if f <= 0.5:
			var k := cos(TAU * f)
			for i in range(steps + 1):
				var y := -r + 2.0 * r * float(i) / float(steps)
				var hw := sqrt(maxf(0.0, r * r - y * y))
				pts.append(center + Vector2(k * hw, y))
			for i in range(steps, -1, -1):
				var y2 := -r + 2.0 * r * float(i) / float(steps)
				var hw2 := sqrt(maxf(0.0, r * r - y2 * y2))
				pts.append(center + Vector2(hw2, y2))
		else:
			var k2 := cos(TAU * f)
			for i in range(steps + 1):
				var y3 := -r + 2.0 * r * float(i) / float(steps)
				var hw3 := sqrt(maxf(0.0, r * r - y3 * y3))
				pts.append(center + Vector2(-hw3, y3))
			for i in range(steps, -1, -1):
				var y4 := -r + 2.0 * r * float(i) / float(steps)
				var hw4 := sqrt(maxf(0.0, r * r - y4 * y4))
				pts.append(center + Vector2(-k2 * hw4, y4))
		if pts.size() >= 3:
			draw_colored_polygon(pts, Color("#F4E7B8"))
		draw_arc(center, r, 0.0, TAU, 20, Color(0.15, 0.22, 0.29, 0.55), 1.0, true)

	func _draw_diamond(center: Vector2, r: float, color: Color) -> void:
		var pts := PackedVector2Array([center + Vector2(0, -r), center + Vector2(r, 0), center + Vector2(0, r), center + Vector2(-r, 0)])
		draw_colored_polygon(pts, color)

	func _obs_count(date: String) -> int:
		var n := 0
		for o in observations:
			if o is Dictionary and str(o.get("date", "")) == date:
				n += 1
		return n

	func _active_on(date: String) -> Array:
		var out: Array = []
		for it in items:
			if not (it is Dictionary):
				continue
			var s := GrowAlmanacView.item_start(it)
			var e := GrowAlmanacView.item_end(it)
			if s == "":
				continue
			if s <= date and e >= date:
				out.append(it)
		return out

	func _pill(rect: Rect2, kind: String, title: String, selected: bool, px: int = 9, compact: bool = true) -> void:
		var bg := GrowAlmanacView.kind_color(kind)
		var fg := GrowAlmanacView.kind_text_color(kind)
		_rrect(rect, bg, 4, GrowUIKit.C_PANEL if selected else Color(1, 1, 1, 0.0), 2 if selected else 0)
		var label_text := GrowAlmanacView.kind_initial(kind) + " " + title
		var text := _truncate(label_text, "bold", px, rect.size.x - 8.0)
		_txt("bold", Vector2(rect.position.x + 4.0, rect.position.y + rect.size.y * 0.5 + float(px) * 0.36), text, px, fg, rect.size.x - 8.0)

	# --- Year view ---------------------------------------------------------

	func _draw_year() -> void:
		var left := 82.0
		var right := 14.0
		var top := 27.0
		var bottom := 10.0
		var plot_w := size.x - left - right
		var plot_h := size.y - top - bottom
		var row_h := plot_h / 12.0
		var days_year := 366 if GrowDates.is_leap_year(year) else 365
		var denom := float(days_year - 1)

		# Top axis: month names at their first day.
		for m in range(1, 13):
			var first := GrowDates.make_date(year, m, 1)
			var x := left + float(GrowDates.day_of_year(first) - 1) / denom * plot_w
			_txt("bold", Vector2(x + 1.0, 16.0), GrowDates.month_name(m, true), 9, GrowUIKit.C_INK_FAINT)

		for m in range(1, 13):
			var row_top := top + float(m - 1) * row_h
			var row := Rect2(left, row_top, plot_w, row_h)
			_hit_year_rows.append({"rect": row, "month": m})
			if m % 2 == 0:
				draw_rect(row, Color(0.97, 0.945, 0.90, 0.7))
			draw_line(Vector2(left, row_top), Vector2(left + plot_w, row_top), Color(0.85, 0.80, 0.71, 0.55), 1.0)
			# Month label, right aligned in the left gutter.
			_txt("bold", Vector2(0.0, row_top + row_h * 0.5 + 4.0), GrowDates.month_name(m), 11, GrowUIKit.C_INK, left - 10.0, HORIZONTAL_ALIGNMENT_RIGHT)
			if show_moon:
				_draw_moon(Vector2(12.0, row_top + row_h * 0.5), 5.5, GrowDates.make_date(year, m, 15))
			# Month boundary guides.
			var m_first := GrowDates.make_date(year, m, 1)
			var x_first := left + float(GrowDates.day_of_year(m_first) - 1) / denom * plot_w
			draw_line(Vector2(x_first, row_top + 2.0), Vector2(x_first, row_top + row_h - 2.0), Color(0.85, 0.80, 0.71, 0.45), 1.0)

			var md := GrowDates.days_in_month(year, m)
			var month_first := GrowDates.make_date(year, m, 1)
			var month_last := GrowDates.make_date(year, m, md)
			var lane_end: Array = [-1.0, -1.0]
			var lane_h: float = clampf((row_h - 12.0) / 2.0, 8.0, 11.0)
			for it in items:
				if not (it is Dictionary):
					continue
				var s := GrowAlmanacView.item_start(it)
				var e := GrowAlmanacView.item_end(it)
				if s == "":
					continue
				var cs := s if s > month_first else month_first
				var ce := e if e < month_last else month_last
				if cs > ce:
					continue
				var sd := float(GrowDates.day_of_year(cs))
				var ed := float(GrowDates.day_of_year(ce))
				var lane := -1
				for li in 2:
					if float(lane_end[li]) + 0.5 < sd:
						lane = li
						break
				if lane < 0:
					continue
				lane_end[lane] = ed
				var x1 := left + (sd - 1.0) / denom * plot_w
				var x2 := left + ed / denom * plot_w
				var bar := Rect2(x1, row_top + (row_h - (lane_h * 2.0 + 2.0)) * 0.5 + float(lane) * (lane_h + 2.0), maxf(4.0, x2 - x1), lane_h)
				var kind := str(it.get("_kind", GrowAlmanacView.item_kind(it)))
				var selected := GrowAlmanacView.item_id(it) == selected_id
				_rrect(bar, GrowAlmanacView.kind_color(kind), 3, GrowUIKit.C_PANEL if selected else Color(1, 1, 1, 0.0), 2 if selected else 0)
				if bar.size.x > 74.0:
					var label_text := GrowAlmanacView.kind_initial(kind) + " " + GrowAlmanacView.item_title(it)
					_txt("bold", Vector2(bar.position.x + 4.0, bar.position.y + bar.size.y * 0.5 + 3.0), _truncate(label_text, "bold", 8, bar.size.x - 8.0), 8, GrowAlmanacView.kind_text_color(kind), bar.size.x - 8.0)
				_hit_items.append({"rect": bar, "item": it})
			# Observations as small diamonds along the bottom of the month row.
			var obs_i := 0
			for o in observations:
				if not (o is Dictionary):
					continue
				var od := str(o.get("date", ""))
				if od.length() < 10 or od.substr(5, 2) != "%02d" % m:
					continue
				var xo := left + float(GrowDates.day_of_year(od) - 1) / denom * plot_w
				_draw_diamond(Vector2(clampf(xo, left + 4.0, left + plot_w - 4.0), row_top + row_h - 6.0), 3.0, Color("#2F5D62"))
				obs_i += 1
			if obs_i > 0 and row_h > 28.0:
				draw_line(Vector2(left, row_top + row_h), Vector2(left + plot_w, row_top + row_h), Color(0.85, 0.80, 0.71, 0.4), 1.0)
		draw_line(Vector2(left, top + plot_h), Vector2(left + plot_w, top + plot_h), Color(0.85, 0.80, 0.71, 0.8), 1.0)

	# --- Month view --------------------------------------------------------

	func _draw_month() -> void:
		var ap := GrowDates.parse_date(anchor) if GrowDates.is_valid_date(anchor) else {"year": year, "month": 1, "day": 1}
		var m := int(ap["month"]) if int(ap["year"]) == year else 1
		var first := GrowDates.make_date(year, m, 1)
		var grid_start := GrowDates.start_of_week(first)
		var dim := GrowDates.days_in_month(year, m)
		var offset := GrowDates.diff_days(grid_start, first)
		var weeks := int(ceil(float(offset + dim) / 7.0))
		var left := 8.0
		var right := 8.0
		var top := 28.0
		var bottom := 8.0
		var gap := 5.0
		var cw := (size.x - left - right - gap * float(weeks - 1)) / float(weeks)
		var ch := (size.y - top - bottom - gap * 5.0) / 6.0
		for d in 7:
			var name_rect := Rect2(left + float(d) * (cw + gap), 0.0, cw, top)
			_txt("bold", Vector2(name_rect.position.x, 18.0), GrowDates.WEEKDAY_SHORT[(d + 1) % 7].to_upper(), 9, GrowUIKit.C_INK_FAINT, cw, HORIZONTAL_ALIGNMENT_CENTER)
		for w in weeks:
			for d in 7:
				var day_num := w * 7 + d - offset + 1
				var cell := Rect2(left + float(w) * (cw + gap), top + float(d) * (ch + gap), cw, ch)
				var in_month := day_num >= 1 and day_num <= dim
				var bg := Color("#FBF7EE") if in_month else Color("#F0EADC")
				if in_month and d >= 5:
					bg = Color("#FAF4E9")
				_rrect(cell, bg, 8, Color("#D8CCB6") if in_month else Color(0.85, 0.80, 0.71, 0.45), 1)
				if not in_month:
					continue
				var date := GrowDates.make_date(year, m, day_num)
				_hit_days.append({"rect": cell, "date": date})
				var is_today := date == today
				var is_anchor := date == anchor
				var head_rect := Rect2(cell.position + Vector2(5.0, 4.0), Vector2(24.0, 18.0))
				if is_today:
					_rrect(head_rect, GrowUIKit.C_FOREST, 9)
				elif is_anchor:
					_rrect(head_rect, GrowUIKit.C_AMBER_SOFT, 9, GrowUIKit.C_CEDAR, 1)
				_txt("bold", Vector2(head_rect.position.x, head_rect.position.y + 13.0), str(day_num), 10, GrowUIKit.C_CARD if is_today else GrowUIKit.C_INK, 24.0, HORIZONTAL_ALIGNMENT_CENTER)
				if is_anchor and not is_today:
					_txt("bold", Vector2(cell.end.x - 34.0, cell.position.y + 15.0), "FOCUS", 7, GrowUIKit.C_CEDAR, 30.0, HORIZONTAL_ALIGNMENT_RIGHT)
				if show_moon:
					_draw_moon(Vector2(cell.end.x - 15.0, cell.position.y + 13.0), 5.5, date)
				var obs_n := _obs_count(date)
				var obs_y := cell.position.y + 27.0
				for oi in mini(obs_n, 3):
					_draw_diamond(Vector2(cell.end.x - 10.0 - float(oi) * 8.0, obs_y), 3.0, Color("#2F5D62"))
				var active := _active_on(date)
				var max_pills := clampi(int((ch - 31.0) / 18.0), 1, 3)
				var pill_y := cell.position.y + 26.0
				for idx in mini(active.size(), max_pills):
					var it: Dictionary = active[idx]
					var kind := str(it.get("_kind", GrowAlmanacView.item_kind(it)))
					var pr := Rect2(cell.position.x + 4.0, pill_y + float(idx) * 18.0, cell.size.x - 8.0, 16.0)
					_pill(pr, kind, GrowAlmanacView.item_title(it), GrowAlmanacView.item_id(it) == selected_id, 9)
					_hit_items.append({"rect": pr, "item": it})
				if active.size() > max_pills:
					_txt("bold", Vector2(cell.position.x + 7.0, cell.end.y - 5.0), "+%d more" % (active.size() - max_pills), 8, GrowUIKit.C_INK_FAINT)

	# --- Week view ---------------------------------------------------------

	func _draw_week() -> void:
		var ws := GrowDates.start_of_week(anchor if GrowDates.is_valid_date(anchor) else today)
		var left := 6.0
		var right := 6.0
		var top := 6.0
		var bottom := 6.0
		var gap := 6.0
		var cw := (size.x - left - right - gap * 6.0) / 7.0
		var ch := size.y - top - bottom
		for d in 7:
			var date := GrowDates.add_days(ws, d)
			var col := Rect2(left + float(d) * (cw + gap), top, cw, ch)
			var is_today := date == today
			var bg := Color("#FBF2DF") if is_today else Color("#FBF7EE")
			_rrect(col, bg, 10, Color("#D8CCB6"), 1)
			_hit_days.append({"rect": col, "date": date})
			var dp := GrowDates.parse_date(date)
			_txt("bold", Vector2(col.position.x + 10.0, col.position.y + 15.0), GrowDates.weekday_name(date, true).to_upper() + ("  ·  TODAY" if is_today else ""), 8, GrowUIKit.C_INK_FAINT)
			_txt("display", Vector2(col.position.x + 10.0, col.position.y + 36.0), "%s %d" % [GrowDates.month_name(int(dp["month"]), true), int(dp["day"])], 19, GrowUIKit.C_INK)
			if show_moon:
				_draw_moon(Vector2(col.end.x - 16.0, col.position.y + 22.0), 6.0, date)
			draw_line(Vector2(col.position.x + 8.0, col.position.y + 43.0), Vector2(col.end.x - 8.0, col.position.y + 43.0), Color(0.85, 0.80, 0.71, 0.8), 1.0)
			var obs_n := _obs_count(date)
			for oi in mini(obs_n, 3):
				_draw_diamond(Vector2(col.position.x + 15.0 + float(oi) * 9.0, col.position.y + 51.0), 3.0, Color("#2F5D62"))
			var active := _active_on(date)
			var list_top := col.position.y + (58.0 if obs_n > 0 else 48.0)
			var card_h := 52.0
			var card_gap := 5.0
			var avail := col.end.y - list_top - 6.0
			var max_cards := clampi(int((avail + card_gap) / (card_h + card_gap)), 1, 10)
			for idx in mini(active.size(), max_cards):
				var it: Dictionary = active[idx]
				var kind := str(it.get("_kind", GrowAlmanacView.item_kind(it)))
				var cr := Rect2(col.position.x + 6.0, list_top + float(idx) * (card_h + card_gap), col.size.x - 12.0, card_h)
				var selected := GrowAlmanacView.item_id(it) == selected_id
				_rrect(cr, Color("#FFFFFF"), 7, GrowUIKit.C_LILAC_DARK if selected else Color("#DDD2BF"), 2 if selected else 1)
				draw_rect(Rect2(cr.position.x + 1.0, cr.position.y + 7.0, 4.0, cr.size.y - 14.0), GrowAlmanacView.kind_color(kind))
				var tx := cr.position.x + 11.0
				var tw := cr.size.x - 17.0
				var title_text := _truncate(GrowAlmanacView.kind_initial(kind) + " " + GrowAlmanacView.item_title(it), "bold", 10, tw)
				_txt("bold", Vector2(tx, cr.position.y + 16.0), title_text, 10, GrowUIKit.C_INK, tw)
				var where_s := GrowAlmanacView.item_where(it)
				if where_s != "":
					_txt("regular", Vector2(tx, cr.position.y + 30.0), _truncate(where_s, "regular", 9, tw), 9, GrowUIKit.C_INK_SOFT, tw)
				var s := GrowAlmanacView.item_start(it)
				var e := GrowAlmanacView.item_end(it)
				var range_text := "Bloom · " + GrowDates.format_range(s, e, false) if kind == "bloom" else GrowDates.format_range(s, e, false)
				_txt("regular", Vector2(tx, cr.position.y + 43.0), _truncate(range_text, "regular", 8, tw), 8, GrowUIKit.C_INK_FAINT, tw)
				_hit_items.append({"rect": cr, "item": it})
			if active.is_empty():
				_txt("regular", Vector2(col.position.x + 10.0, list_top + 18.0), "No windows", 10, GrowUIKit.C_INK_FAINT, col.size.x - 20.0, HORIZONTAL_ALIGNMENT_CENTER)
			elif active.size() > max_cards:
				_txt("bold", Vector2(col.position.x + 10.0, col.end.y - 8.0), "+%d more" % (active.size() - max_cards), 8, GrowUIKit.C_INK_FAINT, col.size.x - 20.0, HORIZONTAL_ALIGNMENT_CENTER)
