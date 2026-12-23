# G.R.O.W. — working notes

Godot 4.8 Forward+ Vulkan at /snap/bin/godot-4. Owner is the main agent (Buffy).

## Run order

scripts/smoke_test.sh uses a disposable XDG_DATA_HOME.

## Ownership (non-overlapping)

- Lead: project.godot, src/core/schema.gd, src/core/dates.gd, src/core/store.gd, src/ui/uikit.gd,
  src/ui/main.gd, src/ui/main.tscn, scripts/launcher, packaging/linux/grow-garden.desktop,
  README.md, project bundle import, scripts/export_sample.gd.
- Agent 1 (Plan & Project Safety): src/core/commands.gd, src/core/project_io.gd, src/plan/plan_editor.gd,
  tests/test_project_io.gd, tests/test_plan_editor.gd, tests/fixtures/legacy_*.json.
- Agent 2 (Plant Data & Almanac): assets/data/region_mn_twin_cities.json, assets/data/plants_mn_twin_cities.json,
  src/core/almanac.gd, src/core/worklist.gd, tests/test_almanac.gd, tests/test_worklist.gd,
  tests/fixtures/almanac_*.json.
- Agent 3 (Weather): src/core/weather.gd, src/core/weather_service.gd, assets/data/weather_*.json,
  tests/test_weather.gd.
- Agent 4 (Today & Almanac UX): src/ui/today_view.gd, src/ui/almanac_view.gd.
- Agent 5 (3D & Studio): src/scene/*.gd, src/ui/studio_view.gd.
- Agent 6 (Journal & Library): src/core/journal.gd, src/core/exports.gd, src/ui/journal_view.gd,
  src/ui/library_view.gd.
- Agent 7 (QA & packaging later): tests/test_integration.gd, scripts/qa_*, packaging validation.

Do not touch files outside your ownership. Report needed store changes to the lead.

## Known machine state

Default region (verified 2026-12-22): Dallas, GA (Paulding County) — lat 33.9237, lon -84.8408, USDA zone 8a, tz America/New_York, frost 04-10/11-05, ~210-day frost-free, Cfa. Region packs under assets/data/region_*.json.
Plant pack ids must match sample_project.gd exactly. Bloom gap window for 2027 is 2027-08-25..2027-09-20,
target date 2027-08-23, target screen studio.
