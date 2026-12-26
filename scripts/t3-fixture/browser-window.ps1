# Read only our new process's own window. Retain its handle after docking.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$child = [Diagnostics.Process]::GetProcessById([int]$env:NOOKEN_QA_T3_PID)
$null = $child.Handle
if ($child.HasExited -or $child.MainModule.FileName -ne $env:NOOKEN_QA_T3_EXE) { throw 'Unexpected fixture PID' }
if ($env:NOOKEN_QA_T3_TOKEN -notmatch '^[0-9a-f-]{36}$') { throw 'Missing fixture token' }
$prefix = 'Nooken QA ' + $env:NOOKEN_QA_T3_TOKEN
Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;

public static class FixtureWindow {
  [StructLayout(LayoutKind.Sequential)] public struct Rect { public int Left, Top, Right, Bottom; }
  private delegate bool Visit(IntPtr w, IntPtr arg);
  [DllImport("user32.dll")] static extern bool EnumThreadWindows(uint id, Visit fn, IntPtr arg);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w, out uint process);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassNameW(IntPtr w, StringBuilder name, int length);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowTextW(IntPtr w, StringBuilder name, int length);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr w, uint direction);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr w, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] static extern int GetSystemMetrics(int index);
  [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr w, out Rect r);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr w);
  [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr w);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr w);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr w);
  [StructLayout(LayoutKind.Sequential)] struct WindowInfo {
    public uint size; public Rect window,client; public uint style,extended,status,x,y;
    public ushort atom,version;
  }
  [DllImport("user32.dll")] static extern bool GetWindowInfo(IntPtr w, ref WindowInfo details);
  public static bool Active(IntPtr w) {
    WindowInfo info=new WindowInfo();
    info.size=(uint)Marshal.SizeOf(typeof(WindowInfo));
    return GetWindowInfo(w, ref info) && (info.status&1)!=0;
  }
  public static string Title(IntPtr w) {
    var s = new StringBuilder(260);
    GetWindowTextW(w,s,s.Capacity);
    return s.ToString();
  }
  public static bool Owned(Process child, IntPtr w) {
    uint pid;
    return !child.HasExited && w!=IntPtr.Zero && GetWindowThreadProcessId(w,out pid)!=0 && pid==child.Id;
  }
  public static IntPtr Find(Process child,string prefix) {
    child.Refresh();
    IntPtr match=IntPtr.Zero;
    foreach (ProcessThread thread in child.Threads) {
      EnumThreadWindows((uint)thread.Id,delegate(IntPtr w,IntPtr arg) {
        if (!Owned(child,w) || !IsWindowVisible(w) || GetWindow(w,4)!=IntPtr.Zero) return true;
        var cls=new StringBuilder(128);
        GetClassNameW(w,cls,cls.Capacity);
        if (!cls.ToString().StartsWith("Chrome_WidgetWin_") || !Title(w).Contains(prefix)) return true;
        match=w;
        return false;
      },IntPtr.Zero);
      if (match!=IntPtr.Zero) break;
    }
    return match;
  }
  public static void Place(Process child, IntPtr w, string prefix) {
    // Chromium can clamp --window-position. Place only this fixture once
    // without activation, resizing, or any change to the Z order.
    int x=Math.Max(10800,GetSystemMetrics(76)+GetSystemMetrics(78)+768);
    if (!Owned(child,w) || !Title(w).Contains(prefix) ||
        !SetWindowPos(w,IntPtr.Zero,x,224,0,0,0x0215)) throw new Exception("Fixture placement failed.");
  }
}
"@
$null = [FixtureWindow]::SetThreadDpiAwarenessContext([IntPtr]::new(-4))
$wnd = [IntPtr]::Zero
[Console]::WriteLine('ready')
while ($null -ne ($cmd = [Console]::ReadLine())) {
    if ($cmd -ne 'ping' -or $child.HasExited) { break }
    if ($wnd -eq [IntPtr]::Zero) {
        $wnd = [FixtureWindow]::Find($child,$prefix)
        if ($wnd -eq [IntPtr]::Zero) {
            [Console]::WriteLine('{}')
            continue
        }
        [FixtureWindow]::Place($child,$wnd,$prefix)
    }
    if (-not [FixtureWindow]::Owned($child,$wnd)) {
        [Console]::WriteLine('{"closed":true}')
        continue
    }
    $r = [FixtureWindow+Rect]::new()
    if (-not [FixtureWindow]::GetWindowRect($wnd,[ref]$r)) { throw 'Could not read the fixture bounds.' }
    $result = @{
        hwnd = $wnd.ToInt64()
        title = [FixtureWindow]::Title($wnd)
        active = [FixtureWindow]::Active($wnd)
        bounds = @{x=$r.Left; y=$r.Top; width=$r.Right-$r.Left; height=$r.Bottom-$r.Top}
        visible = [FixtureWindow]::IsWindowVisible($wnd)
        enabled = [FixtureWindow]::IsWindowEnabled($wnd)
        minimized = [FixtureWindow]::IsIconic($wnd)
        maximized = [FixtureWindow]::IsZoomed($wnd)
        scale = 1
    }
    [Console]::WriteLine(($result | ConvertTo-Json -Compress))
}
