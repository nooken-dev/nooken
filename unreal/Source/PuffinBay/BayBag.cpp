#include "BayUI.h"
#include "Engine/GameViewportClient.h"
#include "Engine/Texture2D.h"
#include "Engine/World.h"
#include "Framework/Application/SlateApplication.h"
#include "GameFramework/PlayerController.h"
#include "InputCoreTypes.h"
#include "Widgets/Input/SEditableTextBox.h"
#include "Widgets/Layout/SConstraintCanvas.h"
#include "Widgets/SViewport.h"

namespace Bay
{
namespace Pocket
{
constexpr int Cards = 18, Files = 12, Targets = 5, Results = 6;
static const TCHAR* const Categories[] = {TEXT("All"),     TEXT("Files"), TEXT("Computers"),
                                          TEXT("Devices"), TEXT("Homes"), TEXT("Storage")};

static FString Parent(const Obj& O)
{
    const FString Holder = Str(O, TEXT("holder"));
    return !Holder.IsEmpty() ? Holder : Str(O, TEXT("on"));
}

static FString Outer(const FIsland& G, FString Key)
{
    for (int Level = 0; Level < 64; ++Level)
    {
        const FString Next = Parent(G.Item(Key));
        if (Next.IsEmpty() || Next == Key) break;
        Key = Next;
    }
    return Key;
}

static FString Where(const FIsland& G, const FString& Key)
{
    const auto O = G.Item(Key);
    const FString Holder = Parent(O);
    if (Holder.IsEmpty()) return G.Title(Str(O, TEXT("area"), TEXT("bay")));
    const FString Root = Outer(G, Key);
    if (Holder == TEXT("bag")) return TEXT("Pockets");
    return G.Title(Holder) + TEXT("   \u00b7   ") +
           (Root == TEXT("bag") ? FString(TEXT("Pockets")) : G.Title(Str(G.Item(Root), TEXT("area"), TEXT("bay"))));
}

static bool File(const FIsland& G, const FString& Kind)
{
    return Flag(G.Spec(Kind), TEXT("file")) || Kind == TEXT("link") || Kind == TEXT("code_pin");
}

static bool Category(const FIsland& G, const FString& Kind, int Index)
{
    switch (Index)
    {
    case 1:
        return File(G, Kind);
    case 2:
        return Kind == TEXT("computer");
    case 3:
        return Kind == TEXT("printer") || Kind == TEXT("hub") || Kind == TEXT("fan") || Kind == TEXT("tv") ||
               Kind == TEXT("wall_cinema") || Kind == TEXT("radio") || Kind == TEXT("computer");
    case 4:
        return Flag(G.Spec(Kind), TEXT("room"));
    case 5:
        return Kind == TEXT("cabinet") || Num(G.Spec(Kind), TEXT("capacity")) > 1;
    default:
        return true;
    }
}

static bool Storage(const Obj& Info)
{
    if (Num(Info, TEXT("capacity")) <= 1) return false;
    for (const auto& Accept : Array(Info, TEXT("accept")))
        if (Accept->AsString() == TEXT("file") || Accept->AsString() == TEXT("small")) return true;
    return false;
}

static void Visit(FIsland& G, const FString& Key)
{
    const FString Root = Outer(G, Key);
    const auto O = G.Item(Root);
    if (!O) return;
    const double Angle = Num(O, TEXT("yaw"));
    const double Depth = At(Array(G.Spec(G.KindOf(Root)), TEXT("size")), 1);
    const auto Spot = XY(O) + Rotate(Point(0., Depth * .5 + .85), -Angle);
    G.Travel(Str(O, TEXT("area"), TEXT("bay")));
    if (G.Shore(Spot)) G.Player = G.Native.Move(G.Area, Spot, Point::ZeroVector);
    G.Heading = Angle + UE_DOUBLE_PI;
    G.Orbit = Angle;
    G.Camera(0., true);
    G.Save();
    G.Toast(G.Title(Key) + TEXT("   \u00b7   ") + Where(G, Key));
}
} // namespace Pocket

struct FBagState
{
    FString Search, FileFilter, DestinationFilter, Source = TEXT("bag"), Destination, Anchor;
    int Category = 0, TargetPage = 0, Count = 0;
    bool Anywhere = false, Confirm = false, Submit = false;
    Obj LastMove;
    TMap<FString, FString> Selected;
    TArray<FString> Keys, Places;
    TMap<FString, int> Free;
    double Revision = -1.;
    FString CachedPanel, CachedQuery;
    FBox2D Fields[2]{FBox2D(ForceInit), FBox2D(ForceInit)};
    FBox2D DestinationBox{ForceInit};
    TMap<FString, TPair<FString, FString>> Captions;
    double CaptionScale = 0.;

    FString& Filter(FIsland& G, bool DestinationSearch = false)
    {
        if (DestinationSearch) return DestinationFilter;
        if (G.Panel == TEXT("Find")) return G.Query;
        return G.Panel == TEXT("Organize") ? FileFilter : Search;
    }

    void Refresh(FIsland& G)
    {
        const double Current = Num(G.State, TEXT("revision"));
        const FString& Text = Filter(G);
        if (Revision == Current && CachedPanel == G.Panel && CachedQuery == Text) return;
        CachedPanel = G.Panel;
        CachedQuery = Text;
        Revision = Current;
        Keys.Reset();
        Places.Reset();
        Captions.Reset();
        Free.Reset();
        const bool Organize = G.Panel == TEXT("Organize"), Locate = G.Panel == TEXT("Find");
        const FString Needle = Text.TrimStartAndEnd();
        const bool All = Locate || (Organize && Anywhere);
        const FString From = Organize ? Source : FString(TEXT("bag"));
        Count = 0;
        TMap<FString, int> Used, Rank;
        if (Organize && (Anywhere || From != TEXT("bag"))) Places.Add(TEXT("bag"));
        for (const auto& Pair : G.Objects->Values)
        {
            const Obj O = Pair.Value->AsObject();
            const FString Holder = Str(O, TEXT("holder"));
            if (!All && !Organize && Holder != From) continue;
            const FString Key(Pair.Key), Kind = Str(O, TEXT("kind"));
            const Obj Info = G.Spec(Kind);
            if (Organize)
            {
                if (!Holder.IsEmpty()) ++Used.FindOrAdd(Holder);
                if ((Anywhere || Key != From) && Pocket::Storage(Info)) Places.Add(Key);
                if (!Pocket::File(G, Kind)) continue;
            }
            if ((!All && Holder != From) || (Locate && !Pocket::Category(G, Kind, Category))) continue;
            ++Count;
            if (!Needle.IsEmpty())
            {
                const FString Label = G.Title(Key) + TEXT(" ") + Str(Info, TEXT("name")) + TEXT(" ") + Kind +
                                      TEXT(" ") + Pocket::Where(G, Key) + TEXT(" ") + Str(O, TEXT("filename")) +
                                      TEXT(" ") + Str(O, TEXT("relative"));
                if (!Label.Contains(Needle)) continue;
            }
            Keys.Add(Key);
            if (Locate)
                Rank.Add(Key, Pocket::File(G, Kind) ? 0
                              : Kind == TEXT("computer") || Flag(Info, TEXT("room")) || Kind == TEXT("printer") ||
                                      Kind == TEXT("usb") || Kind == TEXT("hub") || Kind == TEXT("tv") ||
                                      Kind == TEXT("wall_cinema")
                                  ? 1
                              : !Str(O, TEXT("name")).IsEmpty() ? 2
                                                                : 3);
        }
        if (All)
        {
            TMap<FString, FString> Names;
            for (const auto& Key : Keys)
                Names.Add(Key, G.Title(Key));
            Keys.Sort([&](const auto& A, const auto& B) {
                if (Locate && Rank[A] != Rank[B]) return Rank[A] < Rank[B];
                return Names[A].Compare(Names[B], ESearchCase::IgnoreCase) < 0;
            });
        }
        else
            Keys.Sort([&](const auto& A, const auto& B) {
                return Num(G.Item(A), TEXT("slot")) < Num(G.Item(B), TEXT("slot"));
            });
        if (!Organize) return;
        for (const auto& Place : Places)
            Free.Add(Place, Place == TEXT("bag")
                                ? MAX_int32
                                : int(Num(G.Spec(G.KindOf(Place)), TEXT("capacity"))) - Used.FindRef(Place));
        const FString Match = DestinationFilter.TrimStartAndEnd();
        if (!Match.IsEmpty())
            Places.RemoveAll([&](const auto& Key) {
                return !(G.Title(Key) + TEXT(" ") + G.KindOf(Key) + TEXT(" ") + Pocket::Where(G, Key)).Contains(Match);
            });
        auto Order = [&](const auto& Key) { return Key == TEXT("bag") ? 0 : G.KindOf(Key) == TEXT("usb") ? 1 : 2; };
        Places.Sort([&](const auto& A, const auto& B) {
            if (Order(A) != Order(B)) return Order(A) < Order(B);
            return G.Title(A).Compare(G.Title(B), ESearchCase::IgnoreCase) < 0;
        });
    }

    void Clear()
    {
        Confirm = false;
        Selected.Reset();
        Anchor.Reset();
    }

    bool AllChecked() const
    {
        return !Keys.IsEmpty() &&
               !Keys.ContainsByPredicate([this](const FString& Key) { return !Selected.Contains(Key); });
    }

    void Pick(FIsland& G, const FString& Key, bool Extend)
    {
        const int First = Keys.IndexOfByKey(Anchor), Last = Keys.IndexOfByKey(Key);
        if (Last < 0) return;
        Confirm = false;
        if (Extend && First >= 0)
        {
            for (int I = FMath::Min(First, Last); I <= FMath::Max(First, Last); ++I)
                Selected.Add(Keys[I], Pocket::Parent(G.Item(Keys[I])));
        }
        else if (!Selected.Remove(Key))
            Selected.Add(Key, Pocket::Parent(G.Item(Key)));
        Anchor = Key;
    }

    bool Valid(const FIsland& G) const
    {
        for (const auto& It : Selected)
            if (!G.Item(It.Key) || Pocket::Parent(G.Item(It.Key)) != It.Value || !Pocket::File(G, G.KindOf(It.Key)))
                return false;
        return true;
    }

    int Ready(const FIsland& G, FString& Status) const
    {
        Status = TEXT("Select files to move or export.");
        if (Selected.IsEmpty()) return 0;
        Status = TEXT("The selection changed. Select the files again.");
        if (!Valid(G)) return 0;
        Status = TEXT("Choose a destination.");
        if (!Places.Contains(Destination)) return 0;
        int Needed = 0;
        for (const auto& Pair : Selected)
        {
            if (Pair.Value == Destination) continue;
            if (!G.Accepts(Destination, Pair.Key))
            {
                Status = TEXT("Choose storage for these file types.");
                return 0;
            }
            ++Needed;
        }
        if (!Needed)
            Status = TEXT("These files are already here.");
        else if (Needed > Free.FindRef(Destination))
            Status = TEXT("Choose somewhere with more room.");
        else
        {
            Status = FString::Printf(TEXT("%d file%s ready to move"), Needed, Needed == 1 ? TEXT("") : TEXT("s"));
            return Needed;
        }
        return 0;
    }

    void Move(FIsland& G)
    {
        FString Status;
        const int CountToMove = Ready(G, Status);
        if (!CountToMove)
        {
            G.Toast(Status);
            return;
        }
        // Submit all locations as one revision. A rejected move leaves every
        // original object intact, including those in different containers.
        List Put;
        TArray<FString> Moved;
        TSet<int> Slots;
        for (const auto& Key : G.Inside(Destination))
            Slots.Add(int(Num(G.Item(Key), TEXT("slot"))));
        int Slot = 0;
        for (const auto& Pair : Selected)
        {
            if (Pair.Value == Destination) continue;
            while (Slots.Contains(Slot))
                ++Slot;
            auto O = Copy(G.Item(Pair.Key));
            for (const FString Name : {TEXT("x"), TEXT("y"), TEXT("z"), TEXT("yaw")})
                O->SetNumberField(Name, 0.);
            O->SetStringField(TEXT("on"), TEXT(""));
            O->SetStringField(TEXT("group"), TEXT(""));
            O->SetStringField(TEXT("area"), TEXT("bay"));
            O->SetStringField(TEXT("holder"), Destination);
            O->SetNumberField(TEXT("slot"), Slot++);
            Put.Add(Field(O).Value);
            Moved.Add(Pair.Key);
        }
        const Obj Patch = Json({{TEXT("put"), Put}});
        if (!G.Commit(Patch)) return;
        LastMove = Patch;
        Clear();
        if (!G.Testing) G.Audio(TEXT("fx/drop"), .55 * Num(G.Settings, TEXT("effects"), 1.));
        G.Toast(FString::Printf(TEXT("%d file%s moved to %s"), CountToMove, CountToMove == 1 ? TEXT("") : TEXT("s"),
                                *G.Title(Destination)));
        if (G.KindOf(Destination) == TEXT("sorter") && Flag(G.Item(Destination), TEXT("automatic")))
            G.SortDelivery(Destination, Moved);
    }

    bool CanUndo(const FIsland& G) const { return LastMove && !G.Undo.IsEmpty() && G.Undo.Last().Value == LastMove; }
};

namespace Pocket
{
static void FocusFilter(FIsland& G, bool Destination)
{
    if (G.Testing || G.Entry || !G.Bag || !FSlateApplication::IsInitialized()) return;
    auto* Viewport = G.Owner->GetWorld()->GetGameViewport();
    if (!Viewport) return;
    const FBox2D Box = G.Bag->Fields[Destination ? 1 : 0];
    if (!Box.bIsValid) return;
    // The field is a real Slate edit control for selection, paste and IME.
    // Convert from the canvas' physical coordinates to the viewport's units.
    FIntPoint Size;
    G.PC->GetViewportSize(Size.X, Size.Y);
    const auto Surface = Viewport->GetGameViewportWidget();
    const double Ratio = Surface && Size.X > 0 ? Surface->GetCachedGeometry().GetLocalSize().X / Size.X : 1.;
    const double Height = Box.GetSize().Y * Ratio;
    const double Inset = Height * .28;
    const FMargin Placement(Box.Min.X * Ratio + Inset, Box.Min.Y * Ratio, Box.GetSize().X * Ratio - 2. * Inset, Height);
    static const auto Font =
        MakeShared<FCompositeFont>(FName(TEXT("Bold")), FPaths::ProjectContentDir() / TEXT("Interface/Nunito700.ttf"),
                                   EFontHinting::AutoLight, EFontLoadingPolicy::LazyLoad);
    static const auto Style = FEditableTextBoxStyle()
                                  .SetBackgroundImageNormal(FSlateNoResource())
                                  .SetBackgroundImageHovered(FSlateNoResource())
                                  .SetBackgroundImageFocused(FSlateNoResource())
                                  .SetPadding(FMargin(0))
                                  .SetForegroundColor(Tone::Ink);
    G.Prompt = Destination ? TEXT("bagfilter-destination") : TEXT("bagfilter");
    const TWeakPtr<FIsland> Weak = G.Owner->Game;
    G.InputLayer =
        SNew(SConstraintCanvas).Visibility(EVisibility::SelfHitTestInvisible) +
        SConstraintCanvas::Slot()
            .Anchors(FAnchors(0, 0))
            .Alignment(Point(0, 0))
            .Offset(Placement)[SAssignNew(G.Entry, SEditableTextBox)
                                   .Style(&Style)
                                   .Text(FText::FromString(G.Bag->Filter(G, Destination)))
                                   .Font(FSlateFontInfo(Font, float(FMath::Max(5., Height * .296875))))
                                   .SelectAllTextWhenFocused(true)
                                   .OnKeyDownHandler_Lambda([Weak](const FGeometry&, const FKeyEvent& Key) {
                                       if (Key.GetKey() != EKeys::Escape) return FReply::Unhandled();
                                       if (auto Game = Weak.Pin()) Game->EntryResult = -1;
                                       return FReply::Handled();
                                   })
                                   .OnTextChanged_Lambda([Weak, Destination](const FText& Text) {
                                       if (auto Game = Weak.Pin(); Game && Game->Bag)
                                       {
                                           Game->Bag->Filter(*Game, Destination) = Text.ToString().Left(256);
                                           Game->Bag->Revision = -1.;
                                           if (Destination)
                                               Game->Bag->TargetPage = 0;
                                           else
                                               Game->Page = 0;
                                       }
                                   })
                                   .OnTextCommitted_Lambda([Weak, Destination](const FText&, ETextCommit::Type Reason) {
                                       if (auto Game = Weak.Pin(); Game && Game->Bag)
                                       {
                                           if (Reason == ETextCommit::OnEnter && !Destination) Game->Bag->Submit = true;
                                           Game->EntryResult = -1;
                                       }
                                   })];
    Viewport->AddViewportWidgetContent(G.InputLayer.ToSharedRef(), 100);
    FSlateApplication::Get().SetKeyboardFocus(G.Entry, EFocusCause::SetDirectly);
}
} // namespace Pocket

bool FIsland::BagInput()
{
    if (Panel != TEXT("Pockets") && Panel != TEXT("Find") && Panel != TEXT("Organize"))
    {
        if (Bag && Navigation.IsEmpty()) Bag.Reset();
        return false;
    }
    if (!Bag) return false;
    const auto Press = [this](const FKey& Key) { return PC->WasInputKeyJustPressed(Key); };
    if (Entry)
    {
        if (!Prompt.StartsWith(TEXT("bagfilter"))) return false;
        if (Press(EKeys::Escape))
        {
            CancelEntry();
            return true;
        }
        if (Press(EKeys::LeftMouseButton) || EntryResult < 0)
            CancelEntry();
        else
            return false;
    }
    if (Bag->Submit)
    {
        Bag->Submit = false;
        Bag->Refresh(*this);
        if (!Bag->Keys.IsEmpty() && Panel != TEXT("Organize"))
        {
            const auto Key = Bag->Keys[0];
            if (Panel == TEXT("Find") && Pocket::Outer(*this, Key) != TEXT("bag"))
                Pocket::Visit(*this, Key);
            else
                Interact(Key, true);
        }
        return true;
    }
    if (Bag->Confirm && Press(EKeys::Escape))
    {
        Bag->Confirm = false;
        return true;
    }
    const bool Ctrl = PC->IsInputKeyDown(EKeys::LeftControl) || PC->IsInputKeyDown(EKeys::RightControl);
    if (Ctrl && Press(EKeys::F))
        Action(TEXT("bag:filter"));
    else if (Ctrl && Panel == TEXT("Organize") && Press(EKeys::A))
        Action(TEXT("bag:all"));
    else if (Ctrl && Panel == TEXT("Organize") && Press(EKeys::Z))
        Action(TEXT("bag:undo"));
    else if (Press(EKeys::PageUp))
        Action(TEXT("prev"));
    else if (Press(EKeys::PageDown))
        Action(TEXT("next"));
    else
        return false;
    return true;
}

bool FIsland::BagAction(const FString& Name, const FString& Value)
{
    if ((Name == TEXT("next") || Name == TEXT("prev")) && Bag && Panel == TEXT("Organize") &&
        Bag->DestinationBox.IsInside(Mouse))
    {
        Bag->TargetPage += Name == TEXT("next") ? 1 : -1;
        return true;
    }
    if (Name != TEXT("bag")) return false;
    if (!Bag) Bag = MakeShared<FBagState>();
    auto& B = *Bag;
    if (Value == TEXT("organize"))
    {
        B.Source = Panel == TEXT("Contents") ? Selected : FString(TEXT("bag"));
        B.Clear();
        B.LastMove.Reset();
        B.Destination.Reset();
        B.DestinationFilter.Reset();
        B.FileFilter.Reset();
        B.Anywhere = false;
        B.TargetPage = 0;
        B.Revision = -1.;
        Open(TEXT("Organize"));
        return true;
    }
    if (Value == TEXT("find"))
    {
        Query.Reset();
        B.Category = 0;
        Open(TEXT("Find"));
        return true;
    }
    if (Value == TEXT("filter") || Value == TEXT("destination"))
    {
        Pocket::FocusFilter(*this, Value == TEXT("destination"));
        return true;
    }
    if (Value == TEXT("reset") || Value == TEXT("resetTargets"))
    {
        const bool Targets = Value == TEXT("resetTargets");
        B.Filter(*this, Targets).Reset();
        if (Targets)
            B.TargetPage = 0;
        else
            Page = 0;
        B.Revision = -1.;
        return true;
    }
    if (Value.StartsWith(TEXT("category:")))
    {
        B.Category = FMath::Clamp(FCString::Atoi(*Value.Mid(9)), 0, 5);
        Page = 0;
        B.Revision = -1.;
        return true;
    }
    if (Value.StartsWith(TEXT("visit:")))
    {
        Pocket::Visit(*this, Value.Mid(6));
        return true;
    }
    if (Value == TEXT("quick"))
    {
        Open(TEXT("Search"));
        Ask(TEXT("search"), Query);
        return true;
    }
    if (Panel != TEXT("Organize")) return true;
    B.Refresh(*this);
    if (Value == TEXT("scope"))
    {
        B.Anywhere = !B.Anywhere;
        B.Revision = -1.;
        Page = B.TargetPage = 0;
    }
    else if (Value.StartsWith(TEXT("pick:")))
        B.Pick(*this, Value.Mid(5), PC->IsInputKeyDown(EKeys::LeftShift) || PC->IsInputKeyDown(EKeys::RightShift));
    else if (Value == TEXT("clear"))
        B.Clear();
    else if (Value == TEXT("all"))
    {
        const bool All = B.AllChecked();
        for (const auto& Key : B.Keys)
        {
            if (All)
                B.Selected.Remove(Key);
            else
                B.Selected.Add(Key, Pocket::Parent(Item(Key)));
        }
        B.Confirm = false;
        B.Anchor.Reset();
    }
    else if (Value == TEXT("targetNext"))
        ++B.TargetPage;
    else if (Value == TEXT("targetPrev"))
        --B.TargetPage;
    else if (Value.StartsWith(TEXT("target:")))
        B.Destination = Value.Mid(7);
    else if (Value == TEXT("move"))
        B.Move(*this);
    else if (Value == TEXT("undo") && B.CanUndo(*this))
    {
        History(false);
        B.Clear();
    }
    else if (Value == TEXT("cancel"))
        B.Confirm = false;
    else if ((Value == TEXT("archive") || Value == TEXT("confirm") || Value == TEXT("export")) && !B.Selected.IsEmpty())
    {
        if (!B.Valid(*this))
        {
            B.Confirm = false;
            Toast(TEXT("The selection changed. Select the files again."));
            return true;
        }
        if (Value == TEXT("archive"))
            B.Confirm = true;
        else if (Value == TEXT("confirm") && B.Confirm)
        {
            Obj Shelve = Json();
            for (const auto& It : B.Selected)
                Shelve->SetStringField(It.Key, Pocket::Where(*this, It.Key));
            if (Commit(Json({{TEXT("shelve"), Shelve}})))
            {
                B.Clear();
                Toast(TEXT("Moved to Island Archive"));
            }
        }
        else if (Value == TEXT("export"))
        {
            List Files;
            for (const auto& It : B.Selected)
            {
                if (KindOf(It.Key) == TEXT("code_pin"))
                {
                    Toast(TEXT("Deselect source pins before exporting."));
                    return true;
                }
                Files.Add(Field(Item(It.Key)).Value);
            }
            Outgoing = Json({{TEXT("items"), Files}});
            Ask(TEXT("exportpath"), FString(FPlatformProcess::UserDir()) / TEXT("Puffin Bay files.zip"));
        }
    }
    return true;
}

namespace Pocket
{
using namespace Tone;
static const auto Hover = Dye(TEXT("ffedba"));

static void ButtonAt(Painter& D, double X, double Y, double W, const FString& Label, const FString& Command,
                     const FString& Glyph, FLinearColor Bg = Fog, FLinearColor Fg = Ink, double H = 47.,
                     double Size = 18., bool Enabled = true)
{
    const bool Hot = Enabled && D.Hit(X, Y, W, H, Command);
    if (!Enabled) Fg = Soft;
    D.Box(X, Y, W, H, Hot ? Hover : Enabled ? Bg : Fog, 17);
    const FLinearColor Color = Hot ? Ink : Fg;
    const bool Icon = !Glyph.IsEmpty();
    const double Width = FMath::Min(D.Measure(Label, Size), W - (Icon ? 47. : 12.));
    const double Left = X + (W - Width - (Icon ? 32. : 0.)) * .5;
    if (Icon) D.Glyph(Glyph, Left, Y + H * .5 - 12., 24, Color);
    D.Label(Label, Left + (Icon ? 32. : 0.), Y + H * .5, Size, Color, false, Width);
}

static void SearchField(Painter& D, double X, double Y, double W, const FString& Placeholder, bool Destination = false)
{
    auto& G = D.G;
    auto& B = *G.Bag;
    const FString& Text = B.Filter(G, Destination);
    const bool Editing = G.Entry && G.Prompt == (Destination ? TEXT("bagfilter-destination") : TEXT("bagfilter"));
    B.Fields[Destination ? 1 : 0] = FBox2D(Point(X, Y) * D.Scale, Point(X + W, Y + 48) * D.Scale);
    const bool Hot = D.Hit(X, Y, W, 48, Destination ? TEXT("bag:destination") : TEXT("bag:filter"));
    D.Box(X, Y, W, 48, Hot || Editing ? Teal : Dye(TEXT("d5dfd0")), 17);
    D.Box(X + 1, Y + 1, W - 2, 46, White, 16);
    if (Editing) return;
    if (Text.IsEmpty())
        D.Label(Placeholder, X + 14, Y + 24, 19, Dye(TEXT("899d99")), false, W - 24, false);
    else
    {
        D.Label(Text, X + 14, Y + 24, 19, Ink, false, W - 62, false);
        D.Round(TEXT("close"), Destination ? TEXT("bag:resetTargets") : TEXT("bag:reset"), X + W - 39, Y + 8, 32);
    }
}

static void Image(Painter& D, const FString& Key, double X, double Y, double W, double H)
{
    if (Key == TEXT("bag"))
    {
        D.Badge(TEXT("bag"), X, Y, H);
        return;
    }
    const Obj O = D.G.Item(Key);
    const FString Kind = Str(O, TEXT("kind"));
    if (Kind == TEXT("photo") && !Str(O, TEXT("asset")).IsEmpty())
    {
        const auto File = D.G.Profile / TEXT("Objects") / Str(O, TEXT("asset")) / TEXT("thumb.png");
        if (auto* Texture = D.G.Picture(File))
        {
            D.FitImage(Texture, X, Y, W, H);
            return;
        }
    }
    D.Icon(Kind, int(Num(O, TEXT("style"))), X + (W - H) * .5, Y, H);
}

// Preserve file extensions and distinguishing suffixes in long labels.
static TPair<FString, FString> Caption(Painter& D, FString Text, double Width)
{
    Text.ReplaceInline(TEXT("\n"), TEXT(" "));
    Text.ReplaceInline(TEXT("\r"), TEXT(" "));
    Text.ReplaceInline(TEXT("\t"), TEXT(" "));
    if (D.Measure(Text, 16) <= Width) return {Text, FString()};
    auto Fit = [&](bool End, double Limit) {
        int Low = 0, High = Text.Len();
        while (Low < High)
        {
            const int N = (Low + High + 1) / 2;
            if (D.Measure(End ? Text.Right(N) : Text.Left(N), 16) <= Limit)
                Low = N;
            else
                High = N - 1;
        }
        return Low;
    };
    const int Head = Fit(false, Width), Tail = Fit(true, Width);
    if (Head + Tail >= Text.Len())
    {
        int Break = Head;
        for (int I = Head; I > 0 && I >= Text.Len() - Tail; --I)
            if (FString(TEXT(" -_/")).Contains(Text.Mid(I - 1, 1)))
            {
                Break = I;
                break;
            }
        return {Text.Left(Break).TrimEnd(), Text.Mid(Break).TrimStart()};
    }
    return {Text.Left(Head).TrimEnd(),
            FString(TEXT("\u2026")) + Text.Right(Fit(true, Width - D.Measure(TEXT("\u2026"), 16) - 1.)).TrimStart()};
}

static void Grid(Painter& D, double X, double Y, bool Organize)
{
    auto& G = D.G;
    auto& B = *G.Bag;
    const int N = Organize ? Files : Cards, Columns = Organize ? 4 : 6;
    const double W = Organize ? 179. : 143., H = Organize ? 144. : 128.;
    if (B.CaptionScale != D.Scale)
    {
        B.CaptionScale = D.Scale;
        B.Captions.Reset();
    }
    G.Page = FMath::Clamp(G.Page, 0, FMath::Max(0, (B.Keys.Num() - 1) / N));
    if (B.Keys.IsEmpty())
        D.Label(Organize ? TEXT("No matching files here.") : TEXT("No matches here."), X + 4, Y + 19, 19, Soft);
    for (int I = 0; I < N && G.Page * N + I < B.Keys.Num(); ++I)
    {
        const FString& Key = B.Keys[G.Page * N + I];
        const double L = X + (I % Columns) * (W + 10), T = Y + (I / Columns) * (H + 10);
        const bool On = Organize && B.Selected.Contains(Key);
        const bool Hot = D.Hit(L, T, W, H, (Organize ? FString(TEXT("bag:pick:")) : FString(TEXT("inspect:"))) + Key);
        if (Hot)
            D.Tip(G.Title(Key) + TEXT("   \u00b7   ") + Where(G, Key) +
                      (Organize ? TEXT("") : TEXT("   \u00b7   Drag onto the island")),
                  L, T, W, H);
        if (On) D.Box(L, T, W, H, Teal, 19);
        const double Pad = On ? 2. : 0.;
        D.Box(L + Pad, T + Pad, W - Pad * 2, H - Pad * 2, On ? Mint : Hot ? Hover : G.Hand == Key ? Sun : White, 19);
        auto* Lines = B.Captions.Find(Key);
        if (!Lines) Lines = &B.Captions.Add(Key, Caption(D, G.Title(Key), W - 14.));
        const bool Two = !Lines->Value.IsEmpty();
        const double Fh = Organize ? (Two ? 66. : 83.) : (Two ? 67. : 76.);
        Image(D, Key, L + 7, T + (Two ? 8. : 12.), W - 14, Fh);
        const double TextY = T + (Two ? 86. : 103.);
        D.Label(Lines->Key, L + W * .5, TextY, 16, Ink, true, W - 9);
        if (Two) D.Label(Lines->Value, L + W * .5, TextY + 22, 16, Ink, true, W - 9);
        if (Organize)
        {
            D.Label(B.Anywhere ? Where(G, Key) : Str(G.Spec(G.KindOf(Key)), TEXT("name")), L + W * .5, T + 129, 14,
                    Soft, true, W - 14, false);
            if (On)
            {
                D.Box(L + W - 35, T + 7, 28, 28, Pine, 14);
                D.Glyph(TEXT("check"), L + W - 30, T + 12, 18, White);
            }
        }
        else if (const int Slot = G.QuickSlots.IndexOfByKey(Key); Slot >= 0)
        {
            D.Box(L + W - 37, T + 5, 32, 27, Dark, 14);
            D.Label(FString::FromInt(Slot + 1), L + W - 21, T + 18, 13, White, true);
        }
    }
}

static void Pages(Painter& D, double X, double Y, int Count, int PerPage, bool Show = false)
{
    if (Count <= PerPage && !Show) return;
    const int Start = D.G.Page * PerPage;
    D.Round(TEXT("left"), Start ? TEXT("prev") : TEXT("block"), X, Y, 41, Fog, Start ? Pine : Soft);
    D.Label(Count ? FString::Printf(TEXT("%d \u2013 %d of %d"), Start + 1, FMath::Min(Start + PerPage, Count), Count)
                  : FString(TEXT("0 files")),
            X + 115, Y + 20, 16, Soft, true, 137);
    D.Round(TEXT("right"), Start + PerPage < Count ? TEXT("next") : TEXT("block"), X + 189, Y, 41, Fog,
            Start + PerPage < Count ? Pine : Soft);
}

static void DrawPockets(Painter& D, double X, double Y)
{
    auto& G = D.G;
    const auto& B = *G.Bag;
    const double Width = FMath::Max(81., D.Measure(FString::FromInt(B.Count) + TEXT(" items"), 16) + 24.);
    D.Box(X + 908 - Width, Y + 113, Width, 31, Mint, 16);
    D.Label(FString::Printf(TEXT("%d item%s"), B.Count, B.Count == 1 ? TEXT("") : TEXT("s")), X + 908 - Width * .5,
            Y + 128, 16, Pine, true, Width - 12);
    const double Right = X + 898 - Width;
    const bool Held = !G.Hand.IsEmpty();
    if (Held) ButtonAt(D, Right - 151, Y + 106, 151, TEXT("Free hands"), TEXT("stow"), TEXT("bag"));
    const double Left = Right - 139 - (Held ? 161. : 0.);
    ButtonAt(D, Left, Y + 106, 139, TEXT("Organize"), TEXT("bag:organize"), TEXT("group"), Mint, Pine, 45);
    SearchField(D, X, Y + 105, Left - X - 10, TEXT("Find something in your pockets"));
    Grid(D, X, Y + 167, false);
    Pages(D, X + 339, Y + 591, B.Keys.Num(), Cards);
    const double Row = Y + 655;
    ButtonAt(D, X, Row, 156, TEXT("Bring files"), TEXT("app:import"), TEXT("download"), Pine, White);
    ButtonAt(D, X + 164, Row, 175, TEXT("Write a note"), TEXT("app:note"), TEXT("edit"), Mint, Pine);
    ButtonAt(D, X + 347, Row, 109, TEXT("Paste"), TEXT("paste"), TEXT("copy"), Mint, Pine);
    D.Tip(TEXT("Review an image, address or text before saving    Ctrl + V"), X + 347, Row, 109, 47);
    D.Round(TEXT("link"), TEXT("app:link"), X + 464, Row + 1, 45, Mint, Pine);
    D.Tip(TEXT("Save a web link"), X + 464, Row + 1, 45, 45);
    ButtonAt(D, X + 517, Row, 134, TEXT("Archive"), TEXT("Archive"), TEXT("folder"));
    ButtonAt(D, X + 659, Row, 126, TEXT("Locate"), TEXT("bag:find"), TEXT("find"));
    ButtonAt(D, X + 793, Row, 115, TEXT("Build"), TEXT("Build"), TEXT("build"));
}

static void DrawFind(Painter& D, double X, double Y)
{
    auto& G = D.G;
    const auto& B = *G.Bag;
    constexpr double Width = 871.;
    SearchField(D, X, Y + 105, Width, TEXT("Try photo, desk, USB or a file name"));
    double Left = X;
    for (int Index = 0; Index < 6; ++Index)
    {
        const double W = D.Measure(Categories[Index], 17) + 28.;
        ButtonAt(D, Left, Y + 166, W, Categories[Index], FString::Printf(TEXT("bag:category:%d"), Index), FString(),
                 B.Category == Index ? Pine : Fog, B.Category == Index ? White : Ink, 41, 17);
        Left += W + 6.;
    }
    const bool HasArchive = !G.Archive->Values.IsEmpty();
    if (HasArchive)
        ButtonAt(D, X + 757, Y + 166, 114, TEXT("Archive"), TEXT("Archive"), TEXT("folder"), Mint, Pine, 41, 17);
    ButtonAt(D, X + (HasArchive ? 617. : 737.), Y + 166, 134, TEXT("Quick find"), TEXT("bag:quick"), TEXT("find"), Mint,
             Pine, 41, 16);
    G.Page = FMath::Clamp(G.Page, 0, FMath::Max(0, (B.Keys.Num() - 1) / Results));
    if (B.Keys.IsEmpty()) D.Label(TEXT("No matches here."), X + 4, Y + 244, 19, Soft);
    for (int I = 0; I < Results && G.Page * Results + I < B.Keys.Num(); ++I)
    {
        const FString& Key = B.Keys[G.Page * Results + I];
        const double Top = Y + 221 + I * 79.;
        const bool Hot = D.Hit(X, Top, Width, 73, TEXT("inspect:") + Key);
        D.Box(X, Top, Width, 73, Hot ? Hover : White, 19);
        Image(D, Key, X + 11, Top + 6, 60, 60);
        D.Label(G.Title(Key), X + 83, Top + 25, 19, Ink, false, 405);
        D.Label(Where(G, Key), X + 83, Top + 49, 16, Soft, false, 405, false);
        if (G.KindOf(Key) == TEXT("code_pin"))
            ButtonAt(D, X + 495, Top + 15, 156, TEXT("Open source"), TEXT("use:") + Key, TEXT("terminal"), Pine, White,
                     43, 16);
        if (Outer(G, Key) != TEXT("bag"))
            ButtonAt(D, X + 664, Top + 15, 135, TEXT("Go there"), TEXT("bag:visit:") + Key, TEXT("location"), Mint,
                     Pine, 43);
        D.Round(TEXT("right"), TEXT("inspect:") + Key, X + 814, Top + 14, 44);
    }
    Pages(D, X + 321, Y + 713, B.Keys.Num(), Results);
}

static void DrawOrganize(Painter& D, double X, double Y)
{
    auto& G = D.G;
    auto& B = *G.Bag;
    ButtonAt(D, X, Y + 105, 174, B.Anywhere ? FString(TEXT("All locations")) : G.Title(B.Source), TEXT("bag:scope"),
             TEXT("location"), Mint, Pine, 47, 17);
    SearchField(D, X + 181, Y + 105, 420, TEXT("Filter files"));
    ButtonAt(D, X + 608, Y + 105, 138, B.AllChecked() ? TEXT("Deselect all") : TEXT("Select all"), TEXT("bag:all"),
             FString(), Fog, Ink, 47, 17, !B.Keys.IsEmpty());
    Grid(D, X, Y + 167, true);
    Pages(D, X, Y + 637, B.Keys.Num(), Files, true);
    D.Label(FString::Printf(TEXT("%d selected"), B.Selected.Num()), X + 539, Y + 657, 19, Pine, true, 177);
    ButtonAt(D, X + 643, Y + 637, 103, TEXT("Clear"), TEXT("bag:clear"), TEXT("close"), Fog, Ink, 41, 16);
    const double L = X + 779;
    D.Box(L - 15, Y + 105, 378, 616, White, 25);
    D.Label(TEXT("Move to"), L, Y + 133, 22, Dark);
    B.DestinationBox = FBox2D(Point(L - 15, Y + 105) * D.Scale, Point(L + 363, Y + 721) * D.Scale);
    const int Last = FMath::Max(0, (B.Places.Num() - 1) / Targets);
    B.TargetPage = FMath::Clamp(B.TargetPage, 0, Last);
    if (Last > 0)
    {
        D.Round(TEXT("left"), TEXT("bag:targetPrev"), L + 217, Y + 116, 34);
        D.Label(FString::Printf(TEXT("%d / %d"), B.TargetPage + 1, Last + 1), L + 282, Y + 133, 15, Soft, true, 53);
        D.Round(TEXT("right"), TEXT("bag:targetNext"), L + 314, Y + 116, 34);
    }
    SearchField(D, L, Y + 160, 348, TEXT("Find a drive, case or shelf"), true);
    if (B.Places.IsEmpty()) D.Label(TEXT("No matching storage"), L + 6, Y + 239, 17, Soft);
    for (int I = 0; I < Targets && B.TargetPage * Targets + I < B.Places.Num(); ++I)
    {
        const auto& Key = B.Places[B.TargetPage * Targets + I];
        const double Top = Y + 218 + I * 78.;
        const bool Active = Key == B.Destination;
        const bool Hot = D.Hit(L, Top, 348, 71, TEXT("bag:target:") + Key);
        D.Box(L, Top, 348, 71, Active ? Pine : Hot ? Hover : Fog, 18);
        Image(D, Key, L + 9, Top + 8, 55, 55);
        const FString Info = Key == TEXT("bag")
                                 ? FString(TEXT("Always with you"))
                                 : FString::Printf(TEXT("%d free  \u00b7  %s"), B.Free.FindRef(Key), *Where(G, Key));
        D.Label(G.Title(Key), L + 73, Top + 25, 17, Active ? White : Ink, false, 230);
        D.Label(Info, L + 73, Top + 47, 14, Active ? Mint : Soft, false, 230, false);
        D.Glyph(Active ? TEXT("check") : TEXT("right"), L + 317, Top + 26, 18, Active ? White : Pine);
    }
    FString Status;
    const int Ready = B.Ready(G, Status);
    D.Label(Status, L + 174, Y + 624, 16, Soft, true, 341);
    const auto Text = Ready ? FString::Printf(TEXT("Move %d file%s"), Ready, Ready == 1 ? TEXT("") : TEXT("s"))
                            : FString(TEXT("Move files"));
    ButtonAt(D, L, Y + 648, 348, Text, TEXT("bag:move"), TEXT("right"), Pine, White, 53, 18, Ready > 0);
    ButtonAt(D, X, Y + 748, 166, TEXT("Undo move"), TEXT("bag:undo"), TEXT("undo"), Fog, Ink, 47, 18, B.CanUndo(G));
    ButtonAt(D, X + 174, Y + 748, 159, TEXT("Export ZIP"), TEXT("bag:export"), TEXT("upload"), Mint, Pine, 47, 18,
             !B.Selected.IsEmpty());
    ButtonAt(D, X + 341, Y + 748, 134, TEXT("Archive"), TEXT("bag:archive"), TEXT("folder"), Fog, Ink, 47, 18,
             !B.Selected.IsEmpty());
    ButtonAt(D, X + 1014, Y + 748, 128, TEXT("Done"), TEXT("back"), TEXT("check"), Pine, White);
    if (B.Confirm)
    {
        D.Hit(0, 0, D.W, D.H, TEXT("bag:cancel"));
        D.Box(0, 0, D.W, D.H, FLinearColor(.01f, .04f, .05f, .32f));
        const double A = D.W * .5 - 250, Top = D.H * .5 - 101;
        D.Hit(A, Top, 500, 202, TEXT("block"));
        D.Shadow(A, Top, 500, 202, 27, 12);
        D.Box(A, Top, 500, 202, Paper, 27);
        D.Label(TEXT("Move to Island Archive?"), A + 250, Top + 47, 27, Ink, true);
        D.Label(FString::Printf(TEXT("%d selected. You can restore these items later."), B.Selected.Num()), A + 250,
                Top + 87, 17, Soft, true);
        ButtonAt(D, A + 62, Top + 126, 180, TEXT("Cancel"), TEXT("bag:cancel"), TEXT("close"));
        ButtonAt(D, A + 258, Top + 126, 180, TEXT("Archive"), TEXT("bag:confirm"), TEXT("folder"), Pine, White);
    }
}
} // namespace Pocket

void FIsland::DrawBag(Painter& D)
{
    if (!Bag) Bag = MakeShared<FBagState>();
    Bag->Refresh(*this);
    const bool Organize = Panel == TEXT("Organize"), Locate = Panel == TEXT("Find");
    const double Width = Organize ? 1196. : Locate ? 925. : 962., HeightPx = Organize ? 819. : Locate ? 774. : 724.;
    const double L = (D.W - Width) * .5, T = (D.H - HeightPx) * .5;
    D.Hit(0, 0, D.W, D.H, TEXT("back"));
    D.Hit(L, T, Width, HeightPx, TEXT("block"));
    D.Box(0, 0, D.W, D.H, FLinearColor(.01f, .04f, .05f, .26f));
    D.Shadow(L, T, Width, HeightPx, 34, 17);
    D.Box(L, T, Width, HeightPx, Tone::Paper, 34);
    D.Label(Organize ? TEXT("Organize files")
            : Locate ? TEXT("Locate")
                     : TEXT("Pockets"),
            L + 27, T + 44, 31, Tone::Ink);
    D.Label(Organize ? TEXT("Select prints, tapes, documents and bookmarks. Hold Shift to include a range.")
            : Locate ? TEXT("Search names, kinds and places anywhere in your world.")
                     : TEXT("Drag an item into the world. Drop Windows files here to make island copies."),
            L + 27, T + 79, 18, Tone::Soft, false, Width - 120, false);
    D.Round(TEXT("close"), TEXT("back"), L + Width - 70, T + 35, 43, Tone::Fog, Tone::Ink);
    D.Tip(TEXT("Close    Esc"), L + Width - 70, T + 35, 43, 43);
    if (Organize)
        Pocket::DrawOrganize(D, L + 27, T);
    else if (Locate)
        Pocket::DrawFind(D, L + 27, T);
    else
        Pocket::DrawPockets(D, L + 27, T);
}

bool FIsland::VerifyBag()
{
    if (!Testing) return false;
    auto Missing = [this](const TCHAR* Why) {
        Message = Why;
        return false;
    };
    Open(TEXT(""));
    Open(TEXT("Pockets"));
    Action(TEXT("bag:organize"));
    if (!Bag || Panel != TEXT("Organize")) return Missing(TEXT("Organize did not open"));
    Bag->Refresh(*this);
    if (!Bag->Keys.Contains(TEXT("gift_snap")) || !Bag->Keys.Contains(TEXT("gift_tape")) ||
        Bag->Keys.Contains(TEXT("travel")) || !Bag->Places.Contains(TEXT("pocket_usb")))
        return Missing(TEXT("File filters or USB destination"));
    Bag->Pick(*this, Bag->Keys[0], false);
    Bag->Pick(*this, Bag->Keys.Last(), true);
    if (!Bag->AllChecked()) return Missing(TEXT("Shift-select file range"));
    Action(TEXT("bag:all"));
    if (!Bag->Selected.IsEmpty()) return Missing(TEXT("Deselect all"));
    Action(TEXT("bag:pick:gift_snap"));
    Action(TEXT("bag:pick:gift_tape"));
    Action(TEXT("bag:target:pocket_usb"));
    const auto Before = Num(State, TEXT("revision"));
    Action(TEXT("bag:move"));
    if (Num(State, TEXT("revision")) != Before + 1 || !Bag->CanUndo(*this) ||
        Str(Item(TEXT("gift_snap")), TEXT("holder")) != TEXT("pocket_usb") ||
        Str(Item(TEXT("gift_tape")), TEXT("holder")) != TEXT("pocket_usb"))
        return Missing(TEXT("Atomic move to USB"));
    Action(TEXT("bag:undo"));
    if (Str(Item(TEXT("gift_snap")), TEXT("holder")) != TEXT("bag") ||
        Str(Item(TEXT("gift_tape")), TEXT("holder")) != TEXT("bag"))
        return Missing(TEXT("Undo file move"));
    Action(TEXT("bag:scope"));
    Bag->Refresh(*this);
    if (!Bag->Keys.Contains(TEXT("gift_picture")) || !Bag->Keys.Contains(TEXT("gift_table")))
        return Missing(TEXT("Search across storage"));
    Action(TEXT("back"));
    Action(TEXT("bag:find"));
    Action(TEXT("bag:category:2"));
    Bag->Refresh(*this);
    if (Bag->Keys.IsEmpty() ||
        Bag->Keys.ContainsByPredicate([this](const FString& K) { return KindOf(K) != TEXT("computer"); }))
        return Missing(TEXT("Locate computer category"));
    Open(TEXT(""));
    Bag.Reset();
    ToastTime = 0.;
    Message.Reset();
    UE_LOG(LogTemp, Display, TEXT("Checked Pockets, Locate, multi-select, atomic move and undo"));
    return true;
}
} // namespace Bay
