#pragma once
#include "Island.h"

namespace Bay
{
namespace Tone
{
inline const FLinearColor Paper = Dye(TEXT("fff9e9")), White = Dye(TEXT("fffffa")), Ink = Dye(TEXT("2c4545")),
                          Soft = Dye(TEXT("637875")), Pine = Dye(TEXT("166e66")), Dark = Dye(TEXT("154b4a")),
                          Teal = Dye(TEXT("12a58d")), Mint = Dye(TEXT("d8f1dd")), Sea = Dye(TEXT("cdece9")),
                          Sun = Dye(TEXT("ffd46d")), Tangerine = Dye(TEXT("ff8650")), Coral = Dye(TEXT("ee6457")),
                          Fog = Dye(TEXT("efeada"));
}

// Sizes and input rectangles share one logical canvas. Pass 1 for native window pixels.
struct Painter
{
    FIsland& G;
    UCanvas* Canvas;
    double Scale, W, H;
    bool Batch = false;
    bool Keycap = false;
    Painter(FIsland& Game, UCanvas* Target, double InScale = 0.);
    bool Hit(double X, double Y, double Width, double Height, const FString& Command);
    void Box(double X, double Y, double Width, double Height, FLinearColor Color, int Radius = 0);
    void Shadow(double X, double Y, double Width, double Height, int Radius, int Depth = 5);
    void Label(const FString& Text, double X, double Y, double Size, FLinearColor Color = Tone::Ink,
               bool Center = false, double Width = 0, bool Bold = true);
    double Measure(const FString& Text, double Size, bool Bold = true) const;
    void Icon(const FString& Kind, int Style, double X, double Y, double Size);
    void Badge(const FString& Name, double X, double Y, double Size);
    void Glyph(const FString& Name, double X, double Y, double Size, FLinearColor Color = Tone::Pine);
    void FitImage(UTexture2D* Texture, double X, double Y, double Width, double Height);
    void Key(const FString& Text, const FString& Command, double X, double Y, double Width, double Height = 44,
             bool Selected = false);
    void Lines(const FString& Text, double X, double Y, int Limit, int Rows);
    void Round(const FString& Symbol, const FString& Command, double X, double Y, double Size,
               FLinearColor Background = Tone::Fog, FLinearColor Foreground = Tone::Pine);
    void KeyCap(const FString& Key, double X, double Y, double Width, double Height = 25,
                FLinearColor Color = Tone::Dark);
    void Tip(const FString& Text, double X, double Y, double Width, double Height);
};
} // namespace Bay
