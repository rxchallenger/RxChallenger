param(
    [switch]$NoShrinkResources,
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = "Stop"

$AndroidDir = Join-Path $ProjectRoot "android"
$BuildDir = Join-Path $AndroidDir "build"
$BuildGradle = Join-Path $BuildDir "build.gradle"
$ProguardRules = Join-Path $BuildDir "proguard-rules.pro"
$ManifestPath = Join-Path $BuildDir "src\main\AndroidManifest.xml"

$FailedCount = 0

function Report-Check([bool]$Passed, [string]$Name, [string]$Detail = "") {
    if ($Passed) {
        Write-Output "PASS $Name"
    } else {
        $script:FailedCount++
        Write-Output "FAIL ${Name}: $Detail"
    }
}

# 1. android/build/build.gradle contains minifyEnabled true
$GradleText = if (Test-Path $BuildGradle) { Get-Content $BuildGradle -Raw } else { "" }
Report-Check ($GradleText -match "minifyEnabled\s+true") "build.gradle contains minifyEnabled true" "minifyEnabled true not found"

# 2. it contains proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'
$ExpectedProguardFiles = "proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'"
Report-Check ($GradleText.Contains($ExpectedProguardFiles)) "build.gradle contains proguardFiles line" "proguardFiles line not found"

# 3. it contains shrinkResources true (or false when -NoShrinkResources)
$ExpectedShrink = if ($NoShrinkResources) { "shrinkResources false" } else { "shrinkResources true" }
Report-Check ($GradleText -match [regex]::Escape($ExpectedShrink)) "build.gradle contains $ExpectedShrink" "$ExpectedShrink not found"

# 4. android/build/proguard-rules.pro contains all six rules
$RulesText = if (Test-Path $ProguardRules) { Get-Content $ProguardRules -Raw } else { "" }
$ExpectedRules = @(
    "-keep class org.godotengine.godot.** { *; }",
    "-keep class org.godotengine.plugin.** { *; }",
    "-keep class com.poingstudios.godot.admob.** { *; }",
    "-keep class com.bytebrew.** { *; }",
    "-keep class com.google.android.gms.ads.** { *; }",
    "-dontwarn org.godotengine.**"
)
$MissingRules = @()
foreach ($rule in $ExpectedRules) {
    if (-not ($RulesText -match [regex]::Escape($rule))) {
        $MissingRules += $rule
    }
}
Report-Check ($MissingRules.Count -eq 0) "proguard-rules.pro contains all six rules" ("missing rules: " + ($MissingRules -join "; "))

# 5. android/build/src/main/AndroidManifest.xml contains ca-app-pub-3213953831362227~1192560885
$ManifestText = if (Test-Path $ManifestPath) { Get-Content $ManifestPath -Raw } else { "" }
$AppId = "ca-app-pub-3213953831362227~1192560885"
Report-Check ($ManifestText.Contains($AppId)) "AndroidManifest.xml contains AdMob app ID" "AdMob app ID not found in manifest"

# 6. the buildTypes -> release block still contains signingConfig signingConfigs.release
$Lines = $GradleText -split "\r?\n", -1
$BuildTypesIdx = -1
for ($i = 0; $i -lt $Lines.Count; $i++) {
    if ($Lines[$i] -match "^\s{4}buildTypes\s*\{$") {
        $BuildTypesIdx = $i
        break
    }
}
$ReleaseIdx = -1
if ($BuildTypesIdx -ne -1) {
    for ($i = $BuildTypesIdx + 1; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match "^\s{8}release\s*\{$") {
            $ReleaseIdx = $i
            break
        }
    }
}
$HasSigningConfigInRelease = $false
if ($ReleaseIdx -ne -1) {
    $BraceDepth = 0
    for ($i = $ReleaseIdx; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        $Opens = ([regex]::Matches($line, "\{")).Count
        $Closes = ([regex]::Matches($line, "\}")).Count
        $BraceDepth += ($Opens - $Closes)
        if ($line -match "signingConfig\s+signingConfigs\.release") {
            $HasSigningConfigInRelease = $true
        }
        if ($BraceDepth -eq 0) {
            break
        }
    }
}
Report-Check $HasSigningConfigInRelease "buildTypes -> release block contains signingConfig" "signingConfig signingConfigs.release not found in buildTypes -> release"

# 7. git check-ignore android/build/build.gradle reports the file as ignored
$PrevLocation = Get-Location
Set-Location $ProjectRoot
try {
    $Ignored = git check-ignore android/build/build.gradle
    Report-Check ($LASTEXITCODE -eq 0 -and $Ignored -match "android/build/build\.gradle") "android/build/build.gradle is git-ignored" "git check-ignore did not report android/build/build.gradle as ignored"
} finally {
    Set-Location $PrevLocation
}

if ($FailedCount -gt 0) {
    exit 1
} else {
    exit 0
}
