# R8 Optimization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Android release build runs R8 with resource shrinking, keeps the AdMob plugin registered and keeps the AdMob application id in the manifest, and the size trade-off of `shrinkResources` is recorded as a number.

**Architecture:** Godot 4.7 has no R8 option anywhere — not in the export preset, not in the editor, not in the shipped Android build template — so R8 is enabled inside a customised Android build template. The template itself stays git-ignored (it is version-locked to the Godot build and would go stale on every engine upgrade); a version-controlled PowerShell script patches it, writes the keep rules and re-asserts the AdMob application id. The script is idempotent, because a template reinstall wipes the patch.

**Tech Stack:** Godot 4.7-rc2 Android export, Gradle 8 (the template's wrapper), R8 / ProGuard, Android SDK + JDK 17 (installed locally), PowerShell 7.

**Spec:** `docs/superpowers/specs/2026-12-08-android-large-screen-r8-banner-design.md` (sections "2. R8", "4. Other defects", "Verification" item 3).

## Global Constraints

- The Android build template stays **git-ignored**. Only `tools/*.ps1` is version-controlled. `git check-ignore android/build/build.gradle` must keep reporting it as ignored.
- The setup script must be **idempotent**: running it twice must produce the same files, and running it after a template reinstall must re-apply the patch.
- The AdMob **application id** `ca-app-pub-3213953831362227~1192560885` is a **public** identifier — it ships inside every APK's manifest. It is written into the script as a constant. No other identifier, key or password goes into the script, into the repository or into the manifest.
- The keep rules are exactly the six rules the spec pins. The `org.godotengine.plugin.**` rule is **not optional**: the engine instantiates the plugin classes *by name from the merged manifest*, so without it R8 strips the registration and the app shows no ads at all.
- `shrinkResources` is the **first switch to drop** if the smoke test shows a missing splash or theme. The script therefore has a switch that turns it off without touching anything else.
- The release build's **signing configuration must survive** the patch. The script may only add lines to the `release` block of `buildTypes`; it must not touch `signingConfigs`.
- The rewarded ad path is the on-device proof that the plugin is still registered after R8. It is not modified by this plan.
- No secrets in code. No new dependencies. Godot `4.7.rc2` only.

## Review Focus

Five failure modes the spec implies. Each one gets a check in the task that owns the code.

1. **The build template is reinstalled after a Godot upgrade.** The patch, the keep rules and the AdMob application id are all wiped, and the app silently ships without R8 and without ads — with no error anywhere. → Task 1 (the script re-applies everything) and Task 2 (the verification script checks all three).
2. **R8 strips the plugin registration.** The app starts and then shows no ads at all — the same symptom the banner plan fixes. → Task 3 (the merged manifest must still carry `org.godotengine.plugin.v1.PoingGodotAdMob`).
3. **R8 strips the Godot engine classes** that GDScript reaches by reflection (`org.godotengine.godot.**`). The app crashes or shows a black screen at startup. → Task 1 (the keep rules) and Task 3 (the on-device smoke test).
4. **`shrinkResources` removes the splash theme or a style** from `res/`. The app starts with a black screen or a broken launch icon. → Task 3 (the smoke test) and the `-NoShrinkResources` switch.
5. **The patch breaks the release signing.** The AAB is signed with the wrong key and Play rejects it. → Task 2 (the verification script checks that `signingConfig signingConfigs.release` is still in the `release` block).

---

## File structure

| File | Responsibility |
|------|----------------|
| `tools/setup_android_build.ps1` | **New.** Installs the Android build template if it is missing, patches the `release` build type for R8, writes the keep rules and re-asserts the AdMob application id. Idempotent. |
| `tools/verify_android_build.ps1` | **New.** Checks the patched template: the three R8 switches, the six keep rules, the AdMob application id, the untouched signing config and that the template is still git-ignored. Prints PASS/FAIL per check, exits non-zero on any failure. |
| `android/build/build.gradle` | **Generated, git-ignored.** Patched by the setup script. |
| `android/build/proguard-rules.pro` | **Generated, git-ignored.** Written by the setup script. |
| `android/build/src/main/AndroidManifest.xml` | **Generated, git-ignored.** The AdMob application id is re-asserted by the setup script. |
| `CLAUDE.md` | **Modified.** A short "Android build" section pointing at the setup script, so the R8 build is reproducible and not a one-off. |

---

### Task 1: The setup script

**Files:**
- Create: `tools/setup_android_build.ps1`

**Interfaces:**
- Consumes: the export templates at `%APPDATA%\Godot\export_templates\<version>\android_source.zip`.
- Produces:
  - `tools/setup_android_build.ps1` with the parameters `[switch]$NoShrinkResources` and `[string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)`.
  - The patched `android/build/build.gradle`, the written `android/build/proguard-rules.pro` and the AdMob application id in `android/build/src/main/AndroidManifest.xml`.

- [ ] **Step 1: Write the script**

Create `tools/setup_android_build.ps1` with this structure. The values below are exact; the brace matching is the only part the implementer has to get right.

**Constants and parameters**

```powershell
param(
    [switch]$NoShrinkResources,
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = "Stop"

# The AdMob application id is a public identifier: it ships in every APK's
# manifest. It is not a secret.
$AdMobAppId = "ca-app-pub-3213953831362227~1192560885"

# The marker makes the patch idempotent: the lines between the marker and the
# proguardFiles line are replaced on every run.
$Marker = "// R8: managed by tools/setup_android_build.ps1"
```

**The keep rules** (written verbatim to `android/build/proguard-rules.pro`):

```
-keep class org.godotengine.godot.** { *; }
-keep class org.godotengine.plugin.** { *; }
-keep class com.poingstudios.godot.admob.** { *; }
-keep class com.bytebrew.** { *; }
-keep class com.google.android.gms.ads.** { *; }
-dontwarn org.godotengine.**
```

The `org.godotengine.plugin.**` rule is the one that is not optional: `GodotPlugin` and the plugin registry live in that package inside `godot-lib.template_release.aar`, and the engine instantiates them **by name from the merged manifest**. Without the rule R8 strips them and the AdMob plugin never registers.

**The Gradle lines** (inserted into the `release` block of `buildTypes`):

```groovy
            // R8: managed by tools/setup_android_build.ps1
            minifyEnabled true
            shrinkResources true
            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'
```

`shrinkResources true` becomes `shrinkResources false` when `-NoShrinkResources` is passed.

**The five steps**

1. **Ensure the template.** If `android/build/build.gradle` is missing, find the export template: read `android/.build_version` for the version string; if that file is missing, take the newest directory under `$env:APPDATA\Godot\export_templates` that contains an `android_source.zip`. Extract that zip into `android/build/` (its entries are already at the top level: `build.gradle`, `config.gradle`, `gradle/`, `libs/`, `res/`, `src/`, `settings.gradle`) and write `android/.build_version` with the version string. **Never touch `android/plugins/`** — the AdMob and ByteBrew plugins are installed there by the editor and are not part of the template zip.
2. **Patch `build.gradle`.** Read the file as lines. Find the line matching `^\s{4}buildTypes\s*\{$`; from there find the first line matching `^\s{8}release\s*\{$` (the `signingConfigs` block also has a `release {` at that indentation, so the `buildTypes` block has to be located first). Walk the braces from that line to find its closing brace. If the marker is present inside the block, delete the marker line and the three lines after it. Insert the three Gradle lines (with the marker) immediately before the closing brace. Write the file back with the original line endings.
3. **Write `android/build/proguard-rules.pro`** with the six rules above, one per line, overwriting whatever was there.
4. **Re-assert the AdMob application id.** In `android/build/src/main/AndroidManifest.xml`, look for a `meta-data` element whose `android:name` is `com.google.android.gms.ads.APPLICATION_ID`. If it exists, leave its `android:value` alone — it is already correct and an existing value is never overwritten. If it does not exist, insert this element just before the closing `</application>` tag:

   ```xml
        <meta-data
            android:name="com.google.android.gms.ads.APPLICATION_ID"
            android:value="ca-app-pub-3213953831362227~1192560885"/>
   ```

5. **Report.** Print one line per step saying what was done (installed / already installed / patched / already patched / rules written / app id present or added) and the path of the patched `build.gradle`.

- [ ] **Step 2: Run the script and check it does what it says**

Run: `powershell -ExecutionPolicy Bypass -File tools/setup_android_build.ps1`
Expected: it prints that the template was already installed, that the `release` block was patched, that the rules were written and that the application id is present. Then open `android/build/build.gradle` and confirm the three lines sit inside the `buildTypes` → `release` block (not inside `signingConfigs` → `release`).

- [ ] **Step 3: Run it a second time and check nothing changed**

Run:

```bash
git status --short android/
powershell -ExecutionPolicy Bypass -File tools/setup_android_build.ps1
```

Expected: the second run reports "already patched", `android/build/build.gradle` contains exactly **one** marker line and exactly **one** `minifyEnabled true`, and the file's byte length is unchanged from before the second run.

- [ ] **Step 4: Commit**

```bash
git add tools/setup_android_build.ps1
git commit -m "build: add the idempotent R8 setup script for the Android template

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 2: The verification script

**Files:**
- Create: `tools/verify_android_build.ps1`

**Interfaces:**
- Consumes: the patched template that Task 1 produced.
- Produces: `tools/verify_android_build.ps1`, which prints `PASS <check>` / `FAIL <check>: <detail>` per check and exits 1 if any check failed.

- [ ] **Step 1: Write the script**

Create `tools/verify_android_build.ps1` with the same `$ProjectRoot` parameter as the setup script and these checks:

| # | Check | Expected |
|---|-------|----------|
| 1 | `android/build/build.gradle` contains `minifyEnabled true` | present |
| 2 | it contains `proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'` | present |
| 3 | it contains `shrinkResources true` (or `false` when `-NoShrinkResources` was used for the last setup run) | present, matching the last run |
| 4 | `android/build/proguard-rules.pro` contains all six rules | all six present, verbatim |
| 5 | `android/build/src/main/AndroidManifest.xml` contains `ca-app-pub-3213953831362227~1192560885` | present |
| 6 | the `buildTypes` → `release` block still contains `signingConfig signingConfigs.release` | present |
| 7 | `git check-ignore android/build/build.gradle` reports the file as ignored | ignored |

Check 3 needs to know whether `shrinkResources` was last turned off. Give the verification script the same `[switch]$NoShrinkResources` parameter and compare against the same expected value the setup script writes.

Check 6 has to look at the same `buildTypes` → `release` block the setup script patched, not at the whole file: the `signingConfigs` → `release` block contains `signingConfig signingConfigs.release` as well, so a whole-file search would pass even if the patch had broken the build type.

- [ ] **Step 2: Run it and check it passes**

Run: `powershell -ExecutionPolicy Bypass -File tools/verify_android_build.ps1`
Expected: seven `PASS` lines, exit code 0.

- [ ] **Step 3: Commit**

```bash
git add tools/verify_android_build.ps1
git commit -m "build: add the Android build template verification script

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

### Task 3: The R8 export and its artifacts

**Files:**
- Modify: none (verification only).

**Interfaces:**
- Consumes: the patched template from Task 1.

- [ ] **Step 1: Export the release AAB with R8**

Run:

```bash
"E:/Godot_v4.7-rc2_win64.exe/Godot_v4.7-rc2_win64_console.exe" --headless --path . --export-release "Android" builds/android/rxchallenger.aab
```

Expected: the Gradle build succeeds and `builds/android/rxchallenger.aab` exists. If Gradle fails, the error names the missing keep rule or the stripped class — that is the R8 signal, and Task 1's keep rules are the fix.

- [ ] **Step 2: Check that R8 actually ran**

Look for the R8 outputs under `android/build/build/outputs/mapping/`:

```bash
ls android/build/build/outputs/mapping/*/mapping.txt android/build/build/outputs/mapping/*/usage.txt
```

Expected: both `mapping.txt` and `usage.txt` exist (the exact directory name depends on the variant, `standardRelease`).

- [ ] **Step 3: Check the merged manifest**

Read `android/build/build/intermediates/merged_manifest/standardRelease/processStandardReleaseMainManifest/AndroidManifest.xml` and check:

- the `GodotApp` activity carries `android:screenOrientation="fullUser"` and `android:resizeableActivity="true"` (this is the orientation unlock from the landscape plan; if the landscape plan has not been executed yet, `portrait` is the expected value and this check is deferred);
- the `com.google.android.gms.ads.APPLICATION_ID` meta-data still carries `ca-app-pub-3213953831362227~1192560885`;
- the string `org.godotengine.plugin.v1.PoingGodotAdMob` still appears (the plugin registration entries). The previous merged manifest carried 16 occurrences of `PoingGodotAdMob`; the count must not drop to zero.

- [ ] **Step 4: Record the size with and without `shrinkResources`**

Two exports, so the trade-off is a number:

```bash
powershell -ExecutionPolicy Bypass -File tools/setup_android_build.ps1
"E:/Godot_v4.7-rc2_win64.exe/Godot_v4.7-rc2_win64_console.exe" --headless --path . --export-release "Android" builds/android/rxchallenger.aab
powershell -ExecutionPolicy Bypass -File tools/setup_android_build.ps1 -NoShrinkResources
"E:/Godot_v4.7-rc2_win64.exe/Godot_v4.7-rc2_win64_console.exe" --headless --path . --export-release "Android" builds/android/rxchallenger.aab
```

Record the byte size of `builds/android/rxchallenger.aab` after each export. Then restore the default configuration:

```bash
powershell -ExecutionPolicy Bypass -File tools/setup_android_build.ps1
```

Expected: two sizes and their difference, written down in the commit message of Task 4.

- [ ] **Step 5: Smoke-test the build on a device**

Install the AAB on a physical Android device and check:

- the app starts and the splash screen and the launch icon are intact — this is the `shrinkResources` guard;
- a case plays and the UI is not distorted;
- the **rewarded ad** still works. The rewarded ad is the on-device proof that the AdMob plugin is still registered after R8: the banner cannot be checked on this machine, but the rewarded ad uses the same plugin.

If the splash or the theme is broken, re-run the setup script with `-NoShrinkResources`, export again and re-check. `shrinkResources` is the first switch to drop.

- [ ] **Step 6: Commit the verification note**

```bash
git commit --allow-empty -m "docs: record the R8 export results and the size delta

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

The message must contain: the AAB size with `shrinkResources`, the AAB size without it, the difference, whether `mapping.txt` / `usage.txt` were produced, and the outcome of the device smoke test.

---

### Task 4: Document the build step

**Files:**
- Modify: `CLAUDE.md`

**Interfaces:**
- Consumes: nothing.

- [ ] **Step 1: Add the build section to `CLAUDE.md`**

Add a section to the project's `CLAUDE.md`, after "Common Tasks":

````markdown
## Android Release Build
The release build runs R8 through a customised Android build template.
The template is git-ignored, so it must be patched before every release build:

```powershell
powershell -ExecutionPolicy Bypass -File tools/setup_android_build.ps1
powershell -ExecutionPolicy Bypass -File tools/verify_android_build.ps1
```

The script is idempotent and re-applies the patch after a template reinstall.
It also writes the keep rules (`android/build/proguard-rules.pro`) and
re-asserts the AdMob application id in the manifest. The `org.godotengine.plugin.**`
keep rule is what keeps the AdMob plugin registered - without it the app starts
and shows no ads at all. `-NoShrinkResources` turns off resource shrinking; it is
the first switch to drop if the splash or the theme breaks.
````

- [ ] **Step 2: Commit**

```bash
git add CLAUDE.md
git commit -m "docs: document the R8 Android build step

Co-Authored-By: Claude Code <noreply@anthropic.com>"
```

---

## Self-review

**Spec coverage.** The spec's section "2. R8" is covered in full: the setup script and its idempotency (Task 1), the `release` build-type patch with `minifyEnabled true`, `proguardFiles` and `shrinkResources true` (Task 1), the six keep rules with the `org.godotengine.plugin.**` explanation (Task 1), the AdMob application id as a public constant that is written if missing and left alone if present (Task 1), the "first switch to drop" rule for `shrinkResources` (Task 1's parameter and Task 3's smoke test), and the size delta recorded with and without resource shrinking (Task 3). The spec's "4. Other defects" item about the AdMob application id living in the script is covered by Task 1. The spec's Verification item 3 (the build succeeds, `mapping.txt` / `usage.txt` exist, the merged manifest keeps the app id and the plugin registrations, the size delta, the smoke test) is Task 3.

**Step scan.** Every step names one file, one command and one checkable result. The keep rules, the Gradle lines and the application id are given verbatim because they are values the implementer cannot derive.

**Type consistency.** The setup script and the verification script use the same parameter names (`-NoShrinkResources`, `-ProjectRoot`) and the same file paths (`android/build/build.gradle`, `android/build/proguard-rules.pro`, `android/build/src/main/AndroidManifest.xml`). The `-NoShrinkResources` switch means the same thing in both.

**Review focus.** All five failure modes are exercised: the reinstall (Task 1's steps 2–3 and Task 2's checks 1–5), the stripped plugin registration (Task 3's step 3), the stripped engine classes (Task 1's keep rules and Task 3's step 5), the missing splash theme (Task 3's step 5), and the broken signing (Task 2's check 6).

**Proportion.** The plan is shorter than the spec. It gives the exact values and the algorithm, not the whole PowerShell body — the brace matching and the XML insertion are the two places where a competent implementer has to write the code.
