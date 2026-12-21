#include "BayUI.h"
#include "BayLauncher.h"

namespace Bay
{
using namespace Tone;

namespace
{
TArray<FString> DesksFor(const FIsland& G, const FString& Project)
{
    TArray<FString> Result;
    for (const auto& Pair : G.Objects->Values)
    {
        const Obj O = Pair.Value->AsObject();
        if (Str(O, TEXT("kind")) == TEXT("computer") && Str(O, TEXT("project")) == Project &&
            Str(O, TEXT("holder")).IsEmpty())
            Result.Add(FString(Pair.Key));
    }
    Result.Sort();
    return Result;
}

FString FolderName(const FIsland& G, const Obj& Project)
{
    const FString Path = Str(Project, TEXT("path"));
    return FPaths::IsUnderDirectory(Path, G.Profile) ? TEXT("On this island   /   ") + FPaths::GetCleanFilename(Path)
                                                     : Path;
}

void AppsRow(Painter& D, double X, double Y, double Width)
{
    struct Tile
    {
        const TCHAR *Badge, *Name, *Command;
    };
    static constexpr Tile Items[] = {{TEXT("t3"), TEXT("T3 Code"), TEXT("launcher:open:t3")},
                                     {TEXT("desktop_browser"), TEXT("Web on PC"), TEXT("launcher:browser")},
                                     {TEXT("wechat"), TEXT("WeChat"), TEXT("launcher:open:wechat")},
                                     {TEXT("browser"), TEXT("Browser"), TEXT("app:web")},
                                     {TEXT("editor"), TEXT("Code"), TEXT("app:editor")},
                                     {TEXT("agent"), TEXT("Codex"), TEXT("Pip")}};
    static constexpr Tile LinuxItems[] = {{TEXT("browser"), TEXT("Browser"), TEXT("launcher:open:web")},
                                          {TEXT("t3"), TEXT("T3 Code"), TEXT("launcher:open:t3")},
                                          {TEXT("mousepad"), TEXT("Mousepad"), TEXT("launcher:open:editor")},
                                          {TEXT("editor"), TEXT("Terminal"), TEXT("launcher:open:terminal")},
                                          {TEXT("agent"), TEXT("Codex CLI"), TEXT("launcher:open:codex")},
                                          {TEXT("work"), TEXT("OpenCode"), TEXT("launcher:open:opencode")}};
    const double Cell = (Width + 8) / 6;
    for (int I = 0; I < 6; ++I)
    {
        const double Left = X + Cell * I, Mid = Left + (Cell - 8) * .5;
        const auto& Item = D.G.Wayland ? LinuxItems[I] : Items[I];
        const bool Hot = D.Hit(Left, Y, Cell - 8, 96, FString(TEXT("hub:run:")) + Item.Command);
        D.Box(Left, Y, Cell - 8, 96, Hot ? Sun : I < 3 ? Dye(TEXT("d3eee0")) : Fog, 20);
        D.Badge(Item.Badge, Mid - 26, Y + 10, 52);
        D.Label(Item.Name, Mid, Y + 76, 16, Ink, true, Cell - 14);
    }
}

void Chip(Painter& D, const FString& Label, const FString& Glyph, const FString& Command, double X, double Y, double W,
          double H = 49, FLinearColor Color = Fog)
{
    const bool Hot = D.Hit(X, Y, W, H, Command);
    const FLinearColor TextColor = Hot ? Ink : Color == Pine ? White : Color == Mint ? Pine : Ink;
    D.Box(X, Y, W, H, Hot ? Sun : Color, 18);
    D.Glyph(Glyph, X + 11, Y + H * .5 - 12, 24, TextColor);
    D.Label(Label, X + W * .5 + 13, Y + H * .5, 18, TextColor, true, W - 49);
}

void Workstation(FIsland& G, Painter& D)
{
    const double X = (D.W - 736) * .5, Y = (D.H - 812) * .5, L = X + 27;
    const auto& Machine = G.Selected;
    const auto Pc = G.Item(Machine);
    const auto Project = Child(G.Projects, G.Corner);
    const FString Default = FIsland::FLauncher::DefaultFor(Pc, G.Wayland);
    D.Hit(X, Y, 736, 812, TEXT("block"));
    D.Shadow(X, Y, 736, 812, 35, 12);
    D.Box(X, Y, 736, 812, Paper, 35);
    D.Label(Pc ? G.Title(Machine) : TEXT("Computer"), L, Y + 44, 31, Ink, false, 560);
    D.Label(G.Title(G.Area), L, Y + 77, 17, Soft);
    D.Round(TEXT("close"), TEXT("back"), X + 665, Y + 32, 44);
    D.Box(L, Y + 105, 682, 121, Dye(TEXT("d3eee0")), 24);
    D.Icon(TEXT("computer"), Num(Pc, TEXT("style")), L + 10, Y + 115, 98);
    D.Label(TEXT("Work corner"), L + 118, Y + 136, 16, Soft);
    D.Label(Str(Project, TEXT("name")), L + 118, Y + 164, 23, Dark, false, 281);
    D.Label(FolderName(G, Project), L + 118, Y + 192, 16, Soft, false, 281, false);
    D.Tip(Str(Project, TEXT("path")), L + 118, Y + 176, 281, 31);
    Chip(D, G.Wayland ? TEXT("Linux apps") : TEXT("PC apps"), TEXT("laptop"), TEXT("launcher:computer:") + Machine,
         L + 410, Y + 142, 135, 46, Pine);
    D.Round(TEXT("pin"), TEXT("Board"), L + 557, Y + 141, 48, White);
    D.Tip(TEXT("Research board"), L + 557, Y + 141, 48, 48);
    D.Round(TEXT("work"), TEXT("hub:assign"), L + 617, Y + 141, 48, White);
    D.Tip(TEXT("Assign a work corner"), L + 617, Y + 141, 48, 48);
    AppsRow(D, L, Y + 239, 682);
    D.Box(L, Y + 348, 682, 114, White, 22);
    D.Label(TEXT("Open on this computer"), L + 17, Y + 376, 19, Ink);
    D.Label(TEXT("Choose what opens when you use this desk."), L + 296, Y + 376, 15, Soft, false, 364);
    struct Preset
    {
        const TCHAR *Id, *Name;
    };
    static constexpr Preset Presets[] = {{TEXT("none"), TEXT("Menu")},
                                         {TEXT("t3"), TEXT("T3 Code")},
                                         {TEXT("browser"), TEXT("Web on PC")},
                                         {TEXT("wechat"), TEXT("WeChat")}};
    static constexpr Preset LinuxDefaults[] = {{TEXT("none"), TEXT("Menu")},
                                               {TEXT("t3"), TEXT("T3 Code")},
                                               {TEXT("browser"), TEXT("Browser")},
                                               {TEXT("editor"), TEXT("Mousepad")}};
    for (int I = 0; I < 4; ++I)
    {
        const auto& Choice = G.Wayland ? LinuxDefaults[I] : Presets[I];
        D.Key(Choice.Name, FString(TEXT("hub:default:")) + Choice.Id, L + 15 + I * 130, Y + 401, 122, 44,
              Default == Choice.Id);
    }
    Chip(D, TEXT("More"), TEXT("more"), TEXT("launcher:manage:") + Machine, L + 536, Y + 401, 131, 44);
    const auto Drives = G.Inside(Machine);
    const bool Inserted = !Drives.IsEmpty();
    D.Box(L, Y + 473, 682, 102, White, 22);
    D.Icon(TEXT("usb"), Inserted ? Num(G.Item(Drives[0]), TEXT("style")) : 2, L + 14, Y + 484, 78);
    D.Label(Inserted ? G.Title(Drives[0]) : TEXT("USB port"), L + 106, Y + 511, 21, Ink, false, 331);
    D.Label(Inserted ? FString::Printf(TEXT("%d items on drive"), G.Inside(Drives[0]).Num())
                     : TEXT("Insert a drive from your pockets"),
            L + 106, Y + 541, 16, Soft);
    if (Inserted) D.Round(TEXT("eject"), TEXT("hub:eject"), L + 480, Y + 502, 44);
    Chip(D, Inserted ? TEXT("Open") : TEXT("Insert"), TEXT("right"),
         Inserted ? TEXT("contents:") + Drives[0] : TEXT("hub:drives"), L + 535, Y + 501, 130, 45);
    Chip(D, TEXT("Work corners"), TEXT("work"), TEXT("hub:assign"), L, Y + 588, 222);
    Chip(D, TEXT("Desk keys"), TEXT("keyboard"), TEXT("Keypad"), L + 230, Y + 588, 222);
    Chip(D, G.Wayland ? TEXT("Files") : TEXT("Project files"), TEXT("folder"),
         G.Wayland ? TEXT("launcher:open:nautilus") : TEXT("app:editor"), L + 460, Y + 588, 222);
    Chip(D, TEXT("Devices"), TEXT("laptop"), TEXT("Devices"), L, Y + 648, 222);
    Chip(D, TEXT("Bring in a file"), TEXT("download"), TEXT("app:import"), L + 230, Y + 648, 222);
    Chip(D, TEXT("Home Assistant"), TEXT("home"), TEXT("device:home"), L + 460, Y + 648, 222);
    Chip(D, TEXT("Open windows"), TEXT("split"), TEXT("hub:windows"), L, Y + 715, 277, 65, Mint);
    Chip(D, TEXT("All apps    F8"), TEXT("grid"), TEXT("hub:all"), L + 287, Y + 715, 395, 65, Pine);
}

void Destinations(FIsland& G, Painter& D)
{
    const bool USB = G.Panel == TEXT("Drives");
    TArray<FString> ListItems;
    if (USB)
    {
        for (const FString& Id : G.Inside(TEXT("bag")))
            if (G.KindOf(Id) == TEXT("usb")) ListItems.Add(Id);
    }
    else
        ListItems = DesksFor(G, G.Corner);
    const double X = (D.W - 635) * .5, Y = (D.H - 664) * .5;
    D.Hit(X, Y, 635, 664, TEXT("block"));
    D.Shadow(X, Y, 635, 664, 32, 12);
    D.Box(X, Y, 635, 664, Paper, 32);
    D.Label(USB ? TEXT("Insert a drive") : TEXT("Visit a desk"), X + 27, Y + 44, 31);
    D.Label(Str(Child(G.Projects, G.Corner), TEXT("name")), X + 27, Y + 79, 18, Soft);
    D.Round(TEXT("back"), TEXT("back"), X + 564, Y + 34, 44);
    if (ListItems.IsEmpty())
        D.Label(USB ? TEXT("No drives in your pockets") : TEXT("Build a workstation first"), X + 318, Y + 284, 22, Soft,
                true);
    const int Pages = FMath::Max(1, (ListItems.Num() + 4) / 5);
    G.Page = FMath::Clamp(G.Page, 0, Pages - 1);
    for (int I = G.Page * 5; I < FMath::Min(G.Page * 5 + 5, ListItems.Num()); ++I)
    {
        const FString Id = ListItems[I];
        const double Top = Y + 108 + (I % 5) * 96;
        const bool Hot = D.Hit(X + 27, Top, 581, 88, USB ? TEXT("hub:insert:") + Id : TEXT("hub:visit:") + Id);
        D.Box(X + 27, Top, 581, 88, Hot ? Mint : White, 19);
        D.Icon(G.KindOf(Id), Num(G.Item(Id), TEXT("style")), X + 39, Top + 7, 73);
        D.Label(G.Title(Id), X + 133, Top + 30, 21, Ink, false, 396);
        D.Label(USB ? FString::Printf(TEXT("%d items"), G.Inside(Id).Num()) : G.Title(Str(G.Item(Id), TEXT("area"))),
                X + 133, Top + 59, 16, Soft);
        D.Glyph(TEXT("right"), X + 555, Top + 31, 25);
    }
    if (Pages > 1)
    {
        D.Key(TEXT("Previous"), TEXT("prev"), X + 27, Y + 599, 139);
        D.Label(FString::Printf(TEXT("%d / %d"), G.Page + 1, Pages), X + 318, Y + 621, 18, Pine, true);
        D.Key(TEXT("Next"), TEXT("next"), X + 469, Y + 599, 139);
    }
}
} // namespace

void FIsland::DrawCorners(Painter& D)
{
    D.Hit(0, 0, D.W, D.H, TEXT("back"));
    D.Box(0, 0, D.W, D.H, FLinearColor(.005f, .026f, .031f, .32f));
    if (Panel == TEXT("Apps"))
    {
        Workstation(*this, D);
        return;
    }
    if (Panel != TEXT("Corners"))
    {
        Destinations(*this, D);
        return;
    }
    const double X = (D.W - 1116) * .5, Y = (D.H - 798) * .5, L = X + 27, R = X + 434;
    const bool Bind = KindOf(Selected) == TEXT("computer");
    const auto Hidden = Child(Settings, TEXT("corners_away"));
    const auto Slots = CornerKeys();
    TArray<FString> Order, Visible;
    int Stored = 0;
    for (const auto& Id : Array(Settings, TEXT("project_order")))
        Order.AddUnique(Id->AsString());
    Order.AddUnique(TEXT("studio"));
    Order.AddUnique(TEXT("paper"));
    for (const auto& Pair : Projects->Values)
        Order.AddUnique(FString(Pair.Key));
    for (const auto& Id : Order)
    {
        const Obj Project = Child(Projects, Id);
        if (!Project) continue;
        const bool PutAway = Hidden && Hidden->HasField(Id);
        if (PutAway) ++Stored;
        if (PutAway != ShowStored) continue;
        if (!CornerQuery.IsEmpty() && !Str(Project, TEXT("name")).Contains(CornerQuery) &&
            !Str(Project, TEXT("path")).Contains(CornerQuery) && !Str(Project, TEXT("notes")).Contains(CornerQuery))
            continue;
        Visible.Add(Id);
    }
    if (!Visible.Contains(CornerDetail)) CornerDetail = Visible.IsEmpty() ? FString() : Visible[0];
    D.Hit(X, Y, 1116, 798, TEXT("block"));
    D.Shadow(X, Y, 1116, 798, 34, 14);
    D.Box(X, Y, 1116, 798, Paper, 34);
    D.Label(Bind ? TEXT("Assign this computer") : TEXT("Work corners"), L, Y + 44, 32);
    D.Label(TEXT("Pick a number to assign Ctrl + 1–6. Add Shift to resume your work."), L, Y + 79, 18, Soft, false, 910,
            false);
    D.Round(TEXT("close"), TEXT("back"), X + 1046, Y + 35, 43, Fog, Ink);
    const bool Searching = D.Hit(L, Y + 105, 365, 49, TEXT("hub:search"));
    D.Box(L, Y + 105, 365, 49, Searching ? Teal : Dye(TEXT("d5decd")), 18);
    D.Box(L + 1, Y + 106, 363, 47, White, 17);
    D.Label(CornerQuery.IsEmpty() ? TEXT("Find by name, folder or note") : CornerQuery, L + 14, Y + 130, 19,
            CornerQuery.IsEmpty() ? Soft : Ink, false, 298, false);
    if (!CornerQuery.IsEmpty()) D.Round(TEXT("close"), TEXT("hub:clear"), L + 321, Y + 112, 35);
    Chip(D, FString::Printf(TEXT("Working   %d"), Projects->Values.Num() - Stored), TEXT("work"), TEXT("hub:working"),
         L, Y + 165, 179, 43, ShowStored ? Fog : Pine);
    Chip(D, FString::Printf(TEXT("Put away   %d"), Stored), TEXT("folder"), TEXT("hub:stored"), L + 186, Y + 165, 179,
         43, ShowStored ? Pine : Fog);
    const int Pages = FMath::Max(1, (Visible.Num() + 4) / 5);
    Page = FMath::Clamp(Page, 0, Pages - 1);
    for (int I = Page * 5; I < FMath::Min(Page * 5 + 5, Visible.Num()); ++I)
    {
        const auto& Id = Visible[I];
        const bool Current = Id == CornerDetail;
        const double T = Y + 219 + 86 * (I % 5);
        const bool Hot = D.Hit(L, T, 365, 79, TEXT("hub:select:") + Id);
        D.Box(L, T, 365, 79, Current ? Pine : Hot ? Mint : White, 23);
        D.Box(L + 10, T + 10, 58, 58, I % 2 ? Dye(TEXT("ffe3be")) : Dye(TEXT("d3eee0")), 22);
        D.Icon(TEXT("computer"), I % 6, L + 13, T + 12, 53);
        D.Label(Str(Child(Projects, Id), TEXT("name")), L + 80, T + 27, 20, Current ? White : Ink, false, 246);
        const int Slot = Slots.IndexOfByKey(Id);
        FString Label = Slot >= 0    ? FString::Printf(TEXT("Ctrl + %d"), Slot + 1)
                        : ShowStored ? TEXT("Put away")
                                     : TEXT("No shortcut");
        if (Id == Corner) Label += TEXT("   ·   Current");
        D.Label(Label, L + 80, T + 54, 16, Current ? Sea : Soft, false, 245, false);
        D.Glyph(TEXT("right"), L + 337, T + 30, 18, Current ? White : Soft);
    }
    if (Pages > 1)
    {
        D.Round(TEXT("left"), TEXT("prev"), L + 102, Y + 659, 40);
        D.Label(FString::Printf(TEXT("%d / %d"), Page + 1, Pages), L + 182, Y + 679, 17, Ink, true);
        D.Round(TEXT("right"), TEXT("next"), L + 223, Y + 659, 40);
    }
    Chip(D, TEXT("New corner"), TEXT("plus"), TEXT("newcorner"), L, Y + 724, 365, 52, Mint);
    D.Box(R - 22, Y + 105, 677, 671, White, 27);
    auto Project = Child(Projects, CornerDetail);
    if (!Project)
    {
        D.Label(!CornerQuery.IsEmpty() ? TEXT("No matches here") : TEXT("Nothing put away yet"), R + 316, Y + 392, 25,
                Ink, true);
        D.Label(!CornerQuery.IsEmpty() ? TEXT("Try another name, folder or note.")
                                       : TEXT("Put away a finished corner to keep your list short."),
                R + 316, Y + 436, 18, Soft, true);
        Chip(D, TEXT("Go to Working"), TEXT("right"), TEXT("hub:working"), R + 205, Y + 493, 224, 48, Mint);
        return;
    }
    D.Box(R, Y + 123, 81, 81, Dye(TEXT("d3eee0")), 22);
    D.Icon(TEXT("desk"), 0, R + 7, Y + 130, 67);
    D.Label(Str(Project, TEXT("name")), R + 97, Y + 150, 28, Ink, false, 457);
    D.Label(FolderName(*this, Project), R + 97, Y + 185, 16, Soft, false, 457, false);
    D.Tip(Str(Project, TEXT("path")), R + 97, Y + 170, 457, 33);
    D.Round(TEXT("edit"), TEXT("hub:run:Project"), R + 589, Y + 141, 44);
    D.Tip(TEXT("Project settings"), R + 589, Y + 141, 44, 44);
    const int Tabs = Array(Child(Child(BrowserPrefs, TEXT("sessions")), CornerDetail), TEXT("urls")).Num();
    const int Files = Array(Project, TEXT("files")).Num(), Desks = DesksFor(*this, CornerDetail).Num();
    auto Count = [&](int N, const FString& Thing, double Start, double Width, FLinearColor Color) {
        D.Box(R + Start, Y + 215, Width, 31, Color, 16);
        D.Label(FString::FromInt(N) + TEXT(" ") + Thing + (N == 1 ? TEXT("") : TEXT("s")) +
                    (Thing == TEXT("file") ? TEXT(" open") : TEXT("")),
                R + Start + Width * .5, Y + 231, 16, Color == Fog ? Ink : Pine, true, Width - 13);
    };
    Count(Tabs, TEXT("browser tab"), 0, 140, Sea);
    Count(Files, TEXT("file"), 148, 114, Mint);
    Count(Desks, TEXT("desk"), 270, 82, Fog);
    D.Box(R, Y + 257, 633, 63, Dye(TEXT("f7f3e8")), 19);
    if (ShowStored)
    {
        D.Label(TEXT("Files and chats are saved."), R + 19, Y + 288, 18, Soft);
        Chip(D, TEXT("Bring back"), TEXT("folder"), TEXT("hub:restore"), R + 436, Y + 267, 182, 43, Mint);
    }
    else
    {
        D.Label(TEXT("Ctrl  +"), R + 12, Y + 288, 19);
        for (int I = 0; I < 6; ++I)
        {
            const double Left = R + 78 + 51 * I;
            const bool Used = Slots[I] == CornerDetail;
            const bool Hot = D.Hit(Left, Y + 267, 43, 42, TEXT("hub:slot:") + FString::FromInt(I));
            D.Box(Left, Y + 267, 43, 42,
                  Hot                  ? Tone::Sun
                  : Used               ? Pine
                  : Slots[I].IsEmpty() ? White
                                       : Dye(TEXT("ffe3be")),
                  15);
            D.Label(FString::FromInt(I + 1), Left + 21, Y + 288, 20, Used && !Hot ? White : Ink, true);
            if (!Slots[I].IsEmpty()) D.Tip(Str(Child(Projects, Slots[I]), TEXT("name")), Left, Y + 267, 43, 42);
        }
        Chip(D, TEXT("Put away"), TEXT("folder"), TEXT("hub:hide"), R + 486, Y + 267, 135, 43, Dye(TEXT("ffe3be")));
    }
    AppsRow(D, R, Y + 331, 633);
    D.Box(R, Y + 438, 633, 194, Dye(TEXT("f7f3e8")), 19);
    D.Glyph(TEXT("note"), R + 15, Y + 456, 21, Soft);
    D.Label(TEXT("For next time"), R + 43, Y + 467, 18);
    Chip(D, TEXT("All apps"), TEXT("grid"), TEXT("hub:run:launcher:apps"), R + 447, Y + 450, 135, 35, White);
    D.Round(TEXT("edit"), TEXT("hub:notes"), R + 586, Y + 450, 35, White);
    D.Hit(R + 13, Y + 490, 607, 129, TEXT("hub:notes"));
    const FString Notes = Str(Project, TEXT("notes"));
    TArray<FString> Words;
    (Notes.IsEmpty() ? FString(TEXT("Leave yourself a note here. Your browser tabs, files and Codex chat will be "
                                    "waiting when you come back."))
                     : Notes.Left(520))
        .ParseIntoArrayWS(Words);
    FString Line;
    int Row = 0;
    auto PaintLine = [&]() {
        D.Label(Line, R + 16, Y + 505 + 27 * Row++, 18, Notes.IsEmpty() ? Soft : Ink, false, 597, false);
        Line.Reset();
    };
    for (const auto& Word : Words)
    {
        if (!Line.IsEmpty() && D.Measure(Line + TEXT(" ") + Word, 18, false) > 595) PaintLine();
        if (Row == 5) break;
        if (!Line.IsEmpty()) Line += TEXT(" ");
        Line += Word;
    }
    if (Row < 5) PaintLine();
    if (Desks)
        Chip(D, Desks == 1 ? TEXT("Visit desk") : TEXT("Visit a desk"), TEXT("location"), TEXT("hub:desks"), R, Y + 643,
             232);
    else
        Chip(D, TEXT("Desk keys"), TEXT("keyboard"), TEXT("hub:run:Keypad"), R, Y + 643, 232);
    Chip(D, TEXT("Build workstation"), TEXT("build"), TEXT("hub:station"), R + 240, Y + 643, 233, 49, Mint);
    Chip(D, TEXT("Build home"), TEXT("home"), TEXT("hub:home"), R + 481, Y + 643, 152, 49, Mint);
    const bool Resume = !Bind && !Str(Child(Project, TEXT("resume")), TEXT("page")).IsEmpty();
    Chip(D,
         Bind                     ? TEXT("Assign to this computer")
         : CornerDetail == Corner ? TEXT("Return to island")
                                  : TEXT("Switch to this corner"),
         Bind ? TEXT("check") : TEXT("right"), TEXT("hub:activate"), R, Y + 703, Resume ? 397 : 633, 55,
         Resume ? Fog : Pine);
    if (Resume) Chip(D, TEXT("Resume work"), TEXT("launch"), TEXT("hub:run:resume"), R + 405, Y + 703, 228, 55, Pine);
}

void FIsland::HubAction(const FString& Value)
{
    FString Op = Value, Arg;
    Value.Split(TEXT(":"), &Op, &Arg);
    const FString Machine = Selected;
    if (Op == TEXT("select"))
    {
        CornerDetail = Arg;
        return;
    }
    if (Op == TEXT("search"))
    {
        Ask(TEXT("cornersearch"), CornerQuery);
        return;
    }
    if (Op == TEXT("clear") || Op == TEXT("stored") || Op == TEXT("working"))
    {
        ShowStored = Op == TEXT("stored");
        CornerQuery.Reset();
        CornerDetail = Corner;
        Page = 0;
        return;
    }
    if (Op == TEXT("computer") && KindOf(Arg) == TEXT("computer"))
    {
        const auto Key = Str(Item(Arg), TEXT("project"), Corner);
        if (Child(Projects, Key)) Corner = Key;
        Open(TEXT("Apps"), Arg);
        return;
    }
    if (Op == TEXT("default") && KindOf(Machine) == TEXT("computer"))
    {
        FLauncher Defaults(Wayland);
        Defaults.Computer = Machine;
        Defaults.SetDefault(*this, Arg);
        return;
    }
    if (Op == TEXT("assign"))
    {
        Open(TEXT("Corners"), Machine);
        return;
    }
    if (Op == TEXT("all") || Op == TEXT("windows"))
    {
        LauncherAction(Op == TEXT("windows") ? TEXT("windows") : TEXT("apps"));
        return;
    }
    if (Op == TEXT("drives"))
    {
        Open(TEXT("Drives"), Machine);
        return;
    }
    if (Op == TEXT("insert"))
    {
        if (KindOf(Machine) == TEXT("computer") && KindOf(Arg) == TEXT("usb") && StoreItem(Arg, Machine)) Back();
        return;
    }
    if (Op == TEXT("eject"))
    {
        auto Contents = Inside(Machine);
        if (!Contents.IsEmpty() && Transfer(Contents[0], TEXT("bag"))) Toast(TEXT("Drive returned to pockets"));
        return;
    }
    if (Op == TEXT("visit"))
    {
        Obj O = Item(Arg);
        if (!O) return;
        if (auto Parent = Item(Str(O, TEXT("on")))) O = Parent;
        const auto Location = Str(O, TEXT("area"));
        Travel(Location);
        if (Area == Location)
        {
            const Point Landing = XY(O) + Rotate({0., 1.6}, -Num(O, TEXT("yaw")));
            if (Shore(Landing)) Player = Native.Move(Area, Landing, Point::ZeroVector);
            Camera(0., true);
        }
        return;
    }
    const FString Target = Panel == TEXT("Corners") ? CornerDetail : Corner;
    const Obj Project = Child(Projects, Target);
    if (!Project) return;
    if (Op == TEXT("notes"))
    {
        Ask(TEXT("cornernotes"), Str(Project, TEXT("notes")));
        return;
    }
    if (Op == TEXT("slot"))
    {
        AssignCornerSlot(Target, FCString::Atoi(*Arg));
        return;
    }
    if (Op == TEXT("hide") || Op == TEXT("restore"))
    {
        Obj Hidden = Copy(Child(Settings, TEXT("corners_away")));
        if (Op == TEXT("hide"))
        {
            FString Other;
            for (const auto& Pair : Projects->Values)
            {
                FString Id(Pair.Key);
                if (Id != Target && !Hidden->HasField(Id))
                {
                    Other = Id;
                    break;
                }
            }
            if (Other.IsEmpty())
            {
                Toast(TEXT("Keep at least one working corner"));
                return;
            }
            if (Target == Corner) Corner = Other;
            Hidden->SetBoolField(Target, true);
            CornerDetail = Corner;
        }
        else
            Hidden->RemoveField(Target);
        Settings->SetObjectField(TEXT("corners_away"), Hidden);
        ShowStored = false;
        Page = 0;
        Save();
        return;
    }
    if (Op == TEXT("activate") && KindOf(Machine) == TEXT("computer"))
    {
        auto Updated = Copy(Item(Machine));
        Updated->SetStringField(TEXT("project"), Target);
        if (!Commit(Json({{TEXT("put"), Rows({Updated})}}))) return;
    }
    if (Corner != Target)
    {
        Corner = Target;
        Save();
    }
    if (Op == TEXT("activate"))
    {
        if (KindOf(Machine) == TEXT("computer"))
            Back();
        else
            Open(TEXT(""));
    }
    else if (Op == TEXT("run"))
        Action(Arg);
    else if (Op == TEXT("desks"))
    {
        const auto Desks = DesksFor(*this, Corner);
        if (Desks.Num() == 1)
            HubAction(TEXT("visit:") + Desks[0]);
        else
            Open(TEXT("Desks"));
    }
    else if (Op == TEXT("station") || Op == TEXT("home"))
    {
        if (Op == TEXT("home") && !Outside()) Travel(Str(Item(Area), TEXT("area"), TEXT("bay")));
        SelectBrush(Op == TEXT("home") ? TEXT("project_home") : TEXT("station"));
    }
}
} // namespace Bay
