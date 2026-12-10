# Banner ad — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The banner ad loads and shows at the top of the case screens, instead of never arriving.

**Architecture:** One app-wide `scripts/banner_manager.gd` autoload owns the banner. It initialises the AdMob SDK itself and waits for the SDK's `OnInitializationCompleteListener` before it creates the `AdView`, so the request can no longer race the initialisation. The banner is an **anchored adaptive banner** (`AdSize.get_current_orientation_anchored_adaptive_banner_ad_size(AdSize.FULL_WIDTH)`) instead of the fixed `AdSize.LEADERBOARD` (728×90 dp), which is the reason the banner never arrives. `case_select/cases/level.gd` asks the manager to show and hide the banner; it no longer owns an ad view.

**Tech Stack:** Godot 4.7-rc2, GDScript, the Poing Studios Godot AdMob addon v1.0.1 (`addons/admob/`), headless GDScript unit tests driven by `tests/run_tests.ps1`.

**Spec:** `docs/superpowers/specs/2026-12-08-android-large-screen-r8-banner-design.md` — sections "### 3. Banner" and "### 4. Other defects".

## Global Constraints

- The banner unit id is `ca-app-pub-3213953831362227/4065942055` on Android and `ca-app-pub-3940256099942544/2934735716` on iOS. The rewarded unit id `ca-app-pub-3213953831362227/8327570866` belongs to the **rewarded** ad and is not touched by this plan.
- The **rewarded ad path is not touched**: `RewardedAdLoader`, `_load_rewarded_ad()`, `on_rewarded_ad_loaded` and `on_rewarded_ad_failed_to_load` stay exactly as they are.
- The banner keeps its current `AdPosition.Values.TOP` placement and its current behaviour: **visible in the cases, not in the menus**.
- `AdView` extends `MobileSingletonPlugin`, which extends `RefCounted` — it is **not** a Godot `Node` and **not** a `Control`. The plugin's Java side creates a native Android view. It is therefore not affected by the board, and nothing may `queue_free()` it.
- The `AdView` must stay **alive** for as long as the banner is on screen. The autoload holds the reference, so it survives every scene change.
- The banner is created **only after** `MobileAds.initialize()` reports completion. `MobileAds.initialize()` is called **once**, by the manager — `scripts/global.gd` must not call it a second time, or the one-shot completion signal is connected twice.
- The AdMob plugin only exists on Android and iOS. Off-device `AdSize.get_current_orientation_anchored_adaptive_banner_ad_size()` returns `AdSize.new(0, 0)` and `AdView.new()` creates an object that does nothing, so the manager must refuse to create a banner of size 0 — otherwise it would request an ad of no size on every platform without the plugin.
- The `print()` calls in the manager are **required by the spec**: they are what `adb logcat` shows. They are not stray debugging output.
- No secrets in code. No new dependencies. Godot `4.7.rc2` only.

## Review Focus

Five failure modes the spec implies. Each one gets a check in the task that owns the code.

1. **The request races the SDK initialisation.** The banner is requested before `MobileAds.initialize()` has finished, and the request is dropped. → Task 1 (`show_banner()` before the completion callback creates nothing) and Task 2 (the SDK is initialised exactly once, by the manager).
2. **The size does not fit the device.** A fixed 728×90 dp leaderboard on a 360 dp wide phone is too wide; the SDK refuses it and the ad never arrives. → Task 1 (the anchored adaptive size is used) and Task 3 (`adb logcat` shows the requested size).
3. **The banner leaks across scenes.** The banner stays on screen in the menus, or a new native view is created on top of the old one every time a case is opened. → Task 1 (one view, `hide()` instead of `destroy()`) and Task 2 (`show_banner()` in the case, `hide_banner()` in `_exit_tree()`).
4. **A rotation leaves a banner of the wrong size.** The anchored adaptive size is per-orientation, so the old view is the wrong height after the rotation. → Task 1 (the view is destroyed and recreated when the size changes).
5. **The ad silently fails.** Nothing is logged, so a device-side failure looks exactly like the bug this plan fixes. → Task 1 (the request, the load and the failure are all printed with the AdMob error code and message).

---

## File structure

| File | Responsibility |
|------|----------------|
| `scripts/banner_manager.gd` | **New.** The banner lifecycle: the SDK initialisation, the unit id, the adaptive size, the create/destroy on rotation, the diagnostics, and the public `show_banner()` / `hide_banner()`. |
| `project.godot` | **Modified.** Register the `BannerManager` autoload **before** `ScriptGlobal`, so the ad SDK is still initialised before the network calls. |
| `scripts/global.gd` | **Modified.** Drop its own `MobileAds.initialize()` — the manager owns the SDK initialisation now. |
| `case_select/cases/level.gd` | **Modified.** Ask the manager to show and hide the banner; drop the per-scene ad view and the dead interstitial function. |
| `CLAUDE.md` | **Modified.** The monetization section and the "Ad units" task no longer claim an interstitial exists. |
| `tests/test_banner_manager.gd` | **New.** The lifecycle test. |

---

### Task 1: The banner manager

**Files:**
- Create: `scripts/banner_manager.gd`
- Test: `tests/test_banner_manager.gd`

**Interfaces:**
- Consumes: the AdMob addon's `MobileAds.initialize(listener)`, `OnInitializationCompleteListener`, `AdSize.get_current_orientation_anchored_adaptive_banner_ad_size(width)`, `AdView.new(unit_id, size, position)`, `AdView.load_ad(request)`, `AdView.show()`, `AdView.hide()`, `AdView.destroy()`, `AdListener`.
- Produces: the autoload `BannerManager` (`/root/BannerManager`, script `scripts/banner_manager.gd`, **no `class_name`** — the autoload and the script must not share a name) with:
  - `func show_banner() -> void`
  - `func hide_banner() -> void`
  - `func _on_initialization_complete(status : InitializationStatus) -> void`
  - `func _on_window_size_changed() -> void`
  - `func _current_ad_size() -> AdSize` — the one function a test replaces
  - `func _create_ad_view() -> void` and `func _destroy_ad_view() -> void` — the two functions a test observes

- [ ] **Step 1: Write the failing test**

`tests/test_banner_manager.gd`:

```gdscript
extends SceneTree

const Support := preload("res://tests/test_support.gd")


class FakeBannerManager extends preload("res://scripts/banner_manager.gd"):
	## A manager with a banner size and a unit id that do not need the AdMob
	## plugin.
	var fake_size : AdSize = AdSize.new(320, 50)
	var created_sizes : Array[Vector2i] = []
	var destroyed_count : int = 0

	func _current_ad_size() -> AdSize:
		return fake_size

	func _banner_unit_id() -> String:
		return "ca-app-pub-test/1"

	func _create_ad_view() -> void:
		created_sizes.append(Vector2i(fake_size.width, fake_size.height))
		super._create_ad_view()

	func _destroy_ad_view() -> void:
		destroyed_count += 1
		super._destroy_ad_view()


var _t := Support.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var manager := FakeBannerManager.new()
	get_root().add_child(manager)
	await process_frame

	# The request must not race the SDK initialisation.
	manager.show_banner()
	_t.check(manager.created_sizes.is_empty(), "no banner is created before the SDK is ready")

	# The completion callback creates it.
	manager._on_initialization_complete(null)
	_t.check_equal(manager.created_sizes.size(), 1, "the banner is created when the SDK reports completion")
	_t.check_equal(float(manager.created_sizes[0].x), 320.0, "the banner uses the adaptive width")
	_t.check_equal(float(manager.created_sizes[0].y), 50.0, "the banner uses the adaptive height")

	# Hiding keeps the view alive: the manager owns it across scene changes.
	manager.hide_banner()
	manager.show_banner()
	_t.check_equal(manager.created_sizes.size(), 1, "showing the banner again reuses the view")

	# A rotation changes the anchored adaptive size: the view is recreated.
	manager.fake_size = AdSize.new(468, 60)
	manager._on_window_size_changed()
	_t.check_equal(manager.destroyed_count, 1, "the old view is destroyed on a size change")
	_t.check_equal(manager.created_sizes.size(), 2, "a new view is created with the new size")
	_t.check_equal(float(manager.created_sizes[1].x), 468.0, "the new view has the new width")
	_t.check_equal(float(manager.created_sizes[1].y), 60.0, "the new view has the new height")

	# A size change that does not change the size keeps the view.
	manager._on_window_size_changed()
	_t.check_equal(manager.destroyed_count, 1, "an unchanged size keeps the view")

	# The unit id is resolved per platform, and there is none where the
	# platform has no banner unit.
	var plain := preload("res://scripts/banner_manager.gd").new()
	if OS.get_name() == "Android":
		_t.check_equal(plain._banner_unit_id(), "ca-app-pub-3213953831362227/4065942055", "the Android banner unit id")
	elif OS.get_name() == "iOS":
		_t.check_equal(plain._banner_unit_id(), "ca-app-pub-3940256099942544/2934735716", "the iOS banner unit id")
	else:
		_t.check_equal(plain._banner_unit_id(), "", "there is no banner unit id on this platform")
	plain.free()

	manager.queue_free()
	await process_frame
	_t.report(self)
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: FAIL — `Could not preload resource file "res://scripts/banner_manager.gd"`.

- [ ] **Step 3: Write `scripts/banner_manager.gd`**

```gdscript
extends Node
## One app-wide banner ad.
##
## The banner belongs to this autoload, not to a case scene.  The plugin's
## Java side creates a native Android view and places it in the activity at
## the requested AdPosition, so the banner is not a Godot control and the
## game board does not affect it.
##
## The AdView is a RefCounted that the plugin keeps alive through its signal
## connections, so it must not be freed while the banner is on screen.  This
## autoload holds the reference for the whole session; the case scenes only
## show and hide it.
##
## The script has no class_name on purpose: a script whose class_name equals
## its autoload name is a parse error ("Class 'X' hides an autoload
## singleton").

## The banner unit id of the Android app.
const ANDROID_UNIT_ID := "ca-app-pub-3213953831362227/4065942055"

## The banner unit id of the iOS build.  It is Google's public test id.
const IOS_UNIT_ID := "ca-app-pub-3940256099942544/2934735716"

var _ad_view : AdView = null
var _ad_view_size : AdSize = null
var _initialized := false
var _requested := false


func _ready() -> void:
	# The SDK is initialised here and nowhere else: the banner is only
	# requested after the completion callback, so the request can no longer
	# race the initialisation.
	var listener := OnInitializationCompleteListener.new()
	listener.on_initialization_complete = _on_initialization_complete
	MobileAds.initialize(listener)
	get_window().size_changed.connect(_on_window_size_changed)


## Shows the banner.
##
## The view is created as soon as the SDK is ready.  Calling this again while
## the banner is already there only shows it.
func show_banner() -> void:
	_requested = true
	if _ad_view != null:
		_ad_view.show()
		return
	if _initialized:
		_ensure_banner()


## Hides the banner.
##
## The view is not destroyed: it is owned by this autoload and it survives
## every scene change, so returning to a case does not pay for a new native
## view.
func hide_banner() -> void:
	_requested = false
	if _ad_view != null:
		_ad_view.hide()


## The SDK finished initialising.  The banner is created now, if it was
## asked for.
func _on_initialization_complete(_status : InitializationStatus) -> void:
	_initialized = true
	if _requested:
		_ensure_banner()


## The anchored adaptive banner size is per-orientation, so a rotation
## leaves the view with the wrong height.  The view is destroyed and
## recreated with the new size.
func _on_window_size_changed() -> void:
	if _ad_view == null:
		return
	var size := _current_ad_size()
	if size == null or _ad_view_size == null:
		return
	if size.width == _ad_view_size.width and size.height == _ad_view_size.height:
		# The size did not change, the banner that is on screen is still
		# the right one.
		return
	_destroy_ad_view()
	if _requested:
		_ensure_banner()


## Creates the banner if it does not exist yet.
func _ensure_banner() -> void:
	if _ad_view == null:
		_create_ad_view()


## The banner unit id of the current platform.  Empty when the platform has
## no banner unit, so that no ad is requested at all.
func _banner_unit_id() -> String:
	if OS.get_name() == "Android":
		return ANDROID_UNIT_ID
	if OS.get_name() == "iOS":
		return IOS_UNIT_ID
	return ""


## The size the banner is created with.
##
## The anchored adaptive banner size is the widest banner the device can
## actually fill in the current orientation.  The old fixed size,
## AdSize.LEADERBOARD (728x90 dp), is wider than most phones and is the
## reason the banner never arrived.
##
## It is a function so that a test can replace it: the AdMob plugin only
## exists on a device.
func _current_ad_size() -> AdSize:
	return AdSize.get_current_orientation_anchored_adaptive_banner_ad_size(AdSize.FULL_WIDTH)


## Creates the native banner view and loads an ad into it.
func _create_ad_view() -> void:
	var unit_id := _banner_unit_id()
	if unit_id.is_empty():
		return
	var size := _current_ad_size()
	if size == null or size.width <= 0 or size.height <= 0:
		# The AdMob plugin is not there, so there is no banner to create.
		return
	print("banner: requesting unit %s at %dx%d" % [unit_id, size.width, size.height])
	_ad_view = AdView.new(unit_id, size, AdPosition.Values.TOP)
	_ad_view_size = size
	_ad_view.ad_listener.on_ad_loaded = _on_ad_loaded
	_ad_view.ad_listener.on_ad_failed_to_load = _on_ad_failed_to_load
	_ad_view.ad_listener.on_ad_impression = _on_ad_impression
	_ad_view.show()
	_ad_view.load_ad(AdRequest.new())


## Destroys the native banner view.
func _destroy_ad_view() -> void:
	if _ad_view == null:
		return
	_ad_view.destroy()
	_ad_view = null
	_ad_view_size = null


func _on_ad_loaded() -> void:
	print("banner: the ad loaded")


func _on_ad_impression() -> void:
	print("banner: the ad was shown")


func _on_ad_failed_to_load(load_ad_error : LoadAdError) -> void:
	push_warning("banner: the ad failed to load, code %d, %s" % [load_ad_error.code, load_ad_error.message])
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: all test files pass, including `test_banner_manager.gd` (7 checks).

- [ ] **Step 5: Commit**

```powershell
git add scripts/banner_manager.gd tests/test_banner_manager.gd
git commit -m "feat: add the app-wide banner manager

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: Wire the manager into the app

**Files:**
- Modify: `project.godot` (register the autoload `BannerManager`)
- Modify: `scripts/global.gd` (drop its own `MobileAds.initialize()`)
- Modify: `case_select/cases/level.gd` (show/hide the banner, drop the per-scene view, drop the dead interstitial function)
- Modify: `CLAUDE.md` (the monetization section and the "Ad units" task)

**Interfaces:**
- Consumes: `BannerManager.show_banner()`, `BannerManager.hide_banner()`.
- Produces: none.

- [ ] **Step 1: Register the autoload in `project.godot`**

In the `[autoload]` section, add one line **before** the `ScriptGlobal` line, so the ad SDK is still initialised before the network calls that `ScriptGlobal._ready()` starts:

```
BannerManager="*res://scripts/banner_manager.gd"
```

- [ ] **Step 2: Hand the SDK initialisation to the manager**

In `scripts/global.gd`, in `_ready()`, replace

```gdscript
	# Ads and analytics are started before the network calls: the session
	# check can take a moment and the ads have to be ready as early as
	# possible.
	MobileAds.initialize()
```

with

```gdscript
	# Analytics are started before the network calls: the session check can
	# take a moment.  The ad SDK is initialised by the BannerManager, which
	# needs the completion callback before it can request a banner.
```

The `ByteBrew` block that follows stays exactly as it is.

- [ ] **Step 3: Show the banner in the case and hide it on the way out**

In `case_select/cases/level.gd`:

- Delete the member `var banner_ad_view :AdView = null` (line 34).
- In `_ready()`, replace the call `_on_load_banner_pressed()` with:

```gdscript
	# The banner belongs to the BannerManager autoload: it survives the scene
	# change and is only shown while a case is open.
	BannerManager.show_banner()
```

- Delete the whole function `_on_load_banner_pressed()` (the one that creates an `AdView` with `AdSize.LEADERBOARD`).
- Delete the whole function `_on_load_interstitial_pressed()`. It is dead code: nothing calls it, and it loads a **rewarded** ad against the **rewarded** unit id `…/8327570866`, which would show a rewarded ad where an interstitial is expected. No interstitial unit id is invented to replace it.
- Replace `_exit_tree()` with:

```gdscript
func _exit_tree() -> void:
	# The banner view is owned by the BannerManager autoload and survives the
	# scene change; it is only hidden here.
	var manager := get_node_or_null("/root/BannerManager")
	if manager != null:
		manager.hide_banner()
```

- [ ] **Step 4: Correct `CLAUDE.md`**

In the "### Monetization (AdMob)" section, replace the bullet

```
- **Interstitial**: On case transitions
```

with

```
- **Interstitial**: Not wired up — no interstitial ad is shown and no interstitial unit id exists
```

and replace the bullet

```
- **Banner**: Top of case scenes
```

with

```
- **Banner**: Top of case scenes — one app-wide banner, owned by the `BannerManager` autoload
```

In the "## Common Tasks" section, replace the bullet

```
- **Ad units**: Update in `level.gd` `_on_load_banner_pressed` / `_on_load_interstitial_pressed`
```

with

```
- **Ad units**: Banner in `scripts/banner_manager.gd` (`ANDROID_UNIT_ID` / `IOS_UNIT_ID`), rewarded ad in `case_select/cases/level.gd` (`_get_rewarded_ad_unit_id`)
```

- [ ] **Step 5: Check that the old code is gone**

Run:

```powershell
Select-String -Path case_select/cases/level.gd -Pattern 'banner_ad_view|_on_load_banner_pressed|_on_load_interstitial_pressed|AdSize.LEADERBOARD'
Select-String -Path scripts/global.gd -Pattern 'MobileAds.initialize'
```

Expected: both commands print nothing.

- [ ] **Step 6: Run the tests**

Run: `powershell -ExecutionPolicy Bypass -File tests/run_tests.ps1`
Expected: all test files pass.

- [ ] **Step 7: Commit**

```powershell
git add project.godot scripts/global.gd case_select/cases/level.gd CLAUDE.md
git commit -m "fix: load the banner through the app-wide banner manager

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: Check the banner on a device

**Files:**
- Modify: none (verification only).

**Interfaces:**
- Consumes: the banner manager from Task 1 and the wiring from Task 2.

- [ ] **Step 1: Export a release build**

Run:

```powershell
& "E:\Godot_v4.7-rc2_win64.exe\Godot_v4.7-rc2_win64_console.exe" --headless --path . --export-release "Android" builds/android/rxchallenger.aab
```

Expected: the export succeeds. `export_presets.cfg` must keep `plugins/AdMob=true` — without it the AdMob plugin is not in the APK and there is nothing to initialise.

- [ ] **Step 2: Watch the log while a case is opened**

```powershell
adb logcat -c
# install the build, start the app and open a case
adb logcat | Select-String -Pattern "banner:"
```

Expected lines, in this order:

```
banner: requesting unit ca-app-pub-3213953831362227/4065942055 at 320x50
banner: the ad loaded
```

`320x50` is the typical anchored adaptive banner size in dp. The width must be the width of the device, not 728 — a request of `728x90` means the old code is still running.

If the second line is missing and a warning appears instead:

```
banner: the ad failed to load, code 3, No fill
```

then the request itself is fine and the AdMob account has no fill for this placement. That is not a code failure; the requested unit id and the error code in the log are what AdMob support needs.

- [ ] **Step 3: Check the banner on the screen**

On the device, in a case:

1. The banner is at the **top** of the screen, above the game board, and it is full-width on a phone and wider on a tablet.
2. It is **not** visible in the main menu, the case select screen or the settings screen.
3. Going from a case back to the menu and into another case shows exactly **one** banner, not two.
4. Turning the device rotates the app and the banner comes back with the new height (it is destroyed and recreated).

- [ ] **Step 4: Check the rewarded ad still works**

Open a case, let the countdown run out and use the rewarded hint button.

Expected: the rewarded ad plays exactly as before. This is the control: the rewarded path is untouched by this plan, so any difference there means something else changed.

- [ ] **Step 5: Record the result**

```powershell
git commit --allow-empty -m "docs: record the banner ad device check

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

The message must contain: the requested unit id and size from the log, the load result, and whether the banner appeared at the top of a case.

---

## Self-review

**Spec coverage.** Every point of the spec's "### 3. Banner" maps to a task: the app-wide manager and the `OnInitializationCompleteListener` (Task 1 and Task 2), the anchored adaptive size replacing `AdSize.LEADERBOARD` (Task 1), the destroy-and-recreate on a rotation (Task 1), the `AdView` staying alive in the autoload and not being affected by the board (Task 1 and Task 2), `level.gd` calling `show_banner()` / `hide_banner()` with the placement and behaviour unchanged (Task 2), the rewarded path untouched (the Global Constraints and Task 3), and the `AdListener` printing the request, the load, the impression and the error code and message (Task 1). The spec's "### 4. Other defects" is covered: the dead `_on_load_interstitial_pressed()` is removed and `CLAUDE.md` is corrected (Task 2), and no interstitial unit id is invented.

**Step scan.** Every step names one file, one command and one checkable result. The unit ids, the listener methods, the meta names and the diagnostics are given verbatim because they are values the implementer cannot derive.

**Type consistency.** `show_banner()` / `hide_banner()` are defined in Task 1 and used in Task 2. The four overridable functions (`_current_ad_size`, `_create_ad_view`, `_destroy_ad_view`, `_banner_unit_id`) are the same names in the script and in the test's fake subclass. `AdSize`, `AdView`, `AdPosition`, `AdListener`, `AdRequest`, `LoadAdError`, `InitializationStatus` and `OnInitializationCompleteListener` are all existing `class_name`s of the addon and are already in `.godot/global_script_class_cache.cfg`.

**Review Focus.** All five failure modes are exercised: the initialisation race (Task 1's first check), the size (Task 1's size checks and Task 3's log line), the leak across scenes (Task 1's "showing the banner again reuses the view" and Task 3's "exactly one banner"), the rotation (Task 1's size-change checks and Task 3's step 4), and the silent failure (Task 1's `_on_ad_failed_to_load` and Task 3's log check).

**Known limitation, not fixed.** The addon's `getSafeArea()` only reads the cutout insets when the deprecated `systemUiVisibility` bits are set, so on modern Android it returns empty insets and the banner margins are 0. With `screen/edge_to_edge=true` the banner can therefore sit under the status bar. The plugin exposes no margin API in this version and its AAR cannot be patched without forking it, so this is recorded and not fixed.

**Proportion.** The plan is shorter than the spec. It gives the exact API calls, the exact ids and the exact state machine; the only judgement the implementer has to make is the wording of the diagnostic strings.
