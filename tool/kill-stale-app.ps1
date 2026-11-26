# Stop a leftover app instance so the next Windows build can replace
# runner\<Config>\*.dll (MSB3021 / MSB3027, "locked by movies.exe").
#
# Why a script instead of a one-liner:
#   * Stop-Process alone leaves the process tree (WebView2 children) behind and
#     returns before Windows unmaps the image, so the very next copy can still
#     fail. This waits until the runner outputs are actually releasable.
#   * Process-name checks are not reliable: a terminated process can stay
#     visible in Get-Process while its parent still holds a handle, and such a
#     shell can never be "killed". The decision is therefore based on the
#     files: a live Flutter app keeps its exe image and its mapped DLLs
#     (WebView2Loader, flutter_windows, plugins) locked; a dead one keeps
#     nothing.
#
# Invoked from:
#   * windows/runner/CMakeLists.txt (PRE_BUILD) - covers flutter run,
#     flutter build windows, VS Code F5 and plain MSBuild.
#   * tool/prepare-run.ps1 (VS Code preLaunchTask).
#
# ASCII only: Windows PowerShell 5.1 reads .ps1 as ANSI, so non-ASCII text
# without a BOM can be mangled and break parsing.

[CmdletBinding()]
param(
    [string]$ExeName = 'movies',
    [int]$GracefulWaitMs = 3000,
    [int]$ForceWaitMs = 6000,
    [switch]$Quiet
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$tag = 'kill-stale-app'

function Write-Note([string]$Text) {
    if (-not $Quiet) { Write-Host ("{0}: {1}" -f $tag, $Text) }
}

function Get-TargetProcess {
    @(Get-Process -Name $ExeName -ErrorAction SilentlyContinue)
}

# Files whose lock breaks the build: the runner image (a running exe cannot be
# overwritten) plus every DLL MSBuild copies next to it.
$images = @()
$dlls = @()
$watched = @()
foreach ($cfg in @('Debug', 'Profile', 'Release')) {
    $dir = Join-Path $root ("build\windows\x64\runner\{0}" -f $cfg)
    if (Test-Path -LiteralPath $dir) {
        $found = @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -eq '.dll' -or $_.Extension -eq '.exe' } |
            ForEach-Object { $_.FullName })
        $watched += $found
        $dlls += @($found | Where-Object { $_.EndsWith('.dll', [System.StringComparison]::OrdinalIgnoreCase) })
        $image = Join-Path $dir ("{0}.exe" -f $ExeName)
        if (Test-Path -LiteralPath $image) { $images += $image }
    }
}

function Test-Locked([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try {
        # Same access MSBuild's copy needs; succeeds only if nobody holds it.
        $fs = [System.IO.File]::Open(
            $Path,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::ReadWrite,
            [System.IO.FileShare]::None)
        $fs.Dispose()
        return $false
    } catch [System.UnauthorizedAccessException] {
        # No write permission here (not a sharing violation); cannot be what
        # makes the build's copy fail.
        return $false
    } catch {
        return $true
    }
}

function Get-LockedFile([string[]]$Paths) {
    @($Paths | Where-Object { Test-Locked $_ })
}

function Wait-Unlocked([int]$TimeoutMs) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ((Get-LockedFile $watched).Count -gt 0) {
        if ($sw.ElapsedMilliseconds -ge $TimeoutMs) { return $false }
        Start-Sleep -Milliseconds 100
    }
    return $true
}

function Test-AppRunning {
    $lockedImages = Get-LockedFile $images
    if ($lockedImages.Count -eq 0) { return $false }
    if ($dlls.Count -eq 0) { return $true }
    return ((Get-LockedFile $dlls).Count -gt 0)
}

if ($watched.Count -eq 0) {
    Write-Note "no runner output yet, nothing to release"
    exit 0
}

$locked = Get-LockedFile $watched
if ($locked.Count -eq 0) {
    Write-Note "runner outputs are not locked"
    exit 0
}

# Not our app? Then there is nothing to kill here: the lock belongs to an
# indexer, the editor, another tool, or a stale process entry. Let MSBuild's own
# copy and retry decide instead of failing the build from here.
if (-not (Test-AppRunning)) {
    $names = ($locked | ForEach-Object { Split-Path $_ -Leaf }) -join ', '
    [Console]::Error.WriteLine(("{0}: {1} locked by another process (not the app); leaving it to MSBuild" -f $tag, $names))
    exit 0
}

# ---------------------------------------------------------------------------
# 1. Ask the app to close first: a graceful shutdown flushes the drift cache /
#    media_kit state, a hard kill does not.
# ---------------------------------------------------------------------------
$procs = Get-TargetProcess
$ids = ($procs | ForEach-Object { $_.Id }) -join ', '
if ($ids -ne '') { Write-Note "closing $ExeName.exe (PID $ids)" }
foreach ($p in $procs) {
    try {
        if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
            [void]$p.CloseMainWindow()
        }
    } catch {
        # No window or not queryable; the forced pass below handles it.
    }
}
if (Wait-Unlocked $GracefulWaitMs) {
    Write-Note "closed cleanly, runner outputs are free"
    exit 0
}

# ---------------------------------------------------------------------------
# 2. Kill the tree (this also takes the WebView2 helpers that keep the
#    user-data folder busy), then wait for the handles to drop.
# ---------------------------------------------------------------------------
Write-Note "closing did not release the runner outputs, killing the process tree"
foreach ($p in (Get-TargetProcess)) {
    & taskkill.exe /PID $p.Id /T /F 2>&1 | Out-Null
}
if (Wait-Unlocked $ForceWaitMs) {
    Write-Note "killed, runner outputs are free"
    exit 0
}

# ---------------------------------------------------------------------------
# 3. Still locked by the app: the process survived the kill, which in practice
#    means it runs at a higher integrity level than this build.
# ---------------------------------------------------------------------------
if (Test-AppRunning) {
    $still = Get-TargetProcess
    $pids = ($still | ForEach-Object { $_.Id }) -join ', '
    $names = ((Get-LockedFile $watched) | ForEach-Object { Split-Path $_ -Leaf }) -join ', '
    [Console]::Error.WriteLine(("{0}: cannot stop {1}.exe (PID {2}); it still holds {3}" -f $tag, $ExeName, $pids, $names))
    [Console]::Error.WriteLine(
        ("{0}: it probably runs elevated. Close it, or start the editor/build without 'Run as administrator', then retry." -f $tag))
    exit 1
}

# App gone but a DLL is still busy: transient/unrelated holder, let MSBuild's
# own copy + retry decide.
$names = ((Get-LockedFile $watched) | ForEach-Object { Split-Path $_ -Leaf }) -join ', '
[Console]::Error.WriteLine(("{0}: {1} still locked by another process; leaving it to MSBuild" -f $tag, $names))
exit 0
