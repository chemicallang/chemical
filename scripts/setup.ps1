#requires -Version 5.1
<#
.SYNOPSIS
    Bootstrap the Windows dependencies for building the Chemical compiler.
.DESCRIPTION
    Updates git submodules and downloads the prebuilt libtcc (lib/tcc) and,
    with -WithLlvm, the prebuilt LLVM/Clang/LLD (out/host) using the existing
    scripts/libtcc.sh and scripts/llvm.sh under Git Bash. Idempotent: present
    dependencies are skipped unless -Force is given. This script does not
    compile the compiler; run scripts/build.ps1 after it.
#>
[CmdletBinding()]
param(
    [switch]$WithLlvm,
    [switch]$Force,
    [switch]$SkipSubmodules,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-env.ps1')

function Show-Usage {
    @'
Usage: scripts/setup.ps1 [options]

  -WithLlvm         Also download prebuilt LLVM/Clang/LLD into out/host
  -Force            Re-download libtcc/LLVM even when already present
  -SkipSubmodules   Do not run `git submodule update --init --recursive`
  -Help             Show this help

The script downloads:
  libtcc  -> lib/tcc      (needed by both Compiler and TCCCompiler)
  LLVM    -> out/host     (needed by Compiler with -WithLlvm)

Requires: Git, Git Bash (MINGW/MSYS), network access to github.com.
Next step: scripts/build.ps1
'@ | Write-Host
}

if ($Help) {
    Show-Usage
    exit 0
}

$root = Get-ChemicalRepoRoot -ScriptDir $PSScriptRoot
Write-Host "[setup] Repository: $root"

$gitCmd = Get-Command git.exe -ErrorAction SilentlyContinue
if (-not $gitCmd) { $gitCmd = Get-Command git -ErrorAction SilentlyContinue }
if (-not $gitCmd) {
    throw 'git was not found on PATH. Install Git for Windows first.'
}
$bash = Find-GitBash
if (-not $bash) {
    throw 'A real Git Bash (MINGW/MSYS) was not found. Install Git for Windows or set CHEMICAL_BASH to bash.exe. The libtcc/LLVM download helpers run under Git Bash.'
}

$libTccLib = Join-Path $root 'lib\tcc\libtcc.lib'
$libTccDll = Join-Path $root 'lib\tcc\libtcc.dll'
$llvmConfig = Join-Path $root 'out\host\bin\llvm-config.exe'

function Test-LibTcc {
    return ((Test-Path -LiteralPath $libTccLib) -and (Test-Path -LiteralPath $libTccDll))
}

function Invoke-BashScript {
    param(
        [string]$Script,
        [string]$Label
    )
    if (-not (Test-Path -LiteralPath (Join-Path $root $Script))) {
        throw "Missing $Script under $root"
    }
    Push-Location -LiteralPath $root
    try {
        Write-Host "[setup] Running $Script ($Label)"
        & $bash $Script
        $rc = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    if ($rc -ne 0) {
        throw "$Script failed (exit $rc). Check network access to github.com/chemicallang and the output above."
    }
}

if ($SkipSubmodules) {
    Write-Host '[setup] Skipping git submodule update (-SkipSubmodules)'
} else {
    Push-Location -LiteralPath $root
    try {
        Write-Host '[setup] Updating git submodules...'
        & $gitCmd.Source submodule update --init --recursive
        $subRc = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    if ($subRc -ne 0) {
        throw "git submodule update --init --recursive failed (exit $subRc). Run it manually to inspect the failing submodule."
    }
}

if ((Test-LibTcc) -and (-not $Force)) {
    Write-Host "[setup] libtcc already present in lib/tcc - skipping (use -Force to re-download)"
} else {
    Invoke-BashScript -Script 'scripts/libtcc.sh' -Label 'libtcc -> lib/tcc'
    if (-not (Test-LibTcc)) {
        throw "scripts/libtcc.sh finished but lib/tcc/libtcc.lib or lib/tcc/libtcc.dll is missing. Delete lib/tcc and retry, or inspect the download output."
    }
    Write-Host '[setup] libtcc ready (lib/tcc/libtcc.lib, lib/tcc/libtcc.dll)'
}

if ($WithLlvm) {
    if ((Test-Path -LiteralPath $llvmConfig) -and (-not $Force)) {
        Write-Host "[setup] LLVM already present in out/host - skipping (use -Force to re-download)"
    } else {
        # scripts/llvm.sh requires unzip inside Git Bash.
        & $bash -lc 'command -v unzip >/dev/null 2>&1' 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw 'scripts/llvm.sh needs `unzip` in Git Bash, but it is not available. Install unzip in Git Bash or extract the windows-x64.zip llvm-prebuilt asset into out/host manually.'
        }
        Invoke-BashScript -Script 'scripts/llvm.sh' -Label 'LLVM/Clang/LLD -> out/host'
        if (-not (Test-Path -LiteralPath $llvmConfig)) {
            throw 'scripts/llvm.sh finished but out/host/bin/llvm-config.exe is missing. Delete out/host and retry, or inspect the download output.'
        }
    }
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $llvmVersion = (& $llvmConfig --version 2>&1 | Out-String).Trim()
        $llvmVerRc = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }
    if ($llvmVerRc -ne 0) {
        throw "out/host/bin/llvm-config.exe --version failed (exit $llvmVerRc)."
    }
    if ($llvmVersion -notmatch '^22\.') {
        Write-Warning "llvm-config reports '$llvmVersion'; CMakeLists.txt currently asks for LLVM 22. If configure fails, pin the matching llvm-prebuilt release."
    } else {
        Write-Host "[setup] LLVM ready: $llvmVersion"
    }
} else {
    Write-Host '[setup] LLVM not requested (pass -WithLlvm to download it for the full Compiler target)'
}

Write-Host '[setup] Done.'
Write-Host '[setup] Next: ./scripts/build.ps1'
if (-not $WithLlvm) {
    Write-Host '[setup]       (or ./scripts/setup.ps1 -WithLlvm && ./scripts/build.ps1 for both compilers)'
}
exit 0
