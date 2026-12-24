param(
    [string]$Cli = '',
    [string]$App = '',
    [string]$Compiler = '',
    [string]$Resources = '',
    [string]$Python = '',
    [string]$ArtifactDir = '',
    [string]$Timeout = '30',
    [switch]$SkipBuild,
    [switch]$SkipCliProbe,
    [switch]$SkipMcpProbe,
    [switch]$WithTempDiscovery,
    [switch]$WithRawProbe,
    [switch]$KeepSmokeTemp
)

# End-to-end Windows probe for ui_cli + the MCP stdio adapter.
#
# 1. Builds ui_cli.exe (via ui-cli-windows.ps1) and the real Win32 debug app
#    (lang/tests/ui_windows_debug) with the same worktree libs.
# 2. Runs an explicit smoke flow: starts the app with CHEMICAL_UI_DEBUG_TOKEN
#    and --ui-debug-port=N, waits for the %LOCALAPPDATA% discovery file, drives
#    real ui_cli commands (hello/info/snapshot/find/inspect/action/input/
#    screenshot/audit/perf/capture/state/window/log/events/diff/shutdown),
#    checks screenshots + real PNG diff, and confirms clean shutdown.
# 3. Runs the adapted Python probes ui_cli_probe.py (with the CLI wrapper so
#    `diff` is exercised too) and ui-mcp-probe.py (full MCP handshake +
#    tools/list + tools/call), optionally the TEMP discovery run and raw probe.

$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $PSScriptRoot
$OutDir = Join-Path $Root 'lang\tests\ui\build\cli'
$ShimCompiler = Join-Path $OutDir 'compiler-shim\Compiler.exe'
$BuildDir = Join-Path $Root 'lang\tests\ui\build\win-probe'
$CliProbe = Join-Path $PSScriptRoot 'ui_cli_probe.py'
$McpProbe = Join-Path $PSScriptRoot 'ui-mcp-probe.py'
$McpAdapter = Join-Path $PSScriptRoot 'ui-mcp.py'
$DiffScript = Join-Path $PSScriptRoot 'ui-diff.py'
$CliWrapper = Join-Path $PSScriptRoot 'ui-cli-windows.ps1'
$AppMod = Join-Path $Root 'lang\tests\ui_windows_debug\chemical.mod'
$RawProbe = Join-Path $Root 'lang\tests\ui_windows_debug\probe.py'

if (-not $Python) { $Python = if ($env:CHEMICAL_UI_PYTHON) { $env:CHEMICAL_UI_PYTHON } else { 'python' } }
if (-not $Compiler) { $Compiler = if ($env:CHEMICAL_UI_COMPILER) { $env:CHEMICAL_UI_COMPILER } else { Join-Path $Root 'cmake-build-debug\Compiler.exe' } }
if ($Compiler -and (Test-Path -LiteralPath $Compiler)) { $Compiler = (Resolve-Path -LiteralPath $Compiler).Path }
if (-not $Resources) {
    if ($env:CHEMICAL_UI_RESOURCES) {
        $Resources = $env:CHEMICAL_UI_RESOURCES
    } elseif (Test-Path -LiteralPath $Compiler) {
        $rcand = Join-Path (Split-Path -Parent $Compiler) '..\out\host\lib\clang\22'
        if (Test-Path -LiteralPath $rcand) { $Resources = (Resolve-Path -LiteralPath $rcand).Path }
    }
}
if (-not $ArtifactDir) { $ArtifactDir = Join-Path $BuildDir 'evidence' }
$ArtifactDir = [System.IO.Path]::GetFullPath($ArtifactDir)
$LogDir = Join-Path $ArtifactDir 'logs'
$ArtDir = Join-Path $ArtifactDir 'artifacts'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
New-Item -ItemType Directory -Force -Path $ArtDir | Out-Null
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
$SummaryLog = Join-Path $LogDir 'windows-probe-summary.log'
if (Test-Path -LiteralPath $SummaryLog) { Remove-Item -LiteralPath $SummaryLog -Force }

function Write-Log([string]$text) {
    Write-Output $text
    Add-Content -LiteralPath $SummaryLog -Value $text -Encoding utf8
}

function Invoke-Capture([string]$LogPath, [string]$Label, [string[]]$Argv, [int]$Expect = 0) {
    $outFile = Join-Path $BuildDir ('cmd-out-' + [guid]::NewGuid().ToString('N') + '.log')
    $errFile = Join-Path $BuildDir ('cmd-err-' + [guid]::NewGuid().ToString('N') + '.log')
    $exe = $Argv[0]
    $rest = @($Argv | Select-Object -Skip 1)
    & $exe @rest > $outFile 2> $errFile
    $code = $LASTEXITCODE
    $out = if (Test-Path -LiteralPath $outFile) { [System.IO.File]::ReadAllText($outFile) } else { '' }
    $err = if (Test-Path -LiteralPath $errFile) { [System.IO.File]::ReadAllText($errFile) } else { '' }
    Remove-Item -LiteralPath $outFile, $errFile -Force -ErrorAction SilentlyContinue
    Add-Content -LiteralPath $LogPath -Value ("=== $Label (exit $code) ===") -Encoding utf8
    if ($out.Trim()) { Add-Content -LiteralPath $LogPath -Value $out.TrimEnd() -Encoding utf8 }
    if ($err.Trim()) { Add-Content -LiteralPath $LogPath -Value $err.TrimEnd() -Encoding utf8 }
    if ($code -ne $Expect) {
        throw "$Label exited $code (expected $Expect); stderr=$($err.Trim()) stdout=$($out.Trim())"
    }
    $obj = $null
    $last = ($out -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)
    if ($last) {
        try { $obj = $last | ConvertFrom-Json } catch { $obj = $null }
    }
    return @{ Code = $code; Out = $out; Err = $err; Obj = $obj }
}

# ---- build CLI (cached) ----
$cliExe = if ($Cli) { [System.IO.Path]::GetFullPath($Cli) } else { Join-Path $OutDir 'ui_cli.exe' }
if (-not $SkipBuild) {
    $cliArgs = @()
    if ($Compiler) { $cliArgs += @('--compiler', $Compiler) }
    if ($Resources) { $cliArgs += @('--resources', $Resources) }
    $cliArgs += @('build')
    & $CliWrapper @cliArgs 2>&1 | ForEach-Object { Write-Output ([string]$_) }
    if ($LASTEXITCODE -ne 0) { throw "ui_cli build failed (exit $LASTEXITCODE)" }
}
if (-not (Test-Path -LiteralPath $cliExe)) { throw "ui_cli executable missing: $cliExe" }

# ---- build/select real Win32 debug app ----
$appExe = if ($App) { [System.IO.Path]::GetFullPath($App) } else { Join-Path $BuildDir 'ui_windows_debug_app.exe' }
if (-not $SkipBuild -and -not $App) {
    $needAppBuild = $true
    if (Test-Path -LiteralPath $appExe) {
        $exeTime = (Get-Item -LiteralPath $appExe).LastWriteTimeUtc
        $newer = $false
        foreach ($srcFile in @((Get-ChildItem -LiteralPath (Join-Path $Root 'lang\tests\ui_windows_debug\src') -Recurse -File),
                               @((Get-Item -LiteralPath $AppMod)))) {
            if ($srcFile.LastWriteTimeUtc -gt $exeTime) { $newer = $true; break }
        }
        if (-not $newer) { $needAppBuild = $false }
    }
    if ($needAppBuild) {
        if (-not (Test-Path -LiteralPath $ShimCompiler)) { throw "compiler shim missing: $ShimCompiler (build ui_cli first)" }
        $appLog = Join-Path $LogDir 'app-build.log'
        $compilerArgs = @($AppMod, '-o', $appExe, '--mode', 'debug_quick', '--no-cache')
        if ($Resources) { $compilerArgs += @('--res', $Resources) }
        & $ShimCompiler @compilerArgs *> $appLog
        if ($LASTEXITCODE -ne 0) {
            Get-Content -LiteralPath $appLog -Tail 40 | ForEach-Object { Write-Output ([string]$_) }
            throw "ui_windows_debug app build failed (exit $LASTEXITCODE)"
        }
    }
}
if (-not (Test-Path -LiteralPath $appExe)) { throw "debug app missing: $appExe" }
Write-Log "== Windows UI CLI/MCP probe =="
Write-Log "cli=$cliExe"
Write-Log "app=$appExe"
Write-Log "python=$Python"

$failures = New-Object System.Collections.Generic.List[string]
$oldEnv = @{
    LOCALAPPDATA = $env:LOCALAPPDATA
    CHEMICAL_UI_CAPTURE_ROOT = $env:CHEMICAL_UI_CAPTURE_ROOT
    CHEMICAL_UI_DEBUG_TOKEN = $env:CHEMICAL_UI_DEBUG_TOKEN
    CHEMICAL_UI_QUIT_AFTER_MS = $env:CHEMICAL_UI_QUIT_AFTER_MS
}
$smokeRoot = Join-Path $env:TEMP ('chem-ui-win-probe-' + [guid]::NewGuid().ToString('N'))
$smokeLog = Join-Path $LogDir 'smoke.log'
$appProc = $null
$smokeOk = $true
try {
    # ---- explicit launch with token + --ui-debug-port=N ----
    if (Test-Path -LiteralPath $smokeLog) { Remove-Item -LiteralPath $smokeLog -Force }
    $diffLog = Join-Path $LogDir 'diff.log'
    if (Test-Path -LiteralPath $diffLog) { Remove-Item -LiteralPath $diffLog -Force }
    New-Item -ItemType Directory -Force -Path $smokeRoot | Out-Null
    $lad = Join-Path $smokeRoot 'lad\nested'
    $capRoot = Join-Path $smokeRoot 'captures'
    $token = 'chemical-ui-win-probe-token-0123456789'
    $env:LOCALAPPDATA = $lad
    $env:CHEMICAL_UI_CAPTURE_ROOT = $capRoot
    $env:CHEMICAL_UI_DEBUG_TOKEN = $token
    $env:CHEMICAL_UI_QUIT_AFTER_MS = '45000'
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $port = $listener.LocalEndpoint.Port
    $listener.Stop()
    $appProc = Start-Process -FilePath $appExe -ArgumentList @("--ui-debug-port=$port", '--audit-fixture', '--extra-window') -PassThru
    $disc = Join-Path $lad ("chemical-ui-$($appProc.Id).json")
    $deadline = (Get-Date).AddSeconds([double]$Timeout)
    while ((Get-Date) -lt $deadline -and -not (Test-Path -LiteralPath $disc)) {
        if ($appProc.HasExited) { break }
        Start-Sleep -Milliseconds 50
    }
    if (-not (Test-Path -LiteralPath $disc)) {
        throw "discovery file missing after explicit launch: $disc (app exited=$($appProc.HasExited))"
    }
    $discInfo = Get-Content -LiteralPath $disc -Raw -Encoding utf8 | ConvertFrom-Json
    if ([int]$discInfo.pid -ne $appProc.Id) { throw "discovery pid $($discInfo.pid) != app pid $($appProc.Id)" }
    if ([int]$discInfo.port -ne $port) { throw "discovery port $($discInfo.port) != requested $port" }
    if ([string]$discInfo.token -ne $token) { throw "discovery token does not match CHEMICAL_UI_DEBUG_TOKEN" }
    if ([string]$discInfo.protocol -ne 'ui.debug.v1') { throw "discovery protocol=$($discInfo.protocol)" }
    Add-Content -LiteralPath $smokeLog -Value "== explicit launch pid=$($appProc.Id) port=$port discovery=$disc ==" -Encoding utf8
    $appPid = [int]$appProc.Id

    $hello = (Invoke-Capture $smokeLog 'hello' @($cliExe, 'hello', '--pid', "$appPid") 0).Obj
    if ($hello.result.protocol -ne 'ui.debug.v1' -or [int]$hello.result.pid -ne $appPid) { throw "hello mismatch: $($hello | ConvertTo-Json -Compress)" }
    $helloDefault = (Invoke-Capture $smokeLog 'hello default discovery' @($cliExe, 'hello') 0).Obj
    if ([int]$helloDefault.result.pid -ne $appPid) { throw "default discovery picked pid $($helloDefault.result.pid), expected $appPid" }
    $info = (Invoke-Capture $smokeLog 'info' @($cliExe, 'info', '--pid', "$appPid") 0).Obj
    if ([int]$info.result.frame_count -lt 1) { throw "app.info frame_count < 1" }
    $snap = (Invoke-Capture $smokeLog 'snapshot' @($cliExe, 'snapshot', '--pid', "$appPid") 0).Obj
    if (@($snap.result.nodes).Count -lt 10) { throw "tree.snapshot returned too few nodes" }
    $found = (Invoke-Capture $smokeLog 'find' @($cliExe, 'find', '--pid', "$appPid", '--test-id', 'debug-action') 0).Obj
    if ([int]$found.result.count -lt 1) { throw "tree.find found no debug-action" }
    $inspected = (Invoke-Capture $smokeLog 'inspect' @($cliExe, 'inspect', '--pid', "$appPid", '--test-id', 'debug-action') 0).Obj
    if ($inspected.result.test_id -ne 'debug-action') { throw "node.inspect returned wrong node" }
    $acted = (Invoke-Capture $smokeLog 'action' @($cliExe, 'action', '--pid', "$appPid", '--test-id', 'debug-action') 0).Obj
    if (-not $acted.result.queued) { throw "action.invoke was not queued" }
    $null = Invoke-Capture $smokeLog 'frame step 1' @($cliExe, 'frame', 'step', '--pid', "$appPid") 0
    $null = Invoke-Capture $smokeLog 'wait idle 1' @($cliExe, 'wait', 'idle', '--pid', "$appPid", '--stable-ms', '100') 0

    $beforePng = Join-Path $ArtDir 'win-before.png'
    $afterPng = Join-Path $ArtDir 'win-after.png'
    $shotBefore = (Invoke-Capture $smokeLog 'screenshot before' @($cliExe, 'screenshot', '--pid', "$appPid", '--out', $beforePng) 0).Obj
    if (-not (Test-Path -LiteralPath $beforePng)) { throw "screenshot before missing" }
    $null = Invoke-Capture $smokeLog 'click gesture' @($cliExe, 'click', '--pid', "$appPid", '--test-id', 'debug-gesture') 0
    $null = Invoke-Capture $smokeLog 'type entry' @($cliExe, 'type', '--pid', "$appPid", '--test-id', 'debug-entry', 'hello') 0
    $null = Invoke-Capture $smokeLog 'key backspace' @($cliExe, 'key', '--pid', "$appPid", 'Backspace') 0
    $null = Invoke-Capture $smokeLog 'frame step 2' @($cliExe, 'frame', 'step', '--pid', "$appPid") 0
    $null = Invoke-Capture $smokeLog 'wait idle 2' @($cliExe, 'wait', 'idle', '--pid', "$appPid", '--stable-ms', '100') 0
    $shotAfter = (Invoke-Capture $smokeLog 'screenshot after' @($cliExe, 'screenshot', '--pid', "$appPid", '--out', $afterPng) 0).Obj
    if (-not (Test-Path -LiteralPath $afterPng)) { throw "screenshot after missing" }

    $audit = (Invoke-Capture $smokeLog 'audit (gate 6 expected)' @($cliExe, 'audit', '--pid', "$appPid") 6).Obj
    if ($audit.result.passed -ne $false) { throw "audit fixture unexpectedly passed" }
    $perf = (Invoke-Capture $smokeLog 'perf' @($cliExe, 'perf', '--pid', "$appPid") 0).Obj
    if ([int]$perf.result.count -lt 1) { throw "perf count < 1" }

    $null = Invoke-Capture $smokeLog 'capture start' @($cliExe, 'capture', 'start', '--pid', "$appPid", '--path', 'smoke-cap', '--max-frames', '4', '--include-input') 0
    $null = Invoke-Capture $smokeLog 'click during capture' @($cliExe, 'click', '--pid', "$appPid", '--test-id', 'debug-gesture') 0
    $null = Invoke-Capture $smokeLog 'frame step capture' @($cliExe, 'frame', 'step', '--pid', "$appPid") 0
    $null = Invoke-Capture $smokeLog 'wait idle capture' @($cliExe, 'wait', 'idle', '--pid', "$appPid", '--stable-ms', '60') 0
    $capStop = (Invoke-Capture $smokeLog 'capture stop' @($cliExe, 'capture', 'stop', '--pid', "$appPid") 0).Obj
    if ([int]$capStop.result.frames -lt 1 -or [int]$capStop.result.png_files -lt 1) { throw "capture wrote no frames" }
    $capManifest = Join-Path $capRoot 'smoke-cap\manifest.json'
    if (-not (Test-Path -LiteralPath $capManifest)) { throw "capture manifest missing: $capManifest" }
    Copy-Item -LiteralPath $capManifest -Destination (Join-Path $ArtDir 'smoke-capture-manifest.json') -Force

    $statePath = Join-Path $ArtDir 'win-state.json'
    $null = Invoke-Capture $smokeLog 'state snapshot' @($cliExe, 'state', 'snapshot', '--pid', "$appPid", '--out', $statePath) 0
    if (-not (Test-Path -LiteralPath $statePath)) { throw "state snapshot file missing" }
    $null = Invoke-Capture $smokeLog 'state restore' @($cliExe, 'state', 'restore', $statePath, '--pid', "$appPid") 0

    $wins = (Invoke-Capture $smokeLog 'windows' @($cliExe, 'windows', '--pid', "$appPid") 0).Obj
    if (@($wins.result.windows).Count -ne 2) { throw "window.list expected 2 windows" }
    $extra = @($wins.result.windows | Where-Object { -not $_.primary })[0]
    if ($null -eq $extra) { throw "no extra window in window.list" }
    $null = Invoke-Capture $smokeLog 'window focus extra' @($cliExe, 'window', 'focus', [string]$extra.id, '--pid', "$appPid") 0
    $extraPng = Join-Path $ArtDir 'win-extra.png'
    $null = Invoke-Capture $smokeLog 'screenshot extra' @($cliExe, 'screenshot', '--pid', "$appPid", '--out', $extraPng, '--window', [string]$extra.id) 0
    if (-not (Test-Path -LiteralPath $extraPng)) { throw "extra screenshot missing" }
    $null = Invoke-Capture $smokeLog 'window close extra' @($cliExe, 'window', 'close', [string]$extra.id, '--pid', "$appPid") 0

    $null = Invoke-Capture $smokeLog 'log' @($cliExe, 'log', '--pid', "$appPid", '--limit', '8') 0
    $events = (Invoke-Capture $smokeLog 'events' @($cliExe, 'events', '--pid', "$appPid", '--count', '1', '--wait-ms', '5000') 0).Obj
    if ([int]$events.result.count -lt 1) { throw "events delivered no event" }

    # Real PNG pixel diff via scripts/ui-diff.py over the evidence screenshots.
    $diffSame = (Invoke-Capture $diffLog 'ui-diff same' @($Python, $DiffScript, $beforePng, $beforePng) 0).Obj
    if (-not $diffSame.result.identical) { throw "ui-diff same image was not identical" }
    $diffChanged = (Invoke-Capture $diffLog 'ui-diff changed' @($Python, $DiffScript, $beforePng, $afterPng) 0).Obj
    if ([int]$diffChanged.result.changed_pixels -lt 1) { throw "ui-diff did not find changed pixels between screenshots" }
    if ($diffChanged.result.hash_a -ne $shotBefore.result.hash) { throw "ui-diff hash_a != screenshot hash" }

    $shut = (Invoke-Capture $smokeLog 'shutdown' @($cliExe, 'shutdown', '--pid', "$appPid", '--timeout-ms', '5000') 0).Obj
    if (-not $shut.result.shutdown -or -not $shut.result.discovery_removed) { throw "shutdown did not report discovery removal" }
    $deadline = (Get-Date).AddSeconds(5)
    while ((Get-Date) -lt $deadline -and (Test-Path -LiteralPath $disc)) { Start-Sleep -Milliseconds 50 }
    if (Test-Path -LiteralPath $disc) { throw "discovery file still present after shutdown" }
    if (-not $appProc.WaitForExit(5000)) { throw "app did not exit after shutdown" }
    $appProc = $null
    Write-Log "smoke: PASS (explicit token/port launch, ui_cli commands, ui-diff over real PNGs, shutdown)"
} catch {
    $smokeOk = $false
    $msg = "smoke: FAIL: $($_.Exception.Message)"
    Write-Log $msg
    $failures.Add($msg)
} finally {
    if ($null -ne $appProc) {
        if (-not $appProc.HasExited) {
            try {
                & $cliExe shutdown --pid "$($appProc.Id)" --timeout-ms 1500 2>$null | Out-Null
            } catch { }
            Start-Sleep -Milliseconds 300
            if (-not $appProc.HasExited) {
                & taskkill.exe /PID $appProc.Id /T /F 2>$null | Out-Null
            }
        }
        $appProc = $null
    }
    foreach ($key in @($oldEnv.Keys)) {
        $val = $oldEnv[$key]
        if ($null -eq $val) { Remove-Item "Env:$key" -ErrorAction SilentlyContinue }
        else { Set-Item "Env:$key" -Value $val }
    }
    if (-not $KeepSmokeTemp) {
        for ($try = 0; $try -lt 10; $try++) {
            if (-not (Test-Path -LiteralPath $smokeRoot)) { break }
            Remove-Item -LiteralPath $smokeRoot -Recurse -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $smokeRoot) { Start-Sleep -Milliseconds 200 }
        }
    }
}

function Run-PythonProbe([string]$LogName, [string[]]$ArgList, [string]$ExpectMarker) {
    $logPath = Join-Path $LogDir $LogName
    if (Test-Path -LiteralPath $logPath) { Remove-Item -LiteralPath $logPath -Force }
    Add-Content -LiteralPath $logPath -Value ("=== $Python " + ($ArgList -join ' ') + " ===") -Encoding utf8
    & $Python @ArgList 2>&1 | ForEach-Object {
        $line = [string]$_
        Add-Content -LiteralPath $logPath -Value $line -Encoding utf8
        Write-Output $line
    }
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        $msg = "$LogName failed with exit $code (log: $logPath)"
        Write-Log $msg
        $failures.Add($msg)
        return
    }
    $marked = Get-Content -LiteralPath $logPath | Select-String -SimpleMatch $ExpectMarker | Select-Object -Last 1
    if ($null -eq $marked) {
        $msg = "$LogName exited 0 but did not print '$ExpectMarker' (log: $logPath)"
        Write-Log $msg
        $failures.Add($msg)
        return
    }
    Write-Log "$LogName`: PASS $($marked.Line.Trim())"
}

if (-not $SkipCliProbe) {
    Run-PythonProbe 'ui-cli-probe.log' @($CliProbe, '--cli', $cliExe, '--app', $appExe, '--diff-cli', $CliWrapper, '--timeout', $Timeout) 'ui-cli PASS'
    if ($WithTempDiscovery) {
        Run-PythonProbe 'ui-cli-probe-temp.log' @($CliProbe, '--cli', $cliExe, '--app', $appExe, '--timeout', $Timeout, '--discovery-mode', 'temp') 'ui-cli PASS'
    }
}
if (-not $SkipMcpProbe) {
    Run-PythonProbe 'ui-mcp-probe.log' @($McpProbe, '--adapter', $McpAdapter, '--cli', $cliExe, '--app', $appExe, '--timeout', $Timeout) 'ui-mcp PASS'
}
if ($WithRawProbe) {
    $rawArt = Join-Path $ArtifactDir 'raw'
    New-Item -ItemType Directory -Force -Path $rawArt | Out-Null
    Run-PythonProbe 'ui-windows-debug-probe.log' @($RawProbe, '--exe', $appExe, '--artifact-dir', $rawArt) 'WINDOWS DEBUG PROBE PASS'
}

if ($failures.Count -gt 0) {
    foreach ($f in $failures) { Write-Log "FAIL: $f" }
    Write-Log 'WINDOWS UI CLI/MCP PROBE FAIL'
    exit 1
}
Write-Log 'WINDOWS UI CLI/MCP PROBE PASS'
exit 0
