---
name: godot-headless-workflow
description: "AI-agent development loop for Godot 4.x without opening the editor: headless validation (--check-only), project import, gdUnit4 testing, safe hand-editing of text scenes (.tscn), CLI export pipeline for Android/iOS, mobile checklist, and RevenueCat plugin integration. Use when building or modifying a Godot game as a coding agent, running Godot in CI, validating GDScript changes, exporting mobile builds, or integrating in-app purchases."
license: MIT
compatibility:
  - godot-4.2
  - godot-4.3
  - godot-4.4
  - godot-4.5
  - godot-4.6
  - godot-4.7
  - godot-4.8
metadata:
  author: vl4dt
  version: 0.1.0
  tags:
    - godot
    - headless
    - ci
    - ai-agents
    - testing
    - export
    - revenuecat
  created: 2026-08-24
---

# Godot Headless Workflow (Agent Development Loop)

The complete edit→validate→test→run→export loop for Godot projects **without ever opening
the editor**. Every change must pass the headless gate before you claim it works.

## Golden Rules

1. **Never trust an edit you haven't validated headlessly.** A script that looks right but
   was never parsed is not done. **And never trust the exit code alone**: see below.
2. **GDScript only** unless the project already uses C# (see `godot-csharp-patterns`). Pin the
   engine version in the project's `AGENTS.md` (e.g., `Godot 4.8 stable, GDScript`).
3. **Scenes are text** (`.tscn`/`.tres`) — editable by hand *with care*, or better, generated
   by tool scripts. See §Text Asset Safety.
4. **Never touch `.godot/`** — it's a regenerable cache.
5. **The editor GUI is optional.** Use it (or the package's MCP bridge) only for visual
   layout iteration; logic, tests, and builds are all CLI work.

## Prerequisites

```bash
godot --version          # e.g. 4.8.stable.official.6b1d9928d. Confirm once per machine/session
```

The Godot binary must be on PATH **in the shell you run commands from** (Git Bash on Windows,
native bash on Linux). Export templates are needed only for §CLI Export:

| Host | Template install path |
|---|---|
| Windows | `%APPDATA%\Godot\export_templates\<engine-version>\` |
| Linux | `~/.local/share/godot/export_templates/<engine-version>/` |
| macOS | `~/Library/Application Support/Godot/export_templates/<engine-version>/` |

## Cross-Platform (Windows ↔ Ubuntu hosts)

All Godot CLI flags, gdUnit4 runners (`runtest.cmd` / `runtest.sh`), `res://` paths, and
export behavior are **identical across hosts** — projects stay fully portable. Watch only:

1. **Line endings kill `.sh` scripts**: if `verify.sh` is checked out with CRLF on Linux it
   fails with `$'\r': command not found`. Add to every game repo's `.gitattributes`:
   `*.sh text eol=lf` (and commit it from day one).
2. **Runner extension differs by host** — `runtest.cmd` on Windows, `runtest.sh` elsewhere;
   detect or parameterize instead of hardcoding one.
3. **Don't mix toolchain worlds**: run Godot + Android SDK/adb **natively** per OS. Building
   inside WSL while your emulator/adb runs on Windows causes device-detection pain.
   On Ubuntu, USB debugging needs udev rules for your phone vendor before `adb devices` lists it.
4. **Signing env vars are the same** on both hosts — just use absolute paths appropriate
   per filesystem in `GODOT_ANDROID_KEYSTORE_PATH`.

## Exit Codes Lie: Read the Output

Measured on Godot 4.8. A gate that only checks the exit code passes broken projects:

| Command | Problem in the project | Exit code |
|---|---|---|
| `--import` | A script with a syntax error | **0** |
| `--quit-after N` | Runtime error, missing node, scene with a missing texture | **0** |
| `--check-only --script X` | Syntax error in X | 1 |
| `--check-only --script X` | X uses an autoload by name | **1, although X is fine** |
| `--export-release` | Unknown preset | 1 |
| gdUnit4 | A failing test | 100 |

So keep the output and search it. This helper runs Godot and fails on any error it prints:

```bash
run_godot() {
  local log; log="$(mktemp)"
  local code=0
  godot --headless --path . "$@" 2>&1 | tee "$log" || code=1
  if grep -qE "^(SCRIPT |SHADER |USER )?ERROR:" "$log"; then code=1; fi
  rm -f "$log"
  return "$code"
}
```

## The Core Loop

```
edit (.gd / .tscn / project settings)
  → full import            (after adding/removing assets or scenes)
  → parse check            (every changed script)
  → unit tests             (gdUnit4, see references/testing.md)
  → smoke run              (boot the game headlessly for N frames)
  → commit                 (only when everything above printed no error)
  → export                 (when feature-complete; see references/exporting.md)
```

### Step 1 — Full import (required after asset/scene changes)

```bash
godot --headless --path . --import
```

Imports all resources, generates `.godot/` cache, resolves UIDs, and reports load errors.
Run this before anything else in a fresh clone, and whenever you added textures, scenes, fonts
or a `class_name`. Without it, global classes are unknown and correct scripts fail to parse.
Errors only appear in the output; the exit code stays 0.

### Step 2 — Parse-check changed scripts

```bash
godot --headless --check-only --script res://scripts/player.gd
```

Syntax and type checking without executing. Fast enough to run per edit. It does NOT catch
broken node paths or runtime type errors: those need steps 3–4.

It loads no autoloads, so a script that uses one by name (`GameManager.score`) is reported as
`Identifier "GameManager" not declared`. Check such scripts with the smoke run, or load them from a script that runs inside the project,
where autoloads are known:

```gdscript
# godot --headless --path . -s res://tools/check.gd
extends SceneTree

func _initialize() -> void:
	quit(0 if load("res://scripts/player.gd") else 1)  # null when it does not compile
```

### Step 3 — Unit tests (gdUnit4)

Standardize every project on [gdUnit4](https://github.com/MikeSchulze/gdUnit4). Tests live in
`res://tests/`; suites extend `GdUnitTestSuite`. Run from the project root:

```bash
export GODOT_BIN="$(command -v godot)"      # The runner needs the full path
# Linux/macOS
./addons/gdUnit4/runtest.sh --headless --ignoreHeadlessMode -a res://tests -c
# Windows
addons\gdUnit4\runtest.cmd --headless --ignoreHeadlessMode -a res://tests -c
```

gdUnit4 7.0.0 runs on Godot 4.8. `-c` continues after the first failure.

Exit code 0 = passed, 100 = failures, 101 = warnings. HTML and XML reports land in `res://reports/`.
Full patterns — assertions, async tests, parametrized cases — in `references/testing.md`.

### Step 4 — Smoke run

Boot the real game headlessly and let it tick a bounded number of frames:

```bash
godot --headless --path . --quit-after 300   # ~300 frames of main scene
```

Runtime errors (bad autoload order, missing nodes, signal typos) print here, **but the game keeps
running and exits with 0**. Search the output for `ERROR:`. For deeper checks (instantiate specific scenes, assert state), use a SceneTree driver script:

```gdscript
# tools/smoke_test.gd — instantiate target scenes, tick frames, assert they survive
extends SceneTree

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var targets := ["res://scenes/main.tscn"]
	var errors := 0
	for path in targets:
		var ps: PackedScene = load(path)
		if ps == null:
			push_error("FAILED TO LOAD: " + path)
			errors += 1
			continue
		var node := ps.instantiate()
		root.add_child(node)
		await process_frame
		await process_frame
		node.queue_free()
		await process_frame
	print("SMOKE RESULT: ", "FAIL" if errors > 0 else "PASS")
	quit(1 if errors > 0 else 0)
```

```bash
godot --headless --path . -s res://tools/smoke_test.gd
```

### Copy-paste verification gate (put this in every game repo)

```bash
#!/usr/bin/env bash
# verify.sh: the agent gate. Run after every batch of edits.
set -uo pipefail
GODOT="${GODOT:-godot}"
export GODOT_BIN="$(command -v "$GODOT")"
failed=0

check() {  # check <name> <arguments for godot>
  local name="$1"; shift
  local log; log="$(mktemp)"
  local code=0
  "$GODOT" --headless --path . "$@" > "$log" 2>&1 || code=$?
  # Godot exits with 0 after script errors, so the output decides
  if [ "$code" -ne 0 ] || grep -qE "^(SCRIPT |SHADER |USER )?ERROR:" "$log"; then
    echo "FAILED: $name"; grep -E -A3 "ERROR:" "$log" | head -40; failed=1
  else
    echo "ok: $name"
  fi
  rm -f "$log"
}

check "import" --import
check "smoke run" --quit-after 300
if [ -d addons/gdUnit4 ]; then
  ./addons/gdUnit4/runtest.sh --headless --ignoreHeadlessMode -a res://tests -c || failed=1
fi

[ "$failed" -eq 0 ] && echo "ALL CHECKS PASSED"
exit "$failed"
```

The first import of a fresh clone may print errors that disappear once everything is imported.
If so, run it twice and judge the second run.

## Text Asset Safety (.tscn / .tres)

Scenes and resources are plain text — readable, diffable, mergeable. Rules:

| Do | Don't |
|---|---|
| Read `.tscn` to learn structure before editing scripts | Invent `uid://` values |
| Edit node properties, positions, exported values in place | Delete or rename `.uid` sidecar files |
| Add `[node]` blocks mirroring existing syntax exactly | Reference resources by UID you haven't seen |
| Prefer generating scenes via a tool script (below) | Hand-write complex nested scenes from scratch |
| Let Godot regenerate paths after moving files (`--import`) | Edit anything under `.godot/` |

Since Godot 4.8, nested objects in text resources are written with one property per line. Files last
saved by an older version change more than expected on the first save: do that in a commit of its own.

Since Godot 4.4, scripts carry `.uid` sidecars and `ext_resource` entries may point at
`uid://…`. If both `uid` and `path` exist, either resolving is fine — **keep the `path`
attribute when hand-editing** and never fabricate UIDs.

When structural changes get risky (new node trees, wiring signals between nodes), generate
the scene programmatically instead:

```gdscript
# tools/build_scene.gd — run: godot --headless --path . -s res://tools/build_scene.gd
extends SceneTree

func _init() -> void:
	call_deferred("_build")

func _build() -> void:
	var root_node := Node2D.new()
	root_node.name = "Level1"
	var sprite := Sprite2D.new()
	sprite.name = "Player"
	sprite.position = Vector2(640, 360)
	root_node.add_child(sprite)

	var packed := PackedScene.new()
	packed.pack(root_node)
	ResourceSaver.save(packed, "res://scenes/levels/level_1.tscn")
	print("SCENE SAVED")
	quit(0)
```

This is deterministic, reviewable, and can't corrupt unrelated scene sections.

## CLI Export

One-time setup: create presets (editor UI or by writing `export_presets.cfg` — see
`references/exporting.md` for working Android/iOS preset skeletons).

```bash
# Windows/Linux desktop
godot --headless --path . --export-release "Windows Desktop" builds/win/game.exe

# Android (AAB for Play Store; APK for sideload/Galaxy Store)
godot --headless --path . --export-release "Android" builds/android/game.aab

# iOS — produces an Xcode project FOLDER, archived later on macOS
godot --headless --path . --export-release "iOS" builds/ios/
```

Release Android exports read signing config from env vars:

```bash
export GODOT_ANDROID_KEYSTORE_PATH=/path/to/release.keystore
export GODOT_ANDROID_KEYSTORE_USER=alias
export GODOT_ANDROID_KEYSTORE_PASSWORD=secret
```

Details, debugging exports (`--export-debug`), and the store-submission checklist live in
`references/exporting.md`.

## Mobile Quick Checklist

- Stretch mode `canvas_items` + portrait/landscape locked in `project.godot`
- Touch input: "Emulate Mouse From Touch" is on by default; use `VirtualJoystick` (4.7+)
- Respect notches: `DisplayServer.get_display_safe_area()`, see `godot-ui`
- Budget: mid-range phone should hold 60 fps — profile with `godot-performance` skill before shipping
- Min versions when using the RevenueCat plugin below: iOS 15+, Android SDK 24+

## In-App Purchases (RevenueCat)

Use the community **Godotx RevenueCat** plugin (MIT; wraps the official RC iOS/Android SDKs;
built against Godot 4.7-stable; check for a 4.8 release first). Condensed flow — full playbook in `references/revenuecat.md`:

1. Install via AssetLib ("Godotx RevenueCat") → gives `addons/`, `ios/plugins/`, `android/plugins/`
2. Enable the plugin **per export preset**; Android additionally needs **Gradle Build ON**
3. Create the app + IAP products in Play Console / App Store Connect first, mirror them in
   the RevenueCat dashboard, note the platform-specific public API keys
4. Init at startup with the platform key → fetch offerings → paywall → purchase → entitlement check
5. Test a real sandbox purchase on device **before** building game systems on top of it

⚠️ Verify exact method names against the addon's own README/API reference at integration
time — don't guess API surface (see failure modes below).

## New in 4.8

- **Android setup without a manual**: the editor installs the Java and Android SDKs, **Project > Setup Android Build**. On a machine without a screen, install them yourself and point the editor settings at them
- **`res://android/build` has a new layout.** After upgrading, install the build template again (`--install-android-build-template` together with an export command)
- **C#**: build machines need the .NET 10 SDK. Build with `--build-solutions --quit`
- **macOS** exports can contain one architecture instead of both
- **Android Archive (AAR)** export, to embed the game in another app

## Agent Failure Modes (catch these in review)

| Failure mode | Symptom | Gate |
|---|---|---|
| **Godot 3 API bleed** | `onready var`, `yield(`, `.instance()`, `tool` alone, `export var`, string-form `connect("x", self, "y")` | `grep -rnE "onready \|yield\(|\.instance\(\)|^tool\b|^export \|connect\(\"" scripts/` → must be empty |
| **Unity API bleed (C# projects)** | `UnityEngine`, `MonoBehaviour`, `GetComponent` | Only relevant in .NET projects; prefer GDScript to avoid entirely |
| **Invented UIDs / broken refs** | Load errors at import | Run `--import` gate after every scene edit |
| **Autoload order bugs** | Singleton accessed before init in `_init()` | Move access to `_ready()`; smoke run catches it |
| **Wrong callback** | Game logic in `_process()` that needs physics ticks | Use `_physics_process()` for movement/forces (`godot-physics` skill) |
| **Signal leaks** | Connections to freed nodes; crashes on scene change | Connect in `_ready()`, disconnect or use `CONNECT_ONE_SHOT`; review with `godot-code-review` skill |
| **Trusting exit codes** | "All checks passed" on a broken project | Search the output for `ERROR:` |
| **Guessed external APIs** | Hallucinated plugin/engine methods | Only cite APIs found in the project's addons/docs or verified via `--check-only` passing |

## Editor vs Headless — When To Use Which

| Task | Tool |
|---|---|
| Script edits, tests, exports, CI, refactors | **Headless CLI (this skill)** |
| Visual layout polish, animation curves, theme tweaking | Editor GUI (human) or the package's `mcp-bridge/` MCP server for agent-driven editor control |
| Import cache issues | Always `--import` headless, never hand-fix `.godot/` |

## Related Skills

| Need | Skill |
|---|---|
| Scaffold the project | `godot-project-setup` |
| GDScript style & architecture decisions | `godot-gdscript-patterns`, `godot-brainstorming` |
| Review before merging features | `godot-code-review` |
| Diagnose failing smoke runs | `godot-debugging` |
| Ship fast on phones | `godot-performance` |
| Input handling, save systems, audio, shaders | `godot-input`, `godot-save-systems`, `godot-audio`, `godot-shaders-vfx` |

## References

- `references/testing.md` — gdUnit4 deep dive: suites, assertions, async, CI integration
- `references/exporting.md` — export presets, Android/iOS pipelines, store submission checklist
- `references/revenuecat.md` — RevenueCat plugin integration playbook for mobile games
