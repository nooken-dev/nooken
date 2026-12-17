#include "BayLauncher.h"
#include "BayTiles.h"
#include "Engine/Texture2D.h"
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
// Keep the stable IDs and search terms from island/desktop/linux_apps.gd.
// The Linux registry supplies installed desktop entries and optional shortcuts.
struct FLinuxShortcut
{
    const TCHAR *Id, *Title, *Badge, *Terms;
    bool Optional = false;
};
constexpr FLinuxShortcut LinuxShortcuts[] = {
    {TEXT("firefox"), TEXT("Firefox"), TEXT("desktop_browser"),
     TEXT("mozilla browser internet web tabs websites research")},
    {TEXT("t3"), TEXT("T3 Code"), TEXT("t3"), TEXT("t3code agent coding chat conversations prompts developer")},
    {TEXT("codex"), TEXT("Codex CLI"), TEXT("agent"), TEXT("agent coding prompt terminal chat command line")},
    {TEXT("opencode"), TEXT("OpenCode"), TEXT("work"), TEXT("agent coding prompt terminal chat open code")},
    {TEXT("calculator"), TEXT("Calculator"), TEXT("calculator"), TEXT("galculator calc maths")},
    {TEXT("editor"), TEXT("Mousepad"), TEXT("mousepad"), TEXT("editor text code notes")},
    {TEXT("terminal"), TEXT("Terminal"), TEXT("editor"), TEXT("console shell command line linux")},
    {TEXT("animation"), TEXT("Fishbowl"), TEXT("browser"), TEXT("gtk demo")},
    // The first eight are available during the background desktop-entry
    // scan. Append optional rows so the app under the cursor cannot change.
    {TEXT("chrome"), TEXT("Google Chrome"), TEXT("desktop_browser"),
     TEXT("browser internet web tabs websites chromium"), true},
    {TEXT("nautilus"), TEXT("Files"), TEXT("work"),
     TEXT("gnome finder folders file manager explorer documents directories"), true}};
Obj Row(const FString& Id, const FString& Name, const FString& Badge, const FString& Exe = {})
{
    return Json({{TEXT("id"), Id}, {TEXT("name"), Name}, {TEXT("badge"), Badge}, {TEXT("exe"), Exe}});
}
FString ProgramId(const Obj& Data)
{
    const FString Kind = Str(Data, TEXT("kind"));
    if (!Kind.IsEmpty()) return Kind;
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
bool Matches(const Obj& Data, const TArray<FString>& Words)
{
    for (const auto& Word : Words)
        if (!Str(Data, TEXT("name")).Contains(Word) && !Str(Data, TEXT("exe")).Contains(Word) &&
            !Str(Data, TEXT("title")).Contains(Word) && !Str(Data, TEXT("terms")).Contains(Word) &&
            !Str(Data, TEXT("kind")).Contains(Word) && !Str(Data, TEXT("id")).Equals(Word, ESearchCase::IgnoreCase))
            return false;
    return true;
}
FString ProjectFolder(const FIsland& G)
{
    // Windows corners have no implicit Linux mount. Keep the compositor's
    // native working directory unless this corner names a Linux project.
    const FString Path = Str(Child(G.Projects, G.Corner), TEXT("path"));
    return Path.StartsWith(TEXT("/")) && !Path.StartsWith(TEXT("//")) && Path != TEXT("/mnt") &&
                   !Path.StartsWith(TEXT("/mnt/")) && !Path.Contains(TEXT("/../")) && !Path.EndsWith(TEXT("/.."))
               ? Path
               : FString();
}
} // namespace LauncherData

FString FIsland::LauncherBadge(const Obj& Info) const
{
    const FString Key = LauncherData::ProgramId(Info);
    if (Wayland)
        for (const auto& P : LauncherData::LinuxShortcuts)
            if (Key == P.Id) return P.Badge;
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

FIsland::FLauncher::FLauncher(bool UseWayland)
{
    Defaults.Add(LauncherData::Row(TEXT("none"), TEXT("All apps"), TEXT("devices")));
    Defaults.Add(LauncherData::Row(TEXT("browser"), TEXT("Browser picker"), TEXT("desktop_browser")));
    if (UseWayland)
    {
        LinuxCatalog({});
        return;
    }
    for (const auto& P : LauncherData::Programs)
    {
        const Obj Data = LauncherData::Row(P.Id, P.Title, P.Art, P.Exe);
        Defaults.Add(Data);
        const FString Id(P.Id);
        if (Id == TEXT("chrome") || Id == TEXT("edge")) Browsers.Add(Data);
    }
    Browsers.Add(LauncherData::Row(TEXT("web"), TEXT("Island browser"), TEXT("browser")));
}

void FIsland::FLauncher::LinuxCatalog(const Obj& Result)
{
    Apps.Reset();
    Browsers.Reset();
    Defaults.SetNum(2);
    IconData.Reset();
    FileManager.Reset();
    TMap<FString, Obj> Installed;
    for (const auto& V : Array(Result, TEXT("apps")))
    {
        const Obj Data = V->AsObject();
        const FString Kind = Str(Data, TEXT("kind"));
        if (Kind.IsEmpty() || Str(Data, TEXT("name")).IsEmpty()) continue;
        Installed.Add(Kind, Data);
        if (Flag(Data, TEXT("file_manager"))) FileManager = Kind;
        const FString Icon = Str(Data, TEXT("icon"));
        if (!Icon.IsEmpty() && Icon.Len() <= 65536) IconData.Add(Kind, Icon);
    }
    for (const auto& P : LauncherData::LinuxShortcuts)
    {
        const Obj InstalledApp = Installed.FindRef(P.Id);
        if (P.Optional && !InstalledApp) continue;
        const Obj Data = LauncherData::Row(P.Id, P.Title, P.Badge);
        Data->SetStringField(TEXT("terms"), FString(P.Terms) + TEXT(" ") + Str(InstalledApp, TEXT("terms")));
        Defaults.Add(Data);
        Apps.Add(Data);
        if (FString(P.Id) == TEXT("firefox") || FString(P.Id) == TEXT("chrome")) Browsers.Add(Data);
    }
    for (const auto& Pair : Installed)
    {
        // The compositor verifies this opaque ID again before launch.
        if (!Pair.Key.StartsWith(TEXT("xdg-")) || Pair.Key.Len() != 36) continue;
        const Obj Data = LauncherData::Row(Pair.Key, Str(Pair.Value, TEXT("name")), TEXT("devices"));
        Data->SetStringField(TEXT("terms"), Str(Pair.Value, TEXT("terms")));
        Apps.Add(Data);
    }
}

FString FIsland::FLauncher::DefaultFor(const Obj& Data, bool UseWayland)
{
    if (Flag(Data, TEXT("open_t3"))) return TEXT("t3");
    const FString Program = Str(Data, TEXT("open_native"));
    if (Program == TEXT("browser")) return Program;
    if (UseWayland)
    {
        for (const auto& P : LauncherData::LinuxShortcuts)
            if (Program == P.Id) return Program;
    }
    else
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
    TArray<FString> Words;
    Filter.ParseIntoArrayWS(Words);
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
        if (!LauncherData::Matches(Data, Words)) continue;
        if (!Previous.IsEmpty() && Str(Data, FieldName) == Previous) Cursor = Visible.Num();
        Visible.Add(Data);
    }
}

void FIsland::FLauncher::Show(EPage NewPage, const FString& Program)
{
    Mode = NewPage;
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
            const Obj Result =
                G.Command(TEXT("desktop"), !Indexed || Force ? TEXT("catalog") : TEXT("catalog_poll"), Revision);
            Indexed = true;
            Scanning = Flag(Result, TEXT("pending"));
            NextCatalog = G.Elapsed + .12;
            if (G.Wayland && Result->HasField(TEXT("apps")))
            {
                Revision = FString::FromInt(int(Num(Result, TEXT("revision"))));
                const auto Previous = MoveTemp(IconData);
                LinuxCatalog(Result);
                for (auto It = Pictures.CreateIterator(); It; ++It)
                    if (Previous.FindRef(It.Key()) != IconData.FindRef(It.Key()))
                    {
                        if (It.Value()) G.Owner->Resources.Remove(It.Value());
                        It.RemoveCurrent();
                    }
                Changed = true;
            }
            else if (Result->HasField(TEXT("apps")))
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
            if (G.Wayland && Str(Data, TEXT("computer")) != G.LauncherOwner()) continue;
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
    if (!G.Testing && !G.Wayland && G.LaunchSlot >= 0) G.Command(TEXT("desktop"), TEXT("cancel_launch"));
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
        if (G.Wayland && !G.Frames.FindRef(Slot))
            G.AwaitingDesk = Slot;
        else
            G.ScreenAction(G.LauncherVR ? TEXT("spatial") : TEXT("focus"), {});
        return;
    }
    const auto* Source = Windows.FindByPredicate([&](const Obj& Data) { return Str(Data, TEXT("token")) == Token; });
    if (!Source)
    {
        G.Toast(TEXT("That window has changed. Choose a window again."));
        return;
    }
    if (G.Wayland)
    {
        // Re-attaching a detached app must keep its original desktop profile.
        const FString ComputerId = Str(*Source, TEXT("computer"));
        if (!ComputerId.IsEmpty()) Computer = ComputerId;
    }
    if (FindSlot(G)) G.ScreenAction(TEXT("bind"), Token);
}

FString FIsland::FLauncher::BrowserFor(const FIsland& G, const FString& ComputerId)
{
    return Str(Child(G.Settings, TEXT("wayland_browsers")), ComputerId) == TEXT("chrome") ? TEXT("chrome")
                                                                                          : TEXT("firefox");
}

void FIsland::FLauncher::OpenLinux(FIsland& G, const FString& AppId, bool AlwaysNew, const TArray<FString>& Sites)
{
    if (!G.Wayland || G.Testing) return;
    const FString ComputerId = G.LauncherOwner();
    FString Kind = AppId == TEXT("web") ? BrowserFor(G, ComputerId) : AppId;
    if (Kind == TEXT("explorer") || Kind == TEXT("nautilus"))
        Kind = FileManager.IsEmpty() ? TEXT("nautilus") : FileManager;
    if (Kind == TEXT("notepad")) Kind = TEXT("editor");
    const bool Fresh = AlwaysNew || !Sites.IsEmpty();
    if (!Fresh && G.PaneManager)
    {
        // Open or resume targets the most recently focused matching window
        // on this computer, including minimized windows and other pages.
        const auto& Stack = G.PaneManager->Stack;
        for (int I = Stack.Num() - 1; I >= 0; --I)
        {
            const int Slot = Stack[I];
            const auto* View = G.ScreenViews.Find(Slot);
            if (!View || !G.WindowBelongsTo(Slot, ComputerId) || Identity(View->Info) != Kind) continue;
            Connect(G, Str(View->Info, TEXT("token")));
            return;
        }
    }
    bool Taken[10]{};
    for (const auto& Window : Windows)
    {
        if (Identity(Window) != Kind || Str(Window, TEXT("computer")) != ComputerId) continue;
        const int Instance = int(Num(Window, TEXT("instance"), -1));
        if (Instance >= 0 && Instance < 10) Taken[Instance] = true;
        if (!Fresh)
        {
            Connect(G, Str(Window, TEXT("token")));
            return;
        }
    }
    if (!FindSlot(G)) return;
    int Instance = 0;
    while (Instance < 10 && Taken[Instance])
        ++Instance;
    if (Instance == 10)
    {
        G.Toast(TEXT("Close an app before opening another window."));
        return;
    }
    const Obj Request = Json({{TEXT("kind"), Kind}, {TEXT("computer"), ComputerId}, {TEXT("instance"), Instance}});
    if (Kind == TEXT("editor") || Kind == TEXT("terminal") || Kind == TEXT("opencode") || Kind == TEXT("codex") ||
        Kind == TEXT("nautilus"))
    {
        const auto Folder = LauncherData::ProjectFolder(G);
        if (!Folder.IsEmpty()) Request->SetStringField(TEXT("folder"), Folder);
    }
    if (!Sites.IsEmpty())
    {
        Request->SetStringField(TEXT("url"), Sites[0]);
        List Extra;
        for (int I = 1; I < 4 && Sites.IsValidIndex(I); ++I)
            Extra.Add(Field(Sites[I]).Value);
        Request->SetArrayField(TEXT("extra_tabs"), Extra);
    }
    const Obj Result = G.Command(TEXT("desktop"), TEXT("launch"), Write(Request));
    const FString Token = Str(Result, TEXT("token"));
    if (Token.IsEmpty()) return;
    // The Linux compositor allocates a token immediately. Drawing the first
    // buffer and giving the new surface focus happen later in PollScreens.
    const int Slot = Bound(G, Token);
    if (Slot >= 0)
    {
        Connect(G, Token);
        return;
    }
    Opening = DisplayName(Kind);
    G.ScreenAction(TEXT("bind"), Token);
    NextList = 0.;
    G.NextDesk = 0.;
}

void FIsland::FLauncher::Choose(FIsland& G, const FString& Program, bool AlwaysNew)
{
    Cancel(G);
    if (Program == TEXT("browser"))
    {
        Show(EPage::Browser);
        return;
    }
    if (!G.Wayland && Program == TEXT("web"))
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
    if (G.Wayland)
    {
        OpenLinux(G, Program, AlwaysNew);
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
    if (!Launcher) Launcher = MakeShared<FLauncher>(Wayland);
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
        L.Choose(*this, FLauncher::DefaultFor(Item(L.Computer), Wayland), false);
    else if (Wayland && Op == TEXT("prefer") && (Arg == TEXT("chrome") || Arg == TEXT("firefox")))
    {
        const auto Prefs = Copy(Child(Settings, TEXT("wayland_browsers")));
        Prefs->SetStringField(LauncherOwner(), Arg);
        Settings->SetObjectField(TEXT("wayland_browsers"), Prefs);
        Save();
    }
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
    else if (Op == TEXT("resume") || Op == TEXT("disconnect") || (Op == TEXT("pc") && !Wayland) || Op == TEXT("visor"))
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
    if (!Launcher) Launcher = MakeShared<FLauncher>(Wayland);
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
    else if (Wayland && Press(EKeys::Tab))
        L.Move(Shift ? -1 : 1);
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
    // A delayed registry response must preserve built-ins, merge their
    // metadata once, and leave the selected desktop ID usable as-is.
    FLauncher LinuxPicker(true);
    const auto BeforeScan = LinuxPicker.Apps;
    const FString AppId = TEXT("xdg-0123456789abcdef0123456789abcdef");
    const auto EditorRow = Json({{TEXT("kind"), TEXT("editor")}, {TEXT("name"), TEXT("Mousepad")}});
    const auto OtherRow =
        Json({{TEXT("kind"), AppId}, {TEXT("name"), TEXT("Canvas")}, {TEXT("terms"), TEXT("paint sketch")}});
    const auto BrowserRow = Json({{TEXT("kind"), TEXT("chrome")}, {TEXT("name"), TEXT("Google Chrome")}});
    LinuxPicker.LinuxCatalog(Json({{TEXT("apps"), Rows({EditorRow, OtherRow, BrowserRow})}}));
    for (int I = 0; I < BeforeScan.Num(); ++I)
        Ok &=
            LinuxPicker.Apps.IsValidIndex(I) && Str(LinuxPicker.Apps[I], TEXT("id")) == Str(BeforeScan[I], TEXT("id"));
    LinuxPicker.Filter = TEXT("text editor");
    LinuxPicker.FilterRows();
    Ok &= LinuxPicker.Visible.Num() == 1 && LinuxPicker.CommandFor(LinuxPicker.Visible[0]) == TEXT("open:editor");
    LinuxPicker.Filter = TEXT("sketch canvas");
    LinuxPicker.FilterRows();
    Ok &= LinuxPicker.Visible.Num() == 1 && LinuxPicker.CommandFor(LinuxPicker.Visible[0]) == TEXT("open:") + AppId;
    Ok &= LinuxPicker.Identity(EditorRow) == TEXT("editor") && LinuxPicker.Browsers.Num() == 2;
    LinuxPicker.LinuxCatalog({});
    LinuxPicker.FilterRows();
    Ok &= LinuxPicker.Visible.IsEmpty() && LinuxPicker.Browsers.Num() == 1;
    Open(TEXT(""));
    DeskSlot = OldSlot;
    LauncherVR = OldVR;
    Launcher = Previous;
    return Ok;
}
} // namespace Bay
