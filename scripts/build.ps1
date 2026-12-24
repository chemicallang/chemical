#requires -Version 5.1
<#
.SYNOPSIS
    Configure and build the Chemical compiler(s) natively on Windows.
.DESCRIPTION
    Locates Visual Studio (vswhere or known install roots), loads the x64 MSVC
    environment from vcvars64.bat, configures CMake (Ninja by default) when no
    cache exists or -Configure is passed, builds Compiler and/or TCCCompiler,
    and validates the built executables including `--version`. Idempotent and
    runnable from any working directory.
#>
[CmdletBinding()]
param(
    [ValidateSet('Both', 'Compiler', 'TCCCompiler')]
    [string]$Target = 'Both',
    [string]$BuildDir = 'cmake-build-debug',
    [ValidateSet('Debug', 'Release', 'RelWithDebInfo')]
    [string]$Configuration = 'Debug',
    [string]$Generator = 'Ninja',
    [int]$Jobs = 0,
    [switch]$Configure,
    [switch]$SkipBuild,
    [switch]$NoLlvm,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-env.ps1')

function Show-Usage {
    @'
Usage: scripts/build.ps1 [options]

  -Target <Both|Compiler|TCCCompiler>   Targets to build (default: Both)
  -BuildDir <path>                      CMake build dir, relative to repo root or absolute (default: cmake-build-debug)
  -Configuration <Debug|Release|RelWithDebInfo>  CMake build type (default: Debug)
  -Generator <name>                     CMake generator (default: Ninja; reused from an existing cache)
  -Jobs <N>                             Parallel build jobs (default: 0 = cmake --parallel default)
  -Configure                            Force CMake configure even when CMakeCache.txt exists
  -NoLlvm                               Configure with BUILD_COMPILER=OFF and build TCCCompiler only
  -SkipBuild                            Locate VS/CMake, print the plan and prerequisite status, build nothing
  -Help                                 Show this help

Prerequisites:
  - lib/tcc/libtcc.lib + libtcc.dll  (run scripts/setup.ps1)
  - out/host/bin/llvm-config.exe     (run scripts/setup.ps1 -WithLlvm, for Compiler)

Notes:
  - A fresh configure runs automatically when CMakeCache.txt is absent.
  - An existing cache keeps its generator unless -Generator is passed explicitly.
  - Outputs are validated: file exists and `<exe> --version` exits 0.
'@ | Write-Host
}

if ($Help) {
    Show-Usage
    exit 0
}

$root = Get-ChemicalRepoRoot -ScriptDir $PSScriptRoot
if ([IO.Path]::IsPathRooted($BuildDir)) {
    $buildDirAbs = [IO.Path]::GetFullPath($BuildDir)
} else {
    $buildDirAbs = [IO.Path]::GetFullPath((Join-Path $root $BuildDir))
}
$cacheFile = Join-Path $buildDirAbs 'CMakeCache.txt'

if (-not ($PSBoundParameters.ContainsKey('Target'))) { $Target = 'Both' }
if ($NoLlvm) {
    if ($Target -eq 'Compiler') {
        throw '-NoLlvm configures without the LLVM-linked Compiler target; use -Target TCCCompiler (or drop -Target).'
    }
    if ($Target -eq 'Both') { $Target = 'TCCCompiler' }
}

# --- MSVC environment + tools -------------------------------------------------
Initialize-VsEnvironment

$cmakeCmd = Get-Command cmake.exe -ErrorAction SilentlyContinue
if (-not $cmakeCmd) { $cmakeCmd = Get-Command cmake -ErrorAction SilentlyContinue }
if (-not $cmakeCmd) {
    throw 'CMake was not found on PATH after initializing Visual Studio. Install CMake (Visual Studio Installer -> CMake tools for Windows) or add it to PATH.'
}
$cmake = $cmakeCmd.Source

if (-not (Test-Path -LiteralPath $cacheFile)) {
    # Read the generator from an existing cache when -Generator was not explicit.
} else {
    $cacheGenerator = $null
    foreach ($line in [IO.File]::ReadLines($cacheFile)) {
        if ($line -like 'CMAKE_GENERATOR:INTERNAL=*') {
            $cacheGenerator = $line.Substring('CMAKE_GENERATOR:INTERNAL='.Length).Trim()
            break
        }
    }
    $generatorExplicit = $PSBoundParameters.ContainsKey('Generator')
    if ($cacheGenerator) {
        if (-not $generatorExplicit) {
            $Generator = $cacheGenerator
        } elseif ($cacheGenerator -ne $Generator) {
            throw "Build dir '$buildDirAbs' was configured with generator '$cacheGenerator', but -Generator '$Generator' was requested. Use the same generator or delete the build dir / choose a different -BuildDir."
        }
    }
}

$isMultiConfig = ($Generator -match 'Visual Studio|Xcode|Ninja Multi-Config')
if ($Generator -eq 'Ninja') {
    $ninjaCmd = Get-Command ninja.exe -ErrorAction SilentlyContinue
    if (-not $ninjaCmd) { $ninjaCmd = Get-Command ninja -ErrorAction SilentlyContinue }
    if (-not $ninjaCmd) {
        throw 'The Ninja generator was requested but ninja was not found on PATH. Install Ninja (or Visual Studio CMake tools) or pass -Generator "Visual Studio 17 2022".'
    }
}

$needCompiler = ($Target -eq 'Both' -or $Target -eq 'Compiler')
$buildCompilerOn = -not $NoLlvm
$libTccLib = Join-Path $root 'lib\tcc\libtcc.lib'
$libTccDll = Join-Path $root 'lib\tcc\libtcc.dll'
$llvmConfigOut = Join-Path $root 'out\host\bin\llvm-config.exe'
$missing = New-Object System.Collections.Generic.List[string]

if (-not (Test-Path -LiteralPath $libTccLib)) {
    $missing.Add("missing lib/tcc/libtcc.lib (run ./scripts/setup.ps1)")
}
if (-not (Test-Path -LiteralPath $libTccDll)) {
    $missing.Add("missing lib/tcc/libtcc.dll (run ./scripts/setup.ps1)")
}

$needFreshConfigure = $Configure -or (-not (Test-Path -LiteralPath $cacheFile))
$cacheBuildCompiler = $null
$cacheLlvmConfig = $null
if (Test-Path -LiteralPath $cacheFile) {
    foreach ($line in [IO.File]::ReadLines($cacheFile)) {
        if ($line -like 'BUILD_COMPILER:BOOL=*') {
            $cacheBuildCompiler = $line.Substring('BUILD_COMPILER:BOOL='.Length).Trim()
        } elseif ($line -like 'LLVM_CONFIG_EXE:FILEPATH=*') {
            $cacheLlvmConfig = $line.Substring('LLVM_CONFIG_EXE:FILEPATH='.Length).Trim()
        }
    }
}

if ($needCompiler) {
    if ($needFreshConfigure) {
        if (-not (Test-Path -LiteralPath $llvmConfigOut)) {
            $missing.Add("missing out/host/bin/llvm-config.exe (run ./scripts/setup.ps1 -WithLlvm)")
        }
    } else {
        if ($cacheBuildCompiler -eq 'OFF') {
            throw "Build dir '$buildDirAbs' has BUILD_COMPILER=OFF in CMakeCache.txt, so the Compiler target is unavailable. Pass -Configure to reconfigure with LLVM, or build -Target TCCCompiler."
        }
        if ($cacheLlvmConfig -and (-not (Test-Path -LiteralPath $cacheLlvmConfig))) {
            $missing.Add("cached LLVM_CONFIG_EXE does not exist: $cacheLlvmConfig (run ./scripts/setup.ps1 -WithLlvm then re-run with -Configure)")
        }
    }
}

$targets = @()
if ($Target -eq 'Both') { $targets = @('Compiler', 'TCCCompiler') } else { $targets = @($Target) }

Write-Host "[build] Repository: $root"
Write-Host "[build] Build dir:  $buildDirAbs"
Write-Host "[build] Generator:  $Generator (multi-config: $isMultiConfig)"
Write-Host "[build] Targets:    $($targets -join ', ') ($Configuration)"
if ($Jobs -gt 0) { Write-Host "[build] Jobs:       $Jobs" } else { Write-Host '[build] Jobs:       cmake --parallel default' }

if ($SkipBuild) {
    Write-Host "[build] Plan: configure=$needFreshConfigure, targets=$($targets -join ',')"
    if ($missing.Count -gt 0) {
        foreach ($item in $missing) { Write-Warning "[build] prerequisite: $item" }
        Write-Host '[build] SkipBuild: prerequisites above are missing; a real build would fail until setup.ps1 is run.'
    } else {
        Write-Host '[build] SkipBuild: prerequisites present; a real build would proceed.'
    }
    exit 0
}

if ($missing.Count -gt 0) {
    foreach ($item in $missing) { Write-Host "[build] ERROR prerequisite: $item" }
    throw ('Missing build prerequisites: ' + ($missing -join '; '))
}

# --- CMake configure ----------------------------------------------------------
$configArgs = @('-S', $root, '-B', $buildDirAbs)
if ($needFreshConfigure) {
    if (-not (Test-Path -LiteralPath $buildDirAbs)) {
        New-Item -ItemType Directory -Path $buildDirAbs -Force | Out-Null
    }
    $buildCompilerValue = if ($buildCompilerOn) { 'ON' } else { 'OFF' }
    $configArgs += @(
        '-G', $Generator,
        "-DCMAKE_BUILD_TYPE=$Configuration",
        "-DBUILD_COMPILER=$buildCompilerValue"
    )
    if ($buildCompilerOn) {
        $llvmPrefix = Join-Path $root 'out\host'
        $configArgs += "-DCMAKE_PREFIX_PATH=$llvmPrefix"
        $llvmBin = Join-Path $root 'out\host\bin'
        if (Test-Path -LiteralPath $llvmBin) {
            $env:PATH = "$llvmBin;$env:PATH"
        }
    }
    Write-Host "[build] Configuring: cmake $($configArgs -join ' ')"
    & $cmake @configArgs
    if ($LASTEXITCODE -ne 0) {
        throw "CMake configure failed (exit $LASTEXITCODE). Output dir: $buildDirAbs"
    }
    if (-not (Test-Path -LiteralPath $cacheFile)) {
        throw "CMake configure finished but '$cacheFile' was not created."
    }
} else {
    Write-Host '[build] Reusing existing CMake cache (pass -Configure to reconfigure)'
}

# --- Build targets ------------------------------------------------------------
function Get-TargetExePath {
    param([string]$Name)
    $top = Join-Path $buildDirAbs ($Name + '.exe')
    if (Test-Path -LiteralPath $top) { return $top }
    $sub = Join-Path (Join-Path $buildDirAbs $Configuration) ($Name + '.exe')
    if (Test-Path -LiteralPath $sub) { return $sub }
    return $null
}

foreach ($targetName in $targets) {
    $buildArgs = @('--build', $buildDirAbs, '--config', $Configuration, '--target', $targetName)
    if ($Jobs -gt 0) {
        $buildArgs += @('--parallel', "$Jobs")
    } else {
        $buildArgs += '--parallel'
    }
    Write-Host "[build] cmake $($buildArgs -join ' ')"
    & $cmake @buildArgs
    if ($LASTEXITCODE -ne 0) {
        throw "Build failed for target '$targetName' (cmake exit $LASTEXITCODE)."
    }

    $exe = Get-TargetExePath -Name $targetName
    if (-not $exe) {
        $where = if ($isMultiConfig) { Join-Path $buildDirAbs $Configuration } else { $buildDirAbs }
        throw "Build reported success for '$targetName' but no executable was found in '$where'."
    }
    $info = Get-Item -LiteralPath $exe
    if (-not $info -or $info.Length -le 0) {
        throw "Built executable '$exe' is missing or empty."
    }

    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $versionOut = (& $exe --version 2>&1 | Out-String).Trim()
        $verRc = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }
    if ($verRc -ne 0) {
        throw "'$exe --version' failed (exit $verRc): $versionOut"
    }
    if ($versionOut -notmatch '\d+\.\d+') {
        throw "'$exe --version' did not report a version: $versionOut"
    }
    Write-Host "[build] $targetName OK: $exe ($($info.Length) bytes), version: $versionOut"
}

Write-Host '[build] Done.'
exit 0
