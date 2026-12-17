#include "BayLauncher.h"
#include "GameFramework/PlayerController.h"
#include "InputCoreTypes.h"

namespace Bay
{
namespace LauncherData
{
struct FProgram
{
    const TCHAR *Id, *Title, *Exe, *Art;
};
constexpr FProgram Programs[] = {{TEXT("t3"), TEXT("T3 Code"), TEXT("t3 code.exe"), TEXT("t3")},
                                 {TEXT("chrome"), TEXT("Google Chrome"), TEXT("chrome.exe"), TEXT("desktop_browser")},
                                 {TEXT("edge"), TEXT("Microsoft Edge"), TEXT("msedge.exe"), TEXT("desktop_browser")},
                                 {TEXT("wechat"), TEXT("WeChat"), TEXT("wechat.exe"), TEXT("wechat")},
                                 {TEXT("code"), TEXT("Visual Studio Code"), TEXT("code.exe"), TEXT("editor")},
                                 {TEXT("explorer"), TEXT("File Explorer"), TEXT("explorer.exe"), TEXT("work")},
                                 {TEXT("notepad"), TEXT("Notepad"), TEXT("notepad.exe"), TEXT("mousepad")},
                                 {TEXT("calculator"), TEXT("Calculator"), TEXT("calc.exe"), TEXT("calculator")}};
Obj Row(const FString& Id, const FString& Name, const FString& Badge, const FString& Exe = {})
{
    return Json({{TEXT("id"), Id}, {TEXT("name"), Name}, {TEXT("badge"), Badge}, {TEXT("exe"), Exe}});
}
FString ProgramId(const Obj& Data)
{
    if (Flag(Data, TEXT("calculator"))) return TEXT("calculator");
    const FString Exe = Str(Data, TEXT("exe")).ToLower();
    if (Exe == TEXT("t3.exe") || Exe == TEXT("t3code.exe") || Exe == TEXT("t3 code (nightly).exe") ||
        Exe == TEXT("t3 code (beta).exe"))
        return TEXT("t3");
    if (Exe == TEXT("weixin.exe")) return TEXT("wechat");
    if (Exe == TEXT("calculatorapp.exe") || Exe == TEXT("calculator.exe")) return TEXT("calculator");
    for (const auto& P : Programs)
        if (Exe == P.Exe) return P.Id;
    return {};
}
bool Matches(const Obj& Data, const FString& Filter)
{
    return Filter.IsEmpty() || Str(Data, TEXT("name")).Contains(Filter) || Str(Data, TEXT("exe")).Contains(Filter) ||
           Str(Data, TEXT("title")).Contains(Filter) || Str(Data, TEXT("id")).Equals(Filter, ESearchCase::IgnoreCase);
}
} // namespace LauncherData

FString FIsland::LauncherBadge(const Obj& Info) const
{
    const FString Key = LauncherData::ProgramId(Info);
    for (const auto& P : LauncherData::Programs)
        if (Key == P.Id) return P.Art;
    const FString Exe = Str(Info, TEXT("exe")).ToLower();
    if (Exe == TEXT("firefox.exe") || Exe == TEXT("brave.exe") || Exe == TEXT("opera.exe"))
        return TEXT("desktop_browser");
    return TEXT("devices");
}

FString FIsland::LauncherOwner() const
{
    return Launcher && !Launcher->Computer.IsEmpty() ? Launcher->Computer : Corner;
}

FIsland::FLauncher::FLauncher()
{
    Defaults.Add(LauncherData::Row(TEXT("none"), TEXT("All apps"), TEXT("devices")));
    Defaults.Add(LauncherData::Row(TEXT("browser"), TEXT("Browser picker"), TEXT("desktop_browser")));
    for (const auto& P : LauncherData::Programs)
    {
        const Obj Data = LauncherData::Row(P.Id, P.Title, P.Art, P.Exe);
        Defaults.Add(Data);
        const FString Id(P.Id);
        if (Id == TEXT("chrome") || Id == TEXT("edge")) Browsers.Add(Data);
    }
    Browsers.Add(LauncherData::Row(TEXT("web"), TEXT("Island browser"), TEXT("browser")));
}

FString FIsland::FLauncher::DefaultFor(const Obj& Data)
{
    if (Flag(Data, TEXT("open_t3"))) return TEXT("t3");
    const FString Program = Str(Data, TEXT("open_native"));
    if (Program == TEXT("browser")) return Program;
    for (const auto& P : LauncherData::Programs)
        if (Program == P.Id) return Program;
    return TEXT("none");
}

void FIsland::FLauncher::SetDefault(FIsland& G, const FString& Program)
{
    if (G.KindOf(Computer) != TEXT("computer") || G.Testing) return;
    if (!Defaults.ContainsByPredicate([&](const Obj& Data) { return Str(Data, TEXT("id")) == Program; })) return;
    Obj ItemCopy = Copy(G.Item(Computer));
    ItemCopy->SetBoolField(TEXT("open_t3"), Program == TEXT("t3"));
    ItemCopy->SetStringField(TEXT("open_native"),
                             Program == TEXT("none") || Program == TEXT("t3") ? FString() : Program);
    if (G.Commit(Json({{TEXT("put"), Rows({ItemCopy})}})))
    {
        Show(EPage::Apps);
        G.Toast(TEXT("Computer shortcut saved"));
    }
}

FString FIsland::FLauncher::DisplayName(const FString& Id) const
{
    for (const auto& Data : Apps)
        if (Str(Data, TEXT("id")) == Id) return Str(Data, TEXT("name"));
    for (const auto& Data : Defaults)
        if (Str(Data, TEXT("id")) == Id) return Str(Data, TEXT("name"));
    return TEXT("Application");
}

FString FIsland::FLauncher::Identity(const Obj& Data) const
{
    const FString Known = LauncherData::ProgramId(Data);
    if (!Known.IsEmpty()) return Known;
    return ByExecutable.FindRef(Str(Data, TEXT("exe")));
}

void FIsland::FLauncher::FilterRows(bool Reset)
{
    const FString FieldName = Mode == EPage::Windows ? TEXT("token") : TEXT("id");
    const FString Previous = !Reset && Visible.IsValidIndex(Cursor) ? Str(Visible[Cursor], FieldName) : FString();
    Cursor = 0;
    Visible.Reset();
    const auto& Source = Mode == EPage::Apps      ? Apps
                         : Mode == EPage::Windows ? Windows
                         : Mode == EPage::Browser ? Browsers
                                                  : Defaults;
    for (const auto& Data : Source)
    {
        if (!Match.IsEmpty() && Identity(Data) != Match) continue;
        if (!LauncherData::Matches(Data, Filter)) continue;
        if (!Previous.IsEmpty() && Str(Data, FieldName) == Previous) Cursor = Visible.Num();
        Visible.Add(Data);
    }
}

void FIsland::FLauncher::Show(EPage Page, const FString& Program)
{
    Mode = Page;
    Match = Program;
    Filter.Reset();
    FilterRows();
}

void FIsland::FLauncher::Move(int Delta)
{
    Cursor = FMath::Clamp(Cursor + Delta, 0, FMath::Max(0, Visible.Num() - 1));
}

FString FIsland::FLauncher::CommandFor(const Obj& Data) const
{
    if (Mode == EPage::Windows) return TEXT("pick:") + Str(Data, TEXT("token"));
    return (Mode == EPage::Defaults ? TEXT("default:") : TEXT("open:")) + Str(Data, TEXT("id"));
}

void FIsland::FLauncher::Refresh(FIsland& G, bool Force)
{
    bool Changed = false;
    if (G.Testing)
    {
        // Isolated, deterministic rows for screenshot and navigation checks.
        if (Indexed) return;
        Indexed = true;
        for (const auto& P : LauncherData::Programs)
            Apps.Add(LauncherData::Row(P.Id, P.Title, P.Art, P.Exe));
        Windows.Add(Json({{TEXT("token"), TEXT("fixture-a")},
                          {TEXT("title"), TEXT("Studio notes")},
                          {TEXT("exe"), TEXT("notepad.exe")},
                          {TEXT("width"), 1000},
                          {TEXT("height"), 700}}));
        Windows.Add(Json({{TEXT("token"), TEXT("fixture-b")},
                          {TEXT("title"), TEXT("Island list")},
                          {TEXT("exe"), TEXT("notepad.exe")},
                          {TEXT("width"), 640},
                          {TEXT("height"), 480}}));
        Changed = true;
    }
    else
    {
        if (!Indexed || Force || (Scanning && G.Elapsed >= NextCatalog))
        {
            const Obj Result = G.Command(TEXT("desktop"), !Indexed || Force ? TEXT("catalog") : TEXT("catalog_poll"));
            Indexed = true;
            Scanning = Flag(Result, TEXT("pending"));
            NextCatalog = G.Elapsed + .12;
            if (Result->HasField(TEXT("apps")))
            {
                Apps.Reset();
                ByExecutable.Reset();
                for (const auto& V : Array(Result, TEXT("apps")))
                {
                    const Obj Data = V->AsObject();
                    Apps.Add(Data);
                    const FString Exe = Str(Data, TEXT("exe"));
                    // Two packages can ship executables with the same name.
                    // Don't infer which app owns a pre-existing window in that case.
                    if (FString* Existing = ByExecutable.Find(Exe))
                        Existing->Reset();
                    else
                        ByExecutable.Add(Exe, Str(Data, TEXT("id")));
                }
                Changed = true;
            }
        }
        if (Force || G.Elapsed >= NextList)
        {
            G.Listing = G.Command(TEXT("desktop"), TEXT("list"));
            Windows.Reset();
            for (const auto& V : Array(G.Listing, TEXT("windows")))
                Windows.Add(V->AsObject());
            NextList = G.Elapsed + (G.LaunchSlot >= 0 ? .65 : 2.);
            Changed = true;
        }
    }
    if (Changed)
    {
        Counts.Reset();
        for (const auto& Data : Windows)
        {
            const FString Id = Identity(Data);
            if (!Id.IsEmpty()) ++Counts.FindOrAdd(Id);
        }
        FilterRows(false);
    }
}

int FIsland::FLauncher::Bound(const FIsland& G, const FString& Token) const
{
    if (!Token.IsEmpty())
        for (const int Slot : G.BoundSlots)
            if (const auto* View = G.ScreenViews.Find(Slot); View && Str(View->Info, TEXT("token")) == Token)
                return Slot;
    return -1;
}

bool FIsland::FLauncher::FindSlot(FIsland& G)
{
    for (int I = 0; I < 10; ++I)
    {
        const int Slot = (G.DeskSlot + I) % 10;
        if (G.BoundSlots.Contains(Slot)) continue;
        G.DeskSlot = Slot;
        return true;
    }
    G.Toast(TEXT("All ten monitors are connected. Select one and disconnect it first."));
    return false;
}

void FIsland::FLauncher::Cancel(FIsland& G)
{
    if (!G.Testing && G.LaunchSlot >= 0) G.Command(TEXT("desktop"), TEXT("cancel_launch"));
    G.LaunchSlot = -1;
    G.AwaitingDesk = -1;
    Opening.Reset();
}

void FIsland::FLauncher::Connect(FIsland& G, const FString& Token)
{
    if (Token.IsEmpty() || G.Testing) return;
    Cancel(G);
    const int Slot = Bound(G, Token);
    if (Slot >= 0)
    {
        G.DeskSlot = Slot;
        G.ScreenAction(G.LauncherVR ? TEXT("spatial") : TEXT("focus"), {});
        return;
    }
    if (!Windows.ContainsByPredicate([&](const Obj& Data) { return Str(Data, TEXT("token")) == Token; }))
    {
        G.Toast(TEXT("That window has changed. Choose a window again."));
        return;
    }
    if (FindSlot(G)) G.ScreenAction(TEXT("bind"), Token);
}

void FIsland::FLauncher::Choose(FIsland& G, const FString& Program, bool AlwaysNew)
{
    Cancel(G);
    if (Program == TEXT("browser"))
    {
        Show(EPage::Browser);
        return;
    }
    if (Program == TEXT("web"))
    {
        G.LauncherVR = false;
        if (!G.Testing) G.StartApp(TEXT("web"));
        return;
    }
    if (Program.IsEmpty() || Program == TEXT("none"))
    {
        Show(EPage::Apps);
        return;
    }
    if (!AlwaysNew)
    {
        // A live connection may be focused again. Unconnected windows always
        // need an explicit choice, including a single existing match.
        int Only = -1;
        for (const int Slot : G.BoundSlots)
            if (const auto* View = G.ScreenViews.Find(Slot);
                View && G.WindowBelongsTo(Slot, G.LauncherOwner()) && Identity(View->Info) == Program)
            {
                if (Only >= 0)
                {
                    Only = -1;
                    break;
                }
                Only = Slot;
            }
        if (Only >= 0 && Counts.FindRef(Program) <= 1)
        {
            G.DeskSlot = Only;
            if (!G.Testing) G.ScreenAction(G.LauncherVR ? TEXT("spatial") : TEXT("focus"), {});
            return;
        }
        if (Counts.FindRef(Program) > 0)
        {
            Show(EPage::Windows, Program);
            return;
        }
    }
    if (!FindSlot(G) || G.Testing) return;
    Show(EPage::Windows);
    G.ScreenAction(TEXT("launch"), Program);
    if (G.LaunchSlot >= 0) Opening = DisplayName(Program);
    NextList = G.Elapsed + .35;
}

void FIsland::LauncherAction(const FString& Value)
{
    if (!Launcher) Launcher = MakeShared<FLauncher>();
    FLauncher& L = *Launcher;
    using Mode = FLauncher::EPage;
    FString Op = Value, Arg;
    Value.Split(TEXT(":"), &Op, &Arg);
    const bool More = Op == TEXT("more");
    const bool Visor = Op == TEXT("vr") || Op == TEXT("vrwindows");
    const bool Entering =
        Panel != TEXT("Desktop") || Focused >= 0 || More || Op == TEXT("computer") || Op == TEXT("manage") || Visor;
    if (Entering)
    {
        if (Panel != TEXT("Desktop") || Focused >= 0) SaveLauncherSeat();
        const FString OwnerId = (Op == TEXT("computer") || Op == TEXT("manage")) ? Arg
                                : Focused >= 0 || More                           ? ActiveLauncherOwner()
                                : Panel == TEXT("Apps")                          ? Selected
                                                                                 : FString();
        L.Computer = KindOf(OwnerId) == TEXT("computer") ? OwnerId : FString();
        L.NewWindow = More;
        LauncherVR = Visor;
        L.Cancel(*this);
        Open(TEXT("Desktop"), L.Computer);
        L.NextList = 0.;
        L.Refresh(*this);
        L.Show(Mode::Apps);
        if (BoundSlots.Num() < 10) FLauncher::FindSlot(*this);
    }
    if (Op == TEXT("apps") || Op == TEXT("more") || Visor || Op == TEXT("windows") || Op == TEXT("browser") ||
        Op == TEXT("manage"))
    {
        L.Cancel(*this);
        L.Show((Op == TEXT("windows") || Op == TEXT("vrwindows")) ? Mode::Windows
               : Op == TEXT("browser")                            ? Mode::Browser
               : Op == TEXT("manage") && !L.Computer.IsEmpty()    ? Mode::Defaults
                                                                  : Mode::Apps);
    }
    else if (Op == TEXT("computer"))
        L.Choose(*this, FLauncher::DefaultFor(Item(L.Computer)), false);
    else if (Op == TEXT("default"))
        L.SetDefault(*this, Arg);
    else if (Op == TEXT("open") || Op == TEXT("new"))
        L.Choose(*this, Arg, L.NewWindow || Op == TEXT("new"));
    else if (Op == TEXT("pick"))
        L.Connect(*this, Arg);
    else if (Op == TEXT("cancel"))
        L.Cancel(*this);
    else if (Op == TEXT("workspace"))
    {
        L.Cancel(*this);
        if (!BoundSlots.IsEmpty()) EnterWorkspace();
    }
    else if (Op == TEXT("reuse") || Op == TEXT("fresh"))
        L.NewWindow = Op == TEXT("fresh");
    else if (Op == TEXT("search"))
    {
        L.Filter = Arg.Left(80);
        L.FilterRows();
    }
    else if (Op == TEXT("find"))
        Ask(TEXT("appsearch"), L.Filter);
    else if (Op == TEXT("refresh"))
        L.Refresh(*this, true);
    else if (Op == TEXT("next") || Op == TEXT("prev"))
        L.Move(L.RowsPerPage() * (Op == TEXT("next") ? 1 : -1));
    else if (Op == TEXT("slot"))
    {
        L.Cancel(*this);
        ScreenAction(TEXT("slot"), Arg);
    }
    else if (Op == TEXT("resume") || Op == TEXT("disconnect") || Op == TEXT("pc") || Op == TEXT("visor"))
    {
        L.Cancel(*this);
        if (BoundSlots.Contains(DeskSlot) && !Testing)
            ScreenAction(Op == TEXT("disconnect")            ? TEXT("release")
                         : Op == TEXT("pc")                  ? TEXT("handover")
                         : Op == TEXT("visor") || LauncherVR ? TEXT("spatial")
                                                             : TEXT("focus"),
                         {});
    }
    else if (Op == TEXT("back") || Op == TEXT("close"))
    {
        if (Op == TEXT("back") && !L.Filter.IsEmpty())
        {
            L.Filter.Reset();
            L.FilterRows();
        }
        else if (Op == TEXT("back") && L.Mode != L.RootPage && L.Mode != Mode::Apps)
        {
            L.Cancel(*this);
            L.Show(L.RootPage);
        }
        else
        {
            L.Cancel(*this);
            LauncherVR = false;
            if (!RestoreLauncherSeat()) Back();
        }
    }
    if (Entering) L.RootPage = L.Mode;
}

bool FIsland::LauncherInput()
{
    if (Panel != TEXT("Desktop") || Focused >= 0 || Entry || !PC) return false;
    if (!Launcher) Launcher = MakeShared<FLauncher>();
    FLauncher& L = *Launcher;
    auto Press = [&](const FKey& Key) { return PC->WasInputKeyJustPressed(Key); };
    // Enter always acts on the row the player saw. Refreshing between the
    // last draw and the key press could otherwise select a different app.
    if (!Press(EKeys::Enter)) L.Refresh(*this);
    const bool Ctrl = PC->IsInputKeyDown(EKeys::LeftControl) || PC->IsInputKeyDown(EKeys::RightControl);
    const bool Shift = PC->IsInputKeyDown(EKeys::LeftShift) || PC->IsInputKeyDown(EKeys::RightShift);
    if (Press(EKeys::Escape) || Press(EKeys::RightMouseButton))
        LauncherAction(TEXT("back"));
    else if (Ctrl && Press(EKeys::F))
        LauncherAction(TEXT("find"));
    else if (Press(EKeys::F5))
        LauncherAction(TEXT("refresh"));
    else if (Press(EKeys::F8))
        LauncherAction(L.Mode == FLauncher::EPage::Windows ? TEXT("apps") : TEXT("windows"));
    else if (Press(EKeys::PageDown) || Press(EKeys::MouseScrollDown))
        L.Move(L.RowsPerPage());
    else if (Press(EKeys::PageUp) || Press(EKeys::MouseScrollUp))
        L.Move(-L.RowsPerPage());
    else if (Press(EKeys::Left))
        L.Move(-1);
    else if (Press(EKeys::Right))
        L.Move(1);
    else if (Press(EKeys::Up))
        L.Move(-L.Columns());
    else if (Press(EKeys::Down))
        L.Move(L.Columns());
    else if (Press(EKeys::Enter))
    {
        if (L.Visible.IsValidIndex(L.Cursor))
        {
            const Obj Choice = L.Visible[L.Cursor];
            if (Shift && L.Mode == FLauncher::EPage::Apps)
                LauncherAction(TEXT("new:") + Str(Choice, TEXT("id")));
            else
                LauncherAction(L.CommandFor(Choice));
        }
    }
    else if (Press(EKeys::BackSpace) && !L.Filter.IsEmpty())
    {
        L.Filter.LeftChopInline(1);
        L.FilterRows();
    }
    else
    {
        if (Ctrl || PC->IsInputKeyDown(EKeys::LeftAlt) || PC->IsInputKeyDown(EKeys::RightAlt)) return false;
        static const FKey Letters[] = {
            EKeys::A,   EKeys::B,     EKeys::C,     EKeys::D,    EKeys::E,       EKeys::F,     EKeys::G,    EKeys::H,
            EKeys::I,   EKeys::J,     EKeys::K,     EKeys::L,    EKeys::M,       EKeys::N,     EKeys::O,    EKeys::P,
            EKeys::Q,   EKeys::R,     EKeys::S,     EKeys::T,    EKeys::U,       EKeys::V,     EKeys::W,    EKeys::X,
            EKeys::Y,   EKeys::Z,     EKeys::Zero,  EKeys::One,  EKeys::Two,     EKeys::Three, EKeys::Four, EKeys::Five,
            EKeys::Six, EKeys::Seven, EKeys::Eight, EKeys::Nine, EKeys::SpaceBar};
        for (int I = 0; I < UE_ARRAY_COUNT(Letters); ++I)
        {
            if (!Press(Letters[I])) continue;
            if ((L.Mode == FLauncher::EPage::Apps || L.Mode == FLauncher::EPage::Windows) && L.Filter.Len() < 80)
            {
                L.Filter.AppendChar(TEXT("abcdefghijklmnopqrstuvwxyz0123456789 ")[I]);
                L.FilterRows();
            }
            return true;
        }
        return false;
    }
    return true;
}

bool FIsland::VerifyLauncher()
{
    if (!Testing || !BoundSlots.IsEmpty()) return false;
    const int OldSlot = DeskSlot;
    const bool OldVR = LauncherVR;
    auto Previous = Launcher;
    Launcher.Reset();
    LauncherAction(TEXT("apps"));
    auto& L = *Launcher;
    using Mode = FLauncher::EPage;
    bool Ok = Panel == TEXT("Desktop") && L.Visible.Num() == 8;
    LauncherAction(TEXT("search:note"));
    Ok &= L.Visible.Num() == 1 && L.CommandFor(L.Visible[0]) == TEXT("open:notepad");
    LauncherAction(TEXT("open:notepad"));
    Ok &= L.Mode == Mode::Windows && L.Visible.Num() == 2 && L.CommandFor(L.Visible[1]) == TEXT("pick:fixture-b");
    LauncherAction(TEXT("search:studio"));
    Ok &= L.Visible.Num() == 1 && L.CommandFor(L.Visible[0]) == TEXT("pick:fixture-a");
    LauncherAction(TEXT("browser"));
    Ok &= L.Mode == Mode::Browser && L.Visible.Num() == 3;
    LauncherAction(TEXT("slot:9"));
    Ok &= DeskSlot == 9;
    BoundSlots.Add(9);
    Ok &= FLauncher::FindSlot(*this) && DeskSlot == 0;
    BoundSlots.Remove(9);
    LauncherAction(TEXT("vr"));
    Ok &= LauncherVR && L.Mode == Mode::Apps;
    Open(TEXT(""));
    DeskSlot = OldSlot;
    LauncherVR = OldVR;
    Launcher = Previous;
    return Ok;
}
} // namespace Bay
