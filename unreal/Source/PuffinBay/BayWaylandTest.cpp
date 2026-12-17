#include "Island.h"
#if !UE_BUILD_SHIPPING
#include "BayTiles.h"
#include "Engine/GameViewportClient.h"
#include "Engine/Texture2D.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "InputKeyEventArgs.h"
#include "ImageCore.h"
#include "ImageUtils.h"
#include "Misc/App.h"
#include "Misc/Paths.h"
#include "UnrealClient.h"

namespace Bay
{
// The controller receives ordinary key and button edges on successive frames.
// Only cursor coordinates are virtual, so this never moves the user's mouse.
// UI actions, textures, client metadata and the input seat all use production code.
struct FIsland::FWaylandProbe
{
    int Step = 0, Editor = -1, Calculator = -1, Letter = 0;
    double Since = FPlatformTime::Seconds(), Next = 0.;
    TArray<FKey> Release;
    FIntPoint SingleSize{0, 0};
    int InitialFrames = 0;
    TArray<FString> Pictures;
    Point Origin = Point::ZeroVector;
};

void FIsland::CheckWayland()
{
    if (!WaylandProbe) WaylandProbe = MakeShared<FWaylandProbe>();
    auto& Q = *WaylandProbe;
    const double Now = FPlatformTime::Seconds();
    const double Delay = Now - Q.Since;
    auto Key = [&](FKey K, bool Pressed) {
        auto* Viewport = Owner->GetWorld()->GetGameViewport()->Viewport;
        PC->InputKey(FInputKeyEventArgs(Viewport, FInputDeviceId::CreateFromInternalId(0), K,
                                        Pressed ? IE_Pressed : IE_Released, Pressed ? 1.f : 0.f, false,
                                        FPlatformTime::Cycles64()));
        if (Pressed) Q.Release.Add(K);
    };
    if (!Q.Release.IsEmpty())
    {
        if (Q.Step == 19 && PaneManager && PaneManager->Capture.Kind == FWindowManager::Grab::Move)
            Mouse += Point(70., 48.);
        for (int I = Q.Release.Num() - 1; I >= 0; --I)
            Key(Q.Release[I], false);
        Q.Release.Reset();
        return;
    }
    if (Now < Q.Next || FScreenshotRequest::IsScreenshotRequested()) return;
    if (Delay > 15.)
    {
        const auto Record = ScreenViews.FindRef(Focused).Info;
        UE_LOG(LogTemp, Error, TEXT("BAY WAYLAND client=%s status=%s path=%s visible=%d frame=%d pid=%d"),
               *Str(Record, TEXT("kind")), *Str(Record, TEXT("state")), *Str(Record, TEXT("path")),
               int(PaneManager && PaneManager->Visible.Contains(Focused)), int(Frames.Contains(Focused)),
               int(Num(Record, TEXT("pid"))));
        Fail(FString::Printf(
            TEXT("Wayland step %d timed out. panel=%s focus=%d active=%d bound=%d awaiting=%d windowFocus=%d last=%s"),
            Q.Step, *Panel, Focused, int(ScreenViews.FindRef(Focused).Active), BoundSlots.Num(), AwaitingDesk,
            int(FApp::HasFocus()), *Message));
        return;
    }
    auto Advance = [&](const TCHAR* Description, double Wait = .08) {
        UE_LOG(LogTemp, Display, TEXT("BAY WAYLAND %02d %s"), Q.Step, Description);
        ++Q.Step;
        Q.Since = Now;
        Q.Next = Now + Wait;
    };
    auto Hit = [&](FString Cmd) {
        for (const auto& B : Buttons)
        {
            if (B.Command != Cmd) continue;
            Mouse = B.Box.GetCenter();
            Key(EKeys::LeftMouseButton, true);
            Advance(*Cmd);
            return true;
        }
        return false;
    };
    auto Shot = [&](const FString& Name) {
        const FString Path = FPaths::GetPath(Capture) / (Name + TEXT(".png"));
        Q.Pictures.Add(Path);
        FScreenshotRequest::RequestScreenshot(Path, false, false);
    };
    auto ReadyClient = [&](int Slot, const FString& Kind) {
        const auto* View = ScreenViews.Find(Slot);
        return View && View->Active && Focused == Slot && Frames.FindRef(Slot) && PaneManager &&
               PaneManager->Visible.Contains(Slot) && Str(View->Info, TEXT("kind")) == Kind &&
               Str(View->Info, TEXT("state")) == TEXT("live") && Str(View->Info, TEXT("path")) == TEXT("Wayland SHM") &&
               Num(View->Info, TEXT("pid")) > 0;
    };
    auto Tool = [&](const FString& Op, int Id) { Hit(FString::Printf(TEXT("wm:%s:%d"), *Op, Id)); };
    const int E = Q.Editor, C = Q.Calculator;
    switch (Q.Step)
    {
    case 0:
        if (Capture.IsEmpty())
        {
            Fail(TEXT("Provide -BayCapture for the Wayland test."));
            return;
        }
        if (Elapsed < .65 || Buttons.IsEmpty()) return;
        Key(EKeys::F8, true);
        Advance(TEXT("F8"));
        break;
    case 1:
        if (!Buttons.ContainsByPredicate([](const Button& B) { return B.Command == TEXT("launcher:open:editor"); }))
            return;
        Shot(TEXT("Launcher"));
        Advance(TEXT("Linux catalog"));
        break;
    case 2:
        Hit(TEXT("launcher:open:editor"));
        break;
    case 3:
        if (FParse::Param(FCommandLine::Get(), TEXT("BayBackgroundTest")))
        {
            if (Focused < 0 || !PaneManager || !PaneManager->Visible.Contains(Focused) || !Frames.FindRef(Focused))
                return;
            if (FApp::HasFocus() || ScreenViews[Focused].Active ||
                Str(ScreenViews[Focused].Info, TEXT("kind")) != TEXT("editor") || !ScreenViews[Focused].Resume)
            {
                Fail(TEXT("The background Wayland view unexpectedly received focus"));
                return;
            }
            if (Delay < .65) return;
            if (Q.Pictures.Num() == 1)
            {
                Shot(TEXT("Background"));
                return;
            }
            UE_LOG(LogTemp, Display, TEXT("BAY BACKGROUND PASS visible=1 input=0"));
            FPlatformMisc::RequestExitWithStatus(false, 0);
            return;
        }
        if (!ReadyClient(Focused, TEXT("editor"))) return;
        Q.Editor = Focused;
        Advance(TEXT("Mousepad live"), .55);
        break;
    case 4:
        if (!ReadyClient(E, TEXT("editor"))) return;
        Q.SingleSize = ScreenViews[E].Full;
        Q.InitialFrames = int(Num(ScreenViews[E].Info, TEXT("frames")));
        Mouse = PaneManager->Panels[E].Frame.GetCenter();
        Key(EKeys::LeftMouseButton, true);
        Advance(TEXT("Click native editor"));
        break;
    case 5: {
        const FKey Letters[] = {EKeys::P, EKeys::U,        EKeys::F,    EKeys::F,  EKeys::I,
                                EKeys::N, EKeys::SpaceBar, EKeys::Four, EKeys::Two};
        if (Q.Letter == 0) Key(EKeys::LeftShift, true);
        Key(Letters[Q.Letter++], true);
        Q.Next = Now + .048;
        if (Q.Letter == UE_ARRAY_COUNT(Letters)) Advance(TEXT("Typed Puffin 42"), .4);
        break;
    }
    case 6:
        if (!ReadyClient(E, TEXT("editor")) || !Str(ScreenViews[E].Info, TEXT("title")).Contains(TEXT("*")) ||
            Num(ScreenViews[E].Info, TEXT("frames")) <= Q.InitialFrames)
            return;
        Shot(TEXT("Mousepad"));
        Advance(TEXT("GTK modification reported by real client"));
        break;
    case 7: {
        // A space also sets the modified flag. Read back the composited
        // first line so dropped letters or a stale texture fail the check.
        const auto Origin = PaneManager->Panels[E].Frame.Min;
        const int X = int(Origin.X), Y = int(Origin.Y + FWindowManager::Title);
        FImage Image;
        if (!FImageUtils::LoadImage(*Q.Pictures.Last(), Image) || Image.Format != ERawImageFormat::BGRA8 || X < 0 ||
            Y < 0 || Image.SizeX <= X + 120 || Image.SizeY <= Y + 59)
        {
            Fail(TEXT("Could not read the editor surface"));
            return;
        }
        int Ink = 0, Wide = 0;
        const auto Pixels = Image.AsBGRA8();
        for (int J = Y + 30; J < Y + 59; ++J)
            for (int I = X + 15; I < X + 120; ++I)
            {
                const auto Color = Pixels[J * Image.SizeX + I];
                if (Color.R >= 110 || Color.G >= 110 || Color.B >= 110) continue;
                ++Ink;
                if (I >= X + 60) ++Wide;
            }
        if (Ink < 35 || Ink > 1000 || Wide < 10)
        {
            Fail(FString::Printf(TEXT("Missing rendered editor text (%d ink pixels)"), Ink));
            return;
        }
        UE_LOG(LogTemp, Display, TEXT("BAY WAYLAND editor glyph pixels=%d"), Ink);
        Hit(TEXT("wm:add"));
        break;
    }
    case 8:
        Hit(TEXT("launcher:open:calculator"));
        break;
    case 9:
        if (!ReadyClient(Focused, TEXT("calculator")) || BoundSlots.Num() != 2) return;
        Q.Calculator = Focused;
        Advance(TEXT("Galculator live"), .6);
        break;
    case 10:
        if (!ReadyClient(C, TEXT("calculator")) || !Frames.FindRef(E) || ScreenViews[E].Full == Q.SingleSize ||
            PaneManager->Visible.Num() != 2)
            return;
        // Hit the native 5 key. Galculator's basic layout has five rows
        // of keys below the display. This goes through FlatInput -> wl_pointer.
        {
            const auto Tile = PaneManager->Panels[C].Frame;
            Mouse = Tile.Min + Tile.GetSize() * Point(.30, .59);
            Key(EKeys::LeftMouseButton, true);
        }
        Advance(TEXT("Two live surfaces resized and tiled"), .24);
        break;
    case 11:
        Shot(TEXT("Tiled"));
        Tool(TEXT("max"), C);
        break;
    case 12:
        if (PaneManager->Max == C) Tool(TEXT("max"), C);
        break;
    case 13:
        if (PaneManager->Max < 0) Tool(TEXT("min"), C);
        break;
    case 14:
        if (ReadyClient(E, TEXT("editor")) && PaneManager->Panels[C].Hidden) Tool(TEXT("task"), C);
        break;
    case 15:
        if (!ReadyClient(C, TEXT("calculator")) || PaneManager->Panels[C].Hidden) return;
        Mouse = PaneManager->Panels[E].Frame.GetCenter();
        Key(EKeys::LeftMouseButton, true);
        Advance(TEXT("Restored calculator and switched to editor"));
        break;
    case 16:
        if (ReadyClient(E, TEXT("editor"))) Tool(TEXT("release"), C);
        break;
    case 17:
        if (BoundSlots.Contains(C) || !ReadyClient(E, TEXT("editor"))) return;
        Tool(TEXT("free"), E);
        break;
    case 18:
        if (!PaneManager->Floating(E)) return;
        Q.Origin = PaneManager->Panels[E].Frame.Min;
        Mouse = Q.Origin + Point(104., FWindowManager::Title * .5);
        Key(EKeys::LeftMouseButton, true);
        Advance(TEXT("Grab floating title bar"), .35);
        break;
    case 19:
        if ((PaneManager->Panels[E].Frame.Min - Q.Origin).SizeSquared() < 900.) return;
        Shot(TEXT("Floating"));
        Advance(TEXT("Moved live editor"));
        break;
    case 20:
        Tool(TEXT("vr"), E);
        break;
    case 21:
        if (Focused >= 0 || !Flag(Settings, TEXT("visor")) || !Monitors.Contains(E) || !Frames.FindRef(E)) return;
        Shot(TEXT("Visor"));
        Advance(TEXT("Live screen on island"));
        break;
    case 22:
        Key(EKeys::F8, true);
        Advance(TEXT("F8 after walking away"));
        break;
    case 23:
        Hit(TEXT("launcher:open:editor"));
        break;
    case 24:
        if (!ReadyClient(E, TEXT("editor")) || BoundSlots.Num() != 1 ||
            !Str(ScreenViews[E].Info, TEXT("title")).Contains(TEXT("*")))
            return;
        for (const auto& Path : Q.Pictures)
            if (IFileManager::Get().FileSize(*Path) <= 0)
            {
                Fail(TEXT("Missing desktop capture"));
                return;
            }
        UE_LOG(LogTemp, Display,
               TEXT("BAY WAYLAND PASS opened=2 input=1 resize=1 maximize=1 minimize=1 restore=1 switch=1 close=1 "
                    "drag=1 visor=1 reuse=1"));
        FPlatformMisc::RequestExitWithStatus(false, 0);
        break;
    }
}
} // namespace Bay
#endif
