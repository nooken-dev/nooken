#include "BayUI.h"
#include "CanvasItem.h"
#include "CanvasTypes.h"
#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Font.h"
#include "Engine/Texture2D.h"
#include "Fonts/FontMeasure.h"
#include "Framework/Application/SlateApplication.h"
#include "Rendering/SlateRenderer.h"

namespace Bay
{
namespace
{
FSlateFontInfo Typeface(double Size, bool Bold)
{
    // Slate expects point sizes at 96 DPI. Both instances use the game's original Nunito face.
    static const auto Body =
        MakeShared<FCompositeFont>(FName(TEXT("Bold")), FPaths::ProjectContentDir() / TEXT("Interface/Nunito700.ttf"),
                                   EFontHinting::AutoLight, EFontLoadingPolicy::LazyLoad);
    static const auto Heading =
        MakeShared<FCompositeFont>(FName(TEXT("Black")), FPaths::ProjectContentDir() / TEXT("Interface/Nunito900.ttf"),
                                   EFontHinting::AutoLight, EFontLoadingPolicy::LazyLoad);
    return FSlateFontInfo(Bold ? Heading : Body, FMath::Max(5.f, float(Size * .75)));
}

// A shared nine-slice mask gives every rounded rectangle the same corner radius
// on all four sides. Resizing a window never allocates a texture for each size.
void Plate(Painter& D, double X, double Y, double Width, double Height, FLinearColor Color, double Radius, bool Shadow)
{
    if (Width <= 0 || Height <= 0 || Color.A <= 0.f) return;
    auto* C = D.Canvas;
    const double S = D.Scale;
    if (D.Batch) C->Canvas->PushDepthSortKey(Shadow ? 60 : D.Keycap ? 7 : 40);
    if (Radius <= 0)
    {
        C->K2_DrawTexture(nullptr, Point(X, Y) * S, Point(Width, Height) * S, Point(0, 0), Point(1, 1), Color);
    }
    else
    {
        const uint32 Key = Shadow ? 2 : 1;
        UTexture2D*& Shape = D.G.HudMasks.FindOrAdd(Key);
        constexpr int Edge = 64, Span = Edge * 2 + 2;
        if (!Shape)
        {
            TArray<uint8> Pixels;
            Pixels.Init(255, Span * Span * 4);
            for (int Row = 0; Row < Span; ++Row)
                for (int Col = 0; Col < Span; ++Col)
                {
                    const double Dx = FMath::Max(0., FMath::Abs(Col + .5 - Span * .5) - 1.);
                    const double Dy = FMath::Max(0., FMath::Abs(Row + .5 - Span * .5) - 1.);
                    const double Depth = Edge - FMath::Sqrt(Dx * Dx + Dy * Dy);
                    const double Alpha =
                        Shadow ? FMath::SmoothStep(0., 17., Depth) : FMath::SmoothStep(-1.1, 1.1, Depth);
                    Pixels[(Row * Span + Col) * 4 + 3] = uint8(Alpha * 255.);
                }
            Shape = UTexture2D::CreateTransient(Span, Span, PF_B8G8R8A8, NAME_None, Pixels);
            Shape->AddressX = Shape->AddressY = TA_Clamp;
            Shape->Filter = TF_Bilinear;
            Shape->UpdateResource();
            D.G.Owner->Resources.Add(Shape);
        }
        const double R = FMath::Min3(Radius, Width * .5, Height * .5);
        const double U[] = {0., double(Edge) / Span, double(Edge + 2) / Span, 1.};
        const double XX[] = {X, X + R, X + Width - R, X + Width};
        const double YY[] = {Y, Y + R, Y + Height - R, Y + Height};
        for (int I = 0; I < 3; ++I)
            for (int J = 0; J < 3; ++J)
            {
                if (XX[I + 1] <= XX[I] || YY[J + 1] <= YY[J]) continue;
                C->K2_DrawTexture(Shape, Point(XX[I], YY[J]) * S, Point(XX[I + 1] - XX[I], YY[J + 1] - YY[J]) * S,
                                  Point(U[I], U[J]), Point(U[I + 1] - U[I], U[J + 1] - U[J]), Color);
            }
    }
    if (D.Batch) C->Canvas->PopDepthSortKey();
}

void Tile(Painter& D, const FString& Name, double X, double Y, double Size, FLinearColor Color)
{
    const auto* TileInfo = D.G.InterfaceTiles.Find(Name);
    auto* Atlas = D.G.InterfaceAtlas;
    if (!TileInfo || !Atlas) return;
    if (D.Batch) D.Canvas->Canvas->PushDepthSortKey(12);
    const Point Start(TileInfo->X, TileInfo->Y);
    const Point Span(TileInfo->Z / Atlas->GetSizeX(), TileInfo->Z / Atlas->GetSizeY());
    D.Canvas->K2_DrawTexture(Atlas, Point(X, Y) * D.Scale, Point(Size, Size) * D.Scale, Start, Span, Color);
    if (D.Batch) D.Canvas->Canvas->PopDepthSortKey();
}
} // namespace

Painter::Painter(FIsland& Game, UCanvas* Target, double InScale) : G(Game), Canvas(Target)
{
    Scale = InScale > 0. ? InScale : FMath::Max(.1, FMath::Min(Canvas->SizeY / 960., Canvas->SizeX / 1600.));
    W = Canvas->SizeX / Scale;
    H = Canvas->SizeY / Scale;
}

bool Painter::Hit(double X, double Y, double Width, double Height, const FString& Command)
{
    const FBox2D Bounds(Point(X, Y) * Scale, Point(X + Width, Y + Height) * Scale);
    if (!Command.IsEmpty()) G.Buttons.Add({Bounds, Command});
    return Bounds.IsInside(G.Mouse);
}

void Painter::Tip(const FString& Text, double X, double Y, double Width, double Height)
{
    if (FBox2D(Point(X, Y) * Scale, Point(X + Width, Y + Height) * Scale).IsInside(G.Mouse)) G.UiTip = Text;
}

void Painter::Box(double X, double Y, double Width, double Height, FLinearColor Color, int Radius)
{
    Plate(*this, X, Y, Width, Height, Color, Radius, false);
}

void Painter::Shadow(double X, double Y, double Width, double Height, int Radius, int Depth)
{
    Plate(*this, X - Depth, Y - Depth * .37, Width + 2 * Depth, Height + 2 * Depth,
          FLinearColor(.008f, .026f, .035f, .27f), Radius + Depth, true);
}

double Painter::Measure(const FString& Text, double Size, bool Bold) const
{
    if (Text.IsEmpty()) return 0.;
    return FSlateApplication::Get()
               .GetRenderer()
               ->GetFontMeasureService()
               ->Measure(Text, Typeface(Size * Scale, Bold))
               .X /
           Scale;
}

void Painter::Label(const FString& Text, double X, double Y, double Size, FLinearColor Color, bool Center, double Width,
                    bool Bold)
{
    if (Text.IsEmpty()) return;
    double Fit = Size;
    if (Width > 0 && Text.Len() * Size * .84 > Width)
    {
        const double Actual = Measure(Text, Size, Bold);
        if (Actual > Width) Fit = Size * Width / Actual;
    }
    const FSlateFontInfo Font = Typeface(Fit * Scale, Bold);
    FCanvasTextStringViewItem Item(Point(FMath::RoundToDouble(X * Scale), FMath::RoundToDouble(Y * Scale)),
                                   FStringView(Text), Font, Color);
    // Canvas uses UFont for its runtime cache type even when Slate supplies
    // the actual glyphs and metrics from the composite typeface.
    Item.Font = GEngine->GetMediumFont();
    Item.bCentreX = Center;
    Item.bCentreY = true;
    if (Batch) Canvas->Canvas->PushDepthSortKey(2);
    Canvas->DrawItem(Item);
    if (Batch) Canvas->Canvas->PopDepthSortKey();
}

void Painter::Badge(const FString& Name, double X, double Y, double Size)
{
    if (G.InterfaceTiles.Contains(Name))
        Tile(*this, Name, X, Y, Size, FLinearColor::White);
    else
        Glyph(Name, X, Y, Size);
}

void Painter::Glyph(const FString& Name, double X, double Y, double Size, FLinearColor Color)
{
    Tile(*this, TEXT("line/") + Name, X, Y, Size, Color);
}
void Painter::Icon(const FString& Kind, int Style, double X, double Y, double Size)
{
    const int* Slot = G.Icons.Find(Kind);
    if (!Slot) return;
    Style = FMath::Clamp(Style, 0, 5);
    auto*& Atlas = G.Atlases[Style];
    if (!Atlas) Atlas = G.Picture(DataPath(FString::Printf(TEXT("miniatures%d.png"), Style)));
    if (!Atlas) return;
    Point Span(224. / Atlas->GetSizeX(), 224. / Atlas->GetSizeY());
    if (Batch) Canvas->Canvas->PushDepthSortKey(20 + Style);
    Canvas->K2_DrawTexture(Atlas, Point(X, Y) * Scale, Point(Size, Size) * Scale,
                           Point((*Slot) % 8, (*Slot) / 8) * Span, Span, FLinearColor::White);
    if (Batch) Canvas->Canvas->PopDepthSortKey();
}
void Painter::FitImage(UTexture2D* Texture, double X, double Y, double Width, double Height)
{
    if (!Texture) return;
    Point Size(Texture->GetSizeX(), Texture->GetSizeY());
    Size *= FMath::Min(Width / Size.X, Height / Size.Y);
    Canvas->K2_DrawTexture(Texture, (Point(X, Y) + (Point(Width, Height) - Size) * .5) * Scale, Size * Scale,
                           Point(0, 0), Point(1, 1), FLinearColor::White, BLEND_Opaque);
}

void Painter::Key(const FString& Text, const FString& Command, double X, double Y, double Width, double Height,
                  bool Selected)
{
    const bool Hot = Hit(X, Y, Width, Height, Command);
    Box(X, Y, Width, Height, Hot ? Tone::Sun : Selected ? Tone::Pine : Tone::Mint, 15);
    Label(Text, X + Width * .5, Y + Height * .5, 18, Selected && !Hot ? Tone::Paper : Tone::Ink, true, Width - 14);
}

void Painter::Round(const FString& Symbol, const FString& Command, double X, double Y, double Size,
                    FLinearColor Background, FLinearColor Foreground)
{
    const bool Hot = Hit(X, Y, Size, Size, Command);
    Box(X, Y, Size, Size, Hot ? Tone::Sun : Background, FMath::CeilToInt(Size * .5));
    Glyph(Symbol, X + Size * .24, Y + Size * .24, Size * .52, Hot ? Tone::Ink : Foreground);
}

void Painter::KeyCap(const FString& Key, double X, double Y, double Width, double Height, FLinearColor Color)
{
    Keycap = true;
    Box(X, Y, Width, Height, Color, 9);
    Keycap = false;
    Label(Key, X + Width * .5, Y + Height * .5, 15, Color.GetLuminance() > .6 ? Tone::Ink : Tone::White, true,
          Width - 6);
}
void Painter::Lines(const FString& Text, double X, double Y, int Limit, int Rows)
{
    TArray<FString> Words;
    Text.ParseIntoArrayWS(Words);
    FString Row;
    for (auto& Word : Words)
    {
        if (Row.Len() + Word.Len() + 1 > Limit)
        {
            Label(Row, X, Y, 17, Tone::Ink, false, 394, false);
            Y += 25;
            Row.Reset();
            if (--Rows == 0) return;
        }
        if (!Row.IsEmpty()) Row += TEXT(" ");
        Row += Word.Left(Limit);
    }
    Label(Row, X, Y, 17, Tone::Ink, false, 394, false);
}
} // namespace Bay
