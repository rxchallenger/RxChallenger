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
| 2 | **Cloud progress was never restored** | `await SilentWolf.Auth.auto_login_player()` returns immediately (it only *starts* the request — verified empirically on Godot 4.7), so `cloud_load()` ran before the session existed and its result was discarded | `_ready()` now awaits `sw_session_check_complete` through `SignalTimeout.wait`, then `cloud_load()` |
| 3 | **Player stuck on the solved case** | `Win()` awaited the leaderboard submission *before* releasing the Next button | The button is released first; the leaderboard call moved into a bounded `_submit_leaderboard_score()` helper |
| 4 | **Crash in pinch-to-zoom** | `event.size` was read on `InputEventScreenTouch` / `InputEventScreenDrag`, which have no `size` property | Replaced with `events.size() <= 1` |
| 5 | **Crash on every scene teardown** | Six scripts read `get_tree().current_scene.name` in `_on_tree_exiting()`, where `current_scene` is already `null` | Null-guarded in `main_menu`, `case_select`, `exit_menu`, `settings`, `splash_screen`, `level` |
| 6 | **Type error on unknown drug names** | `Dictionary.get()` without a default returned `null` into a `String` variable | All reads wrapped in `str(... .get(key, ""))` (`level.gd`, `database.gd`) |
| 7 | **Crash on an unreadable save file** | `FileAccess.open()` result used without a null check | Null-checked in `save_data()` / `load_data()`; the loaded values are **type-validated** (`TYPE_INT`×4, `TYPE_BOOL`) and a damaged file falls back to `initialize_data()` instead of feeding nulls into the progress |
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

**Total against the pre-work checkpoint (`8cef9a7`): 184 files, +813 / −5 425.**

### Files deliberately **not** touched
- `addons/silent_wolf/**` — vendored third-party code; the missing timeout was fixed app-side instead.
- `addons/admob/**` — no concrete issue found in the plugin itself.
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

---

## 7. Validation status — what was and was not tested

> **All validation described in this report is SIMULATED.** It was produced by a deterministic viewport simulation running the real scenes and the real scripts on the desktop GPU. **No physical device testing was performed** — no Android phone, no tablet, no iOS device, and no real Web export were exercised. A Godot viewport simulation faithfully reproduces the *logical layout*, but it cannot reproduce device-specific behaviour: real GPU driver quirks, OEM notch/cutout handling, actual AdMob SDK behaviour, real network latency, Android lifecycle (backgrounding, process death) and Web export quirks.

**Simulated (verified):** layout geometry, anchoring, symmetry and on-screen containment at the six resolutions; menu slide behaviour; case-scene flow, drug selection, letter-count hints, the drug card, solving and the Next button; the database browser and the drug filter; the tip panel; the exit menu; the letterbox appearance in a real desktop window; a clean headless boot with no script errors.

**Not verified (requires a device or a real export):**
- Physical-device rendering on real Android/iOS hardware.
- Real AdMob ad loading, the rewarded-ad reward callback and banner/interstitial presentation on a device.
- A real Web export run (the web-only image-download path was exercised in code, but not against the live GitHub-hosted asset URLs in a browser).
- Live SilentWolf login / registration / cloud-sync / leaderboard round-trips (the code path is now bounded and null-checked, but the backend calls themselves were not executed against the live service).
- Android lifecycle: backgrounding, rotation lock, process death and save restoration.

---

## 8. Remaining known issues (pre-existing, deliberately not changed)

1. **Tip panel horizontal asymmetry** — 21 px left vs 33 px right gutter at the 1080 board width. Confirmed original design (see §6); changing it would alter the visual identity.
2. **Tip panel visually overlaps the virtual keyboard** on the case screen. Compared against the pre-change screenshots — this is the original layout, not a regression. Fixing it needs a design decision about whether the card should push the keyboard down or float above it.
3. **`_on_load_interstitial_pressed()` is dead code** in `level.gd` — it is connected to nothing, and it loads a *rewarded* ad using the *interstitial* unit id. Left untouched because changing ad logic without a concrete mandate is out of scope; it should either be wired to the interstitial unit or deleted.
4. **`ScriptGlobal.previous_scene` is written but never read** — six scripts assign it in `_on_tree_exiting()`; no code consumes it. Harmless, but it is dead state.
5. **The local save file is not cleared on logout** — `initialize_data()` resets the in-memory values and pushes to the cloud, but `user://save_file.save` keeps the old progress on disk. That is a business decision, left as-is.
6. **`CaseSceneValidator.gd` and `FixExportBindings.gd`** sit in the project root as developer tools. They are tracked in git; consider moving them to a `tools/` directory.
7. **Ad init ordering** — `MobileAds.initialize()` is now called before the session check, so the first banner request can still race the SDK's own init on a cold start. AdMob buffers this internally, so it is not a defect, but it is worth a look if banners appear late on first launch.

---

## 9. Future recommendations

**High value, low risk**
1. **Run a physical-device pass** on the six resolutions (or their real equivalents) before the next release — the simulation cannot cover GPU, OEM or lifecycle behaviour.
2. **Add a resolution-regression harness to the repo** as a proper test script rather than a scratch file, so every future layout change can be re-measured automatically.
3. **Wire up or delete `_on_load_interstitial_pressed()`** — it currently mislabels a rewarded ad as an interstitial.
4. **Add a Godot unit-test suite** for the pieces that are now pure logic and deserve it: `SignalTimeout.wait()` (timeout path, one-shot path, null-signal path), `SignalTimeout`-guarded cloud load/save, the save-file type validation, and `ResponsiveSlide.scale_animation()` idempotency.

**Medium value**
5. **Move the drug picture cache out of the scene** into a shared `DrugsGlobal` helper — `level.gd` and `database.gd` currently each build their own copy of the same map.
6. **Consider a virtualized drug list** for the database browser: ~1 000 buttons are all instantiated at once. A `ItemList` with filtering, or a windowed `ScrollContainer`, would cut both memory and the filter cost on low-end devices.
7. **Investigate the tip-panel / keyboard overlap** as a design task — it is the one place where the case screen is visually crowded.
8. **Profile on a low-end device** with the Godot profiler: the remaining candidates are the ~1 000 database buttons and the parallax background.

**Lower priority**
9. **Export presets** — check the Android texture compression and the Web export's file size; the project currently has no obvious texture-compression policy for the ~780 drug images.
10. **Split the case scenes** — 160 near-identical `.tscn` files with duplicated per-case overrides are the reason the stale-override bug was possible at all. Moving the shared geometry entirely into the shared board scene (which this work effectively did) makes the case scenes data-only.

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
| Auth / cloud / ads / business logic untouched without a concrete issue | ✅ the addon was left untouched; the timeout was added app-side; rewarded-ad grant still only on `on_user_earned_reward` |
| Godot 4.7 compatibility | ✅ verified on 4.7-rc2; `await` in a static function confirmed working |
| No medical data invented | ✅ the drug databases were not modified |
| Backup / Git checkpoint before significant changes | ✅ seven checkpoints, listed in §5 |
| Errors and warnings not silently ignored | ✅ each fix carries an explanatory comment; production `print()` removed |
| Nothing claimed as tested that was not tested | ✅ §7 explicitly separates simulated from device validation |
