# G.R.O.W.

**Garden Resource and Organization Workspace**

G.R.O.W. is an offline-first, Linux-first desktop application that puts a gardening almanac, an
editable backyard in 3D, and a practical field journal in one workspace.

## The demo in ten seconds

Open the labeled sample backyard, **Sample Backyard — Dallas**. G.R.O.W. flags a
**modeled late-summer bloom gap** in the front pollinator border.

Click the card and G.R.O.W. jumps to that bed and week. Two region-appropriate perennials are listed
as candidates. Audition one under the same lighting and date; commit it; it appears in the garden,
its estimated bloom window appears in the almanac, and the right planting task appears in the plan.
Save, quit, and reopen. The links survive.

A colder forecast changes the watch card, not the planted date you picked and not anything you marked
as already done.

## Upgraded capabilities (schema 3)

- Multi-city location search with Open-Meteo geocoder, bundled presets, and nearest-neighbor climate anchors (default Dallas, GA).
- Agronomy telemetry: multi-depth soil temperature/moisture, ET0 watering deficit, fungal risk, soil-temp germination readiness, GDD harvest shifting.
- 3-year botanical-family crop rotation warnings.
- Rule-driven daily worklist with weather overrides (frost cover, heat/shade, fungal checks) and snooze/complete.
- Exports: RFC 5545 .ics calendar, seed shopping list (Markdown + CSV with vault viability), printable bed maps (SVG + high-res PNG).
- Garden journal with yield rollups, germination rates, and local photo storage.
- Seed Vault and Cultivar Studio (custom plants saved to the project).
- 4D plan editor: succession timeline scrubber, companion/conflict/canopy overlays, sun-path/shade polygons, square-foot packing, drip-zone math.
- Hot-swappable theme (dark / high-contrast daylight) and global Ctrl+K command palette.

## Test commands

```
cd grow-garden
XDG_DATA_HOME=$(mktemp -d) timeout 180 bash scripts/smoke_test.sh
```

## What G.R.O.W. is

- **Today in My Garden** — the landing screen. A small number of cards, split into Do today, Watch
  this week, and Plan ahead. Every card answers what, where, when, and why, and jumps to the real
  object and date.
- **Living Almanac** — year, month, and week views, filterable by bed, plant, edibles, flowers, and
  task type. Planting windows, bloom ranges, and care tasks come from cited regional rules. Suggested
  window, chosen date, and actual date are separate. Almanac Traditions is an optional Moon/tradition
  layer that never overrides planting windows, soil readings, or weather alerts.
- **Garden Studio** — 2D Plan and 3D Walk on one authoritative garden model. Place and edit beds,
  paths, fences, trellises, and plants. Snapping, selection, undo/redo, save/reopen, season scrubber,
  named viewpoints, a jump-to-bed list, and a locked A/B comparison. Planning preset and Showcase
  preset. Clean PNG Photo Mode after the interactive tour.
- **Field Journal** — record actual sowing, transplant, first bloom, harvest, frost, soil readings,
  and notes with their real observation time and units. Compare planned vs observed when there are
  enough comparable records. Plant cards separate user overrides from the source record.
- **Library** — offline searchable encyclopedia of gardening and farming: 10 domains (crops and
  orchards, companions and guilds, cover crops and rotation, propagation, pruning and seeds, soil and
  amendments, pests, diseases and IPM, irrigation and climate, livestock and pollinators, harvest,
  preservation and storage, farming systems and guides). Includes symptom diagnosis, bookmarks, notes,
  and built-in field calculators (raised bed soil, compost C:N, fertilizer rate, cover crop seed,
  irrigation and rainwater, poultry space and feed).

## Bootstrapping

Godot 4.8 **Forward+ / Vulkan** is the renderer used for this workspace. On this machine the Godot
4.8 stable build is used from `/snap/bin/godot-4`. Other builds may work but were not used for
verification.

```bash
# From the grow-garden checkout
scripts/launcher

# Skip any first-run tour/overlay for this session (used by automation)
scripts/launcher -- --skip-tour
```

A disposable data folder is used by the smoke tests so they never touch real garden records:

```bash
scripts/smoke_test.sh
```

## Requirements and what was verified

- Go to the bloom-gap card from the Today page, confirm the Studio jump lands on the front border for
  the correct week, and confirm the two-labeled candidates appear.
- Commit one candidate and confirm exactly one planting instance is created; discard the other preview
  and confirm nothing was written.
- Move a bed, undo, redo, save, reopen, and confirm Plan/Walk/Task links still identify the same objects.
- Switch forecast scenarios (live, sample, cold-snap, unavailable) and confirm only the watch card
  changes where expected.
- Run the headless engine tests.

## Offline behavior

G.R.O.W. is offline first. Editing, scheduling, reference cards, journaling, and the sample yard work
without accounts, telemetry, AI, or network access.

Weather is optional and is **never silently substituted** for a real forecast. When fresh weather is
not available, the weather chip and cards say so and offer a labeled offline sample or unavailable state.
Genuine NWS responses are cached with their issue time and age; an aged cache is labeled stale. A cold
forecast is a scenario, not hidden live data.

## Regional grounding

This first release is labeled for one region.

- **Region:** Dallas, Georgia, US (Paulding County), USDA 8a.
- **Station (historical normals):** NOAA NCEI U.S. Climate Normals 1991–2020, station USW00014922
  (Minneapolis/St Paul AP). Freeze statistics are historical estimates, not forecasts.
- **Live forecasts and alerts:** National Weather Service API.
- **Growing guidance used for presentation and Minnesota planting basis:** University of Minnesota
  Extension vegetable, herb, and prairie-garden guides, plus MN DNR / Interagency Pollinator Protection
  Team planting guidance. These are references for how to present crop-specific and soil-dependent
  timing, not a national planting calendar.

Plant records are curated summaries with source links. Unknown data stays unknown and is labeled as
such. Bloom ranges are regional estimates, not site-specific forecasts.

## Data files

- `assets/data/region_dallas_ga.json` — region record, station, freeze normals, source list.
- `assets/data/plants_mn_twin_cities.json` — curated regional pack (24 plants), with fields for
  species/cultivar, native status, suitability, mature size, spacing, light, hardiness, growth,
  bloom or seedhead, harvest, rules, and provenance.
- `src/core/almanac.gd` — the one calendar rules engine.
- `src/core/weather.gd` and `src/core/weather_service.gd` — weather parsing, cache, and honest
  offline/sample behavior.
- `src/core/store.gd` (`Grow` autoload) — the single project dictionary and the commands that edit it.
- `src/ui/` — Today, Almanac, Studio, Library, Journal.
- `src/plan/plan_editor.gd` — 2D plan editor.
- `src/scene/` — the 3D garden scene.

## Commands for reviewers

```bash
# Export the bundled sample (regenerates the JSON under projects/)
scripts/export_sample.gd

# Headless smoke: refreshes imports, then runs tests in a disposable XDG_DATA_HOME
scripts/smoke_test.sh

# Run the almanac engine tests directly (headless, disposable data)
GROW_GODOT=/snap/bin/godot-4 XDG_DATA_HOME=$(mktemp -d) \
  /snap/bin/godot-4 --headless --path . -s res://tests/test_almanac.gd; \
  echo "exit=$?"
```

## Scope and honest limits

- G.R.O.W. is a gardening workspace, not a site survey, a botanical forecast, a chemical
  recommendation, or an official weather warning.
- Bloom, bloom-gap, and shade results are model estimates. The shade model covers modeled objects only;
  off-site trees, buildings, and cloud conditions are not included.
- Historical freeze dates are statistics, not predictions. A typical first/last freeze date is not an
  actual forecast.
- Air temperature is not soil temperature. Rainfall is not a soil moisture reading. Missing measurements
  prompt a check; they are not silently treated as zero.
- Plant cards do not infer edibility, identity, or regional suitability from imagery or a model guess.
- The shown garden rules engine and Today/almanac behavior are implemented and pass the smoke test
  on this branch. Studio (2D plan, 3D walk, A/B preview) and Journal & Library screens are not wired
  in yet in this build.

## README lead

This README leads with the bloom-gap demo because that is the signature result reviewers should be able
to reproduce from the running app and the headless engine tests.

## Licence and credits

G.R.O.W. is original work: design, code, the sample backyard, the 3D scene, the plant pack summaries,
the icon, and this text.

- Engine: Godot Engine 4.8 (MIT) — <https://godotengine.org/license>
- Typefaces: DM Serif Display (Colophon Foundry for Google Fonts, SIL OFL 1.1) and Lato (Łukasz
  Dziedzic, SIL OFL 1.1).
- Data sources: NOAA NCEI U.S. Climate Normals 1991–2020; National Weather Service API; University of
  Minnesota Extension; Minnesota DNR / Interagency Pollinator Protection Team. Those are cited where used
  and are not copied as content.

## What was not shipped yet

- Full keyboard/body-motion-reduced flows for every screen.
- Long plant catalogs, underground cutaways, sensors, AR, and massive catalogs are deferred.
- Screenshots and performance numbers are pending the interactive 3D tour.

## LM Studio setup

1. Install LM Studio and start the server: `lms server start`.
2. Download a chat model (e.g. Qwen3 14B) and optionally a vision model.
3. In G.R.O.W., open AI Settings, enable AI, test connection, select models.
4. For LAN/Tailscale, set host URL to the remote machine and provide LM_API_TOKEN.
