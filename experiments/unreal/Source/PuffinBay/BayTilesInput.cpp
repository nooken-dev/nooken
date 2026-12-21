#include "Island.h"
#include "BayTiles.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"
#include "InputCoreTypes.h"
#include "Misc/App.h"

namespace Bay
{
namespace
{
bool DeskPrefix(APlayerController& PC)
{
    // Right Alt is AltGr on many keyboard layouts.
    return PC.IsInputKeyDown(EKeys::LeftAlt) && !PC.IsInputKeyDown(EKeys::RightAlt) &&
           (PC.IsInputKeyDown(EKeys::LeftControl) || PC.IsInputKeyDown(EKeys::RightControl));
}
} // namespace

bool FIsland::WindowKeys()
{
    if (!PaneManager || Wrist.Dock || !DeskPrefix(*PC) || !FApp::HasFocus()) return false;
    auto& M = *PaneManager;
    const auto* View = ScreenViews.Find(Focused);
    if ((View && View->Held) || M.Capture.Kind != FWindowManager::Grab::None) return false;
    const bool Shift = PC->IsInputKeyDown(EKeys::LeftShift) || PC->IsInputKeyDown(EKeys::RightShift);
    auto Press = [this](const FKey& Key) { return PC->WasInputKeyJustPressed(Key); };
    if (Shift && Press(EKeys::F))
        LauncherAction(TEXT("open:explorer"));
    else if (Shift && (Press(EKeys::B) || Press(EKeys::Enter)))
        LauncherAction(TEXT("browser"));
    else if (Shift && Press(EKeys::N))
        LauncherAction(TEXT("open:notepad"));
    else if (Shift && Press(EKeys::Q))
        LauncherAction(TEXT("open:calculator"));
    else if (Press(EKeys::Enter) || Press(EKeys::A) || Press(EKeys::SpaceBar))
        LauncherAction(TEXT("apps"));
    else if (Press(EKeys::Tab) || Press(EKeys::LeftBracket) || Press(EKeys::RightBracket))
        FocusWindow(M.Next(Shift || Press(EKeys::LeftBracket) ? -1 : 1));
    else if (Press(EKeys::MouseScrollUp) || Press(EKeys::MouseScrollDown))
        WindowAction(TEXT("page:") +
                     FString::FromInt((M.Current().Number + (Press(EKeys::MouseScrollUp) ? 8 : 10)) % 10 + 1));
    else if (Press(EKeys::L))
    {
        using Mode = FWindowManager::Mode;
        const auto Layout = M.Current().Layout;
        WindowAction(Layout == Mode::Dwindle    ? TEXT("layout:floating")
                     : Layout == Mode::Floating ? TEXT("layout:tiled")
                                                : TEXT("layout:dwindle"));
        if (Focused < 0) EnterWorkspace();
    }
    else if (Press(EKeys::Slash) || Press(EKeys::P))
    {
        if (Focused < 0 || Focused == SpatialFocus) EnterWorkspace();
        WindowAction(Press(EKeys::P) ? TEXT("quiet") : TEXT("keys"));
    }
    else if (Focused >= 0 && !Shift && Press(EKeys::J))
        WindowAction(TEXT("flip"));
    else if (Focused >= 0 && !Shift && Press(EKeys::T))
        WindowAction(TEXT("free"));
    else if (Focused >= 0 && !Shift && Press(EKeys::M))
        WindowAction(TEXT("min"));
    else if (Focused >= 0 && !Shift && (Press(EKeys::W) || Press(EKeys::Q)))
        WindowAction(TEXT("release"));
    else if (Focused >= 0 && Press(EKeys::F))
        WindowAction(TEXT("full"));
    else if (Press(EKeys::Hyphen) || Press(EKeys::Equals) || Press(EKeys::Add) || Press(EKeys::Subtract))
    {
        if (M.Front < 0 || Focused < 0 || M.Max >= 0 || M.Full >= 0) return true;
        const int Axis = Shift ? 1 : 0;
        const double Delta = Press(EKeys::Hyphen) || Press(EKeys::Subtract) ? -100. : 100.;
        auto& P = M.Panels[M.Front];
        if (M.Floating(M.Front))
        {
            Point Edge = Point::ZeroVector;
            Edge[Axis] = 1.;
            P.FloatBox = M.Move(P.Frame, Edge, Edge * Delta);
            P.SnapEdge = Point::ZeroVector;
            M.Changed = true;
        }
        else if (const int I = M.DividerFor(M.Front, Axis); I >= 0)
        {
            Point AimAt = M.Dividers[I].Bar.GetCenter();
            AimAt[Axis] += P.Frame.GetCenter()[Axis] < AimAt[Axis] ? Delta : -Delta;
            M.SetDivider(I, AimAt);
            WindowAction(TEXT("save"));
        }
    }
    else
    {
        const FKey Digits[] = {EKeys::One, EKeys::Two,   EKeys::Three, EKeys::Four, EKeys::Five,
                               EKeys::Six, EKeys::Seven, EKeys::Eight, EKeys::Nine, EKeys::Zero};
        for (int I = 0; I < 10; ++I)
            if (Press(Digits[I]))
            {
                WindowAction(FString(Shift ? TEXT("send:") : TEXT("page:")) + FString::FromInt(I + 1));
                return true;
            }
        Point Direction(Press(EKeys::Left)    ? -1.
                        : Press(EKeys::Right) ? 1.
                                              : 0.,
                        Press(EKeys::Up)     ? -1.
                        : Press(EKeys::Down) ? 1.
                                             : 0.);
        if (Direction.IsZero()) return false;
        const int Max = M.Max, Full = M.Full;
        if (Max >= 0 || Full >= 0)
        {
            M.Max = M.Full = -1;
            M.Changed = true;
        }
        M.Reflow(M.Viewport);
        const int Other = M.Neighbor(M.Front, Direction);
        if (Shift && M.Front >= 0 && M.Floating(M.Front))
        {
            auto& P = M.Panels[M.Front];
            P.FloatBox = M.Move(P.Frame, Point::ZeroVector, Direction * 64.);
            P.SnapEdge = Point::ZeroVector;
            M.Changed = true;
        }
        else if (Shift)
            M.Swap(M.Front, Other);
        else if (Other >= 0)
            FocusWindow(Other);
        else
        {
            M.Max = Max;
            M.Full = Full;
            M.Changed = true;
            if (Focused < 0) EnterWorkspace();
        }
    }
    return true;
}

bool FIsland::FlatInput(Point Viewport, FIntPoint& Pixel, bool Pointing)
{
    using WM = FWindowManager;
    using Grab = WM::Grab;
    auto& M = WindowManager();
    if (Viewport != M.Viewport) M.Settle = Elapsed + .12;
    M.Reflow(Viewport);
    auto& Drag = M.Capture;
    const bool Left = PC->WasInputKeyJustPressed(EKeys::LeftMouseButton);
    const bool Right = PC->WasInputKeyJustPressed(EKeys::RightMouseButton);
    const bool Press = Left || Right || PC->WasInputKeyJustPressed(EKeys::MiddleMouseButton);
    const bool Modified = DeskPrefix(*PC);
    if (Drag.Kind != Grab::None)
    {
        const FKey Key = Drag.Right ? EKeys::RightMouseButton : EKeys::LeftMouseButton;
        const bool Release = PC->WasInputKeyJustReleased(Key);
        if (!FApp::HasFocus() || !Pointing || (!Release && !PC->IsInputKeyDown(Key)))
        {
            Drag = {};
            return true;
        }
        const Point Delta = Mouse - Drag.Origin;
        const int Slot = Drag.Slot;
        if (Drag.Kind == Grab::Split && M.Dividers.IsValidIndex(Drag.DividerIndex))
        {
            Drag.Preview = M.Dividers[Drag.DividerIndex].Preview(Mouse);
            if (Release)
            {
                M.SetDivider(Drag.DividerIndex, Mouse);
                WindowAction(TEXT("save"));
            }
        }
        else if (Drag.Kind == Grab::Swap)
        {
            Drag.Target = M.At(Mouse, Slot);
            if (Release && Delta.SizeSquared() > 16.) M.Swap(Slot, Drag.Target);
        }
        else if (Drag.Kind == Grab::Move || Drag.Kind == Grab::Resize)
        {
            auto& P = M.Panels[Slot];
            const bool InMotion = Drag.Kind == Grab::Move && Delta.SizeSquared() > 25.;
            if (InMotion && !P.SnapEdge.IsZero() && !Drag.Restored)
            {
                const Point Free = M.Fit(P.FloatBox).GetSize();
                const Point At = Drag.Origin - (Drag.Origin - Drag.Original.Min) / Drag.Original.GetSize() * Free;
                Drag.Original = FBox2D(At, At + Free);
                Drag.Restored = true;
            }
            Drag.Preview = M.Move(Drag.Original, Drag.Edge, Delta);
            Point Edge = Point::ZeroVector;
            const auto Snap = InMotion ? M.Snap(Mouse, &Edge) : FBox2D(ForceInit);
            if (Snap.bIsValid) Drag.Preview = Snap;
            if (Release && (InMotion || Drag.Kind == Grab::Resize || P.SnapEdge.IsZero()))
            {
                P.SnapEdge = Edge;
                if (!Snap.bIsValid) P.FloatBox = Drag.Preview;
                M.Changed = true;
            }
        }
        if (Release) Drag = {};
        return true;
    }
    const auto* Previous = ScreenViews.Find(Focused);
    const bool Captured = Previous && Previous->Held;
    FString Hit;
    if (Pointing && !Captured)
        for (int I = Buttons.Num() - 1; I >= 0; --I)
            if (Buttons[I].Box.IsInside(Mouse))
            {
                Hit = Buttons[I].Command;
                break;
            }
    if (Wrist.Dock)
    {
        if (Press) Action(Left && Hit.StartsWith(TEXT("wear:")) ? Hit : FString(TEXT("wear:dismiss")));
        return true;
    }
    if (!M.Menu.IsEmpty())
    {
        if (Press) Action(Left && Hit.StartsWith(TEXT("wm:")) ? Hit : FString(TEXT("wm:dismiss")));
        return true;
    }
    if (Left && !Hit.IsEmpty() && Hit != TEXT("wm:body"))
    {
        Action(Hit);
        return true;
    }
    // Check grips from the top down. Once a pane covers the pointer, tools
    // and edges of a window behind it are never allowed to intercept.
    int Slot = Captured ? Focused : -1;
    Point Edge = Point::ZeroVector;
    if (!Captured && Pointing)
    {
        for (int I = M.Visible.Num() - 1; I >= 0; --I)
        {
            const int Candidate = M.Visible[I];
            const auto& Frame = M.Panels[Candidate].Frame;
            if (Left && M.Floating(Candidate) && M.Max < 0 && M.Full < 0) Edge = WM::Grip(Frame, Mouse);
            if (!Edge.IsZero() || Frame.IsInsideOrOn(Mouse))
            {
                Slot = Candidate;
                break;
            }
        }
    }
    if (Slot < 0 && Pointing && Left)
    {
        for (int I = 0; I < M.Dividers.Num(); ++I)
        {
            if (!M.Dividers[I].Bar.IsInsideOrOn(Mouse)) continue;
            Drag.Kind = Grab::Split;
            Drag.DividerIndex = I;
            Drag.Origin = Mouse;
            Drag.Preview = M.Dividers[I].Bar;
            return true;
        }
    }
    if (!Captured && Slot >= 0 && Press)
    {
        const auto Frame = M.Panels[Slot].Frame;
        const bool TitleBar = Mouse.Y < Frame.Min.Y + WM::Title && M.Full < 0 && Edge.IsZero();
        if (Slot != Focused || M.Front != Slot) FocusWindow(Slot);
        if (Left && TitleBar && M.TapSlot == Slot && Elapsed - M.TapTime < .45 &&
            (Mouse - M.LastTap).SizeSquared() < 25.)
        {
            M.TapTime = -1.;
            WindowAction(TEXT("max"));
            return true;
        }
        if ((Left && (TitleBar || !Edge.IsZero() || Modified)) || (Right && Modified))
        {
            M.TapSlot = Slot;
            M.TapTime = TitleBar ? Elapsed : -1.;
            M.LastTap = Mouse;
            if (M.Max >= 0 || M.Full >= 0) return true;
            Drag.Right = Right;
            Drag.Origin = Mouse;
            Drag.Slot = Slot;
            Drag.Original = Drag.Preview = Frame;
            if (M.Floating(Slot))
            {
                if (Right)
                    Edge = Point(Mouse.X < Frame.GetCenter().X ? -1. : 1., Mouse.Y < Frame.GetCenter().Y ? -1. : 1.);
                Drag.Kind = Edge.IsZero() ? Grab::Move : Grab::Resize;
                Drag.Edge = Edge;
            }
            else if (Right)
            {
                const int Index = M.DividerFor(Slot, -1);
                if (Index >= 0)
                {
                    Drag.Kind = Grab::Split;
                    Drag.DividerIndex = Index;
                    Drag.Preview = M.Dividers[Index].Bar;
                }
            }
            else
                Drag.Kind = Grab::Swap;
            return true;
        }
        if (TitleBar) return true;
    }
    if (M.Front < 0 || Focused != M.Front) return true;
    if (Slot != Focused) return false;
    if (auto* Image = Frames.FindRef(Slot))
    {
        const FIntPoint Size(Image->GetSizeX(), Image->GetSizeY());
        const auto PictureBox = WM::Picture(M.Panels[Slot].Frame, Size, M.Full == Slot);
        Pixel = WM::Pixel(PictureBox, Size, Mouse, Captured);
    }
    return false;
}
} // namespace Bay
