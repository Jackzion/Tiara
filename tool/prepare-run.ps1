# Pre-run preparation for Windows debug builds.
#
# Why this exists:
#  1) movies.exe can outlive a debug session: closing the terminal or killing
#     the flutter tool detaches the app instead of stopping it (a normal window
#     close does exit, see SetQuitOnClose in windows/runner/main.cpp). The
#     leftover keeps runner\Debug\*.dll mapped, so the next MSBuild cannot
#     overwrite them (MSB3021 / MSB3027 -> "App failed to start"). Step 1 below
#     stops it and waits until the files are really released. The same script is
#     hooked into the CMake build (windows/runner/CMakeLists.txt), so this task
#     is just the early, visible half of it.
#  2) A low-integrity terminal cannot write to the system %TEMP%, which makes
#     DevFS fail with PathAccessException. The workspace .tmp is used instead
#     (launch.json points TEMP/TMP there).
#
# ASCII only on purpose: Windows PowerShell 5.1 reads .ps1 as ANSI, so non-ASCII
# text without a BOM gets mangled and can break parsing.
#
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tool\prepare-run.ps1

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot

# 1. Stop a lingering app instance.
#    Shared with the CMake PRE_BUILD hook so both paths behave the same:
#    graceful close, then force-kill the tree, then wait until the image files
#    are actually released.
& (Join-Path $PSScriptRoot 'kill-stale-app.ps1') -ExeName movies
if ($LASTEXITCODE -ne 0) {
    exit 1
}

# 2. Make sure the DevFS temp directory exists.
$tmp = Join-Path $root '.tmp'
if (-not (Test-Path $tmp)) {
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    Write-Host "prepare-run: created $tmp"
} else {
    Write-Host "prepare-run: .tmp already exists"
}

# 3. Verify it is really writable (fails loudly under low integrity).
$probe = Join-Path $tmp ('.probe-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
try {
    New-Item -ItemType Directory -Path $probe -ErrorAction Stop | Out-Null
    Remove-Item $probe -Recurse -Force -ErrorAction SilentlyContinue
} catch {
    [Console]::Error.WriteLine("prepare-run: .tmp is not writable: $($_.Exception.Message)")
    exit 1
}

exit 0
