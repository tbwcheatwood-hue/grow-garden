# G.R.O.W.

**Garden Resource and Organization Workspace** — an offline-first, locally-stored garden almanac, 3D garden studio, and field journal for one labeled backyard.

G.R.O.W. is a standalone Godot 4.8 desktop app for Linux. It keeps one authoritative garden model and four linked workspaces around it: Today in My Garden, Living Almanac, Garden Studio & Bloom Walk, and Field Journal & Plant Library. The sample project ships a labeled Twin Cities backyard with two cedar raised beds, a pollinator border, a gravel path, a small patio, and a trellis/fence that casts shadows.

## What you get

- Four workspaces that read and edit one shared garden model.
- A curated Minnesota Twin Cities plant pack with real, sourced plant records.
- A bloom-gap demonstration: the app shows where your current plantings leave a flowering gap and what to add to fill it.
- Offline-first behavior with optional dated/labeled weather; no mandatory cloud, no silent sample-weather-as-live.
- Smoked-tested core logic: calendar rules, schedule building, worklist, project persistence, and weather adapters.

## Quick start

```bash
cd grow-garden
./scripts/launcher
```

The first run loads the sample backyard automatically. Your project files live under `user://` inside the app so the project folder stays clean.

## Run from this checkout

```bash
cd grow-garden
GROW_TODAY=2027-05-26 ./scripts/launcher
```

Set `GROW_TODAY` to any ISO date to frame Today in My Garden around that date.

## Install on Linux

Install the desktop shortcut and icons, then launch from your application menu or from the command line:

```bash
./scripts/launcher
```

The packaging file is `packaging/linux/grow-garden.desktop`. The launcher script is `scripts/launcher`.

## Project structure

- `project.godot` — Godot 4.8 Forward+ project.
- `src/core/` — shared contracts, calendar/rules engine, store, schema, weather adapters.
- `src/ui/` — main shell and four workspace views.
- `assets/data/` — sample yard, plant pack, region metadata, and weather fixtures.
- `tests/` — Godot headless smoke tests.
- `scripts/` — launcher, smoke-test runner, sample export helper.
- `packaging/linux/` — desktop entry for Linux install.

## Test

```bash
cd grow-garden
./scripts/smoke_test.sh
```

## License

MIT.
