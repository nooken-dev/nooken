#include "BayStudio.h"
#include "CanvasItem.h"
#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Font.h"
#include "Engine/Texture2D.h"

namespace Bay
{
bool FIsland::DrawStudio(UCanvas* Canvas, double Left, double Top, double Scale)
{
    if (!Studio || (Panel != TEXT("Patterns") && Panel != TEXT("Postcards"))) return false;
    using Mode = StudioState::Page;
    auto& S = *Studio;
    const auto Paper = Dye(TEXT("fff9e9")), Ink = Dye(TEXT("164841")), Sea = Dye(TEXT("196f68")),
               Mint = Dye(TEXT("caf1de")), Sunlight = Dye(TEXT("ffda82"));
    const Point Center((Left - 20) * .5, Top + 295.);
    const double Side = FMath::Min(600., Left - 114.);
    const Point Base = Center - Point(Side, Side) * .5;
    auto Fill = [&](Point P, Point Size, FLinearColor Tint) {
        Canvas->K2_DrawTexture(nullptr, P * Scale, Size * Scale, {0, 0}, {1, 1}, Tint);
    };
    auto Text = [&](Point P, double Max, const FString& Caption, FLinearColor Tint, double Size = 17.) {
        auto Font = FSlateFontInfo(
            GEngine->GetMediumFont(),
            FMath::Max(7,
                       FMath::RoundToInt32(FMath::Min(Size, Max / FMath::Max(1., .64 * Caption.Len())) * Scale * .78)),
            TEXT("Bold"));
        FCanvasTextItem Line(P * Scale, FText::FromString(Caption), Font, Tint);
        Line.bCentreX = Line.bCentreY = true;
        Canvas->DrawItem(Line);
    };
    auto Key = [&](double X, double Y, double W, const FString& Label, const FString& Cmd, bool Active = false) {
        const FBox2D Bounds(Point(X, Y) * Scale, Point(X + W, Y + 40) * Scale);
        Buttons.Add({Bounds, TEXT("studio:") + Cmd});
        const bool Hot = Bounds.IsInside(Mouse);
        Fill({X, Y}, {W, 40}, Hot ? Sunlight : Active ? Sea : Mint);
        Text({X + W * .5, Y + 20}, W - 9, Label, Active && !Hot ? Paper : Ink);
    };
    auto Two = [&](double Y, const FString& A, const FString& Ac, const FString& B, const FString& Bc,
                   bool First = false, bool Second = false) {
        Key(Left, Top + Y, 193, A, Ac, First);
        Key(Left + 203, Top + Y, 193, B, Bc, Second);
    };
    auto Photo = [&](const FString& IdKey) {
        return Picture(Profile / TEXT("Objects") / Str(Item(IdKey), TEXT("asset")) / TEXT("preview.png"));
    };
    auto Image = [&](UTexture2D* Tex, Point P, Point Extent, bool Crop) {
        if (!Tex) return;
        const Point Original(Tex->GetSizeX(), Tex->GetSizeY());
        if (!Crop)
        {
            auto Size = Original * FMath::Min(Extent.X / Original.X, Extent.Y / Original.Y);
            Canvas->K2_DrawTexture(Tex, (P + (Extent - Size) * .5) * Scale, Size * Scale, {0, 0}, {1, 1},
                                   FLinearColor::White);
            return;
        }
        const Point Span = Extent / (FMath::Max(Extent.X / Original.X, Extent.Y / Original.Y) * S.Zoom) / Original;
        Canvas->K2_DrawTexture(Tex, P * Scale, Extent * Scale, (Point(1, 1) - Span) * S.Crop, Span,
                               FLinearColor::White);
    };
    auto Cloth = [&](const Obj& Drawing, Point P, double Width, bool ShowGrid) {
        if (!StudioState::Valid(Drawing)) return;
        auto Palette = Str(Drawing, TEXT("palette")), Pixels = Str(Drawing, TEXT("pixels"));
        FLinearColor Threads[16];
        for (int I = 0; I < 16; ++I)
            Threads[I] = Dye(Palette.Mid(I * 6, 6));
        const double Step = Width / 24.;
        for (int Y = 0; Y < 24; ++Y)
        {
            int X = 0;
            while (X < 24)
            {
                int End = X + 1;
                while (End < 24 && Pixels[End + 24 * Y] == Pixels[X + 24 * Y])
                    ++End;
                Fill(P + Point(X, Y) * Step, {(End - X) * Step + .35, Step + .35},
                     Threads[FParse::HexDigit(Pixels[X + 24 * Y])]);
                X = End;
            }
        }
        if (ShowGrid)
            for (int I = 1; I < 24; ++I)
            {
                const auto Tint = FLinearColor(0.f, .08f, .06f, I % 6 ? .19f : .45f);
                Fill(P + Point(I * Step, 0), {.85, Width}, Tint);
                Fill(P + Point(0, I * Step), {Width, .85}, Tint);
            }
    };
    S.Bounds = FBox2D(ForceInit);
    if (S.View == Mode::Cloth)
    {
        Fill(Base - Point(15, 15), Point(Side + 30, Side + 30), Paper);
        Cloth(S.Design, Base, Side, S.Grid);
        S.Bounds = FBox2D(Base * Scale, (Base + Point(Side, Side)) * Scale);
        if (S.Bounds.IsInside(Mouse))
        {
            const Point Cell = (Mouse - S.Bounds.Min) * 24. / (Side * Scale);
            Canvas->K2_DrawBox(S.Bounds.Min + Point(int(Cell.X), int(Cell.Y)) * (Side * Scale / 24.),
                               Point(1., 1.) * (Side * Scale / 24.), 2., FLinearColor::White);
        }
        Key(Left, Top, 396, Str(S.Design, TEXT("name")).Left(38) + TEXT("    •    Rename"), TEXT("name"));
        const auto Palette = Str(S.Design, TEXT("palette"));
        for (int I = 0; I < 16; ++I)
        {
            Point Tile(Left + 50 * (I % 8), Top + 54 + 46 * (I / 8));
            Fill(Tile, {44, 40}, I == S.Thread ? Sunlight : Ink);
            Fill(Tile + Point(3, 3), {38, 34}, Dye(Palette.Mid(6 * I, 6)));
            if (I == S.Thread) Canvas->K2_DrawBox((Tile - Point(2, 2)) * Scale, Point(48, 44) * Scale, 2., Sea);
            Buttons.Add(
                {FBox2D(Tile * Scale, (Tile + Point(44, 40)) * Scale), TEXT("studio:thread:") + FString::FromInt(I)});
        }
        Key(Left, Top + 151, 75, TEXT("<"), TEXT("palette:-1"));
        Key(Left + 84, Top + 151, 228, TEXT("Mix colour    #") + Palette.Mid(S.Thread * 6, 6), TEXT("mix"));
        Key(Left + 321, Top + 151, 75, TEXT(">"), TEXT("palette:1"));
        static const TCHAR* Tools[] = {TEXT("pencil"), TEXT("fill"), TEXT("erase"), TEXT("sample")};
        static const TCHAR* Labels[] = {TEXT("Pencil B"), TEXT("Fill G"), TEXT("Erase E"), TEXT("Pick I")};
        for (int I = 0; I < 4; ++I)
            Key(Left + 100 * I, Top + 201, 95, Labels[I], Tools[I], S.Tool == Tools[I]);
        Two(250, TEXT("Mirror X"), TEXT("mirrorX"), TEXT("Mirror Y"), TEXT("mirrorY"), S.MirrorX, S.MirrorY);
        Two(299, TEXT("Rotate   R"), TEXT("turn"), TEXT("Grid   H"), TEXT("grid"), false, S.Grid);
        Two(348, TEXT("Undo"), TEXT("undo"), TEXT("Redo"), TEXT("redo"));
        Two(397, TEXT("Blank"), TEXT("blank"), TEXT("Start from photo"), TEXT("choose"));
        Two(446, TEXT("Library"), TEXT("library:0"), TEXT("Save to library"), TEXT("save"));
        Two(495, TEXT("PNG to pockets"), TEXT("export"), TEXT("Next trim"), TEXT("trim"));
        Key(Left, Top + 544, 127, TEXT("Rug"), TEXT("kind:crest_rug"), S.Kind == TEXT("crest_rug"));
        Key(Left + 135, Top + 544, 127, TEXT("Flag"), TEXT("kind:garden_flag"), S.Kind == TEXT("garden_flag"));
        Key(Left + 270, Top + 544, 126, TEXT("Sign"), TEXT("kind:studio_sign"), S.Kind == TEXT("studio_sign"));
        if (Item(S.Origin))
            Two(595, TEXT("Apply"), TEXT("apply"), TEXT("Place a copy"), TEXT("place"), true);
        else
            Key(Left, Top + 595, 396,
                TEXT("Place ") + Str(Spec(S.Kind), TEXT("name")) +
                    FString::Printf(TEXT("   •   trim %d"), S.Finish + 1),
                TEXT("place"), true);
        Key(Center.X - 212, Base.Y + Side + 34, 209, TEXT("Wear on shirt"), TEXT("wear"));
        Key(Center.X + 5, Base.Y + Side + 34, 207, TEXT("Original shirt"), TEXT("plain"));
    }
    else if (S.View == Mode::Mixer)
    {
        const double Span = Side - 94., Step = Span / 32.;
        const Point P = Base + Point(47., 0.);
        Fill(P - Point(12, 12), Point(Span + 24, Span + 118), Paper);
        for (int Y = 0; Y < 32; ++Y)
            for (int X = 0; X < 32; ++X)
                Fill(P + Point(X, Y) * Step, {Step + .5, Step + .5},
                     FLinearColor(S.Mixed.R, X / 31.f, 1.f - Y / 31.f).HSVToLinearRGB());
        S.Bounds = FBox2D(P * Scale, (P + Point(Span, Span)) * Scale);
        const Point Pick = P + Point(S.Mixed.G, 1. - S.Mixed.B) * Span;
        Canvas->K2_DrawBox((Pick - Point(8, 8)) * Scale, Point(16, 16) * Scale, 2., FLinearColor::White);
        const auto Hue = P + Point(0, Span + 30.);
        for (int I = 0; I < 90; ++I)
            Fill(Hue + Point(I * Span / 90., 0), {Span / 90. + .5, 42.},
                 FLinearColor(float(I * 4), 1.f, 1.f).HSVToLinearRGB());
        S.HueRibbon = FBox2D(Hue * Scale, (Hue + Point(Span, 42)) * Scale);
        Fill(Hue + Point(S.Mixed.R * Span / 360. - 2., -5.), {4., 52.}, Ink);
        auto PreviewDoc = Copy(S.Design);
        auto Old = Str(S.Design, TEXT("palette"));
        const auto Hex = S.Mixed.HSVToLinearRGB().ToFColor(true).ToHex().Left(6);
        PreviewDoc->SetStringField(TEXT("palette"), Old.Left(S.Thread * 6) + Hex + Old.Mid(S.Thread * 6 + 6));
        Cloth(PreviewDoc, {Left + 42, Top}, 312, false);
        Fill({Left, Top + 344}, {396, 55}, S.Mixed.HSVToLinearRGB());
        Key(Left, Top + 419, 396, TEXT("Hex colour   #") + Hex, TEXT("hex"));
        Two(484, TEXT("Cancel"), TEXT("cloth"), TEXT("Use colour"), TEXT("setcolor"), false, true);
    }
    else if (S.View == Mode::Photos || S.View == Mode::Library)
    {
        const bool Library = S.View == Mode::Library;
        const int Total = Library ? S.Designs.Num() : S.Photos.Num();
        S.Sheet = FMath::Clamp(S.Sheet, 0, FMath::Max(0, (Total - 1) / 9));
        Fill(Base - Point(12, 12), Point(Side + 24, Side + 24), Paper);
        if (!Total)
            Text(Center, Side - 45,
                 Library ? TEXT("This shelf is empty") : TEXT("Bring a photo into your pockets first"), Ink, 21.);
        const double Cell = Side / 3.;
        for (int I = 0; I < 9; ++I)
        {
            int Index = 9 * S.Sheet + I;
            if (Index >= Total) break;
            const Point P = Base + Point(I % 3, I / 3) * Cell;
            const double Width = Cell - 46;
            const Point Origin = P + Point(23., 5.);
            const bool Hot = FBox2D(P * Scale, (P + Point(Cell, Cell)) * Scale).IsInside(Mouse);
            if (Hot) Fill(P, Point(Cell, Cell), Sunlight);
            FString TitleText, ActionText;
            if (Library)
            {
                auto Design = S.Designs[Index]->AsObject();
                Cloth(Design, Origin, Width, false);
                TitleText = Str(Design, TEXT("name"));
                ActionText = TEXT("load:") + FString::FromInt(Index);
            }
            else
            {
                const auto IdKey = S.Photos[Index];
                Image(Photo(IdKey), Origin, Point(Width, Width), false);
                TitleText = Title(IdKey);
                ActionText = TEXT("image:") + IdKey;
            }
            Text(P + Point(Cell * .5, Cell - 19), Cell - 16, TitleText.Left(24), Ink);
            Buttons.Add({FBox2D(P * Scale, (P + Point(Cell, Cell)) * Scale), TEXT("studio:") + ActionText});
            if (Library && S.LibraryTab == 1)
                Key(P.X + Cell - 41, P.Y, 40, TEXT("X"), TEXT("discard:") + FString::FromInt(Index));
        }
        if (Library)
        {
            Key(Left, Top, 126, TEXT("Starters"), TEXT("library:0"), S.LibraryTab == 0);
            Key(Left + 134, Top, 126, TEXT("Saved"), TEXT("library:1"), S.LibraryTab == 1);
            Key(Left + 268, Top, 128, TEXT("Recent"), TEXT("library:2"), S.LibraryTab == 2);
        }
        else
            Text({Left + 198, Top + 17}, 390, TEXT("Choose a picture"), Sea, 23.);
        if (Total > 9) Two(68, TEXT("Previous"), TEXT("prev"), TEXT("Next"), TEXT("next"));
        Key(Left, Top + 140, 396, TEXT("Back"), Panel == TEXT("Patterns") ? TEXT("cloth") : TEXT("collection"));
    }
    else if (S.View == Mode::Crop)
    {
        Fill(Base - Point(13, 13), Point(Side + 26, Side + 26), Paper);
        Image(Photo(S.ImageKey), Base, Point(Side, Side), true);
        S.Bounds = FBox2D(Base * Scale, (Base + Point(Side, Side)) * Scale);
        Cloth(S.Sample, {Left + 42, Top}, 312, false);
        Text({Left + 198, Top + 336}, 388, TEXT("Drag to reframe     •     Scroll to zoom"), Sea);
        Two(365, TEXT("Zoom out"), TEXT("zoom:-1"), TEXT("Zoom in"), TEXT("zoom:1"));
        Two(416, TEXT("Center"), TEXT("center"),
            S.Method == 0   ? TEXT("Natural")
            : S.Method == 1 ? TEXT("Vivid")
                            : TEXT("This palette"),
            TEXT("method"));
        Two(472, TEXT("Cancel"), TEXT("cloth"), TEXT("Use photo"), TEXT("transfer"), false, true);
    }
    else if (S.View == Mode::Press)
    {
        const double W = Left - 92.;
        S.DrawPostcard(*this, Canvas, (Center - Point(W * .5, W / 3.)) * Scale, W * Scale / 1500., true);
        Text({Left + 198, Top + 21}, 390, TEXT("Drag the photo to frame it"), Ink, 20.);
        Key(Left, Top + 65, 396, S.Caption.IsEmpty() ? TEXT("Add caption") : S.Caption.Left(41), TEXT("caption"));
        Key(Left, Top + 122, 396, S.PrintCorner ? TEXT("Project name included") : TEXT("Project name hidden"),
            TEXT("corner"), S.PrintCorner);
        Key(Left, Top + 181, 126, TEXT("Puffin"), TEXT("stamp:0"), S.Stamp == 0);
        Key(Left + 134, Top + 181, 126, TEXT("Beacon"), TEXT("stamp:1"), S.Stamp == 1);
        Key(Left + 268, Top + 181, 128, TEXT("Lantern"), TEXT("stamp:2"), S.Stamp == 2);
        Two(240, TEXT("Zoom out"), TEXT("zoom:-1"), TEXT("Zoom in"), TEXT("zoom:1"));
        Two(290, TEXT("Center"), TEXT("center"), TEXT("New picture"), TEXT("choose"));
        Key(Left, Top + 365, 396, TEXT("Print to pockets     Ctrl S"), TEXT("print"), true);
        Key(Left, Top + 419, 396, TEXT("Project postcards"), TEXT("collection"));
    }
    else
    {
        const bool Any = S.Photos.IsValidIndex(S.CardIndex);
        if (Any)
        {
            const auto KeyId = S.Photos[S.CardIndex];
            const double Width = Left - 92.;
            Image(Photo(KeyId), Center - Point(Width * .5, Width / 3.), Point(Width, Width * 2. / 3.), false);
            Text({Left + 198, Top + 24}, 390, Title(KeyId).Left(42), Ink, 21.);
            Text({Left + 198, Top + 68}, 390, Str(Child(Item(KeyId), TEXT("postcard")), TEXT("dated")), Sea);
            Two(105, TEXT("Previous"), TEXT("browse:-1"), TEXT("Next"), TEXT("browse:1"));
            Two(165, TEXT("Resume corner"), TEXT("resume"), TEXT("Find on island"), TEXT("locate"));
        }
        else
            Text({Left + 198, Top + 90}, 384, TEXT("Make the first postcard for this corner"), Ink, 19.);
        Key(Left, Top + 252, 396, TEXT("Choose a picture"), TEXT("choose"), true);
    }
    return true;
}
} // namespace Bay
