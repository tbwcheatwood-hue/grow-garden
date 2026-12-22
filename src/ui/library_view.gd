extends Control
## Garden & Farming Information Library (offline reference encyclopedia).

const UIKit = preload("res://src/ui/uikit.gd")
const GrowLibraryDB = preload("res://src/core/library_db.gd")
const GrowLibrarySchema = preload("res://src/core/library_schema.gd")
const GrowLibraryCalculators = preload("res://src/ui/library/library_calculators.gd")

var _root: HBoxContainer
var _left: VBoxContainer
var _middle: VBoxContainer
var _right: VBoxContainer
var _search: LineEdit
var _results_box: VBoxContainer
var _article_box: VBoxContainer
var _category_buttons: Dictionary = {}
var _selected_category: String = ""
var _selected_entry_id: String = ""
var _history: Array = []
var _history_idx: int = -1
var _navigating: bool = false
var _debounce: Timer
var _filters: Dictionary = {"scale": "", "season": "", "match_active_zone": false, "bookmarked_only": false, "evidence_tier": ""}
var _quick_tab: String = "categories"  # categories|bookmarks|recent|symptoms|calculators
var _notes_field: TextEdit

func _ready() -> void:
	UIKit.full_rect(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_debounce = Timer.new()
	_debounce.wait_time = 0.2
	_debounce.one_shot = true
	_debounce.timeout.connect(_run_search)
	add_child(_debounce)
	_build()
	refresh()

func _build() -> void:
	_root = UIKit.hbox(8)
	var margin := UIKit.margin(16, 12, 16, 12)
	margin.add_child(_root)
	add_child(margin)
	UIKit.full_rect(margin)
	# left rail
	var left_scroll := UIKit.scroll_box()
	left_scroll.custom_minimum_size.x = 230
	_left = UIKit.vbox(6)
	left_scroll.add_child(_left)
	_root.add_child(left_scroll)
	# middle
	var mid_col := UIKit.vbox(6)
	mid_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_col.custom_minimum_size.x = 320
	var search_row := UIKit.hbox(6)
	_search = UIKit.field("Search topics, symptoms, Latin names…") as LineEdit
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_t): _debounce.start())
	search_row.add_child(_search)
	mid_col.add_child(search_row)
	var mid_scroll := UIKit.scroll_box()
	mid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results_box = UIKit.vbox(4)
	mid_scroll.add_child(_results_box)
	mid_col.add_child(mid_scroll)
	_root.add_child(mid_col)
	# right
	var right_scroll := UIKit.scroll_box()
	right_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_scroll.custom_minimum_size.x = 420
	_article_box = UIKit.vbox(8)
	right_scroll.add_child(_article_box)
	_root.add_child(right_scroll)
	_build_left_rail()

func _build_left_rail() -> void:
	UIKit.clear_children(_left)
	# quick tabs
	for t in [["categories", "Categories"], ["bookmarks", "Bookmarks"], ["recent", "Recently viewed"], ["symptoms", "Symptom troubleshooter"], ["calculators", "Field calculators"]]:
		var b := UIKit.compact_button(str(t[1]), _quick_tab == str(t[0]), false, 210, 11)
		b.pressed.connect(_make_quick_tab_cb(str(t[0])))
		_left.add_child(b)
	_left.add_child(UIKit.divider())
	# facets
	_left.add_child(UIKit.section_label("Filters", UIKit.C_INK_SOFT))
	var zone_btn := UIKit.compact_button("Matches my zone", _filters["match_active_zone"], false, 210, 11)
	zone_btn.pressed.connect(func() -> void:
		_filters["match_active_zone"] = not bool(_filters["match_active_zone"])
		_refresh_results()
	)
	_left.add_child(zone_btn)
	var bm_btn := UIKit.compact_button("Bookmarked only", _filters["bookmarked_only"], false, 210, 11)
	bm_btn.pressed.connect(func() -> void:
		_filters["bookmarked_only"] = not bool(_filters["bookmarked_only"])
		_refresh_results()
	)
	_left.add_child(bm_btn)
	# scale
	_left.add_child(UIKit.label("Scale", 10, UIKit.C_INK_SOFT, "bold"))
	var scale_opts := ["", "container", "backyard", "market_garden", "homestead_farm"]
	for s in scale_opts:
		var lbl: String = "All scales" if s == "" else s.replace("_", " ").capitalize()
		var b := UIKit.compact_button(lbl, _filters["scale"] == s, false, 210, 10)
		b.pressed.connect(_make_scale_cb(s))
		_left.add_child(b)
	# season
	_left.add_child(UIKit.label("Season", 10, UIKit.C_INK_SOFT, "bold"))
	for s in ["", "spring", "summer", "fall", "winter", "year_round"]:
		var lbl: String = "All seasons" if s == "" else s.replace("_", " ").capitalize()
		var b := UIKit.compact_button(lbl, _filters["season"] == s, false, 210, 10)
		b.pressed.connect(_make_season_cb(s))
		_left.add_child(b)
	_left.add_child(UIKit.divider())
	# categories
	if _quick_tab == "categories":
		_left.add_child(UIKit.section_label("Categories", UIKit.C_INK_SOFT))
		var cats := GrowLibraryDB.categories()
		for c in cats:
			var cid := str(c.get("id", ""))
			var count := GrowLibraryDB.load_category(cid).size()
			var b := UIKit.compact_button("%s (%d)" % [str(c.get("title", cid)), count], _selected_category == cid, false, 210, 11)
			b.pressed.connect(_make_category_cb(cid))
			_left.add_child(b)
			_category_buttons[cid] = b

func _make_quick_tab_cb(tab: String) -> Callable:
	return func() -> void:
		_quick_tab = tab
		_build_left_rail()
		_refresh_results()

func _make_category_cb(cid: String) -> Callable:
	return func() -> void:
		_selected_category = cid
		_build_left_rail()
		_refresh_results()

func _make_scale_cb(s: String) -> Callable:
	return func() -> void:
		_filters["scale"] = s
		_build_left_rail()
		_refresh_results()

func _make_season_cb(s: String) -> Callable:
	return func() -> void:
		_filters["season"] = s
		_build_left_rail()
		_refresh_results()

func refresh() -> void:
	# rebuild left rail counts and results
	_build_left_rail()
	_refresh_results()

func _refresh_results() -> void:
	UIKit.clear_children(_results_box)
	if _quick_tab == "calculators":
		_results_box.add_child(UIKit.section_label("Field calculators", UIKit.C_LILAC_DARK))
		for cid in ["raised_bed_soil", "compost_cn", "fertilizer_rate", "cover_crop_seed", "irrigation_rainwater", "poultry_space_feed"]:
			var b := UIKit.button(cid.replace("_", " ").capitalize(), "light", "sm", 12)
			b.pressed.connect(_make_calc_cb(cid))
			_results_box.add_child(b)
		return
	if _quick_tab == "bookmarks":
		for id in GrowLibraryDB.list_bookmarks():
			_add_result_card(GrowLibraryDB.get_entry(str(id)))
		return
		return
	if _quick_tab == "recent":
		for id in GrowLibraryDB.get_recent():
			_add_result_card(GrowLibraryDB.get_entry(str(id)))
		return
	if _quick_tab == "symptoms":
		# prompt
		_results_box.add_child(UIKit.wrapped_label("Type symptoms in the search box (e.g. \"blossom end black spot\", \"yellow lower leaves\") to diagnose.", 12, UIKit.C_INK_SOFT, "regular", 300.0))
		_run_search()
		return
	# categories / search
	_run_search()

func _run_search() -> void:
	if _quick_tab == "calculators":
		return
	UIKit.clear_children(_results_box)
	var q := _search.text.strip_edges()
	var filters := _filters.duplicate(true)
	filters["category"] = _selected_category if _quick_tab == "categories" and _selected_category != "" else ""
	filters["bookmarked_only"] = bool(_filters.get("bookmarked_only", false))
	var location := {}
	if get_tree() != null and get_tree().root.get_node_or_null("Grow") != null:
		var g = get_tree().root.get_node_or_null("Grow")
		if g.get("project") is Dictionary:
			location = (g.get("project") as Dictionary).get("location", {})
	filters["location"] = location
	var results: Array
	if _quick_tab == "symptoms" and q != "":
		results = GrowLibraryDB.diagnose_by_symptoms(q, "")
	else:
		results = GrowLibraryDB.search(q, filters)
	if results.is_empty():
		_results_box.add_child(UIKit.wrapped_label("No matching entries.", 12, UIKit.C_INK_SOFT, "regular", 300.0))
		return
	for e in results:
		_add_result_card(e)

func _add_result_card(e: Dictionary) -> void:
	if e.is_empty():
		return
	var card := UIKit.panel(UIKit.C_CARD, 8, UIKit.C_LINE, 1, 10, 8)
	var box := UIKit.vbox(2)
	card.add_child(box)
	var title := str(e.get("title", ""))
	var cat := str(e.get("category", "")).replace("_", " ")
	box.add_child(UIKit.label(title, 13, UIKit.C_INK, "bold"))
	box.add_child(UIKit.label(cat, 9, UIKit.C_INK_FAINT, "regular"))
	var syms: Array = e.get("symptoms", [])
	if syms.size() > 0:
		box.add_child(UIKit.wrapped_label("Symptoms: " + ", ".join(syms.slice(0, 3)), 10, UIKit.C_INK_SOFT, "regular", 280.0))
	var star := UIKit.compact_button("★" if GrowLibraryDB.is_bookmarked(str(e.get("id", ""))) else "☆", false, false, 30, 11)
	star.pressed.connect(_make_bookmark_cb(str(e.get("id", ""))))
	card.add_child(star)
	# make whole card clickable
	var btn := Button.new()
	btn.flat = true
	btn.text = ""
	btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn.pressed.connect(_make_open_cb(str(e.get("id", ""))))
	card.add_child(btn)
	_results_box.add_child(card)

func _make_bookmark_cb(id: String) -> Callable:
	return func() -> void:
		GrowLibraryDB.set_bookmark(id, not GrowLibraryDB.is_bookmarked(id))
		_refresh_results()

func _make_open_cb(id: String) -> Callable:
	return func() -> void:
		_show_entry(id)

func _show_entry(id: String) -> void:
	if id == "":
		return
	var e := GrowLibraryDB.get_entry(id)
	if e.is_empty():
		return
	# history (skip push when navigating back/forward)
	if not _navigating:
		if _history.is_empty() or _history.back() != id:
			# trim forward
			while _history.size() > _history_idx + 1 and _history_idx >= 0:
				_history.pop_back()
			_history.append(id)
			_history_idx = _history.size() - 1
	GrowLibraryDB.recently_viewed(id)
	_selected_entry_id = id
	_render_article(e)

func _render_article(e: Dictionary) -> void:
	UIKit.clear_children(_article_box)
	var id := str(e.get("id", ""))
	# header
	var hdr := UIKit.hbox(6)
	_article_box.add_child(hdr)
	hdr.add_child(UIKit.label(str(e.get("title", "")), 20, UIKit.C_INK, "display"))
	hdr.add_child(UIKit.spacer())
	var bm := UIKit.compact_button("Bookmark" if not GrowLibraryDB.is_bookmarked(id) else "Bookmarked", false, false, 110, 11)
	bm.pressed.connect(func() -> void:
		GrowLibraryDB.set_bookmark(id, not GrowLibraryDB.is_bookmarked(id))
		_render_article(GrowLibraryDB.get_entry(id))
	)
	_article_box.add_child(bm)
	var sci := str(e.get("scientific_name", ""))
	if sci != "":
		_article_box.add_child(UIKit.label(sci, 11, UIKit.C_INK_FAINT, "italic"))
	# tags
	var tagrow := UIKit.hbox(4)
	_article_box.add_child(tagrow)
	tagrow.add_child(UIKit.chip(str(e.get("category", "")).replace("_", " "), "guide", 9))
	for z in e.get("usda_zones", []):
		tagrow.add_child(UIKit.chip("Zone " + str(z), "model", 9))
	for se in e.get("seasons", []):
		tagrow.add_child(UIKit.chip(str(se), "growing_guide", 9))
	# quick specs
	var qs: Dictionary = e.get("quick_specs", {})
	if not qs.is_empty():
		_article_box.add_child(UIKit.section_label("Quick specs", UIKit.C_LILAC_DARK))
		var g := GridContainer.new()
		g.columns = 2
		_article_box.add_child(g)
		for k in qs.keys():
			g.add_child(UIKit.label(str(k), 11, UIKit.C_INK_SOFT, "bold"))
			g.add_child(UIKit.label(str(qs[k]), 11, UIKit.C_INK, "regular"))
	# summary
	_article_box.add_child(UIKit.wrapped_label(str(e.get("summary", "")), 13, UIKit.C_INK, "regular", 0.0))
	# sections
	for sec in e.get("sections", []):
		if not (sec is Dictionary):
			continue
		var heading := str((sec as Dictionary).get("heading", ""))
		if heading != "":
			_article_box.add_child(UIKit.label(heading, 14, UIKit.C_INK, "bold"))
		var body := str((sec as Dictionary).get("body", ""))
		if body != "":
			_article_box.add_child(UIKit.wrapped_label(body, 12, UIKit.C_INK_SOFT, "regular", 0.0))
		var bullets: Array = (sec as Dictionary).get("bullets", [])
		for b in bullets:
			_article_box.add_child(UIKit.wrapped_label("• " + str(b), 12, UIKit.C_INK_SOFT, "regular", 0.0))
		var tbl = (sec as Dictionary).get("table", null)
		if tbl is Dictionary:
			_render_table(_article_box, tbl)
	# actionable steps
	var steps: Array = e.get("actionable_steps", [])
	if not steps.is_empty():
		_article_box.add_child(UIKit.section_label("Field action steps", UIKit.C_LILAC_DARK))
		var i := 1
		for s in steps:
			_article_box.add_child(UIKit.wrapped_label("%d. %s" % [i, str(s)], 12, UIKit.C_INK, "regular", 0.0))
			i += 1
	# warnings
	var warns: Array = e.get("warnings", [])
	if not warns.is_empty():
		var wbox := UIKit.panel(UIKit.C_ERROR_SOFT, 8, UIKit.C_ERROR, 1, 10, 8)
		var wb := UIKit.vbox(2)
		wbox.add_child(wb)
		wb.add_child(UIKit.section_label("Warnings", UIKit.C_ERROR))
		for w in warns:
			wb.add_child(UIKit.wrapped_label("• " + str(w), 11, UIKit.C_ERROR, "regular", 0.0))
		_article_box.add_child(wbox)
	# embedded calculator
	var calc_id := str(e.get("calculator_id", ""))
	if calc_id != "":
		var calc := GrowLibraryCalculators.make(calc_id)
		if calc != null:
			_article_box.add_child(UIKit.section_label("Calculator", UIKit.C_LILAC_DARK))
			_article_box.add_child(calc)
	# related
	var related: Array = e.get("related_ids", [])
	if not related.is_empty():
		_article_box.add_child(UIKit.section_label("Related topics", UIKit.C_LILAC_DARK))
		var rrow := UIKit.hbox(4)
		_article_box.add_child(rrow)
		for rid in related:
			var re := GrowLibraryDB.get_entry(str(rid))
			var lbl := str(re.get("title", rid)) if not re.is_empty() else str(rid)
			var b := UIKit.compact_button(lbl, false, false, 0, 10)
			b.pressed.connect(_make_open_cb(str(rid)))
			rrow.add_child(b)
	# linked plants
	var plants: Array = e.get("linked_plant_ids", [])
	if not plants.is_empty():
		_article_box.add_child(UIKit.section_label("Linked crops", UIKit.C_LILAC_DARK))
		var prow := UIKit.hbox(4)
		_article_box.add_child(prow)
		for pid in plants:
			var b := UIKit.compact_button(str(pid), false, false, 0, 10)
			b.pressed.connect(func() -> void:
				Grow.open_library_search(str(pid))
			)
			prow.add_child(b)
	# sources
	var sources: Array = e.get("sources", [])
	if not sources.is_empty():
		_article_box.add_child(UIKit.section_label("Sources", UIKit.C_INK_FAINT))
		for s in sources:
			_article_box.add_child(UIKit.wrapped_label(str(s), 9, UIKit.C_INK_FAINT, "regular", 0.0))
	# notes
	_article_box.add_child(UIKit.section_label("My notes", UIKit.C_LILAC_DARK))
	_notes_field = UIKit.field("", GrowLibraryDB.get_notes(id), true, 80.0) as TextEdit
	_article_box.add_child(_notes_field)
	_notes_field.focus_exited.connect(func() -> void:
		GrowLibraryDB.set_notes(id, _notes_field.text)
	)
	# back/forward
	var nav := UIKit.hbox(6)
	_article_box.add_child(nav)
	var back := UIKit.compact_button("◀ Back", false, false, 70, 10)
	back.pressed.connect(_go_back)
	var fwd := UIKit.compact_button("Forward ▶", false, false, 80, 10)
	fwd.pressed.connect(_go_forward)
	nav.add_child(back)
	nav.add_child(fwd)
	# log in journal button
	var logbtn := UIKit.compact_button("Log in Journal", false, false, 120, 10)
	logbtn.pressed.connect(func() -> void:
		var entry := {"category": "observation", "notes": "Reference: " + str(e.get("title", id)) + " (" + id + ")", "date_iso": GrowDates.today_iso(), "bed_id": "", "planting_id": "", "plant_id": "", "harvest_weight_g": null, "germination_pct": null, "photo_paths": [], "weather_snapshot": {}}
		var r := Grow.add_journal_entry(entry)
		if bool(r.get("ok", false)):
			Grow.show_toast("success", "Reference logged in Journal.")
			Grow.set_screen("journal")
		else:
			Grow.show_toast("error", str(r.get("message", "Could not log.")))
	)
	nav.add_child(logbtn)
	var pinbtn := UIKit.compact_button("Pin to active bed", false, false, 130, 10)
	pinbtn.pressed.connect(func() -> void:
		var bed_id := str(Grow.selected_id) if str(Grow.selected_kind) == "bed" else ""
		if bed_id == "":
			Grow.show_toast("warning", "Select a bed first.")
			return
		GrowLibraryDB.pin_to_bed(id, bed_id)
		Grow.show_toast("success", "Pinned to active bed.")
	)
	nav.add_child(pinbtn)
	var askbtn := UIKit.compact_button("Ask AI", false, false, 80, 10)
	askbtn.pressed.connect(func() -> void:
		Grow.set_screen("today")
		Grow.show_toast("info", "Open the AI drawer and ask about: " + str(e.get("title", id)))
	)
	nav.add_child(askbtn)
func _render_table(parent: Control, tbl: Dictionary) -> void:
	var headers: Array = tbl.get("headers", [])
	var rows: Array = tbl.get("rows", [])
	var grid := GridContainer.new()
	grid.columns = max(1, headers.size())
	parent.add_child(grid)
	for h in headers:
		grid.add_child(UIKit.label(str(h), 11, UIKit.C_INK, "bold"))
	for r in rows:
		if r is Array:
			for cell in r:
				grid.add_child(UIKit.label(str(cell), 11, UIKit.C_INK_SOFT, "regular"))
		elif r is Dictionary:
			for h in headers:
				grid.add_child(UIKit.label(str((r as Dictionary).get(str(h), "")), 11, UIKit.C_INK_SOFT, "regular"))

func _go_back() -> void:
	if _history_idx > 0:
		_history_idx -= 1
		_show_entry(_history[_history_idx])

func _go_forward() -> void:
	if _history_idx < _history.size() - 1:
		_history_idx += 1
		_show_entry(_history[_history_idx])

func _make_calc_cb(cid: String) -> Callable:
	return func() -> void:
		UIKit.clear_children(_article_box)
		_article_box.add_child(UIKit.section_label("Field calculators", UIKit.C_LILAC_DARK))
		var calc := GrowLibraryCalculators.make(cid)
		if calc != null:
			_article_box.add_child(calc)

# deep nav helpers (called by main)
func open_entry(entry_id: String) -> void:
	_show_entry(entry_id)

func open_search(query: String) -> void:
	_search.text = query
	_debounce.start()