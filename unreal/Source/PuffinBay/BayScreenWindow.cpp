#include "Island.h"
#include "BayLauncher.h"
#include "BayTiles.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"
#include "Misc/App.h"

namespace Bay
{
namespace
{
using LayoutMode = FWindowManager::Mode;
const TCHAR* ModeName(LayoutMode Mode)
{
    return Mode == LayoutMode::Dwindle ? TEXT("dwindle") : Mode == LayoutMode::Tiled ? TEXT("tiled") : TEXT("floating");
}
FIntRect VisibleRegion(FIntPoint Full, const Obj& Info)
{
    if (Flag(Info, TEXT("calculator")))
    {
        const int Caption = FMath::RoundToInt32(32. * FMath::Clamp(Num(Info, TEXT("dpi"), 96.), 48., 768.) / 96.);
        if (Full.X >= 120 && Full.Y > Caption + 100) return {3, Caption, Full.X - 3, Full.Y - 3};
    }
    return {FIntPoint::ZeroValue, Full};
}
FIntPoint TargetSize(Point Frame, FIntPoint Full, FIntPoint Size, bool Frameless)
{
    return {FMath::Clamp(int(Frame.X) + Full.X - Size.X, 64, 8192),
            FMath::Clamp(int(Frame.Y - (Frameless ? 0. : FWindowManager::Title)) + Full.Y - Size.Y, 64, 4320)};
}
} // namespace

FWindowManager& FIsland::WindowManager()
{
    if (!PaneManager) PaneManager = MakeShared<FWindowManager>();
    return *PaneManager;
}

FIntRect FIsland::ScreenRegion(int Slot, FIntPoint Size)
{
    auto& View = ScreenViews.FindOrAdd(Slot);
    const FIntRect Region = VisibleRegion(Size, View.Info);
    if (View.Full != Size) View.ResizePending = false;
    if (PaneManager)
        if (auto* P = PaneManager->Panels.Find(Slot); P && !P->Measured)
        {
            P->Natural = Point(Region.Width(), Region.Height() + FWindowManager::Title);
            P->Measured = true;
        }
    View.Full = Size;
    View.Offset = Region.Min;
    return Region;
}

FString FIsland::ActiveLauncherOwner() const
{
    return PaneManager && !PaneManager->Order.IsEmpty() && (Focused >= 0 || Panel.IsEmpty()) ? PaneManager->Owner
                                                                                             : FString();
}

bool FIsland::WindowBelongsTo(int Slot, const FString& Computer) const
{
    const auto* P = PaneManager ? PaneManager->Panels.Find(Slot) : nullptr;
    return P && P->Owner == Computer;
}

bool FIsland::DesktopQuiet() const
{
    return Focused >= 0 && PaneManager && PaneManager->Quiet;
}

bool FIsland::ScreenShown(int Slot) const
{
    return !PaneManager || !PaneManager->Panels.Contains(Slot) || PaneManager->Here(Slot);
}

void FIsland::OpenLauncherDesk()
{
    if (Focused >= 0)
        LauncherAction(TEXT("windows"));
    else
        StartApp(TEXT("desktop"));
}

void FIsland::SaveLauncherSeat()
{
    if (!PaneManager) return;
    auto& M = *PaneManager;
    M.LauncherSeat.Reset();
    if (Focused < 0 || M.Order.IsEmpty()) return;
    M.LauncherSeat = FWindowManager::ReturnPoint{M.Owner,          M.Current().Number,      M.Front,
                                                 Navigation.Num(), SpatialFocus == Focused, M.Max == Focused,
                                                 M.Full == Focused};
}

bool FIsland::RestoreLauncherSeat()
{
    if (!PaneManager || !PaneManager->LauncherSeat.IsSet() || Focused >= 0 || Panel != TEXT("Desktop")) return false;
    auto& M = *PaneManager;
    const auto Saved = M.LauncherSeat.GetValue();
    M.LauncherSeat.Reset();
    if (M.Order.IsEmpty() || !M.Computers.Contains(Saved.Owner)) return false;
    if (Navigation.Num() > Saved.Depth) Navigation.SetNum(Saved.Depth);
    ParentPanel = Navigation.IsEmpty() ? FString() : Navigation.Last().Key;
    M.Owner = Saved.Owner;
    M.Page(Saved.Page);
    if (M.Here(Saved.Slot))
    {
        M.Max = Saved.Maximized ? Saved.Slot : -1;
        M.Full = Saved.Frameless ? Saved.Slot : -1;
        FocusWindow(Saved.Slot, Saved.Direct && Flag(Settings, TEXT("visor")));
    }
    else
        EnterWorkspace();
    return true;
}

void FIsland::AddWindow(int Slot)
{
    auto& M = WindowManager();
    const auto ViewInfo = ScreenViews.FindRef(Slot).Info;
    const FString Computer =
        Wayland && !Str(ViewInfo, TEXT("computer")).IsEmpty() ? Str(ViewInfo, TEXT("computer")) : LauncherOwner();
    if (!M.Computers.Contains(Computer))
    {
        auto& Desk = M.Computers.Add(Computer);
        const Obj Prefs = Child(Child(Settings, TEXT("window_layouts")), Computer);
        const FString Mode = Str(Prefs, TEXT("layout"));
        if (Mode == TEXT("tiled"))
            Desk.Layout = LayoutMode::Tiled;
        else if (Mode == TEXT("floating"))
            Desk.Layout = LayoutMode::Floating;
        else if (Mode.IsEmpty() && Prefs && Prefs->HasField(TEXT("tiled")))
            Desk.Layout = Flag(Prefs, TEXT("tiled")) ? LayoutMode::Tiled : LayoutMode::Floating;
        Desk.Ratio = FMath::Clamp(Num(Prefs, TEXT("ratio"), .5), 0., 1.);
    }
    const Obj Info = ScreenViews.FindOrAdd(Slot).Info;
    M.Add(Slot, Computer,
          Point(Num(Info, TEXT("width"), 640.), Num(Info, TEXT("height"), 420.) + FWindowManager::Title));
    auto& P = M.Panels[Slot];
    if (Launcher) P.AppId = Launcher->Identity(Info);
    // Number matching live instances per computer. Keeping the number on
    // the pane prevents labels from changing when another client closes.
    const auto Exe = Str(Info, TEXT("exe"));
    if (!Exe.IsEmpty())
        for (int Other : M.Order)
        {
            if (Other == Slot || !WindowBelongsTo(Other, Computer)) continue;
            const auto* View = ScreenViews.Find(Other);
            if (View && Exe.Equals(Str(View->Info, TEXT("exe")), ESearchCase::IgnoreCase))
                P.Instance = FMath::Max(P.Instance, M.Panels[Other].Instance + 1);
        }
}

void FIsland::ForgetWindow(int Slot)
{
    if (!BoundSlots.Remove(Slot)) return;
    const bool Active = Slot == Focused;
    if (Active) ResetDesktopFocus();
    if (AwaitingDesk == Slot) AwaitingDesk = -1;
    if (!Testing) Command(TEXT("desktop"), TEXT("release"), {}, Slot);
    if (PaneManager && PaneManager->LauncherSeat && PaneManager->LauncherSeat->Slot == Slot)
        PaneManager->LauncherSeat->Slot = -1;
    ReleaseFrame(Slot);
    ScreenViews.Remove(Slot);
    WindowManager().Remove(Slot);
    if (Active) EnterWorkspace();
}

void FIsland::ResetDesktopFocus()
{
    Wrist.Dock = false;
    if (auto* View = ScreenViews.Find(Focused)) View->ResetInput();
    if (PaneManager)
    {
        PaneManager->Capture = {};
        PaneManager->Menu.Reset();
        PaneManager->TapTime = -1.;
    }
    SpatialFocus = -1;
    DeskPoint = FIntPoint(-1, -1);
    LastDeskClick = -1.;
}

bool FIsland::FocusWindow(int Slot, bool Direct)
{
    if (!BoundSlots.Contains(Slot)) return false;
    auto& M = WindowManager();
    M.LauncherSeat.Reset();
    if (!M.Panels.Contains(Slot)) AddWindow(Slot);
    if (!App.IsEmpty() || Panel != TEXT("Desktop")) Open(TEXT("Desktop"));
    const bool Changed = Focused != Slot || (SpatialFocus == Slot) != Direct;
    if (Focused >= 0 && Changed)
    {
        ResetDesktopFocus();
        if (!Testing) Command(TEXT("desktop"), TEXT("blur"));
    }
    auto& View = ScreenViews.FindOrAdd(Slot);
    if (Wayland && M.Panels[Slot].Hidden)
    {
        Command(TEXT("desktop"), TEXT("resume"), {}, Slot);
        View.Info->SetBoolField(TEXT("minimized"), false);
    }
    M.Select(Slot);
    Focused = DeskSlot = Slot;
    SpatialFocus = Direct ? Slot : -1;
    Buttons.Reset();
    if (Testing)
        View.Active = true;
    else if (Wayland && !View.Active && (!FApp::HasFocus() || !Frames.FindRef(Slot)))
        View.Resume = true;
    else if (!View.Active && FApp::HasFocus() && Frames.FindRef(Slot))
    {
        if (View.ResizePending)
            View.Resume = true;
        else
        {
            auto Info = Command(TEXT("desktop"), TEXT("focus"), {}, Slot);
            View.Active = int(Num(Info, TEXT("active"), -1)) == Slot;
            View.Resume = false;
        }
    }
    return View.Active;
}

void FIsland::EnterWorkspace()
{
    auto& M = WindowManager();
    M.LauncherSeat.Reset();
    if (M.Order.IsEmpty())
    {
        Open(TEXT(""));
        return;
    }
    if (M.Front >= 0)
    {
        FocusWindow(M.Front);
        return;
    }
    // Keep the dock usable on an empty workspace without granting keyboard
    // or pointer access to a minimized window or one on another workspace.
    if (Panel != TEXT("Desktop")) Open(TEXT("Desktop"));
    ResetDesktopFocus();
    if (!Testing) Command(TEXT("desktop"), TEXT("blur"));
    if (!M.Panels.Contains(Focused)) Focused = M.Order[0];
    Buttons.Reset();
}

void FIsland::ResizeWindows()
{
    if (Testing || Focused < 0 || Focused == SpatialFocus || !PaneManager) return;
    auto& M = *PaneManager;
    if (M.Changed || Elapsed < M.Settle || M.Capture.Kind != FWindowManager::Grab::None) return;
    for (int Slot : M.Visible)
    {
        const auto* Image = Frames.FindRef(Slot);
        auto* View = ScreenViews.Find(Slot);
        if (!Image || !View || View->ResizePending || !Flag(View->Info, TEXT("resizable"))) continue;
        const auto Pixels = TargetSize(M.Panels[Slot].Frame.GetSize(), View->Full,
                                       {Image->GetSizeX(), Image->GetSizeY()}, M.Full == Slot);
        // Some clients enforce a fixed aspect ratio or a minimum size. Never
        // keep resizing an app that returned a different window than requested.
        if (Pixels == View->LastTarget) continue;
        View->LastTarget = Pixels;
        if (Pixels == View->Full) continue;
        const Obj Result =
            Command(TEXT("desktop"), TEXT("resize"), FString::Printf(TEXT("%dx%d"), Pixels.X, Pixels.Y), Slot);
        if (!Flag(Result, TEXT("requested"))) continue;
        // Wayland resizes configure a surface on its existing seat. Keep the
        // keyboard focus and held buttons until the new buffer arrives.
        if (Wayland) continue;
        const bool WasActive = View->Active;
        if (WasActive) Command(TEXT("desktop"), TEXT("blur"));
        View->ResetInput();
        View->ResizePending = true;
        View->Resume = WasActive;
        View->Deadline = Elapsed + 1.8;
    }
}

bool FIsland::CancelFlatDrag()
{
    if (Wrist.Dock)
    {
        Action(TEXT("wear:dismiss"));
        return true;
    }
    if (!PaneManager || SpatialFocus >= 0) return false;
    auto& M = *PaneManager;
    if (M.Capture.Kind != FWindowManager::Grab::None)
    {
        M.Capture = {};
        return true;
    }
    if (!M.Menu.IsEmpty())
    {
        M.Menu.Reset();
        Buttons.Reset();
        return true;
    }
    if (M.Full >= 0)
    {
        M.Full = -1;
        M.Changed = true;
        return true;
    }
    return false;
}

void FIsland::ToggleFlatSize()
{
    WindowAction(TEXT("max"));
}

void FIsland::WindowAction(const FString& Value)
{
    auto& M = WindowManager();
    FString Op = Value, Arg;
    Value.Split(TEXT(":"), &Op, &Arg);
    const int Id = Arg.IsEmpty() ? M.Front : FCString::Atoi(*Arg);
    if (Op == TEXT("stay")) return;
    const FString Previous = M.Menu;
    M.Menu.Reset();
    M.Capture = {};
    Buttons.Reset();
    if (Op == TEXT("exit"))
    {
        Open(TEXT(""));
        return;
    }
    if (Op == TEXT("dismiss")) return;
    if (Op == TEXT("add"))
    {
        LauncherAction(TEXT("more"));
        return;
    }
    if (Op == TEXT("apps") || Op == TEXT("windows"))
    {
        LauncherAction(Op);
        return;
    }
    if (Op == TEXT("quiet"))
    {
        M.Quiet = !M.Quiet;
        return;
    }
    if (Op == TEXT("keys") || Op == TEXT("pages") || Op == TEXT("computers"))
    {
        if (Focused < 0) EnterWorkspace();
        if (Op != Previous) M.Menu = Op;
        return;
    }
    if (Op == TEXT("computer") && M.Computers.Contains(Arg))
    {
        M.Owner = Arg;
        M.Page(M.Current().Number);
        EnterWorkspace();
        return;
    }
    if (Op == TEXT("page") || Op == TEXT("send"))
    {
        M.Page(Id, Op == TEXT("send") ? M.Front : -1);
        EnterWorkspace();
        return;
    }
    if (Op == TEXT("layout"))
    {
        auto& Desk = M.Current();
        Desk.Layout = Arg == TEXT("floating") ? LayoutMode::Floating
                      : Arg == TEXT("tiled")  ? LayoutMode::Tiled
                                              : LayoutMode::Dwindle;
        if (Desk.Layout != LayoutMode::Floating)
            for (int Slot : M.Order)
                if (M.Panels[Slot].Owner == M.Owner && M.Panels[Slot].Page == Desk.Number) M.Panels[Slot].Free = false;
        M.Full = M.Max = -1;
        M.Changed = true;
    }
    else if (Op != TEXT("save"))
    {
        if (!M.Panels.Contains(Id)) return;
        if (Op == TEXT("release"))
        {
            if (Wayland)
                Command(TEXT("desktop"), TEXT("close"), {}, Id);
            else
                ForgetWindow(Id);
            return;
        }
        if (Op == TEXT("vr") || Op == TEXT("pc"))
        {
            DeskSlot = Id;
            ScreenAction(Op == TEXT("vr") ? TEXT("spatial") : TEXT("handover"), {});
            return;
        }
        if (Op == TEXT("min") || (Op == TEXT("task") && Id == M.Front && Focused == Id && M.Here(Id)))
        {
            M.Panels[Id].Hidden = true;
            if (Wayland) Command(TEXT("desktop"), TEXT("suspend"), {}, Id);
            if (M.Max == Id) M.Max = -1;
            if (M.Full == Id) M.Full = -1;
            M.Changed = true;
            if (M.Front == Id)
            {
                M.Front = M.First();
                if (M.Front >= 0)
                    EnterWorkspace();
                else
                {
                    // The last minimize hands controls back to the island.
                    // The walking shelf still owns every minimized session.
                    ResetDesktopFocus();
                    if (!Testing) Command(TEXT("desktop"), TEXT("blur"));
                    Focused = -1;
                    Open(TEXT(""));
                }
            }
            return;
        }
        FocusWindow(Id);
        if (Op == TEXT("max"))
        {
            M.Max = M.Max == Id ? -1 : Id;
            M.Full = -1;
        }
        if (Op == TEXT("full"))
        {
            M.Full = M.Full == Id ? -1 : Id;
        }
        if (Op == TEXT("flip"))
        {
            M.Max = M.Full = -1;
            M.Current().Layout = LayoutMode::Dwindle;
            M.Panels[Id].Free = false;
            M.Changed = true;
            M.Reflow(M.Viewport);
            if (M.Flip(Id) && M.Current().NextAxis >= 0)
                Toast(M.Current().NextAxis ? TEXT("Next window stacked") : TEXT("Next window side by side"));
        }
        else if (Op == TEXT("free"))
            M.ToggleFloat(Id);
        else
            return;
    }
    if (Testing || M.Owner.IsEmpty()) return;
    const auto& Desk = M.Current();
    auto Prefs = Child(Settings, TEXT("window_layouts"));
    if (!Prefs)
    {
        Prefs = Json();
        Settings->SetObjectField(TEXT("window_layouts"), Prefs);
    }
    Prefs->SetObjectField(M.Owner, Json({{TEXT("layout"), ModeName(Desk.Layout)},
                                         {TEXT("ratio"), Desk.Ratio},
                                         {TEXT("tiled"), Desk.Layout != LayoutMode::Floating}}));
}

void FIsland::PreviewWindows()
{
    if (!Testing) return;
    Open(TEXT("Desktop"));
    auto& M = WindowManager();
    const TCHAR* Sources[] = {TEXT("Welcome/North Point.jpg"), TEXT("Welcome/South pier.jpg"), TEXT("miniatures0.png")};
    const TCHAR* Captions[] = {TEXT("North Point.jpg"), TEXT("South pier.jpg"), TEXT("Island objects")};
    for (int I = 0; I < 3; ++I)
    {
        auto* Image = Picture(DataPath(Sources[I]));
        if (!Image) continue;
        BoundSlots.Add(I);
        Frames.Add(I, Image);
        auto& View = ScreenViews.Add(I);
        View.Info = Json({{TEXT("title"), Captions[I]},
                          {TEXT("exe"), I == 2 ? TEXT("editor") : TEXT("Photos")},
                          {TEXT("badge"), I == 2 ? TEXT("build") : TEXT("camera")},
                          {TEXT("cutout"), I == 2},
                          {TEXT("state"), TEXT("live")}});
        M.Add(I, TEXT("shore"), Point(Image->GetSizeX(), Image->GetSizeY() + 30.));
        M.Reflow(M.Viewport);
    }
    if (M.Front >= 0) FocusWindow(M.Front);
}

bool FIsland::VerifyFlat() const
{
    const auto Calc = Json({{TEXT("calculator"), true}, {TEXT("dpi"), 144}});
    const FIntPoint Size(800, 600);
    const auto Crop = VisibleRegion(Size, Calc);
    if (Crop.Min != FIntPoint(3, 48) || Crop.Max != FIntPoint(797, 597) ||
        TargetSize({794., 579.}, Size, Crop.Size(), false) != Size || VisibleRegion(Size, Json()).Size() != Size ||
        !FWindowManager::Test())
        return false;
    // Exercise the same title and dock commands as the player. No captures,
    // saved preferences or real input seats are shared with the live island.
    auto Fixture = MakeUnique<FIsland>();
    auto& G = *Fixture;
    G.Testing = true;
    G.Panel = TEXT("Desktop");
    G.Settings = Json();
    auto& M = G.WindowManager();
    for (int I = 0; I < 3; ++I)
    {
        G.BoundSlots.Add(I);
        G.ScreenViews.Add(I).Info = Json({{TEXT("exe"), TEXT("fixture.exe")}});
        G.AddWindow(I);
        M.Reflow({1280., 720.});
    }
    if (M.Panels[2].Instance != 3 || !G.WindowBelongsTo(2, G.Corner) || G.WindowBelongsTo(2, TEXT("elsewhere")))
        return false;
    G.FocusWindow(2);
    G.Action(TEXT("wm:max:1"));
    if (G.Focused != 1 || M.Max != 1 || G.ScreenViews[2].Active || !G.ScreenViews[1].Active) return false;
    G.SaveLauncherSeat();
    G.ResetDesktopFocus();
    G.Focused = -1;
    if (G.ScreenViews[1].Active || !G.RestoreLauncherSeat() || G.Focused != 1 || M.Max != 1 || G.RestoreLauncherSeat())
        return false;
    G.Action(TEXT("wm:max:1"));
    G.Action(TEXT("wm:min:1"));
    if (G.Focused != 2 || !M.Panels[1].Hidden || M.Max >= 0 || G.ScreenViews[1].Active) return false;
    G.Action(TEXT("wm:task:1"));
    G.Action(TEXT("wm:send:4"));
    if (M.Current().Number != 4 || G.Focused != 1 || !M.Here(1) || M.Here(0)) return false;
    G.Action(TEXT("wm:min:1"));
    if (M.Front >= 0 || G.Focused >= 0 || !G.Panel.IsEmpty() || G.ScreenViews[1].Active || G.ScreenShown(1))
        return false;
    G.Action(TEXT("wm:task:0"));
    if (!G.ScreenShown(0) || G.ScreenShown(1) || G.Focused != 0) return false;
    G.Action(TEXT("wm:page:8"));
    if (M.Front >= 0 || G.Focused < 0 || G.ScreenViews[0].Active || G.ScreenShown(0)) return false;
    G.Action(TEXT("wm:task:0"));
    G.Action(TEXT("wm:layout:floating"));
    G.Action(TEXT("wm:free:0"));
    if (!M.Here(0) || !M.Floating(2) || M.Floating(0)) return false;
    G.Action(TEXT("wm:layout:tiled"));
    G.Action(TEXT("wm:full:0"));
    if (M.Full != 0 || !G.CancelFlatDrag() || M.Full >= 0 || M.Floating(2)) return false;
    G.Action(TEXT("wm:release:0"));
    return G.Focused == 2 && G.BoundSlots.Num() == 2 && !M.Panels.Contains(0) && G.ScreenViews[2].Active;
}
} // namespace Bay
