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
\tUIKit.full_rect(self)
\tmouse_filter = Control.MOUSE_FILTER_IGNORE
\t_debounce = Timer.new()
\t_debounce.wait_time = 0.2
\t_debounce.one_shot = true
\t_debounce.timeout.connect(_run_search)
\tadd_child(_debounce)
\t_build()
\trefresh()

func _build() -> void:
\t_root = UIKit.hbox(8)
\tvar margin := UIKit.margin(16, 12, 16, 12)
\tmargin.add_child(_root)
\tadd_child(margin)
\tUIKit.full_rect(margin)
\t# left rail
\tvar left_scroll := UIKit.scroll_box()
\tleft_scroll.custom_minimum_size.x = 230
\t_left = UIKit.vbox(6)
\tleft_scroll.add_child(_left)
\t_root.add_child(left_scroll)
\t# middle
\tvar mid_col := UIKit.vbox(6)
\tmid_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
\tmid_col.custom_minimum_size.x = 320
\tvar search_row := UIKit.hbox(6)
\t_search = UIKit.field("Search topics, symptoms, Latin names…") as LineEdit
\t_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
\t_search.text_changed.connect(func(_t): _debounce.start())
\tsearch_row.add_child(_search)
\tmid_col.add_child(search_row)
\tvar mid_scroll := UIKit.scroll_box()
\tmid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
\t_results_box = UIKit.vbox(4)
\tmid_scroll.add_child(_results_box)
\tmid_col.add_child(mid_scroll)
\t_root.add_child(mid_col)
\t# right
\tvar right_scroll := UIKit.scroll_box()
\tright_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
\tright_scroll.custom_minimum_size.x = 420
\t_article_box = UIKit.vbox(8)
\tright_scroll.add_child(_article_box)
\t_root.add_child(right_scroll)
\t_build_left_rail()

func _build_left_rail() -> void:
\tUIKit.clear_children(_left)
\t# quick tabs
\tfor t in [["categories", "Categories"], ["bookmarks", "Bookmarks"], ["recent", "Recently viewed"], ["symptoms", "Symptom troubleshooter"], ["calculators", "Field calculators"]]:
\t\tvar b := UIKit.compact_button(str(t[1]), _quick_tab == str(t[0]), false, 210, 11)
\t\tb.pressed.connect(_make_quick_tab_cb(str(t[0])))
\t\t_left.add_child(b)
\t_left.add_child(UIKit.divider())
\t# facets
\t_left.add_child(UIKit.section_label("Filters", UIKit.C_INK_SOFT))
\tvar zone_btn := UIKit.compact_button("Matches my zone", _filters["match_active_zone"], false, 210, 11)
\tzone_btn.pressed.connect(func() -> void:
\t\t_filters["match_active_zone"] = not bool(_filters["match_active_zone"])
\t\t_refresh_results()
\t)
\t_left.add_child(zone_btn)
\tvar bm_btn := UIKit.compact_button("Bookmarked only", _filters["bookmarked_only"], false, 210, 11)
\tbm_btn.pressed.connect(func() -> void:
\t\t_filters["bookmarked_only"] = not bool(_filters["bookmarked_only"])
\t\t_refresh_results()
\t)
\t_left.add_child(bm_btn)
\t# scale
\t_left.add_child(UIKit.label("Scale", 10, UIKit.C_INK_SOFT, "bold"))
\tvar scale_opts := ["", "container", "backyard", "market_garden", "homestead_farm"]
\tfor s in scale_opts:
\t\tvar lbl := "All scales" if s == "" else s.replace("_", " ").capitalize()
\t\tvar b := UIKit.compact_button(lbl, _filters["scale"] == s, false, 210, 10)
\t\tb.pressed.connect(_make_scale_cb(s))
\t\t_left.add_child(b)
\t# season
\t_left.add_child(UIKit.label("Season", 10, UIKit.C_INK_SOFT, "bold"))
\tfor s in ["", "spring", "summer", "fall", "winter", "year_round"]:
\t\tvar lbl := "All seasons" if s == "" else s.replace("_", " ").capitalize()
\t\tvar b := UIKit.compact_button(lbl, _filters["season"] == s, false, 210, 10)
\t\tb.pressed.connect(_make_season_cb(s))
\t\t_left.add_child(b)
\t_left.add_child(UIKit.divider())
\t# categories
\tif _quick_tab == "categories":
\t\t_left.add_child(UIKit.section_label("Categories", UIKit.C_INK_SOFT))
\t\tvar cats := GrowLibraryDB.categories()
\t\tfor c in cats:
\t\t\tvar cid := str(c.get("id", ""))
\t\t\tvar count := GrowLibraryDB.load_category(cid).size()
\t\t\tvar b := UIKit.compact_button("%s (%d)" % [str(c.get("title", cid)), count], _selected_category == cid, false, 210, 11)
\t\t\tb.pressed.connect(_make_category_cb(cid))
\t\t\t_left.add_child(b)
\t\t\t_category_buttons[cid] = b

func _make_quick_tab_cb(tab: String) -> Callable:
\treturn func() -> void:
\t\t_quick_tab = tab
\t\t_build_left_rail()
\t\t_refresh_results()

func _make_category_cb(cid: String) -> Callable:
\treturn func() -> void:
\t\t_selected_category = cid
\t\t_build_left_rail()
\t\t_refresh_results()

func _make_scale_cb(s: String) -> Callable:
\treturn func() -> void:
\t\t_filters["scale"] = s
\t\t_build_left_rail()
\t\t_refresh_results()

func _make_season_cb(s: String) -> Callable:
\treturn func() -> void:
\t\t_filters["season"] = s
\t\t_build_left_rail()
\t\t_refresh_results()

func refresh() -> void:
\t# rebuild left rail counts and results
\t_build_left_rail()
\t_refresh_results()

func _refresh_results() -> void:
\tUIKit.clear_children(_results_box)
\tif _quick_tab == "calculators":
\t\t_results_box.add_child(UIKit.section_label("Field calculators", UIKit.C_LILAC_DARK))
\t\tfor cid in ["raised_bed_soil", "compost_cn", "fertilizer_rate", "cover_crop_seed", "irrigation_rainwater", "poultry_space_feed"]:
\t\t\tvar b := UIKit.button(cid.replace("_", " ").capitalize(), "light", "sm", 12)
\t\t\tb.pressed.connect(_make_calc_cb(cid))
\t\t\t_results_box.add_child(b)
\t\treturn
	if _quick_tab == "bookmarks":
		for id in GrowLibraryDB.list_bookmarks():
			_add_result_card(GrowLibraryDB.get_entry(str(id)))
		return
\t\treturn
\tif _quick_tab == "recent":
\t\tfor id in GrowLibraryDB.get_recent():
\t\t\t_add_result_card(GrowLibraryDB.get_entry(str(id)))
\t\treturn
\tif _quick_tab == "symptoms":
\t\t# prompt
\t\t_results_box.add_child(UIKit.wrapped_label("Type symptoms in the search box (e.g. \"blossom end black spot\", \"yellow lower leaves\") to diagnose.", 12, UIKit.C_INK_SOFT, "regular", 300.0))
\t\t_run_search()
\t\treturn
\t# categories / search
\t_run_search()

func _run_search() -> void:
\tif _quick_tab == "calculators":
\t\treturn
\tUIKit.clear_children(_results_box)
\tvar q := _search.text.strip_edges()
\tvar filters := _filters.duplicate(true)
\tfilters["category"] = _selected_category if _quick_tab == "categories" and _selected_category != "" else ""
\tfilters["bookmarked_only"] = bool(_filters.get("bookmarked_only", false))
\tvar location := {}
	if get_tree() != null and get_tree().root.get_node_or_null("Grow") != null:
		var g = get_tree().root.get_node_or_null("Grow")
		if g.get("project") is Dictionary:
			location = (g.get("project") as Dictionary).get("location", {})
\tfilters["location"] = location
\tvar results: Array
\tif _quick_tab == "symptoms" and q != "":
\t\tresults = GrowLibraryDB.diagnose_by_symptoms(q, "")
\telse:
\t\tresults = GrowLibraryDB.search(q, filters)
\tif results.is_empty():
\t\t_results_box.add_child(UIKit.wrapped_label("No matching entries.", 12, UIKit.C_INK_SOFT, "regular", 300.0))
\t\treturn
\tfor e in results:
\t\t_add_result_card(e)

func _add_result_card(e: Dictionary) -> void:
\tif e.is_empty():
\t\treturn
\tvar card := UIKit.panel(UIKit.C_CARD, 8, UIKit.C_LINE, 1, 10, 8)
\tvar box := UIKit.vbox(2)
\tcard.add_child(box)
\tvar title := str(e.get("title", ""))
\tvar cat := str(e.get("category", "")).replace("_", " ")
\tbox.add_child(UIKit.label(title, 13, UIKit.C_INK, "bold"))
\tbox.add_child(UIKit.label(cat, 9, UIKit.C_INK_FAINT, "regular"))
\tvar syms: Array = e.get("symptoms", [])
\tif syms.size() > 0:
\t\tbox.add_child(UIKit.wrapped_label("Symptoms: " + ", ".join(syms.slice(0, 3)), 10, UIKit.C_INK_SOFT, "regular", 280.0))
\tvar star := UIKit.compact_button("★" if GrowLibraryDB.is_bookmarked(str(e.get("id", ""))) else "☆", false, false, 30, 11)
\tstar.pressed.connect(_make_bookmark_cb(str(e.get("id", ""))))
\tcard.add_child(star)
\t# make whole card clickable
\tvar btn := Button.new()
\tbtn.flat = true
\tbtn.text = ""
\tbtn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
\tbtn.pressed.connect(_make_open_cb(str(e.get("id", ""))))
\tcard.add_child(btn)
\t_results_box.add_child(card)

func _make_bookmark_cb(id: String) -> Callable:
\treturn func() -> void:
\t\tGrowLibraryDB.set_bookmark(id, not GrowLibraryDB.is_bookmarked(id))
\t\t_refresh_results()

func _make_open_cb(id: String) -> Callable:
\treturn func() -> void:
\t\t_show_entry(id)

func _show_entry(id: String) -> void:
\tif id == "":
\t\treturn
\tvar e := GrowLibraryDB.get_entry(id)
\tif e.is_empty():
\t\treturn
	# history (skip push when navigating back/forward)
	if not _navigating:
		if _history.is_empty() or _history.back() != id:
			# trim forward
			while _history.size() > _history_idx + 1 and _history_idx >= 0:
				_history.pop_back()
			_history.append(id)
			_history_idx = _history.size() - 1
\tGrowLibraryDB.recently_viewed(id)
\t_selected_entry_id = id
\t_render_article(e)

func _render_article(e: Dictionary) -> void:
\tUIKit.clear_children(_article_box)
\tvar id := str(e.get("id", ""))
\t# header
\tvar hdr := UIKit.hbox(6)
\t_article_box.add_child(hdr)
\thdr.add_child(UIKit.label(str(e.get("title", "")), 20, UIKit.C_INK, "display"))
\thdr.add_child(UIKit.spacer())
\tvar bm := UIKit.compact_button("Bookmark" if not GrowLibraryDB.is_bookmarked(id) else "Bookmarked", false, false, 110, 11)
\tbm.pressed.connect(func() -> void:
\t\tGrowLibraryDB.set_bookmark(id, not GrowLibraryDB.is_bookmarked(id))
\t\t_render_article(GrowLibraryDB.get_entry(id))
\t)
\t_article_box.add_child(bm)
\tvar sci := str(e.get("scientific_name", ""))
\tif sci != "":
\t\t_article_box.add_child(UIKit.label(sci, 11, UIKit.C_INK_FAINT, "italic"))
\t# tags
\tvar tagrow := UIKit.hbox(4)
\t_article_box.add_child(tagrow)
\ttagrow.add_child(UIKit.chip(str(e.get("category", "")).replace("_", " "), "guide", 9))
\tfor z in e.get("usda_zones", []):
\t\ttagrow.add_child(UIKit.chip("Zone " + str(z), "model", 9))
\tfor se in e.get("seasons", []):
\t\ttagrow.add_child(UIKit.chip(str(se), "growing_guide", 9))
\t# quick specs
\tvar qs: Dictionary = e.get("quick_specs", {})
\tif not qs.is_empty():
\t\t_article_box.add_child(UIKit.section_label("Quick specs", UIKit.C_LILAC_DARK))
\t\tvar g := GridContainer.new()
\t\tg.columns = 2
\t\t_article_box.add_child(g)
\t\tfor k in qs.keys():
\t\t\tg.add_child(UIKit.label(str(k), 11, UIKit.C_INK_SOFT, "bold"))
\t\t\tg.add_child(UIKit.label(str(qs[k]), 11, UIKit.C_INK, "regular"))
\t# summary
\t_article_box.add_child(UIKit.wrapped_label(str(e.get("summary", "")), 13, UIKit.C_INK, "regular", 0.0))
\t# sections
\tfor sec in e.get("sections", []):
\t\tif not (sec is Dictionary):
\t\t\tcontinue
\t\tvar heading := str((sec as Dictionary).get("heading", ""))
\t\tif heading != "":
\t\t\t_article_box.add_child(UIKit.label(heading, 14, UIKit.C_INK, "bold"))
\t\tvar body := str((sec as Dictionary).get("body", ""))
\t\tif body != "":
\t\t\t_article_box.add_child(UIKit.wrapped_label(body, 12, UIKit.C_INK_SOFT, "regular", 0.0))
\t\tvar bullets: Array = (sec as Dictionary).get("bullets", [])
\t\tfor b in bullets:
\t\t\t_article_box.add_child(UIKit.wrapped_label("• " + str(b), 12, UIKit.C_INK_SOFT, "regular", 0.0))
\t\tvar tbl = (sec as Dictionary).get("table", null)
\t\tif tbl is Dictionary:
\t\t\t_render_table(_article_box, tbl)
\t# actionable steps
\tvar steps: Array = e.get("actionable_steps", [])
\tif not steps.is_empty():
\t\t_article_box.add_child(UIKit.section_label("Field action steps", UIKit.C_LILAC_DARK))
\t\tvar i := 1
\t\tfor s in steps:
\t\t\t_article_box.add_child(UIKit.wrapped_label("%d. %s" % [i, str(s)], 12, UIKit.C_INK, "regular", 0.0))
\t\t\ti += 1
\t# warnings
\tvar warns: Array = e.get("warnings", [])
\tif not warns.is_empty():
\t\tvar wbox := UIKit.panel(UIKit.C_ERROR_SOFT, 8, UIKit.C_ERROR, 1, 10, 8)
\t\tvar wb := UIKit.vbox(2)
\t\twbox.add_child(wb)
\t\twb.add_child(UIKit.section_label("Warnings", UIKit.C_ERROR))
\t\tfor w in warns:
\t\t\twb.add_child(UIKit.wrapped_label("• " + str(w), 11, UIKit.C_ERROR, "regular", 0.0))
\t\t_article_box.add_child(wbox)
\t# embedded calculator
\tvar calc_id := str(e.get("calculator_id", ""))
\tif calc_id != "":
\t\tvar calc := GrowLibraryCalculators.make(calc_id)
\t\tif calc != null:
\t\t\t_article_box.add_child(UIKit.section_label("Calculator", UIKit.C_LILAC_DARK))
\t\t\t_article_box.add_child(calc)
\t# related
\tvar related: Array = e.get("related_ids", [])
\tif not related.is_empty():
\t\t_article_box.add_child(UIKit.section_label("Related topics", UIKit.C_LILAC_DARK))
\t\tvar rrow := UIKit.hbox(4)
\t\t_article_box.add_child(rrow)
\t\tfor rid in related:
\t\t\tvar re := GrowLibraryDB.get_entry(str(rid))
\t\t\tvar lbl := str(re.get("title", rid)) if not re.is_empty() else str(rid)
\t\t\tvar b := UIKit.compact_button(lbl, false, false, 0, 10)
\t\t\tb.pressed.connect(_make_open_cb(str(rid)))
\t\t\trrow.add_child(b)
\t# linked plants
\tvar plants: Array = e.get("linked_plant_ids", [])
\tif not plants.is_empty():
\t\t_article_box.add_child(UIKit.section_label("Linked crops", UIKit.C_LILAC_DARK))
\t\tvar prow := UIKit.hbox(4)
\t\t_article_box.add_child(prow)
\t\tfor pid in plants:\n\t\t\tvar b := UIKit.compact_button(str(pid), false, false, 0, 10)\n\t\t\tb.pressed.connect(func() -> void:\n\t\t\t\tGrow.open_library_search(str(pid))\n\t\t\t)\n\t\t\tprow.add_child(b)\n\t\t\tprow.add_child(b)
\t# sources
\tvar sources: Array = e.get("sources", [])
\tif not sources.is_empty():
\t\t_article_box.add_child(UIKit.section_label("Sources", UIKit.C_INK_FAINT))
\t\tfor s in sources:
\t\t\t_article_box.add_child(UIKit.wrapped_label(str(s), 9, UIKit.C_INK_FAINT, "regular", 0.0))
\t# notes
\t_article_box.add_child(UIKit.section_label("My notes", UIKit.C_LILAC_DARK))
\t_notes_field = UIKit.field("", GrowLibraryDB.get_notes(id), true, 80.0) as TextEdit
\t_article_box.add_child(_notes_field)
\t_notes_field.focus_exited.connect(func() -> void:
\t\tGrowLibraryDB.set_notes(id, _notes_field.text)
\t)
\t# back/forward
\tvar nav := UIKit.hbox(6)
\t_article_box.add_child(nav)
\tvar back := UIKit.compact_button("◀ Back", false, false, 70, 10)
\tback.pressed.connect(_go_back)
\tvar fwd := UIKit.compact_button("Forward ▶", false, false, 80, 10)
\tfwd.pressed.connect(_go_forward)
\tnav.add_child(back)
\tnav.add_child(fwd)
\t# log in journal button
\tvar logbtn := UIKit.compact_button("Log in Journal", false, false, 120, 10)\n\tlogbtn.pressed.connect(func() -> void:\n\t\tvar entry := {"category": "observation", "notes": "Reference: " + str(e.get("title", id)) + " (" + id + ")", "date_iso": GrowDates.today_iso(), "bed_id": "", "planting_id": "", "plant_id": "", "harvest_weight_g": null, "germination_pct": null, "photo_paths": [], "weather_snapshot": {}}\n\t\tvar r := Grow.add_journal_entry(entry)\n\t\tif bool(r.get("ok", false)):\n\t\t\tGrow.show_toast("success", "Reference logged in Journal.")\n\t\t\tGrow.set_screen("journal")\n\t\telse:\n\t\t\tGrow.show_toast("error", str(r.get("message", "Could not log.")))\n\t)\n\tnav.add_child(logbtn)\n\tvar pinbtn := UIKit.compact_button("Pin to active bed", false, false, 130, 10)\n\tpinbtn.pressed.connect(func() -> void:\n\t\tvar bed_id := str(Grow.selected_id) if str(Grow.selected_kind) == "bed" else ""\n\t\tif bed_id == "":\n\t\t\tGrow.show_toast("warning", "Select a bed first.")\n\t\t\treturn\n\t\tGrowLibraryDB.pin_to_bed(id, bed_id)\n\t\tGrow.show_toast("success", "Pinned to active bed.")\n\t)\n\tnav.add_child(pinbtn)\n\tvar askbtn := UIKit.compact_button("Ask AI", false, false, 80, 10)\n\taskbtn.pressed.connect(func() -> void:\n\t\tGrow.set_screen("today")\n\t\tGrow.show_toast("info", "Open the AI drawer and ask about: " + str(e.get("title", id)))\n\t)\n\tnav.add_child(askbtn)\n
func _render_table(parent: Control, tbl: Dictionary) -> void:
\tvar headers: Array = tbl.get("headers", [])
\tvar rows: Array = tbl.get("rows", [])
\tvar grid := GridContainer.new()
\tgrid.columns = max(1, headers.size())
\tparent.add_child(grid)
\tfor h in headers:
\t\tgrid.add_child(UIKit.label(str(h), 11, UIKit.C_INK, "bold"))
\tfor r in rows:
\t\tif r is Array:
\t\t\tfor cell in r:
\t\t\t\tgrid.add_child(UIKit.label(str(cell), 11, UIKit.C_INK_SOFT, "regular"))
\t\telif r is Dictionary:
\t\t\tfor h in headers:
\t\t\t\tgrid.add_child(UIKit.label(str((r as Dictionary).get(str(h), "")), 11, UIKit.C_INK_SOFT, "regular"))

func _go_back() -> void:
\tif _history_idx > 0:
\t\t_history_idx -= 1
\t\t_show_entry(_history[_history_idx])

func _go_forward() -> void:
\tif _history_idx < _history.size() - 1:
\t\t_history_idx += 1
\t\t_show_entry(_history[_history_idx])

func _make_calc_cb(cid: String) -> Callable:
\treturn func() -> void:
\t\tUIKit.clear_children(_article_box)
\t\t_article_box.add_child(UIKit.section_label("Field calculators", UIKit.C_LILAC_DARK))
\t\tvar calc := GrowLibraryCalculators.make(cid)
\t\tif calc != null:
\t\t\t_article_box.add_child(calc)

# deep nav helpers (called by main)
func open_entry(entry_id: String) -> void:
\t_show_entry(entry_id)

func open_search(query: String) -> void:
\t_search.text = query
\t_debounce.start()