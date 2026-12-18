param(
    [string]$Godot = "E:\Godot_v4.7-rc2_win64.exe\Godot_v4.7-rc2_win64_console.exe",
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot),
    [int]$TimeoutSeconds = 120
)

$ErrorActionPreference = "Stop"
$testDir = Join-Path $ProjectRoot "tests"

# The helper that every test preloads.  It is deliberately not a test, so it
# is the one file that may be skipped without failing the run.
$knownHelper = "test_support.gd"

$candidates = Get-ChildItem -Path $testDir -Filter "test_*.gd" | Sort-Object Name
if (-not $candidates) {
    Write-Host "FAIL  no test files found in $testDir"
    exit 1
}

# Only the scripts that extend SceneTree or MainLoop are runnable tests.
# A file that does not is skipped, and a skipped file would make the run
# falsely green, so anything but the known helper is a hard failure.
$tests = @()
$skipped = @()
foreach ($candidate in $candidates) {
    $content = Get-Content -Path $candidate.FullName -Raw
    if ($content -match '(?m)^\s*extends\s+(SceneTree|MainLoop)\b') {
        $tests += $candidate
    } else {
        $skipped += $candidate
    }
}

$failed = 0
$unexpectedSkips = @($skipped | Where-Object { $_.Name -ne $knownHelper })
foreach ($skip in $unexpectedSkips) {
    $failed += 1
    Write-Host ("FAIL  " + $skip.Name + " does not extend SceneTree or MainLoop, so it was not run")
}
if ($tests.Count -eq 0) {
    Write-Host "FAIL  no runnable test files found in $testDir"
    exit 1
}

foreach ($test in $tests) {
    $script = "res://tests/" + $test.Name
    # Godot writes its warnings to stderr.  A warning must not decide the
    # result, so the error preference is relaxed around the native call and
    # restored straight after it.
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $timedOut = $false
    $exitCode = -1
    $stdoutText = ""
    $stderrText = ""
    try {
        # The call is bounded: a test that errors before it reaches report()
        # never quits the tree, so the process would run forever.
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $Godot
        $startInfo.Arguments = '--headless --path "' + $ProjectRoot + '" --script ' + $script
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.CreateNoWindow = $true
        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $startInfo
        $process.Start() | Out-Null
        # Read both pipes concurrently, so a full pipe buffer cannot stall
        # the child process.
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $timedOut = $true
            try {
                $process.Kill()
            } catch {
                # The process is already gone; there is nothing left to kill.
            }
            try {
                $process.WaitForExit(5000) | Out-Null
            } catch {
                # The process is already gone; there is nothing left to reap.
            }
        } else {
            $process.WaitForExit()
            $exitCode = $process.ExitCode
        }
        try {
            $stdoutText = $stdoutTask.Result
            $stderrText = $stderrTask.Result
        } catch {
            # The streams were closed by a kill; keep whatever was read.
        }
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    $output = @()
    foreach ($text in @($stdoutText, $stderrText)) {
        if ($text) {
            $output += ($text -split "`r?`n" | Where-Object { $_ -ne "" })
        }
    }
    if ($timedOut) {
        $failed += 1
        Write-Host ("FAIL  " + $test.Name + " timed out after " + $TimeoutSeconds + "s")
        $output | ForEach-Object { Write-Host ("      " + $_) }
    } elseif ($exitCode -ne 0) {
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
