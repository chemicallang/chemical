# Windows MCP stdio wrapper for the Chemical UI debug adapter.
#
# Builds/reuses ui_cli.exe via scripts/ui-cli-windows.ps1, then runs
# scripts/ui-mcp.py with stdout reserved strictly for MCP JSON-RPC. Build
# diagnostics are written to stderr.

$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $PSScriptRoot
$OutDir = Join-Path $Root 'lang\tests\ui\build\cli'
$Exe = if ($env:CHEMICAL_UI_CLI_EXE) { $env:CHEMICAL_UI_CLI_EXE } else { Join-Path $OutDir 'ui_cli.exe' }
$Python = if ($env:CHEMICAL_UI_PYTHON) { $env:CHEMICAL_UI_PYTHON } else { 'python' }
$BuildArgs = @()
$Rest = New-Object System.Collections.Generic.List[string]

$i = 0
while ($i -lt $args.Count) {
    $a = [string]$args[$i]
    if ($a -eq '--rebuild' -or $a -eq '-Rebuild') { $BuildArgs += '--rebuild'; $i += 1; continue }
    if ($a -eq '--compiler' -or $a -eq '-Compiler') {
        if ($i + 1 -ge $args.Count) { [Console]::Error.WriteLine('ui-mcp-windows: --compiler needs a path'); exit 2 }
        $BuildArgs += @('--compiler', [string]$args[$i + 1]); $i += 2; continue
    }
    if ($a.StartsWith('--compiler=')) { $BuildArgs += @('--compiler=' + $a.Substring(11)); $i += 1; continue }
    if ($a -eq '--resources' -or $a -eq '-Resources') {
        if ($i + 1 -ge $args.Count) { [Console]::Error.WriteLine('ui-mcp-windows: --resources needs a directory'); exit 2 }
        $BuildArgs += @('--resources', [string]$args[$i + 1]); $i += 2; continue
    }
    if ($a.StartsWith('--resources=')) { $BuildArgs += @('--resources=' + $a.Substring(12)); $i += 1; continue }
    if ($a -eq '--python' -or $a -eq '-Python') {
        if ($i + 1 -ge $args.Count) { [Console]::Error.WriteLine('ui-mcp-windows: --python needs a command'); exit 2 }
        $Python = [string]$args[$i + 1]; $i += 2; continue
    }
    if ($a.StartsWith('--python=')) { $Python = $a.Substring(9); $i += 1; continue }
    break
}
while ($i -lt $args.Count) {
    $Rest.Add([string]$args[$i])
    $i += 1
}

$adapterArgs = @($Rest.ToArray())
$isVersion = $adapterArgs -contains '--version'
$hasCli = $adapterArgs -contains '--cli'
if ((-not $isVersion) -and (-not $hasCli)) {
    $cliWrapper = Join-Path $PSScriptRoot 'ui-cli-windows.ps1'
    $stdout = & $cliWrapper @BuildArgs build
    $buildRc = $LASTEXITCODE
    foreach ($line in @($stdout)) {
        if ($null -ne $line) { [Console]::Error.WriteLine([string]$line) }
    }
    if ($buildRc -ne 0) {
        [Console]::Error.WriteLine("ui-mcp-windows: ui_cli build failed (exit $buildRc)")
        exit $buildRc
    }
}

$mcpArgs = @()
if ((-not $isVersion) -and (-not $hasCli)) { $mcpArgs += @('--cli', $Exe) }
$mcpArgs += $adapterArgs
& $Python (Join-Path $PSScriptRoot 'ui-mcp.py') @mcpArgs
exit $LASTEXITCODE
