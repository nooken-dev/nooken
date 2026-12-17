#include "Island.h"
#include "CanvasItem.h"
#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Font.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"

namespace Bay
{
struct BayControls
{
    FIsland& Game;
    UCanvas* Canvas;
    double Scale;

    void Label(const FString& Caption, Point Center, double Width, FLinearColor Color)
    {
        const double Size = FMath::Min(16., Width / FMath::Max(1., Caption.Len() * .61));
        auto Font = FSlateFontInfo(GEngine->GetMediumFont(), FMath::Max(7, FMath::RoundToInt32(Size * .78 * Scale)),
                                   TEXT("Bold"));
        FCanvasTextItem Text(Center * Scale, FText::FromString(Caption), Font, Color);
        Text.bCentreX = Text.bCentreY = true;
        Canvas->DrawItem(Text);
    }

    void Key(double X, double Y, double W, const FString& Caption, const FString& Cmd, bool Active = false)
    {
        const FBox2D Box(Point(X, Y) * Scale, Point(X + W, Y + 39) * Scale);
        Game.Buttons.Add({Box, Cmd});
        const bool Hot = Box.IsInside(Game.Mouse);
        Canvas->K2_DrawTexture(nullptr, Box.Min, Box.GetSize(), {0., 0.}, {1., 1.},
                               Dye(Hot      ? TEXT("ffda82")
                                   : Active ? TEXT("115851")
                                            : TEXT("ccf2df")));
        Label(Caption, {X + .5 * W, Y + 19.5}, W - 12, Dye(Active && !Hot ? TEXT("fff9e9") : TEXT("234441")));
    }
};

void FIsland::DrawBuilder(UCanvas* Canvas)
{
    const double Scale = FMath::Max(.35, FMath::Min(Canvas->SizeY / 900., Canvas->SizeX / 1280.));
    BayControls D{*this, Canvas, Scale};
    const double Cut = Canvas->SizeX - Scale * 479;
    auto Outline = [&](const FBox2D& Box, const FLinearColor& Tint, bool Fill) {
        const Point Min = Box.Min.ComponentMax(Point(0., 0.));
        const Point Max = Box.Max.ComponentMin(Point(Cut, double(Canvas->SizeY)));
        if (Min.X >= Max.X || Min.Y >= Max.Y) return;
        if (Fill)
            Canvas->K2_DrawTexture(nullptr, Min, Max - Min, {0., 0.}, {1., 1.},
                                   FLinearColor(Tint.R, Tint.G, Tint.B, .17f));
        Canvas->K2_DrawBox(Min, Max - Min, FMath::Max(1., 2.2 * Scale), Tint);
    };
    if (Marquee)
        Outline(FBox2D(DragStart.ComponentMin(Mouse), DragStart.ComponentMax(Mouse)), Dye(TEXT("ffda82")), true);
    auto Project = [&](const FTransform& T, FVector Size, const FLinearColor& Tint) {
        FBox2D Box(ForceInit);
        for (int I = 0; I < 8; ++I)
        {
            Point Pixel;
            FVector CornerPoint = Size * FVector((I & 1) ? .5 : -.5, (I & 2) ? .5 : -.5, (I & 4) ? 1. : 0.);
            if (PC->ProjectWorldLocationToScreen(T.TransformPosition(CornerPoint), Pixel)) Box += Pixel;
        }
        if (Box.bIsValid) Outline(Box.ExpandBy(3. * Scale), Tint, false);
    };
    if (Brush.IsEmpty())
    {
        for (const auto& Key : Selection)
            if (auto* P = Props.Find(Key)) Project(P->Transform, P->Size, Dye(TEXT("ffda82")));
        if (!Selection.Contains(Hover))
            if (auto* P = Props.Find(Hover)) Project(P->Transform, P->Size, Dye(TEXT("a8ffe2")));
    }
    else if (!Moving.IsEmpty() && Accepts(Hover, Moving))
    {
        if (auto* P = Props.Find(Hover)) Project(P->Transform, P->Size, Dye(TEXT("a8ffe2")));
    }
    else if (Placement && !Copies.IsEmpty() && Copies[0]->IsVisible())
    {
        const auto& Put = Array(Placement, TEXT("put"));
        if (Put.Num() == 1)
        {
            const auto& Size = Array(Spec(Str(Put[0]->AsObject(), TEXT("kind"))), TEXT("size"));
            Project(Copies[0]->GetComponentTransform(), 100. * FVector(At(Size, 1), At(Size, 0), At(Size, 2)),
                    Dye(PlacementError.IsEmpty() ? TEXT("a8ffe2") : TEXT("ff724f")));
        }
    }
    double Y = 84.;
    D.Key(28, Y, 144, TEXT("Quick room"), TEXT("brush:room"), Brush == TEXT("room"));
    if (Outside()) D.Key(180, Y, 148, TEXT("Project home"), TEXT("brush:project_home"), Brush == TEXT("project_home"));
    D.Key(336, Y, 140, TEXT("Search   Ctrl F"), TEXT("ask:search"));
    Y += 47.;
    if (Brush == TEXT("crest_rug") || Brush == TEXT("garden_flag") || Brush == TEXT("studio_sign"))
    {
        D.Key(28, Y, 218, TEXT("Design pattern"), TEXT("studio:open"));
        Y += 47.;
    }
    if (!Selection.IsEmpty() && Brush.IsEmpty())
    {
        D.Key(28, Y, 116, TEXT("Move   M"), TEXT("move"));
        D.Key(152, Y, 145, TEXT("Copy   Ctrl D"), TEXT("duplicate"));
        D.Key(305, Y, 171, TEXT("Save set   Ctrl S"), TEXT("saveSet"));
        Y += 47.;
        D.Key(28, Y, 116, TEXT("Pack"), TEXT("pack"));
        D.Key(152, Y, 145, TEXT("Group"), TEXT("group"));
        D.Key(305, Y, 171, TEXT("Ungroup"), TEXT("ungroup"));
        Y += 47.;
    }
    if (Brush == TEXT("project_home"))
    {
        D.Key(28, Y, 144, TEXT("Study"), TEXT("home:0"), HomeType == 0);
        D.Key(180, Y, 148, TEXT("Workshop"), TEXT("home:1"), HomeType == 1);
        D.Key(336, Y, 140, TEXT("Media room"), TEXT("home:2"), HomeType == 2);
        Y += 47.;
        D.Key(28, Y, 144, TEXT("Next plot"), TEXT("plot"));
        D.Key(180, Y, 148, TEXT("Build here"), TEXT("center"), true);
        Y += 47.;
    }
    if (Journal && !Array(Journal, TEXT("layouts")).IsEmpty())
    {
        const auto& Plans = Array(Journal, TEXT("layouts"));
        LayoutIndex = FMath::Clamp(LayoutIndex, 0, Plans.Num() - 1);
        D.Key(28, Y, 316, TEXT("Place   ") + Str(Plans[LayoutIndex]->AsObject(), TEXT("name")).Left(28),
              TEXT("layout"));
        D.Key(352, Y, 124, TEXT("Next set"), TEXT("nextSet"));
    }
}

bool FIsland::DrawDesk(UCanvas* Canvas, double Left, double Top, double Scale)
{
    if (DrawStudio(Canvas, Left, Top, Scale)) return true;
    if (Panel != TEXT("Project") && Panel != TEXT("Keypad") && Panel != TEXT("Assignment") && Panel != TEXT("Board") &&
        Panel != TEXT("Search") && Panel != TEXT("Album") && Panel != TEXT("Paste"))
        return false;
    BayControls D{*this, Canvas, Scale};
    const auto Project = Child(Projects, Corner);
    auto Row = [&](double Y, const FString& Label, const FString& Cmd, bool Active = false) {
        D.Key(Left, Top + Y, 396, Label, Cmd, Active);
    };
    auto PairKeys = [&](double Y, const FString& A, const FString& ACommand, const FString& B,
                        const FString& BCommand) {
        D.Key(Left, Top + Y, 193, A, ACommand);
        D.Key(Left + 203, Top + Y, 193, B, BCommand);
    };
    auto HeadingText = [&](double Y, const FString& Label) {
        D.Label(Label, {Left + 198, Top + Y}, 388, Dye(TEXT("115851")));
    };
    auto Pages = [&](int Count) {
        const int Total = FMath::Max(1, (Count + 9) / 10);
        Page = FMath::Clamp(Page, 0, Total - 1);
        if (Total > 1) PairKeys(617., TEXT("Previous"), TEXT("prev"), TEXT("Next"), TEXT("next"));
        return Page * 10;
    };
    if (Panel == TEXT("Paste") && PastePreview)
    {
        HeadingText(15, TEXT("Drag across the photo to crop it"));
        const Point Original(PastePreview->GetSizeX(), PastePreview->GetSizeY());
        const Point Size = Original * FMath::Min(396. / Original.X, 423. / Original.Y);
        const Point AtPixel = Point(Left + 198., Top + 257.) - Size * .5;
        PasteBounds = FBox2D(AtPixel * Scale, (AtPixel + Size) * Scale);
        Canvas->K2_DrawTexture(PastePreview, PasteBounds.Min, PasteBounds.GetSize(), Point(0., 0.), Point(1., 1.),
                               FLinearColor::White);
        const Point Unit = PasteBounds.GetSize() / Original;
        Canvas->K2_DrawBox(PasteBounds.Min + Unit * Point(PasteRect.Min.X, PasteRect.Min.Y),
                           Unit * Point(PasteRect.Width(), PasteRect.Height()), 2., Dye(TEXT("ffda82")));
        HeadingText(501, FString::Printf(TEXT("%d x %d pixels"), PasteRect.Width(), PasteRect.Height()));
        PairKeys(536., TEXT("Full picture"), TEXT("resetImage"), TEXT("Cancel"), TEXT("back"));
        Row(594., TEXT("Save to pockets    Ctrl S"), TEXT("saveImage"), true);
    }
    else if (Panel == TEXT("Project"))
    {
        Row(0, Str(Project, TEXT("name")).Left(35) + TEXT("   •   Rename"), TEXT("profile:name"));
        HeadingText(65, Str(Project, TEXT("path")).Right(55));
        PairKeys(89, TEXT("Resume   Ctrl Space"), TEXT("resume"), TEXT("Link a folder"), TEXT("ask:folder"));
        D.Key(Left, Top + 138, 193, TEXT("Workstation"), TEXT("brush:station"));
        if (Outside()) D.Key(Left + 203, Top + 138, 193, TEXT("Project home"), TEXT("brush:project_home"));
        PairKeys(187, TEXT("Research board"), TEXT("Board"), TEXT("Desk keys   Alt 0"), TEXT("Keypad"));
        HeadingText(253, TEXT("Select a shortcut for this work corner"));
        const auto Keys = CornerKeys();
        for (int I = 0; I < 6; ++I)
            D.Key(Left + I * 67, Top + 277, 61, FString::Printf(TEXT("Ctrl %d"), I + 1),
                  TEXT("slot:") + FString::FromInt(I), Keys[I] == Corner);
        Row(336,
            Flag(Project, TEXT("separate_sites")) ? TEXT("Separate website sign-ins") : TEXT("Shared website sign-ins"),
            TEXT("profile:separate_sites"));
        Row(385, TEXT("Pip model    ") + Str(Project, TEXT("model"), TEXT("Default")), TEXT("profile:model"));
        Row(434, TEXT("Pip reasoning    ") + Str(Project, TEXT("effort"), TEXT("Default")), TEXT("profile:effort"));
        Row(483, Flag(Project, TEXT("wrap")) ? TEXT("Word wrap on") : TEXT("Word wrap off"), TEXT("profile:wrap"));
        Row(532, Flag(Project, TEXT("typing")) ? TEXT("Typing sounds on") : TEXT("Typing sounds off"),
            TEXT("profile:typing"));
        PairKeys(581, TEXT("Island photos"), TEXT("Album"), TEXT("Project postcards"), TEXT("studio:postcards"));
        PairKeys(630, TEXT("Search projects"), TEXT("Search"), TEXT("Patterns"), TEXT("studio:open"));
    }
    else if (Panel == TEXT("Keypad"))
    {
        HeadingText(16, Str(Project, TEXT("name")));
        for (int I = 0; I < 9; ++I)
        {
            const double Y = Top + 51. + I * 56.;
            D.Key(Left, Y, 258, FString::Printf(TEXT("Alt %d    "), I + 1) + Str(DeskBinding(I), TEXT("label")),
                  TEXT("key:") + FString::FromInt(I));
            D.Key(Left + 268, Y, 128, TEXT("Assign"), TEXT("editkey:") + FString::FromInt(I));
        }
        HeadingText(591, TEXT("These nine keys follow this project"));
    }
    else if (Panel == TEXT("Assignment"))
    {
        HeadingText(16, FString::Printf(TEXT("Alt %d     "), DeskEdit + 1) + Str(DeskBinding(DeskEdit), TEXT("label")));
        static const TCHAR* Actions[] = {TEXT("resume"), TEXT("browser"), TEXT("editor"),   TEXT("codex"),
                                         TEXT("board"),  TEXT("drawer"),  TEXT("projects"), TEXT("bag"),
                                         TEXT("find"),   TEXT("web"),     TEXT("draft"),    TEXT("item"),
                                         TEXT("album"),  TEXT("t3"),      TEXT("clear"),    TEXT("corner")};
        static const TCHAR* Labels[] = {
            TEXT("Resume"), TEXT("Browser"),       TEXT("Workbench"),     TEXT("Pip"),
            TEXT("Board"),  TEXT("Project files"), TEXT("Work corners"),  TEXT("Pockets"),
            TEXT("Find"),   TEXT("Website set"),   TEXT("Draft for Pip"), TEXT("Held item"),
            TEXT("Photos"), TEXT("Windows"),       TEXT("Clear key"),     TEXT("This corner")};
        for (int I = 0; I < UE_ARRAY_COUNT(Actions); ++I)
            D.Key(Left + (I % 2) * 203, Top + 57 + (I / 2) * 54, 193, Labels[I], FString(TEXT("keybind:")) + Actions[I],
                  Str(DeskBinding(DeskEdit), TEXT("action")) == Actions[I]);
        Row(514, TEXT("Edit the key label"), TEXT("caption"));
        HeadingText(590, TEXT("A draft opens for review before sending"));
    }
    else if (Panel == TEXT("Board"))
    {
        HeadingText(16, Str(Project, TEXT("name")));
        PairKeys(43, TEXT("Write a note"), TEXT("ask:addnote"), TEXT("Pin held item"), TEXT("reference"));
        const auto& Cards = Array(Child(Project, TEXT("board")), TEXT("cards"));
        const int Start = Pages(Cards.Num());
        if (Cards.IsEmpty()) HeadingText(170, TEXT("Hold a file or web link to pin a reference"));
        for (int I = Start; I < FMath::Min(Start + 10, Cards.Num()); ++I)
        {
            auto O = Cards[I]->AsObject();
            const double Y = Top + 105 + (I - Start) * 48;
            D.Key(Left, Y, 300, Str(O, TEXT("title"), Str(O, TEXT("note"))).Left(40),
                  TEXT("card:") + FString::FromInt(I));
            D.Key(Left + 310, Y, 86, TEXT("Unpin"), TEXT("unpin:") + FString::FromInt(I));
        }
    }
    else if (Panel == TEXT("Search") || Panel == TEXT("Album"))
    {
        const bool Album = Panel == TEXT("Album");
        if (!Album)
            Row(0, Query.IsEmpty() ? TEXT("Search projects and items") : Query.Left(44), TEXT("ask:search"));
        else
            PairKeys(0, TEXT("Import photo"), TEXT("app:import"), TEXT("Open camera"), TEXT("Camera"));
        TArray<TPair<FString, FString>> Results;
        if (!Album)
            for (const auto& It : Projects->Values)
            {
                const auto Name = Str(It.Value->AsObject(), TEXT("name"));
                if (Query.IsEmpty() || Name.Contains(Query))
                    Results.Emplace(TEXT("Project   ") + Name, TEXT("corner:") + FString(It.Key));
            }
        for (const auto& It : Objects->Values)
        {
            FString Key(It.Key);
            if ((Album && KindOf(Key) == TEXT("photo")) ||
                (!Album && (Query.IsEmpty() || Title(Key).Contains(Query) || KindOf(Key).Contains(Query))))
                Results.Emplace(Title(Key), (Album ? TEXT("use:") : TEXT("inspect:")) + Key);
        }
        const int Start = Pages(Results.Num());
        for (int I = Start; I < FMath::Min(Start + 10, Results.Num()); ++I)
            Row(59 + (I - Start) * 51, Results[I].Key.Left(44), Results[I].Value);
    }
    return true;
}
} // namespace Bay
