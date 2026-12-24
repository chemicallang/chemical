#requires -Version 5.1
<#
.SYNOPSIS
    Build and run the Chemical UI test suite natively on Windows.
.DESCRIPTION
    Compiles lang/tests/ui/chemical.mod (or the frozen contracts module, or an
    example app in -Smoke mode) with a rebuilt Compiler.exe/TCCCompiler.exe into
    an ignored build directory and runs filters via `--filter <filter>`.
    GTK/Linux-only filters are reported as BLOCKED and exit 3; they are never
    turned into a PASS. Required/headless filters reject BLOCKED/SKIPPED lines.
#>
[CmdletBinding()]
param(
    [ValidateSet('llvm', 'tcc')]
    [string]$Compiler = 'llvm',
    [string]$Filter = '',
    [switch]$BuildOnly,
    [switch]$NoBuild,
    [switch]$ListFilters,
    [string]$Output = '',
    [string]$BuildDir = '',
    [string]$CompilerPath = '',
    [string]$Mode = 'debug_quick',
    [int]$TimeoutSeconds = 300,
    [switch]$Smoke,
    [ValidateSet('ui_settings', 'ui_dashboard', 'ui_chat', 'ui_media')]
    [string]$Example = 'ui_settings',
    [switch]$Help
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'windows-env.ps1')

function Show-Usage {
    @'
Usage: scripts/ui-test.ps1 [options]

  -Compiler <llvm|tcc>     Compiler backend (default: llvm; tcc uses TCCCompiler.exe)
  -Filter <tag>            Run one filter (see -ListFilters); default with no -Filter:
                           scaffold, headless, uitest, semantics, audit, windows
  -BuildOnly               Compile the test executable (or contract/smoke exe) and exit
  -NoBuild                 Reuse the existing executable
  -ListFilters             Print runnable/default/blocked filters and exit
  -Output <path>           Executable path (default: ignored lang/tests/ui/build/windows/ui_tests_<backend>.exe)
  -BuildDir <path>         Scratch --build-dir for the compiler (default: ignored lang/tests/ui/build/windows/build_<backend>)
  -CompilerPath <path>     Explicit Compiler.exe/TCCCompiler.exe (default: cmake-build-debug/<name>.exe)
  -Mode <mode>             Chemical compile mode (default: debug_quick)
  -TimeoutSeconds <N>      Per-filter / smoke run timeout (default: 300)
  -Smoke                   Compile and run an example app headless (--ui-headless);
                           cannot be combined with -Filter (use -Example to pick the app)
  -Example <name>          ui_settings | ui_dashboard | ui_chat | ui_media (default: ui_settings)
  -Help                    Show this help

Filters:
  contract  compiles and runs lang/tests/ui/contracts/chemical.mod (expects `ui contract PASS`).
  lint      runs `python scripts/ui_lint.py`, its `--fixtures`, and `--json`
            checks (cross-platform source lint; no compiler build needed).
  GTK/Linux-only filters (gtk, a11y, a11y_text, system_ime, native, multiwindow,
  chat_native, media_native, *) are BLOCKED on Windows and exit 3.
  Linux bash-runner probe modes (cli, mcp, debug, watch, p82b, update, diagnostics)
  are not implemented here and also report BLOCKED (exit 3).

Exit codes: 0 pass, 1 build/test failure, 2 usage error, 3 blocked/unsupported.
Logs are written to lang/tests/ui/build/windows/logs/.
'@ | Write-Host
}

function Show-Filters {
    param([string[]]$DefaultFilters, [string[]]$BlockedFilters, [string[]]$SpecialBlocked, [string[]]$KnownFilters)
    Write-Host ('Default Windows filters: ' + ($DefaultFilters -join ' '))
    Write-Host 'Also supported: contract lint'
    Write-Host ('Blocked on Windows (GTK/Linux-only): ' + ($BlockedFilters -join ' ') + ' *')
    Write-Host ('Not implemented by this runner (BLOCKED): ' + ($SpecialBlocked -join ' '))
    $other = @()
    foreach ($f in $KnownFilters) {
        if ($DefaultFilters -notcontains $f -and $BlockedFilters -notcontains $f -and $SpecialBlocked -notcontains $f -and $f -ne '*' -and $f -ne 'contract' -and $f -ne 'lint') {
            $other += $f
        }
    }
    if ($other.Count -gt 0) {
        Write-Host ('Other headless/data filters from ui-test.sh: ' + ($other -join ' '))
    }
}

function Get-ExpectedToken {
    param([string]$FilterName)
    $aliases = @{
        'font_metrics'   = 'text_metrics'
        'wrap'           = 'layout_v2'
        'grid'           = 'layout_v2'
        'scroll'         = 'layout_v2'
        'layers'         = 'layout_v2'
        'virtual'        = 'table'
        'tree'           = 'table'
        'chart'          = 'charts'
        'settings_tour'  = 'settings'
        'dashboard_tour' = 'dashboard'
        'chat_tour'      = 'chat'
        'media_tour'     = 'media'
        'harness'        = 'uitest'
        'present'        = 'host'
        'fault'          = 'errors'
        'text'           = 'text_pipeline'
        'linebreak'      = 'shaping'
        'rich_text'      = 'shaping'
        'text_edit'      = 'edit'
        'edit_display'   = 'edit'
        'catalog'        = 'kit'
        'primitives'     = 'kit'
        'controls'       = 'kit'
        'path'           = 'icons'
        'image_scale'    = 'images'
        'gradient'       = 'effects'
        'anim'           = 'animation'
        'gpu_pipeline'   = 'pipeline'
        'ui_frame'       = 'texture'
        'rect_batch'     = 'quad'
        'gpu_rect'       = 'quad'
        'gpu_glyph'      = 'glyph_batch'
        'text_gpu'       = 'glyph_batch'
        'gpu_image'      = 'image_batch'
        'gpu_scene'      = 'scene'
        'wsi'            = 'window'
        'audit'          = 'semantics'
    }
    if ($aliases.ContainsKey($FilterName)) { return $aliases[$FilterName] }
    return $FilterName
}

function Get-KnownUiFilters {
    param([string]$Root)
    $known = New-Object System.Collections.Generic.List[string]
    $sh = Join-Path $Root 'scripts\ui-test.sh'
    if (Test-Path -LiteralPath $sh) {
        # The usage text is abbreviated ("..."), so read the full case pattern.
        $caseLine = Select-String -LiteralPath $sh -Pattern '^\s*""\|scaffold\|' | Select-Object -First 1
        $raw = $null
        if ($caseLine) {
            $text = $caseLine.Line
            $start = $text.IndexOf('""|') + 3
            $end = $text.IndexOf(')', $start)
            if ($end -gt $start) { $raw = $text.Substring($start, $end - $start) }
        }
        if (-not $raw) {
            $helpLine = Select-String -LiteralPath $sh -Pattern '--filter <tag\|glob>\s+(.+?)\s+\(default:' | Select-Object -First 1
            if ($helpLine) { $raw = $helpLine.Matches[0].Groups[1].Value }
        }
        if ($raw) {
            foreach ($item in ($raw -split '\|')) {
                $tag = $item.Trim().Trim('"').TrimEnd('*').Trim()
                if ($tag -and $tag -ne '...' -and -not $known.Contains($tag)) { $known.Add($tag) }
            }
        }
    }
    if ($known.Count -eq 0) {
        throw "Could not read the filter list from '$sh'. Keep scripts/ui-test.sh alongside this runner."
    }
    if (-not $known.Contains('*')) { $known.Add('*') }
    return $known
}

function Invoke-CompileChecked {
    param(
        [Parameter(Mandatory = $true)][string]$CompilerExe,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$LogPath,
        [Parameter(Mandatory = $true)][string]$Label
    )
    $parent = Split-Path -Parent $LogPath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    Remove-Item -LiteralPath $LogPath -Force -ErrorAction SilentlyContinue
    Write-Host "[ui-test] $Label"
    Write-Host ("[ui-test] " + $CompilerExe + " " + ($Arguments -join ' '))
    # Windows PowerShell 5.1 turns redirected native stderr into terminating
    # errors under ErrorActionPreference=Stop; collect it instead.
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & $CompilerExe @Arguments 2>&1
        $rc = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prevPref
    }
    $text = (@($output) | ForEach-Object { "$_" }) -join "`n"
    [IO.File]::WriteAllText($LogPath, $text + "`n", (New-Object Text.UTF8Encoding($false)))
    if ($rc -ne 0) {
        if ($text.Length -gt 0) { Write-Host $text }
        throw "$Label failed (exit $rc). Log: $LogPath"
    }
}

$root = Get-ChemicalRepoRoot -ScriptDir $PSScriptRoot
$mod = Join-Path $root 'lang\tests\ui\chemical.mod'
$defaultFilters = @('scaffold', 'headless', 'uitest', 'semantics', 'audit', 'windows')
$blockedFilters = @('gtk', 'a11y', 'a11y_text', 'system_ime', 'native', 'multiwindow', 'chat_native', 'media_native')
$specialBlocked = @('cli', 'mcp', 'debug', 'watch', 'p82b', 'update', 'diagnostics')
$knownFilters = Get-KnownUiFilters -Root $root

if ($Help) {
    Show-Usage
    exit 0
}
if ($ListFilters) {
    Show-Filters -DefaultFilters $defaultFilters -BlockedFilters $blockedFilters -SpecialBlocked $specialBlocked -KnownFilters $knownFilters
    exit 0
}
if ($Smoke -and $Filter) {
    [Console]::Error.WriteLine("ui-test: -Smoke selects the example smoke mode and cannot be combined with -Filter '$Filter'.")
    [Console]::Error.WriteLine('ui-test: use `-Smoke -Example ui_settings` (or `-Filter <tag>` without -Smoke). See `scripts/ui-test.ps1 -Help`.')
    exit 2
}

$filterName = ''
if ($Filter) {
    $filterName = $Filter.Trim().ToLowerInvariant()
    if ($blockedFilters -contains $filterName -or $filterName -eq '*') {
        [Console]::Error.WriteLine("ui-test: BLOCKED (filter '$filterName' is GTK/Linux-only and cannot run on Windows)")
        exit 3
    }
    if ($specialBlocked -contains $filterName) {
        [Console]::Error.WriteLine("ui-test: BLOCKED (filter '$filterName' is a bash-runner probe mode not implemented by scripts/ui-test.ps1)")
        exit 3
    }
    if ($filterName -ne 'contract' -and -not $knownFilters.Contains($filterName)) {
        [Console]::Error.WriteLine("ui-test: unknown filter '$filterName' (use -ListFilters)")
        exit 2
    }
}

if ([string]::IsNullOrWhiteSpace($Mode)) {
    [Console]::Error.WriteLine('ui-test: -Mode must not be empty')
    exit 2
}

$buildRoot = Join-Path $root 'lang\tests\ui\build\windows'
$logsDir = Join-Path $buildRoot 'logs'
if (-not (Test-Path -LiteralPath $buildRoot)) {
    New-Item -ItemType Directory -Path $buildRoot -Force | Out-Null
}
if (-not (Test-Path -LiteralPath $logsDir)) {
    New-Item -ItemType Directory -Path $logsDir -Force | Out-Null
}

# Environment expected by the UI test binary (mirrors scripts/ui-test.sh).
$env:CHEMICAL_UI_TEST_BACKEND = $Compiler
$env:CHEMICAL_UI_REPO_ROOT = $root
$env:CHEMICAL_UI_ASSETS_DEV = '1'
if ($env:CHEMICAL_UI_TEST_HEADED -ne '1') {
    $env:CHEMICAL_UI_TEST_HIDDEN = '1'
}

# --- Lint filter (cross-platform Python source lint; no compiler needed) -----
if ($filterName -eq 'lint') {
    $python = Find-PythonExe
    $lintPy = Join-Path $root 'scripts\ui_lint.py'
    if (-not (Test-Path -LiteralPath $lintPy)) {
        throw "Missing cross-platform lint implementation: '$lintPy'"
    }
    $lintTimeout = [Math]::Max($TimeoutSeconds, 300)
    $lintOut = Join-Path $logsDir 'lint.stdout.log'
    $lintErr = Join-Path $logsDir 'lint.stderr.log'
    $lintLog = Join-Path $logsDir 'lint.log'
    $lintFixOut = Join-Path $logsDir 'lint-fixtures.stdout.log'
    $lintFixErr = Join-Path $logsDir 'lint-fixtures.stderr.log'
    $lintFixLog = Join-Path $logsDir 'lint-fixtures.log'
    $lintJson = Join-Path $logsDir 'lint.json'
    $lintJsonErr = Join-Path $logsDir 'lint-json.stderr.log'
    $utf8 = New-Object Text.UTF8Encoding($false)

    $r1 = Invoke-ProcessWithTimeout -FilePath $python -Arguments @($lintPy) -StdOutLog $lintOut -StdErrLog $lintErr -TimeoutSeconds $lintTimeout -WorkingDirectory $root
    [IO.File]::WriteAllText($lintLog, $r1.Output + $r1.Error, $utf8)
    $r2 = Invoke-ProcessWithTimeout -FilePath $python -Arguments @($lintPy, '--fixtures') -StdOutLog $lintFixOut -StdErrLog $lintFixErr -TimeoutSeconds $lintTimeout -WorkingDirectory $root
    [IO.File]::WriteAllText($lintFixLog, $r2.Output + $r2.Error, $utf8)
    $r3 = Invoke-ProcessWithTimeout -FilePath $python -Arguments @($lintPy, '--json') -StdOutLog $lintJson -StdErrLog $lintJsonErr -TimeoutSeconds $lintTimeout -WorkingDirectory $root

    Write-Host "[ui-test] filter=lint backend=$Compiler (python ui_lint.py)"
    if ($r1.Output) { Write-Host -NoNewline $r1.Output }
    if ($r1.Error) { Write-Host -NoNewline $r1.Error }
    if ($r2.Output) { Write-Host -NoNewline $r2.Output }
    if ($r2.Error) { Write-Host -NoNewline $r2.Error }
    if ($r3.Error) { Write-Host -NoNewline $r3.Error }

    $lintOk = $true
    if ($r1.TimedOut -or $r1.ExitCode -ne 0) { $lintOk = $false }
    if ($r2.TimedOut -or $r2.ExitCode -ne 0) { $lintOk = $false }
    if ($r3.TimedOut -or $r3.ExitCode -ne 0) { $lintOk = $false }
    if (-not $lintOk) {
        Write-Host ("ui-test: lint FAIL (clean={0}/fixtures={1}/json={2}; logs in {3})" -f $r1.ExitCode, $r2.ExitCode, $r3.ExitCode, $logsDir)
        exit 1
    }
    Write-Host "[ui-test] PASS ($Compiler, filter=lint)"
    exit 0
}

# Resolve compiler only after -Help/-ListFilters/blocked checks so those work
# without a built compiler or Visual Studio.
$compilerName = if ($Compiler -eq 'llvm') { 'Compiler' } else { 'TCCCompiler' }
if ($CompilerPath) {
    if ([IO.Path]::IsPathRooted($CompilerPath)) {
        $compilerExe = [IO.Path]::GetFullPath($CompilerPath)
    } else {
        $compilerExe = [IO.Path]::GetFullPath((Join-Path $root $CompilerPath))
    }
} else {
    $compilerExe = Join-Path $root ("cmake-build-debug\" + $compilerName + '.exe')
}
if (-not (Test-Path -LiteralPath $compilerExe)) {
    throw "Compiler binary not found: '$compilerExe'. Run ./scripts/build.ps1 first (or pass -CompilerPath)."
}

$needBuild = (-not $NoBuild) -or ($Smoke -and (-not $NoBuild))
if ($needBuild) {
    Initialize-VsEnvironment
}

# --- Smoke mode ---------------------------------------------------------------
if ($Smoke) {
    $smokeMod = Join-Path $root ("lang\examples\" + $Example + '\app\chemical.mod')
    if (-not (Test-Path -LiteralPath $smokeMod)) {
        throw "Smoke example manifest not found: '$smokeMod'. The ui_* examples live under lang/examples/."
    }
    $smokeExe = if ($Output) {
        if ([IO.Path]::IsPathRooted($Output)) { [IO.Path]::GetFullPath($Output) } else { [IO.Path]::GetFullPath((Join-Path $root $Output)) }
    } else {
        Join-Path $buildRoot ("smoke\" + $Example + '.exe')
    }
    $smokeExeDir = Split-Path -Parent $smokeExe
    if ($smokeExeDir -and -not (Test-Path -LiteralPath $smokeExeDir)) {
        New-Item -ItemType Directory -Path $smokeExeDir -Force | Out-Null
    }
    $smokeScratch = Join-Path $buildRoot ("smoke\build_" + $Example)
    $smokeBuildLog = Join-Path $logsDir ("smoke-build-" + $Example + '-' + $Compiler + '.log')
    if (-not $NoBuild) {
        Remove-Item -LiteralPath $smokeExe -Force -ErrorAction SilentlyContinue
        $smokeArgs = @($smokeMod, '-o', $smokeExe, '--build-dir', $smokeScratch, '--mode', $Mode, '--no-cache')
        Invoke-CompileChecked -CompilerExe $compilerExe -Arguments $smokeArgs -LogPath $smokeBuildLog -Label "smoke build ($Example, $Compiler)"
    }
    if (-not (Test-Path -LiteralPath $smokeExe)) {
        throw "Missing smoke executable '$smokeExe' (omit -NoBuild to build it)."
    }
    if ($BuildOnly) {
        Write-Host "[ui-test] SMOKE BUILD OK: $smokeExe"
        exit 0
    }
    $smokeOut = Join-Path $logsDir ("smoke-run-" + $Example + '.log')
    $smokeErr = Join-Path $logsDir ("smoke-run-" + $Example + '.stderr.log')
    $runArgs = @('--ui-headless', '--ui-width=1024', '--ui-height=768')
    $result = Invoke-ProcessWithTimeout -FilePath $smokeExe -Arguments $runArgs -StdOutLog $smokeOut -StdErrLog $smokeErr -TimeoutSeconds $TimeoutSeconds -WorkingDirectory $root
    Write-Host "[ui-test] SMOKE example=$Example ($Compiler, headless)"
    Write-ProcessOutput -Result $result
    if ($result.TimedOut) {
        Write-Host "[ui-test] SMOKE FAIL ($Example): timed out after ${TimeoutSeconds}s"
        exit 1
    }
    if ($result.ExitCode -ne 0) {
        Write-Host "[ui-test] SMOKE FAIL ($Example, exit $($result.ExitCode))"
        exit 1
    }
    Write-Host "[ui-test] SMOKE PASS ($Example, headless, exit 0)"
    exit 0
}

# --- Contract filter ----------------------------------------------------------
if ($filterName -eq 'contract') {
    $contractMod = Join-Path $root 'lang\tests\ui\contracts\chemical.mod'
    if (-not (Test-Path -LiteralPath $contractMod)) {
        throw "Contract manifest not found: '$contractMod'"
    }
    $contractExe = Join-Path $buildRoot ("ui_contracts_" + $Compiler + '.exe')
    $contractScratch = Join-Path $buildRoot ("build_contract_" + $Compiler)
    $contractBuildLog = Join-Path $logsDir ("contract-build-" + $Compiler + '.log')
    if (-not $NoBuild) {
        Remove-Item -LiteralPath $contractExe -Force -ErrorAction SilentlyContinue
        $contractArgs = @($contractMod, '-o', $contractExe, '--build-dir', $contractScratch, '--mode', $Mode, '--no-cache')
        Invoke-CompileChecked -CompilerExe $compilerExe -Arguments $contractArgs -LogPath $contractBuildLog -Label "contract build ($Compiler)"
    }
    if (-not (Test-Path -LiteralPath $contractExe)) {
        throw "Missing contract executable '$contractExe' (omit -NoBuild)."
    }
    if ($BuildOnly) {
        Write-Host "[ui-test] BUILD OK: $contractExe"
        exit 0
    }
    $contractOut = Join-Path $logsDir 'ci-contract.log'
    $contractErr = Join-Path $logsDir 'ci-contract.stderr.log'
    $result = Invoke-ProcessWithTimeout -FilePath $contractExe -Arguments @() -StdOutLog $contractOut -StdErrLog $contractErr -TimeoutSeconds $TimeoutSeconds -WorkingDirectory $root
    Write-Host "[ui-test] filter=contract backend=$Compiler"
    Write-ProcessOutput -Result $result
    if ($result.TimedOut) {
        Write-Host "[ui-test] FAIL ($Compiler, filter=contract): timed out after ${TimeoutSeconds}s"
        exit 1
    }
    $combined = $result.Output + "`n" + $result.Error
    if ($result.ExitCode -ne 0) {
        Write-Host "[ui-test] FAIL ($Compiler, filter=contract, exit $($result.ExitCode))"
        exit 1
    }
    if ($combined -match '(?m)\b(BLOCKED|SKIPPED)\b' -or $combined -notmatch '(?m)^ui contract PASS\s*$') {
        Write-Host "[ui-test] FAIL ($Compiler, filter=contract): missing 'ui contract PASS' or reported BLOCKED/SKIPPED"
        exit 1
    }
    Write-Host "[ui-test] PASS ($Compiler, filter=contract)"
    exit 0
}

# --- Main UI test binary ------------------------------------------------------
$exePath = if ($Output) {
    if ([IO.Path]::IsPathRooted($Output)) { [IO.Path]::GetFullPath($Output) } else { [IO.Path]::GetFullPath((Join-Path $root $Output)) }
} else {
    Join-Path $buildRoot ("ui_tests_" + $Compiler + '.exe')
}
$exeDir = Split-Path -Parent $exePath
if ($exeDir -and -not (Test-Path -LiteralPath $exeDir)) {
    New-Item -ItemType Directory -Path $exeDir -Force | Out-Null
}
if ($BuildDir) {
    if ([IO.Path]::IsPathRooted($BuildDir)) { $scratchDir = [IO.Path]::GetFullPath($BuildDir) } else { $scratchDir = [IO.Path]::GetFullPath((Join-Path $root $BuildDir)) }
} else {
    $scratchDir = Join-Path $buildRoot ("build_" + $Compiler)
}
$buildLog = Join-Path $logsDir ("ui-test-build-" + $Compiler + '.log')

if (-not (Test-Path -LiteralPath $mod)) {
    throw "UI test manifest not found: '$mod'"
}

if (-not $NoBuild) {
    Remove-Item -LiteralPath $exePath -Force -ErrorAction SilentlyContinue
    $buildArgs = @($mod, '-o', $exePath, '--build-dir', $scratchDir, '--mode', $Mode, '--no-cache')
    Invoke-CompileChecked -CompilerExe $compilerExe -Arguments $buildArgs -LogPath $buildLog -Label "UI test build ($Compiler)"
}

if (-not (Test-Path -LiteralPath $exePath)) {
    throw "Missing UI test executable '$exePath' (omit -NoBuild to build it)."
}
if ($BuildOnly) {
    Write-Host "[ui-test] BUILD OK: $exePath"
    exit 0
}

$runFilters = @()
$requiredRun = $false
if ($filterName) {
    $runFilters = @($filterName)
    $requiredRun = ($defaultFilters -contains $filterName)
} else {
    $runFilters = $defaultFilters
    $requiredRun = $true
}

$failed = @()
foreach ($f in $runFilters) {
    $stdout = Join-Path $logsDir ("ci-" + $f + ".log")
    $stderr = Join-Path $logsDir ("ci-" + $f + ".stderr.log")
    Write-Host "[ui-test] filter=$f backend=$Compiler"
    $result = Invoke-ProcessWithTimeout -FilePath $exePath -Arguments @('--filter', $f) -StdOutLog $stdout -StdErrLog $stderr -TimeoutSeconds $TimeoutSeconds -WorkingDirectory $root
    Write-ProcessOutput -Result $result
    if ($result.TimedOut) {
        Write-Host "[ui-test] FAIL ($Compiler, filter=$f): timed out after ${TimeoutSeconds}s"
        $failed += $f
        continue
    }
    $combined = $result.Output + "`n" + $result.Error
    if ($result.ExitCode -ne 0) {
        Write-Host "[ui-test] FAIL ($Compiler, filter=$f, exit $($result.ExitCode))"
        $failed += $f
        continue
    }
    if ($requiredRun -and ($combined -match '(?m)\b(BLOCKED|SKIPPED)\b')) {
        Write-Host "[ui-test] FAIL ($Compiler, filter=$f): required filter reported BLOCKED/SKIPPED"
        $failed += $f
        continue
    }
    $token = Get-ExpectedToken -FilterName $f
    $pattern = '(?m)^ui ' + [regex]::Escape($token) + ' PASS\s*$'
    if ($combined -notmatch $pattern) {
        Write-Host "[ui-test] FAIL ($Compiler, filter=$f): missing expected marker 'ui $token PASS'"
        $failed += $f
        continue
    }
    Write-Host "[ui-test] PASS ($Compiler, filter=$f)"
}

if ($failed.Count -gt 0) {
    Write-Host ("[ui-test] FAILED filters: " + ($failed -join ', '))
    exit 1
}
Write-Host ("[ui-test] PASS ($Compiler, filters=" + ($runFilters -join ',') + ")")
exit 0
