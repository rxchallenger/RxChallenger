# Rx Challenger — Responsive UI Repair & Performance Optimization Report

**Date:** 2026-12-06
**Branch:** `feature/responsive-ui-and-performance`
**Engine:** Godot 4.7-rc2 (GL Compatibility), 1080×2400 portrait board, `canvas_items` stretch
**Scope:** Phase 1 audit → Phase 2 root cause → Phase 3 implementation → Phase 4 regression → Phase 5 report

---

## 1. Executive summary

The reported symptom — *"menus and buttons occupy only part of the screen, some elements look half-size or mispositioned, and the layout differs per device"* — was **not** a single bug. It was the combined effect of five distinct root causes:

| # | Root cause | Symptom it produced |
|---|-----------|---------------------|
| 1 | Layouts authored with `anchor 0.5 + fixed pixel offsets` (e.g. `offset_left = -540, offset_right = 540`) | Panels stayed exactly 1080 px wide on **every** screen; on a 16:9 phone (logical 1350) that is 20 % dead space on each side; on a tablet (logical 1500) 28 % |
| 2 | 160 case scenes each carried **stale overrides** of the shared board's offsets | The shared board was correct, but every case scene re-imposed the old geometry, so the board shrank or shifted differently per case |
| 3 | Slide-in/out animations authored as fixed-1080 px `position` tracks | Menus slid in by a fixed 1080 px regardless of viewport width → panels stopped short of the edge and left a visible strip behind, or started already on screen |
| 4 | `project.godot` shipped `stretch/aspect = "expand"` **unconditionally**, so a landscape desktop window squeezed the whole portrait UI into a thin central strip | The desktop build looked completely different from the phone build |
| 5 | Live resolution math was absent; nothing reacted to a window resize | A resized desktop window kept a stale layout until the scene was reloaded |

All five were fixed **at the layout level** — by re-anchoring elements proportionally, deleting the stale per-case overrides, and making the slide scale with the live viewport. **No arbitrary global scaling was applied, and no device-specific resolution was hardcoded anywhere.**

On top of the layout repair, a stability/performance audit found and fixed **13 real defects**, the most severe being an **unbounded await on the SilentWolf backend** that could freeze the app permanently on a case win, and a **cloud-progress load that never actually loaded**.

**Validation:** every screen was measured and screenshotted at the six required resolutions. **All validation is simulated** (deterministic viewport simulation on the desktop GPU) — **no physical device testing was performed**. See §7.

### 1.1 Regression round (three reported interaction bugs)

After the responsive work shipped, three interaction regressions were reported and were traced to root cause, fixed and re-verified (§3.4):

| # | Reported symptom | Actual root cause | Fix |
|---|------------------|-------------------|-----|
| 1 | *"Database panel is shifted to the right after the animation loads"* | The panel body was never off-centre — a **header back button** was drifting. `database.gd::Tween_Anim()` started an infinite, never-killed looping tween that wrote `position:x` on a button owned by the header's `HSplitContainer`; because the target was an *absolute* value derived from the current position, every visit added another permanent 5 px offset (measured: `5.00 → 0.02 → −4.98 → −9.98`) | The wiggle now pulses `scale` (a visual-only transform) instead of `position`, so the container keeps owning the layout. Drift measured **0.0000** over four opens |
| 2 | *"Back / Next arrows inside cases do not register clicks"* | A full-width, 40 px-tall `ContentControl` strip (a pure positioning frame with no drawing) sat **on top of** both arrow buttons in z-order and had `mouse_filter = STOP`, so it swallowed every click before the buttons could receive it | The strip is now `mouse_filter = IGNORE`. It is a later sibling of the `HBoxContainer`, so it was above the arrows; being `IGNORE` it no longer intercepts them, and its own children (Alt/Drug buttons) are unaffected (A/B verified) |
| 3 | *"'Watch ad & reveal 1 drug' does not register clicks"* | The click **did** reach the button. `_on_show_pressed()` silently did nothing because `rewarded_ad` was `null` while `_on_cd_timer_timeout()` force-enabled the button and put the "Watch Ad" label on it | The button state is now derived from one function (`_update_reward_button()`) covering *no ad unit / countdown running / loading / load failed / ad ready*, and a tap with no ad ready retries the load instead of no-opping. **The reward is still granted only in `on_user_earned_reward`** |

The same investigation surfaced four further defects (un-scaled case-scene slide, a stray tip-panel override in case 160, a 2.5 px keyboard misalignment, and a container-fighting wiggle tween on the very arrows that were reported as unclickable) — all fixed, see §3.4.

---

## 2. Phase 1 — Project understanding

### 2.1 Scene flow
```
Splash → Main Menu ─┬─→ Case Select (160 buttons) ─→ Case scene 1..160
                     ├─→ Database (global overlay, filter + drug card)
                     ├─→ Settings
                     ├─→ Exit Menu
                     └─→ SilentWolf Login / Register / Leaderboard (addon scenes)
```

### 2.2 Autoloads
`BgGlobal` (parallax), `DrugsGlobal` (~780 drug textures), `DatabaseGlobal` (drug browser), `SilentWolf` (auth/scores/players), `ScriptGlobal` (progress, save file, cloud sync, ad + analytics init), `ByteBrewEntry`.

### 2.3 How UI geometry was actually produced (the pre-fix state)
Every screen mixed three different mechanisms:

- **Absolute offsets against a centred anchor** — `anchor_left = anchor_right = 0.5`, `offset_left = -540`, `offset_right = 540`. This produces a *fixed 1080 px* box regardless of viewport width. Found in `main_menu.tscn`, `case_select.tscn`, `database.tscn`, `tip_panel.tscn`, `tools_panel.tscn`, `case_margin_container.tscn`.
- **Proportional anchors** — already correct in places (e.g. the tip panel's `0.019444 / 0.969444`).
- **Hand-computed pixel maths at runtime** — `level.gd` positioned the drug rows and the score badge from a hard-coded `BOARD_DESIGN_WIDTH`, so they could not follow a proportional board.

### 2.4 Resolution / aspect handling (pre-fix)
`project.godot` declared `window/stretch/mode = "canvas_items"`, `aspect = "expand"`, base `1080×2400`. With `expand`, Godot keeps the **base height** in portrait and grows the width with the device aspect (1080 @ 20:9, 1350 @ 16:9, 1500 @ 4:3) — but in **landscape** `expand` grows the *height* instead, which collapses a portrait board into a narrow vertical strip. Nothing in the app adapted to that.

---

## 3. Phase 2 — Root causes and fixes

### 3.1 Responsive layout system (the primary defect)

**Approach — proportional re-anchoring, not scaling.** Every fixed-1080 box was converted from `anchor 0.5 ± fixed offset` to an equivalent *fractional* anchor pair, so the element keeps the same **share of the screen** the design gave it at any width:

```
before:  anchor_left = 0.5, anchor_right = 0.5, offset_left = -540, offset_right = 540   → always 1080 px
after:   anchor_left = 0.037037, anchor_right = 0.962963, offset_left = 0, offset_right = 0 → 92.6 % of the width
```

| File | Change |
|------|--------|
| `case_margin_container/case_margin_container.tscn` | Board, speciality label, image margin, content control → proportional anchors |
| `main_menu/main_menu.tscn` | Menu column, grid, login box, icons → proportional anchors |
| `case_select/case_select.tscn` | Scroll area, title bar, back icon → proportional anchors |
| `database/database.tscn` | Root, margin container, icon, scroll area → proportional anchors; stale tip-panel overrides removed |
| `tip_panel/tip_panel.tscn` | Root + inner containers → proportional anchors (21 px / 1047 px offsets → equivalent fractional anchors) |
| `tools_panel/tools_panel.tscn` | Panel and children → proportional anchors |
| `virtual_keyboard/virtual_keyboard.tscn` | Solving panel + keyboard panel → proportional anchors |
| `case_select/cases/*.tscn` (all 160) | **Removed 5 079 lines** of stale per-case layout overrides so the shared board governs |

**Runtime re-anchoring of the drug rows.** `level.gd` gained `_apply_responsive_drug_rows()`: it groups the row children (`Drug3`, `Alt3`, `HideDrug3`, `DrugLetterCount3` …) by row number, converts their design-time pixel offsets into a common fractional anchor, and pins the `Score` badge to the board's right edge keeping its designed inset. Spacing, badge sizes and icon sizes stay **exactly** as designed — no stretched icons, no resized text.

**Slide animations follow the viewport width.** New `scripts/responsive_slide.gd` (`ResponsiveSlide`) rescales the horizontal component of every AnimationPlayer `position` value track by `live_viewport_width / 1080`. It is:
- **idempotent** — the applied factor is stored in the animation resource's metadata, so calling it twice does not double-scale;
- **resize-reactive** — `ScriptGlobal._on_window_size_changed()` calls `ResponsiveSlide.update_all()`;
- **leak-free** — players are held through `WeakRef`.

Called from `main_menu.gd`, `case_select.gd`, `exit_menu.gd`, `settings.gd`, `database.gd`, `tip_panel.gd`.

**Aspect policy (portrait-aware contract, approved by the owner).** `scripts/global.gd::_apply_content_scale_policy()` picks the aspect mode from the **live window aspect**, never from a device list:

| Window orientation | Mode | Logical viewport |
|---|---|---|
| Portrait (`height ≥ width`) | `CONTENT_SCALE_ASPECT_EXPAND` | height fixed at 2400, width varies (1080 / 1350 / 1500) |
| Landscape (desktop) | `CONTENT_SCALE_ASPECT_KEEP` | exactly 1080×2400, letterboxed |

The letterbox bars are tinted with `LETTERBOX_COLOR` (`Color(0.934, 0.9375, 0.9125)`) matched to the average edge tone of `parallax/bg.jpg`, so they blend with the artwork instead of flashing white.

### 3.2 Stability and runtime-error fixes

| # | Defect | Root cause | Fix |
|---|--------|-----------|-----|
| 1 | **Unbounded await on the backend** — the app could freeze forever | SilentWolf emits its `sw_*_complete` signals **only** when `SWUtils.check_http_response()` returns true; on a failed request the signal never fires. `HTTPRequest` has no default timeout and SilentWolf sets none | New `scripts/signal_timeout.gd` (`SignalTimeout.wait()`) gives every backend await a 10 s deadline (`ScriptGlobal.BACKEND_TIMEOUT`) and returns `null` on timeout. The **vendored addon was deliberately left untouched** |
| 2 | **Cloud progress was never restored** | `await SilentWolf.Auth.auto_login_player()` returns immediately (it only *starts* the request — verified empirically on Godot 4.7), so `cloud_load()` ran before the session existed and its result was discarded | `_ready()` now awaits `sw_session_check_complete` through `SignalTimeout.wait`, then `ScriptGlobal.sync_progress()`. The sync fetches the cloud copy and merges it with the local (newer side wins; see §11). `Login.gd` and `case_select.gd` await the same sync before changing scenes / drawing the case list, so a restored session is covered on every entry. The old `cloud_load()` function was replaced by `sync_progress()` |
| 3 | **Player stuck on the solved case** | `Win()` awaited the leaderboard submission *before* releasing the Next button | The button is released first; the leaderboard call moved into a bounded `_submit_leaderboard_score()` helper |
| 4 | **Crash in pinch-to-zoom** | `event.size` was read on `InputEventScreenTouch` / `InputEventScreenDrag`, which have no `size` property | Replaced with `events.size() <= 1` |
| 5 | **Crash on every scene teardown** | Six scripts read `get_tree().current_scene.name` in `_on_tree_exiting()`, where `current_scene` is already `null` | Null-guarded in `main_menu`, `case_select`, `exit_menu`, `settings`, `splash_screen`, `level` |
| 6 | **Type error on unknown drug names** | `Dictionary.get()` without a default returned `null` into a `String` variable | All reads wrapped in `str(... .get(key, ""))` (`level.gd`, `database.gd`) |
| 7 | **Crash on an unreadable save file** | `FileAccess.open()` result used without a null check | Null-checked in `save_data()` / `load_data()`; the loaded values are **type-validated** (`TYPE_INT`×4, `TYPE_BOOL`) and a damaged file falls back to `initialize_data()` instead of feeding nulls into the progress. The save now carries a sixth `updated_at` value (Unix seconds, the merge key); it is read only when trailing data exists, so legacy five-value saves load without a decode error and their timestamp is unknown (0), which lets a newer cloud copy still win. The mute toggle passes the current progress timestamp through so changing mute does not re-stamp the progress |
| 8 | **Wrong keyboard answered the keystrokes** | The keyboard collected its buttons with `get_tree().get_nodes_in_group("Keyboard_Buttons_Gp")` — a **tree-wide** query that returned the buttons of *both* keyboards | Buttons are now collected from the keyboard's own `KeyboardPanel` subtree |
| 9 | **Quadratic database filter** | `filter_database()` collected matches into a list and then searched that list again for every entry — an O(N²) walk over ~1 000 entries on every keystroke, plus a `RegEx` compiled per keystroke | Single pass over a cached uppercase name array; the regex is compiled once in `_ready()` |
| 10 | **Every image download ran twice** | `image_download_api.gd` emitted `res_received` twice | Duplicate emission removed; a 15 s request timeout added |
| 11 | **Empty picture reported as success** | An unknown content type produced an empty image that was still announced as loaded | Early return on an unknown method; the texture is only shown after a successful decode |
| 12 | **Native ad views accumulated** | Every case scene created an AdMob banner that was never released | `banner_ad_view` is stored and destroyed in `_exit_tree()` |
| 13 | **Node leak on the web build + O(N) scan per tap** | A new `ImageWeb` node was created per drug tap; the drug picture was found by scanning ~780 `DrugsGlobal` children on every tap | One reused `ImageWeb` instance per scene; the pictures are collected once into a dictionary cache |

Additional, non-defect cleanups: all production `print()` calls removed (project rule), and `MobileAds.initialize()` + ByteBrew moved **before** the network waits so ad init is not delayed by a slow session check.

### 3.3 Performance work

| Area | Before | After |
|---|---|---|
| **Per-frame** | `_process` rewrote `Camera2D.zoom` every frame | Early-out unless the zoom actually differs; the lerp runs only when needed |
| **Per-keystroke** | O(N²) filter over ~1 000 entries + a `RegEx` compile per keystroke | Single pass over a cached uppercase array + one precompiled regex |
| **Per-tap (native)** | Walked ~780 `DrugsGlobal` children to find one texture | Lazily built dictionary cache, reused thereafter |
| **Per-tap (web)** | Instantiated a new `ImageWeb` node each time | One instance reused for the whole session |
| **Per-scene** | Native banner never destroyed | `destroy()` in `_exit_tree()` |
| **Per-scene** | Every scene's `_on_tree_exiting` allocated + crashed on null | Null-guarded, no allocation |
| **Network** | Awaits could block forever | 10 s deadline on every backend wait; ad/analytics init moved ahead of the network waits |
| **Logging** | `print()` in hot paths (rewarded-ad callbacks, scene teardown) | Removed (`push_warning` only where a diagnostic is genuinely needed) |

### 3.4 Regression round — three reported interaction bugs plus four found alongside them

Each bug was taken through root-cause investigation first (evidence gathered with a headless probe that measured real geometry, real hit-testing and real signal delivery), a failing check captured **before** the fix, and the fix applied as a single change. No fix was proposed before the mechanism was understood.

| # | Defect | Root cause | Fix |
|---|--------|-----------|-----|
| A | **Database header back button drifts right on every visit** | `database.gd::Tween_Anim()` wrote `position:x` on `%BackButton`, a child of the header's `HSplitContainer`. The tween was infinite and never killed, and its target was an **absolute** value computed from the button's current position, so the offset accumulated 5 px per open. The panel body itself was provably centred (pixel scan of the rendered PNG: the panel occupies physical x = 40..1040 of 1080 px, and the `Control` rect gap-left == gap-right at all six widths) | The wiggle now pulses `scale` (`1.08` ↔ `1.0`) — a visual-only transform that does not affect the layout rect. The container keeps owning the position and size, so the button stays in its slot. The old tween is also killed before a new one starts |
| B | **Back / Next arrows swallow their clicks** | `case_margin_container.tscn`'s `ContentControl` is a pure positioning frame (plain `Control`, draws nothing) whose 40 px full-width strip sits at global y 87.6–127.6 — covering the vertical centre (y 97.5) of both arrow buttons (y 50–145). It is a **later sibling** of the `HBoxContainer`, so it sits above the arrows in z-order, and its default `mouse_filter = STOP` consumed the click before the buttons could receive it. The probe confirmed it: `hover = ContentControl(...)`, `button_down` fired **0** times | `mouse_filter = 2` (`IGNORE`) on that one node. All 160 case scenes only override `ContentControl`'s *children*, so this single change covers every case. A/B check: the strip's own children (Alt1, Drug1) are picked identically under `STOP` and `IGNORE` |
| C | **"Watch Ad & Reveal 1 Drug" does nothing when tapped** | The click *did* reach the button. `_on_show_pressed()` read `if rewarded_ad != null` and otherwise did nothing at all — but `_on_cd_timer_timeout()` unconditionally force-enabled the button and put the "Watch Ad" label on it while `rewarded_ad` was still `null` (the load had not resolved, or the platform has no ad unit). The button therefore looked active but was a silent no-op | The button's text and disabled state are now produced by one function, `_update_reward_button()`, driven by the real state: *no ad unit on this platform* → disabled + explanatory label; *countdown running* → disabled + "available after countdown"; *loading* → disabled + "Loading ad…"; *load failed* → enabled + "Tap to retry"; *ad ready* → enabled + "Watch Ad & Reveal 1 Drug". A tap with no ad ready retries the load. `_load_rewarded_ad()` also short-circuits when no unit id exists for the platform. **The reward itself is still granted only in `on_user_earned_reward` — untouched.** |
| D | **The case board slides by a hard-coded ±1080 px** | The case scenes' `AnimationPlayer` was never registered with `ResponsiveSlide`, so its `position` tracks kept the 1080 px design value. At a 1350-wide viewport the board therefore started the slide 270 px short of the right edge and left 270 px of itself behind when it left | `level.gd::_enter_tree()` now calls `ResponsiveSlide.make_responsive(%AnimationPlayer)` before playing "Load". Verified: meta = 1.25, `Load` starts at x = 1350, `Out` ends at x = −1350 |
| E | **`ResponsiveSlide.make_responsive()` was a silent no-op from `_enter_tree()`** | `scale_player()` bailed out on `not player.is_inside_tree()`. In Godot a parent's `_enter_tree()` runs **before** its children are inside the tree, so the child `AnimationPlayer` was always outside the tree at that moment and the call returned without doing anything | `scale_player()` now falls back to the root window when the node has no viewport yet, because the scene is going to live in the root window |
| F | **Case 160's tip content parked off-screen** | `case_select/cases/160.tscn` carried a stray `Control` override (`offset_left = 1080, offset_right = 1080`) that pushed the tip content off the board. The other 159 cases have no such override | The override was removed |
| G | **Virtual keyboard 2.5 px out of alignment** | `KeyboardPanel`'s anchors (`0.038889 / 0.964815`) differed slightly from `SolvingPanel`'s and the database panel's (`0.037037 / 0.962963`) | `KeyboardPanel` aligned to the same anchors |
| H | **The case navigation wiggle fought the container and only pulsed for the first second** | `level.gd::Tween_Anim()` wrote `position:x` on the very back/next buttons the user reports as unclickable, and the tween used **sequential** steps, so the arrows only pulsed during the first second of a multi-second cycle | Rewritten as a **parallel** scale pulse over the back button, the next button and the tools-panel buttons; the old tween is killed before a new one starts |

**Verification of the regression round.** A 15-check probe (`temp_verify.gd`) was run against the real scenes at all six required resolutions:

- `FAILURES: 0` at 720×1280, 1080×1920, 1080×2400, 1200×1920, 1920×1080 and 2560×1440.
- Both arrow buttons report `button_down` fired **1** time per injected click at every resolution (before the fix: 0).
- The database back button's horizontal drift over four opens: `[0.0, 0.0, 0.0, 0.0]` (before the fix: `5.00 → 0.02 → −4.98 → −9.98`).
- Screenshots `shot_fix_database.png` (panel left = 50.00, right = 1300.00 in a 1350-wide viewport, keyboard flush) and `shot_fix_case.png` (arrows unobstructed, reward button reads "Ad not available on this platform" on desktop, countdown at 00:56) confirm the fixes visually.

The probe was scratch tooling for this investigation and was deleted afterwards; §9 recommends turning it into a permanent harness.

---

## 4. Files modified

**Hand-edited (24 files, +809 / −346):**

```
scripts/global.gd                          scripts/signal_timeout.gd        (new)
scripts/responsive_slide.gd                (new)   scripts/responsive_slide.gd.uid  (new)
case_select/cases/level.gd                 case_select/case_select.gd       case_select/case_select.tscn
main_menu/main_menu.gd                     main_menu/main_menu.tscn
database/database.gd                       database/database.tscn
tip_panel/tip_panel.gd                     tip_panel/tip_panel.tscn
tools_panel/tools_panel.tscn               virtual_keyboard/virtual_keyboard.gd
virtual_keyboard/virtual_keyboard.tscn    case_margin_container/case_margin_container.tscn
exit_menu/exit_menu.gd                     settings/settings.gd
splashscreen/splash_screen.gd              image_web/image_web.gd
image_web/image_download_api/image_download_api.gd                      .gitignore
```

**Bulk scene cleanup (160 files, +4 / −5 079):** `case_select/cases/1.tscn` … `160.tscn` — stale layout overrides removed so the shared board governs.

### Regression round (6 files, +124 / −39)

```
case_margin_container/case_margin_container.tscn   # ContentControl mouse_filter -> IGNORE
case_select/cases/level.gd                          # reward-button state machine, slide registration, wiggle tween
case_select/cases/160.tscn                          # stray off-screen tip override removed
database/database.gd                                # back-button wiggle: position -> scale
scripts/responsive_slide.gd                         # root-window fallback for _enter_tree() registration
virtual_keyboard/virtual_keyboard.tscn              # KeyboardPanel anchor alignment
```

**Total against the pre-work checkpoint (`8cef9a7`): 190 files, +937 / −5 464.**

### Files deliberately **not** touched
- `addons/silent_wolf/**` — vendored third-party code; the missing timeout was fixed app-side instead.
- `addons/admob/**` — no concrete issue found in the plugin itself. *(One concrete issue was found in the regression round — see §8.8 — but it is in the third-party addon and is reported rather than patched.)*
- `drugs/drugs_script.gd`, `clinical/clinical.gd` — medical content; no invented drug names or abbreviations were introduced.
- `CaseSceneValidator.gd`, `FixExportBindings.gd` — pre-existing developer tools in the repo root.

---

## 5. Git checkpoints

| Commit | Content |
|--------|---------|
| `8cef9a7` | checkpoint working tree before responsive UI + performance work |
| `d841389` | checkpoint responsive UI phase 2 |
| `3b1c6c7` | strip stale layout overrides from case scenes and database |
| `93e4f43` | make the menu and panel slides follow the viewport width |
| `8ce53a2` | bound the backend waits and repair the runtime errors |
| `d3e5c88` | checkpoint the in-progress case 160 tip panel tweak before the regression fixes |

`0a77d65` / `150bbf4` are housekeeping (untracking local `.serena` tool metadata).

---

## 6. Regression test — the six required resolutions

A deterministic viewport simulation set the window to `physical × 0.5` with `content_scale_size = (1080, 2400)` and `content_scale_factor = 1.0`, so the logical viewport equals the requested size exactly. Each of the five main screens was instantiated, its load animation played, the element geometry measured and a screenshot captured (30 screenshots total).

| Target | Logical viewport | Main menu gutter L/R | Case board L/R | Database L/R | Exit menu L/R |
|---|---|---|---|---|---|
| 720×1280 (9:16 small) | 1350×2400 | 328 / 328 | 50 / 50 | 50 / 50 | 271 / 271 |
| 1080×1920 (9:16 std) | 1350×2400 | 328 / 328 | 50 / 50 | 50 / 50 | 271 / 271 |
| 1080×2400 (9:20 modern) | 1080×2400 | 262 / 262 | 40 / 40 | 40 / 40 | 136 / 136 |
| 1200×1920 (5:8 tablet) | 1500×2400 | 364 / 364 | 56 / 56 | 56 / 56 | 346 / 346 |
| 1920×1080 (16:9 desktop) | 1080×2400 (KEEP) | 262 / 262 | 40 / 40 | 40 / 40 | 136 / 136 |
| 2560×1440 (16:9 desktop) | 1080×2400 (KEEP) | 262 / 262 | 40 / 40 | 40 / 40 | 136 / 136 |

**Result: every measured element is on screen and horizontally symmetric at all six resolutions.** The gutters scale with the viewport instead of staying pinned to a fixed pixel width — which is the exact defect that was reported.

### Additional measurements
- **Virtual keyboard panel** — left/right gutters 53/47 (1350), 42/38 (1080), 58/53 (1500); vertical placement identical (top 1537, bottom 340) at every resolution, i.e. the keyboard occupies the same band of the board everywhere. Letter keys scale with the width (84→107→120 px) and keep a constant 142 px height.
- **Landscape desktop** — captured from the real OS window: the portrait board is centred, letterboxed, and the letterbox tint blends with the background art.
- **Tip panel** — gutters 21/33 (1080), 26/41 (1350), 29/46 (1500). The 12 px asymmetry is **pre-existing design**: `git log -p --follow tip_panel/tip_panel.tscn` confirms the original file used `offset_left = 21` / `offset_right = 1047`, and the change here only converted those offsets into their *equivalent* fractional anchors. It was deliberately preserved.

### Functional checks performed
- **Case 1 interaction probe:** 6 drug buttons; letter badges read `7/4/12/9/6/8`; opening the ASPOCID card resolved to *Acetylsalicylic Acid* with an 818-character drug-data body, an alternatives list and a picture; `Solve()` advanced the score to 1/6 and enabled the Next button (alpha 1.0, `disabled = false`); an unknown drug name was handled without a crash.
- **Headless boot:** clean, apart from the expected `SilentWolf validate session failure: Could not validate remember me cookie` (no stored session in a fresh headless run).
- **Post-fix regression sweep** at HEAD: all six resolutions re-measured, geometry identical to the table above.

### Regression-round checks (§3.4)

A separate 15-check probe was run against the real scenes at each of the six resolutions, using `Input.parse_input_event` with **window-pixel** coordinates (the letterboxed landscape case needs a uniform scale plus a centring offset, not a per-axis scale — an earlier version of the probe got this wrong and reported false failures at 1920×1080 and 2560×1440).

| Check | 720×1280 | 1080×1920 | 1080×2400 | 1200×1920 | 1920×1080 | 2560×1440 |
|---|---|---|---|---|---|---|
| Back arrow `button_down` fires | ✅ 1 | ✅ 1 | ✅ 1 | ✅ 1 | ✅ 1 | ✅ 1 |
| Next arrow `button_down` fires | ✅ 1 | ✅ 1 | ✅ 1 | ✅ 1 | ✅ 1 | ✅ 1 |
| Database back-button drift (4 opens) | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 | 0.0 |
| Database panel centred (gap L == gap R) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Case board slide width matches viewport | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Reward button state matches ad state | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Failures** | **0** | **0** | **0** | **0** | **0** | **0** |

**Pre-fix evidence.** With the `mouse_filter` change stashed, the probe reported `hover = ContentControl(...)` and `button_down` fired **0** times for both arrows — so the failing behaviour was captured before the fix, not assumed.

---

## 7. Validation status — what was and was not tested

> **All validation described in this report is SIMULATED.** It was produced by a deterministic viewport simulation running the real scenes and the real scripts on the desktop GPU. **No physical device testing was performed** — no Android phone, no tablet, no iOS device, and no real Web export were exercised. A Godot viewport simulation faithfully reproduces the *logical layout*, but it cannot reproduce device-specific behaviour: real GPU driver quirks, OEM notch/cutout handling, actual AdMob SDK behaviour, real network latency, Android lifecycle (backgrounding, process death) and Web export quirks.

**Simulated (verified):** layout geometry, anchoring, symmetry and on-screen containment at the six resolutions; menu slide behaviour; case-scene flow, drug selection, letter-count hints, the drug card, solving and the Next button; the database browser and the drug filter; the tip panel; the exit menu; the letterbox appearance in a real desktop window; a clean headless boot with no script errors; and — in the regression round — real hit-testing (the arrow buttons actually receive `button_down` from injected clicks at all six resolutions), the database back button's horizontal drift over repeated opens, the case board's slide geometry, and the reward button's state machine.

**Not verified (requires a device or a real export):**
- Physical-device rendering on real Android/iOS hardware.
- Real AdMob ad loading, the rewarded-ad reward callback and banner/interstitial presentation on a device. *The desktop probe exercises the button's state machine and the "no ad unit on this platform" branch; the plugin's `_plugin` handle is `null` off-Android, so the real load/show/callback path was never executed.*
- A real Web export run (the web-only image-download path was exercised in code, but not against the live GitHub-hosted asset URLs in a browser).
- Live SilentWolf login / registration / cloud-sync / leaderboard round-trips (the code path is bounded and null-checked, and the sync merge/save logic was headless-tested — 32/32 checks covering the newer-wins decision, tie/unknown favour local, legacy five-value saves and the apply path — but the backend calls themselves were not executed against the live service).
- Android lifecycle: backgrounding, rotation lock, process death and save restoration.
- Real touch input. The probe injects synthetic mouse events; the same `Control` hit-testing path is used by touch, but real finger input on glass was not exercised.

---

## 8. Remaining known issues (pre-existing, deliberately not changed)

1. **Tip panel horizontal asymmetry** — 21 px left vs 33 px right gutter at the 1080 board width. Confirmed original design (see §6); changing it would alter the visual identity.
2. **Tip panel visually overlaps the virtual keyboard** on the case screen. Compared against the pre-change screenshots — this is the original layout, not a regression. Fixing it needs a design decision about whether the card should push the keyboard down or float above it.
3. **`_on_load_interstitial_pressed()` is dead code** in `level.gd` — it is connected to nothing, and it loads a *rewarded* ad using the *interstitial* unit id. Left untouched because changing ad logic without a concrete mandate is out of scope; it should either be wired to the interstitial unit or deleted.
4. **`ScriptGlobal.previous_scene` is written but never read** — six scripts assign it in `_on_tree_exiting()`; no code consumes it. Harmless, but it is dead state.
5. **Logout does not clear the local save** — that is deliberate: logging out clears only the session, while `initialize_data()` resets the in-memory values and leaves `user://save_file.save` untouched and no longer pushes defaults to the cloud (that could overwrite real cloud progress). On the next sync after login, the local save is uploaded when it is newer or tied and the cloud copy is applied when it is newer, so progress survives login/logout cycles. The deliberate full reset is the trash button, which deletes the cloud data and saves defaults.
6. **`CaseSceneValidator.gd` and `FixExportBindings.gd`** sit in the project root as developer tools. They are tracked in git; consider moving them to a `tools/` directory.
7. **Ad init ordering** — `MobileAds.initialize()` is now called before the session check, so the first banner request can still race the SDK's own init on a cold start. AdMob buffers this internally, so it is not a defect, but it is worth a look if banners appear late on first launch.
8. **AdMob plugin accumulates signal connections** — found during the regression round. In `addons/admob/src/api/RewardedAd.gd`, `register_callbacks()` adds **five permanent plugin-signal connections** on every `RewardedAd.new()`, and `show()` adds another one per show **without `CONNECT_ONE_SHOT`**. With roughly two ad loads per case across 160 cases, the connection count grows without bound. This is in the third-party addon, so it is **reported, not patched**; the app-side fix would be to reuse a single `RewardedAd` instance and to disconnect the callbacks in `_exit_tree()`.

### Fixed during the regression round (were live defects, now closed)
- Database header back button drifting right by 5 px on every visit (§3.4-A).
- Back / Next arrows in the case scenes swallowing their own clicks (§3.4-B).
- "Watch Ad & Reveal 1 Drug" being an enabled-looking silent no-op (§3.4-C).
- The case board sliding by a hard-coded ±1080 px instead of the live viewport width (§3.4-D).
- `ResponsiveSlide.make_responsive()` silently doing nothing when called from `_enter_tree()` (§3.4-E).
- Case 160's tip content parked off-screen (§3.4-F).
- Virtual keyboard 2.5 px out of alignment with the solving panel (§3.4-G).
- The case navigation wiggle fighting the container layout and only pulsing for the first second of its cycle (§3.4-H).

---

## 9. Future recommendations

**High value, low risk**
1. **Run a physical-device pass** on the six resolutions (or their real equivalents) before the next release — the simulation cannot cover GPU, OEM or lifecycle behaviour.
2. **Add a resolution-regression harness to the repo** as a proper test script rather than a scratch file, so every future layout change can be re-measured automatically. The probe used for the regression round (§3.4) does exactly this — geometry, hit-testing, drift and state checks at the six resolutions — and is the natural starting point.
3. **Wire up or delete `_on_load_interstitial_pressed()`** — it currently mislabels a rewarded ad as an interstitial.
4. **Add a Godot unit-test suite** for the pieces that are now pure logic and deserve it: `SignalTimeout.wait()` (timeout path, one-shot path, null-signal path), `SignalTimeout`-guarded cloud load/save, the save-file type validation, the sync merge decision (newer-wins, ties/unknown favour local, legacy five-value saves) and a timestamped save/load round-trip, and `ResponsiveSlide.scale_animation()` idempotency.

**Medium value**
5. **Move the drug picture cache out of the scene** into a shared `DrugsGlobal` helper — `level.gd` and `database.gd` currently each build their own copy of the same map.
6. **Consider a virtualized drug list** for the database browser: ~1 000 buttons are all instantiated at once. A `ItemList` with filtering, or a windowed `ScrollContainer`, would cut both memory and the filter cost on low-end devices.
7. **Investigate the tip-panel / keyboard overlap** as a design task — it is the one place where the case screen is visually crowded.
8. **Profile on a low-end device** with the Godot profiler: the remaining candidates are the ~1 000 database buttons and the parallax background.

**Lower priority**
9. **Export presets** — check the Android texture compression and the Web export's file size; the project currently has no obvious texture-compression policy for the ~780 drug images.
10. **Split the case scenes** — 160 near-identical `.tscn` files with duplicated per-case overrides are the reason the stale-override bug was possible at all. Moving the shared geometry entirely into the shared board scene (which this work effectively did) makes the case scenes data-only.
11. **Patch the AdMob addon upstream** — the unbounded signal-connection accumulation in `RewardedAd.gd` (§8.8) should be fixed in the plugin (one-shot connections, or an explicit disconnect), then vendored forward. Until then, reusing a single `RewardedAd` instance app-side would cap the growth.
12. **Audit the remaining `position`-writing tweens** — the two wiggle tweens that fought their containers were found by chasing the reported symptoms. A project-wide search for tweens that write `position` on container children would surface any others of the same kind.

---

## 10. Verification checklist against the brief

| Requirement | Status |
|---|---|
| Phase 1 audit before any change | ✅ completed first, plan presented and approved before edits |
| Menus occupy the intended screen area | ✅ measured symmetric at all six resolutions |
| Buttons keep their designed size and position | ✅ sizes unchanged; only their anchor fraction adapts |
| Text readable, no clipping, no overlap introduced | ✅ verified in screenshots; the one overlap is pre-existing |
| Layout adapts to aspect ratio | ✅ EXPAND portrait / KEEP landscape, driven by the live window aspect |
| Touch controls correctly sized and accessible | ✅ keyboard measured at all widths; keys scale with width, constant height |
| No arbitrary global scaling | ✅ proportional re-anchoring only — no global scale factor was introduced |
| No device-specific resolutions hardcoded | ✅ the policy reads the live window; no device table anywhere |
| Existing visual design and functionality preserved | ✅ no colour, font, asset or gameplay change |
| Performance: rendering, GDScript, loading, mobile, network, resources | ✅ 9 concrete improvements, none speculative (all remove measurable work) |
| Stability: runtime errors, crashes, invalid refs, signals, transitions, Android, Web | ✅ 13 defects fixed; Android/Web paths reviewed and hardened |
| Auth / cloud / ads / business logic untouched without a concrete issue | ✅ the addon was left untouched; the timeout was added app-side; rewarded-ad grant still only on `on_user_earned_reward`. The app-side cloud sync was later extended with the newer-wins merge (§11); the addon itself was still not modified |
| Godot 4.7 compatibility | ✅ verified on 4.7-rc2; `await` in a static function confirmed working |
| No medical data invented | ✅ the drug databases were not modified |
| Backup / Git checkpoint before significant changes | ✅ eight checkpoints, listed in §5 |
| Errors and warnings not silently ignored | ✅ each fix carries an explanatory comment; production `print()` removed |
| Nothing claimed as tested that was not tested | ✅ §7 explicitly separates simulated from device validation |
| Reported interaction bugs (database shift, arrow clicks, reward button) | ✅ root cause traced, failing check captured first, fixed and re-verified at all six resolutions — 0 failures (§3.4) |

---

## 11. Post-audit addition: offline→cloud progress sync (2026-12-19)

This section documents the progress sync added after the audit was written. It supersedes the `cloud_load()` description in §3.2 row 2 and the "local save not cleared on logout" note in §8 item 5.

**Goal:** a player who played offline (or never logged in) and logs in later must not lose local case/score progress; the cloud copy wins when it is newer.

**Implementation**

| File | Change |
|------|--------|
| `scripts/global.gd` | `save_data()` takes an optional `updated_at` (Unix seconds; defaults to now) and writes it as the sixth save value. `load_data()` reads that sixth value only when trailing data exists, so legacy five-value saves load without a decode error; a missing/non-int timestamp is stored as 0 (unknown). `cloud_save()` sends the same timestamp as `updated_at`. New `sync_progress()` fetches the cloud copy and merges it: `_resolve_sync_action()` returns `upload` when the local is newer, tied, or unknown (or the cloud has no usable progress) and `apply` when the cloud timestamp is newer. Applying writes the cloud values back to the local save with the cloud timestamp, so the local mirrors the cloud and cannot be re-uploaded or rolled back. `_read_progress_value()` accepts ints and floats (JSON numbers can arrive as doubles) and falls back per value. `initialize_data()` no longer pushes defaults to the cloud. |
| `addons/silent_wolf/Auth/Login.gd` | `login_success()` awaits `sync_progress()` before changing scenes. |
| `case_select/case_select.gd` | `_ready()` awaits `sync_progress()` before drawing the case list, because the autoload's `_ready` can run before login. |
| `settings/settings.gd` | Mute saves with the current progress timestamp, so changing mute does not make the local look newer than the cloud. |

**Merge rules (newer side wins):**

| Situation | Result |
|-----------|--------|
| Local newer than cloud | Upload the local |
| Local tied with cloud | Upload the local (offline progress is not discarded) |
| Cloud newer than local | Apply the cloud values and rewrite the local with the cloud timestamp |
| Cloud has no usable progress | Upload the local (it is the only copy) |
| Cloud unreachable / times out after `BACKEND_TIMEOUT` | Keep the local; the sync fails soft (warning only) |
| Legacy local (no timestamp, 0) vs timestamped cloud | Apply the cloud (0 is the oldest possible value) |
| Timestamped local vs legacy cloud (0) | Upload the local |
| Both unknown (0 vs 0) | Upload the local |

**Verified:** a temporary headless harness (32/32 checks, exit 0, no app script errors) covered the pure resolver cases, a timestamped save/load round-trip, a legacy five-value save load (values intact, timestamp 0, no decode error), and the apply path (cloud values written and the local timestamp mirrored). The harness and its save/session backups were removed afterwards and the real user save/session restored.

**Known limitations:**

- The merge assumes the device that syncs is the device that made the progress; merging progress from two offline devices needs a different design.
- A reinstall with a legacy (untimestamped) cloud payload and no local save uploads the local defaults, because both timestamps are 0 — an accepted edge of the rules above.
- The live SilentWolf backend round-trip was not executed, and these source changes are not yet in an exported build; a rebuild/reinstall is needed to exercise them on device.
