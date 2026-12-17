#include "Island.h"
#include "CanvasItem.h"
#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Font.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"
#include "Misc/App.h"

namespace Bay
{
namespace
{
constexpr double TitleHeight = 30.;
const Point WindowMargin(10., 10.);

FIntRect VisibleRegion(FIntPoint Full, const Obj& Info)
{
    if (Flag(Info, TEXT("calculator")))
    {
        const int Caption = FMath::RoundToInt32(32. * FMath::Clamp(Num(Info, TEXT("dpi"), 96.), 48., 768.) / 96.);
        if (Full.X >= 120 && Full.Y > Caption + 100) return {3, Caption, Full.X - 3, Full.Y - 3};
    }
    return {FIntPoint::ZeroValue, Full};
}

Point Integral(Point P)
{
    return Point(FMath::RoundToDouble(P.X), FMath::RoundToDouble(P.Y));
}

// Canvas drawing and client input share the same rounded physical pixel rect.
struct FFlatRect
{
    Point Room;
    FBox2D Bounds, Picture;
    FFlatRect(Point Viewport, FIntPoint Size, Point Position)
    {
        Room = (Viewport - 2. * WindowMargin).ComponentMax(Point(1., TitleHeight + 1.));
        const double Ratio = FMath::Min3(1., Room.X / Size.X, (Room.Y - TitleHeight) / Size.Y);
        const Point Pixels = Integral(Point(Size.X, Size.Y) * Ratio).ComponentMax(Point(1., 1.));
        const Point Frame(FMath::Min(Room.X, FMath::Max(184., Pixels.X)), Pixels.Y + TitleHeight);
        if (Position.X < 0.) Position = WindowMargin + (Room - Frame) * .5;
        Position = Integral(Position).ComponentMin(WindowMargin + Room - Frame).ComponentMax(WindowMargin);
        Bounds = FBox2D(Position, Position + Frame);
        const Point Origin = Position + Point(FMath::FloorToDouble((Frame.X - Pixels.X) * .5), TitleHeight);
        Picture = FBox2D(Origin, Origin + Pixels);
    }
    FIntPoint Pixel(Point P, FIntPoint Size, bool Held) const
    {
        const Point UV = (P - Picture.Min) / Picture.GetSize();
        if (!Held && (UV.X < 0. || UV.Y < 0. || UV.X >= 1. || UV.Y >= 1.)) return {-1, -1};
        return {FMath::Clamp(FMath::FloorToInt32(UV.X * Size.X), 0, Size.X - 1),
                FMath::Clamp(FMath::FloorToInt32(UV.Y * Size.Y), 0, Size.Y - 1)};
    }
    Point Grip(Point P) const
    {
        if (!Bounds.ExpandBy(8.).IsInside(P)) return Point::ZeroVector;
        Point Edge(P.X < Bounds.Min.X    ? -1.
                   : P.X >= Bounds.Max.X ? 1.
                                         : 0.,
                   P.Y < Bounds.Min.Y + 3. ? -1.
                   : P.Y >= Bounds.Max.Y   ? 1.
                                           : 0.);
        if (Edge.Y != 0. && FMath::Min(P.X - Bounds.Min.X, Bounds.Max.X - P.X) < 16.)
            Edge.X = P.X < Bounds.GetCenter().X ? -1. : 1.;
        if (Edge.X != 0. && FMath::Min(P.Y - Bounds.Min.Y, Bounds.Max.Y - P.Y) < 16.)
            Edge.Y = P.Y < Bounds.GetCenter().Y ? -1. : 1.;
        return Edge;
    }
    FBox2D Move(const FBox2D& Original, Point Edge, Point Delta) const
    {
        const Point End = Room + WindowMargin;
        if (Edge.IsZero())
        {
            const Point A = (Original.Min + Delta).ComponentMax(WindowMargin).ComponentMin(End - Original.GetSize());
            return {A, A + Original.GetSize()};
        }
        const Point Minimum = Point(160., 90. + TitleHeight).ComponentMin(Original.GetSize());
        const Point First = (Original.Min - Edge.ComponentMin(Point::ZeroVector) * Delta)
                                .ComponentMax(WindowMargin)
                                .ComponentMin(Original.Max - Minimum);
        const Point Last = (Original.Max + Edge.ComponentMax(Point::ZeroVector) * Delta)
                               .ComponentMin(End)
                               .ComponentMax(First + Minimum);
        return {First, Last};
    }
};

FIntPoint TargetSize(Point Frame, FIntPoint Full, FIntPoint Size)
{
    return {FMath::Clamp(int(Frame.X) + Full.X - Size.X, 64, 8192),
            FMath::Clamp(int(Frame.Y - TitleHeight) + Full.Y - Size.Y, 64, 4320)};
}
} // namespace

FIntRect FIsland::ScreenRegion(int Slot, FIntPoint Size)
{
    auto& View = ScreenViews.FindOrAdd(Slot);
    const FIntRect Region = VisibleRegion(Size, View.Info);
    if (View.Full != Size)
    {
        View.Drag = false;
        View.ResizePending = false;
    }
    View.Full = Size;
    View.Offset = Region.Min;
    return Region;
}

bool FIsland::CancelFlatDrag()
{
    auto* View = ScreenViews.Find(Focused);
    if (!View || !View->Drag) return false;
    View->Drag = false;
    return true;
}

void FIsland::ResizeFlat(FScreenView& View, Point Position, FIntPoint Pixels)
{
    if (Testing || Focused < 0 || !Flag(View.Info, TEXT("resizable"))) return;
    if (Pixels != View.Full)
    {
        const Obj Result =
            Command(TEXT("desktop"), TEXT("resize"), FString::Printf(TEXT("%dx%d"), Pixels.X, Pixels.Y), Focused);
        if (!Flag(Result, TEXT("requested")))
        {
            View.RestorePixels = FIntPoint::ZeroValue;
            return;
        }
        // A client can enforce a different minimum. Wait for a real frame
        // before allowing input to use the new dimensions.
        const bool WasActive = View.Active;
        Command(TEXT("desktop"), TEXT("blur"));
        View.ResetInput();
        View.ResizePending = true;
        View.Resume = WasActive;
        View.Deadline = Elapsed + 1.8;
    }
    View.At = Position;
}

void FIsland::ToggleFlatSize()
{
    auto* View = ScreenViews.Find(Focused);
    auto* Texture = Frames.FindRef(Focused);
    if (!View || !Texture || View->ResizePending || !Flag(View->Info, TEXT("resizable"))) return;
    if (View->RestorePixels.X > 0)
    {
        const FIntPoint Previous = View->RestorePixels;
        View->RestorePixels = FIntPoint::ZeroValue;
        ResizeFlat(*View, View->RestoreAt, Previous);
        return;
    }
    int W = 0, H = 0;
    PC->GetViewportSize(W, H);
    const FIntPoint Size(Texture->GetSizeX(), Texture->GetSizeY());
    const FFlatRect Layout({double(W), double(H)}, Size, View->At);
    View->RestoreAt = Layout.Bounds.Min;
    View->RestorePixels = View->Full;
    ResizeFlat(*View, WindowMargin, TargetSize(Layout.Room, View->Full, Size));
}

bool FIsland::FlatInput(Point Viewport, FIntPoint Size, FIntPoint& Pixel, bool Pointing)
{
    auto& View = ScreenViews.FindChecked(Focused);
    const FFlatRect Layout(Viewport, Size, View.At);
    const bool Resize = Flag(View.Info, TEXT("resizable")) && !View.ResizePending;
    const bool Press = PC->WasInputKeyJustPressed(EKeys::LeftMouseButton);
    if (View.Drag)
    {
        const bool Release = PC->WasInputKeyJustReleased(EKeys::LeftMouseButton);
        if (!FApp::HasFocus() || !Pointing || (!Release && !PC->IsInputKeyDown(EKeys::LeftMouseButton)))
            return CancelFlatDrag();
        View.Preview = Layout.Move(View.Original, View.Edge, Integral(Mouse - View.Start));
        if (Release)
        {
            View.Drag = false;
            if (View.Edge.IsZero())
                View.At = View.Preview.Min;
            else if (View.Preview.GetSize() != View.Original.GetSize())
            {
                View.RestorePixels = FIntPoint::ZeroValue;
                ResizeFlat(View, View.Preview.Min, TargetSize(View.Preview.GetSize(), View.Full, Size));
            }
        }
        return true;
    }
    if (Pointing && Press && !View.Held)
    {
        const Point Edge = Resize ? Layout.Grip(Mouse) : Point::ZeroVector;
        const bool OnTitle = Layout.Bounds.IsInside(Mouse) && Mouse.Y < Layout.Picture.Min.Y;
        if (OnTitle && Resize && View.Tap >= 0. && Elapsed - View.Tap < .45 &&
            (Mouse - View.LastTap).SizeSquared() < 25.)
        {
            View.Tap = -1.;
            ScreenAction(TEXT("maximize"), {});
            return true;
        }
        if (OnTitle || !Edge.IsZero())
        {
            View.Tap = OnTitle ? Elapsed : -1.;
            View.Start = View.LastTap = Mouse;
            View.Edge = Edge;
            View.Original = View.Preview = Layout.Bounds;
            View.Drag = true;
            return true;
        }
    }
    Pixel = Layout.Pixel(Mouse, Size, View.Held != 0);
    return Pointing && Pixel.X < 0 && Press && Layout.Bounds.IsInside(Mouse);
}

bool FIsland::DrawFlat(UCanvas* Canvas)
{
    const auto* View = ScreenViews.Find(Focused);
    auto* Texture = Frames.FindRef(Focused);
    if (!View || !Texture) return false;
    const FIntPoint Size(Texture->GetSizeX(), Texture->GetSizeY());
    const Point Viewport(Canvas->SizeX, Canvas->SizeY);
    const FFlatRect Layout(Viewport, Size, View->Drag && View->Edge.IsZero() ? View->Preview.Min : View->At);
    const Point A = Layout.Bounds.Min, B = Layout.Bounds.Max;
    const auto Ink = Dye(TEXT("192f35")), Paper = Dye(TEXT("f5faf5")), Mint = Dye(TEXT("9debd7"));
    auto Fill = [&](Point P, Point Extent, FLinearColor Color) {
        Canvas->K2_DrawTexture(nullptr, P, Extent, {0., 0.}, {1., 1.}, Color);
    };
    auto Label = [&](const FString& Text, Point P, FLinearColor Color, bool Center = true) {
        const FSlateFontInfo Font(GEngine->GetMediumFont(), 11, TEXT("Bold"));
        FCanvasTextStringViewItem Glyphs(P, FStringView(Text), Font, Color);
        Glyphs.bCentreX = Center;
        Glyphs.bCentreY = true;
        Canvas->DrawItem(Glyphs);
    };
    auto Tool = [&](double X, double Width, const FString& Text, const FString& Op) {
        const FBox2D Bounds({X, A.Y + 3.}, {X + Width, A.Y + TitleHeight - 2.});
        Buttons.Add({Bounds, TEXT("app:") + Op});
        if (Bounds.IsInside(Mouse))
            Fill(Bounds.Min, Bounds.GetSize(), Op == TEXT("release") ? Dye(TEXT("b94544")) : Dye(TEXT("396060")));
        Label(Text, Bounds.GetCenter(), Mint);
    };
    Fill(A + Point(0., 4.), B - A, FLinearColor(0.f, 0.f, 0.f, .28f));
    Fill(A, B - A, Ink);
    Canvas->K2_DrawTexture(Texture, Layout.Picture.Min, Layout.Picture.GetSize(), {0., 0.}, {1., 1.},
                           FLinearColor::White);
    const bool Resize = Flag(View->Info, TEXT("resizable")) && !View->ResizePending;
    Tool(A.X + 3., 30., TEXT("F8"), TEXT("windows"));
    Tool(B.X - 29., 26., TEXT("X"), TEXT("release"));
    Tool(B.X - 64., 35., Flag(Settings, TEXT("visor")) ? TEXT("3D") : TEXT("VR"), TEXT("spatial"));
    Tool(B.X - 110., 46., TEXT("PC"), TEXT("handover"));
    if (Resize)
    {
        Tool(B.X - 140., 30., View->RestorePixels.X > 0 ? TEXT("-") : TEXT("+"), TEXT("maximize"));
        for (double Length : {5., 10.})
            Canvas->K2_DrawLine(B + Point(4. - Length, 4.), B + Point(4., 4. - Length), 2.f, Mint);
    }
    const int Limit = int((B.X - A.X - (Resize ? 180. : 150.)) / 10.);
    if (Limit > 0)
    {
        const FString Caption = Str(View->Info, TEXT("title"), Str(View->Info, TEXT("exe")));
        Label(Caption.Left(Limit), A + Point(37., 15.), Paper, false);
    }
    auto Chip = [&](const FString& Text, Point Center) {
        const Point Half(Text.Len() * 4.6 + 15., 16.);
        Fill(Center - Half, Half * 2., Ink);
        Label(Text, Center, Paper);
    };
    if (View->Drag && !View->Edge.IsZero())
    {
        Canvas->K2_DrawBox(View->Preview.Min, View->Preview.GetSize(), 2.f, Mint);
        const auto Target = TargetSize(View->Preview.GetSize(), View->Full, Size);
        Chip(FString::Printf(TEXT("%d x %d"), Target.X, Target.Y), View->Preview.GetCenter());
    }
    else if (!View->Active)
    {
        const auto Status = Str(View->Info, TEXT("state"));
        Chip(View->ResizePending                                       ? TEXT("Resizing...")
             : Status == TEXT("paused") || Status == TEXT("minimized") ? TEXT("Restore this window on Windows")
                                                                       : TEXT("Click to resume input"),
             Layout.Picture.GetCenter());
    }
    if (Stats)
        Chip(FString::Printf(TEXT("%.0f FPS    Screen %d    %d x %d    %s    %.0f drops"), FPS, Focused + 1, Size.X,
                             Size.Y, *Str(View->Info, TEXT("path")), Num(View->Info, TEXT("dropped"))),
             {Viewport.X * .5, Viewport.Y - 28.});
    if (!Message.IsEmpty() && Elapsed < ToastTime)
        Chip(Message.Left(95), {Viewport.X * .5, Viewport.Y - (Stats ? 68. : 28.)});
    return true;
}

bool FIsland::VerifyFlat() const
{
    const FIntPoint Size(800, 600);
    const FFlatRect Layout({1280., 900.}, Size, {-1., -1.});
    if (Layout.Bounds.Min != Point(240., 135.) || Layout.Picture.GetSize() != Point(800., 600.) ||
        Layout.Pixel(Layout.Picture.Min, Size, false) != FIntPoint::ZeroValue ||
        Layout.Pixel(Layout.Picture.Max, Size, false).X != -1 ||
        Layout.Pixel(Layout.Picture.Max, Size, true) != FIntPoint(799, 599) ||
        !Layout.Grip(Layout.Picture.Min).IsZero() || Layout.Grip(Layout.Bounds.Max + Point(3., 3.)) != Point(1., 1.))
        return false;
    const auto Stretch = Layout.Move(Layout.Bounds, {-1., -1.}, {-48., -60.});
    if (Stretch.Max != Layout.Bounds.Max || Stretch.Min != Point(192., 75.)) return false;
    const auto Shift = Layout.Move(Layout.Bounds, Point::ZeroVector, {-900., -900.});
    if (Shift.Min != WindowMargin || Shift.GetSize() != Layout.Bounds.GetSize()) return false;
    const FFlatRect Small({420., 350.}, Size, Shift.Max);
    if (Small.Picture.GetSize() != Point(400., 300.) ||
        Small.Pixel(Small.Picture.GetCenter(), Size, false) != FIntPoint(400, 300))
        return false;
    const auto Calc = Json({{TEXT("calculator"), true}, {TEXT("dpi"), 144}});
    const auto Crop = VisibleRegion(Size, Calc);
    return Crop.Min == FIntPoint(3, 48) && Crop.Max == FIntPoint(797, 597) &&
           TargetSize({794., 579.}, Size, Crop.Size()) == Size && VisibleRegion(Size, Json()).Size() == Size;
}
} // namespace Bay
