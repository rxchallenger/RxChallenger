# Rx Challenger — Project Memory

## Project Overview
**Rx Challenger** is a gamified medical education application built with **Godot 4.7** targeting **Android** (primary), iOS, Web, and Desktop. Designed for pharmacy students, interns, and healthcare professionals to practice reading handwritten prescriptions.

## Core Architecture

### Global State (`scripts/global.gd` — Autoload: `ScriptGlobal`)
- `total_cases: 160`, `unlocked_cases`, `current_case`, `score`, `bus_mute_state`
- Local persistence: `user://save_file.save`
- Cloud sync via **SilentWolf** backend (auth, scores, player data)
- AdMob + ByteBrew analytics initialization

### Backend: SilentWolf Plugin (`addons/silent_wolf/`)
- **Auth**: Login, Register, Email Confirmation, Password Reset
- **Scores**: Leaderboards, player top scores
- **Players**: Cloud player data save/load
- Config: API key `kGNDcndCm8yzUmmUrSgG6wxCzhS83xi3ibIMfyw7`, Game ID `rxchallenger`

### Gameplay Flow
```
Main Menu → Case Select (160 cases) → Individual Case Scene (1-160)
```
- Each case: prescription image + 1-6 drug identification challenges
- Virtual keyboard for text input
- Progressive unlocking: complete case → unlock next

### Case Level Base Script (`case_select/cases/level.gd`)
Shared logic for all 160 cases:
- **DrugButtons** (group): Hidden initially, revealed on correct answer
- **DrugLetterButtons** (group): Show letter count hint
- **AltTextures** (group): Alternative brand names
- **HideTextures** (group): Toggle drug visibility
- **Clinical Panels**: History, Complaint, Diagnosis, Lab, Interactions
- **Countdown Timer** (60s): Enables rewarded ad hint button
- **Rewarded Ads**: "Watch a rewarded ad" → reveals 1 unsolved drug (AdMob callback verified)
- **Score/Progression**: `current_score == target_score` → win → unlock next case, cloud save, leaderboard submit

### Data Layer
| File | Purpose |
|------|---------|
| `drugs/drugs_script.gd` | ~780+ trade names → generic names + detailed drug descriptions |
| `clinical/clinical.gd` | Patient histories, complaints, diagnoses, lab values, interactions per case (160 cases) |

### Monetization (AdMob)
- **Banner**: Top of case scenes
- **Interstitial**: On case transitions
- **Rewarded**: Hint system — only grant reward on `on_user_earned_reward` callback
- Android/iOS unit IDs configured in `level.gd`

### UI/UX Systems
- **Virtual Keyboard** (`virtual_keyboard/virtual_keyboard.gd`): Filters drug database in real-time
- **Tools Panel** (`tools_panel/tools_panel.tscn`): Clinical info, timer, solved/all buttons, rewarded hint button
- **Pinch-to-zoom** on prescriptions (Camera2D + touch handling)
- **Settings**: Mute, data reset (local + cloud), cloud sync

### Autoloads (project.godot)
| Name | Path |
|------|------|
| `BgGlobal` | `*res://parallax/bg.tscn` |
| `DrugsGlobal` | `*res://drugs/drugs.tscn` |
| `DatabaseGlobal` | `*res://database/database.tscn` |
| `SilentWolf` | `*uid://uioaoxcohtcr` |
| `ScriptGlobal` | `*res://scripts/global.tscn` |
| `ByteBrewEntry` | `*res://ios/plugins/ByteBrewEntry.gd` |

### Project Settings
- **Renderer**: GL Compatibility (mobile)
- **Resolution**: 1080×2400, stretch mode `canvas_items`, aspect `expand`
- **Orientation**: Portrait
- **FPS**: 30, low processor mode
- **Physics**: 30 ticks/sec

## Key Files Reference
```
scripts/global.gd                    # Global state, save/load, cloud sync
case_select/cases/level.gd           # Base case logic (ALL cases inherit)
case_select/cases/[1-160].tscn       # Individual case scenes
drugs/drugs_script.gd                # Drug database (trade→generic + info)
clinical/clinical.gd                 # Clinical data per case
virtual_keyboard/virtual_keyboard.gd # Keyboard + database filter
tools_panel/tools_panel.tscn         # Bottom tools UI
addons/silent_wolf/                  # Auth, scores, players, cloud
addons/admob/                        # AdMob integration
```

## Development Notes
- **Medical Accuracy**: Never invent drug names/abbreviations. Data sourced from real prescriptions.
- **Ad Compliance**: Rewarded ads only grant on successful callback. UI clearly states "Watch a rewarded ad."
- **Performance**: 30 FPS target, object pooling not yet implemented, per-frame work minimized.
- **Cross-platform**: Android primary, iOS/Web/Desktop tested. Web hides native features.

## Common Tasks
- **Add new case**: Duplicate `1.tscn`, update prescription image, drug buttons, clinical data
- **Add drug**: Add to `drugs_script.gd` dictionaries (generic_dictionary, drugdata_dictionary, alternatives_dictionary)
- **Modify progression**: Adjust `total_cases`, `unlocked_cases` logic in `global.gd` and `level.gd`
- **Ad units**: Update in `level.gd` `_on_load_banner_pressed` / `_on_load_interstitial_pressed`