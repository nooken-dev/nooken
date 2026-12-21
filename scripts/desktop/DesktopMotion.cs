// Controlled native workload. Each top-level form owns an independent
// animated surface. We count actual calls to OnPaint, not timer requests.
using System;
using System.Drawing;
using System.Diagnostics;
using System.Linq;
using System.IO;
using System.Windows.Forms;
using System.Runtime.InteropServices;
using System.Collections.Generic;

sealed class DesktopMotion : Form {
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr dpi);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,uint flags);
    [DllImport("kernel32.dll")] static extern IntPtr CreateWaitableTimerEx(IntPtr attrs,string name,uint flags,uint access);
    [DllImport("kernel32.dll")] static extern bool SetWaitableTimer(IntPtr h,ref long due,int period,IntPtr proc,IntPtr arg,bool resume);
    [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h,uint ms);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    readonly int index;
    readonly Brush water;
    readonly Brush sand=new SolidBrush(Color.FromArgb(255,212,116));
    readonly Brush foam=new SolidBrush(Color.FromArgb(206,246,229));
    readonly Font heading=new Font("Segoe UI",25,FontStyle.Bold);
    readonly Font note=new Font("Segoe UI",13,FontStyle.Regular);
    public int frames=0;
    double time;
    int clicks;
    protected override bool ShowWithoutActivation {get{return true;}}
    public DesktopMotion(string title,int slot,int w,int h){
        index=slot;
        AutoScaleMode=AutoScaleMode.None;
        DoubleBuffered=true;
        Text=title+" View "+(index+1).ToString("00");
        StartPosition=FormStartPosition.Manual;
        ClientSize=new Size(w,h);
        Location=new Point(6000+slot*17,250);
        BackColor=Color.FromArgb(18+index*4,52+index*3,67+index*7);
        water=new SolidBrush(Color.FromArgb(25+slot*8,153+(slot%4)*12,159));
        KeyPreview=true;
        MouseDown+=(s,e)=>{clicks++;Text=title+" tap "+e.X+","+e.Y;};
        KeyPress+=(s,e)=>{if(e.KeyChar=='g')Text=title+" key confirmed";};
    }
    protected override void Dispose(bool disposing){
        if(disposing){heading.Dispose();note.Dispose();sand.Dispose();water.Dispose();foam.Dispose();}
        base.Dispose(disposing);
    }
    public void Place(){
        // A few physical pixels intersect the screen. The process never
        // takes foreground and the test does not require a second display.
        int x=-Width+68+index*3,y=172+index*5;
        SetWindowPos(Handle,(IntPtr)1,x,y,0,0,0x11);
    }
    public void DrawFrame(double seconds){
        time=seconds;
        Invalidate();
        Update();
    }
    protected override void OnPaint(PaintEventArgs ev){
        int w=ClientSize.Width,h=ClientSize.Height;
        if(w<=0||h<=0||WindowState==FormWindowState.Minimized)return;
        var g=ev.Graphics;
        float x=(float)(.5+.35*Math.Sin(time*1.1+index))*w;
        float y=(float)(.46+.08*Math.Cos(time*2.15+index))*h;
        float r=h*.144f;
        g.FillEllipse(sand,x-r,y-r,r*2,r*2);
        for(int j=0;j<3;j++){
            PointF[] curve=new PointF[43];
            for(int i=0;i<=40;i++){
                double wave=Math.Sin(i*.27+time*(j+1)+index)*.056+Math.Cos(i*.08+.7*time+index)*.04;
                curve[i]=new PointF(i*w/40f,(float)(.54+.13*j+wave)*h);
            }
            curve[41]=new PointF(w,h);curve[42]=new PointF(0,h);
            g.FillPolygon(j==0?foam:j==1?water:Brushes.MidnightBlue,curve);
        }
        g.DrawString("Tide station  "+(index+1).ToString("00"),heading,Brushes.White,30,23);
        g.DrawString("Puffin Bay    /    "+frames.ToString("000000")+"    /    "+clicks.ToString()+" taps",note,foam,33,h-61);
        g.FillRectangle(sand,0,h-8,(int)((time%4)*w/4),8);
        frames++;
    }
    [STAThread]
    static int Main(string[] args){
        if(args.Length!=5||!args[0].StartsWith("Puffin-"))return 2;
        int count=int.Parse(args[1]),width=int.Parse(args[2]),height=int.Parse(args[3]);
        if(count<1||count>10||width<256||width>3840||height<180||height>2160)return 3;
        var parent=Process.GetProcessById(int.Parse(args[4]));
        SetProcessDpiAwarenessContext((IntPtr)(-4));
        Application.EnableVisualStyles();
        var windows=new List<DesktopMotion>();
        for(int i=0;i<count;i++){
            var form=new DesktopMotion(args[0],i,width,height);
            form.Show();
            form.Place();
            windows.Add(form);
        }
        var timer=CreateWaitableTimerEx(IntPtr.Zero,null,2,0x1F0003);
        var clock=Stopwatch.StartNew();
        long tick=-1,lastReport=-1;
        try{
            while(!parent.HasExited && clock.ElapsedMilliseconds<240000 && windows.All(f=>!f.IsDisposed)){
                Application.DoEvents();
                double seconds=clock.Elapsed.TotalSeconds;
                long next=(long)(seconds*60);
                if(next!=tick){
                    tick=next;
                    foreach(var app in windows){if(!app.IsDisposed)app.DrawFrame(seconds);}
                }
                if(clock.ElapsedMilliseconds/250!=lastReport){
                    lastReport=clock.ElapsedMilliseconds/250;
                    Console.WriteLine(clock.ElapsedMilliseconds+" "+String.Join(" ",windows.Select(w=>w.frames)));
                }
                long delay=(long)(((tick+1)/60.0-clock.Elapsed.TotalSeconds)*10000000);
                if(delay>0){
                    long due=-Math.Min(delay,166667);
                    if(timer!=IntPtr.Zero && SetWaitableTimer(timer,ref due,0,IntPtr.Zero,IntPtr.Zero,false))WaitForSingleObject(timer,19);
                    else System.Threading.Thread.Sleep(1);
                }
            }
        }finally{
            if(timer!=IntPtr.Zero)CloseHandle(timer);
            foreach(var f in windows)f.Dispose();
        }
        return 0;
    }
}
