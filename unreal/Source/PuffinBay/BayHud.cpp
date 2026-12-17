#include "BayUI.h"
#include "Engine/Canvas.h"
#include "Engine/Texture2D.h"
#include "Misc/ScopeExit.h"

namespace Bay
{
namespace
{
using Tone::Coral;
using Tone::Fog;
using Tone::Ink;
using Tone::Mint;
using Tone::Paper;
using Tone::Pine;
using Tone::White;
const FLinearColor Gold = Tone::Sun, Sea = Tone::Pine;
} // namespace

void FIsland::Draw(UCanvas* Canvas)
{
    Painter D(*this, Canvas);
    const double W = D.W, H = D.H;
    Buttons.Reset();
    UiTip.Reset();
    if (ShutterTime > 0.) return;
    ON_SCOPE_EXIT
    {
        DrawNotices(D);
    };
    UpdateClock();
    if ((!Monitors.IsEmpty() || Focused >= 0 || Panel == TEXT("Arrange")) && DrawSpatial(Canvas)) return;
    if (DrawLauncher(Canvas)) return;
    if (DrawSettings(D)) return;
    if (Panel == TEXT("Radio"))
    {
        DrawRadio(D);
        return;
    }
    if (Panel == TEXT("Watch"))
    {
        DrawWatch(Canvas);
        return;
    }
    if (Panel == TEXT("Phone"))
    {
        DrawPhone(D);
        return;
    }
    if (Panel == TEXT("Pockets") || Panel == TEXT("Organize") || Panel == TEXT("Find"))
    {
        DrawBag(D);
        return;
    }
    if (Panel == TEXT("Corners") || Panel == TEXT("Apps") || Panel == TEXT("Desks") || Panel == TEXT("Drives"))
    {
        DrawCorners(D);
        return;
    }
    if (!App.IsEmpty() || Focused >= 0 || Panel == TEXT("Media"))
    {
        const double Bar = 64. / D.Scale;
        D.Box(0, 0, W, H, Pine);
        if (Focused >= 0) D.FitImage(Frames.FindRef(Focused), 0, Bar, W, H - Bar);
        if (Panel == TEXT("Media")) D.FitImage(Video, 0, Bar, W, H - Bar);
        D.Key(TEXT("Island"), TEXT("close"), 18, (Bar - 36) * .5, 95, 36);
        double X = 128;
        auto Tool = [&](const FString& Name, const FString& Cmd, double Width) {
            D.Key(Name, TEXT("app:") + Cmd, X, (Bar - 36) * .5, Width, 36);
            X += Width + 8;
        };
        if (App == TEXT("web"))
        {
            if (WebTheater) return;
            Tool(TEXT("Back"), TEXT("back"), 62);
            Tool(TEXT("Next"), TEXT("forward"), 62);
            Tool(TEXT("Reload"), TEXT("reload"), 74);
            Tool(TEXT("Address"), TEXT("address"), 94);
            Tool(TEXT("+ Tab"), TEXT("new"), 67);
            Tool(TEXT("Tabs"), TEXT("tabs"), 66);
            Tool(TEXT("Close tab"), TEXT("close"), 94);
            Tool(SplitView ? TEXT("Unsplit") : TEXT("Workbench"), TEXT("split"), 110);
            Tool(WebMenu.IsEmpty() ? TEXT("Menu") : TEXT("Resume"), WebMenu.IsEmpty() ? TEXT("menu") : TEXT("resume"),
                 90);
            if (!WebMenu.IsEmpty())
            {
                const double Left = (W - 820.) * .5;
                D.Box(Left, Bar + 28, 820, 720, Paper, 27);
                const FString HeadingText = WebMenu == TEXT("home") || WebMenu == TEXT("menu")
                                                ? TEXT("Browser")
                                                : WebMenu.Left(1).ToUpper() + WebMenu.Mid(1);
                D.Label(HeadingText, Left + 30, Bar + 74, 30, Ink, false, 340);
                D.Key(TEXT("Tabs"), TEXT("app:tabs"), Left + 387, Bar + 53, 92, 40);
                D.Key(TEXT("History"), TEXT("app:history"), Left + 489, Bar + 53, 92, 40);
                D.Key(TEXT("Favorites"), TEXT("app:favorites"), Left + 591, Bar + 53, 100, 40);
                D.Key(TEXT("Files"), TEXT("app:downloads"), Left + 701, Bar + 53, 90, 40);
                const int Count = FMath::Max(1, (WebRows.Num() + 9) / 10);
                Page = FMath::Clamp(Page, 0, Count - 1);
                for (int I = 10 * Page; I < FMath::Min(10 * Page + 10, WebRows.Num()); ++I)
                    D.Key(WebRows[I].Key.Left(83), WebRows[I].Value, Left + 29, Bar + 117 + (I % 10) * 53, 762, 45);
                if (WebRows.IsEmpty()) D.Label(TEXT("No entries yet"), W * .5, Bar + 360, 20, Sea, true);
                if (Count > 1)
                {
                    D.Key(TEXT("Previous"), TEXT("prev"), Left + 29, Bar + 676, 130, 42);
                    D.Label(FString::Printf(TEXT("%d / %d"), Page + 1, Count), W * .5, Bar + 697, 17, Pine, true);
                    D.Key(TEXT("Next"), TEXT("next"), Left + 661, Bar + 676, 130, 42);
                }
            }
        }
        if (Panel == TEXT("Media"))
        {
            Tool(MoviePaused ? TEXT("Play") : TEXT("Pause"), TEXT("pause"), 92);
            Tool(TEXT("-10s"), TEXT("rewind"), 68);
            Tool(TEXT("+10s"), TEXT("forward"), 68);
            Tool(Repeating ? TEXT("Repeat on") : TEXT("Repeat"), TEXT("loop"), 96);
            Tool(TEXT("Stop"), TEXT("stop"), 70);
            Tool(MovieOptions ? TEXT("Hide options") : TEXT("Options"), TEXT("playback"), 122);
            D.Label(FString::Printf(TEXT("%.0f / %.0f s"), Num(Movie, TEXT("position")), Num(Movie, TEXT("duration"))),
                    X + 8, Bar * .5, 17, Paper);
            if (MovieOptions)
            {
                const double Left = W - 436, Top = Bar + 24;
                D.Box(Left, Top, 410, 405, Paper, 22);
                D.Label(Title(MovieId).Left(46), Left + 18, Top + 35, 23, Pine, false, 370);
                auto Adjust = [&](const FString& Label, const FString& Op, double Step, double Low, double High,
                                  double Y) {
                    const double Current = Num(Movie, Op);
                    D.Label(Label + FString::Printf(TEXT("  %.2f"), Current), Left + 18, Top + Y + 19, 18, Ink, false,
                            210);
                    D.Key(TEXT("-"),
                          TEXT("app:") + Op + TEXT(":") +
                              FString::SanitizeFloat(FMath::Clamp(Current - Step, Low, High)),
                          Left + 238, Top + Y, 70, 38);
                    D.Key(TEXT("+"),
                          TEXT("app:") + Op + TEXT(":") +
                              FString::SanitizeFloat(FMath::Clamp(Current + Step, Low, High)),
                          Left + 322, Top + Y, 70, 38);
                };
                Adjust(TEXT("Volume"), TEXT("volume"), 5., 0., 100., 68.);
                Adjust(TEXT("Speed"), TEXT("speed"), .25, .25, 3., 116.);
                Adjust(TEXT("Caption delay"), TEXT("delay"), .25, -10., 10., 164.);
                D.Key(FString::Printf(TEXT("Audio %.0f"), Num(Movie, TEXT("audio"))), TEXT("app:track:audio"),
                      Left + 18, Top + 217, 178, 40);
                D.Key(FString::Printf(TEXT("Captions %.0f"), Num(Movie, TEXT("subtitle"))), TEXT("app:track:subtitle"),
                      Left + 211, Top + 217, 181, 40);
                D.Key(TEXT("360p"), TEXT("app:quality:low"), Left + 18, Top + 272, 116, 40);
                D.Key(TEXT("720p"), TEXT("app:quality:medium"), Left + 147, Top + 272, 116, 40);
                D.Key(TEXT("1080p"), TEXT("app:quality:high"), Left + 276, Top + 272, 116, 40);
                D.Key(TEXT("Larger captions"), TEXT("app:large:yes"), Left + 18, Top + 329, 178, 40);
                D.Key(TEXT("Normal captions"), TEXT("app:large:no"), Left + 211, Top + 329, 181, 40);
            }
        }
        if (App == TEXT("editor")) Tool(TEXT("Photo"), TEXT("photograph"), 84);
        if (Focused >= 0) Tool(TEXT("Windows"), TEXT("windows"), 128);
        D.Label(Str(Child(Projects, Corner), TEXT("name")).Left(30), W - 176, Bar * .5, 18, Paper, true, 270);
        return;
    }
    if (Panel.IsEmpty() || Editing() || Panel == TEXT("Camera"))
    {
        if (Panel.IsEmpty()) DrawPlay(D);
        if (Stats)
        {
            FString Line = FString::Printf(TEXT("%.0f FPS     %.2f ms"), FPS, 1000. / FMath::Max(FPS, 1.));
            if (Vitals)
                Line += FString::Printf(TEXT("    CPU %.0f%%    %.1f GB free"), Num(Vitals, TEXT("cpu_percent")),
                                        Num(Vitals, TEXT("memory_available_bytes")) / 1073741824.);
            const double Top = BoundSlots.IsEmpty() ? 30. : 100.;
            D.Box(W * .5 - 202, Top, 404, 40, Pine, 17);
            D.Label(Line, W * .5, Top + 20, 17, Paper, true, 380);
        }
    }

    if (!Panel.IsEmpty() && Panel != TEXT("Camera"))
    {
        const double X = W - 468, Y = H * .5 - 392, L = X + 24;
        const bool Inspect = Panel == TEXT("Inspect");
        const FString Caption = Inspect || Panel == TEXT("Contents") ? Title(Selected)

                                : Panel == TEXT("Radio") ? TEXT("Cove Radio")

                                                         : Panel;
        if (!Editing())
        {
            D.Box(0, 0, W, H, FLinearColor(.01f, .04f, .05f, .2f));
            D.Hit(0, 0, W, H, TEXT("back"));
        }
        D.Hit(X, Y, 444, 784, TEXT("block"));
        D.Shadow(X, Y, 444, 784, 34, 9);
        D.Box(X, Y, 444, 784, Paper, 34);
        D.Label(Caption.Left(34), L + 5, Y + 45, 31, Pine, false, 320);
        D.Round(Navigation.IsEmpty() ? TEXT("close") : TEXT("back"), TEXT("back"), X + 377, Y + 23, 44);
        double T = Y + 95;
        auto Row = [&](const FString& Text, const FString& Command, bool Active = false) {
            D.Key(Text, Command, L, T, 396, 43, Active);
            T += 51;
        };
        auto Two = [&](const FString& A, const FString& Ac, const FString& B, const FString& Bc) {
            D.Key(A, Ac, L, T, 193, 43);
            D.Key(B, Bc, L + 203, T, 193, 43);
            T += 51;
        };
        auto Sub = [&](const FString& Text) {
            D.Label(Text, L + 3, T + 15, 16, Sea, false, 388);
            T += 38;
        };
        auto Pages = [&](int Total, int Limit) {
            int Count = FMath::Max(1, (Total + Limit - 1) / Limit);
            Page = FMath::Clamp(Page, 0, Count - 1);
            if (Count > 1)
            {
                D.Key(TEXT("Previous"), TEXT("prev"), L, Y + 719, 130, 42);
                D.Label(FString::Printf(TEXT("%d / %d"), Page + 1, Count), L + 198, Y + 740, 17, Pine, true);
                D.Key(TEXT("Next"), TEXT("next"), L + 266, Y + 719, 130, 42);
            }
            return Page * Limit;
        };
        auto Cards = [&](const TArray<FString>& Keys, bool Builder) {
            int Start = Pages(Keys.Num(), 12);
            for (int I = Start; I < FMath::Min(Keys.Num(), Start + 12); ++I)
            {
                const int A = I - Start;
                double Left = L + (A % 3) * 134, Top = T + (A / 3) * 108;
                FString Key = Keys[I];
                Obj O = Builder ? nullptr : Item(Key);
                if (!O && !Builder) O = Child(Child(Archive, Key), TEXT("item"));
                auto Kind = Builder ? Key : Str(O, TEXT("kind"));
                auto Cmd = Builder                    ? TEXT("brush:") + Key
                           : Panel == TEXT("Archive") ? TEXT("restore:") + Key
                                                      : TEXT("inspect:") + Key;
                const bool Hot = D.Hit(Left, Top, 127, 101, Cmd);
                D.Box(Left, Top, 127, 101, Hot ? Gold : (Builder ? Brush == Key : Hand == Key) ? Mint : Fog, 18);
                D.Icon(Kind, Builder ? Style : Num(O, TEXT("style")), Left + 27, Top + 3, 73);
                auto Name = Builder ? Str(Spec(Key), TEXT("name")) : Title(Key);
                D.Label(Name.Len() > 19 ? Name.Left(17) + TEXT("..") : Name, Left + 63.5, Top + 84, 16, Ink, true, 117);
            }
        };
        if (Panel == TEXT("Contents") || Panel == TEXT("Archive"))
        {
            TArray<FString> Keys;
            if (Panel == TEXT("Archive"))
            {
                for (const auto& It : Archive->Values)
                    Keys.Add(FString(It.Key));
                Sub(TEXT("Choose a file to restore it to your pockets"));
            }
            else
            {
                Keys = Inside(Selected);
                if (Panel == TEXT("Contents") && KindOf(Selected) == TEXT("display_rack"))
                    for (const auto& Child : Objects->Values)
                        if (Str(Child.Value->AsObject(), TEXT("on")) == Selected) Keys.AddUnique(FString(Child.Key));
                Sub(FString::Printf(TEXT("%d items"), Keys.Num()));
            }
            if (!Keys.Num()) D.Label(TEXT("Nothing here yet"), L + 198, T + 136, 21, Pine, true);
            Cards(Keys, false);
            T = Y + 593;
            if (Panel == TEXT("Contents"))
            {
                if (!Hand.IsEmpty()) Row(TEXT("Store ") + Title(Hand).Left(30), TEXT("store:") + Selected);
                Row(TEXT("Inspect container"), TEXT("inspect:") + Selected);
            }
        }
        else if (Panel == TEXT("Playing"))
        {
            if (!MovieId.IsEmpty())
            {
                Sub(TEXT("Now playing"));
                Row(Title(MovieId), TEXT("Media"), true);
                Two(MoviePaused ? TEXT("Play") : TEXT("Pause"), TEXT("app:pause"), TEXT("Stop"), TEXT("app:stop"));
            }
            Sub(TEXT("Cove Radio"));
            const auto& Track = Array(Child(Meta, TEXT("tracks")), TrackName);
            Row(Track.IsEmpty() ? TEXT("Choose a station") : Track[0]->AsString(), TEXT("Radio"));
            Two(TEXT("Previous song"), TEXT("previousSong"), TEXT("Next song"), TEXT("nextSong"));
            Two(Flag(Settings, TEXT("paused")) ? TEXT("Play") : TEXT("Pause"), TEXT("toggle:paused"), TEXT("Stations"),
                TEXT("Radio"));
            Sub(TEXT("Movies and music"));
            TArray<FString> MediaKeys;
            for (const auto& Pair : Objects->Values)
            {
                const auto Kind = Str(Pair.Value->AsObject(), TEXT("kind"));
                if (Kind == TEXT("tape") || Kind == TEXT("disc")) MediaKeys.Add(FString(Pair.Key));
            }
            MediaKeys.Sort();
            const int Start = Pages(MediaKeys.Num(), 5);
            for (int I = Start; I < FMath::Min(Start + 5, MediaKeys.Num()); ++I)
                Row(Title(MediaKeys[I]), TEXT("app:media:") + MediaKeys[I], MediaKeys[I] == MovieId);
        }
        else if (Inspect)
        {
            const Obj O = Item(Selected);
            const FString Kind = KindOf(Selected);
            const auto Info = Spec(Kind);
            if (FileKey == Selected && !FilePane.IsEmpty())
            {
                if (FilePane == TEXT("model"))
                {
                    if (ModelReport)
                    {
                        const List& Dim = Array(ModelReport, TEXT("dimensions"));
                        Sub(Str(ModelReport, TEXT("format")) + TEXT("    /    ") +
                            (Flag(ModelReport, TEXT("closed")) ? TEXT("Closed mesh") : TEXT("Open mesh")));
                        Sub(FString::Printf(TEXT("%.2f × %.2f × %.2f %s"), At(Dim, 0), At(Dim, 1), At(Dim, 2),
                                            Flag(ModelReport, TEXT("unitless")) ? TEXT("units") : TEXT("mm")));
                        Sub(FString::Printf(TEXT("%.0f vertices     %.0f triangles"),
                                            Num(ModelReport, TEXT("vertices")), Num(ModelReport, TEXT("triangles"))));
                        Sub(FString::Printf(TEXT("Surface area %.2f"), Num(ModelReport, TEXT("area"))));
                        if (Num(ModelReport, TEXT("volume")) > 0.)
                            Sub(FString::Printf(TEXT("Volume %.2f"), Num(ModelReport, TEXT("volume"))));
                    }
                    if (!FileStatus.IsEmpty())
                    {
                        D.Lines(FileStatus, L, T + 10, 42, 3);
                        T += 80;
                    }
                    if (ModelStand)
                    {
                        Two(TEXT("Turn left"), TEXT("app:modelview:left"), TEXT("Turn right"),
                            TEXT("app:modelview:right"));
                        Two(TEXT("Tilt up"), TEXT("app:modelview:up"), TEXT("Tilt down"), TEXT("app:modelview:down"));
                        Two(TEXT("Zoom out"), TEXT("app:modelview:out"), TEXT("Zoom in"), TEXT("app:modelview:in"));
                        Two(ModelSpin ? TEXT("Stop spin") : TEXT("Spin"), TEXT("app:modelview:spin"),
                            TEXT("Reset view"), TEXT("app:modelview:reset"));
                        static const TCHAR* Glazes[] = {TEXT("Lagoon"),     TEXT("Papaya"), TEXT("Marigold"),
                                                        TEXT("Periwinkle"), TEXT("Orchid"), TEXT("Porcelain")};
                        Two(Glazes[ModelPaint], TEXT("app:modelview:paint"), ModelYUp ? TEXT("Y up") : TEXT("Z up"),
                            TEXT("app:modelview:axis"));
                        if (Flag(ModelReport, TEXT("miniature")))
                            Row(TEXT("Set miniature"), TEXT("app:modelview:set"), true);
                    }
                    Row(TEXT("Export a copy"), TEXT("app:export:") + Selected);
                }
                else if (FilePane == TEXT("plotter") && PrintRecipe)
                {
                    D.FitImage(Proof, L, T, 396, 200);
                    T += 211;
                    Row(Str(PrintRecipe, TEXT("name")).Left(44), TEXT("app:recipe:name"));
                    Two(TEXT("Crop   ") + Str(PrintRecipe, TEXT("shape")), TEXT("app:recipe:shape"),
                        TEXT("Finish   ") + Str(PrintRecipe, TEXT("finish")), TEXT("app:recipe:finish"));
                    Two(FString::Printf(TEXT("Turn   %.0f°"), Num(PrintRecipe, TEXT("rotation")) * 90.),
                        TEXT("app:recipe:rotation"),
                        FString::Printf(TEXT("Long edge   %.0f px"), Num(PrintRecipe, TEXT("edge"))),
                        TEXT("app:recipe:edge"));
                    Row(Flag(PrintRecipe, TEXT("jpeg")) ? TEXT("JPEG") : TEXT("PNG"), TEXT("app:recipe:jpeg"));
                    if (Kind == TEXT("plotter")) Row(TEXT("Change photograph"), TEXT("app:choosephoto"));
                    Row(TEXT("Print a copy to pockets"), TEXT("app:print"), true);
                }
                else if (FilePane == TEXT("sorter"))
                {
                    Two(Flag(O, TEXT("automatic")) ? TEXT("Automatic on") : TEXT("Automatic off"),
                        TEXT("app:automatic"), TEXT("Sort now"), TEXT("app:sortnow"));
                    Two(Str(Child(Projects, Corner), TEXT("inbox")) == Selected ? TEXT("Use pockets")
                                                                                : TEXT("Receive downloads"),
                        TEXT("app:inbox"), TEXT("View tray"), TEXT("contents:") + Selected);
                    Sub(TEXT("Choose a destination for each kind of file"));
                    for (const FString& Type : FileChoices)
                    {
                        const FString Dst = Str(Child(O, TEXT("routes")), Type);
                        Row(Str(Spec(Type), TEXT("name"), Type) + TEXT("   /   ") +
                                (Item(Dst) ? Title(Dst) : FString(TEXT("Leave in tray"))),
                            TEXT("app:route:") + Type);
                    }
                }
                else
                {
                    const bool Tray = FilePane == TEXT("tray"), Routes = FilePane == TEXT("routes");
                    if (Tray)
                    {
                        Sub(FString::Printf(TEXT("File tray     %d / 32 selected"), TrayKeys.Num()));
                        Two(TEXT("Copy files"), TEXT("app:handoff:copy"), TEXT("Copy paths"), TEXT("app:handoff:path"));
                        Two(TEXT("Find files"), TEXT("app:filterfiles"), TEXT("Clear selection"),
                            TEXT("app:clearfiles"));
                        Row(TEXT("Drag selected files from here"), TEXT("app:handoff:drag"), true);
                    }
                    else if (Routes)
                        Row(TEXT("Leave these items in the tray"), TEXT("app:routeinto:"));
                    else
                        Sub(TEXT("Choose a photograph to insert"));
                    const int Limit = Tray ? 7 : 9;
                    const int Start = Pages(FileChoices.Num(), Limit);
                    for (int I = Start; I < FMath::Min(Start + Limit, FileChoices.Num()); ++I)
                    {
                        const FString& Ref = FileChoices[I];
                        const FString Op = Tray     ? TEXT("app:selectfile:")
                                           : Routes ? TEXT("app:routeinto:")
                                                    : TEXT("app:insertphoto:");
                        const FString Holder = Str(Item(Ref), TEXT("holder"));
                        Row(Title(Ref).Left(31) + TEXT("   /   ") +
                                (Holder.IsEmpty() ? FString(TEXT("Island")) : Title(Holder).Left(14)),
                            Op + Ref, Tray && TrayKeys.Contains(Ref));
                    }
                    if (FileChoices.IsEmpty()) Sub(TEXT("No matches"));
                }
                Row(TrayBrowser                  ? TEXT("Return to browser")
                    : FilePane == TEXT("routes") ? TEXT("Back to sorter")
                                                 : TEXT("Back to item"),
                    TEXT("app:fileback"));
            }
            else
            {
                D.Icon(Kind, Num(O, TEXT("style")), L + 135, T, 126);
                T += 137;
                Sub(Str(Info, TEXT("name")) + TEXT("     ") + Str(Info, TEXT("section")));
                Row(TEXT("Use"), TEXT("use:") + Selected, true);
                if (Str(O, TEXT("holder")) == TEXT("bag"))
                    Two(Hand == Selected ? TEXT("Put away") : TEXT("Hold"), TEXT("hold:") + Selected, TEXT("Place"),
                        TEXT("move:") + Selected);
                else
                    Two(TEXT("Take"), TEXT("take:") + Selected, TEXT("Move"), TEXT("move:") + Selected);
                if (Num(Info, TEXT("capacity")) > 0)
                {
                    if (!Hand.IsEmpty() && Hand != Selected)
                        Two(TEXT("Contents"), TEXT("contents:") + Selected, TEXT("Store held item"),
                            TEXT("store:") + Selected);
                    else
                        Row(TEXT("See contents"), TEXT("contents:") + Selected);
                }
                Two(TEXT("Rename"), TEXT("ask:rename"), TEXT("Rotate"), TEXT("rotate"));
                if (Flag(Info, TEXT("file")))
                {
                    Two(TEXT("Export a copy"), TEXT("app:export:") + Selected, TEXT("File tray"),
                        TEXT("app:tray:") + Selected);
                    Row(TEXT("Archive this file"), TEXT("archive:") + Selected);
                    if (Flag(O, TEXT("text"))) Row(TEXT("Versions"), TEXT("app:versions:") + Selected);
                    if (Kind == TEXT("photo")) Row(TEXT("Print a photo copy"), TEXT("app:proof:") + Selected);
                    if (Kind == TEXT("model")) Row(TEXT("Inspect 3D model"), TEXT("app:files:") + Selected);
                    if (FPaths::GetExtension(Str(O, TEXT("filename"))).Equals(TEXT("zip"), ESearchCase::IgnoreCase))
                        Row(TEXT("Unpack ZIP to pockets"), TEXT("app:unpack:") + Selected);
                }
                else
                    Two(TEXT("Duplicate"), TEXT("duplicate:") + Selected, TEXT("Remove"), TEXT("remove:") + Selected);
                if (Kind == TEXT("sorter") || Kind == TEXT("plotter"))
                    Row(TEXT("Machine controls"), TEXT("app:files:") + Selected);
                if (Kind == TEXT("usb") || Kind == TEXT("nas"))
                    Row(TEXT("Export files as ZIP"), TEXT("app:export:") + Selected);
                if (Kind == TEXT("sheet")) Row(TEXT("Edit table"), TEXT("app:table:") + Selected);
                if (Kind == TEXT("computer") || Kind == TEXT("keyboard"))
                {
                    Two(TEXT("Web browser"), TEXT("app:web"), TEXT("Workbench"), TEXT("app:editor"));
                    if (Kind == TEXT("computer"))
                        Two(TEXT("Computer"), TEXT("hub:computer:") + Selected, TEXT("Startup app"),
                            TEXT("launcher:manage:") + Selected);
                }
            }
        }
        else if (Editing())
        {
            DrawBuilder(Canvas);
            const TArray<FString> Categories = {TEXT("All"),   TEXT("Homes"),   TEXT("Garden"),   TEXT("Studio"),
                                                TEXT("Media"), TEXT("Storage"), TEXT("Homeware"), TEXT("Tools")};
            for (int I = 0; I < Categories.Num(); ++I)
            {
                const FString Current = Categories[I];
                D.Key(Current, TEXT("section:") + Current, L + (I % 4) * 100, T + (I / 4) * 40, 94, 35,
                      Section == Current || (I == 0 && Section.IsEmpty()));
            }
            T += 88;
            for (int I = 0; I < 6; ++I)
            {
                const bool Hot = D.Hit(L + I * 67, T, 59, 31, TEXT("style:") + FString::FromInt(I));
                D.Box(L + I * 67, T, 59, 31, Hot ? Gold : (I == Style ? Pine : Fog), 12);
                D.Box(L + I * 67 + 4, T + 4, 51, 23, Palettes[0][I][5], 9);
            }
            T += 43;
            if (Section == TEXT("Tools"))
            {
                Two(TEXT("Quick room"), TEXT("brush:room"), TEXT("Workstation"), TEXT("brush:station"));
                Two(TEXT("Study"), TEXT("brush:atelier"), TEXT("Screening room"), TEXT("brush:screening"));
                Two(TEXT("Erase tile"), TEXT("brush:scrub"), TEXT("Remove piece"), TEXT("brush:erase"));
                Two(TEXT("Paint piece"), TEXT("brush:paint"), TEXT("Move piece"), TEXT("brush:lift"));
                Two(TEXT("Group"), TEXT("group"), TEXT("Ungroup"), TEXT("ungroup"));
                Two(FString::Printf(TEXT("Width   %d m"), RoomWidth * 2),
                    TEXT("roomwidth:") + FString::FromInt(RoomWidth % 4 + 2),
                    FString::Printf(TEXT("Depth   %d m"), RoomDepth * 2),
                    TEXT("roomdepth:") + FString::FromInt(RoomDepth % 4 + 2));
                Two(RoomRoof ? TEXT("Roof on") : TEXT("Roof off"), TEXT("roomroof"),
                    TEXT("Brush size ") + FString::FromInt(BrushRadius + 1),
                    TEXT("radius:") + FString::FromInt((BrushRadius + 1) % 3));
                Row(TEXT("Shelf ") + FString::FromInt(Shelf + 1), TEXT("shelf:") + FString::FromInt((Shelf + 1) % 3));
            }
            else
            {
                TArray<FString> Keys;
                for (const auto& V : Array(Meta, TEXT("icons")))
                {
                    const auto Key = V->AsString();
                    auto Info = Spec(Key);
                    if (!Info || Flag(Info, TEXT("file")) || Key == TEXT("code_pin")) continue;
                    if (Section.IsEmpty() || Section == TEXT("All") || Section == Str(Info, TEXT("section")) ||
                        (Section == TEXT("Find") && Str(Info, TEXT("name")).Contains(Query)))
                        Keys.Add(Key);
                }
                Cards(Keys, true);
            }
            D.Key(TEXT("Undo"), TEXT("undo"), L, Y + 660, 89, 42);
            D.Key(TEXT("Redo"), TEXT("redo"), L + 96, Y + 660, 89, 42);
            D.Key(FString::Printf(TEXT("%.2f m"), Grid), TEXT("grid"), L + 192, Y + 660, 97, 42);
            D.Key(TEXT("Roofs"), TEXT("roofs"), L + 296, Y + 660, 99, 42, HideRoof);
            D.Box(28, H - 145, 480, 114, Paper, 24);
            D.Label(Brush.IsEmpty() ? TEXT("Select a piece or drag to move") : Str(Spec(Brush), TEXT("name"), Brush),
                    50, H - 116, 20, Ink, false, 427);
            D.Key(TEXT("Rotate   R"), TEXT("rotate"), 50, H - 91, 132, 42);
            D.Key(TEXT("Cancel"), TEXT("cancel"), 193, H - 91, 127, 42);
            D.Key(TEXT("Done   B"), TEXT("close"), 331, H - 91, 150, 42, true);
            if (!PlacementError.IsEmpty()) D.Label(PlacementError.Left(60), 45, H - 172, 17, Ink, false, 475);
        }

        else if (Panel == TEXT("Outfits"))
        {
            auto Option = [&](const FString& Name, const FString& Key, const FString& Choices) {
                const auto& A = Array(Meta, Choices);
                int I = Num(Settings, Key);
                Row(Name + TEXT("      ") + (A.IsValidIndex(I) ? A[I]->AsString() : TEXT("Auto")),
                    TEXT("cycle:") + Key);
            };
            Option(TEXT("Outfit"), TEXT("outfit"), TEXT("styles"));
            Option(TEXT("Hair"), TEXT("hair"), TEXT("hairNames"));
            Option(TEXT("Skin"), TEXT("skin"), TEXT("skinNames"));
            Option(TEXT("Hat"), TEXT("hat"), TEXT("hats"));
            Row(TEXT("VR headset"), TEXT("toggle:visor"), Flag(Settings, TEXT("visor")));
            Row(TEXT("Puffin Watch"), TEXT("toggle:watch"), Flag(Settings, TEXT("watch")));
            Row(TEXT("Design a pattern"), TEXT("studio:open"));
        }
        else if (Panel == TEXT("Travel"))
        {
            TArray<FString> Keys = {TEXT("bay")};
            for (auto& It : Islands->Values)
                Keys.Add(FString(It.Key));
            for (auto& It : Objects->Values)
                if (Flag(Spec(Str(It.Value->AsObject(), TEXT("kind"))), TEXT("room"))) Keys.Add(FString(It.Key));
            int Start = Pages(Keys.Num(), 6);
            for (int I = Start; I < FMath::Min(Start + 6, Keys.Num()); ++I)
                Row(Title(Keys[I]), TEXT("travel:") + Keys[I], Area == Keys[I]);
            T = Y + 408;
            Sub(TEXT("Create an island"));
            int I = 0;
            for (auto& V : Array(Meta, TEXT("regions")))
                Row(Array(Meta, TEXT("regionNames"))[I++]->AsString(), TEXT("newisland:") + V->AsString());
        }
        else if (DrawDesk(Canvas, L, T, D.Scale))
        {
        }
        else if (Panel == TEXT("Devices"))
        {
            Two(TEXT("Pair printer"), TEXT("device:printer"), TEXT("Add dashboard"), TEXT("device:dashboard"));
            List Choices = Array(Devices, TEXT("printers"));
            Choices.Append(Array(Devices, TEXT("hubs")));
            const FString Linked = Str(Child(Devices, TEXT("bindings")), Selected);
            if (DeviceId.IsEmpty() && !Linked.IsEmpty()) DeviceId = Linked;
            if (Choices.IsEmpty()) Sub(TEXT("Add a Moonraker printer or a web dashboard."));
            int Start = Pages(Choices.Num(), 4);
            for (int I = Start; I < FMath::Min(Choices.Num(), Start + 4); ++I)
            {
                Obj Data = Choices[I]->AsObject();
                FString Key = Str(Data, TEXT("id"));
                FString Name = (Key == Linked ? TEXT("Linked   ") + Str(Data, TEXT("name")) : Str(Data, TEXT("name")));
                Row(Name.Left(41), TEXT("device:pick:") + Key, DeviceId == Key);
            }
            if (auto Data = Device(DeviceId))
            {
                const bool Printer = Data->HasField(TEXT("host"));
                Sub(Str(Data, Printer ? TEXT("host") : TEXT("url")).Left(46));
                Two(Printer ? TEXT("Update reading") : TEXT("Open dashboard"), TEXT("device:open"), TEXT("Rename"),
                    TEXT("device:rename"));
                if (KindOf(Selected) == (Printer ? TEXT("printer") : TEXT("hub")))
                    Two(Linked == DeviceId ? TEXT("Unlink") : TEXT("Link to this object"),
                        Linked == DeviceId ? TEXT("device:detach") : TEXT("device:attach"), TEXT("Remove device"),
                        TEXT("device:remove"));
                else
                    Row(TEXT("Remove device"), TEXT("device:remove"));
                if (auto Reading = Child(DeviceReadings, DeviceId))
                {
                    Sub(FString::Printf(TEXT("%s    %.0f%%    Layer %d of %d"), *Str(Reading, TEXT("state")),
                                        Num(Reading, TEXT("progress")) * 100., int(Num(Reading, TEXT("layer"))),
                                        int(Num(Reading, TEXT("layers")))));
                    Sub(Str(Reading, TEXT("file")).Left(42));
                    Sub(FString::Printf(TEXT("Print bed %.1f C    Elapsed %.1f min"),
                                        Num(Child(Reading, TEXT("bed")), TEXT("temperature")),
                                        Num(Reading, TEXT("seconds")) / 60.));
                }
            }
            T = Y + 656;
            Row(TEXT("Home Assistant"), TEXT("device:home"));
        }
        else if (Panel == TEXT("Trust network"))
        {
            Sub(TEXT("HTTP will send your token without encryption."));
            Sub(TEXT("Continue only if you trust this network."));
            Two(TEXT("Cancel"), TEXT("back"), TEXT("Enter token"), TEXT("device:token"));
        }
        else if (Panel == TEXT("Home Assistant"))
        {
            if (!HomeState)
                Sub(TEXT("Checking pairing status"));
            else if (Flag(HomeState, TEXT("paired")))
            {
                Sub(Str(HomeState, TEXT("url")).Left(42));
                Two(TEXT("Refresh devices"), TEXT("device:refresh"), TEXT("Disconnect"), TEXT("device:forget"));
                Sub(TEXT("These controls operate real lights and fans."));
                auto& All = Array(HomeState, TEXT("devices"));
                int Start = Pages(All.Num(), 4);
                for (int I = Start; I < FMath::Min(Start + 4, All.Num()); ++I)
                {
                    const auto Data = All[I]->AsObject();
                    const FString Prefix = TEXT("device:control:") + Str(Data, TEXT("entity")) + TEXT(":");
                    const int Level = Num(Data, TEXT("level"));
                    Sub(FString::Printf(TEXT("%s    %s    %d%%"), *Str(Data, TEXT("name")).Left(28),
                                        *Str(Data, TEXT("state")), Level));
                    if (Str(Data, TEXT("state")) == TEXT("unavailable")) continue;
                    D.Key(TEXT("On"), Prefix + TEXT("on"), L, T, 93);
                    D.Key(TEXT("Off"), Prefix + TEXT("off"), L + 100, T, 93);
                    if (Flag(Data, TEXT("adjustable")) && Level > 0)
                    {
                        const int Step = FMath::Max(10, int(Num(Data, TEXT("step"))));
                        D.Key(TEXT("Lower"), Prefix + FString::FromInt(FMath::Max(1, Level - Step)), L + 200, T, 93);
                        D.Key(TEXT("Raise"), Prefix + FString::FromInt(FMath::Min(100, Level + Step)), L + 300, T, 93);
                    }
                    T += 59;
                }
            }
            else
            {
                Sub(TEXT("Pair your Home Assistant server to see lights and fans."));
                Row(TEXT("Connect a server"), TEXT("device:address"));
            }
        }
        else if (Panel == TEXT("Pip"))
        {
            LoadChats();
            const Obj Project = Child(Projects, Corner);
            const Obj Chats = Child(Project, TEXT("chats"));
            const int Ticket = PipTickets.FindRef(Corner);
            const Obj Form = PipQuestions.FindRef(Ticket);
            const Obj Question = PipQuestion();
            Sub(Str(Project, TEXT("name")) + TEXT("    /    ") + Str(Project, TEXT("path")));
            if (Question)
            {
                const FString Answer = Str(PipAnswers, Str(Question, TEXT("id")));
                Sub(FString::Printf(TEXT("Question %d of %d   %s"), PipQuestionIndex + 1,
                                    Array(Form, TEXT("questions")).Num(), *Str(Question, TEXT("header"))));
                D.Lines(Str(Question, TEXT("question")), L + 2, T + 10, 43, 4);
                T += 105;
                const List& Options = Array(Question, TEXT("options"));
                for (int I = 0; I < Options.Num(); ++I)
                {
                    const FString Choice = Str(Options[I]->AsObject(), TEXT("label"));
                    D.Key(Choice.Left(28), TEXT("app:option:") + FString::FromInt(I), L + (I % 2) * 202,
                          T + (I / 2) * 44, 194, 38, Choice == Answer);
                }
                T += 44 * ((Options.Num() + 1) / 2);
                if (Flag(Question, TEXT("isOther")))
                    Row(Answer.IsEmpty() ? FString(TEXT("Type an answer")) : Answer.Left(48), TEXT("app:answer"));
                if (Array(Form, TEXT("questions")).Num() > 1)
                    Two(TEXT("Previous question"), TEXT("app:question:previous"), TEXT("Next question"),
                        TEXT("app:question:next"));
                Two(TEXT("Stop task"), TEXT("app:cancel"), TEXT("Send answer"), TEXT("app:send:") + PipRequest);
            }
            else if (PipView == TEXT("chats"))
            {
                Two(TEXT("New chat"), TEXT("app:newchat"), TEXT("Back to chat"), TEXT("app:conversation"));
                const auto Keys = ChatKeys();
                const int Start = Pages(Keys.Num(), 9);
                for (int I = Start; I < FMath::Min(Start + 9, Keys.Num()); ++I)
                    Row(Str(Child(Chats, Keys[I]), TEXT("name")).Left(46), TEXT("app:chat:") + Keys[I],
                        Keys[I] == Str(Project, TEXT("chat")));
            }
            else
            {
                if (Ticket > 0)
                {
                    const Obj Turn = PipTasks.FindRef(Ticket);
                    Two(PipView == TEXT("activity") ? TEXT("Conversation") : TEXT("Activity"),
                        PipView == TEXT("activity") ? TEXT("app:conversation") : TEXT("app:activity"),
                        TEXT("Stop task"), TEXT("app:cancel"));
                    Sub(Str(Turn, TEXT("state")) + TEXT("   /   ") + Str(Turn, TEXT("note")));
                }
                else
                {
                    Two(TEXT("Ask Pip"), TEXT("app:compose"),
                        PipEditCorner == Corner ? TEXT("Can edit files") : TEXT("Read only"), TEXT("app:permission"));
                    Two(TEXT("Chats"), TEXT("app:chats"), TEXT("Branch this chat"), TEXT("app:branch"));
                    Two(TEXT("New chat"), TEXT("app:newchat"),
                        PipView == TEXT("changes") ? TEXT("Conversation") : TEXT("View changes"),
                        PipView == TEXT("changes") ? TEXT("app:conversation") : TEXT("app:changes"));
                }
                ChatLines();
                const int Start = Pages(PipLines.Num(), 16);
                for (int I = Start; I < FMath::Min(Start + 16, PipLines.Num()); ++I)
                    D.Label(PipLines[I], L + 3, T + 14 + (I - Start) * 25, 17, Ink, false, 390, false);
            }
        }
        else if (Panel == TEXT("Versions"))
        {
            Sub(TEXT("Recover a previous version as a new file"));
            const auto& Items = Array(Listing, TEXT("versions"));
            if (Items.Num() == 0) Sub(TEXT("No earlier versions"));
            int Start = Pages(Items.Num(), 10);
            for (int I = Start; I < FMath::Min(Items.Num(), Start + 10); ++I)
            {
                auto Version = Items[I]->AsObject();
                Row(FString::Printf(TEXT("Copy %d     %.0f bytes"), I + 1, Num(Version, TEXT("bytes"))),
                    TEXT("app:copy:") + Str(Version, TEXT("id")));
            }
        }
        else if (Panel == TEXT("Table"))
        {
            Two(Flag(Table, TEXT("dirty")) ? TEXT("Save changes") : TEXT("Save table"), TEXT("app:save"),
                TEXT("Save a copy"), TEXT("app:duplicate"));
            auto Three = [&](const FString& A, const FString& Ac, const FString& B, const FString& Bc, const FString& C,
                             const FString& Cc) {
                D.Key(A, Ac, L, T, 128, 36);
                D.Key(B, Bc, L + 134, T, 128, 36);
                D.Key(C, Cc, L + 268, T, 128, 36);
                T += 42;
            };
            Three(TEXT("+ Row"), TEXT("app:row"), TEXT("+ Column"), TEXT("app:column"),
                  FirstHeader ? TEXT("Header on") : TEXT("Header off"), TEXT("app:header"));
            Three(TEXT("Sort up"), TEXT("app:sort:up"), TEXT("Sort down"), TEXT("app:sort:down"), TEXT("Undo"),
                  TEXT("app:sheetundo"));
            const auto& Data = Array(Table, TEXT("rows"));
            int Start = Pages(Data.Num(), 9);
            ColIndex = FMath::Clamp(ColIndex, 0, FMath::Max(TableWidth - 3, 0));
            Sub(FString::Printf(TEXT("Row %d     Column %d      %d rows"), EditRow + 1, EditColumn + 1, Data.Num()));
            for (int I = Start; I < FMath::Min(Start + 9, Data.Num()); ++I)
            {
                const auto& Cells = Data[I]->AsArray();
                for (int J = ColIndex; J < FMath::Min(ColIndex + 3, TableWidth); ++J)
                    D.Key(Cells.IsValidIndex(J) ? Cells[J]->AsString().Left(17) : FString(),
                          FString::Printf(TEXT("app:cell:%d:%d"), I, J), L + (J - ColIndex) * 134, T, 128, 37,
                          (I == EditRow && J == EditColumn) || (I == 0 && FirstHeader));
                T += 42;
            }
            Three(TEXT("Earlier"), TEXT("columns:-1"), TEXT("More columns"), TEXT("columns:1"), TEXT("Redo"),
                  TEXT("app:sheetredo"));
        }
        else if (Panel == TEXT("Photo"))
        {
            D.FitImage(Picture(Profile / TEXT("Objects") / Str(Item(Selected), TEXT("asset")) / TEXT("preview.png")), L,
                       T, 396, 480);
            T += 492;
            Two(TEXT("Design from photo"), TEXT("studio:fromphoto"), TEXT("Make postcard"), TEXT("studio:postcard"));
            if (Child(Item(Selected), TEXT("postcard"))) Row(TEXT("Resume this corner"), TEXT("studio:resume"));
        }
    }
    if (Panel == TEXT("Camera"))
    {
        if (Lens.Guides)
        {
            for (int Line = 1; Line <= 2; ++Line)
            {
                const double X = Canvas->SizeX * Line / 3., Y = Canvas->SizeY * Line / 3.;
                const FLinearColor Guide(1, 1, 1, .6f);
                Canvas->K2_DrawLine(Point(X, 0), Point(X, Canvas->SizeY), 1., Guide);
                Canvas->K2_DrawLine(Point(0, Y), Point(Canvas->SizeX, Y), 1., Guide);
            }
        }
        const FLinearColor LensBar(.008f, .052f, .054f, .93f);
        auto Pill = [&](double X, double Y, double Width) {
            D.Shadow(X, Y, Width, 60, 30);
            D.Box(X, Y, Width, 60, LensBar, 30);
        };
        D.Round(TEXT("close"), TEXT("close"), 32, 30, 51, Paper, Ink);
        D.Box(94, 31, 138, 48, LensBar, 24);
        D.Badge(TEXT("camera"), 108, 40, 30);
        D.Label(TEXT("Camera"), 147, 55, 20, White);
        D.Round(TEXT("grid"), TEXT("guides"), W - 277, 30, 49, Lens.Guides ? Gold : LensBar, Lens.Guides ? Ink : White);
        D.Tip(TEXT("Toggle thirds grid    G"), W - 277, 30, 49, 49);
        D.Round(TEXT("undo"), TEXT("resetLens"), W - 218, 30, 49, LensBar, White);
        D.Tip(TEXT("Reset view"), W - 218, 30, 49, 49);
        const bool AlbumHot = D.Hit(W - 159, 30, 127, 51, TEXT("Album"));
        D.Box(W - 159, 30, 127, 51, AlbumHot ? Gold : Paper, 25);
        D.Badge(TEXT("album"), W - 143, 42, 27);
        D.Label(TEXT("Album"), W - 107, 55, 18, Pine);
        const double C = W * .5, Y = H - 144;
        Pill(C - 328, Y, 268);
        const TCHAR* Factors[] = {TEXT("0.6×"), TEXT("1×"), TEXT("2×"), TEXT("3×")};
        for (int J = 0; J < 4; ++J)
        {
            const double Left = C - 321 + 64 * J;
            const bool Hot = D.Hit(Left, Y + 7, 61, 46, TEXT("lens:") + FString::FromInt(J));
            const bool Used = FMath::IsNearlyEqual(Zoom, PhotoView::Lenses[J], .05);
            if (Hot || Used) D.Box(Left, Y + 7, 61, 46, Hot ? Mint : Gold, 23);
            D.Label(Factors[J], Left + 30, Y + 30, 18, Hot || Used ? Ink : White, true);
        }
        D.Shadow(C - 44, Y - 14, 88, 88, 44, 8);
        D.Box(C - 44, Y - 14, 88, 88, White, 44);
        D.Round(TEXT("camera"), TEXT("capture"), C - 38, Y - 8, 76, Paper, Pine);
        D.Tip(TEXT("Take photo    Space"), C - 44, Y - 14, 88, 88);
        Pill(C + 60, Y, 268);
        auto Choice = [&](const FString& Name, const FString& Glyph, const FString& Command, double X,
                          bool SelectedChoice) {
            const bool Hot = D.Hit(X, Y + 5, 126, 50, Command);
            if (Hot || SelectedChoice) D.Box(X, Y + 6, 126, 48, Hot ? Gold : Mint, 24);
            const auto Color = Hot || SelectedChoice ? Ink : White;
            D.Glyph(Glyph, X + 12, Y + 18, 24, Color);
            D.Label(Name, X + 44, Y + 30, 18, Color, false, 76);
        };
        const bool Posing = GestureTime > Elapsed && !Lens.Hidden;
        const FString Pose = Posing ? Gesture.Left(1).ToUpper() + Gesture.Mid(1) : TEXT("Wave");
        Choice(Pose, TEXT("heart"), TEXT("photoPose"), C + 68, Posing);
        D.Tip(TEXT("Cycle poses    Wave, joy, thinking, sleepy"), C + 68, Y, 126, 60);
        Choice(Lens.Hidden ? TEXT("Show me") : TEXT("Hide me"), TEXT("eye"), TEXT("hideMe"), C + 195, Lens.Hidden);
        D.Box(C - 286, H - 61, 572, 41, LensBar, 21);
        auto Hint = [&](double X, double Width, const FString& Key, const FString& Label) {
            D.KeyCap(Key, C + X, H - 54, Width, 26, Paper);
            D.Label(Label, C + X + Width + 9, H - 41, 16, White);
        };
        Hint(-270, 53, TEXT("Drag"), TEXT("Pan"));
        Hint(-168, 95, TEXT("Right drag"), TEXT("Orbit"));
        Hint(-13, 65, TEXT("Wheel"), TEXT("Zoom"));
        Hint(115, 60, TEXT("Space"), TEXT("Take photo"));
    }
}
} // namespace Bay
