param(
    [string]$Godot = "E:\Godot_v4.7-rc2_win64.exe\Godot_v4.7-rc2_win64_console.exe",
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = "Stop"
$testDir = Join-Path $ProjectRoot "tests"

# Only the scripts that extend SceneTree or MainLoop are runnable tests.
# Helper scripts such as test_support.gd are skipped: Godot cannot execute
# them, because they are not main loops.
$tests = Get-ChildItem -Path $testDir -Filter "test_*.gd" |
    Where-Object {
        $content = Get-Content -Path $_.FullName -Raw
        $content -match '(?m)^\s*extends\s+(SceneTree|MainLoop)\b'
    } |
    Sort-Object Name
if (-not $tests) {
    Write-Host "FAIL  no test files found in $testDir"
    exit 1
}

$failed = 0
foreach ($test in $tests) {
    $script = "res://tests/" + $test.Name
    # Godot writes its warnings to stderr.  A warning must not decide the
    # result, so the error preference is relaxed around the native call and
    # restored straight after it.
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $output = & $Godot --headless --path $ProjectRoot --script $script 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    if ($exitCode -ne 0) {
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
