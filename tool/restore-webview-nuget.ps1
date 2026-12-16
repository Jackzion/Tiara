# Restore the NuGet packages required by the webview_windows plugin.
#
# Why this exists:
#   The plugin downloads Microsoft.Windows.ImplementationLibrary and
#   Microsoft.Web.WebView2 with the nuget.exe CLI during the CMake build.
#   On this machine every nuget command fails with
#     "Unable to obtain lock file access on ...\NuGetScratch\lock"
#   so that download step cannot succeed and MSBuild stops with MSB3073.
#
#   The plugin's CMake only looks for two .targets files under
#   build\windows\x64\packages and skips nuget completely when they exist.
#   This script puts the packages there directly: it reuses a .nupkg from the
#   local cache (or downloads it from nuget.org once) and extracts it into the
#   layout nuget.exe install -ExcludeVersion would have produced.
#
# When to run:
#   After `flutter clean` (it deletes build\), before `flutter build windows`.
#
# ASCII only on purpose: Windows PowerShell 5.1 reads .ps1 as ANSI, so
# non-ASCII text without a BOM gets mangled and can break parsing.
#
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File tool\restore-webview-nuget.ps1

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dest = Join-Path $root 'build\windows\x64\packages'
$cache = Join-Path $env:LOCALAPPDATA 'TiaraBuildCache\nupkgs'

# id / version must match windows\CMakeLists.txt of the webview_windows package
$packages = @(
    @{
        IdLower  = 'microsoft.windows.implementationlibrary'
        Id       = 'Microsoft.Windows.ImplementationLibrary'
        Version  = '1.0.220914.1'
    },
    @{
        IdLower  = 'microsoft.web.webview2'
        Id       = 'Microsoft.Web.WebView2'
        Version  = '1.0.1210.39'
    }
)

Add-Type -AssemblyName System.IO.Compression.FileSystem

New-Item -ItemType Directory -Force -Path $cache | Out-Null
New-Item -ItemType Directory -Force -Path $dest  | Out-Null

$restored = 0
foreach ($pkg in $packages) {
    $id = $pkg.Id
    $target = Join-Path $dest $id
    $targetsFile = Join-Path $target "build\native\$id.targets"
    if (Test-Path $targetsFile) {
        Write-Host "restore-webview-nuget: $id already present, skipping."
        continue
    }

    $file = "$($pkg.IdLower).$($pkg.Version).nupkg"
    $nupkg = Join-Path $cache $file
    if (-not (Test-Path $nupkg)) {
        $url = "https://api.nuget.org/v3-flatcontainer/$($pkg.IdLower)/$($pkg.Version)/$file"
        Write-Host "restore-webview-nuget: downloading $file ..."
        Invoke-WebRequest -Uri $url -OutFile $nupkg -UseBasicParsing
    }

    if (Test-Path $target) { Remove-Item $target -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    [System.IO.Compression.ZipFile]::ExtractToDirectory($nupkg, $target)

    if (-not (Test-Path $targetsFile)) {
        [Console]::Error.WriteLine("restore-webview-nuget: failed to extract $id (missing $targetsFile)")
        exit 1
    }
    $restored++
    Write-Host "restore-webview-nuget: restored $id $($pkg.Version)"
}

if ($restored -eq 0) {
    Write-Host "restore-webview-nuget: nothing to do."
}
exit 0
