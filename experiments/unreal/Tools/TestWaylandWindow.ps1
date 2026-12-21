# End-to-end Windows pointer input through WSLg, SDL, Slate and the island.
# Only the foreground test window can receive input. Never activate or
# send events to a regular game or another application.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$Name = 'host-' + [Guid]::NewGuid().ToString('N').Substring(0,16)
Add-Type -AssemblyName System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class PuffinWindowTest {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left,Top,Right,Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X,Y; }
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string cls,string title);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT rect);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
    [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int mode);
    [DllImport("user32.dll")] public static extern void mouse_event(uint f,int x,int y,uint d,IntPtr e);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h,IntPtr dc,uint flags);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint msg,IntPtr w,IntPtr l);
    public static RECT Bounds(IntPtr h) {
        RECT r;
        if (!GetWindowRect(h,out r)) throw new Exception("Window unavailable");
        return r;
    }
    public static POINT Cursor() { POINT p; GetCursorPos(out p); return p; }
}
'@
[void][PuffinWindowTest]::SetThreadDpiAwarenessContext([IntPtr](-4))
function Find-BayTestWindow {
    [PuffinWindowTest]::FindWindow('RAIL_WINDOW',"Puffin Bay $Name  (PuffinBay)")
}
function Assert-BayFocus {
    if ((Find-BayTestWindow) -ne $handle -or [PuffinWindowTest]::GetForegroundWindow() -ne $handle) {
        throw 'Focus left the QA window. Stopping before further input.'
    }
}
function Invoke-BayPointer([int]$x,[int]$y,[int]$dx=0,[int]$dy=0) {
    Assert-BayFocus
    $r = [PuffinWindowTest]::Bounds($handle)
    $x += $r.Left
    $y += $r.Top
    [void][PuffinWindowTest]::SetCursorPos($x,$y)
    Start-Sleep -Milliseconds 130
    $p = [PuffinWindowTest]::Cursor()
    if ($p.X -ne $x -or $p.Y -ne $y -or [PuffinWindowTest]::WindowFromPoint($p) -ne $handle) {
        throw "The QA window is covered or the pointer moved from ($x, $y) to ($($p.X), $($p.Y))."
    }
    Assert-BayFocus
    try {
        [PuffinWindowTest]::mouse_event(2,0,0,0,[IntPtr]::Zero)
        Start-Sleep -Milliseconds 85
        if ($dx -or $dy) {
            foreach ($step in 1..12) {
                Assert-BayFocus
                [void][PuffinWindowTest]::SetCursorPos(($x+$dx*$step/12),($y+$dy*$step/12))
                Start-Sleep -Milliseconds 23
            }
        }
    } finally { [PuffinWindowTest]::mouse_event(4,0,0,0,[IntPtr]::Zero) }
    Start-Sleep -Milliseconds 450
}
function Test-BayLauncher {
    # The launcher has a paper backdrop extending across the center of the island.
    $r = [PuffinWindowTest]::Bounds($handle)
    $bitmap = [Drawing.Bitmap]::new(($r.Right-$r.Left),($r.Bottom-$r.Top))
    $graphics = [Drawing.Graphics]::FromImage($bitmap)
    try {
        $dc = $graphics.GetHdc()
        try {
            if (![PuffinWindowTest]::PrintWindow($handle,$dc,2)) { throw 'WSLg capture failed.' }
        } finally { $graphics.ReleaseHdc($dc) }
        $paper = 0
        foreach ($i in 0..7) {
            $color = $bitmap.GetPixel((445+100*$i),560)
            if ($color.R -ge 235 -and $color.G -ge 227 -and $color.B -ge 200) { ++$paper }
        }
        return $paper -ge 7
    } finally { $graphics.Dispose(); $bitmap.Dispose() }
}

$argsLinux = "--distribution PuffinBay --user puffin --cd ~ --exec /bin/bash .cache/puffin/unreal/source/experiments/unreal/RunLinux.sh --test-window $Name"
$game = Start-Process -FilePath wsl.exe -ArgumentList $argsLinux -WindowStyle Hidden -PassThru
$handle = [IntPtr]::Zero
$previous = [PuffinWindowTest]::Cursor()
try {
    $deadline = [DateTime]::UtcNow.AddSeconds(45)
    do {
        if ($game.HasExited) { throw "The WSL game exited before startup with code $($game.ExitCode)." }
        Start-Sleep -Milliseconds 150
        $handle = Find-BayTestWindow
    } while ($handle -eq [IntPtr]::Zero -and [DateTime]::UtcNow -lt $deadline)
    if ($handle -eq [IntPtr]::Zero) { throw 'Timed out waiting for the isolated WSLg game window.' }
    Start-Sleep -Milliseconds 1600
    Assert-BayFocus
    $start = [PuffinWindowTest]::Bounds($handle)
    $height = $start.Bottom-$start.Top
    if ($start.Right-$start.Left -ne 1600 -or $height -lt 960 -or $height -gt 1010) {
        throw 'Use the original 1600-wide QA window.'
    }
    if (Test-BayLauncher) { throw 'Expected the starting island.' }
    Invoke-BayPointer 1282 ($height-60)
    $opened = Test-BayLauncher
    $dx = if ($start.Left -gt 130) { -96 } else { 96 }
    Invoke-BayPointer 760 16 $dx 0
    $after = [PuffinWindowTest]::Bounds($handle)
    $moved = [Math]::Abs($after.Left-$start.Left) -gt 45
    Write-Output "Launcher opened = $opened, title drag moved window = $moved"
    if (!$opened -or !$moved) { throw "Launcher opened = $opened, title drag moved window = $moved" }

    Invoke-BayPointer 1531 16
    $large = [PuffinWindowTest]::Bounds($handle)
    $width = $large.Right-$large.Left
    if ($width -le 1600 -and $large.Bottom-$large.Top -le $height) { throw 'Maximize failed.' }
    Invoke-BayPointer ($width-69) 16
    $restored = [PuffinWindowTest]::Bounds($handle)
    if ($restored.Right-$restored.Left -ne 1600) { throw 'Restore failed.' }
    Invoke-BayPointer 1485 16
    if (![PuffinWindowTest]::IsIconic($handle)) { throw 'Minimize failed.' }
    [void][PuffinWindowTest]::ShowWindow($handle,9)
    Start-Sleep -Milliseconds 550
    $closing = [PuffinWindowTest]::Bounds($handle)
    Invoke-BayPointer 1577 16
    for ($i=0; $i -lt 40 -and (Find-BayTestWindow) -ne [IntPtr]::Zero; ++$i) { Start-Sleep -Milliseconds 120 }
    if ((Find-BayTestWindow) -ne [IntPtr]::Zero) { throw 'Close failed.' }
    if (!$game.WaitForExit(10000) -or $game.ExitCode -ne 0) { throw 'Game did not exit cleanly.' }
    $cursor = [PuffinWindowTest]::Cursor()
    if ($cursor.X -eq ($closing.Left+1577) -and $cursor.Y -eq ($closing.Top+16)) {
        [void][PuffinWindowTest]::SetCursorPos($previous.X,$previous.Y)
    }
    'WSLg window passed mouse, launcher, drag, maximize, restore, minimize and close.'
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} finally {
    if ($handle -ne [IntPtr]::Zero -and (Find-BayTestWindow) -eq $handle) {
        [void][PuffinWindowTest]::PostMessage($handle,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
    }
}
