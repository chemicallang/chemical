# windows-env.ps1 - shared helpers for the Chemical Windows PowerShell scripts.
#
# Dot-source this file from setup.ps1, build.ps1, ui-test.ps1 and
# ui-ci-windows.ps1. It only defines functions; importing it changes nothing.

function Get-ChemicalRepoRoot {
    param([string]$ScriptDir = $PSScriptRoot)
    return (Resolve-Path -LiteralPath (Join-Path $ScriptDir '..')).Path
}

function Find-VisualStudio {
    # Returns the full path to vcvars64.bat, or $null when no VS x64 C++ tools
    # installation can be located. Honors CHEMICAL_VS_PATH (VS install root).
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:CHEMICAL_VS_PATH) { $candidates.Add($env:CHEMICAL_VS_PATH) }

    $vswhereCandidates = New-Object System.Collections.Generic.List[string]
    $pf86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    $pf = [Environment]::GetEnvironmentVariable('ProgramFiles')
    if ($pf86) { $vswhereCandidates.Add((Join-Path $pf86 'Microsoft Visual Studio\Installer\vswhere.exe')) }
    if ($pf) { $vswhereCandidates.Add((Join-Path $pf 'Microsoft Visual Studio\Installer\vswhere.exe')) }
    $vswhereCmd = Get-Command vswhere.exe -ErrorAction SilentlyContinue
    if ($vswhereCmd) { $vswhereCandidates.Add($vswhereCmd.Source) }

    foreach ($vswhere in $vswhereCandidates) {
        if (-not $vswhere -or -not (Test-Path -LiteralPath $vswhere)) { continue }
        try {
            $found = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
            $rc = $LASTEXITCODE
            if ($rc -eq 0 -and $found) {
                foreach ($line in @($found)) {
                    if ($line -and $line.Trim()) { $candidates.Add($line.Trim()) }
                }
            }
        } catch {
            # Try the next locator; a broken vswhere must not hide known paths.
        }
    }

    if ($pf) {
        foreach ($edition in @('Community', 'Professional', 'Enterprise', 'BuildTools')) {
            $candidates.Add((Join-Path $pf ("Microsoft Visual Studio\2022\" + $edition)))
        }
    }
    if ($pf86) {
        foreach ($edition in @('Community', 'Professional', 'Enterprise', 'BuildTools')) {
            $candidates.Add((Join-Path $pf86 ("Microsoft Visual Studio\2022\" + $edition)))
        }
    }

    foreach ($candidate in $candidates) {
        if (-not $candidate) { continue }
        $vcvars = Join-Path $candidate 'VC\Auxiliary\Build\vcvars64.bat'
        if (Test-Path -LiteralPath $vcvars) {
            return (Resolve-Path -LiteralPath $vcvars).Path
        }
    }
    return $null
}

function Initialize-VsEnvironment {
    # Loads the x64 MSVC environment (INCLUDE/LIB/PATH) from vcvars64.bat into
    # the current process. Idempotent: skips when INCLUDE/LIB/cl.exe are ready.
    param([switch]$Quiet)

    if ($env:INCLUDE -and $env:LIB -and (Get-Command cl.exe -ErrorAction SilentlyContinue)) {
        if (-not $Quiet) { Write-Host '[env] MSVC x64 environment already initialized' }
        return
    }

    if (-not [Environment]::Is64BitOperatingSystem) {
        throw 'Chemical Windows scripts require 64-bit Windows (x64 MSVC toolchain).'
    }

    $vcvars = Find-VisualStudio
    if (-not $vcvars) {
        throw @'
Visual Studio 2022 with the MSVC x64 C++ toolchain was not found.
Install Visual Studio 2022 (or Build Tools) with "Desktop development with C++"
and the Windows SDK, or set CHEMICAL_VS_PATH to the Visual Studio install root
(for example D:\Software\VisualStudio\IDE), or run from a Developer PowerShell.
'@
    }

    # Dump the environment produced by vcvars64.bat through a temporary batch
    # file. This avoids cmd.exe quoting differences between shells.
    $tmpBat = Join-Path ([IO.Path]::GetTempPath()) ("chemical_vcvars_{0}_{1}.bat" -f $PID, [Guid]::NewGuid().ToString('N'))
    $batch = "@echo off`r`ncall `"$vcvars`" >nul 2>&1`r`nif errorlevel 1 exit /b 1`r`nset`r`n"
    [IO.File]::WriteAllText($tmpBat, $batch, [Text.Encoding]::ASCII)
    try {
        $lines = & cmd.exe /d /c "`"$tmpBat`"" 2>&1
        $rc = $LASTEXITCODE
    } finally {
        Remove-Item -LiteralPath $tmpBat -Force -ErrorAction SilentlyContinue
    }
    if ($rc -ne 0 -or -not $lines) {
        throw "Failed to initialize the MSVC x64 environment from '$vcvars' (cmd exit $rc)."
    }

    $applied = 0
    foreach ($line in @($lines)) {
        $text = [string]$line
        $idx = $text.IndexOf('=')
        if ($idx -le 0) { continue }
        $name = $text.Substring(0, $idx)
        $value = $text.Substring($idx + 1)
        # cmd's `set` includes hidden per-drive variables like `=C:=C:\`.
        if ($name.StartsWith('=')) { continue }
        try {
            [Environment]::SetEnvironmentVariable($name, $value, 'Process')
            $applied++
        } catch {
            # Ignore variables .NET refuses to set; the compiler variables matter.
        }
    }

    if (-not (Get-Command cl.exe -ErrorAction SilentlyContinue)) {
        throw "vcvars64.bat ran but cl.exe is still not on PATH (vcvars: '$vcvars'). Reinstall the MSVC x64 build tools."
    }
    if (-not $Quiet) {
        Write-Host "[env] Initialized MSVC x64 environment from $vcvars ($applied variables)"
    }
}

function Find-GitBash {
    # Locate a real Git Bash (MINGW/MSYS), not the WSL bash.exe stub.
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($env:CHEMICAL_BASH) { $candidates.Add($env:CHEMICAL_BASH) }
    $pf = [Environment]::GetEnvironmentVariable('ProgramFiles')
    $lad = [Environment]::GetEnvironmentVariable('LOCALAPPDATA')
    if ($pf) {
        $candidates.Add((Join-Path $pf 'Git\bin\bash.exe'))
        $candidates.Add((Join-Path $pf 'Git\usr\bin\bash.exe'))
    }
    if ($lad) {
        $candidates.Add((Join-Path $lad 'Programs\Git\bin\bash.exe'))
        $candidates.Add((Join-Path $lad 'Programs\Git\usr\bin\bash.exe'))
    }
    $cmd = Get-Command bash.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates.Add($cmd.Source) }

    foreach ($candidate in $candidates) {
        if (-not $candidate -or -not (Test-Path -LiteralPath $candidate)) { continue }
        try {
            $uname = & $candidate -lc 'uname -s 2>/dev/null || true' 2>$null
            if ($LASTEXITCODE -eq 0 -and ($uname -match 'MINGW|MSYS|CYGWIN')) {
                return $candidate
            }
        } catch {
            # Not a usable bash; keep looking.
        }
    }
    return $null
}

function Find-PythonExe {
    # Locate a working Python 3 as `python` (the Windows `python3` alias is
    # often the broken Microsoft Store stub).
    $cmd = Get-Command python.exe -ErrorAction SilentlyContinue
    if (-not $cmd) { $cmd = Get-Command python -ErrorAction SilentlyContinue }
    if (-not $cmd) {
        throw 'Python 3 was not found as `python` on PATH. Install Python 3 (python3 may be a broken Windows Store alias; Chemical scripts use `python`).'
    }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = & $cmd.Source --version 2>&1
        $rc = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
    if ($rc -ne 0) {
        throw "`python --version` failed (exit $rc). Point PATH at a working Python 3 installation."
    }
    return $cmd.Source
}

function Invoke-ProcessWithTimeout {
    # Runs a process with redirected stdout/stderr and a wall-clock timeout.
    # Returns a hashtable: ExitCode, TimedOut, Output, Error.
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @(),
        [Parameter(Mandatory = $true)][string]$StdOutLog,
        [Parameter(Mandatory = $true)][string]$StdErrLog,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds,
        [string]$WorkingDirectory = (Get-Location).Path
    )

    foreach ($log in @($StdOutLog, $StdErrLog)) {
        $parent = Split-Path -Parent $log
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
    }

    # .NET Framework (Windows PowerShell 5.1) has no ArgumentList, so quote
    # arguments that contain whitespace for the command line.
    $quoted = @()
    foreach ($arg in $Arguments) {
        $text = [string]$arg
        if ($text.Length -eq 0) {
            $quoted += '""'
        } elseif ($text -match '[\s"]') {
            $quoted += ('"' + ($text -replace '"', '\"') + '"')
        } else {
            $quoted += $text
        }
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = ($quoted -join ' ')
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    [void]$process.Start()
    $outTask = $process.StandardOutput.ReadToEndAsync()
    $errTask = $process.StandardError.ReadToEndAsync()
    $timeoutMs = [Math]::Max(1, $TimeoutSeconds) * 1000
    $exited = $process.WaitForExit($timeoutMs)

    $stdout = ''
    $stderr = ''
    if ($exited) {
        $stdout = $outTask.Result
        $stderr = $errTask.Result
        $code = $process.ExitCode
        $process.Dispose()
        [IO.File]::WriteAllText($StdOutLog, $stdout, (New-Object Text.UTF8Encoding($false)))
        [IO.File]::WriteAllText($StdErrLog, $stderr, (New-Object Text.UTF8Encoding($false)))
        return @{ ExitCode = $code; TimedOut = $false; Output = $stdout; Error = $stderr }
    }

    try { $process.Kill() } catch { }
    try { [void]$process.WaitForExit(5000) } catch { }
    try { if ($outTask.Wait(2000)) { $stdout = $outTask.Result } } catch { }
    try { if ($errTask.Wait(2000)) { $stderr = $errTask.Result } } catch { }
    $process.Dispose()
    [IO.File]::WriteAllText($StdOutLog, $stdout, (New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText($StdErrLog, $stderr, (New-Object Text.UTF8Encoding($false)))
    return @{ ExitCode = -1; TimedOut = $true; Output = $stdout; Error = $stderr }
}

function Write-ProcessOutput {
    param([hashtable]$Result)
    if ($Result.Output) {
        Write-Host -NoNewline $Result.Output
    }
    if ($Result.Error) {
        Write-Host -NoNewline $Result.Error
    }
}
