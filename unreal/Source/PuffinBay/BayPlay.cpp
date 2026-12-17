#include "BayUI.h"
#include "GameFramework/PlayerController.h"

namespace Bay
{
using namespace Tone;

void FIsland::UpdateClock()
{
    if (Elapsed < NextClock) return;
    const FDateTime Time = FDateTime::Now();
    ClockText = Time.ToString(TEXT("%H:%M"));
    DayText = Time.ToFormattedString(TEXT("%a  ·  %b %d"));
    NextClock = Elapsed + 1.;
}

void FIsland::DrawNotices(Painter& D)
{
    if (UiTip != LastTip)
    {
        TipSince = Elapsed;
        LastTip = UiTip;
    }
    if (!UiTip.IsEmpty() && Elapsed > TipSince + .36 && !Entry && !CarryDrag)
    {
        const double Width = FMath::Min(500., D.Measure(UiTip, 16) + 32);
        const double X = FMath::Clamp(Mouse.X / D.Scale - Width * .5, 12., D.W - Width - 12.);
        const double Y = Mouse.Y / D.Scale + (Mouse.Y / D.Scale < D.H * .5 ? 35 : -57);
        D.Shadow(X, Y, Width, 38, 15);
        D.Box(X, Y, Width, 38, Dark, 15);
        D.Label(UiTip, X + Width * .5, Y + 19, 16, White, true, Width - 20);
    }
    if (!Message.IsEmpty() && Elapsed < ToastTime && !Entry)
    {
        const double Width = FMath::Clamp(D.Measure(Message, 18) + 54., 188., 720.);
        const double Center = D.W * .5, Y = Focused >= 0 ? D.H - 151. : Panel.IsEmpty() ? 118. : D.H - 77.;
        D.Shadow(Center - Width * .5, Y, Width, 49, 24);
        D.Box(Center - Width * .5, Y, Width, 49, Dark, 24);
        D.Label(Message, Center, Y + 24, 18, Paper, true, Width - 32);
    }
    if (Stats && Focused >= 0)
    {
        FString Line = FString::Printf(TEXT("%.0f FPS    %.2f ms"), FPS, 1000. / FMath::Max(FPS, 1.));
        if (const auto* View = ScreenViews.Find(Focused))
            Line += FString::Printf(TEXT("     %d × %d"), View->Full.X, View->Full.Y);
        D.Box(D.W * .5 - 180, 61, 360, 36, Dark, 16);
        D.Label(Line, D.W * .5, 79, 16, White, true, 340);
    }
}

void FIsland::DrawPlay(Painter& D)
{
    const double W = D.W, H = D.H;
    const bool Visor = Flag(Settings, TEXT("visor"));
    const FLinearColor Dim(.008f, .055f, .06f, .83f);
    D.Batch = true;
    auto ButtonAt = [&](const FString& IconName, const FString& Cmd, const FString& Label, const FString& Tip, double X,
                        double Y, double Size, bool Active = false) {
        const bool Hot = D.Hit(X, Y, Size, Size, Cmd);
        const double LiftBy = Hot ? 3 : 0, Side = Size * .76;
        D.Shadow(X, Y - LiftBy, Size, Size, int(Size * .39), 6);
        D.Box(X, Y - LiftBy, Size, Size, Hot ? Tone::Sun : Active ? Mint : Paper, int(Size * .39));
        D.Badge(IconName, X + (Size - Side) * .5, Y + (Size - Side) * .5 - LiftBy, Side);
        if (!Label.IsEmpty())
        {
            const double Cap = Label.Len() > 2 ? 43 : Label.Len() == 2 ? 34 : 26;
            D.KeyCap(Label, X + Size + 5 - Cap, Y + Size - 20 - LiftBy, Cap);
        }
        D.Tip(Tip, X, Y, Size, Size);
    };
    ButtonAt(TEXT("phone"), TEXT("Phone"), TEXT("Tab"), TEXT("Open phone"), 35, 32, 69);
    const auto Project = Child(Projects, Corner);
    const bool Over = D.Hit(122, 40, 252, 54, TEXT("Corners"));
    D.Shadow(122, 40, 252, 54, 27);
    D.Box(122, 40, 252, 54, Over ? Tone::Sun : Paper, 27);
    D.Glyph(TEXT("work"), 139, 52, 29);
    D.Label(Str(Project, TEXT("name"), TEXT("Work corners")), 181, 67, 20, Ink, false, 150);
    D.Glyph(TEXT("down"), 337, 56, 21);
    D.Tip(TEXT("Work corners    M"), 122, 40, 252, 54);
    D.Shadow(W - 349, 44, 46, 46, 23);
    D.Round(TEXT("help"), TEXT("Guide"), W - 349, 44, 46, Paper);
    D.Tip(TEXT("Controls and shortcuts    F1"), W - 349, 44, 46, 46);
    ButtonAt(TEXT("visor"), TEXT("toggle:visor"), TEXT("V"),
             Visor ? TEXT("Put away the headset") : TEXT("Wear VR headset"), W - 283, 32, 69, Visor);
    ButtonAt(TEXT("bag"), TEXT("Pockets"), TEXT("I"), TEXT("Open pockets"), W - 194, 32, 69);
    ButtonAt(TEXT("build"), TEXT("Build"), TEXT("B"), TEXT("Build and arrange"), W - 105, 32, 69);

    if (BoundSlots.IsEmpty() && !Stats && !Flag(Settings, TEXT("intro")))
    {
        const bool More = HintElapsed > 5.8;
        const double X = W * .5 - 260;
        D.Box(X, 38, 520, 44, Dim, 22);
        auto Hint = [&](double Left, double Width, const FString& Key, const FString& ActionText) {
            D.KeyCap(Key, X + Left, 47, Width, 26, Paper);
            D.Label(ActionText, X + Left + Width + 8, 60, 17, Paper);
        };
        if (More)
        {
            Hint(12, 53, TEXT("Click"), TEXT("Walk or use"));
            Hint(190, 49, TEXT("Drag"), TEXT("Move small items"));
            Hint(411, 25, TEXT("I"), TEXT("Pockets"));
        }
        else
        {
            Hint(17, 65, TEXT("WASD"), TEXT("Walk"));
            Hint(173, 96, TEXT("Right drag"), TEXT("Orbit"));
            Hint(371, 65, TEXT("Wheel"), TEXT("Zoom"));
        }
    }
    if (!PipTickets.IsEmpty() || !PipQuestions.IsEmpty())
    {
        const bool Ask = !PipQuestions.IsEmpty();
        D.Hit(122, 108, 252, 45, TEXT("Pip"));
        D.Box(122, 108, 252, 45, Ask ? Tone::Sun : Dim, 22);
        D.Icon(TEXT("otter"), 0, 127, 109, 43);
        D.Label(Ask ? TEXT("Pip needs your input") : TEXT("Pip is working"), 176, 130, 17, Ask ? Ink : Paper, false,
                185);
    }
    if (!Flag(Settings, TEXT("watch")))
    {
        D.Label(ClockText, 39, H - 103, 45, Dim);
        D.Label(ClockText, 38, H - 106, 45, White);
        D.Label(DayText, 39, H - 63, 20, Dim);
        D.Label(DayText, 38, H - 65, 20, White);
        D.Glyph(Night > .5 ? TEXT("moon") : TEXT("sun"), 174, H - 123, 35, Tone::Sun);
        ButtonAt(TEXT("watch"), TEXT("Watch"), TEXT("H"), TEXT("Puffin Watch"), 229, H - 132, 53);
    }
    for (int I = 0; I < 6; ++I)
    {
        const FString Key = QuickSlots.IsValidIndex(I) ? QuickSlots[I] : FString();
        const bool Equipped = !Key.IsEmpty() && Hand == Key;
        const double Center = W * .5 + 81 * (I - 2.5);
        const bool Hot = D.Hit(Center - 37, H - 106, 74, 74, TEXT("quick:") + FString::FromInt(I));
        const double Size = Equipped ? 82 : Hot ? 75 : 68;
        const double X = Center - Size * .5, Y = H - 69 - Size * .5;
        D.Shadow(X, Y, Size, Size, 42);
        D.Box(X, Y, Size, Size, White, 42);
        D.Box(X + 3, Y + 3, Size - 6, Size - 6, Equipped || Hot ? Tone::Sun : Paper, 42);
        if (!Key.IsEmpty()) D.Icon(KindOf(Key), Num(Item(Key), TEXT("style")), X + 8, Y + 8, Size - 16);
        D.KeyCap(FString::FromInt(I + 1), X + Size - 22, Y + Size - 22, 26);
        D.Tip(Key.IsEmpty() ? TEXT("Empty slot") : Title(Key), X, Y, Size, Size);
    }
    ButtonAt(TEXT("grid"), TEXT("launcher:apps"), TEXT("F8"), TEXT("Launch an app or manage open windows"), W - 343,
             H - 86, 53);
    ButtonAt(TEXT("camera"), TEXT("Camera"), TEXT(""), TEXT("Camera    C"), W - 279, H - 86, 53);
    ButtonAt(TEXT("radio"), TEXT("Radio"), TEXT(""), TEXT("Cove Radio"), W - 215, H - 86, 53);
    ButtonAt(TEXT("agent"), TEXT("Pip"), TEXT(""), TEXT("Codex    Ctrl + J"), W - 151, H - 86, 53);
    ButtonAt(TEXT("t3"), TEXT("launcher:open:t3"), TEXT(""), TEXT("T3 Code    Ctrl + T"), W - 87, H - 86, 53);
    D.Batch = false;
    if (!BoundSlots.IsEmpty()) DrawWindowShelf(D.Canvas);
    if (Flag(Settings, TEXT("watch"))) DrawWatchGlance(D.Canvas, Point(32., H - 135.) * D.Scale, D.Scale);
    if (Visor) DrawVisorTools(D.Canvas);
    if (!Hand.IsEmpty())
        D.Key(TEXT("Put away   ") + Title(Hand).Left(21), TEXT("hold:") + Hand, W * .5 - 133, H - (Visor ? 217 : 163),
              266, 40, true);

    const auto& Target = Hover.IsEmpty() || UiHover ? Nearby : Hover;
    const Prop* P = Props.Find(Target);
    Point At;
    if (P && !CarryDrag && PC->ProjectWorldLocationToScreen(P->Transform.GetLocation() + FVector(0, 0, P->Size.Z), At))
    {
        const FString Caption = Title(Target);
        const double Width = FMath::Min(260., D.Measure(Caption, 17) + 63);
        const double X = FMath::Clamp(At.X / D.Scale - Width * .5, 20., W - Width - 20.);
        const double Y = FMath::Clamp(At.Y / D.Scale - 58., 148., H - 260.);
        D.Hit(X, Y, Width, 40, TEXT("use:") + Target);
        D.Box(X, Y, Width, 40, Dim, 20);
        D.KeyCap(TEXT("E"), X + 7, Y + 7, 27, 26, Paper);
        D.Label(Caption, X + 43, Y + 20, 17, Paper, false, Width - 52);
    }
}
} // namespace Bay
