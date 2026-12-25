// Windows-only assertions on disposable application windows. Input is sent
// through Godot, never through this inspection tool. No global input APIs.
using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;
using System.Windows.Automation;

class WindowProbe {
    [StructLayout(LayoutKind.Sequential)] struct RECT { public int left,top,right,bottom; }
    [StructLayout(LayoutKind.Sequential)] struct POINT { public int x,y; }
    delegate bool Visit(IntPtr h,IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(Visit cb,IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr h,Visit cb,IntPtr l);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h,uint command);
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr dpi);
    [DllImport("user32.dll")] static extern int GetWindowThreadProcessId(IntPtr h,out int pid);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h,StringBuilder name,int len);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h,StringBuilder title,int len);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h,out RECT rect);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h,out RECT rect);
    [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h,ref POINT p);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,uint flags);
    [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h,int action);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h,uint msg,IntPtr w,IntPtr l);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW")] static extern IntPtr Scalar(IntPtr h,uint msg,IntPtr w,IntPtr l,uint flags,uint ms,out IntPtr value);
    [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW", CharSet=CharSet.Unicode)] static extern IntPtr Text(IntPtr h,uint msg,IntPtr w,StringBuilder l,uint flags,uint ms,out IntPtr value);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h,uint attr,out RECT val,uint size);
    static readonly IntPtr Nil=IntPtr.Zero;
    static string Class(IntPtr h) {var str=new StringBuilder(2048);GetClassName(h,str,str.Capacity);return str.ToString();}
    static string Caption(IntPtr h) {var str=new StringBuilder(2048);GetWindowText(h,str,str.Capacity);return str.ToString();}
    static int Pid(IntPtr h) {int pid;GetWindowThreadProcessId(h,out pid);return pid;}
    static string ProcessName(IntPtr h) {try{return Process.GetProcessById(Pid(h)).ProcessName;}catch{return "";}}
    static long Val(IntPtr h,uint msg){IntPtr v;return Scalar(h,msg,Nil,Nil,2,300,out v)==Nil?-1:v.ToInt64();}
    static int[] Box(RECT r,POINT p){return new []{r.left-p.x,r.top-p.y,r.right-r.left,r.bottom-r.top};}
    static object ReadWindow(IntPtr h,string marker){
        RECT client,outer,visible;POINT zero=new POINT(),p=new POINT();
        GetClientRect(h,out client);GetWindowRect(h,out outer);ClientToScreen(h,ref p);
        DwmGetWindowAttribute(h,9,out visible,16);
        var children=new List<object>(); object edit=null;
        bool note=ProcessName(h).Equals("Notepad",StringComparison.OrdinalIgnoreCase) && Caption(h).Contains(marker);
        EnumChildWindows(h,(child,z)=>{
            if(!IsWindowVisible(child))return true;
            string name=Class(child);RECT cr;GetWindowRect(child,out cr);
            var bounds=Box(cr,p);
            children.Add(new{kind=name,client=bounds,pid=Pid(child)});
            if(note && (name.StartsWith("RichEdit",StringComparison.OrdinalIgnoreCase)||name=="Edit")){
                var text=new StringBuilder(32000); IntPtr n;
                Text(child,13,(IntPtr)text.Capacity,text,2,500,out n);
                var v=text.ToString();bool marked=v.Contains(marker);
                long sel=Val(child,0xb0);
                edit=new{client=bounds,length=v.Length,first=Val(child,0xce),select=new[]{sel&65535,sel>>16},verified=marked,
                     preview=marked?v.Substring(0,Math.Min(v.Length,96)):""};
            }
            return true;
        },Nil);
        return new{pid=Pid(h),hwnd=h.ToInt64(),exe=ProcessName(h),kind=Class(h),
            position=new[]{p.x,p.y},size=new[]{client.right,client.bottom},outer=Box(outer,zero),visible=Box(visible,zero),
            minimized=IsIconic(h),maximized=IsZoomed(h),foreground=GetForegroundWindow()==h,children,edit};
    }
    static object Inspect(IntPtr h,string kind,string marker){
        var root=AutomationElement.FromHandle(h);
        POINT p=new POINT();ClientToScreen(h,ref p);
        var nodes=new List<object>();
        var kinds=new[]{ControlType.Button,ControlType.ListItem,ControlType.MenuItem,ControlType.TreeItem,ControlType.Text,ControlType.Edit, ControlType.TabItem};
        var conditions=kinds.Select(k=>(Condition)new PropertyCondition(AutomationElement.ControlTypeProperty,k)).ToArray();
        var parts=root.FindAll(TreeScope.Descendants,new OrCondition(conditions));
        foreach(AutomationElement el in parts)try{
            var item=el.Current;var box=item.BoundingRectangle;
            if(item.IsOffscreen || box.IsEmpty || box.Width<2||box.Height<2)continue;
            string id=item.AutomationId??"",name=item.Name??"";
            // Restrict outputs to synthetic files and the calculator controls.
            if(kind=="explorer"&&!name.Contains(marker))continue;
            if(kind=="code"&&!(name.Contains(marker)||name=="File"||name=="Edit"||name=="View"||name=="Open File..."||name.Contains("Save")||name.Contains("Undo")||name=="Application Menu Bar")) continue;
            if(kind=="notepad"&&!(name.Contains(marker)||id.Contains("Editor")||name=="File"||name=="Edit"||name=="Save"))continue;
            if(name.Length>150)name=name.Substring(0,150);
            nodes.Add(new{label=name,id=kind=="explorer"?"":id,kind=item.ControlType.ProgrammaticName.Substring(12),center=new[]{(int)(box.Left+box.Width*.5)-p.x,(int)(box.Top+box.Height*.5)-p.y}});
        }catch(ElementNotAvailableException){}
        return nodes;
    }
    static bool Matches(IntPtr h,string kind,string marker,int pid){
        if(!IsWindow(h)||!IsWindowVisible(h))return false;
        if(pid>0&&Pid(h)!=pid)return false;
        string exe=ProcessName(h).ToLowerInvariant();
        switch(kind){
            case "notepad":return exe=="notepad" && Caption(h).Contains(marker);
            case "calculator":return (exe=="calculatorapp"||exe=="calculator"||exe=="applicationframehost")&&
                    (Caption(h).Contains("Calculator")||Caption(h).Contains("计算器")||Caption(h).Contains("Calculadora"));
            case "code":return exe=="code"&&Caption(h).Contains(marker);
            case "explorer":return exe=="explorer"&&Class(h)=="CabinetWClass"&& Caption(h).Contains(marker);
            case "browser":return pid>0&&(exe=="chrome"||exe=="msedge")&&Class(h).StartsWith("Chrome_WidgetWin_")&&Caption(h).Contains(marker);
            case "bench":return pid>0 && exe=="desktopmotion" && Caption(h).Contains(marker);
            default:return false;
        }
    }
    static object Run(string[] args){
        string action=args[0],kind=args[1],marker=args[2]; int pid=int.Parse(args[3]);long handle=long.Parse(args[4]);
        if(marker.Length<10||!marker.StartsWith("Puffin"))throw new Exception("Not a QA marker");
        var wins=new List<IntPtr>();
        if(action=="list"){
            EnumWindows((win,z)=>{if(Matches(win,kind,marker,pid))wins.Add(win);return true;},Nil);
            return wins.Select(w=>ReadWindow(w,marker)).ToArray();
        }
        IntPtr h=(IntPtr)handle;
        if(pid<1||handle==0||!Matches(h,kind,marker,pid))throw new Exception("Window identity mismatch");
        if(action=="status")return ReadWindow(h,marker);
        if(action=="gamefocus" && kind=="bench"){
            var game=(IntPtr)long.Parse(args[5]);
            if(Pid(game)!=int.Parse(args[6]))throw new Exception("QA PID mismatch");
            var exe=Process.GetProcessById(Pid(game)).MainModule.FileName;
            if(Path.GetFileName(exe)!="Landside.exe" || !marker.StartsWith("Puffin-shipping-") ||
                "Puffin-"+Path.GetFileName(Path.GetDirectoryName(exe))!=marker)throw new Exception("Not the test copy");
            bool initial=GetForegroundWindow()==game;
            if(!initial){
                try{AutomationElement.FromHandle(game).SetFocus();}catch(InvalidOperationException){}
                System.Threading.Thread.Sleep(180);
            }
            return new{wasActive=initial,gameActive=GetForegroundWindow()==game,gameVisible=IsWindowVisible(game),sourceEnabled=IsWindowEnabled(h),sourceActive=GetForegroundWindow()==h};
        }
        if(action=="paired"){
            var game=(IntPtr)long.Parse(args[5]);
            if(!ProcessName(game).StartsWith("Godot",StringComparison.OrdinalIgnoreCase) &&
                !(marker.StartsWith("Puffin-shipping-") && ProcessName(game)=="Landside"))throw new Exception("Expected test game");
            RECT a,g;GetWindowRect(h,out a);GetWindowRect(game,out g);
            return new{gameActive=game==GetForegroundWindow(),appActive=h==GetForegroundWindow(),hostMin=IsIconic(game),sourceMin=IsIconic(h),behind=GetWindow(h,3)==game,inside=a.left>=g.left&&a.top>=g.top&&a.right<=g.right&&a.bottom<=g.bottom,game=Box(g,new POINT()),app=Box(a,new POINT())};
        }
        if(action=="inspect")return Inspect(h,kind,marker);
        if(action=="close")return PostMessage(h,16,Nil,Nil);
        if(action=="min"){ShowWindowAsync(h,7);return true;}
        if(action=="restore"){ShowWindowAsync(h,4);return true;}
        if(action=="position")return SetWindowPos(h,(IntPtr)1,int.Parse(args[5]),int.Parse(args[6]),int.Parse(args[7]),int.Parse(args[8]),0x4010);
        throw new Exception("Unsupported action");
    }
    static int Main(string[] args){
        Console.OutputEncoding=new UTF8Encoding(false);
        SetProcessDpiAwarenessContext((IntPtr)(-4));
        try{Console.WriteLine(new JavaScriptSerializer().Serialize(Run(args)));return 0;}
        catch(Exception e){Console.Error.WriteLine(e.Message);return 1;}
    }
}
