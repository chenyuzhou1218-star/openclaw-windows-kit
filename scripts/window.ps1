# Windows UI automation, like peekaboo on a Mac: see windows, switch to one, capture one, read its controls, click, type.
#   window.ps1 -List                                   open windows (z-order, the front one first)
#   window.ps1 -Focus "<title, app or handle>"         bring a window to the front (restores it if minimized)
#   window.ps1 -Shot "<window>" [-Out <png>]           capture one window, even if others cover it
#   window.ps1 -Controls "<window>" [-Depth 6] [-Max 150]   the controls inside (UI Automation): type, name, id, actions
#   window.ps1 -Read "<window>"                        the text a person would see in it
#   window.ps1 -Click "<button name>" -Window "<window>" [-Index 2]   press a button / menu item / link / tab by name
#   window.ps1 -ClickAt "x,y" -Window "<window>"       click a point, in pixels from the window's top-left corner
#   window.ps1 -Type -TextFile <file> -Window "<window>" [-Field "<box name>" | -Field 2] [-Replace]   type into a box (by name, or the 2nd box)
#   window.ps1 -Keys "ctrl+s" -Window "<window>"       press keys (enter, tab, esc, ctrl+a, alt+tab, f5 ...)
#   window.ps1 -Move "<window>" -Rect "x,y,w,h"        move and resize;  -State max|min|restore
#   window.ps1 -Close "<window>"                       shows which window; add -Yes to close just that window, like its X button (ask first)
#   window.ps1 -Page [-NoOpen]                          a page with a live picture of every window
param(
    [switch] $List, [string] $Focus, [string] $Shot, [string] $Out, [string] $Controls, [int] $Depth = 6, [int] $Max = 150,
    [string] $Read, [string] $Click, [int] $Index = 1, [string] $ClickAt, [string] $Window,
    [switch] $Type, [string] $Text, [string] $TextFile, [string] $Field, [switch] $Replace, [string] $Keys,
    [string] $Move, [string] $Rect, [string] $State, [string] $Close, [switch] $Yes, [switch] $Page, [switch] $NoOpen
)
. (Join-Path $PSScriptRoot 'lib.ps1')

Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing, Accessibility -TypeDefinition @'
using System;
using Accessibility;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Drawing;
using System.Drawing.Imaging;

namespace KitWin {
public struct RECT { public int Left, Top, Right, Bottom; }
[StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
[StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
[StructLayout(LayoutKind.Explicit)] public struct InputUnion { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
[StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public InputUnion u; }

public class Win {
    public IntPtr Handle; public string Title; public string Class; public int Pid;
    public int X, Y, W, H; public bool Minimized, Maximized;
}

public static class U {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out int v, int size);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int a, out RECT v, int size);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr h, int x, int y, int w, int hh, bool repaint);
    [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern ushort VkKeyScan(char c);

    static RECT Frame(IntPtr h) {
        RECT r;
        if (DwmGetWindowAttribute(h, 9, out r, Marshal.SizeOf(typeof(RECT))) != 0) GetWindowRect(h, out r);
        return r;
    }

    public static Win Describe(IntPtr h) {
        var t = new StringBuilder(512); GetWindowText(h, t, 512);
        var c = new StringBuilder(256); GetClassName(h, c, 256);
        uint pid; GetWindowThreadProcessId(h, out pid);
        RECT r = Frame(h);
        return new Win { Handle = h, Title = t.ToString(), Class = c.ToString(), Pid = (int)pid,
            X = r.Left, Y = r.Top, W = r.Right - r.Left, H = r.Bottom - r.Top, Minimized = IsIconic(h), Maximized = IsZoomed(h) };
    }

    // the windows Alt+Tab would show, front to back
    public static List<Win> List() {
        var list = new List<Win>();
        EnumWindows(delegate (IntPtr h, IntPtr l) {
            if (!IsWindowVisible(h)) return true;
            if (GetWindow(h, 4) != IntPtr.Zero) return true;                 // owned (dialog parts, tool palettes)
            int ex = GetWindowLong(h, -20);
            if ((ex & 0x80) != 0 && (ex & 0x40000) == 0) return true;       // tool window
            int cloaked; DwmGetWindowAttribute(h, 14, out cloaked, 4);
            if (cloaked != 0) return true;                                  // on another desktop, or a hidden UWP shell
            var w = Describe(h);
            if (w.Title.Length == 0) return true;
            if (w.Class == "Progman" || w.Class == "Shell_TrayWnd") return true;
            list.Add(w);
            return true;
        }, IntPtr.Zero);
        return list;
    }

    public static bool Focus(IntPtr h) {
        if (IsIconic(h)) ShowWindow(h, 9);
        keybd_event(0x12, 0, 0, UIntPtr.Zero); keybd_event(0x12, 0, 2, UIntPtr.Zero);   // a tap of Alt lets a background process take the focus
        BringWindowToTop(h);
        SetForegroundWindow(h);
        System.Threading.Thread.Sleep(150);
        return GetForegroundWindow() == h;
    }

    public static Bitmap Capture(IntPtr h) {
        RECT full; GetWindowRect(h, out full);
        RECT vis = Frame(h);
        int w = full.Right - full.Left, hh = full.Bottom - full.Top;
        if (w <= 0 || hh <= 0) return null;
        var bmp = new Bitmap(w, hh, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp)) {
            IntPtr dc = g.GetHdc();
            bool ok = PrintWindow(h, dc, 2);                                // 2 = render full content (Chromium, WinUI)
            g.ReleaseHdc(dc);
            if (!ok) { bmp.Dispose(); return null; }
        }
        // drop the invisible resize border around Windows 10/11 frames
        var crop = new Rectangle(vis.Left - full.Left, vis.Top - full.Top, vis.Right - vis.Left, vis.Bottom - vis.Top);
        crop.Intersect(new Rectangle(0, 0, w, hh));
        if (crop.Width <= 0 || crop.Height <= 0 || crop.Width == w && crop.Height == hh) return bmp;
        var outBmp = bmp.Clone(crop, bmp.PixelFormat);
        bmp.Dispose();
        return outBmp;
    }

    static INPUT Key(ushort vk, ushort scan, uint flags) {
        var i = new INPUT(); i.type = 1; i.u.ki.wVk = vk; i.u.ki.wScan = scan; i.u.ki.dwFlags = flags; return i;
    }
    static void Send(List<INPUT> l) { if (l.Count > 0) SendInput((uint)l.Count, l.ToArray(), Marshal.SizeOf(typeof(INPUT))); }

    // types any text, Chinese and emoji included, as Unicode key events into the focused control
    public static void TypeText(string s) {
        var l = new List<INPUT>();
        foreach (char ch in s) {
            if (ch == '\r') continue;
            if (ch == '\n') { l.Add(Key(0x0D, 0, 0)); l.Add(Key(0x0D, 0, 2)); continue; }
            l.Add(Key(0, ch, 4)); l.Add(Key(0, ch, 4 | 2));
            if (l.Count >= 200) { Send(l); l.Clear(); System.Threading.Thread.Sleep(10); }
        }
        Send(l);
    }

    public static void Chord(ushort[] vks) {
        var l = new List<INPUT>();
        foreach (var v in vks) l.Add(Key(v, 0, Ext(v)));
        for (int k = vks.Length - 1; k >= 0; k--) l.Add(Key(vks[k], 0, Ext(vks[k]) | 2));
        Send(l);
    }
    static uint Ext(ushort v) { return (v >= 0x21 && v <= 0x2E) || v == 0x5B ? 1u : 0u; }   // arrows, home/end, ins/del, win: extended keys
    public static ushort CharKey(char c) { return (ushort)(VkKeyScan(c) & 0xFF); }

    public static void ClickAt(int x, int y) {
        SetCursorPos(x, y);
        var l = new List<INPUT>();
        var down = new INPUT(); down.type = 0; down.u.mi.dwFlags = 2;
        var up = new INPUT(); up.type = 0; up.u.mi.dwFlags = 4;
        l.Add(down); l.Add(up); Send(l);
    }
}

// Older Win32 and WinForms programs that UI Automation sees only as blank panes still answer MSAA (IAccessible).
public class AccNode {
    public int Level; public string Type, Name, Value, Action; public bool Enabled, Editable; public int X, Y, W, H;
    internal IAccessible Acc; internal int Child;
    public bool DoDefault() { try { Acc.accDoDefaultAction(Child); return true; } catch { return false; } }
    public bool Focus() { try { Acc.accSelect(1, Child); return true; } catch { return false; } }
}

public static class Msaa {
    [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out object o);
    [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible acc, int start, int count, [Out] object[] kids, out int got);
    static readonly Dictionary<int, string> Roles = new Dictionary<int, string> {
        {43, "Button"}, {42, "Edit"}, {41, "Text"}, {44, "CheckBox"}, {45, "RadioButton"}, {46, "ComboBox"}, {33, "List"}, {34, "ListItem"},
        {12, "MenuItem"}, {11, "Menu"}, {2, "MenuBar"}, {30, "Hyperlink"}, {37, "TabItem"}, {60, "Tab"}, {35, "Tree"}, {36, "TreeItem"}, {15, "Document"},
        {22, "ToolBar"}, {20, "Group"}, {18, "Dialog"}, {10, "Pane"}, {9, "Window"}, {24, "Table"}, {28, "DataItem"}, {48, "Slider"}, {57, "SplitButton"},
        {56, "ButtonDropDown"}, {25, "ColumnHeader"}, {26, "RowHeader"}, {40, "Graphic"}, {23, "StatusBar"}, {47, "ProgressBar"}, {52, "SpinButton"} };

    public static List<AccNode> Tree(IntPtr h, int maxDepth, int max) {
        var list = new List<AccNode>();
        object o; Guid iid = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
        if (AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref iid, out o) != 0 || o == null) return list;   // the client area
        Walk((IAccessible)o, 1, maxDepth, max, list, 0);
        return list;
    }

    static void Walk(IAccessible acc, int level, int maxDepth, int max, List<AccNode> list, int guard) {
        if (level > maxDepth || list.Count >= max || guard > 4000) return;
        int n = 0; try { n = acc.accChildCount; } catch { return; }
        if (n <= 0 || n > 2000) return;
        var kids = new object[n]; int got;
        try { if (AccessibleChildren(acc, 0, n, kids, out got) != 0) return; } catch { return; }
        for (int i = 0; i < got && list.Count < max; i++) {
            var ka = kids[i] as IAccessible;
            if (ka != null) {
                var node = Make(ka, 0, level);
                if (node == null) continue;                                    // hidden
                bool noise = node.Type == "Window" || node.Type == "Pane" && string.IsNullOrEmpty(node.Name) || node.Type == "ScrollBar" || node.Type == "TitleBar";
                if (!noise) list.Add(node);
                Walk(ka, noise ? level : level + 1, maxDepth, max, list, guard + 1);
            } else if (kids[i] is int) {
                var node = Make(acc, (int)kids[i], level);
                if (node != null) list.Add(node);
            }
        }
    }

    static AccNode Make(IAccessible acc, int child, int level) {
        try {
            int state = 0; try { state = Convert.ToInt32(acc.get_accState(child)); } catch {}
            if ((state & 0x8000) != 0) return null;                           // invisible
            int role = 0; try { role = Convert.ToInt32(acc.get_accRole(child)); } catch {}
            string type; if (!Roles.TryGetValue(role, out type)) type = role == 3 ? "ScrollBar" : role == 1 ? "TitleBar" : "Role" + role;
            var nd = new AccNode { Level = level, Type = type, Acc = acc, Child = child, Enabled = (state & 1) == 0, Editable = role == 42 && (state & 0x40) == 0 };
            try { nd.Name = acc.get_accName(child); } catch {}
            try { nd.Value = acc.get_accValue(child); } catch {}
            try { nd.Action = acc.get_accDefaultAction(child); } catch {}
            if ((state & 0x20000000) != 0) nd.Value = null;                   // protected (password)
            try { int x, y, w, hh; acc.accLocation(out x, out y, out w, out hh, child); nd.X = x; nd.Y = y; nd.W = w; nd.H = hh; } catch {}
            return nd;
        } catch { return null; }
    }
}
}
'@
[void][KitWin.U]::SetProcessDPIAware()

function ConvertTo-WinRow {
    param($w, [IntPtr] $Front)
    $name = ''
    try { $name = (Get-Process -Id $w.Pid -ErrorAction Stop).ProcessName } catch {}
    [ordered]@{
        handle = [int64]$w.Handle; title = $w.Title; app = $name; pid = $w.Pid
        x = $w.X; y = $w.Y; width = $w.W; height = $w.H
        minimized = $w.Minimized; maximized = $w.Maximized; focused = ($w.Handle -eq $Front)
    }
}

# A window by handle, exact title, app name, or part of the title. The front-most match wins.
function Find-Win {
    param([string] $Spec)
    if (-not $Spec) { Stop-WithError 'Say which window: its title, app name or handle (window.ps1 -List shows them).' }
    $all = [KitWin.U]::List()
    if ($Spec -match '^\d+$') {
        $h = [IntPtr][int64]$Spec
        if ([KitWin.U]::IsWindow($h)) { return [KitWin.U]::Describe($h) }
    }
    $hit = @($all | Where-Object { $_.Title -eq $Spec })
    if (-not $hit) {
        $procs = @{}
        foreach ($w in $all) { try { $procs[$w.Pid] = (Get-Process -Id $w.Pid -ErrorAction Stop).ProcessName } catch {} }
        $hit = @($all | Where-Object { $procs[$_.Pid] -eq $Spec -or $procs[$_.Pid] -eq ($Spec -replace '\.exe$', '') })
        if (-not $hit) { $hit = @($all | Where-Object { $_.Title -like "*$Spec*" }) }
        if (-not $hit) { $hit = @($all | Where-Object { $procs[$_.Pid] -like "*$Spec*" }) }
    }
    if (-not $hit) { Stop-WithError "No open window matches '$Spec'. Run window.ps1 -List to see them." }
    return $hit[0]
}

function Use-Uia {
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
}

function Get-ElementRow {
    param($e, [int] $Level)
    $c = $e.Current
    $acts = @()
    foreach ($p in $e.GetSupportedPatterns()) {
        switch ($p.ProgrammaticName) {
            'InvokePatternIdentifiers.Pattern' { $acts += 'click' }
            'ValuePatternIdentifiers.Pattern' { $acts += 'type' }
            'TogglePatternIdentifiers.Pattern' { $acts += 'toggle' }
            'SelectionItemPatternIdentifiers.Pattern' { $acts += 'select' }
            'ExpandCollapsePatternIdentifiers.Pattern' { $acts += 'expand' }
            'ScrollPatternIdentifiers.Pattern' { $acts += 'scroll' }
            'TextPatternIdentifiers.Pattern' { $acts += 'text' }
        }
    }
    $row = [ordered]@{
        level = $Level; type = ($c.ControlType.ProgrammaticName -replace '^ControlType\.', ''); name = $c.Name
        id = $c.AutomationId; enabled = $c.IsEnabled; actions = $acts
    }
    $r = $c.BoundingRectangle
    if (-not $r.IsEmpty -and -not [double]::IsInfinity($r.X)) { $row.rect = @([int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height) }
    if ($acts -contains 'type' -and -not $c.IsPassword) {
        try { $v = $e.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value; if ($v) { $row.value = $(if ($v.Length -gt 200) { $v.Substring(0, 200) + '...' } else { $v }) } } catch {}
    }
    return $row
}

function Get-Tree {
    param($Root, [int] $MaxDepth, [int] $MaxCount)
    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $rows = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push(@($Root, 0))
    while ($stack.Count -gt 0 -and $rows.Count -lt $MaxCount) {
        $pair = $stack.Pop(); $e = $pair[0]; $lv = $pair[1]
        if ($lv -gt 0) { try { [void]$rows.Add((Get-ElementRow $e $lv)) } catch { continue } }
        if ($lv -ge $MaxDepth) { continue }
        $kids = New-Object System.Collections.ArrayList
        try { $k = $walker.GetFirstChild($e); while ($k) { [void]$kids.Add($k); $k = $walker.GetNextSibling($k) } } catch {}
        for ($i = $kids.Count - 1; $i -ge 0; $i--) { $stack.Push(@($kids[$i], ($lv + 1))) }
    }
    return $rows
}

# Elements whose name (or automation id) matches, the clickable kinds first
function Find-Elements {
    param($Root, [string] $Name)
    $all = $Root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    $exact = @(); $part = @()
    foreach ($e in $all) {
        try { $n = $e.Current.Name; $id = $e.Current.AutomationId } catch { continue }
        if ($n -eq $Name -or $id -eq $Name) { $exact += $e }
        elseif ($n -and $n.IndexOf($Name, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $part += $e }
    }
    $rank = { param($e) $t = $e.Current.ControlType.ProgrammaticName; if ($t -match 'Button|MenuItem|Hyperlink|TabItem|ListItem|CheckBox|RadioButton|TreeItem|SplitButton') { 0 } elseif ($t -match 'Edit|Document|ComboBox') { 1 } else { 2 } }
    return @(@($exact | Sort-Object { & $rank $_ }) + @($part | Sort-Object { & $rank $_ }))
}

function Get-Center {
    param($e)
    $r = $e.Current.BoundingRectangle
    if ($r.IsEmpty -or [double]::IsInfinity($r.X)) { return $null }
    return @([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2))
}

function ConvertTo-AccRow { param($n)
    $r = [ordered]@{ level = $n.Level; type = $n.Type; name = $n.Name; id = ''; enabled = $n.Enabled; actions = @() }
    if ($n.Action) { $r.actions += 'click' }; if ($n.Editable) { $r.actions += 'type' }
    if ($n.W -gt 0) { $r.rect = @($n.X, $n.Y, $n.W, $n.H) }
    if ($n.Value) { $r.value = $(if ($n.Value.Length -gt 200) { $n.Value.Substring(0, 200) + '...' } else { $n.Value }) }
    return $r
}

# MSAA matches by name, the clickable (or, for typing, editable) ones first
function Find-AccNodes { param([IntPtr] $Handle, [string] $Name, [switch] $Editable)
    $all = @([KitWin.Msaa]::Tree($Handle, 12, 1500))
    if ($Editable -and $Name -match '^#?(\d+)$') {   # the n-th text box, for boxes with no name
        $boxes = @($all | Where-Object { $_.Editable -or $_.Type -in 'Edit', 'Document' }); $i = [int]$Matches[1]
        return @($(if ($i -ge 1 -and $i -le $boxes.Count) { $boxes[$i - 1] }))
    }
    $exact = @($all | Where-Object { $_.Name -eq $Name }); $part = @($all | Where-Object { $_.Name -and $_.Name -ne $Name -and $_.Name.IndexOf($Name, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    $hits = @($exact) + @($part)
    if ($Editable) { return @($hits | Where-Object { $_.Editable -or $_.Type -in 'Edit', 'ComboBox', 'Document' }) }
    return @(@($hits | Where-Object { $_.Action }) + @($hits | Where-Object { -not $_.Action }))
}

$VK = @{ ctrl = 0x11; control = 0x11; alt = 0x12; shift = 0x10; win = 0x5B; enter = 0x0D; return = 0x0D; tab = 0x09; esc = 0x1B; escape = 0x1B
    backspace = 0x08; delete = 0x2E; del = 0x2E; insert = 0x2D; space = 0x20; up = 0x26; down = 0x28; left = 0x25; right = 0x27
    home = 0x24; end = 0x23; pageup = 0x21; pagedown = 0x22; printscreen = 0x2C; menu = 0x5D }
1..12 | ForEach-Object { $VK["f$_"] = 0x6F + $_ }

function ConvertTo-Chord {
    param([string] $Combo)
    $codes = @()
    foreach ($part in ($Combo.ToLower() -split '\+')) {
        $p = $part.Trim()
        if ($VK.ContainsKey($p)) { $codes += [uint16]$VK[$p] }
        elseif ($p.Length -eq 1) { $codes += [KitWin.U]::CharKey([char]$p) }
        else { Stop-WithError "Unknown key '$p' in '$Combo'." }
    }
    return [uint16[]]$codes
}

try {
    $front = [KitWin.U]::GetForegroundWindow()

    if ($Focus) {
        $w = Find-Win $Focus
        $ok = [KitWin.U]::Focus($w.Handle)
        Out-Result ([ordered]@{ ok = $true; focused = $ok; window = (ConvertTo-WinRow ([KitWin.U]::Describe($w.Handle)) ([KitWin.U]::GetForegroundWindow()))
            note = $(if ($ok) { '' } else { 'Windows kept another window in front; it may be flashing on the taskbar instead.' }) }); return
    }

    if ($Shot) {
        $w = Find-Win $Shot
        if ($w.Minimized) { Stop-WithError "'$($w.Title)' is minimized. Run -Focus on it first, then -Shot." }
        $bmp = [KitWin.U]::Capture($w.Handle)
        if (-not $bmp) { Stop-WithError 'Windows could not draw that window.' }
        if (-not $Out) {
            $dir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Screenshots'
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
            $Out = Join-Path $dir ('openclaw-window-' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.png')
        }
        $bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
        $size = @($bmp.Width, $bmp.Height); $bmp.Dispose()
        Out-Result ([ordered]@{ ok = $true; path = $Out; window = $w.Title; width = $size[0]; height = $size[1] }); return
    }

    if ($Controls) {
        Use-Uia
        $w = Find-Win $Controls
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($w.Handle)
        $rows = @(Get-Tree $root $Depth $Max); $via = 'uia'
        if (-not @($rows | Where-Object { $_.type -ne 'Pane' -or $_.name }).Count -or -not @($rows | Where-Object { $_.type -notin 'Pane', 'Window', 'TitleBar', 'MenuBar', 'Button' }).Count) {
            $acc = @([KitWin.Msaa]::Tree($w.Handle, $Depth + 4, $Max) | ForEach-Object { ConvertTo-AccRow $_ })
            if ($acc.Count -gt @($rows | Where-Object { $_.name }).Count) { $rows = $acc; $via = 'msaa' }
        }
        Out-Result ([ordered]@{ ok = $true; window = $w.Title; via = $via; count = $rows.Count; truncated = ($rows.Count -ge $Max); controls = $rows
            hint = 'Click by name with -Click "<name>" -Window ...; type into a box with -Type -Field "<name or id>".' }); return
    }

    if ($Read) {
        Use-Uia
        $w = Find-Win $Read
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($w.Handle)
        $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
        $lines = New-Object System.Collections.ArrayList; $seen = @{}
        foreach ($e in $all) {
            if ($lines.Count -ge 400) { break }
            try {
                $c = $e.Current
                if ($c.IsOffscreen -or $c.IsPassword) { continue }
                $t = $null
                $tp = $null
                if ($e.TryGetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern, [ref]$tp)) { $t = $tp.DocumentRange.GetText(20000) }
                if (-not $t) {
                    $vp = $null
                    if ($e.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vp)) { $t = $vp.Current.Value }
                }
                if (-not $t -and $c.ControlType.ProgrammaticName -match 'Text|Button|Hyperlink|ListItem|TabItem|MenuItem|Header|DataItem|TreeItem') { $t = $c.Name }
                if ($t -and $t.Trim() -and -not $seen.ContainsKey($t)) { $seen[$t] = 1; [void]$lines.Add($t.Trim()) }
            } catch {}
        }
        if (-not $lines.Count -or -not @($all | Where-Object { $_.Current.ControlType.ProgrammaticName -ne 'ControlType.Pane' }).Count) {
            foreach ($n in [KitWin.Msaa]::Tree($w.Handle, 14, 1500)) {
                foreach ($t in @($n.Name, $n.Value)) { if ($t -and $t.Trim() -and -not $seen.ContainsKey($t)) { $seen[$t] = 1; [void]$lines.Add($t.Trim()) } }
            }
        }
        $joined = ($lines -join "`n")
        if ($joined.Length -gt 30000) { $joined = $joined.Substring(0, 30000) + "`n..." }
        Out-Result ([ordered]@{ ok = $true; window = $w.Title; text = $joined }); return
    }

    if ($Click) {
        Use-Uia
        $w = Find-Win $Window
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($w.Handle)
        $hits = @(Find-Elements $root $Click)
        if ($hits.Count -lt $Index) {
            $acc = @(Find-AccNodes $w.Handle $Click)
            if ($acc.Count -lt $Index) { Stop-WithError "No control named '$Click' in '$($w.Title)'. Run -Controls to see the names." }
            $n = $acc[$Index - 1]
            if (-not $n.Enabled) { Stop-WithError "'$($n.Name)' is greyed out (disabled) right now." }
            $how = 'msaa-default-action'
            if (-not $n.Action -or -not $n.DoDefault()) {
                if ($n.W -le 0) { Stop-WithError "'$Click' has no place on screen to click." }
                [void][KitWin.U]::Focus($w.Handle); Start-Sleep -Milliseconds 150; [KitWin.U]::ClickAt($n.X + [int]($n.W / 2), $n.Y + [int]($n.H / 2)); $how = 'mouse'
            }
            Out-Result ([ordered]@{ ok = $true; clicked = $n.Name; type = $n.Type; how = $how; window = $w.Title; other_matches = ($acc.Count - 1) }); return
        }
        $e = $hits[$Index - 1]
        $how = $null; $p = $null
        if (-not $e.Current.IsEnabled) { Stop-WithError "'$($e.Current.Name)' is greyed out (disabled) right now." }
        if ($e.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { $p.Invoke(); $how = 'invoke' }
        elseif ($e.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) { $p.Toggle(); $how = 'toggle' }
        elseif ($e.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$p)) { $p.Select(); $how = 'select' }
        elseif ($e.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { $p.Expand(); $how = 'expand' }
        else {
            $pt = Get-Center $e
            if (-not $pt) { Stop-WithError "'$Click' has no place on screen to click." }
            [void][KitWin.U]::Focus($w.Handle); Start-Sleep -Milliseconds 150; [KitWin.U]::ClickAt($pt[0], $pt[1]); $how = 'mouse'
        }
        Out-Result ([ordered]@{ ok = $true; clicked = $e.Current.Name; type = ($e.Current.ControlType.ProgrammaticName -replace '^ControlType\.', ''); how = $how
            window = $w.Title; other_matches = ($hits.Count - 1) }); return
    }

    if ($ClickAt) {
        $w = Find-Win $Window
        $xy = $ClickAt -split '[,\s]+' | Where-Object { $_ } | ForEach-Object { [int]$_ }
        if ($xy.Count -ne 2) { Stop-WithError 'Give -ClickAt "x,y" (pixels from the window''s top-left corner).' }
        if ($xy[0] -lt 0 -or $xy[1] -lt 0 -or $xy[0] -ge $w.W -or $xy[1] -ge $w.H) { Stop-WithError "That point is outside the window ($($w.W) x $($w.H))." }
        [void][KitWin.U]::Focus($w.Handle)
        [KitWin.U]::ClickAt($w.X + $xy[0], $w.Y + $xy[1])
        Out-Result ([ordered]@{ ok = $true; clicked_at = @(($w.X + $xy[0]), ($w.Y + $xy[1])); window = $w.Title }); return
    }

    if ($Type) {
        $body = Read-KitText -Text $Text -TextFile $TextFile
        if (-not $body) { Stop-WithError 'Give -TextFile (or -Text) with what to type.' }
        $w = Find-Win $Window
        $how = 'keys'
        $target = $null
        if ($Field) {
            Use-Uia
            $root = [System.Windows.Automation.AutomationElement]::FromHandle($w.Handle)
            if ($Field -match '^#?(\d+)$') {
                $i = [int]$Matches[1]
                $boxes = @($root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition) |
                    Where-Object { $_.Current.ControlType.ProgrammaticName -match 'Edit|Document' })
                $target = $(if ($i -ge 1 -and $i -le $boxes.Count) { $boxes[$i - 1] })
            } else { $target = @(Find-Elements $root $Field | Where-Object { $_.Current.ControlType.ProgrammaticName -match 'Edit|Document|ComboBox' -or $_.Current.IsKeyboardFocusable }) | Select-Object -First 1 }
            $accTarget = $null
            if (-not $target) {
                $accTarget = @(Find-AccNodes $w.Handle $Field -Editable) | Select-Object -First 1
                if (-not $accTarget) { Stop-WithError "No text box named '$Field' in '$($w.Title)'. Run -Controls to see the names." }
            }
            $vp = $null
            if ($target -and $Replace -and $target.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vp) -and -not $vp.Current.IsReadOnly) {
                $vp.SetValue($body); $how = 'set-value'
            }
        }
        if ($how -ne 'set-value') {
            $focused = [KitWin.U]::Focus($w.Handle)
            if (-not $focused) { Stop-WithError "Could not bring '$($w.Title)' to the front, so nothing was typed." }
            if ($target) { try { $target.SetFocus() } catch {} ; Start-Sleep -Milliseconds 100 }
            if ($accTarget) {
                if (-not $accTarget.Focus() -and $accTarget.W -gt 0) { [KitWin.U]::ClickAt($accTarget.X + [int]($accTarget.W / 2), $accTarget.Y + [int]($accTarget.H / 2)) }
                Start-Sleep -Milliseconds 100; $how = 'keys-msaa'
            }
            if ($Replace) {   # select everything: Ctrl+End, then Ctrl+Shift+Home (works in old edit boxes that ignore Ctrl+A)
                [KitWin.U]::Chord([uint16[]]@(0x11, 0x23)); Start-Sleep -Milliseconds 40
                [KitWin.U]::Chord([uint16[]]@(0x11, 0x10, 0x24)); Start-Sleep -Milliseconds 60
            }
            [KitWin.U]::TypeText($body)
        }
        Out-Result ([ordered]@{ ok = $true; typed_chars = $body.Length; how = $how; window = $w.Title; field = $Field }); return
    }

    if ($Keys) {
        $w = Find-Win $Window
        if (-not [KitWin.U]::Focus($w.Handle)) { Stop-WithError "Could not bring '$($w.Title)' to the front, so no keys were pressed." }
        $done = @()
        foreach ($combo in ($Keys -split '\s+' | Where-Object { $_ })) {
            [KitWin.U]::Chord((ConvertTo-Chord $combo)); $done += $combo; Start-Sleep -Milliseconds 80
        }
        Out-Result ([ordered]@{ ok = $true; pressed = $done; window = $w.Title }); return
    }

    if ($Move) {
        $w = Find-Win $Move
        if ($State) {
            $code = switch ($State) { 'max' { 3 } 'min' { 6 } 'restore' { 9 } default { Stop-WithError 'Use -State max, min or restore.' } }
            [void][KitWin.U]::ShowWindow($w.Handle, $code)
        }
        if ($Rect) {
            $r = $Rect -split '[,\s]+' | Where-Object { $_ } | ForEach-Object { [int]$_ }
            if ($r.Count -ne 4) { Stop-WithError 'Give -Rect "x,y,width,height".' }
            if ([KitWin.U]::IsIconic($w.Handle) -or [KitWin.U]::IsZoomed($w.Handle)) { [void][KitWin.U]::ShowWindow($w.Handle, 9) }
            [void][KitWin.U]::MoveWindow($w.Handle, $r[0], $r[1], $r[2], $r[3], $true)
        }
        Start-Sleep -Milliseconds 150
        Out-Result ([ordered]@{ ok = $true; window = (ConvertTo-WinRow ([KitWin.U]::Describe($w.Handle)) $front) }); return
    }

    if ($Close) {
        $w = Find-Win $Close
        $row = ConvertTo-WinRow $w $front
        if (-not $Yes) { Out-Result ([ordered]@{ ok = $true; would_close = $row; note = 'Nothing closed. Ask the user, then run again with -Yes. Only this window closes, not the whole app.' }); return }
        [void][KitWin.U]::PostMessage($w.Handle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)   # WM_CLOSE, as the X button sends
        Start-Sleep -Milliseconds 800
        Out-Result ([ordered]@{ ok = $true; closed = $row; still_open = [KitWin.U]::IsWindow($w.Handle); note = 'Asked to close, as with the X button; a window with unsaved work may ask first.' }); return
    }

    $wins = @([KitWin.U]::List() | ForEach-Object { ConvertTo-WinRow $_ $front })

    if ($Page) {
        # a small live picture of each window, kept inside the page file only
        foreach ($row in $wins) {
            $row.thumb = $null
            if ($row.minimized) { continue }
            try {
                $bmp = [KitWin.U]::Capture([IntPtr][int64]$row.handle)
                if ($bmp) {
                    $scale = [math]::Min(1.0, 520.0 / $bmp.Width)
                    $tw = [int]($bmp.Width * $scale); $th = [int]($bmp.Height * $scale)
                    $small = New-Object System.Drawing.Bitmap $tw, $th
                    $g = [System.Drawing.Graphics]::FromImage($small)
                    $g.InterpolationMode = 'HighQualityBicubic'; $g.DrawImage($bmp, 0, 0, $tw, $th); $g.Dispose()
                    $ms = New-Object IO.MemoryStream
                    $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
                    $ep = New-Object System.Drawing.Imaging.EncoderParameters 1
                    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), 82L
                    $small.Save($ms, $codec, $ep)
                    $row.thumb = 'data:image/jpeg;base64,' + [Convert]::ToBase64String($ms.ToArray())
                    $small.Dispose(); $bmp.Dispose(); $ms.Dispose()
                }
            } catch {}
        }
        $pg = Write-KitPage -Template 'windows.html' -Data ([ordered]@{ generated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); windows = $wins }) -NoOpen:$NoOpen
        Out-Result ([ordered]@{ ok = $true; path = $pg.path; opened_with = $pg.opened_with; windows = $wins.Count }); return
    }

    Out-Result ([ordered]@{ ok = $true; count = $wins.Count; windows = $wins })
} catch { Stop-WithError $_.Exception.Message }
