#include "BayStudio.h"
#include "CanvasItem.h"
#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Font.h"
#include "Engine/Texture2D.h"
#include "Kismet/KismetRenderingLibrary.h"

namespace Bay
{
void StudioState::DrawPostcard(FIsland& Game, UCanvas* Canvas, Point OriginPx, double Scale, bool Interactive)
{
    static const TCHAR* Papers[] = {TEXT("fff7e6"), TEXT("fff3df"), TEXT("faf6ea")};
    static const TCHAR* Inks[] = {TEXT("196e69"), TEXT("ad443b"), TEXT("3e5481")};
    static const TCHAR* Pens[] = {TEXT("154b49"), TEXT("763431"), TEXT("27365a")};
    const auto Paper = Dye(Papers[Stamp]), Ink = Dye(Inks[Stamp]), Pen = Dye(Pens[Stamp]), Gold = Dye(TEXT("dd9e48"));
    auto Box = [&](double X, double Y, double W, double H, FLinearColor Tint) {
        Canvas->K2_DrawTexture(nullptr, OriginPx + Point(X, Y) * Scale, Point(W, H) * Scale, {0, 0}, {1, 1}, Tint);
    };
    auto Line = [&](double X, double Y, double U, double V, double Width, FLinearColor Tint) {
        Canvas->K2_DrawLine(OriginPx + Point(X, Y) * Scale, OriginPx + Point(U, V) * Scale, Width * Scale, Tint);
    };
    auto Dot = [&](double X, double Y, double Width, double Height, FLinearColor Tint) {
        Canvas->K2_DrawPolygon(nullptr, OriginPx + Point(X, Y) * Scale, Point(Width, Height) * Scale, 28, Tint);
    };
    auto Text = [&](const FString& S, double X, double Y, double Size, double Width, FLinearColor Tint) {
        const auto Fit = FMath::Min(Size, Width / FMath::Max(1., S.Len() * .67));
        const auto Font = FSlateFontInfo(GEngine->GetMediumFont(),
                                         FMath::Max(6, FMath::RoundToInt32(Fit * .78 * Scale)), TEXT("Bold"));
        FCanvasTextItem Label(OriginPx + Point(X, Y) * Scale, FText::FromString(S), Font, Tint);
        Label.bCentreY = true;
        Canvas->DrawItem(Label);
    };
    Box(0, 0, 1500, 1000, Paper);
    Canvas->K2_DrawBox(OriginPx + Point(23, 23) * Scale, Point(1454, 954) * Scale, 2.4 * Scale, Ink);
    Canvas->K2_DrawBox(OriginPx + Point(29, 29) * Scale, Point(1442, 942) * Scale, 1.5 * Scale, Gold);
    for (int X : {26, 1474})
        for (int Y : {26, 974})
        {
            Dot(X, Y, 13, 13, Paper);
            Line(X - 9, Y, X + 9, Y, 4., Ink);
            Line(X, Y - 9, X, Y + 9, 4., Ink);
        }
    const auto SourcePath =
        Game.Profile / TEXT("Objects") / Str(Game.Item(ImageKey), TEXT("asset")) / TEXT("preview.png");
    auto* Photo = Game.Picture(SourcePath);
    const Point Extent(1390, 702), Top = OriginPx + Point(55, 54) * Scale;
    Box(52, 51, 1396, 708, Ink);
    if (Photo)
    {
        const Point Size(Photo->GetSizeX(), Photo->GetSizeY());
        const Point Span = Extent / (FMath::Max(Extent.X / Size.X, Extent.Y / Size.Y) * Zoom) / Size;
        const Point Start = (Point(1., 1.) - Span) * Crop;
        Canvas->K2_DrawTexture(Photo, Top, Extent * Scale, Start, Span, FLinearColor::White, BLEND_Opaque);
    }
    if (Interactive) Bounds = FBox2D(Top, Top + Extent * Scale);
    Text(Caption.IsEmpty() ? TEXT("Puffin Bay") : Caption, 69, 825, 82, 902, Pen);
    Line(70, 919, 103, 919, 5., Gold);
    Line(86, 903, 86, 935, 5., Gold);
    Text(Date, 121, 920, 34, 308, Ink);
    if (PrintCorner)
    {
        Dot(450, 920, 6, 6, Gold);
        Text(Str(Child(Game.Projects, Game.Corner), TEXT("name")).Left(49), 475, 920, 34, 493, Ink);
    }
    // Use the original vector engravings when present in the baked kit.
    // Older installations retain a small canvas illustration for each die.
    UTexture2D* Engraving =
        MissingStamp[Stamp] ? nullptr : Game.Picture(DataPath(FString::Printf(TEXT("stamp%d.png"), Stamp)));
    if (Engraving)
    {
        const Point CornerPoint = OriginPx + Point(1201., 659.) * Scale;
        const Point Span = Point(240., 288.) * Scale;
        auto DrawDie = [&](double Offset, const FLinearColor& Tint) {
            Canvas->K2_DrawTexture(Engraving, CornerPoint + Point(0., Offset * Scale), Span, {0, 0}, {1, 1}, Tint,
                                   BLEND_Translucent, 5.329f, Point(.5, .5));
        };
        DrawDie(4., FLinearColor(.06f, .025f, .01f, .25f));
        DrawDie(0., FLinearColor::White);
        Text(TEXT("PUFFIN BAY"), 1242., 908., 22., 149., Paper);
    }
    else
    {
        MissingStamp[Stamp] = true;
        const double SX = 1248, SY = 716;
        Box(SX, SY, 196, 235, Paper);
        for (int I = 0; I < 14; ++I)
            for (double Y : {SY, SY + 235})
                Dot(SX + 7 + I * 14, Y, 4., 4., Paper);
        for (int I = 0; I < 17; ++I)
            for (double X : {SX, SX + 196})
                Dot(X, SY + 7 + I * 13.8, 4., 4., Paper);
        Box(SX + 9, SY + 9, 178, 217, Pen);
        Box(SX + 15, SY + 15, 166, 161, Dye(Stamp == 2 ? TEXT("605d91") : TEXT("85d4ce")));
        Dot(SX + 58, SY + 58, 22, 22, Dye(TEXT("ffe0a1")));
        Box(SX + 15, SY + 116, 166, 60, Dye(TEXT("328892")));
        if (Stamp == 0)
        {
            Dot(SX + 96, SY + 128, 52, 46, Dye(TEXT("223c4d")));
            Dot(SX + 119, SY + 135, 36, 38, Paper);
            Dot(SX + 102, SY + 83, 39, 40, Dye(TEXT("223c4d")));
            Dot(SX + 113, SY + 83, 28, 29, Paper);
            Dot(SX + 121, SY + 73, 6, 6, Pen);
            Line(SX + 135, SY + 85, SX + 156, SY + 94, 24., Dye(TEXT("f47338")));
            Line(SX + 136, SY + 95, SX + 161, SY + 98, 7., Gold);
        }
        else if (Stamp == 1)
        {
            Box(SX + 86, SY + 55, 38, 91, Paper);
            Box(SX + 86, SY + 75, 38, 17, Ink);
            Box(SX + 86, SY + 112, 38, 17, Ink);
            Box(SX + 79, SY + 50, 52, 9, Pen);
            Box(SX + 91, SY + 33, 27, 17, Gold);
            Box(SX + 84, SY + 26, 42, 8, Pen);
            Dot(SX + 106, SY + 157, 74, 18, Dye(TEXT("335854")));
        }
        else
        {
            for (int I = 0; I < 6; ++I)
                Dot(SX + 33 + I * 24, SY + 31 + (I % 3) * 11, 3., 3., Paper);
            Line(SX + 98, SY + 24, SX + 98, SY + 64, 4., Pen);
            Dot(SX + 98, SY + 95, 44, 48, Gold);
            Dot(SX + 98, SY + 95, 30, 45, Dye(TEXT("ffe4a8")));
            Box(SX + 75, SY + 46, 46, 11, Pen);
            Box(SX + 75, SY + 134, 46, 11, Pen);
            Line(SX + 98, SY + 145, SX + 98, SY + 167, 6., Gold);
        }
        Text(TEXT("PUFFIN BAY"), SX + 33, SY + 201, 20, 138, Paper);
    }
    for (int I = 0; I < 4; ++I)
    {
        double PY = 807. + I * 19.;
        for (int X = 0; X < 240; X += 8)
        {
            const double NextY = 807. + I * 19. + FMath::Sin((X + 8) * .052) * 7.;
            Line(1074 + X, PY, 1082 + X, NextY, 2., Pen);
            PY = NextY;
        }
    }
    Text(TEXT("ISLAND POST"), 1033, 922, 22, 192, Ink);
}

bool StudioState::PrintCard(FIsland& Game, bool Verify)
{
    if (Game.KindOf(ImageKey) != TEXT("photo")) return false;
    auto* Surface =
        UKismetRenderingLibrary::CreateRenderTarget2D(Game.Owner, 1500, 1000, RTF_RGBA8_SRGB, FLinearColor::White);
    if (!Surface) return false;
    UCanvas* Canvas = nullptr;
    FVector2D Size;
    FDrawToRenderTargetContext Context;
    UKismetRenderingLibrary::BeginDrawCanvasToRenderTarget(Game.Owner, Surface, Canvas, Size, Context);
    if (Canvas) DrawPostcard(Game, Canvas, {0., 0.}, 1., false);
    UKismetRenderingLibrary::EndDrawCanvasToRenderTarget(Game.Owner, Context);
    TArray<FColor> Pixels;
    const bool ReadBack = Canvas && UKismetRenderingLibrary::ReadRenderTarget(Game.Owner, Surface, Pixels);
    UKismetRenderingLibrary::ReleaseRenderTarget2D(Surface);
    if (!ReadBack || Pixels.Num() != 1500000) return false;
    for (auto& C : Pixels)
        C.A = 255;
    if (Verify && Pixels[0] == Pixels[400 * 1500 + 359] && Pixels[0] == Pixels[937 * 1500 + 1310]) return false;
    Obj Mark = Json({{TEXT("corner"), Game.Corner},
                     {TEXT("dated"), Date},
                     {TEXT("at"), double(FDateTime::UtcNow().ToUnixTimestamp())},
                     {TEXT("finish"), Stamp}});
    return SavePixels(Game, Pixels, {1500, 1000}, TEXT("Postcards"),
                      TEXT("Postcard ") + FDateTime::Now().ToString(TEXT("%Y-%m-%d %H.%M.%S")), Mark, Verify);
}
} // namespace Bay
