#requires -Version 5.1
<#
.SYNOPSIS
    Windows CI gate for the Chemical UI stack (run after setup.ps1/build.ps1).
.DESCRIPTION
    Runs:
      1. Read-only Python static checks (unless -SkipStaticChecks):
         ui_catalog.py --check, ui_gen_theme.py --check, ui_goldens.py check,
         ui_bench.py self-test, ui_lint.py + --fixtures, ui_api_index.py --check,
         ui_chemical_only.py + --self-test
      2. The frozen contract compile+run check with the rebuilt LLVM Compiler
      3. The default headless/device-independent UI suite:
         scaffold, headless, uitest, semantics, audit, windows
      4. Each standalone Windows test module manifest when present:
         lang/tests/ui_win32, lang/tests/ui_windows_text, lang/tests/ui_windows_gpu
         A missing module is reported explicitly as NOT PRESENT and is never
         counted as a pass; a present module must compile, exit 0, and not
         report BLOCKED/SKIPPED/FAIL.
    No step uses continue-on-error or silently skips a present gate.
    Logs written under lang/tests/ui/build/windows/logs/ are diagnostic only;
    the workflow uploads that directory with if-no-files-found: warn because an
    early setup/build failure can occur before any log exists (the step exit
    code, not the artifact, is the gate evidence).
#>
[CmdletBinding()]
param(
    [ValidateSet('llvm', 'tcc')]
    [string]$Compiler = 'llvm',
    [string]$CompilerPath = '',
    [string[]]$Modules = @('ui_win32', 'ui_windows_text', 'ui_windows_gpu'),
    [int]$ModuleTimeoutSeconds = 300,
    [switch]$SkipStaticChecks,
    [switch]$SkipContract,
    [switch]$SkipSuite,
    [switch]$SkipModules,
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-env.ps1')

function Show-Usage {
    @'
Usage: scripts/ui-ci-windows.ps1 [options]

  -Compiler <llvm|tcc>       Backend for contract/suite/module builds (default: llvm)
  -CompilerPath <path>       Explicit Compiler.exe/TCCCompiler.exe (default: cmake-build-debug/<name>.exe)
  -Modules <names...>        Standalone module directory names under lang/tests (default: ui_win32 ui_windows_text ui_windows_gpu)
  -ModuleTimeoutSeconds <N>  Per-module run timeout (default: 300)
  -SkipStaticChecks          Skip the Python static checks (catalog/theme/goldens/bench,
                             lint + fixtures, API index, Chemical-only + self-test)
  -SkipContract              Skip the contract compile+run check
  -SkipSuite                 Skip the default UI test binary build+suite
  -SkipModules               Skip standalone Windows modules
  -Help                      Show this help

Requires: setup.ps1 and build.ps1 have already prepared lib/tcc, out/host,
cmake-build-debug/<Compiler>.exe, Visual Studio x64 tools and Python 3 (`python`).
Logs: lang/tests/ui/build/windows/logs/ (diagnostic; the workflow uploads them
with if-no-files-found: warn because early setup/build failures may predate logs).
'@ | Write-Host
}

if ($Help) {
    Show-Usage
    exit 0
}

$root = Get-ChemicalRepoRoot -ScriptDir $PSScriptRoot
$buildRoot = Join-Path $root 'lang\tests\ui\build\windows'
$logsDir = Join-Path $buildRoot 'logs'
if (-not (Test-Path -LiteralPath $buildRoot)) {
    New-Item -ItemType Directory -Path $buildRoot -Force | Out-Null
}
if (-not (Test-Path -LiteralPath $logsDir)) {
    New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
}

$compilerName = if ($Compiler -eq 'llvm') { 'Compiler' } else { 'TCCCompiler' }
if ($CompilerPath) {
    if ([IO.Path]::IsPathRooted($CompilerPath)) { $compilerExe = [IO.Path]::GetFullPath($CompilerPath) } else { $compilerExe = [IO.Path]::GetFullPath((Join-Path $root $CompilerPath)) }
} else {
    $compilerExe = Join-Path $root ("cmake-build-debug\" + $compilerName + '.exe')
}
if (-not (Test-Path -LiteralPath $compilerExe)) {
    throw "Compiler binary not found: '$compilerExe'. Run ./scripts/build.ps1 first (or pass -CompilerPath)."
}

$uiTestScript = Join-Path $PSScriptRoot 'ui-test.ps1'
if (-not (Test-Path -LiteralPath $uiTestScript)) {
    throw "Missing $uiTestScript"
}

function Invoke-NativeChecked {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$Label
    )
    Write-Host "[ui-ci-windows] $Label"
    Write-Host ("[ui-ci-windows] " + $FilePath + " " + ($Arguments -join ' '))
    & $FilePath @Arguments
    $rc = $LASTEXITCODE
    if ($rc -ne 0) {
        throw "$Label failed (exit $rc)."
    }
}

function Invoke-UiTestScriptChecked {
    param(
        [Parameter(Mandatory = $true)][hashtable]$Parameters,
        [Parameter(Mandatory = $true)][string]$Label
    )
    Write-Host "[ui-ci-windows] $Label"
    & $uiTestScript @Parameters
    $rc = $LASTEXITCODE
    if ($rc -ne 0) {
        throw "$Label failed (ui-test.ps1 exit $rc)."
    }
}

Push-Location -LiteralPath $root
try {
    # --- 1. Static checks -----------------------------------------------------
    if (-not $SkipStaticChecks) {
        $python = Find-PythonExe
        & $python --version
        try {
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_catalog.py', '--check') -Label 'static: ui_catalog.py --check'
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_gen_theme.py', '--check') -Label 'static: ui_gen_theme.py --check'
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_goldens.py', 'check') -Label 'static: ui_goldens.py check'
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_bench.py', 'self-test') -Label 'static: ui_bench.py self-test'
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_lint.py') -Label 'static: ui_lint.py (full UI tree)'
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_lint.py', '--fixtures') -Label 'static: ui_lint.py --fixtures'
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_api_index.py', '--check') -Label 'static: ui_api_index.py --check'
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_chemical_only.py') -Label 'static: ui_chemical_only.py'
            Invoke-NativeChecked -FilePath $python -Arguments @('scripts\ui_chemical_only.py', '--self-test') -Label 'static: ui_chemical_only.py --self-test'
        } catch {
            throw ("$($_.Exception.Message) If a Python dependency is missing, run: python -m pip install pyyaml pillow")
        }
    } else {
        Write-Host '[ui-ci-windows] Skipping static checks (-SkipStaticChecks)'
    }

    $needEnv = (-not $SkipContract) -or (-not $SkipSuite) -or (-not $SkipModules)
    if ($needEnv) {
        Initialize-VsEnvironment
    }

    # --- 2. Contract compile+run ---------------------------------------------
    if (-not $SkipContract) {
        Invoke-UiTestScriptChecked -Parameters @{ Compiler = $Compiler; CompilerPath = $compilerExe; Filter = 'contract' } -Label 'contract compile+run'
    } else {
        Write-Host '[ui-ci-windows] Skipping contract check (-SkipContract)'
    }

    # --- 3. Default headless/device-independent UI suite ----------------------
    if (-not $SkipSuite) {
        Invoke-UiTestScriptChecked -Parameters @{ Compiler = $Compiler; CompilerPath = $compilerExe } -Label 'default UI suite (scaffold, headless, uitest, semantics, audit, windows)'
    } else {
        Write-Host '[ui-ci-windows] Skipping default UI suite (-SkipSuite)'
    }

    # --- 4. Standalone Windows test modules when present ----------------------
    $absent = @()
    $passed = @()
    if (-not $SkipModules) {
        $moduleRoot = Join-Path $buildRoot 'modules'
        if (-not (Test-Path -LiteralPath $moduleRoot)) {
            New-Item -ItemType Directory -Path $moduleRoot -Force | Out-Null
        }
        foreach ($module in $Modules) {
            if ($module -notmatch '^[A-Za-z0-9_]+$') {
                throw "Invalid module name '$module' (expected a directory name under lang/tests)."
            }
            $moduleDir = Join-Path $root ("lang\tests\" + $module)
            $manifest = Join-Path $moduleDir 'chemical.mod'
            if (-not (Test-Path -LiteralPath $moduleDir)) {
                Write-Host "[ui-ci-windows] NOT PRESENT: lang/tests/$module (no Windows standalone test module in this revision; not counted as a pass)"
                $absent += $module
                continue
            }
            if (-not (Test-Path -LiteralPath $manifest)) {
                throw "lang/tests/$module exists but chemical.mod is missing. Expected manifest: $manifest"
            }

            $exe = Join-Path $moduleRoot ($module + '.exe')
            $scratch = Join-Path $moduleRoot ('build_' + $module)
            $buildLog = Join-Path $logsDir ('module-' + $module + '-build.log')
            $stdout = Join-Path $logsDir ('module-' + $module + '.log')
            $stderr = Join-Path $logsDir ('module-' + $module + '.stderr.log')

            Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
            $compileArgs = @($manifest, '-o', $exe, '--build-dir', $scratch, '--mode', 'debug_quick', '--no-cache')
            Write-Host "[ui-ci-windows] Building module $module"
            Write-Host ("[ui-ci-windows] " + $compilerExe + " " + ($compileArgs -join ' '))
            $prevPref = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try {
                $compileOut = & $compilerExe @compileArgs 2>&1
                $compileRc = $LASTEXITCODE
            } finally {
                $ErrorActionPreference = $prevPref
            }
            $compileText = (@($compileOut) | ForEach-Object { "$_" }) -join "`n"
            [IO.File]::WriteAllText($buildLog, $compileText + "`n", (New-Object Text.UTF8Encoding($false)))
            if ($compileRc -ne 0) {
                if ($compileText.Length -gt 0) { Write-Host $compileText }
                throw "Module '$module' build failed (exit $compileRc). Log: $buildLog"
            }
            if (-not (Test-Path -LiteralPath $exe)) {
                throw "Module '$module' build reported success but '$exe' is missing."
            }

            $result = Invoke-ProcessWithTimeout -FilePath $exe -Arguments @() -StdOutLog $stdout -StdErrLog $stderr -TimeoutSeconds $ModuleTimeoutSeconds -WorkingDirectory $root
            Write-Host "[ui-ci-windows] Running module $module"
            Write-ProcessOutput -Result $result
            if ($result.TimedOut) {
                throw "Module '$module' timed out after ${ModuleTimeoutSeconds}s. Logs: $stdout"
            }
            $combined = $result.Output + "`n" + $result.Error
            if ($result.ExitCode -ne 0) {
                throw "Module '$module' failed (exit $($result.ExitCode)). Log: $stdout"
            }
            if ($combined -match '(?m)(^|\s)(BLOCKED|SKIPPED|FAIL)(?:\s|$)') {
                throw "Module '$module' reported BLOCKED/SKIPPED/FAIL in its output. Log: $stdout"
            }
            Write-Host "[ui-ci-windows] PASS module $module"
            $passed += $module
        }
    } else {
        Write-Host '[ui-ci-windows] Skipping standalone modules (-SkipModules)'
    }

    Write-Host '[ui-ci-windows] Summary:'
    Write-Host ("  static checks: " + $(if ($SkipStaticChecks) { 'skipped' } else { 'PASS' }))
    Write-Host ("  contract:      " + $(if ($SkipContract) { 'skipped' } else { 'PASS' }))
    Write-Host ("  default suite: " + $(if ($SkipSuite) { 'skipped' } else { 'PASS' }))
    if ($SkipModules) {
        Write-Host '  modules:       skipped (-SkipModules)'
    } else {
        Write-Host ("  modules pass:  " + $(if ($passed.Count -gt 0) { $passed -join ', ' } else { '(none present)' }))
        Write-Host ("  modules absent:" + $(if ($absent.Count -gt 0) { ' ' + ($absent -join ', ') + ' (NOT PRESENT - not counted as pass)' } else { ' (none)' }))
    }
} finally {
    Pop-Location
}

Write-Host '[ui-ci-windows] PASS'
exit 0
