# Android large-screen landscape — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Landscape renders the game exactly as in portrait — same logical layout, same proportions, no distortion — centred as a portrait "board" on screen, with the parallax background filling the whole window; the app may rotate and be resized.

**Architecture:** A pure-geometry script `scripts/board_geometry.gd` owns the board maths (no tree access, unit-testable). An autoload `scripts/board_layout.gd` applies it: it forces the current scene root's own rect to the board size, offsets it, compensates the `Camera2D`, and re-applies on every rotation and scene change. `scripts/responsive_slide.gd` scales the slide animations against the board width and bakes the board offset into the root's position tracks. `scripts/global.gd` keeps ownership of the content-scale policy and drives the order: policy → board → slides.

**Tech Stack:** Godot 4.7-rc2, GDScript, GL Compatibility renderer, `Window.CONTENT_SCALE_ASPECT_EXPAND`, `Camera2D` with `anchor_mode = FIXED_TOP_LEFT`, headless GDScript unit tests driven by `tests/run_tests.ps1`.

**Spec:** `docs/superpowers/specs/2026-12-08-android-large-screen-r8-banner-design.md` — section "### 1. Portrait board + full-bleed background".

## Global Constraints

- The board is the **scene root's own rect**. No wrapper node, no reparenting: `SceneTree::change_scene_to_node()` removes the current scene from the tree root, so reparenting would break all 25 `change_scene_to_file()` calls, 16 of them inside the SilentWolf addon.
- `scripts/board_geometry.gd` and `scripts/board_layout.gd` carry **no `class_name`**. A `class_name` that equals an autoload name is a parse error ("Class 'X' hides an autoload singleton"), and a brand-new `class_name` would not be in `.godot/global_script_class_cache.cfg` until the editor rescans. Both scripts are reached with `preload()`.
- `scripts/board_geometry.gd` must not reference `ScriptGlobal` or `ResponsiveSlide` — `scripts/global.gd` already uses `ResponsiveSlide` and `scripts/responsive_slide.gd` needs the board geometry, so a `ScriptGlobal ↔ ResponsiveSlide` cycle would be a GDScript cyclic dependency.
- A script that a test `preload()`s must not use a bare autoload identifier: in `--script` SceneTree mode that hangs the run with no output and exit code 143. Use `get_root().get_node_or_null("...")` or a `preload` const.
- Portrait must be a **strict no-op**: no forced rect, no offset, no change to the slide scale.
- `camera_2d/camera_2d.tscn` already sets `anchor_mode = 0`, which is `Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT` in Godot 4.7. **Do not change it.** (`Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT == 0`, `Camera2D.ANCHOR_MODE_DRAG_CENTER == 1`.)
- `offset_x` is computed against the **logical** viewport width (`viewport.get_visible_rect().size.x`), never against the window's pixel width.
- The content scale is `CONTENT_SCALE_ASPECT_EXPAND` in **both** orientations. `CONTENT_SCALE_ASPECT_KEEP` cannot be used: it attaches the viewport to a sub-rect of the window, so the background cannot escape the letterbox.
- The camera compensation is `camera.offset.x = offset_x * (1 - 1 / camera.zoom.x)`. This is measured, not derived: Godot 4.7 applies the camera offset *before* the zoom, so `offset_x * (1 - zoom.x)` is wrong (at zoom 1.3 it puts the board's left edge at 3594 logical units instead of 2126.5).
- The rewarded ad path, the virtual keyboard, the 160 case scenes and the SilentWolf addon are **not** touched by this plan.
- No secrets in code. No new dependencies. Godot `4.7.rc2` only.

## Review Focus

Five failure modes the spec implies but no single task's tests cover:

1. **Portrait changes.** A portrait device must render exactly as today: the board *is* the visible rect, the slide scale is still the viewport width / 1080, the offset is 0.
2. **Rotation.** Turning the device must not leave the board off-centre, and must not leave the camera gliding sideways for about a second (the camera smooths its position at `position_smoothing_speed = 3.0`).
3. **The zoom.** Pinch-zoom in a case must keep the board's left edge at `offset_x`. The tempting `offset_x * (1 - zoom)` is wrong: at zoom 1.3 it puts the edge at 3594 logical units instead of 2126.5.
4. **A scene that opens while the app is already in landscape** (a case opened from the landscape menu) must be laid out on its first frame, not only after the next rotation.
5. **The background photo must not be smeared sideways** in landscape — it is scaled to the logical height (2400 → 1350 wide) and mirrored across the window.

---

### Task 1: The board geometry (pure functions) and the test runner

**Files:**
- Create: `scripts/board_geometry.gd`
- Create: `tests/test_support.gd`
- Create: `tests/test_board_geometry.gd`
- Create: `tests/run_tests.ps1`

**Interfaces:**
- Produces: `scripts/board_geometry.gd` — a `RefCounted` with **no `class_name`**, reached everywhere through `const BoardGeometry := preload("res://scripts/board_geometry.gd")`.
  - `const BOARD_HEIGHT := 2400.0`
  - `static func is_landscape(window_size: Vector2) -> bool`
  - `static func board_width_for(window_size: Vector2) -> float`
  - `static func board_offset_x(visible_width: float, board_width: float) -> float`
  - `static func board_width_for_layout(window_size: Vector2, visible_width: float) -> float`
  - `static func board_offset_for_layout(window_size: Vector2, visible_width: float) -> float`
- Consumes: nothing.

- [ ] **Step 1: Write the failing test file**

`tests/test_support.gd` — a tiny assertion helper used by every test script:

```gdscript
extends RefCounted
## Assertion helper for the headless test scripts.

var failures: int = 0


func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS  ", message)
	else:
		failures += 1
		push_error("FAIL  " + message)


func check_equal(actual: float, expected: float, message: String) -> void:
	check(is_equal_approx(actual, expected), "%s (expected %s, got %s)" % [message, expected, actual])


## Prints the summary and quits the tree with the exit code the runner reads.
func report(tree: SceneTree) -> void:
	if failures == 0:
		print("OK  ", tree.get_script().resource_path)
		tree.quit(0)
	else:
		print("FAILED  ", failures, " check(s)")
		tree.quit(1)
```

`tests/test_board_geometry.gd`:

```gdscript
extends SceneTree

const Support := preload("res://tests/test_support.gd")
const Geometry := preload("res://scripts/board_geometry.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# The board width is the portrait width of the same device.
	_t.check_equal(Geometry.board_width_for(Vector2(2400, 1080)), 1080.0, "landscape phone board width")
	_t.check_equal(Geometry.board_width_for(Vector2(1080, 2400)), 1080.0, "portrait phone board width")
	_t.check_equal(Geometry.board_width_for(Vector2(2560, 1600)), 1500.0, "tablet board width")
	# The offset is measured against the logical viewport width.
	_t.check_equal(Geometry.board_offset_x(5333.0, 1080.0), 2126.5, "landscape phone board offset")
	_t.check_equal(Geometry.board_offset_x(1080.0, 1080.0), 0.0, "portrait board offset")
	_t.check(Geometry.is_landscape(Vector2(2400, 1080)), "2400x1080 is landscape")
	_t.check(not Geometry.is_landscape(Vector2(1080, 2400)), "1080x2400 is portrait")
	_t.check(not Geometry.is_landscape(Vector2(1080, 1080)), "a square window counts as portrait")
	# Portrait keeps the visible rect, so nothing about the layout changes.
	_t.check_equal(Geometry.board_width_for_layout(Vector2(1080, 2400), 1178.0), 1178.0, "portrait board is the visible rect")
	_t.check_equal(Geometry.board_width_for_layout(Vector2(2400, 1080), 5333.0), 1080.0, "landscape board keeps the portrait width")
	_t.check_equal(Geometry.board_offset_for_layout(Vector2(1080, 2400), 1178.0), 0.0, "portrait offset is zero")
	_t.check_equal(Geometry.board_offset_for_layout(Vector2(2400, 1080), 5333.0), 2126.5, "landscape offset centres the board")
	_t.report(self)
```

- [ ] **Step 2: Run the test to verify it fails**

Run:

```powershell
& "E:\Godot_v4.7-rc2_win64.exe\Godot_v4.7-rc2_win64_console.exe" --headless --path . --script res://tests/test_board_geometry.gd
```

Expected: FAIL — `Could not preload resource file "res://scripts/board_geometry.gd"`, non-zero exit code.

- [ ] **Step 3: Write the test runner**

`tests/run_tests.ps1`:

```powershell
param(
    [string]$Godot = "E:\Godot_v4.7-rc2_win64.exe\Godot_v4.7-rc2_win64_console.exe",
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = "Stop"
$testDir = Join-Path $ProjectRoot "tests"
$tests = Get-ChildItem -Path $testDir -Filter "test_*.gd" | Sort-Object Name
if (-not $tests) {
    Write-Host "FAIL  no test files found in $testDir"
    exit 1
}

$failed = 0
foreach ($test in $tests) {
    $script = "res://tests/" + $test.Name
    $output = & $Godot --headless --path $ProjectRoot --script $script 2>&1
    if ($LASTEXITCODE -ne 0) {
        $failed += 1
        Write-Host ("FAIL  " + $test.Name)
        $output | ForEach-Object { Write-Host ("      " + $_) }
    } else {
        Write-Host ("PASS  " + $test.Name)
    }
}

if ($failed -gt 0) {
    Write-Host "$failed test file(s) failed"
    exit 1
}
Write-Host "all test files passed"
exit 0
```

- [ ] **Step 4: Implement `scripts/board_geometry.gd`**

```gdscript
extends RefCounted
## The geometry of the portrait board.
##
## The board is the portrait-proportioned rect that holds the game UI.  In
## landscape it is centred in the visible rect, so the game keeps the layout
## it has in portrait while the background fills the whole window.
##
## Every function here is pure: it takes the window size and the visible
## width and returns a number.  Nothing in this script touches the tree, so
## it can be unit tested without a running scene.
##
## The script has no class_name on purpose.  It is reached with preload(),
## because a class_name would have to be registered in the editor's global
## script class cache before a headless --script run can resolve it.

## The logical height of the board.  It is the design height of the game and
## it never changes.
const BOARD_HEIGHT := 2400.0


## True when the window is wider than it is high.  A square window counts as
## portrait, so the board is never applied to it.
static func is_landscape(window_size: Vector2) -> bool:
	return window_size.x > window_size.y


## The logical width the same device has in portrait.
##
## It is derived from the window's aspect ratio, so the scale cancels and the
## number is the same in window pixels and in logical units.  A 2400x1080
## phone gets 1080, a 2560x1600 tablet gets 1500.
static func board_width_for(window_size: Vector2) -> float:
	if window_size.x <= 0.0 or window_size.y <= 0.0:
		return 0.0
	var short_side: float = minf(window_size.x, window_size.y)
	var long_side: float = maxf(window_size.x, window_size.y)
	return BOARD_HEIGHT * short_side / long_side


## The distance from the left edge of the visible rect to the left edge of
## the board.  `visible_width` is the logical viewport width, not the window
## width in pixels.
static func board_offset_x(visible_width: float, board_width: float) -> float:
	return (visible_width - board_width) * 0.5


## The width of the board in the current layout.
##
## Portrait: the board is the whole visible rect, so the layout is exactly
## what it is today.  Landscape: the board keeps the portrait proportions of
## the same device.
static func board_width_for_layout(window_size: Vector2, visible_width: float) -> float:
	if not is_landscape(window_size):
		return visible_width
	return board_width_for(window_size)


## The offset of the board in the current layout.  Zero in portrait, centred
## in landscape.
static func board_offset_for_layout(window_size: Vector2, visible_width: float) -> float:
	if not is_landscape(window_size):
		return 0.0
	return board_offset_x(visible_width, board_width_for(window_size))
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: `PASS  test_board_geometry.gd` and `all test files passed`.

- [ ] **Step 6: Commit**

```powershell
git add scripts/board_geometry.gd tests/
git commit -m "feat: add the board geometry and the headless test runner

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: The scene-root board and the board autoload

**Files:**
- Modify: `scripts/board_geometry.gd` (add `apply_to_scene_root`)
- Create: `scripts/board_layout.gd`
- Modify: `project.godot` (register the autoload `BoardLayout`)
- Test: `tests/test_scene_root_board.gd`

**Interfaces:**
- Consumes: `BoardGeometry.is_landscape`, `BoardGeometry.board_width_for`, `BoardGeometry.board_offset_x`, `BoardGeometry.BOARD_HEIGHT`.
- Produces:
  - `BoardGeometry.apply_to_scene_root(root: Control, board_width: float, board_height: float) -> void` — pins the control's anchors to the top left and sets its offsets, so the control's own rect becomes the board.
  - The autoload `BoardLayout` (`/root/BoardLayout`, script `scripts/board_layout.gd`, **no `class_name`**) with `func apply_now() -> void`.

- [ ] **Step 1: Write the failing test**

`tests/test_scene_root_board.gd`:

```gdscript
extends SceneTree

const Support := preload("res://tests/test_support.gd")
const Geometry := preload("res://scripts/board_geometry.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var root := Control.new()
	root.anchor_right = 1.0
	root.anchor_bottom = 1.0
	var column := Control.new()
	column.anchor_left = 0.037
	column.anchor_right = 0.963
	column.anchor_bottom = 0.5
	root.add_child(column)
	get_root().add_child(root)
	await process_frame

	# The board is the scene root's own rect.
	Geometry.apply_to_scene_root(root, 1080.0, 2400.0)
	await process_frame
	await process_frame
	await process_frame

	_t.check_equal(root.size.x, 1080.0, "the board is 1080 wide")
	_t.check_equal(root.size.y, 2400.0, "the board is 2400 tall")
	_t.check_equal(column.size.x, 1000.08, "the proportional column keeps its portrait width")
	_t.report(self)
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: FAIL — `Invalid call. Nonexistent function 'apply_to_scene_root' in base 'GDScript'`.

- [ ] **Step 3: Implement `apply_to_scene_root`**

Add to `scripts/board_geometry.gd`:

```gdscript
## Forces a control to become the board.
##
## The anchors are pinned to the top left and the offsets carry the size, so
## the control's own rect is the board.  The scene root is never reparented:
## `SceneTree::change_scene_to_node()` removes the current scene from the
## tree root, so a wrapper node would break every change_scene_to_file().
static func apply_to_scene_root(root: Control, board_width: float, board_height: float) -> void:
	if root == null:
		return
	root.anchor_left = 0.0
	root.anchor_top = 0.0
	root.anchor_right = 0.0
	root.anchor_bottom = 0.0
	root.offset_left = 0.0
	root.offset_top = 0.0
	root.offset_right = board_width
	root.offset_bottom = board_height
```

- [ ] **Step 4: Write `scripts/board_layout.gd`**

```gdscript
extends Node
## Applies the portrait board to the live scene.
##
## The board is the scene root's own rect, forced to the portrait width of
## the device and centred in the visible rect.  Nothing is reparented, so
## every node path, every AnimationPlayer, every $Camera2D and every
## change_scene_to_file() call keeps working.
##
## The script has no class_name on purpose: a script whose class_name equals
## its autoload name is a parse error ("Class 'X' hides an autoload
## singleton"), and the script is reached with preload() everywhere else.

const Geometry := preload("res://scripts/board_geometry.gd")


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	apply_now.call_deferred()


## A new scene root was added to the tree.  It has to be laid out on its
## first frame, even if the window has not changed size since.
func _on_node_added(node: Node) -> void:
	if node is not Control:
		return
	if node.get_parent() != get_tree().root:
		return
	apply_now.call_deferred()


## Re-reads the window and re-applies the board to the live scene.
##
## Portrait is a strict no-op: the scene root stays a full-rect control and
## nothing moves.
func apply_now() -> void:
	var window := get_window()
	if window == null:
		return
	var window_size := window.size
	if window_size.x <= 0 or window_size.y <= 0:
		return
	if not Geometry.is_landscape(window_size):
		return
	var visible_width: float = get_viewport().get_visible_rect().size.x
	if visible_width <= 0.0:
		return
	var board_width: float = Geometry.board_width_for(window_size)
	var offset_x: float = Geometry.board_offset_x(visible_width, board_width)

	var scene := get_tree().current_scene
	if scene is Control:
		_apply_to(scene as Control, board_width, offset_x)

	# The database is an autoload rather than a scene root, but it is a
	# full-screen panel with the same proportional layout.
	var database := get_tree().root.get_node_or_null("DatabaseGlobal")
	if database is Control:
		_apply_to(database as Control, board_width, offset_x)


func _apply_to(root: Control, board_width: float, offset_x: float) -> void:
	Geometry.apply_to_scene_root(root, board_width, Geometry.BOARD_HEIGHT)
	root.position.x = offset_x
```

- [ ] **Step 5: Register the autoload in `project.godot`**

In the `[autoload]` section, add one line **after** the `ScriptGlobal` line (so the content-scale policy in `scripts/global.gd` is already in place when the board is laid out):

```
BoardLayout="*res://scripts/board_layout.gd"
```

- [ ] **Step 6: Run the test to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: `PASS  test_board_geometry.gd`, `PASS  test_scene_root_board.gd`, `all test files passed`.

- [ ] **Step 7: Commit**

```powershell
git add scripts/board_geometry.gd scripts/board_layout.gd project.godot tests/test_scene_root_board.gd
git commit -m "feat: apply the portrait board to the scene root

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: The camera compensation

**Files:**
- Modify: `scripts/board_geometry.gd` (add `camera_offset_x`, `apply_camera`, `update_camera_offset`)
- Modify: `scripts/board_layout.gd` (compensate the camera of the live scene)
- Test: `tests/test_camera_compensation.gd`

**Interfaces:**
- Consumes: `BoardGeometry.apply_to_scene_root`, `Geometry.BOARD_HEIGHT`.
- Produces:
  - `static func camera_offset_x(offset_x: float, zoom_x: float) -> float`
  - `static func apply_camera(camera: Camera2D, offset_x: float) -> void`
  - `static func update_camera_offset(camera: Camera2D) -> void`
  - `BoardGeometry.OFFSET_META := &"rx_board_offset_x"`, `BoardGeometry.AUTHORED_POSITION_META := &"rx_board_camera_authored_position"`

- [ ] **Step 1: Write the failing test**

`tests/test_camera_compensation.gd`:

```gdscript
extends SceneTree

const Support := preload("res://tests/test_support.gd")
const Geometry := preload("res://scripts/board_geometry.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var root := Control.new()
	var column := Control.new()
	column.anchor_left = 0.037
	column.anchor_right = 0.963
	root.add_child(column)
	var camera := Camera2D.new()
	camera.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 3.0
	root.add_child(camera)
	get_root().add_child(root)
	await process_frame

	Geometry.apply_to_scene_root(root, 1080.0, 2400.0)
	Geometry.apply_camera(camera, 2126.5)
	camera.make_current()
	await process_frame

	# The board's left edge stays at offset_x at every zoom and at every
	# position of the scene root.
	for zoom in [1.0, 1.00001, 1.15, 1.3]:
		for root_x in [0.0, 1080.0]:
			camera.zoom = Vector2(zoom, zoom)
			root.position = Vector2(root_x, 0.0)
			Geometry.update_camera_offset(camera)
			camera.reset_smoothing()
			await process_frame
			var board_left: float = (get_root().get_canvas_transform() * root.global_position).x
			_t.check_equal(board_left, 2126.5, "board left edge at zoom %s, root x %s" % [zoom, root_x])

	_t.check_equal(column.size.x, 1000.08, "the column keeps its portrait width")
	_t.check_equal(camera.offset.x, Geometry.camera_offset_x(2126.5, 1.3), "the camera offset follows the zoom")
	_t.report(self)
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: FAIL — `Nonexistent function 'apply_camera'`.

- [ ] **Step 3: Implement the camera compensation**

Add to `scripts/board_geometry.gd`:

```gdscript
## Meta key that remembers the board offset a camera was compensated for.
const OFFSET_META := &"rx_board_offset_x"

## Meta key that remembers the position a camera was authored at, so the
## compensation can be applied again without compounding.
const AUTHORED_POSITION_META := &"rx_board_camera_authored_position"


## The camera offset that keeps the board's left edge in place at a given
## zoom.
##
## A Camera2D with anchor_mode = FIXED_TOP_LEFT cancels every ancestor
## offset, because its canvas transform is
## translate(-camera.global_position) * 1/zoom.  In Godot 4.7 that transform
## is screen = (content - camera_global_position - offset) * zoom, so the
## offset enters before the zoom is applied and holding the board's left edge
## at offset_x needs offset = offset_x * (1 - 1/zoom).
##
## This form is measured, not derived: offset_x * (1 - zoom) puts the edge at
## 3594 logical units at zoom 1.3 instead of 2126.5.
static func camera_offset_x(offset_x: float, zoom_x: float) -> float:
	if zoom_x == 0.0:
		return 0.0
	return offset_x * (1.0 - 1.0 / zoom_x)


## Compensates a camera for the board offset.
##
## The camera's authored position is remembered on the first call, so the
## compensation can be applied again after a rotation without compounding.
## reset_smoothing() snaps the camera, otherwise it would glide sideways for
## about a second after every rotation.
static func apply_camera(camera: Camera2D, offset_x: float) -> void:
	if camera == null:
		return
	var authored: Vector2 = camera.get_meta(AUTHORED_POSITION_META, camera.position)
	camera.set_meta(AUTHORED_POSITION_META, authored)
	camera.set_meta(OFFSET_META, offset_x)
	camera.position = authored - Vector2(offset_x, 0.0)
	camera.offset = Vector2(camera_offset_x(offset_x, camera.zoom.x), 0.0)
	camera.reset_smoothing()


## Refreshes the camera offset after the zoom changed.  The board's left
## edge stays put while the content grows to the right and down.
static func update_camera_offset(camera: Camera2D) -> void:
	if camera == null:
		return
	var offset_x: float = camera.get_meta(OFFSET_META, 0.0)
	camera.offset = Vector2(camera_offset_x(offset_x, camera.zoom.x), 0.0)
```

- [ ] **Step 4: Compensate the camera of the live scene**

In `scripts/board_layout.gd`, add the camera lookup to `apply_now()`, right after the scene root is applied:

```gdscript
	var camera := _find_camera(scene)
	if camera != null:
		Geometry.apply_camera(camera, offset_x)
```

and add the helper at the end of the file:

```gdscript
## The first Camera2D of a scene, if it has one.  The case scenes keep
## theirs directly under the scene root.
static func _find_camera(node: Node) -> Camera2D:
	if node == null:
		return null
	if node is Camera2D:
		return node as Camera2D
	for child in node.get_children():
		var found := _find_camera(child)
		if found != null:
			return found
	return null
```

- [ ] **Step 5: Run the test to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: all test files pass, including `test_camera_compensation.gd` (8 board-edge checks plus the column width).

- [ ] **Step 6: Commit**

```powershell
git add scripts/board_geometry.gd scripts/board_layout.gd tests/test_camera_compensation.gd
git commit -m "feat: compensate the camera for the board offset

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 4: Slides against the board width, with the board offset baked in

**Files:**
- Modify: `scripts/responsive_slide.gd`
- Test: `tests/test_responsive_slide.gd`

**Interfaces:**
- Consumes: `BoardGeometry.board_width_for_layout`, `BoardGeometry.board_offset_for_layout`, `BoardGeometry.is_landscape`.
- Produces: `static func scale_animation(animation: Animation, wanted_scale: float, wanted_offset: float) -> void` — **the signature changes**, the two-argument version is replaced. `ResponsiveSlide.OFFSET_META := &"rx_slide_offset"`.

- [ ] **Step 1: Write the failing test**

`tests/test_responsive_slide.gd`:

```gdscript
extends SceneTree

const Support := preload("res://tests/test_support.gd")
const Slide := preload("res://scripts/responsive_slide.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var animation := Animation.new()
	var root_track := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(root_track, NodePath(".:position"))
	animation.track_insert_key(root_track, 0.0, Vector2(1080, 0))
	animation.track_insert_key(root_track, 0.5, Vector2(0, 0))
	var child_track := animation.add_track(Animation.TYPE_VALUE)
	animation.track_set_path(child_track, NodePath("Child:position"))
	animation.track_insert_key(child_track, 0.0, Vector2(1080, 0))
	animation.track_insert_key(child_track, 0.5, Vector2(0, 0))

	# Landscape: the board offset is added to the root track only.
	Slide.scale_animation(animation, 1.0, 2126.5)
	_t.check_equal(animation.track_get_key_value(root_track, 0).x, 3206.5, "root track start carries the board offset")
	_t.check_equal(animation.track_get_key_value(root_track, 1).x, 2126.5, "root track end carries the board offset")
	_t.check_equal(animation.track_get_key_value(child_track, 0).x, 1080.0, "child track is not offset")
	_t.check_equal(animation.track_get_key_value(child_track, 1).x, 0.0, "child track is not offset")

	# Back to portrait: the offset is taken off again.
	Slide.scale_animation(animation, 1.0, 0.0)
	_t.check_equal(animation.track_get_key_value(root_track, 0).x, 1080.0, "root track start returns to the design value")
	_t.check_equal(animation.track_get_key_value(root_track, 1).x, 0.0, "root track end returns to the design value")
	_t.check_equal(animation.track_get_key_value(child_track, 0).x, 1080.0, "child track is unchanged in portrait")

	# A wider board scales the slide.
	Slide.scale_animation(animation, 1.5, 0.0)
	_t.check_equal(animation.track_get_key_value(root_track, 0).x, 1620.0, "root track start scales with the board")
	_t.check_equal(animation.track_get_key_value(child_track, 0).x, 1620.0, "child track start scales with the board")
	_t.report(self)
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: FAIL — `Too many arguments for 'scale_animation()'`.

- [ ] **Step 3: Implement the board-aware slide**

In `scripts/responsive_slide.gd`:

- Add at the top, after the `class_name` line:

```gdscript
## The board geometry.  It is reached with preload() and not through the
## BoardLayout autoload: a script that is preloaded by a test must not use a
## bare autoload identifier, that hangs a headless --script run.
const BoardGeometry := preload("res://scripts/board_geometry.gd")
```

- Add the meta key next to `SCALE_META`:

```gdscript
## Meta key used to remember which board offset is currently baked into an
## animation resource.
const OFFSET_META := &"rx_slide_offset"
```

- Replace `scale_player` with:

```gdscript
## Re-scales the slide tracks of a single animation player against the board.
static func scale_player(player: AnimationPlayer, design_width: float = DESIGN_WIDTH) -> void:
	var viewport: Viewport = player.get_viewport()
	if viewport == null:
		# The player is on its way into the tree and has no viewport yet, which
		# is the case when a scene registers its slides from _enter_tree().
		# The scene is going to live in the root window, so that is the size
		# the slide has to cover.
		var loop :MainLoop = Engine.get_main_loop()
		if loop is SceneTree:
			viewport = (loop as SceneTree).root
	if viewport == null:
		return
	var visible_width: float = viewport.get_visible_rect().size.x
	if visible_width <= 0.0:
		return
	var window_size: Vector2 = viewport.get_window().size
	# In portrait the board is the visible rect, so the scale is what it has
	# always been.  In landscape the slide has to cover the board, not the
	# whole window.
	var wanted_scale: float = BoardGeometry.board_width_for_layout(window_size, visible_width) / design_width
	var wanted_offset: float = BoardGeometry.board_offset_for_layout(window_size, visible_width)
	for animation_name in player.get_animation_list():
		var animation := player.get_animation(animation_name)
		if animation != null:
			scale_animation(animation, wanted_scale, wanted_offset)
```

- Replace `scale_animation` with:

```gdscript
## Re-scales the `position` value tracks of a single animation.
##
## `wanted_scale` is the ratio between the board width and the design width.
## `wanted_offset` is the distance from the left edge of the visible rect to
## the board; it is only added to the track of the scene root, because a
## child track already lives inside the board.
##
## Both the scale and the offset are inverted before they are applied, so
## the call can be repeated after a rotation and the animation resource
## always holds the authored values scaled to the current layout.
static func scale_animation(animation: Animation, wanted_scale: float, wanted_offset: float) -> void:
	var applied_scale: float = animation.get_meta(SCALE_META, 1.0)
	var applied_offset: float = animation.get_meta(OFFSET_META, 0.0)
	if is_equal_approx(applied_scale, wanted_scale) and is_equal_approx(applied_offset, wanted_offset):
		return
	for track in animation.get_track_count():
		if animation.track_get_type(track) != Animation.TYPE_VALUE:
			continue
		var path := animation.track_get_path(track)
		if path.get_concatenated_subnames() != "position":
			continue
		# The board offset belongs to the scene root only: a child of the root
		# lives inside the board and must not be pushed to the right as well.
		var is_root_track: bool = path.get_concatenated_names().is_empty()
		for key in animation.track_get_key_count(track):
			var value: Variant = animation.track_get_key_value(track, key)
			if value is Vector2:
				var base_x: float = value.x
				if is_root_track:
					base_x -= applied_offset
				var new_x: float = (base_x / applied_scale) * wanted_scale
				if is_root_track:
					new_x += wanted_offset
				animation.track_set_key_value(track, key, Vector2(new_x, value.y))
	animation.set_meta(SCALE_META, wanted_scale)
	animation.set_meta(OFFSET_META, wanted_offset)
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: all test files pass, including `test_responsive_slide.gd`.

- [ ] **Step 5: Commit**

```powershell
git add scripts/responsive_slide.gd tests/test_responsive_slide.gd
git commit -m "feat: scale the slides against the board and bake in its offset

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 5: The content-scale policy, the rotation wiring and the orientation lock

**Files:**
- Modify: `scripts/global.gd` (`_apply_content_scale_policy`, `_on_window_size_changed`)
- Modify: `case_select/cases/level.gd` (refresh the camera offset when the zoom changes)
- Modify: `project.godot` (`window/handheld/orientation` 1 → 6)
- Test: `tests/test_content_scale_policy.gd`

**Interfaces:**
- Consumes: the autoload `BoardLayout.apply_now()`, `ResponsiveSlide.update_all()`, `BoardGeometry.update_camera_offset()`.
- Produces: none that later tasks depend on by name.

- [ ] **Step 1: Write the failing test**

`tests/test_content_scale_policy.gd`:

```gdscript
extends SceneTree

const Support := preload("res://tests/test_support.gd")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# The autoload is read as an untyped variable: a statically typed Node
	# would make the private method a compile error.
	var global = get_root().get_node_or_null("ScriptGlobal")
	_t.check(global != null, "the ScriptGlobal autoload exists")

	# The policy is EXPAND in both orientations: in landscape the viewport has
	# to cover the whole window, otherwise the background cannot fill it.
	get_root().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	global._apply_content_scale_policy()
	_t.check(get_root().content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND, "the content scale is expanded in landscape")

	# The orientation lock is gone.
	_t.check_equal(float(ProjectSettings.get_setting("display/window/handheld/orientation")), 6.0, "the app may rotate")
	_t.report(self)
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: FAIL — the content scale stays `KEEP` and the orientation is still 1.

- [ ] **Step 3: Rewrite the content-scale policy**

In `scripts/global.gd`, replace `_apply_content_scale_policy` and its doc comment with:

```gdscript
## Chooses how the 1080x2400 design board is mapped onto the live window.
##
## The board is always expanded.  In portrait the logical viewport is the
## design board plus whatever the device aspect adds, and in landscape the
## viewport covers the whole window with a uniform scale, so nothing is
## distorted.  The portrait layout itself is kept in a centred board
## (scripts/board_layout.gd), so the game UI keeps its proportions and only
## the background fills the window.
func _apply_content_scale_policy() -> void:
	var window := get_window()
	if window == null:
		return
	if window.content_scale_aspect != Window.CONTENT_SCALE_ASPECT_EXPAND:
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
```

- [ ] **Step 4: Wire the rotation**

In `scripts/global.gd`, replace `_on_window_size_changed` with:

```gdscript
## Reacts to a window resize: the content scale policy runs first, then the
## board is re-applied to the scene, then the slide animations follow the new
## board width.  Both calls are deferred so they run after the viewport has
## been resized.
func _on_window_size_changed() -> void:
	_apply_content_scale_policy()
	var board := get_node_or_null("/root/BoardLayout")
	if board != null:
		board.apply_now.call_deferred()
	ResponsiveSlide.update_all.call_deferred()
```

- [ ] **Step 5: Keep the board's left edge in place while the zoom changes**

In `case_select/cases/level.gd`, add the geometry script to the top of the file:

```gdscript
const BoardGeometry := preload("res://scripts/board_geometry.gd")
```

and extend the `_process()` that lerps the zoom so the camera offset follows:

```gdscript
	var previous_zoom :Vector2 = $Camera2D.zoom
	$Camera2D.zoom = $Camera2D.zoom.lerp(desired_zoom, delta * 5.0)
	if not is_equal_approx(previous_zoom.x, $Camera2D.zoom.x):
		# The camera offset holds the board's left edge in place while the
		# content grows to the right and down.
		BoardGeometry.update_camera_offset($Camera2D)
```

Keep the rest of `_process()` exactly as it is.

- [ ] **Step 6: Unlock the orientation**

In `project.godot`, change

```
window/handheld/orientation=1
```

to

```
window/handheld/orientation=6
```

`6` is `SCREEN_SENSOR`, which the Android exporter turns into `android:screenOrientation="fullUser"`. `window/size/resizable` is not in the file, so it stays at its default `true`, which keeps `android:resizeableActivity="true"`.

- [ ] **Step 7: Run the test to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: all test files pass, including `test_content_scale_policy.gd`.

- [ ] **Step 8: Commit**

```powershell
git add scripts/global.gd case_select/cases/level.gd project.godot tests/test_content_scale_policy.gd
git commit -m "feat: expand the content scale in both orientations and unlock rotation

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 6: Register the slides before they are played

**Files:**
- Modify: `main_menu/main_menu.gd`
- Modify: `case_select/case_select.gd`
- Modify: `exit_menu/exit_menu.gd`
- Modify: `settings/settings.gd`
- Modify: `database/database.gd`
- Modify: `tip_panel/tip_panel.gd`
- Verify only: `case_select/cases/level.gd`

**Interfaces:**
- Consumes: `ResponsiveSlide.make_responsive(player)` — unchanged signature.
- Produces: none.

- [ ] **Step 1: Move the call in each of the six scenes**

In every one of the six files the call `ResponsiveSlide.make_responsive(...)` currently sits in `_ready()`, while `play("Load")` already happens in `_enter_tree()`. The animation therefore starts with the authored values and is rescaled while it is running.

Move the call into `_enter_tree()`, **before** `play("Load")`:

```gdscript
func _enter_tree() -> void:
	ResponsiveSlide.make_responsive(%AnimationPlayer)
	%AnimationPlayer.play("Load")
```

- `main_menu/main_menu.gd`, `case_select/case_select.gd`, `exit_menu/exit_menu.gd`: `_enter_tree()` already holds `play("Load")`; add the `make_responsive` line above it and delete the line from `_ready()`.
- `settings/settings.gd`: `_enter_tree()` holds `$AnimationPlayer.play("Load")`; add `ResponsiveSlide.make_responsive($AnimationPlayer)` above it (this file uses `$AnimationPlayer`, not `%AnimationPlayer`) and delete the line from `_ready()`.
- `database/database.gd`: `_enter_tree()` holds `hide()`; add `ResponsiveSlide.make_responsive(%AnimationPlayer)` above it and delete the line from `_ready()`.
- `tip_panel/tip_panel.gd`: there is no `_enter_tree()` yet — add one and move the call into it:

```gdscript
func _enter_tree() -> void:
	ResponsiveSlide.make_responsive(%AnimationPlayer)
```

and remove the call from `_ready()`, which keeps its `hide()`.

- `case_select/cases/level.gd` already calls `ResponsiveSlide.make_responsive(%AnimationPlayer)` in `_enter_tree()` before `play("Load")`. Leave it alone.

- [ ] **Step 2: Verify the call sites**

Run:

```powershell
Select-String -Path main_menu/main_menu.gd,case_select/case_select.gd,exit_menu/exit_menu.gd,settings/settings.gd,database/database.gd,tip_panel/tip_panel.gd,case_select/cases/level.gd -Pattern 'make_responsive' -Context 3
```

Expected: seven matches, each inside `_enter_tree()`, each above the `play("Load")` line.

- [ ] **Step 3: Run the tests**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: all test files pass.

- [ ] **Step 4: Commit**

```powershell
git add main_menu/main_menu.gd case_select/case_select.gd exit_menu/exit_menu.gd settings/settings.gd database/database.gd tip_panel/tip_panel.gd
git commit -m "fix: register the slides before the animations are played

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 7: The full-bleed background in landscape

**Files:**
- Modify: `parallax/bg.gd`
- Test: `tests/test_background_layout.gd`

**Interfaces:**
- Consumes: nothing.
- Produces: `func apply_layout(landscape: bool, visible_width: float) -> void` and `func apply_current_layout() -> void` on the `Bg` scene root, plus the constants `TEXTURE_SIZE := Vector2(1080, 1920)`, `LAYER_SCALE := 1.5`, `TILE_SCALE := 1.25`, `NODE_SCALE := 5.0 / 6.0`.

- [ ] **Step 1: Write the failing test**

`tests/test_background_layout.gd`:

```gdscript
extends SceneTree

const Support := preload("res://tests/test_support.gd")
const BgScene := preload("res://parallax/bg.tscn")

var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var bg := BgScene.instantiate()
	get_root().add_child(bg)
	await process_frame
	var rect: TextureRect = bg.get_node("BgTextureRect")

	bg.apply_layout(true, 5333.0)
	_t.check_equal(rect.offset_right, 5333.0 / 1.25, "the landscape photo spans the window")
	_t.check_equal(rect.offset_bottom, 1920.0, "the landscape photo is one tile tall")
	_t.check_equal(rect.scale.x, 5.0 / 6.0, "the landscape tile is scaled to the logical height")
	_t.check_equal(rect.scale.y, 5.0 / 6.0, "the landscape tile is scaled to the logical height")
	_t.check(rect.stretch_mode == TextureRect.STRETCH_TILE, "the landscape photo tiles")
	_t.check(rect.texture_repeat == CanvasItem.TEXTURE_REPEAT_MIRROR, "the landscape photo mirrors")

	bg.apply_layout(false, 1080.0)
	_t.check_equal(rect.anchor_right, 1.0, "portrait restores the anchored rect")
	_t.check_equal(rect.anchor_bottom, 0.667, "portrait restores the anchored rect")
	_t.check_equal(rect.offset_right, -360.0, "portrait restores the offsets")
	_t.check_equal(rect.offset_bottom, -0.640015, "portrait restores the offsets")
	_t.check_equal(rect.scale.x, 1.0, "portrait restores the scale")
	_t.check(rect.stretch_mode == TextureRect.STRETCH_SCALE, "portrait restores the stretch mode")
	_t.check(rect.texture_repeat == CanvasItem.TEXTURE_REPEAT_DISABLED, "portrait restores the texture repeat")
	_t.report(self)
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: FAIL — `Invalid call. Nonexistent function 'apply_layout'`.

- [ ] **Step 3: Implement the landscape background**

`parallax/bg.gd` is currently two lines. Replace it with:

```gdscript
extends ParallaxBackground
## The parallax background.
##
## BgGlobal is a ParallaxBackground, so it is a CanvasLayer outside the
## board: it covers the whole window in every orientation.
##
## In portrait the photo is stretched over the top two thirds of the screen,
## exactly as it is today.  In landscape the window is 4.9 times wider than
## the board, and stretching the photo across it would smear it sideways.
## Instead the photo is scaled to the logical height (2400, so 1350 wide)
## and mirrored across the window with a tiled texture.

## The size of parallax/bg.jpg.
const TEXTURE_SIZE := Vector2(1080, 1920)

## The scale of the Bg CanvasLayer, set in parallax/bg.tscn.
const LAYER_SCALE := 1.5

## The scale of the photo on screen in landscape: the logical height of the
## board divided by the height of the photo.
const TILE_SCALE := 1.25

## The scale of the texture rect itself, so that the tile ends up at
## TILE_SCALE on screen once the layer scale is applied as well.
const NODE_SCALE := TILE_SCALE / LAYER_SCALE


func _ready() -> void:
	get_window().size_changed.connect(_on_window_size_changed)
	apply_current_layout.call_deferred()


func _on_window_size_changed() -> void:
	apply_current_layout.call_deferred()


## Reads the window and applies the layout for the current orientation.
func apply_current_layout() -> void:
	var window := get_window()
	if window == null:
		return
	var window_size := window.size
	if window_size.x <= 0 or window_size.y <= 0:
		return
	var visible_width: float = get_viewport().get_visible_rect().size.x
	if visible_width <= 0.0:
		return
	apply_layout(window_size.x > window_size.y, visible_width)


## Lays the photo out for the current orientation.
##
## `visible_width` is the logical width of the viewport.
func apply_layout(landscape: bool, visible_width: float) -> void:
	var rect := $BgTextureRect
	if landscape:
		# One tile of the photo, scaled to the logical height, repeated and
		# mirrored across the window.
		rect.anchor_right = 0.0
		rect.anchor_bottom = 0.0
		rect.offset_left = 0.0
		rect.offset_top = 0.0
		rect.offset_right = visible_width / TILE_SCALE
		rect.offset_bottom = TEXTURE_SIZE.y
		rect.scale = Vector2(NODE_SCALE, NODE_SCALE)
		rect.stretch_mode = TextureRect.STRETCH_TILE
		rect.texture_repeat = CanvasItem.TEXTURE_REPEAT_MIRROR
	else:
		# The portrait layout of parallax/bg.tscn, unchanged.
		rect.anchor_right = 1.0
		rect.anchor_bottom = 0.667
		rect.offset_left = 0.0
		rect.offset_top = 0.0
		rect.offset_right = -360.0
		rect.offset_bottom = -0.640015
		rect.scale = Vector2.ONE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: all test files pass, including `test_background_layout.gd`.

- [ ] **Step 5: Commit**

```powershell
git add parallax/bg.gd tests/test_background_layout.gd
git commit -m "feat: mirror the background photo across the window in landscape

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 8: End-to-end verification

**Files:**
- Create: `tests/capture_screenshot.gd`
- Modify: none (verification only)

**Interfaces:**
- Consumes: everything the previous tasks built.
- Produces: `builds/verification/*.png` screenshots and the exported manifest check.

- [ ] **Step 1: Write the screenshot harness**

`tests/capture_screenshot.gd` — a windowed run (not `--headless`, a headless run has no framebuffer) that forces a window size, waits for the layout to settle and writes a PNG:

```gdscript
extends SceneTree
## Captures a screenshot of the running game at a given window size.
##
## Run it windowed, not headless:
##   Godot_v4.7-rc2_win64_console.exe --path . --script res://tests/capture_screenshot.gd -- <width> <height> <png>
##
## The user arguments after "--" are read with OS.get_cmdline_user_args().

const BOARD_HEIGHT := 2400.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3:
		push_error("usage: capture_screenshot.gd -- <width> <height> <png>")
		quit(1)
		return
	var width := int(args[0])
	var height := int(args[1])
	var target := args[2]

	DisplayServer.window_set_size(Vector2i(width, height))
	# The logical board height is fixed, so the stretch scale follows from the
	# window height.
	get_root().content_scale_size = Vector2i(1080, BOARD_HEIGHT)
	await process_frame
	await process_frame
	await process_frame
	await process_frame

	var image := get_root().get_texture().get_image()
	var error := image.save_png(target)
	if error != OK:
		push_error("could not save " + target)
		quit(1)
		return
	print("saved ", target, " ", image.get_size())
	quit(0)
```

- [ ] **Step 2: Capture the portrait reference**

Run:

```powershell
New-Item -ItemType Directory -Force builds/verification | Out-Null
& "E:\Godot_v4.7-rc2_win64.exe\Godot_v4.7-rc2_win64_console.exe" --path . --script res://tests/capture_screenshot.gd -- 1080 2400 builds/verification/portrait_1080x2400.png
```

Expected: `saved builds/verification/portrait_1080x2400.png`.

- [ ] **Step 3: Capture the landscape**

Run:

```powershell
& "E:\Godot_v4.7-rc2_win64.exe\Godot_v4.7-rc2_win64_console.exe" --path . --script res://tests/capture_screenshot.gd -- 2400 1080 builds/verification/landscape_2400x1080.png
```

Expected: `saved builds/verification/landscape_2400x1080.png`.

- [ ] **Step 4: Look at both screenshots**

Open both PNGs and confirm:

- The portrait shot is unchanged: the game board fills the screen, the photo fills the background.
- The landscape shot shows the **same** game board, at the **same size and the same proportions**, centred horizontally, with the photo filling the space to the left and to the right. Nothing in the UI is stretched or blurred, and no UI element spreads across the wide window.
- The background tiles and mirrors — no sideways smear.

- [ ] **Step 5: Export an AAB and check the merged manifest**

Run:

```powershell
& "E:\Godot_v4.7-rc2_win64.exe\Godot_v4.7-rc2_win64_console.exe" --headless --path . --export-release "Android" builds/android/rxchallenger.aab
```

Then check the merged manifest:

```powershell
Select-String -Path android/build/build/intermediates/merged_manifest/standardRelease/processStandardReleaseMainManifest/AndroidManifest.xml -Pattern 'screenOrientation|resizeableActivity'
```

Expected: `android:screenOrientation="fullUser"` and `android:resizeableActivity="true"`.

- [ ] **Step 6: Check the rotation on a device**

On a physical Android device, with the app installed from the export above:

1. Open the main menu in portrait, turn the device to landscape, and confirm the menu is centred on its board and the background fills the window.
2. Turn it back to portrait and confirm the layout is exactly as it was.
3. Open a case, pinch-zoom, and confirm the board's left edge does not move.
4. Go back to the menu from the case and confirm the menu is still centred (a new scene root, applied on the scene change).

- [ ] **Step 7: Commit**

```powershell
git add tests/capture_screenshot.gd
git commit -m "test: add the screenshot harness for the layout verification

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

## Self-review

**Spec coverage.** Every requirement of the spec's section "### 1. Portrait board + full-bleed background" maps to a task:

| Spec requirement | Task |
|---|---|
| Board = the scene root's own rect, no reparenting | 2 |
| `board_width = 2400 * min/max`, `board_height = 2400`, `offset_x = (visible - board) / 2` | 1 |
| `offset_x` measured against the logical viewport width | 1, 2 |
| Portrait is unchanged | 1 (`board_width_for_layout`, `board_offset_for_layout`), 4, 5 |
| Landscape: EXPAND, board forced and centred | 1, 2, 5 |
| Camera compensation: position, `reset_smoothing()`, `offset = offset_x * (1 - 1/zoom)` | 3 |
| The offset refreshed when the zoom changes (`level.gd` owns the zoom) | 3, 5 |
| The slide animations keep behaving as today | 4, 6 |
| Scenes without a camera get the offset from the node itself | 2, 4 |
| `DatabaseGlobal` gets the same treatment | 2 |
| The background: mirrored, not smeared | 7 |
| `orientation` 1 → 6, `resizable` stays true | 5 |
| The board is applied when it enters the tree and on every window size change | 2, 5 |

**Step scan.** Every step names one file, one signature or one exact value. No step says "handle edge cases" or "write tests for the above".

**Type consistency.** `board_width_for` / `board_offset_x` / `board_width_for_layout` / `board_offset_for_layout` / `apply_to_scene_root` / `camera_offset_x` / `apply_camera` / `update_camera_offset` are defined in Task 1–3 and used with the same names and the same argument order in Tasks 4–7. `scale_animation` changes from two to three parameters in Task 4 and every call site is in the same file.

**Review Focus.** All five failure modes are covered: portrait (Task 1 and Task 4), rotation (Task 5 and Task 8), the zoom (Task 3), a scene opened in landscape (Task 2's `node_added` hook and Task 8), the background smear (Task 7).

**Proportion.** The spec's landscape section is about 160 lines; this plan is a little longer, but every task carries a test file, and the test files are the deliverable that proves the numbers the spec pins.
