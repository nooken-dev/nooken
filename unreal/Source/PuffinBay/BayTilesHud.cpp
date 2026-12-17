#include "BayTiles.h"
#include "BayLauncher.h"
#include "BayUI.h"
#include "Engine/Canvas.h"
#include "Engine/Texture2D.h"

namespace Bay
{
namespace
{
using WM = FWindowManager;
const auto ShelfInk = Dye(TEXT("143b3c")), WindowInk = Dye(TEXT("192f35")), Resting = Dye(TEXT("354448")),
           Aqua = Dye(TEXT("9debd7")), Haze = Dye(TEXT("c4dcda")), OnHover = Dye(TEXT("396060"));

FString Caption(const Obj& Info, int Id, int Instance)
{
    FString Text = Str(Info, TEXT("title"));
    if (Text.IsEmpty()) Text = Str(Info, TEXT("exe"));
    if (Text.IsEmpty()) Text = FString::Printf(TEXT("Screen %d"), Id + 1);
    Text.ReplaceInline(TEXT("\n"), TEXT(" "));
    Text.ReplaceInline(TEXT("\r"), TEXT(" "));
    return Instance > 1 ? FString::Printf(TEXT("%d  \u00b7  %s"), Instance, *Text) : Text;
}

void WindowIcon(Painter& D, const WM::Pane& Pane, const Obj& Info, double X, double Y, double Size)
{
    // Reuse the installed app artwork already loaded by the launcher.
    // No shell queries or image uploads are performed in the HUD.
    auto* Texture = D.G.Launcher ? D.G.Launcher->Pictures.FindRef(Pane.AppId) : nullptr;
    if (Texture)
        D.Canvas->K2_DrawTexture(Texture, Point(X, Y) * D.Scale, Point(Size, Size) * D.Scale, {0., 0.}, {1., 1.},
                                 FLinearColor::White, BLEND_Translucent);
    else
        D.Badge(Str(Info, TEXT("badge"), D.G.LauncherBadge(Info)), X, Y, Size);
}

FString ShortLabel(const Painter& D, const FString& Text, double Width, double Size)
{
    if (Text.Len() * Size <= Width) return Text;
    // Let the painter fit near misses, including the original font's
    // narrower punctuation and spaces, before resorting to an ellipsis.
    const double Actual = D.Measure(Text, Size);
    if (Actual <= Width * 1.12) return Text;
    const int Count = FMath::Max(1, int(Text.Len() * FMath::Max(0., Width - Size) / Actual));
    return Text.Left(Count) + TEXT("\u2026");
}

FString DeskName(FIsland& G, const FString& Key)
{
    if (Key.IsEmpty()) return TEXT("Phone");
    return Str(Child(G.Projects, Key), TEXT("name"), G.Title(Key));
}

void DrawHeader(Painter& D, WM& M, int Slot, const Obj& Info, FBox2D Box)
{
    const auto A = Box.Min;
    const double Width = Box.GetSize().X;
    const double Scale = FMath::Min(1., Width / 276.);
    const double Mid = A.Y + WM::Title * .5;
    const bool Active = Slot == M.Front;
    const FString Id = FString::FromInt(Slot);
    const FString Label = Caption(Info, Slot, M.Panels[Slot].Instance);
    const auto Color = Active ? Tone::White : Haze;
    D.Box(A.X, A.Y, Width, WM::Title, Active ? WindowInk : Resting, 6);
    D.Box(A.X, A.Y + WM::Title - 7., Width, 7., Active ? WindowInk : Resting);
    double X = Box.Max.X - 3. * Scale;
    auto Tool = [&](const FString& Symbol, const FString& Op, const FString& Tip, bool Close = false) {
        const double Span = 30. * Scale;
        X -= Span;
        if (D.Hit(X, A.Y + 2., Span, WM::Title - 4., TEXT("wm:") + Op + TEXT(":") + Id))
        {
            D.Box(X, A.Y + 2., Span, WM::Title - 4., Close ? Tone::Coral : OnHover, 6);
            D.G.UiTip = Tip;
        }
        D.Glyph(Symbol, X + 7. * Scale, Mid - 8. * Scale, 16. * Scale, Color);
    };
    Tool(TEXT("close"), TEXT("release"),
         D.G.Wayland ? TEXT("Close window    Ctrl + Alt + W") : TEXT("Disconnect from Puffin Bay    Ctrl + Alt + W"),
         true);
    Tool(M.Max == Slot ? TEXT("collapse") : TEXT("full"), TEXT("max"),
         M.Max == Slot ? TEXT("Restore layout") : TEXT("Maximize"));
    Tool(TEXT("minus"), TEXT("min"), TEXT("Minimize to dock    Ctrl + Alt + M"));
    Tool(TEXT("visor"), TEXT("vr"), TEXT("View this screen on the island"));
    if (!D.G.Wayland && Width > 244.) Tool(TEXT("launch"), TEXT("pc"), TEXT("Show on the Windows desktop"));
    if (Width > 338.)
        Tool(M.Floating(Slot) ? TEXT("split") : TEXT("copy"), TEXT("free"),
             M.Floating(Slot) ? TEXT("Tile window") : TEXT("Float window    Ctrl + Alt + T"));
    if (D.Hit(A.X + 2., A.Y + 2., 30. * Scale, WM::Title - 4., TEXT("wm:windows")))
    {
        D.Box(A.X + 2., A.Y + 2., 30. * Scale, WM::Title - 4., OnHover, 6);
        D.G.UiTip = TEXT("Choose a window    F8");
    }
    WindowIcon(D, M.Panels[Slot], Info, A.X + 7. * Scale, Mid - 10. * Scale, 20. * Scale);
    const double Start = A.X + 36. * Scale, Available = X - Start - 5.;
    if (Available <= 12.) return;
    D.Label(ShortLabel(D, Label, Available, 14. * Scale), Start, Mid, 14. * Scale, Color, false, Available);
    if (D.Hit(Start, A.Y, Available, WM::Title, {})) D.G.UiTip = Label;
}

void DrawMenus(Painter& D, WM& M)
{
    using namespace Tone;
    if (M.Menu.IsEmpty()) return;
    D.Hit(0., 0., D.W, D.H, TEXT("wm:dismiss"));
    const bool Keys = M.Menu == TEXT("keys"), Pages = M.Menu == TEXT("pages");
    TArray<FString> Desks;
    if (!Keys && !Pages)
    {
        for (int I : M.Order)
            Desks.AddUnique(M.Panels[I].Owner);
        Desks.AddUnique(M.Owner);
    }
    const double W = Keys ? 650. : Pages ? 394. : 350.;
    const double H = Keys ? 476. : Pages ? 226. : 82. + 48. * Desks.Num();
    const double X = (D.W - W) * .5, Y = FMath::Max(8., D.H - 78. - H);
    D.Shadow(X, Y, W, H, 22, 8);
    D.Box(X, Y, W, H, Paper, 22);
    D.Hit(X, Y, W, H, TEXT("wm:stay"));
    D.Label(Keys    ? TEXT("Desktop shortcuts")
            : Pages ? TEXT("Workspaces")
                    : TEXT("Switch computer"),
            X + 22., Y + 33., 22., Dark);
    D.Round(TEXT("close"), TEXT("wm:dismiss"), X + W - 48., Y + 15., 32.);
    if (Keys)
    {
        D.Label(TEXT("Hold Ctrl + left Alt"), X + W - 158., Y + 33., 16., Pine, true, 176.);
        const TCHAR* Combos[] = {
            TEXT("Space"), TEXT("F8"),        TEXT("Arrows"),    TEXT("Shift + arrows"),  TEXT("L"),
            TEXT("T"),     TEXT("J"),         TEXT("-  /  +"),   TEXT("Shift + -  /  +"), TEXT("F"),
            TEXT("M"),     TEXT("W  /  Q"),   TEXT("1 to 0"),    TEXT("Shift + 1 to 0"),  TEXT("[  /  ]"),
            TEXT("P"),     TEXT("Shift + B"), TEXT("Shift + N"), TEXT("Shift + F"),       TEXT("Shift + Q")};
        const TCHAR* Labels[] = {TEXT("Open apps"),
                                 TEXT("Choose window\u00b9"),
                                 TEXT("Focus pane"),
                                 TEXT("Swap panes"),
                                 TEXT("Cycle layouts"),
                                 TEXT("Float pane"),
                                 TEXT("Flip split"),
                                 TEXT("Resize width"),
                                 TEXT("Resize height"),
                                 TEXT("Full screen"),
                                 TEXT("Minimize"),
                                 D.G.Wayland ? TEXT("Close window") : TEXT("Disconnect"),
                                 TEXT("Switch workspace"),
                                 TEXT("Move to workspace"),
                                 TEXT("Cycle apps"),
                                 TEXT("Focus mode"),
                                 TEXT("Browser"),
                                 D.G.Wayland ? TEXT("Mousepad") : TEXT("Notepad"),
                                 D.G.Wayland ? TEXT("Files") : TEXT("File Explorer"),
                                 TEXT("Calculator")};
        for (int I = 0; I < UE_ARRAY_COUNT(Combos); ++I)
        {
            const double L = X + 20. + (I / 10) * 307., T = Y + 65. + (I % 10) * 35.;
            D.KeyCap(Combos[I], L, T, 114., 26., I == 1 ? Sea : Mint);
            D.Label(Labels[I], L + 125., T + 13., 16., Ink, false, 166.);
        }
        D.Label(TEXT("\u00b9 F8 works on its own. Esc closes a menu or returns to the island."), X + 24., Y + 443., 15.,
                Soft, false, W - 48., false);
    }
    else if (Pages)
    {
        for (int I = 1; I <= 10; ++I)
        {
            const double L = X + 20. + ((I - 1) % 5) * 72., T = Y + 66. + ((I - 1) / 5) * 53.;
            const bool Current = M.Current().Number == I;
            D.Key(FString::FromInt(I), TEXT("wm:page:") + FString::FromInt(I), L, T, 64., 46., Current);
            for (int Id : M.Order)
            {
                auto& P = M.Panels[Id];
                if (P.Owner == M.Owner && P.Page == I)
                {
                    D.Box(L + 26., T + 37., 12., 3., Current ? Sun : Pine, 2);
                    break;
                }
            }
        }
        D.Label(TEXT("Ctrl + Alt + Shift + number moves this window"), X + W * .5, Y + 194., 15., Soft, true, W - 36.,
                false);
    }
    else
    {
        for (int I = 0; I < Desks.Num(); ++I)
            D.Key(DeskName(D.G, Desks[I]), TEXT("wm:computer:") + Desks[I], X + 16., Y + 62. + 48. * I, W - 32., 42.,
                  M.Owner == Desks[I]);
    }
}
} // namespace

void FIsland::DrawWindowShelf(UCanvas* Canvas)
{
    if (!PaneManager || PaneManager->Order.IsEmpty()) return;
    auto& M = *PaneManager;
    const bool Desk = Focused >= 0;
    if (Desk && M.Full >= 0 && M.Menu.IsEmpty()) return;
    const auto Tasks = M.Tasks();
    const double Scale = Desk ? M.Scale() : FMath::Max(.1, FMath::Min(Canvas->SizeX / 1600., Canvas->SizeY / 960.));
    const double Limit = Desk ? Canvas->SizeX / Scale - 20. : 720.;
    const bool Meter = Desk && Flag(Settings, TEXT("watch"));
    const bool Compact = !Desk || Tasks.Num() > 5 || Limit < 1240. + Tasks.Num() * 46.;
    const bool Tiny = Desk && Limit < 920. + Tasks.Num() * 46.;
    const bool SmallWatch = Compact || Limit < 1370. + Tasks.Num() * 118.;
    const double WatchWidth = !Meter ? 0. : SmallWatch ? 42. : 213.;
    const double Computer = Tiny ? 40. : Desk ? 185. : 174.;
    const double ActionW = Tiny || !Desk ? 40. : 82.;
    const double FocusW = Compact ? 40. : 95., BackW = Tiny ? 40. : 92.;
    const double Modes[] = {Compact ? 40. : 106., Compact ? 40. : 80., Compact ? 40. : 100.};
    const double Base =
        16. + Computer + 6. + (Desk ? 46. : 0.) + (Tasks.IsEmpty() ? 0. : 13.) + 13. + 46. + 2. * (ActionW + 6.) - 6.;
    const double Tools = Desk ? 26. + Modes[0] + Modes[1] + Modes[2] + 18. + (Meter ? WatchWidth + 6. : 0.) + FocusW +
                                    6. + 46. + BackW + 6.
                              : 0.;
    const double PerTask = FMath::Clamp(FMath::FloorToDouble((Limit - Base - Tools) / FMath::Max(1, Tasks.Num())) - 6.,
                                        40., Desk ? 164. : 122.);
    const double Width = Base + Tools + (PerTask + 6.) * Tasks.Num();
    const double S = Scale * FMath::Min(1., Limit / Width);
    Painter D(*this, Canvas, S);
    const double L = FMath::FloorToDouble((D.W - Width) * .5), T = Desk ? D.H - 64. : 30. * Scale / S;
    D.Shadow(L, T, Width, 54., 22, 7);
    D.Box(L, T, Width, 54., ShelfInk, 22);
    D.Hit(L, T, Width, 54., TEXT("wm:dismiss"));
    const double Y = T + 7.;
    double X = L + 8.;
    auto Line = [&]() {
        D.Box(X + 3., Y + 7., 1., 26., OnHover);
        X += 13.;
    };
    auto Key = [&](const FString& Symbol, const FString& Name, const FString& Op, const FString& Tip, double W = 40.,
                   int SelectedColor = 0) {
        const bool Hot = D.Hit(X, Y, W, 40., TEXT("wm:") + Op);
        const bool Label = W > 60. && !Name.IsEmpty();
        if (Hot) UiTip = Tip;
        if (Hot || SelectedColor)
            D.Box(X, Y, W, 40.,
                  Hot                  ? Tone::Sun
                  : SelectedColor == 1 ? Tone::Paper
                  : SelectedColor == 2 ? Aqua
                                       : Tone::Sun,
                  14);
        const auto Ink = SelectedColor || Hot ? ShelfInk : Tone::White;
        if (!Symbol.IsEmpty()) D.Glyph(Symbol, X + (Label ? 10. : W * .5 - 10.), Y + 10., 20., Ink);
        if (Symbol.IsEmpty())
            D.Label(Name, X + W * .5, Y + 20., 17., Ink, true, W - 8.);
        else if (Label)
            D.Label(Name, X + 36., Y + 20., 16., Ink, false, W - 44.);
        X += W + 6.;
    };
    const FString Identity = DeskName(*this, M.Owner);
    const bool MenuHot = D.Hit(X, Y, Computer, 40., TEXT("wm:computers"));
    if (MenuHot)
    {
        UiTip = TEXT("Switch computer    ") + Identity;
        D.Box(X, Y, Computer, 40., OnHover, 14);
    }
    D.Glyph(M.Owner.IsEmpty() ? TEXT("phone") : TEXT("laptop"), X + 10., Y + 10., 20., Aqua);
    if (Computer > 60.)
    {
        D.Label(ShortLabel(D, Identity, Computer - 70., 16.), X + 38., Y + 20., 16., Tone::White, false,
                Computer - 68.);
        D.Glyph(Desk ? TEXT("up") : TEXT("down"), X + Computer - 24., Y + 13., 14., Aqua);
    }
    X += Computer + 6.;
    if (Desk) Key({}, FString::FromInt(M.Current().Number), TEXT("pages"), TEXT("Workspaces    Ctrl + Alt + 1 to 0"));
    if (!Tasks.IsEmpty()) Line();
    for (int Slot : Tasks)
    {
        const auto& P = M.Panels[Slot];
        const auto* View = ScreenViews.Find(Slot);
        const Obj Info = View ? View->Info : nullptr;
        const FString Id = FString::FromInt(Slot);
        const FString Label = Caption(Info, Slot, P.Instance);
        const bool SelectedTask = Desk && M.Front == Slot;
        const bool Hot = D.Hit(X, Y, PerTask, 40., TEXT("wm:task:") + Id);
        const bool Other = P.Page != M.Current().Number;
        if (Hot)
            UiTip = Label + FString::Printf(TEXT("    \u00b7    Workspace %d"), P.Page) +
                    (P.Hidden ? TEXT("    \u00b7    Minimized") : TEXT(""));
        D.Box(X, Y, PerTask, 40., Hot ? Tone::Sun : SelectedTask ? Aqua : OnHover, 14);
        const auto Ink = Hot || SelectedTask ? ShelfInk : P.Hidden || Other ? Haze : Tone::White;
        WindowIcon(D, P, Info, X + (PerTask < 66. ? PerTask * .5 - 11. : 9.), Y + 9., 22.);
        if (PerTask >= 66.)
            D.Label(ShortLabel(D, Label, PerTask - 46., 15.), X + 37., Y + 20., 15., Ink, false, PerTask - 45.);
        else if (P.Instance > 1)
        {
            D.Box(X + PerTask - 16., Y + 23., 16., 16., Tone::Sun, 8);
            D.Label(FString::FromInt(P.Instance), X + PerTask - 8., Y + 31., 12., ShelfInk, true, 14.);
        }
        if (P.Hidden) D.Box(X + PerTask * .5 - 7., Y + 35., 14., 2., Ink, 1);
        if (Other)
        {
            D.Box(X + PerTask - 14., Y - 3., 17., 17., Tone::Paper, 8);
            D.Label(FString::FromInt(P.Page), X + PerTask - 5.5, Y + 5.5, 12., ShelfInk, true);
        }
        X += PerTask + 6.;
    }
    Line();
    Key(TEXT("grid"), {}, TEXT("apps"), TEXT("Open apps    Ctrl + Alt + Space"));
    Key(TEXT("plus"), TEXT("New"), TEXT("add"), TEXT("Add a window"), ActionW, 2);
    Key(TEXT("find"), TEXT("Find"), TEXT("windows"), TEXT("Find a running window    F8"), ActionW);
    if (Desk)
    {
        Line();
        const auto Layout = M.Current().Layout;
        Key(TEXT("dwindle"), TEXT("Dwindle"), TEXT("layout:dwindle"), TEXT("Dwindle    Split the focused pane"),
            Modes[0], Layout == WM::Mode::Dwindle);
        Key(TEXT("split"), TEXT("Tiled"), TEXT("layout:tiled"), TEXT("Tiled    Balanced grid"), Modes[1],
            Layout == WM::Mode::Tiled);
        Key(TEXT("copy"), TEXT("Floating"), TEXT("layout:floating"), TEXT("Floating    Move and resize freely"),
            Modes[2], Layout == WM::Mode::Floating);
        Line();
        if (Meter)
        {
            DrawWatchGlance(Canvas, Point(X, Y) * S, S, SmallWatch ? 2 : 1);
            X += WatchWidth + 6.;
        }
        Key(TEXT("moon"), TEXT("Focus"), TEXT("quiet"),
            M.Quiet ? TEXT("Resume island and game audio") : TEXT("Pause island and game audio"), FocusW,
            M.Quiet ? 3 : 0);
        Key(TEXT("keyboard"), {}, TEXT("keys"), TEXT("Keyboard shortcuts    Ctrl + Alt + /"));
        Key(TEXT("island"), TEXT("Island"), TEXT("exit"), TEXT("Return to the island    Esc"), BackW);
        if (!M.Menu.IsEmpty())
        {
            Painter Menu(*this, Canvas, FMath::Max(.1, FMath::Min3(S, Canvas->SizeX / 680., Canvas->SizeY / 650.)));
            UiTip.Reset();
            DrawMenus(Menu, M);
        }
    }
}

bool FIsland::DrawFlat(UCanvas* Canvas)
{
    auto& M = WindowManager();
    Painter D(*this, Canvas, 1.);
    const Point Extent(D.W, D.H);
    if (Extent != M.Viewport) M.Settle = Elapsed + .12;
    M.Reflow(Extent);
    D.Box(0., 0., D.W, D.H, FLinearColor(.004f, .017f, .022f, M.Quiet ? .96f : .44f));
    const auto& Grab = M.Capture;
    for (const auto& Split : M.Dividers)
    {
        const bool Hot = Split.Bar.IsInside(Mouse);
        Point Span(Split.Axis == 0 ? 4. : 48., Split.Axis == 0 ? 48. : 4.);
        Span = Span.ComponentMin(Split.Bar.GetSize());
        const Point AtPos = Split.Bar.GetCenter() - Span * .5;
        D.Box(AtPos.X, AtPos.Y, Span.X, Span.Y, Hot ? Tone::Sun : Haze, 2);
        if (Hot) UiTip = TEXT("Drag to resize panes");
    }
    if (M.Visible.IsEmpty())
    {
        const double Scale = FMath::Max(.1, FMath::Min3(M.Scale(), D.W / 500., D.H / 420.));
        Painter E(*this, Canvas, Scale);
        const double X = E.W * .5, Y = E.H * .5 - 20.;
        E.Shadow(X - 206., Y - 92., 412., 184., 24);
        E.Box(X - 206., Y - 92., 412., 184., Tone::Paper, 24);
        E.Glyph(TEXT("grid"), X - 17., Y - 71., 34.);
        E.Label(FString::Printf(TEXT("Workspace %d"), M.Current().Number), X, Y - 12., 23., Tone::Dark, true);
        E.Key(TEXT("New window"), TEXT("wm:add"), X - 180., Y + 20., 174.);
        E.Key(TEXT("Open apps"), TEXT("wm:apps"), X + 6., Y + 20., 174., 44., true);
    }
    for (int Slot : M.Visible)
    {
        const auto* View = ScreenViews.Find(Slot);
        auto* Image = Frames.FindRef(Slot);
        auto Frame = M.Panels[Slot].Frame;
        const bool Full = M.Full == Slot;
        const bool SelectedPane = M.Front == Slot;
        if (Grab.Slot == Slot && Grab.Kind == WM::Grab::Move)
            Frame = M.Move(Grab.Original, Point::ZeroVector, Mouse - Grab.Origin);
        const Point A = Frame.Min, Size = Frame.GetSize();
        if (Frame.IsInsideOrOn(Mouse)) UiTip.Reset();
        D.Hit(A.X, A.Y, Size.X, Size.Y, TEXT("wm:body"));
        if (!Full)
        {
            D.Shadow(A.X, A.Y, Size.X, Size.Y, 7, 6);
            if (SelectedPane) D.Box(A.X - 2., A.Y - 2., Size.X + 4., Size.Y + 4., Aqua, 8);
        }
        D.Box(A.X, A.Y, Size.X, Size.Y, WindowInk, Full ? 0 : 6);
        if (Image)
        {
            const auto Pic = WM::Picture(Frame, {Image->GetSizeX(), Image->GetSizeY()}, Full);
            const bool Cutout = Testing && View && Flag(View->Info, TEXT("cutout"));
            if (Cutout) D.Box(Pic.Min.X, Pic.Min.Y, Pic.GetSize().X, Pic.GetSize().Y, Tone::Paper);
            Canvas->K2_DrawTexture(Image, Pic.Min, Pic.GetSize(), {0., 0.}, {1., 1.}, FLinearColor::White,
                                   Cutout ? BLEND_Translucent : BLEND_Opaque);
        }
        if (!Full)
        {
            DrawHeader(D, M, Slot, View ? View->Info : Obj(), Frame);
            if (M.Floating(Slot) && M.Max < 0)
                for (double Length : {5., 10.})
                    Canvas->K2_DrawLine(Frame.Max + Point(4. - Length, 4.), Frame.Max + Point(4., 4. - Length), 2.f,
                                        Aqua);
        }
        const FString Status = Str(View ? View->Info : Obj(), TEXT("state"));
        FString Notice;
        if (!Image)
            Notice = TEXT("Connecting\u2026");
        else if (Status == TEXT("paused") || Status == TEXT("minimized"))
            Notice = TEXT("Restore the app on Windows");
        else if (SelectedPane && View && !View->Active)
            Notice = View->ResizePending ? TEXT("Resizing\u2026") : TEXT("Click to resume input");
        if (!Notice.IsEmpty())
        {
            const double W = FMath::Min(Size.X - 16., D.Measure(Notice, 14.) + 30.);
            const Point AtPos = Frame.GetCenter() - Point(W * .5, 0.);
            D.Box(AtPos.X, AtPos.Y, W, 32., ShelfInk, 14);
            D.Label(Notice, AtPos.X + W * .5, AtPos.Y + 16., 14., Tone::Paper, true, W - 12.);
        }
    }
    if (Grab.Kind != WM::Grab::None)
    {
        auto PreviewBox = Grab.Preview;
        if (Grab.Kind == WM::Grab::Swap)
            PreviewBox = Grab.Target >= 0 ? M.Panels[Grab.Target].Frame : FBox2D(ForceInit);
        if (PreviewBox.bIsValid)
        {
            D.Box(PreviewBox.Min.X, PreviewBox.Min.Y, PreviewBox.GetSize().X, PreviewBox.GetSize().Y,
                  FLinearColor(.1f, .85f, .65f, .12f), 6);
            Canvas->K2_DrawBox(PreviewBox.Min, PreviewBox.GetSize(), 2.f, Aqua);
            if (Grab.Kind == WM::Grab::Resize)
            {
                const auto AtPos = PreviewBox.GetCenter();
                D.Box(AtPos.X - 72., AtPos.Y - 16., 144., 32., WindowInk, 13);
                D.Label(FString::Printf(TEXT("%d \u00d7 %d"), int(PreviewBox.GetSize().X),
                                        int(PreviewBox.GetSize().Y - WM::Title)),
                        AtPos.X, AtPos.Y, 15., Tone::Paper, true);
            }
        }
    }
    DrawWindowShelf(Canvas);
    if (Wrist.Dock)
    {
        UiTip.Reset();
        DrawWatch(Canvas);
    }
    return true;
}
} // namespace Bay
