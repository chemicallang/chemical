<#
P8.2a Windows relocatable bundle packager.

Packages a UI example app + its validated assets into a relocatable folder and
ZIP, with a .cmd launcher that sets CHEMICAL_UI_ASSETS and launches the binary.

Layout inside the bundle (deterministic):

  chemical-ui-<app>/
    chemical-ui-<app>.exe          native binary (beside assets for exe-relative resolution)
    chemical-ui-<app>.cmd          launcher; sets CHEMICAL_UI_ASSETS=%~dp0assets
    assets/                        validated manifest.json + assets
    README.txt
    LICENSE

Scope: this is a relocatable folder/ZIP, not an MSI/MSIX/installer. Building
the four example apps requires the Win32 host (ui_host/ui_debug) workstream;
until that lands, pass -Binary <prebuilt.exe> to package an existing build.

Exit codes: 0 success, 1 build/packaging failure, 2 usage error.
#>
param(
    [ValidateSet("settings", "dashboard", "chat", "media")]
    [string]$App = "settings",
    [string]$Version = "0.6.0",
    [string]$OutDir = "",
    [string]$Compiler = "",
    [string]$Binary = "",
    [switch]$NoBuild,
    [switch]$Help
)

if ($Help) {
    Write-Host "Usage: scripts/ui-bundle-windows.ps1 [-App settings|dashboard|chat|media] [-Version 0.6.0] [-OutDir dir] [-Compiler path] [-Binary prebuilt.exe] [-NoBuild]"
    exit 0
}

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrEmpty($OutDir)) { $OutDir = Join-Path $Root "out\windows-bundles" }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path

$AppInfo = @{
    settings  = @{ Module = "ui_settings";  Display = "Chemical UI Settings";  Version = $Version }
    dashboard = @{ Module = "ui_dashboard"; Display = "Chemical UI Dashboard"; Version = $Version }
    chat      = @{ Module = "ui_chat";      Display = "Chemical UI Chat";      Version = $Version }
    media     = @{ Module = "ui_media";     Display = "Chemical UI Media";     Version = $Version }
}
$Module = $AppInfo[$App].Module
$DisplayName = $AppInfo[$App].Display
$AssetsSource = Join-Path $Root ("lang\examples\" + $Module + "\assets")

function Fail([string]$message, [int]$code = 1) {
    Write-Error "ui-bundle-windows: error: $message"
    exit $code
}

if (!(Test-Path -LiteralPath $AssetsSource -PathType Container)) {
    Fail "missing example assets directory: $AssetsSource"
}
$ManifestPath = Join-Path $AssetsSource "manifest.json"
if (!(Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
    Fail "missing asset manifest: $ManifestPath"
}
if (!(Test-Path -LiteralPath (Join-Path $Root "LICENSE") -PathType Leaf)) {
    Fail "missing repository LICENSE"
}

$BundleParent = Join-Path $OutDir "stage"
$BundleDir = Join-Path $BundleParent ("chemical-ui-" + $App)
$ZipPath = Join-Path $OutDir ("chemical-ui-" + $App + "-" + $Version + "-windows-x64.zip")
if (Test-Path -LiteralPath $BundleParent) { Remove-Item -LiteralPath $BundleParent -Recurse -Force }
if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
New-Item -ItemType Directory -Force -Path $BundleDir, (Join-Path $BundleDir "assets") | Out-Null
$ExeName = "chemical-ui-" + $App + ".exe"
$ExeDest = Join-Path $BundleDir $ExeName

# --- Validate and stage assets from manifest.json ---
$manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json
if ($manifest.schema -ne 1) { Fail "asset manifest schema must be 1" }
if ($manifest.app -ne $Module) { Fail "asset manifest app '$($manifest.app)' != '$Module'" }
$entries = @($manifest.assets)
$seen = @{}
$assetCount = 0
foreach ($entry in $entries) {
    $name = [string]$entry.name
    if ([string]::IsNullOrEmpty($name) -or $name.StartsWith("/") -or $name.StartsWith("\") -or
        $name.Contains("\") -or $name.Contains(":") -or $name.Contains([char]0)) {
        Fail "unsafe asset name '$name'"
    }
    $parts = $name.Split("/")
    foreach ($part in $parts) {
        if ($part -eq "" -or $part -eq "." -or $part -eq "..") { Fail "unsafe asset name '$name'" }
    }
    if ($seen.ContainsKey($name)) { Fail "duplicate asset '$name'" }
    $seen[$name] = $true
    $size = [int64]$entry.size
    $digest = ([string]$entry.sha256).ToLower()
    if ($size -lt 0 -or $digest.Length -ne 64 -or $digest -notmatch "^[0-9a-f]{64}$") {
        Fail "bad manifest metadata for asset '$name'"
    }
    $source = Join-Path $AssetsSource ($name.Replace("/", "\"))
    if (!(Test-Path -LiteralPath $source -PathType Leaf)) { Fail "manifest lists missing asset '$source'" }
    $rawBytes = [IO.File]::ReadAllBytes($source)
    if ($rawBytes.Length -ne $size) {
        Fail "size mismatch for '$name': $($rawBytes.Length) != $size"
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    $actual = -join ($sha.ComputeHash($rawBytes) | ForEach-Object { $_.ToString("x2") })
    $sha.Dispose()
    if ($actual -ne $digest) { Fail "sha256 mismatch for '$name': $actual != $digest" }
    $dest = Join-Path (Join-Path $BundleDir "assets") ($name.Replace("/", "\"))
    $destDir = Split-Path -Parent $dest
    if (!(Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
    Copy-Item -LiteralPath $source -Destination $dest -Force
    $assetCount++
}
Copy-Item -LiteralPath $ManifestPath -Destination (Join-Path $BundleDir "assets\manifest.json") -Force

# --- Resolve/build the binary ---
$SourceExe = ""
if ($Binary -ne "") {
    if (!(Test-Path -LiteralPath $Binary -PathType Leaf)) { Fail "binary not found: $Binary" }
    $SourceExe = (Resolve-Path -LiteralPath $Binary).Path
} else {
    if ($NoBuild) { Fail "-NoBuild requires -Binary <prebuilt.exe>" }
    if ([string]::IsNullOrEmpty($Compiler)) { $Compiler = Join-Path $Root "cmake-build-debug\Compiler.exe" }
    if (!(Test-Path -LiteralPath $Compiler -PathType Leaf)) {
        Fail "Compiler not found: $Compiler (pass -Compiler, or pass -Binary to package a prebuilt app)"
    }
    $Compiler = (Resolve-Path -LiteralPath $Compiler).Path
    # Stage a compiler copy beside a junction to this worktree's lang/libs so
    # the debug compiler resolves worktree libraries rather than its build tree.
    $StageDir = Join-Path $OutDir "toolchain"
    New-Item -ItemType Directory -Force -Path $StageDir | Out-Null
    $StagedCompiler = Join-Path $StageDir "Compiler.exe"
    Copy-Item -LiteralPath $Compiler -Destination $StagedCompiler -Force
    $OrigDir = Split-Path -Parent $Compiler
    $libtcc = Join-Path $OrigDir "libtcc.dll"
    if (Test-Path -LiteralPath $libtcc) {
        Copy-Item -LiteralPath $libtcc -Destination (Join-Path $StageDir "libtcc.dll") -Force
    }
    $LibsLink = Join-Path $StageDir "libs"
    if (Test-Path -LiteralPath $LibsLink) { cmd /c rmdir "$LibsLink" > $null 2>&1 }
    $mk = cmd /c mklink /J "$LibsLink" "$Root\lang\libs" 2>&1
    if ($LASTEXITCODE -ne 0) { Fail "could not create libs junction: $mk" }
    $resArgs = @()
    $resCandidates = @((Join-Path $OrigDir "..\out\host\lib\clang"), (Join-Path $OrigDir "..\..\out\host\lib\clang"), (Join-Path $Root "out\host\lib\clang"))
    foreach ($cand in $resCandidates) {
        if (Test-Path -LiteralPath $cand) {
            $dirs = Get-ChildItem -LiteralPath $cand -Directory | Sort-Object Name -Descending
            foreach ($d in $dirs) {
                if (Test-Path -LiteralPath (Join-Path $d.FullName "include")) {
                    $resArgs = @("--res", $d.FullName)
                    break
                }
            }
            if ($resArgs.Count -gt 0) { break }
        }
    }
    $buildOutExe = Join-Path (Join-Path $OutDir "build") ($Module + "_app.exe")
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $buildOutExe) | Out-Null
    $appMod = Join-Path $Root ("lang\examples\" + $Module + "\app\chemical.mod")
    if (!(Test-Path -LiteralPath $appMod -PathType Leaf)) { Fail "missing app module: $appMod" }
    $buildArgs = @($appMod, "-o", $buildOutExe, "--mode", "debug_quick", "--no-cache") + $resArgs
    $ErrorActionPreference = "Continue"
    Push-Location $Root
    $buildLog = Join-Path $OutDir ("build-" + $Module + ".log")
    $buildOut = (& $StagedCompiler @buildArgs 2>&1 | Out-String)
    $buildRc = $LASTEXITCODE
    Pop-Location
    $ErrorActionPreference = "Stop"
    Set-Content -LiteralPath $buildLog -Value $buildOut -Encoding UTF8
    if ($buildRc -ne 0 -or !(Test-Path -LiteralPath $buildOutExe -PathType Leaf)) {
        Fail ("could not build example app '$Module' (exit=$buildRc; see $buildLog). " +
              "The Windows Win32 host/ui_debug implementation is a separate workstream; " +
              "pass -Binary <prebuilt.exe> to package an existing build.")
    }
    $SourceExe = $buildOutExe
}
Copy-Item -LiteralPath $SourceExe -Destination $ExeDest -Force

# --- Neutralize embedded developer absolute paths (same length, offsets kept) ---
$rootBytesText = $Root
$latin1 = [Text.Encoding]::GetEncoding(28591)
$binBytes = [IO.File]::ReadAllBytes($ExeDest)
$binText = $latin1.GetString($binBytes)
$cmp = [StringComparison]::OrdinalIgnoreCase
if ($binText.IndexOf($rootBytesText, $cmp) -ge 0) {
    $neutral = "C:\chemical-ui"
    if ($rootBytesText.Length -lt $neutral.Length) {
        $neutral = "C:\chem"
        if ($rootBytesText.Length -lt $neutral.Length) { $neutral = "C:\" }
    }
    $replacement = $neutral + ("_" * ($rootBytesText.Length - $neutral.Length))
    # Case-insensitive, same-length replacement (binary-safe Latin-1 view).
    $sb = New-Object System.Text.StringBuilder($binText.Length)
    $pos = 0
    while ($true) {
        $idx = $binText.IndexOf($rootBytesText, $pos, $cmp)
        if ($idx -lt 0) { break }
        [void]$sb.Append($binText, $pos, $idx - $pos)
        [void]$sb.Append($replacement)
        $pos = $idx + $rootBytesText.Length
    }
    [void]$sb.Append($binText, $pos, $binText.Length - $pos)
    $binText = $sb.ToString()
    [IO.File]::WriteAllBytes($ExeDest, $latin1.GetBytes($binText))
}

# --- Launcher, README, LICENSE ---
$CmdName = "chemical-ui-" + $App + ".cmd"
$cmdPath = Join-Path $BundleDir $CmdName
$cmdText = @"
@echo off
setlocal
set "CHEMICAL_UI_ASSETS=%~dp0assets"
"%~dp0$ExeName" %*
exit /b %ERRORLEVEL%
"@
Set-Content -LiteralPath $cmdPath -Value $cmdText -Encoding ASCII

$readme = @"
$DisplayName - Windows relocatable bundle (Chemical UI)
Version: $Version

Layout:
  $ExeName    native executable (assets resolve beside the executable)
  $CmdName    launcher; sets CHEMICAL_UI_ASSETS=%~dp0assets
  assets\                  validated manifest.json + $assetCount asset(s)
  LICENSE                  repository license

Run from any working directory (including a relocated/extracted copy):
  $CmdName [--ui-headless]

Asset resolution order (ui_assets):
  1. CHEMICAL_UI_ASSETS (set by the launcher to this folder's assets dir)
  2. portable root beside the binary: <exe-dir>/assets
  3. explicit CHEMICAL_UI_ASSETS_DEV=1 developer fallbacks (not used by installed output)

This is a portable folder / ZIP bundle, not an MSI or MSIX installer. No
registry entries, services, or machine-wide install are created. The native
UI host itself is still platform workstream dependent; this bundle only
packages the built executable and assets.
"@
Set-Content -LiteralPath (Join-Path $BundleDir "README.txt") -Value $readme -Encoding ASCII
Copy-Item -LiteralPath (Join-Path $Root "LICENSE") -Destination (Join-Path $BundleDir "LICENSE") -Force

# --- ZIP artifact ---
Compress-Archive -Path $BundleDir -DestinationPath $ZipPath -CompressionLevel Optimal -Force
if (!(Test-Path -LiteralPath $ZipPath -PathType Leaf)) { Fail "failed to create zip: $ZipPath" }
$zipBytes = (Get-Item -LiteralPath $ZipPath).Length
$zipHash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLower()
Write-Host ("ui-bundle-windows: PASS app={0} module={1} assets={2} binary={3}" -f $App, $Module, $assetCount, $SourceExe)
Write-Host ("ui-bundle-windows: bundle={0}" -f $BundleDir)
Write-Host ("ui-bundle-windows: zip={0} bytes={1} sha256={2}" -f $ZipPath, $zipBytes, $zipHash)
exit 0
