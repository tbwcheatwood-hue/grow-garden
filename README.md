# G.R.O.W.

**Garden Resource and Organization Workspace** — an offline-first, locally-stored garden almanac, 3D garden studio, and field journal for one labeled backyard.

G.R.O.W. is a standalone Godot 4.8 desktop app for Linux. It keeps one authoritative garden model and four linked workspaces around it:

- Today in My Garden
- Living Almanac
- Garden Studio & Bloom Walk
- Field Journal & Plant Library

The sample project ships a labeled Twin Cities backyard with two cedar raised beds, a pollinator border, a gravel path, a small patio, and a trellis/fence that casts shadows.

## What you get

- Four workspaces that read and edit one shared garden model.
- A curated Minnesota Twin Cities plant pack with real, sourced plant records.
- A bloom-gap demonstration: the app shows where current plantings leave a flowering gap and what to add to fill it.
- Offline-first behavior with optional dated/labeled weather. There is no mandatory cloud, and the app does not treat sample weather as live weather.
- Smoked-tested core logic: calendar rules, schedule building, worklist, project persistence, and weather adapters.

## Run from this checkout

```bash
cd grow-garden
./scripts/launcher
```

The first run loads the sample backyard automatically. Project files live under `user://` inside the app, so the project folder stays clean.

To frame Today in My Garden around a chosen date, set `GROW_TODAY`:

```bash
cd grow-garden
GROW_TODAY=2027-05-26 ./scripts/launcher
```

Use an ISO date, for example `2027-05-26`.

## Install on Linux

This checkout already includes a launcher and a desktop entry.

1. Make the launcher executable if needed:
   ```bash
   chmod +x grow-garden/scripts/launcher
   ```
2. Install the desktop file and icons:
   ```bash
   mkdir -p "$HOME/.local/share/applications"
   mkdir -p "$HOME/.local/share/icons/hicolor/256x256/apps"
   mkdir -p "$HOME/.local/share/icons/hicolor/48x48/apps"
   cp grow-garden/packaging/linux/grow-garden.desktop "$HOME/.local/share/applications/"
   cp grow-garden/assets/icons/grow-garden.png "$HOME/.local/share/icons/hicolor/256x256/apps/"
   cp grow-garden/assets/icons/grow-garden.png "$HOME/.local/share/icons/hicolor/48x48/apps/"
   ```
3. Launch from the application menu or from the command line:
   ```bash
   ./scripts/launcher
   ```

The desktop file is `packaging/linux/grow-garden.desktop`. The launcher is `scripts/launcher`.

The desktop file points at this absolute path: `/home/monolith/JAWBS/grow-garden/scripts/launcher`. If you move the project, update that line before installing the desktop file.

## Godot runtime

This project was built for Godot 4.8 (`4.8.stable.mono.official.6b1d9928d`, Forward+ / Vulkan). On this machine the runtime is `/snap/bin/godot-4`. Set `GROW_GODOT` if you want the launcher to use a different binary.

## Test

```bash
cd grow-garden
./scripts/smoke_test.sh
```

The smoke-test runner loads the sample project in headless mode and runs the Godot tests under `tests/`.

## Weather

Weather is optional. The app can use dated or labeled weather input. It does not fabricate weather data, and it does not silently treat sample weather as live weather. Weather source files and fixtures live under `assets/data/`.

## Project structure

- `project.godot` — Godot 4.8 Forward+ project.
- `src/core/` — shared contracts, calendar/rules engine, store, schema, weather adapters.
- `src/ui/` — main shell and four workspace views.
- `assets/data/` — sample yard, plant pack, region metadata, and weather fixtures.
- `assets/fonts/` — app fonts.
- `assets/icons/` — app icon.
- `tests/` — Godot headless smoke tests.
- `scripts/` — launcher, smoke-test runner, sample export helper.
- `packaging/linux/` — desktop entry for Linux install.

## Remote state note

On this machine, the local repo uses a dedicated SSH key for `tbwcheatwood-hue/grow-garden`. After that key is authorized on the repository, run:

```bash
git push origin main
```

Local commit: `237a4c3`.
