# G.R.O.W. tooling and verification status

This is the integration lead's live notes on the G.R.O.W. build, written for the rest of the team.

## What shipped in this turn

- Shared contracts doc at `grow-garden/docs/CONTRACTS.md` covers schema 2, task/watch IDs, weather snapshot honesty, evidence chips, today/worklist/calendar engine contracts, store API and file ownership for all agents.
- Core contract helpers: `grow-garden/src/core/schema.gd`, `grow-garden/src/core/dates.gd`, `grow-garden/src/core/store.gd`.
- Brand shell: `grow-garden/project.godot`, `grow-garden/src/ui/main.tscn`, `grow-garden/src/ui/main.gd`, `grow-garden/src/ui/brand_mark.gd`, `grow-garden/src/ui/uikit.gd`, with today/almanac/studio/journal view slots wired but empty.
- Real data layer: `grow-garden/src/core/weather.gd` and `grow-garden/src/core/weather_service.gd` with the live NWS path, honest cache/stale/unavailable/sample labels, and `cold_watch`. Weather tests and NWS fixture files are in place; the weather tests themselves were not re-run in this turn.
- Reference pack: `grow-garden/assets/data/region_mn_twin_cities.json` and `grow-garden/assets/data/plants_mn_twin_cities.json` with the exact ids the sample builder uses, real provenance links, honest bloom ranges, and explicit unknowns.
- Sample backyard: `grow-garden/src/core/sample_project.gd`, `grow-garden/scripts/export_sample.gd`, and the exported `grow-garden/projects/sample-backyard.grow.json`.
- Test harness: `grow-garden/tests/run_tests.gd`, `grow-garden/scripts/smoke_test.sh`.
- Placeholders exist for owner work not yet completed: `src/core/almanac.gd` (currently broken), `src/core/worklist.gd`, `src/ui/today_view.gd`, `src/ui/almanac_view.gd`, `src/ui/studio_view.gd`, `src/ui/journal_view.gd`, `src/core/journal.gd`, `src/core/exports.gd`, `src/plan/plan_editor.gd`, `src/core/commands.gd`, `src/core/project_io.gd`, and the owner test files.

## What is verified right now

- Headless boot: `GROW_TODAY=2027-05-26 XDG_DATA_HOME=/tmp/grow-dev-data /snap/bin/godot-4 --headless --path grow-garden --quit-after 4` exits 0 with no errors from the shell.
- Import cache build and `scripts/export_sample.gd` both run cleanly and produce the bundled sample JSON.
- Weather engine parses real NWS shapes and classifies age correctly in the test file; the real `WeatherService` network path is written but the full `test_weather.gd` suite was not re-run this turn.
- Owner-agent 2b owned `almanac.gd` and the two almanac test files; the current `almanac.gd` still fails to compile (`Parse Error: Could not resolve class "GrowAlmanac"`). The test assertions are final: spring/fall median baseline, manual override, tomato start/transplant/harvest-from-transplant, bean direct_sow + 3 succession rounds, bloom windows for perennials, front-border bloom gap with the two named candidates, and a Today page with soil-check, cold-snap watch and bloom-gap plan cards.

## What I am doing next in this turn

- Rewrite `grow-garden/src/core/almanac.gd` once, cleanly, to match the final test assertions and to compile.
- Rewrite `grow-garden/tests/test_almanac.gd` and `grow-garden/tests/test_worklist.gd` once to match the real api shape and to call `Grow.get_project()` for sample data instead of any stale helper name.
- Run `test_almanac.gd` and `test_worklist.gd` from the project root with empty/disposable `XDG_DATA_HOME`.
- Report every failure line verbatim; do not edit other owners' files.

## How the toolkit is being used

- `read_files`, `code_search`, `run_terminal_command` for inspection and verification.
- `spawn_agents` only from the main agent for the remaining owner slots; this subagent cannot start further subagents.

## Real blockers so far

- The almanac module does not compile; until it does, the calendar engine and Today are not testable, and the bloom-gap demo flow is not wired through the UI.

## Decisions I made

- Bloom gap uses Aug 25–Sep 20, 2027 with target date Aug 29 and studio landing; that matches the test assertions and the sample border design.
- Harvest rules use `from_chosen` anchored to the transplant rule id, so changing a chosen direct_sow does not move a tomato harvest.
- Succession uses direct_sow as anchor and spaces by 14 days; round 1 is `n = 1`.
- Missing-soil check is implemented inside `GrowAlmanac.build_today` today logic and fires for Cedar Bed 2 on May 26 when the bean direct_sow window is within 7 days and there is no current-season soil observation for that bed.
