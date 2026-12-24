# Windows build/run wrapper for the self-built Chemical UI debug CLI.
#
#   scripts/ui-cli-windows.ps1 build
#   scripts/ui-cli-windows.ps1 --rebuild hello --pid 1234
#   scripts/ui-cli-windows.ps1 run path\to\app.exe --audit-fixture
#   scripts/ui-cli-windows.ps1 diff A.png B.png
#   scripts/ui-cli-windows.ps1 mcp --artifact-dir out\mcp
#
# Exit codes are the CLI's own (PROTOCOL.md section 3), plus 1 for a build
# failure and 2 for a usage error in this wrapper.

$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $PSScriptRoot
$CliMod = Join-Path $Root 'lang\tests\ui_cli\chemical.mod'
$LibsTarget = Join-Path $Root 'lang\libs'
$OutDir = Join-Path $Root 'lang\tests\ui\build\cli'
$Exe = if ($env:CHEMICAL_UI_CLI_EXE) { $env:CHEMICAL_UI_CLI_EXE } else { Join-Path $OutDir 'ui_cli.exe' }
$Python = if ($env:CHEMICAL_UI_PYTHON) { $env:CHEMICAL_UI_PYTHON } else { 'python' }
$Compiler = if ($env:CHEMICAL_UI_COMPILER) { $env:CHEMICAL_UI_COMPILER } else { '' }
$Resources = if ($env:CHEMICAL_UI_RESOURCES) { $env:CHEMICAL_UI_RESOURCES } else { '' }
$Rebuild = $false
$Rest = New-Object System.Collections.Generic.List[string]

function Show-Usage {
    @'
Usage: scripts/ui-cli-windows.ps1 [--rebuild] [--compiler PATH] [--resources DIR] <command> [...]
       scripts/ui-cli-windows.ps1 build
       scripts/ui-cli-windows.ps1 diff A.png B.png [--max-diff-pixels N]
       scripts/ui-cli-windows.ps1 mcp [adapter args]

Builds lang/tests/ui_cli (cached) with a temp compiler shim whose libs junction
points at this worktree, then runs ui_cli.exe with the remaining arguments.
`diff` runs scripts/ui-diff.py (real PNG pixels); `mcp` runs scripts/ui-mcp.py
(stdout reserved for MCP JSON-RPC). Set CHEMICAL_UI_COMPILER,
CHEMICAL_UI_RESOURCES, CHEMICAL_UI_CLI_EXE or CHEMICAL_UI_PYTHON to override.
'@ | Write-Output
}

function Resolve-CompilerPath {
    if ($Compiler) {
        if (Test-Path -LiteralPath $Compiler) {
            return (Resolve-Path -LiteralPath $Compiler).Path
        }
        throw "compiler not found: $Compiler"
    }
    $local = Join-Path $Root 'cmake-build-debug\Compiler.exe'
    if (Test-Path -LiteralPath $local) {
        return (Resolve-Path -LiteralPath $local).Path
    }
    throw "Compiler.exe not found; pass --compiler PATH or set CHEMICAL_UI_COMPILER"
}

function Resolve-Resources {
    if ($Resources) {
        if (Test-Path -LiteralPath $Resources) {
            return (Resolve-Path -LiteralPath $Resources).Path
        }
        throw "resources directory not found: $Resources"
    }
    $compilerDir = Split-Path -Parent (Resolve-CompilerPath)
    $candidate = Join-Path $compilerDir '..\out\host\lib\clang\22'
    if (Test-Path -LiteralPath $candidate) {
        return (Resolve-Path -LiteralPath $candidate).Path
    }
    return ''
}

function Get-CompilerShim([string]$CompilerPath) {
    $shimDir = Join-Path $OutDir 'compiler-shim'
    New-Item -ItemType Directory -Force -Path $shimDir | Out-Null
    $shimExe = Join-Path $shimDir 'Compiler.exe'
    $src = Get-Item -LiteralPath $CompilerPath
    $needCopy = $true
    if (Test-Path -LiteralPath $shimExe) {
        $dst = Get-Item -LiteralPath $shimExe
        if ($dst.Length -eq $src.Length -and $dst.LastWriteTimeUtc -eq $src.LastWriteTimeUtc) {
            $needCopy = $false
        }
    }
    if ($needCopy) {
        Copy-Item -LiteralPath $CompilerPath -Destination $shimExe -Force
    }
    $dllSrc = Join-Path (Split-Path -Parent $CompilerPath) 'libtcc.dll'
    if (Test-Path -LiteralPath $dllSrc) {
        $dllDst = Join-Path $shimDir 'libtcc.dll'
        $needDll = $true
        if (Test-Path -LiteralPath $dllDst) {
            $d1 = Get-Item -LiteralPath $dllSrc
            $d2 = Get-Item -LiteralPath $dllDst
            if ($d1.Length -eq $d2.Length -and $d1.LastWriteTimeUtc -eq $d2.LastWriteTimeUtc) {
                $needDll = $false
            }
        }
        if ($needDll) {
            Copy-Item -LiteralPath $dllSrc -Destination $dllDst -Force
        }
    }
    $libsLink = Join-Path $shimDir 'libs'
    if (Test-Path -LiteralPath $libsLink) {
        # Delete only the junction itself; never recurse into the target libs.
        try { [System.IO.Directory]::Delete($libsLink, $false) } catch { }
    }
    New-Item -ItemType Junction -Path $libsLink -Target $LibsTarget -ErrorAction Stop | Out-Null
    if (-not (Test-Path -LiteralPath $libsLink)) {
        throw "cannot create libs junction: $libsLink -> $LibsTarget"
    }
    return $shimExe
}

function Test-NeedsBuild {
    if (-not (Test-Path -LiteralPath $Exe)) { return $true }
    $exeTime = (Get-Item -LiteralPath $Exe).LastWriteTimeUtc
    $paths = @(
        (Join-Path $Root 'lang\libs\ui_cli\chemical.mod'),
        (Join-Path $Root 'lang\tests\ui_cli\chemical.mod')
    )
    foreach ($dir in @(
        (Join-Path $Root 'lang\libs\ui_cli\src'),
        (Join-Path $Root 'lang\tests\ui_cli\src')
    )) {
        if (Test-Path -LiteralPath $dir) {
            foreach ($f in (Get-ChildItem -LiteralPath $dir -Recurse -File)) {
                $paths += $f.FullName
            }
        }
    }
    foreach ($p in $paths) {
        if ((Get-Item -LiteralPath $p).LastWriteTimeUtc -gt $exeTime) { return $true }
    }
    return $false
}

function Invoke-Build {
    if ((-not $Rebuild) -and (-not (Test-NeedsBuild))) { return }
    $compilerPath = Resolve-CompilerPath
    $resourcesPath = Resolve-Resources
    $shim = Get-CompilerShim $compilerPath
    $exeDir = Split-Path -Parent $Exe
    if ($exeDir) { New-Item -ItemType Directory -Force -Path $exeDir | Out-Null }
    $logDir = Join-Path $OutDir 'logs'
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $logPath = Join-Path $logDir 'cli-build.log'
    $compilerArgs = @($CliMod, '-o', $Exe, '--mode', 'debug_quick', '--no-cache')
    if ($resourcesPath) { $compilerArgs += @('--res', $resourcesPath) }
    & $shim @compilerArgs *> $logPath
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        [Console]::Error.WriteLine("ui-cli-windows: build failed (exit $code); log: $logPath")
        if (Test-Path -LiteralPath $logPath) {
            Get-Content -LiteralPath $logPath -Tail 40 | ForEach-Object {
                [Console]::Error.WriteLine([string]$_)
            }
        }
        exit 1
    }
    if (-not (Test-Path -LiteralPath $Exe)) {
        [Console]::Error.WriteLine("ui-cli-windows: compiler reported success but $Exe is missing")
        exit 1
    }
}

# Wrapper flags are only recognized before the CLI command so arguments such as
# `run -- app.exe --something` are passed through unchanged.
$i = 0
while ($i -lt $args.Count) {
    $a = [string]$args[$i]
    if ($a -eq '--rebuild' -or $a -eq '-Rebuild') {
        $Rebuild = $true; $i += 1; continue
    }
    if ($a -eq '--compiler' -or $a -eq '-Compiler') {
        if ($i + 1 -ge $args.Count) { [Console]::Error.WriteLine('ui-cli-windows: --compiler needs a path'); exit 2 }
        $Compiler = [string]$args[$i + 1]; $i += 2; continue
    }
    if ($a.StartsWith('--compiler=')) { $Compiler = $a.Substring(11); $i += 1; continue }
    if ($a -eq '--resources' -or $a -eq '-Resources') {
        if ($i + 1 -ge $args.Count) { [Console]::Error.WriteLine('ui-cli-windows: --resources needs a directory'); exit 2 }
        $Resources = [string]$args[$i + 1]; $i += 2; continue
    }
    if ($a.StartsWith('--resources=')) { $Resources = $a.Substring(12); $i += 1; continue }
    if ($a -eq '--exe' -or $a -eq '-Exe') {
        if ($i + 1 -ge $args.Count) { [Console]::Error.WriteLine('ui-cli-windows: --exe needs a path'); exit 2 }
        $Exe = [string]$args[$i + 1]; $i += 2; continue
    }
    if ($a.StartsWith('--exe=')) { $Exe = $a.Substring(6); $i += 1; continue }
    if ($a -eq '--python' -or $a -eq '-Python') {
        if ($i + 1 -ge $args.Count) { [Console]::Error.WriteLine('ui-cli-windows: --python needs a command'); exit 2 }
        $Python = [string]$args[$i + 1]; $i += 2; continue
    }
    if ($a.StartsWith('--python=')) { $Python = $a.Substring(9); $i += 1; continue }
    break
}
while ($i -lt $args.Count) {
    $Rest.Add([string]$args[$i])
    $i += 1
}

if ($Rest.Count -eq 0) {
    Show-Usage
    exit 2
}
$cmd = $Rest[0]
if ($cmd -eq '--help' -or $cmd -eq '-h') {
    Show-Usage
    exit 0
}
if ($cmd -eq 'build' -and $Rest.Count -eq 1) {
    Invoke-Build
    Write-Output "ui-cli: built $Exe"
    exit 0
}
if ($cmd -eq 'diff') {
    $diffArgs = @()
    if ($Rest.Count -gt 1) { $diffArgs = $Rest.GetRange(1, $Rest.Count - 1).ToArray() }
    & $Python (Join-Path $PSScriptRoot 'ui-diff.py') @diffArgs
    exit $LASTEXITCODE
}
if ($cmd -eq 'mcp') {
    Invoke-Build
    $mcpArgs = @('--cli', $Exe)
    if ($Rest.Count -gt 1) { $mcpArgs += $Rest.GetRange(1, $Rest.Count - 1).ToArray() }
    & $Python (Join-Path $PSScriptRoot 'ui-mcp.py') @mcpArgs
    exit $LASTEXITCODE
}

Invoke-Build
$cliArgs = $Rest.ToArray()
& $Exe @cliArgs
exit $LASTEXITCODE
