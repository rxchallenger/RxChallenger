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

$AndroidDir = Join-Path $ProjectRoot "android"
$BuildDir = Join-Path $AndroidDir "build"
$BuildGradle = Join-Path $BuildDir "build.gradle"
$ProguardRules = Join-Path $BuildDir "proguard-rules.pro"
$ManifestPath = Join-Path $BuildDir "src\main\AndroidManifest.xml"
$BuildVersionFile = Join-Path $AndroidDir ".build_version"

# 1. Ensure the template
if (-not (Test-Path $BuildGradle)) {
    $Version = $null
    if (Test-Path $BuildVersionFile) {
        $Version = (Get-Content $BuildVersionFile -Raw).Trim()
    }
    $TemplatesRoot = Join-Path $env:APPDATA "Godot\export_templates"
    $SourceZip = $null
    if ($Version) {
        $Candidate = Join-Path (Join-Path $TemplatesRoot $Version) "android_source.zip"
        if (Test-Path $Candidate) {
            $SourceZip = $Candidate
        }
    }
    if (-not $SourceZip -and (Test-Path $TemplatesRoot)) {
        $Dirs = Get-ChildItem -Path $TemplatesRoot -Directory | Sort-Object LastWriteTime -Descending
        foreach ($d in $Dirs) {
            $Candidate = Join-Path $d.FullName "android_source.zip"
            if (Test-Path $Candidate) {
                $SourceZip = $Candidate
                $Version = $d.Name
                break
            }
        }
    }
    if (-not $SourceZip) {
        throw "Could not find android_source.zip under $TemplatesRoot"
    }
    if (-not (Test-Path $BuildDir)) {
        New-Item -ItemType Directory -Path $BuildDir -Force | Out-Null
    }
    Expand-Archive -Path $SourceZip -DestinationPath $BuildDir -Force
    if ($Version) {
        Set-Content -Path $BuildVersionFile -Value $Version -NoNewline
    }
    Write-Output "Template: installed from $SourceZip"
} else {
    Write-Output "Template: already installed"
}

# 2. Patch build.gradle
$RawGradle = Get-Content -Path $BuildGradle -Raw
$LineEnding = if ($RawGradle.Contains("`r`n")) { "`r`n" } else { "`n" }
$Lines = $RawGradle -split "\r?\n", -1

$BuildTypesIdx = -1
for ($i = 0; $i -lt $Lines.Count; $i++) {
    if ($Lines[$i] -match "^\s{4}buildTypes\s*\{$") {
        $BuildTypesIdx = $i
        break
    }
}
if ($BuildTypesIdx -eq -1) {
    throw "Could not find '    buildTypes {' in $BuildGradle"
}

$ReleaseIdx = -1
for ($i = $BuildTypesIdx + 1; $i -lt $Lines.Count; $i++) {
    if ($Lines[$i] -match "^\s{8}release\s*\{$") {
        $ReleaseIdx = $i
        break
    }
}
if ($ReleaseIdx -eq -1) {
    throw "Could not find '        release {' inside buildTypes in $BuildGradle"
}

$BraceDepth = 0
$ReleaseEndIdx = -1
for ($i = $ReleaseIdx; $i -lt $Lines.Count; $i++) {
    $line = $Lines[$i]
    $Opens = ([regex]::Matches($line, "\{")).Count
    $Closes = ([regex]::Matches($line, "\}")).Count
    $BraceDepth += ($Opens - $Closes)
    if ($BraceDepth -eq 0) {
        $ReleaseEndIdx = $i
        break
    }
}
if ($ReleaseEndIdx -eq -1) {
    throw "Could not find closing brace for release block in $BuildGradle"
}

$ShrinkValue = if ($NoShrinkResources) { "false" } else { "true" }
$DesiredBlock = @(
    "            $Marker",
    "            minifyEnabled true",
    "            shrinkResources $ShrinkValue",
    "            proguardFiles getDefaultProguardFile('proguard-android-optimize.txt'), 'proguard-rules.pro'"
)

$ExistingMarkerIdx = -1
for ($i = $ReleaseIdx + 1; $i -lt $ReleaseEndIdx; $i++) {
    if ($Lines[$i].Trim() -eq $Marker) {
        $ExistingMarkerIdx = $i
        break
    }
}

$AlreadyPatched = $false
if ($ExistingMarkerIdx -ne -1) {
    $IsSame = $true
    for ($j = 0; $j -lt $DesiredBlock.Count; $j++) {
        if (($ExistingMarkerIdx + $j) -ge $ReleaseEndIdx -or $Lines[$ExistingMarkerIdx + $j] -ne $DesiredBlock[$j]) {
            $IsSame = $false
            break
        }
    }
    if ($IsSame) {
        $AlreadyPatched = $true
    } else {
        # Remove marker and 3 lines after it
        $Before = if ($ExistingMarkerIdx -gt 0) { $Lines[0..($ExistingMarkerIdx - 1)] } else { @() }
        $AfterStart = $ExistingMarkerIdx + 4
        $After = if ($AfterStart -lt $Lines.Count) { $Lines[$AfterStart..($Lines.Count - 1)] } else { @() }
        $Lines = $Before + $After
        $ReleaseEndIdx -= 4
    }
}

if (-not $AlreadyPatched) {
    $Before = $Lines[0..($ReleaseEndIdx - 1)]
    $After = $Lines[$ReleaseEndIdx..($Lines.Count - 1)]
    $Lines = $Before + $DesiredBlock + $After
    $OutText = $Lines -join $LineEnding
    [System.IO.File]::WriteAllText($BuildGradle, $OutText, [System.Text.UTF8Encoding]::new($false))
    Write-Output "build.gradle: patched release block ($BuildGradle)"
} else {
    Write-Output "build.gradle: already patched ($BuildGradle)"
}

# 3. Write proguard-rules.pro
$Rules = @(
    "-keep class org.godotengine.godot.** { *; }",
    "-keep class org.godotengine.plugin.** { *; }",
    "-keep class com.poingstudios.godot.admob.** { *; }",
    "-keep class com.bytebrew.** { *; }",
    "-keep class com.google.android.gms.ads.** { *; }",
    "-dontwarn org.godotengine.**"
)
$RulesText = ($Rules -join $LineEnding) + $LineEnding
[System.IO.File]::WriteAllText($ProguardRules, $RulesText, [System.Text.UTF8Encoding]::new($false))
Write-Output "proguard-rules.pro: rules written"

# 4. Re-assert the AdMob application id
$ManifestText = Get-Content -Path $ManifestPath -Raw
if ($ManifestText -match 'com\.google\.android\.gms\.ads\.APPLICATION_ID') {
    Write-Output "AndroidManifest.xml: app id present"
} else {
    $MetaData = "        <meta-data`r`n            android:name=`"com.google.android.gms.ads.APPLICATION_ID`"`r`n            android:value=`"$AdMobAppId`"/>"
    if ($ManifestText -notmatch '</application>') {
        throw "Could not find </application> in $ManifestPath"
    }
    $ManifestText = $ManifestText -replace '</application>', "$MetaData`r`n    </application>"
    [System.IO.File]::WriteAllText($ManifestPath, $ManifestText, [System.Text.UTF8Encoding]::new($false))
    Write-Output "AndroidManifest.xml: app id added"
}
