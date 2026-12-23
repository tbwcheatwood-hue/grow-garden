# G.R.O.W. shared contracts (v1, schema 3)

Default region: Dallas, GA (Paulding County) — lat 33.9237, lon -84.8408, USDA zone 8a, tz America/New_York, frost 04-10/11-05, ~210 frost-free days, Cfa. Schema 3 adds journal_entries, seed_vault, custom_plants, season_history, worklist_state, plan_environment, preferences.

G.R.O.W. = **Garden Resource and Organization Workspace**. Slug: `grow-garden`.
Godot 4.8, Forward+ / Vulkan, Linux-first. One project dictionary is the only planting truth.
The UI, the 2D plan, the 3D garden, the almanac, Today and the journal read this dictionary.
They never keep an independent copy of plantings, task state or chosen dates.

Read this file before editing. File ownership is listed at the end.

## 1. Units, IDs, dates

- Geometry is stored in **metres** and **degrees**. +X east, +Z south, +Y up. North is -Z.
- Display units are `"imperial"` (default, U.S. demo) or `"metric"`. Convert only at display time.
- IDs are stable strings: `bed_*`, `hard_*`, `inst_*`, `task_*`, `watch_*`, `obs_*`, `photo_*`, `rule_*`, `plant_*`, `src_*`, `proj_*`. Never use an array index as identity.
- Date-only values are `"YYYY-MM-DD"`. Timestamps are ISO 8601 with offset, e.g. `"2027-08-15T08:30:00-05:00"`. Store `observed_at` and `observed_at_utc` (epoch seconds) for observations.
- Use `GrowDates` (`src/core/dates.gd`) for all date maths. Do not use timezone-sensitive parsing for planting dates.

## 2. GardenProject (schema 2)

```json
{
  "schema_version": 2,
  "id": "proj_sample_twincities",
  "name": "Sample Backyard — Dallas, GA",
  "is_sample": true,
  "brand": {"app": "G.R.O.W.", "subtitle": "Garden Resource and Organization Workspace"},
  "region": {"id": "dallas_ga", "label": "Dallas, GA (Paulding County)", "hardiness_zone": "8a", "latitude": 33.9237, "longitude": -84.8408, "timezone": "America/New_York", "units_default": "imperial"},
  "location": {"mode": "demo", "label": "Dallas, GA (labeled sample location)", "latitude": 33.9237, "longitude": -84.8408, "station_id": "USW00013874", "station_name": "Dallas, GA area", "station_distance_mi": 0.0, "manual_freeze_baseline": null},
  "units": "imperial",
  "planning_year": 2027,
  "beds": [{
    "id": "bed_1", "name": "Cedar Bed 1 · Kitchen", "kind": "raised_bed", "x": -3.4, "z": -2.5,
    "width_m": 2.6, "depth_m": 1.2, "height_m": 0.35, "rotation_deg": 0.0,
    "material": "cedar", "notes": "", "snap": true
  }],
  "hardscape": [{
    "id": "hard_patio", "type": "patio", "name": "Flagstone patio", "x": 3.4, "z": -3.0,
    "width_m": 2.8, "depth_m": 2.0, "height_m": 0.08, "rotation_deg": 0.0,
    "material": "flagstone", "notes": "", "snap": true
  }],
  "plant_instances": [{
    "id": "inst_...", "plant_id": "plant_tomato_early_girl", "bed_id": "bed_1",
    "x": -4.15, "z": -2.6, "planted_year": 2027, "status": "planned",
    "label": "", "added_via": "sample", "created_at": "2026-12-20T12:00:00-06:00", "updated_at": "..."
  }],
  "plant_overrides": [{"plant_id": "plant_x", "field": "spacing_in", "value": {"min": 18, "max": 24}, "note": "", "updated_at": "..."}],
  "task_states": {"task_...": {"status": "done|skipped|snoozed|open", "completed_at": "...", "snoozed_until": "YYYY-MM-DD", "chosen_start": "YYYY-MM-DD", "chosen_end": "YYYY-MM-DD", "note": "...", "updated_at": "..."}},
  "observations": [],
  "photos": [],
  "weather_cache": null,
  "provenance": [],
  "settings": {"sun_shade_modeled_only": true, "offsite_objects": "not modeled"},
  "meta": {"created_at": "...", "updated_at": "...", "app_version": "0.1.0", "original_schema": 2, "migration_notes": []}
}
```

- `beds` and `hardscape` are the movable **garden objects** (`hardscape[].type` is `path`, `patio`, `fence` or `trellis`; for fences and trellises `width_m` is the run length and `depth_m` the thickness).
- `plant_instances[].x/z` are absolute yard coordinates (not bed-local). When a bed moves, its plant instances move with it in the same transaction (store command `move_object` in `GrowCommands`).
- `plant_instances[].status`: `"planned"` (from the plan) or `"established"` (already in the ground; sample border plants use this). Preview candidates are **never** stored here until committed.
- `task_states` is the only place user task edits live. Keys are stable task IDs. A plan/weather refresh must never delete or rewrite task states, observations or plant instances.
- `plant_overrides` are user edits to plant reference data. Never overwrite the bundled pack. The library shows "User override" separately from the source record and offers Reset.
- `weather_cache`, when present, is a snapshot of the last weather response plus its fetch time. A cache is never presented as live.
- `meta.migration_notes` is a string array.

### Region and plant pack

`assets/data/region_dallas_ga.json` holds the stationary climate record:

```json
{
  "region_id": "dallas_ga", "label": "Dallas, GA (Paulding County)", "hardiness_zone": "8a",
  "station": {"id": "USW00013874", "name": "Dallas, GA area", "lat": 33.9237, "lon": -84.8408, "elevation_ft": 1050, "distance_mi": 0.0},
  "timezone": "America/New_York",
  "freeze_normals": {
    "dataset": "NOAA NCEI U.S. Climate Normals 1991–2020", "dataset_url": "...", "station_url": "...",
    "threshold_f": 32, "period": "1991-2020", "metric": "spring: probability of a later freeze; fall: probability of an earlier freeze",
    "freeze_free_days_median": 210,
    "spring": {"p10": "04-20", "p50": "04-10", "p90": "03-25"},
    "fall": {"p10": "10-20", "p50": "11-05", "p90": "11-20"},
    "provenance": {"kind": "historical_estimate", "authority": "NOAA NCEI", "url": "...", "coverage": "Dallas, GA, 1991-2020", "assumptions": ["Historical statistic, not a forecast."]}
  },
  "sources": [{"id": "src_...", "authority": "...", "title": "...", "url": "...", "kind": "growing_guide|historical_estimate|reference", "accessed": "2026-12-21", "coverage": "..."}]
}
```

`assets/data/plants_dallas_ga.json`:

```json
{
  "pack_id": "dallas_ga_v1", "region_id": "dallas_ga", "version": 1,
  "generated_at": "2026-12-21", "license": "Curated summaries with links to public sources. No third-party prose is copied.",
  "sources": [{"id": "src_umn_tomato", "authority": "University of Minnesota Extension", "title": "Growing tomatoes in home gardens", "url": "https://...", "kind": "growing_guide", "accessed": "2026-12-21"}],
  "plants": [{
    "id": "plant_tomato_early_girl", "common_name": "Tomato", "cultivar": "Early Girl", "scientific_name": "Solanum lycopersicum",
    "category": "vegetable", "lifecycle": "annual", "native_status": "introduced — not native to Minnesota",
    "suitability": {"region_id": "dallas_ga", "level": "recommended", "note": "..."},
    "mature_size": {"height_in": {"min": 48, "max": 72}, "spread_in": {"min": 24, "max": 36}, "basis": "supported indeterminate plant", "unknown": false},
    "spacing_in": {"min": 24, "max": 36, "basis": "center to center"},
    "light": ["full_sun"], "hardiness_zones": null,
    "growth": {"days_min": 50, "days_max": 65, "basis": "from_transplant", "note": "..."},
    "bloom": null,
    "harvest": {"start": "from_transplant+50", "end": "from_transplant+65", "basis": "days from transplant to first harvest", "unknown": false},
    "rules": [{
      "id": "rule_tomato_start", "kind": "start_indoors", "anchor": "calendar", "start_md": "04-01", "end_md": "04-15",
      "timing_basis": "5–6 weeks before the recommended transplant window", "method": "...", "depth_in": null, "spacing_in": null,
      "source_ids": ["src_umn_tomato"], "confidence": "medium", "limitations": "..."
    }],
    "sources": ["src_umn_tomato"], "unknowns": [], "notes": "..."
  }]
}
```

Allowed `rules[].kind`: `start_indoors`, `harden_off`, `transplant`, `direct_sow`, `succession_sow`, `harvest`, `care`, `bloom`.
Allowed `rules[].anchor`:
- `"calendar"`: use `start_md`/`end_md` as `"MM-DD"` in the planning year.
- `"last_spring_freeze"`: add `start_offset_days`/`end_offset_days` to the baseline last spring freeze date.
- `"first_fall_freeze"`: add offsets to the baseline first fall freeze date.
- `"from_chosen"`: relative to the user-chosen `transplant` or `direct_sow` date for the same plant instance (e.g. harden off = chosen transplant − 10 to − 3 days; harvest = chosen transplant + `duration_min`..`duration_max`).
- `"bloom_season"`: ornamental bloom window, `start_md`..`end_md`, declared on the rule for the planning year. The baseline date of an established or planned perennial is its bloom range, not a planting date.

`timing_basis` is required on every rule. A harvest rule whose `basis` is `from_transplant` must be calculated from the chosen or suggested transplant date, **never** from a sow date. When no transplant date exists, the engine falls back to the suggested transplant date and says so in `basis_note`. `growth.basis` uses `from_transplant`, `from_sow`, `from_emergence` or `unknown`.
`mature_size`, `spacing_in`, `bloom`, `harvest`, `hardiness_zones` can be `null` or have `unknown: true`. Use `null`, never zero or an invented value.

Required source links for this pack: NOAA NCEI U.S. Climate Normals, National Weather Service API, UMN Extension vegetable/herb/prairie guides (for presentation and Minnesota planting basis), and a source for each plant record. `bloom` for grasses must be `null`; use a separate `seedhead` field if sourced.

## 3. Derived contracts (never stored as truth)

### CalendarWindow / scheduled Task (engine output, `GrowAlmanac.build_schedule`)

```json
{
  "id": "task:inst_abc:direct_sow:2027:rule_bean_sow",
  "kind": "direct_sow", "plant_instance_id": "inst_abc", "plant_id": "plant_bean_provider", "bed_id": "bed_2",
  "title": "Direct sow Provider bush bean in Cedar Bed 2 · Greens", "what": "...", "where": "...", "why": "...",
  "suggested_start": "2027-05-25", "suggested_end": "2027-06-08",
  "chosen_start": "2027-05-25", "chosen_end": "2027-06-08",
  "actual_date": null, "status": "open",
  "window_kind": "suggested|chosen", "user_edited": false,
  "timing_basis": "after last spring frost (historical baseline May 20) and warm soil", "rule_id": "rule_bean_sow",
  "evidence_kind": "growing_guide", "evidence_label": "Growing guide",
  "provenance": [{"kind": "growing_guide", "authority": "UMN Extension", "url": "...", "coverage": "Minnesota", "assumptions": []}],
  "confidence": "medium", "limitations": "...", "editable": true, "is_watch": false
}
```

- `suggested_*` come from rules. `chosen_*` equal the user's edit from `task_states[task_id]` when present, else the suggested dates. `actual_date` is derived from observations and is never written into the task state.
- `status`: `open`, `done`, `skipped`, `snoozed` (a snooze past `snoozed_until` reads as `open`).
- Task IDs are deterministic: `task:<instance_id>:<kind>:<planning_year>:<rule_id>` (add `:s<n>` only for numbered successions of the same rule, with unique dates).
- Weather watch IDs: `watch:weather:<type>:<valid_date>:<location_key>`. Bloom gap IDs: `watch:bloom_gap:<bed_id>:<year>:<gap_start_md>`. These are not stored in `task_states`.

### WeatherSnapshot (see `GrowWeather`)

```json
{
  "state": "live|cached|stale|unavailable|sample", "source": "nws|sample|none", "is_live": false,
  "scenario": "live|sample|cold_snap|stale|unavailable",
  "label": "National Weather Service forecast", "location_key": "dallas_ga",
  "fetched_at": "2026-12-21T02:10:00Z", "issued_at": "2026-12-21T01:57:05+00:00",
  "valid_from": "...", "valid_until": "...", "age_minutes": 12, "stale_after_minutes": 120,
  "periods": [{"number": 2, "name": "Monday", "start_time": "...", "end_time": "...", "is_daytime": true, "temp_f": 39, "temp_unit": "F", "precip_prob_pct": 2, "wind": "0 to 15 mph", "short_forecast": "Mostly Cloudy", "detailed_forecast": "..."}],
  "alerts": [{"id": "...", "event": "Frost Advisory", "severity": "Moderate", "headline": "...", "onset": "...", "expires": "..."}],
  "min_low_f": 25, "next_frost": {"date": "2027-08-19", "low_f": 34, "period_name": "Thursday Night"},
  "units": "F", "provenance": {"kind": "forecast", "authority": "NOAA National Weather Service", "url": "https://api.weather.gov/...", "coverage": "point 33.9237,-84.8408", "issued_at": "...", "fetched_at": "...", "assumptions": ["Forecast, not an observation."]},
  "error": ""
}
```

- Fresh NWS responses → `live`. A cached response younger than 120 minutes → `cached` (still shows issue time). Older → `stale`. No response and no cache → `sample` with scenario `sample` (label **"Offline sample — not a forecast"**) or `unavailable` when the user selects that scenario.
- `GROW_OFFLINE=1` must prevent all network calls. `GROW_WEATHER_SCENARIO=sample|cold_snap|unavailable` forces a labeled scenario for tests and demos. No path may label sample data as live.
- Cold-snap scenario changes only the forecast snapshot; it never touches the project.

### Observation (`project.observations[]`)

```json
{
  "id": "obs_...", "kind": "sow|transplant|first_bloom|harvest|frost|soil|note",
  "garden_object_id": "bed_2", "plant_instance_id": "inst_abc", "plant_id": "plant_bean_provider",
  "linked_label": "Provider bush bean · Cedar Bed 2 · Greens (snapshot at entry time)",
  "observed_at": "2027-06-02T08:15:00-05:00", "observed_at_utc": 1812345678,
  "original_value": {"number": 62, "text": "", "low": 34}, "original_unit": "F|in|cm|%|count|none",
  "note": "First blossom opened on the south side.", "photo_ids": ["photo_..."],
  "created_at": "...", "updated_at": "...", "supersedes": null, "superseded_by": null
}
```

- Observation kinds map to task actual dates: `sow` → `direct_sow`/`start_indoors`/`succession_sow`; `transplant` → `transplant`; `harvest` → `harvest`. `first_bloom`, `frost`, `soil`, `note` never complete a task.
- Corrections are new/edited entries that keep `observed_at` and `original_unit`; an edit that changes linked history records `supersedes`/`superseded_by` without rewriting unrelated observations.
- `project.photos[]`: `{"id": "photo_...", "observation_id": "obs_...", "filename": "photo_....jpg", "original_filename": "front-border.jpg", "mime": "image/jpeg", "bytes": 12345, "width": 800, "height": 600, "added_at": "..."}`. Files live under `user://photos/<project_id>/<filename>`. Missing files are reported, never silently removed.

### Bloom gap (engine output)

```json
{
  "id": "watch:bloom_gap:border_front:2027:08-20", "bed_id": "border_front", "bed_name": "Pollinator border · Front",
  "year": 2027, "start_date": "2027-08-20", "end_date": "2027-09-15",
  "coverage_pct": 0.0, "blooming_count": 0, "total_instances": 8, "threshold_pct": 15.0,
  "title": "Front border has a modeled late-summer bloom gap",
  "detail": "No planting in this border has a modeled bloom window between Aug 20 and Sep 15, 2027.",
  "evidence_kind": "model", "evidence_label": "Model estimate",
  "candidates": ["plant_smooth_blue_aster", "plant_meadow_blazing_star"],
  "limitations": "Based on reviewed bloom windows for this region, not on a site survey. A living garden can differ.",
  "target_date": "2027-08-16", "target_screen": "studio"
}
```

Threshold: a bed with at least 4 plant instances and bloom coverage below 15% during Aug 20–Sep 15 is flagged. Coverage = share of in-ground instances whose modeled bloom range overlaps the window, weighted by approximate mature spread area (blooming spread area / total planted spread area). Grasses have no bloom window and count as non-blooming. Candidate list: region `recommended` or `suitable` perennials whose bloom overlaps at least 50% of the gap and whose spacing fits an open slot.

### Today output (`GrowAlmanac.build_today`)

```
{
  "date": "2027-08-15", "weekday": "Sunday", "weather_state": "sample",
  "columns": {
    "do_today": [Card...], "watch_this_week": [Card...], "plan_ahead": [Card...]
  }
}
```

A Card:

```json
{
  "id": "card:...", "column": "do_today|watch_this_week|plan_ahead", "title": "Check the soil in Cedar Bed 2 · Greens before sowing beans",
  "what": "...", "where": "Cedar Bed 2 · Greens", "when_label": "Today · Sun, Aug 15", "start_date": "2027-08-15", "end_date": "2027-08-15",
  "why": "...", "evidence_kind": "user_plan|growing_guide|forecast|historical_estimate|model|observation",
  "evidence_label": "User plan", "evidence_detail": "Suggested window...", "issued_at": "", "age_label": "",
  "status": "open|done|skipped|snoozed|info", "task_id": "task:...", "fixed": false,
  "actions": ["complete", "skip", "snooze", "edit"], "primary_action": "open",
  "target": {"screen": "almanac|studio|journal", "object_id": "inst_abc", "date": "2027-08-16", "mode": "week"}
}
```

- `do_today`: concrete tasks whose chosen window includes today, plus overdue/urgent items, at most 3 cards. Missing soil readings create a "Check soil" card only when a soil-dependent task is near; the reading is never assumed to be 0 or 72°F.
- `watch_this_week`: weather-driven cards (frost when a forecast low is ≤ 36°F, heat when a daytime high is ≥ 90°F, official alerts) and short-term checks. `fixed: true`, no complete action (snooze/skip allowed). Each shows forecast issue time / age or the sample/unavailable label.
- `plan_ahead`: upcoming chosen tasks (next 21 days and edited dates), bloom gaps for the garden, and seasonal planning notes. At most 4 cards.
- Completing/skipping/snoozing goes through `Grow.set_task_state(task_id, {...})`; the card ID must not change.

## 4. Store (`Grow`, autoload `src/core/store.gd`)

Signals: `project_changed(reason: String)`, `selection_changed(id: String)`, `cursor_changed(cursor: Dictionary)`, `screen_changed(screen: String)`, `units_changed(units: String)`, `prefs_changed`, `toast_requested(kind: String, text: String)`.

Public state:
- `project: Dictionary`, `project_path: String`, `dirty: bool`, `pack: Dictionary`, `region: Dictionary`
- `screen: String` (`"today"`, `"almanac"`, `"studio"`, `"journal"`)
- `selected_id: String`, `selected_kind: String` (`bed|hardscape|plant_instance|task|none`)
- `cursor: Dictionary` = `{"date": "YYYY-MM-DD", "source": "today|scrub|card|almanac", "year": 2027}`
- `units: String`, `prefs: Dictionary` (`theme_id`, `reduce_motion`, `quality`: `planning|showcase`, `traditions`, `plan_mode`: `2d|3d`, `last_viewpoint`, `last_screen`, `last_project`, `display_units`)
- `today: String` (from `GrowDates.today_iso()`)
- `preview_instances: Array` (transient A/B previews; never saved)

Methods (exact names used by UI):
- `open_sample() -> bool`, `open_project_path(path) -> Dictionary`, `save_project() -> Dictionary`, `save_project_as(path) -> Dictionary`, `reload_project() -> void`
- `commit(label: String, mutator: Callable, opts: Dictionary = {}) -> Dictionary` — full-project snapshot, mutator, update meta, push undo, clear redo, mark dirty, emit `project_changed("commit")`, autosave. Returns `{"ok": bool, "message": String}`. `opts` may include `"autosave": false`, `"validate": Callable`.
- `execute(commands: Array, label: String, opts: Dictionary = {}) -> Dictionary` — applies `GrowCommands.apply` and delegates to commit.
- `undo() -> bool`, `redo() -> bool`, `can_undo() -> bool`, `can_redo() -> bool`
- `set_screen(screen: String)`, `set_selection(id: String, kind: String = "") -> bool` (returns false and emits toast when the linked object is missing), `clear_selection()`, `set_cursor(date: String, source: String = "scrub")`, `set_units(units: String)`, `set_pref(key: String, value)`, `set_weather_cache(snapshot: Dictionary)`
- `open_object(id: String, date: String = "", screen: String = "studio") -> bool` — shared jump for cards. If the target is missing, it explains what is missing and does not jump to an unrelated object.
- `set_task_state(task_id: String, patch: Dictionary) -> Dictionary`, `edit_task_dates(task_id: String, start: String, end: String, note: String = "") -> Dictionary`, `clear_task_edit(task_id: String) -> Dictionary`
- `add_observation(observation: Dictionary) -> Dictionary`, `update_observation(id: String, patch: Dictionary) -> Dictionary`, `delete_observation(id: String) -> Dictionary`
- `add_photo_to_observation(observation_id: String, source_path: String) -> Dictionary` (copies into `user://photos/<project_id>/`, refuses missing/corrupt files, registers metadata), `remove_photo(photo_id: String) -> Dictionary`
- `set_plant_override(plant_id: String, field: String, value, note: String = "") -> void`, `clear_plant_override(plant_id: String, field: String) -> void`
- `commit_bloom_candidate(bed_id: String, plant_id: String, x: float, z: float, year: int) -> Dictionary` — adds **one** plant instance and nothing else; guard against double-commit; clears previews; returns `{ok, instance_id, task_ids}`.
- `set_preview_instances(list: Array) -> void`, `clear_preview_instances() -> void`
- `season_year() -> int`, `show_toast(kind, text)`, `pack_plant(plant_id) -> Dictionary` (applies user overrides for display in a copy), `pack_plants() -> Array`, `diagnostics() -> Dictionary`

## 5. Calendar engine (`GrowAlmanac`, `src/core/almanac.gd`, agent 2)

Static functions:
- `load_pack() -> Dictionary`, `load_region() -> Dictionary`
- `baseline_freeze_dates(project, region, year) -> Dictionary` = `{"spring": "YYYY-MM-DD", "fall": "YYYY-MM-DD", "source": "manual_baseline|historical_estimate", "provenance": {...}}`. Manual baseline in `project.location.manual_freeze_baseline` (`{"last_spring": "MM-DD", "first_fall": "MM-DD", "note": "..."}`) overrides the station median for this project and is labeled `manual_baseline`.
- `build_schedule(project, pack, year) -> Array` (Task, sorted by chosen_start then ID)
- `bloom_windows(project, pack, year) -> Array` = `[{"plant_instance_id","plant_id","bed_id","start_date","end_date","label","evidence_kind":"growing_guide|model","provenance":[...]}]`
- `find_bloom_gaps(project, pack, year) -> Array`
- `bloom_candidates_for_gap(project, pack, gap) -> Array[Dictionary]`
- `bloom_coverage(project, pack, bed_id, start_date, end_date, extra_instances: Array = []) -> Dictionary` = `{"coverage_pct", "blooming_count", "total_instances", "blooming": [ids]}` (extra_instances are transient previews for A/B comparison)
- `almanac_items(project, pack, year, filters: Dictionary = {}) -> Array` (planting + bloom + care windows; filters: `bed_id`, `plant_id`, `category` `edible|flower`, `kind`, `task_type`)
- `build_today(project, pack, weather: Dictionary, today: String, options: Dictionary = {}) -> Dictionary`
- `weekly_worklist(project, pack, weather: Dictionary, week_start: String, filters: Dictionary = {}) -> Dictionary` = `{"title","week_start","week_end","region_label","units","generated_at","items":[...],"weather":{...},"notes":[...]}` (printable; no invented data; includes forecast label/time if used)
- `find_observations(project, instance_id, kind, year = 0) -> Array`
- `moon_phase(date: String) -> Dictionary` = `{"phase","illumination","age_days","is_approx": true,"note"}`; `tradition_note(date: String) -> Dictionary` = `{"label","text","is_tradition": true,"disclaimer"}`. Traditions never change windows, status or alerts.
- `compare_plan_vs_observed(project, pack, year = 0) -> Dictionary` — provides within/across-season comparisons only when there are enough comparable records; wording must not claim causes.

`GrowWorklist` (`src/core/worklist.gd`, agent 2) may hold Today/worklist helpers, but `GrowAlmanac` must expose the functions above.

## 6. Weather (`GrowWeather` static + `WeatherService` autoload, agent 3)

- `GrowWeather.parse_nws_forecast(json, raw_text, fetched_at) -> Dictionary`
- `GrowWeather.parse_nws_alerts(json, fetched_at) -> Array`
- `GrowWeather.merge_snapshot(forecast, alerts, fetched_at, today) -> Dictionary`
- `GrowWeather.classify_age(snapshot, now_utc) -> String` (`live|cached|stale`), `age_minutes(snapshot, now_utc) -> int`
- `GrowWeather.sample_snapshot(location, today, scenario = "sample") -> Dictionary` (scenarios: `sample`, `cold_snap`, `stale`, `unavailable`)
- `GrowWeather.cold_watch(weather, today) -> Dictionary` = `{"has": bool, "kind": "frost|heat|alert|none", "date": "YYYY-MM-DD", "low_f": int, "high_f": int, "title": "...", "detail": "...", "issued_at": "...", "age_label": "..."}`
- `WeatherService` (autoload): `snapshot: Dictionary`, signal `snapshot_changed(snapshot)`, `loading: bool`; `refresh(force := false) -> void`, `load_cached(location) -> void`, `apply_scenario(name: String) -> Dictionary`, `restore_live_scenario() -> void`, `set_snapshot(snapshot: Dictionary) -> void`.
- `WeatherService.refresh` uses the NWS points → forecast → active alerts endpoints. Grid for the sample location is resolved at runtime via /points (Dallas, GA). No API key. Set a User-Agent header. Timeouts are short (≤ 8 s). `GROW_OFFLINE=1` skips network entirely.
- The service writes fresh snapshots to `Grow.set_weather_cache(snapshot)`; it never writes task states, observations or plant instances.

## 7. UI views (agents 4–6)

Each screen is a `Control` script built in code, instantiated by `src/ui/main.gd`:
- `src/ui/today_view.gd` (`class_name GrowTodayView`), `src/ui/almanac_view.gd` (`GrowAlmanacView`) — agent 4.
- `src/ui/studio_view.gd` (`GrowStudioView`) — agent 5. Uses `src/plan/plan_editor.gd` (agent 1) and `src/scene/garden_scene.gd` (agent 5).
- `src/ui/journal_view.gd` (`GrowJournalView`), `src/ui/library_view.gd` (`GrowLibraryView`) — agent 6.
- `src/ui/main.gd` owns the top bar, tab switching, toasts, global shortcuts, print/export preview overlay. Views expose `refresh()` and are refreshed on `project_changed`, `selection_changed`, `cursor_changed`.

App palette and helpers: use `GrowUIKit` (`src/ui/uikit.gd`): `C_INK`, `C_INK_SOFT`, `C_FOREST`, `C_FOREST_2`, `C_PAPER`, `C_CARD`, `C_LINE`, `C_LILAC`, `C_LILAC_DARK`, `C_CEDAR`, `C_AMBER`, `C_SAGE`, `C_ERROR`; `label`, `wrapped_label`, `button`, `compact_button`, `panel`, `tag`, `hbox`, `vbox`, `spacer`, `divider`, `slider_style`, `full_rect`, `field`. All buttons keep keyboard focus and a visible focus ring.

## 8. File ownership (do not edit files outside your list)

- **Lead:** `project.godot`, `src/core/schema.gd`, `src/core/dates.gd`, `src/core/store.gd`, `src/core/sample_project.gd`, `src/ui/uikit.gd`, `src/ui/main.gd`, `src/ui/main.tscn`, `projects/sample-backyard.grow.json`, `docs/CONTRACTS.md`, `README.md`, `CREDITS.md`, `scripts/*` (integration, screenshots, profile, packaging), `packaging/linux/*`, `assets/icons/*`.
- **Agent 1 (Plan & Project Safety):** `src/core/commands.gd`, `src/core/project_io.gd`, `src/plan/plan_editor.gd`, `tests/test_project_io.gd`, `tests/test_plan_editor.gd`, `tests/fixtures/legacy_*.json` (do not edit `store.gd`; report needed changes).
- **Agent 2 (Plant Data & Almanac):** `assets/data/plants_dallas_ga.json`, `assets/data/region_dallas_ga.json`, `src/core/almanac.gd`, `src/core/worklist.gd`, `tests/test_almanac.gd`, `tests/test_worklist.gd`, `tests/fixtures/almanac_*.json`.
- **Agent 3 (Weather):** `src/core/weather.gd`, `src/core/weather_service.gd`, `assets/data/weather_*.json`, `tests/test_weather.gd`.
- **Agent 4 (Today & Almanac UX):** `src/ui/today_view.gd`, `src/ui/almanac_view.gd`, `tests/test_today_ui.gd`, `tests/test_almanac_ui.gd`.
- **Agent 5 (3D & Studio):** `src/scene/*.gd`, `src/ui/studio_view.gd`, `tests/test_scene_model.gd`, `tests/test_studio_logic.gd`.
- **Agent 6 (Journal & Library):** `src/core/journal.gd`, `src/core/exports.gd`, `src/ui/journal_view.gd`, `src/ui/library_view.gd`, `tests/test_journal.gd`, `tests/test_library.gd`.
- **Agent 7 (QA & packaging, later):** `tests/test_integration.gd`, `tests/fixtures/integration_*.json`, `scripts/qa_*`, `packaging/linux/desktop` validation tooling. Does not edit app source; reports defects to the lead.

Tests are `RefCounted` scripts with `func run(report: Callable) -> void`, calling `report.call("name", condition, "detail")`. Run all with `scripts/smoke_test.sh`.

## 9. Schema 3 additions (foundation)

New top-level fields on GardenProject (all default safely on migration from v1/v2):

- `journal_entries[]`: `{id, date_iso, bed_id, planting_id, category, notes, harvest_weight_g, germination_pct, photo_paths[], weather_snapshot{}}`. `category` in `observation|harvest|germination|pest_disease|amendment`.
- `seed_vault[]`: `{id, plant_id, cultivar_name, brand, pack_year, quantity_remaining, unit, viability_override_pct, notes}`.
- `custom_plants[]`: full plant profile objects matching the catalog schema.
- `season_history[]`: `{year, bed_id, plant_id, botanical_family, planted_start, planted_end}` for 3-year rotation tracking.
- `worklist_state{}`: `{completed_ids{}, snoozed_until{}, custom_tasks[]}`.
- `plan_environment{}`: `{north_angle_deg, shade_obstacles[{id,label,type,polygon_ft,height_ft}], drip_zones[{id,name,emitter_gph,emitter_count,bed_ids[]}]}`.
- `preferences{}`: `{theme_id (dark|daylight), units (imperial|metric)}`.

Store signals added: `journal_changed`, `seed_vault_changed`, `custom_plants_changed`, `worklist_changed`, `plan_environment_changed`, `theme_changed`.

Commands added: `add_journal_entry`, `update_journal_entry`, `delete_journal_entry`, `add_seed_vault_item`, `add_custom_plant`, `add_season_history`, `set_worklist_state`, `set_plan_environment`, `set_theme`.

Atomic save semantics (temp → flush → read-back → rename with .bak) are unchanged. Schema 3 files validate; schema 1/2 migrate in memory with defaults; unknown fields are preserved.

## 10. AI integration (LM Studio)

- Config lives only in `user://ai_config.json` (see `src/core/ai_config.gd`). Never serialize tokens, hosts or chat into `.grow.json`.
- Endpoints: LM Studio native `/api/v1/models`, `/api/v1/models/load`, `/api/v1/models/unload`, `/api/v1/chat`; fallback `/api/v0/models`, then `/v1/models` and `/v1/chat/completions`.
- AIService (`src/core/ai_service.gd`) streams via HTTPClient with SSE parsing; structured output uses `/v1/chat/completions` with `response_format` json_schema.
- Action validators in `src/core/ai_actions.gd`: bed_layout_proposal, journal_quick_log, vision_triage. All LLM output is validated before mutation; mutations go through `Grow.execute`/commands.

## 11. Library (offline reference)

- Library is a separate top-level tab from Journal and Almanac. Almanac = when, Journal = your records, Library = how & why.
- Data lives in modular packs under `assets/data/library/` with `library_manifest.json` index. Lazy-loaded; never parsed at boot.
- Schema: `src/core/library_schema.gd` (`GrowLibrarySchema`). Entry fields: id, category (10 domains), subcategory, title, subtitle, scientific_name, aliases, summary, tags, symptoms, usda_zones, seasons, scale, evidence_tier, quick_specs, sections, actionable_steps, warnings, related_ids, linked_plant_ids, calculator_id, sources.
- DB: `src/core/library_db.gd` (`GrowLibraryDB`). Inverted search index (title/aliases/symptoms/tags/summary/sections). Faceted filters: query, category, subcategory, scale, season, match_active_zone, bookmarked_only, evidence_tier. Symptom diagnostic lookup. `search_for_ai_context(query, limit, max_chars)`.
- User data (bookmarks, recent, notes, pins) persists in `user://library_user_data.json` (global across projects).
- Cross-links (related_ids, linked_plant_ids) must resolve to real entry IDs (validated by `scripts/validate_library.gd`).
