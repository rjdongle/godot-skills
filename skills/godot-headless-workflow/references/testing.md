# gdUnit4 Testing Deep Dive

Standardize every Godot project on [gdUnit4](https://github.com/MikeSchulze/gdUnit4) — the
actively maintained test framework (7.0.0 runs on Godot 4.8) with a headless CLI runner built for CI and agents.

## Install

1. AssetLib → "gdUnit4" → Install (or add as git submodule under `addons/gdUnit4`)
2. Enable the addon in Project Settings → Plugins
3. Commit `addons/gdUnit4/` with the project so agents on fresh clones can run tests

## Layout

```
tests/
├── unit/          # pure logic: score, economy, state machines
│   └── test_score_manager.gd
├── integration/   # scenes wired together
└── fixtures/      # test data (.tres)
reports/           # generated HTML/XML — .gitignore this
```

## Suite Conventions

```gdscript
# tests/unit/test_score_manager.gd
class_name TestScoreManager
extends GdUnitTestSuite

var _sm: ScoreManager

func before_test() -> void:
	_sm = ScoreManager.new()          # RefCounted. Wrap nodes in auto_free()

func test_add_score_increments() -> void:
	_sm.add(10)
	assert_int(_sm.score).is_equal(10)

# Runs once per row. The parameter must be named test_parameters
@warning_ignore("unused_parameter")
func test_add(a: int, b: int, expected: int, test_parameters := [
	[1, 2, 3],
	[5, -9, 0],
]) -> void:
	_sm.add(a)
	_sm.add(b)
	assert_int(_sm.score).is_equal(expected)

func test_emits_changed() -> void:
	monitor_signals(_sm)
	_sm.add(1)
	await assert_signal(_sm).is_emitted("changed", 1)
```

Assertion helpers to know: `assert_int`, `assert_float`, `assert_str`, `assert_bool`,
`assert_that(expr)`, `assert_array`, `assert_dict`, `assert_object(obj).is_instanceof(...)`,
`assert_signal(spy).is_emitted("name")`. Full list in gdUnit4 docs.

## Async & Scene Tests

Await signals/frames inside tests — essential for scene-dependent logic:

```gdscript
func test_enemy_dies_after_hit() -> void:
	var runner := scene_runner("res://scenes/enemy.tscn")  # Loads it into the tree and frees it afterwards
	var enemy: Enemy = runner.scene()
	monitor_signals(enemy, false)  # Before the signal can fire. false: do not free it, the runner does
	enemy.take_damage(enemy.hp)
	await assert_signal(enemy).is_emitted("died")

func test_node_without_scene() -> void:
	var enemy: Enemy = auto_free(Enemy.new())
	add_child(enemy)
	await await_idle_frame()
	assert_int(enemy.hp).is_equal(3)
```

Keep rendering-dependent asserts out of headless runs: no pixel/screenshot checks in CI.

## Running From CLI

```bash
export GODOT_BIN=/full/path/to/godot
godot --headless --path . --import        # Needed after adding a class_name, tests included

# everything under res://tests. Windows: addons\gdUnit4\runtest.cmd
./addons/gdUnit4/runtest.sh --headless --ignoreHeadlessMode -a res://tests -c

# one suite only
./addons/gdUnit4/runtest.sh --headless --ignoreHeadlessMode -a res://tests/unit/test_score_manager.gd

# leave out a suite or a single test
./addons/gdUnit4/runtest.sh --headless --ignoreHeadlessMode -a res://tests -i test_score_manager:test_add
```

- Without `-c`, the run stops at the first failure
- Exit code 0 = passed, 100 = failures, 101 = warnings such as orphan nodes
- Reports: `res://reports/` (HTML + JUnit XML). Change with `-rd`
- Tests that simulate mouse or keyboard need a window: on Linux CI use `xvfb-run` without `--headless`

## Agent Workflow Integration

1. Write the failing test FIRST when fixing a bug (reproduce via test, then fix)
2. Run only the touched suite while iterating (`-a <suite>`), full suite before commit
3. If a test is flaky (async timing), fix the race condition — never delete the assertion
4. New feature ⇒ new suite; refactoring ⇒ tests unchanged, code changes

## Common Pitfalls

| Pitfall | Fix |
|---|---|
| Test class missing `class_name` / wrong base class | Must be `extends GdUnitTestSuite` + `class_name Test*` |
| Asserting inside awaited coroutines after timeout | Use `await assert_signal(...)` helpers, not manual timers |
| Scene loads but `_ready` errors | Run smoke test (`SKILL.md §Smoke run`) — it surfaces these |
| Tests pass alone, fail together | Suites sharing autoload state → reset in `before_test()` |
| Adding tests without enabling addon | `--import` + check plugin enabled in project.godot |
