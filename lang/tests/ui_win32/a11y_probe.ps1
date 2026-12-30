param(
    [Parameter(Mandatory = $true)][string]$Exe,
    [string]$LogPath = ""
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName Accessibility
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$csharp = @'
using System;
using System.Runtime.InteropServices;
using Accessibility;

public static class A11yNative {
    [DllImport("oleacc.dll")]
    public static extern int AccessibleObjectFromWindow(IntPtr hwnd, uint dwId, ref Guid riid,
        [MarshalAs(UnmanagedType.Interface)] out object ppvObject);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumProc p, IntPtr l);

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);

    [DllImport("user32.dll")]
    public static extern int GetClassName(IntPtr hWnd, System.Text.StringBuilder sb, int n);

    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);

    public delegate bool EnumProc(IntPtr h, IntPtr l);

    public static IntPtr FindAppWindow(uint pid, string className) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l) {
            uint p;
            GetWindowThreadProcessId(h, out p);
            if (p == pid && IsWindowVisible(h)) {
                var sb = new System.Text.StringBuilder(128);
                GetClassName(h, sb, 128);
                if (sb.ToString() == className) { found = h; return false; }
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    public static IAccessible GetAccessible(IntPtr hwnd) {
        Guid iid = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
        object o;
        int hr = AccessibleObjectFromWindow(hwnd, 0xFFFFFFFC, ref iid, out o);
        if (hr != 0 || o == null) throw new COMException("AccessibleObjectFromWindow failed hr=" + hr.ToString("X8"), hr);
        return (IAccessible)o;
    }

    public static string Name(object o, object child) { return ((IAccessible)o).get_accName(child); }
    public static string Value(object o, object child) { return ((IAccessible)o).get_accValue(child); }
    public static string Description(object o, object child) { return ((IAccessible)o).get_accDescription(child); }
    public static string DefaultAction(object o, object child) { return ((IAccessible)o).get_accDefaultAction(child); }
    public static int Role(object o, object child) { return Convert.ToInt32(((IAccessible)o).get_accRole(child)); }
    public static int State(object o, object child) { return Convert.ToInt32(((IAccessible)o).get_accState(child)); }
    public static int ChildCount(object o) { return ((IAccessible)o).accChildCount; }
    public static object Focus(object o) { return ((IAccessible)o).accFocus; }
    public static void DoDefaultAction(object o, object child) { ((IAccessible)o).accDoDefaultAction(child); }
    public static void Select(object o, int flags, object child) { ((IAccessible)o).accSelect(flags, child); }
    public static int[] Location(object o, object child) {
        int l, t, w, h;
        ((IAccessible)o).accLocation(out l, out t, out w, out h, child);
        return new int[] { l, t, w, h };
    }
    public static object HitTest(object o, int x, int y) { return ((IAccessible)o).accHitTest(x, y); }
    public static object Navigate(object o, int dir, object start) { return ((IAccessible)o).accNavigate(dir, start); }
    public static object Parent(object o) { return ((IAccessible)o).accParent; }
}
'@

Add-Type -TypeDefinition $csharp -ReferencedAssemblies ([Accessibility.IAccessible].Assembly.Location)

function Write-Log([string]$line) {
    Write-Output $line
    if ($LogPath -ne "") { Add-Content -Path $LogPath -Value $line -Encoding UTF8 }
}

function Fail([string]$msg) {
    Write-Log "A11Y PROBE FAIL: $msg"
    if ($script:proc -and -not $script:proc.HasExited) {
        try { $script:proc.Kill() } catch { }
    }
    exit 1
}

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Exe
$psi.Arguments = "--a11y-fixture"
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.CreateNoWindow = $false
$script:proc = [System.Diagnostics.Process]::Start($psi)

$hwnd = [IntPtr]::Zero
$deadline = (Get-Date).AddSeconds(8)
while ((Get-Date) -lt $deadline) {
    $script:proc.Refresh()
    if ($script:proc.HasExited) { Fail "fixture exited early with code $($script:proc.ExitCode)" }
    $cand = [A11yNative]::FindAppWindow([uint32]$script:proc.Id, "chem_window")
    if ($cand -ne [IntPtr]::Zero) { $hwnd = $cand; break }
    Start-Sleep -Milliseconds 100
}
if ($hwnd -eq [IntPtr]::Zero) { Fail "fixture window not found" }
Write-Log "A11Y PROBE window hwnd=0x$($hwnd.ToInt64().ToString('X')) class=chem_window pid=$($script:proc.Id)"

$acc = $null
try {
    $acc = [A11yNative]::GetAccessible($hwnd)
} catch {
    Fail ("AccessibleObjectFromWindow failed: " + $_.Exception.Message)
}
$count = [A11yNative]::ChildCount($acc)
$rootName = [A11yNative]::Name($acc, 0)
$rootRole = [A11yNative]::Role($acc, 0)
$rootRect = [A11yNative]::Location($acc, 0)
Write-Log ("A11Y PROBE root name='{0}' role={1} children={2} rect=({3},{4},{5}x{6})" -f $rootName, $rootRole, $count, $rootRect[0], $rootRect[1], $rootRect[2], $rootRect[3])
if ($rootName -ne "Chemical A11y Fixture") { Fail "root name mismatch: '$rootName'" }
if ($rootRole -ne 10) { Fail "root role expected ROLE_SYSTEM_CLIENT(10), got $rootRole" }
if ($count -lt 6) { Fail "expected semantic children, got $count" }

# accParent must expose a real parent chain (desktop/owner window accessible)
# instead of S_FALSE with a null parent.
try {
    $parent = [A11yNative]::Parent($acc)
} catch {
    Fail ("accParent failed: " + $_.Exception.Message)
}
if ($parent -eq $null) { Fail "accParent returned null" }
Write-Log "A11Y PROBE parent accessible=1"

$children = @()
for ($i = 1; $i -le $count; $i++) {
    $c = @{
        Id = $i
        Name = [A11yNative]::Name($acc, $i)
        Value = [A11yNative]::Value($acc, $i)
        Description = [A11yNative]::Description($acc, $i)
        Action = [A11yNative]::DefaultAction($acc, $i)
        Role = [A11yNative]::Role($acc, $i)
        State = [A11yNative]::State($acc, $i)
        Rect = [A11yNative]::Location($acc, $i)
    }
    $children += [pscustomobject]$c
    Write-Log ("A11Y PROBE child {0} name='{1}' role={2} state=0x{3:X8} value='{4}' desc='{5}' action='{6}' rect=({7},{8},{9}x{10})" -f $i, $c.Name, $c.Role, $c.State, $c.Value, $c.Description, $c.Action, $c.Rect[0], $c.Rect[1], $c.Rect[2], $c.Rect[3])
}

function Find-Child([string]$name) {
    $m = $children | Where-Object { $_.Name -eq $name }
    if (-not $m) { Fail "missing accessible child '$name'" }
    return $m[0]
}

$heading = Find-Child "Accessibility"
if ($heading.Role -ne 41) { Fail "heading role expected STATICTEXT(41), got $($heading.Role)" }

$button = Find-Child "Activate Save"
if ($button.Role -ne 43) { Fail "button role expected PUSHBUTTON(43), got $($button.Role)" }
if (($button.State -band 0x100000) -eq 0) { Fail "button missing STATE_SYSTEM_FOCUSABLE" }
if ($button.Description -ne "Primary action") { Fail "button description mismatch '$($button.Description)'" }
if ($button.Action -ne "Press") { Fail "button default action mismatch '$($button.Action)'" }
if ($button.Rect[2] -lt 200 -or $button.Rect[3] -lt 40) { Fail "button bounds too small: $($button.Rect -join ',')" }
if ($button.Rect[0] -lt $rootRect[0] -or $button.Rect[1] -lt $rootRect[1]) { Fail "button bounds outside window" }

$disabled = Find-Child "Disabled Action"
if ($disabled.Role -ne 43) { Fail "disabled role expected PUSHBUTTON(43), got $($disabled.Role)" }
if (($disabled.State -band 0x1) -eq 0) { Fail "disabled button missing STATE_SYSTEM_UNAVAILABLE" }
if ($disabled.State -band 0x100000) { Fail "disabled button must not be focusable" }
if ($disabled.Action) { Fail "disabled button must not expose a default action, got '$($disabled.Action)'" }

$check = Find-Child "Remember me"
if ($check.Role -ne 44) { Fail "checkbox role expected CHECKBUTTON(44), got $($check.Role)" }
if (($check.State -band 0x10) -eq 0) { Fail "checkbox missing STATE_SYSTEM_CHECKED" }

$entry = Find-Child "Name"
if ($entry.Role -ne 42) { Fail "entry role expected TEXT(42), got $($entry.Role)" }
if ($entry.Value -ne "Ada Lovelace") { Fail "entry value mismatch '$($entry.Value)'" }
if ($entry.Description -ne "Your name") { Fail "entry description mismatch '$($entry.Description)'" }
if ($entry.Action -ne "Focus") { Fail "entry default action expected 'Focus', got '$($entry.Action)'" }

# accSelect(TAKEFOCUS) must move real focus to the entry.
[A11yNative]::Select($acc, 1, $entry.Id)
$focus = [A11yNative]::Focus($acc)
if ($focus -isnot [int] -or $focus -ne $entry.Id) {
    Fail ("accFocus expected entry child {0}, got {1} ({2})" -f $entry.Id, $focus, $focus.GetType().Name)
}
$entryState = [A11yNative]::State($acc, $entry.Id)
if (($entryState -band 0x4) -eq 0) { Fail "entry missing STATE_SYSTEM_FOCUSED after accSelect" }

# accNavigate FIRSTCHILD/NEXT.
$navFirst = [A11yNative]::Navigate($acc, 7, 0)
if ($navFirst -ne 1) { Fail "accNavigate FIRSTCHILD expected 1, got $navFirst" }
$navNext = [A11yNative]::Navigate($acc, 5, 1)
if ($navNext -ne 2) { Fail "accNavigate NEXT expected 2, got $navNext" }

# accHitTest at the button center must resolve to an accessible child.
$cx = [int]($button.Rect[0] + $button.Rect[2] / 2)
$cy = [int]($button.Rect[1] + $button.Rect[3] / 2)
$hit = [A11yNative]::HitTest($acc, $cx, $cy)
if ($hit -isnot [int] -or $hit -le 0) { Fail "accHitTest center expected child id, got $hit" }
Write-Log "A11Y PROBE hittest center -> child $hit"

# Invoke the button's real default action; the app command must update the
# accessible name/status through the normal dispatch/repaint path.
[A11yNative]::DoDefaultAction($acc, $button.Id)
$changed = $false
$deadline = (Get-Date).AddSeconds(4)
while ((Get-Date) -lt $deadline) {
    $newBtnName = [A11yNative]::Name($acc, $button.Id)
    if ($newBtnName -eq "Activate Save (clicked 1)") { $changed = $true; break }
    Start-Sleep -Milliseconds 50
}
if (-not $changed) {
    Fail ("button name did not update after accDoDefaultAction (got '{0}')" -f [A11yNative]::Name($acc, $button.Id))
}
$status = $null
for ($i = 1; $i -le [A11yNative]::ChildCount($acc); $i++) {
    $nm = [A11yNative]::Name($acc, $i)
    if ($nm -eq "Clicked 1") { $status = $i }
}
if (-not $status) { Fail "status child 'Clicked 1' not exposed after action" }
Write-Log "A11Y PROBE msaa PASS root=10 children=$count focus=$($entry.Id) action=desc-changed status=$status"

# UIAutomation bridge probe (best effort real UIA client; report honestly).
$uiaStatus = "unavailable"
try {
    $rootEl = [System.Windows.Automation.AutomationElement]::FromHandle($hwnd)
    if ($rootEl -ne $null) {
        $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
        $names = @()
        $child = $walker.GetFirstChild($rootEl)
        $guard = 0
        while ($child -ne $null -and $guard -lt 32) {
            $names += ($child.Current.Name + ":" + $child.Current.ControlType.ProgrammaticName)
            $child = $walker.GetNextSibling($child)
            $guard++
        }
        $uiaStatus = "root='" + $rootEl.Current.Name + "' children=" + $names.Count + " [" + ($names -join "; ") + "]"
    }
} catch {
    $uiaStatus = "error: " + $_.Exception.Message
}
Write-Log "A11Y PROBE uia $uiaStatus"

# Close the real window and verify clean app shutdown + command stdout.
[void][A11yNative]::PostMessage($hwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
if (-not $script:proc.WaitForExit(5000)) {
    try { $script:proc.Kill() } catch { }
    Fail "fixture did not exit after WM_CLOSE"
}
$stdout = $script:proc.StandardOutput.ReadToEnd()
$stderr = $script:proc.StandardError.ReadToEnd()
if ($stdout -notmatch "A11Y_FIXTURE_CLICKED 1") { Fail "fixture did not log A11Y_FIXTURE_CLICKED 1: $stdout" }
if ($script:proc.ExitCode -ne 0) { Fail "fixture exit code $($script:proc.ExitCode) stderr=$stderr" }
if ($uiaStatus -match 'children=(\d+)') {
    $uiaChildren = [int]$Matches[1]
} else { $uiaChildren = 0 }
Write-Log "A11Y PROBE PASS msaa=1 msaa_children=$count focus=$($entry.Id) action=1 uia_client_children=$uiaChildren clicked=1 exit=0"
exit 0
