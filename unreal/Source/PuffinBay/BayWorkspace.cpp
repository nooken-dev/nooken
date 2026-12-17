#include "Island.h"
#include "BayLauncher.h"
#include "Components/AudioComponent.h"
#include "GameFramework/PlayerController.h"
#include "HAL/PlatformApplicationMisc.h"

namespace Bay
{
List FIsland::AppRect() const
{
    int W = 0, H = 0;
    PC->GetViewportSize(W, H);
    const int Top = App == TEXT("web") && WebTheater ? 0 : 64;
    return Rows({0, Top, FMath::Max(SplitView ? W / 2 : W, 1), FMath::Max(H - Top, 1)});
}

List FIsland::EditorRect() const
{
    int W = 0, H = 0;
    PC->GetViewportSize(W, H);
    const int Top = WebTheater ? 0 : 64;
    return Rows({W / 2, Top, FMath::Max(W - W / 2, 1), FMath::Max(H - Top, 1)});
}

static Obj ActivePage(const Obj& Info)
{
    const List& Tabs = Array(Info, TEXT("tabs"));
    const int Index = int(Num(Info, TEXT("current")));
    return Tabs.IsValidIndex(Index) ? Tabs[Index]->AsObject() : nullptr;
}

void FIsland::StoreTabs()
{
    const FString Key = Str(BrowserState, TEXT("workspace"));
    if (!BrowserPrefs || !RestoredBrowsers.Contains(Key)) return;
    Obj Sessions = Child(BrowserPrefs, TEXT("sessions"));
    if (!Sessions)
    {
        Sessions = Json();
        BrowserPrefs->SetObjectField(TEXT("sessions"), Sessions);
    }
    List Urls, Titles, Muted;
    int Index = 0, Pins = 0, Current = 0;
    for (const Val& Tab : Array(BrowserState, TEXT("tabs")))
    {
        const Obj PageInfo = Tab->AsObject();
        const FString Url = Str(PageInfo, TEXT("url"));
        const bool SelectedPage = Index++ <= int(Num(BrowserState, TEXT("current")));
        if (!Url.StartsWith(TEXT("https://")) && !Url.StartsWith(TEXT("http://"))) continue;
        if (SelectedPage) Current = Urls.Num();
        if (Flag(PageInfo, TEXT("pinned"))) ++Pins;
        Urls.Add(Field(Url).Value);
        Titles.Add(Field(Str(PageInfo, TEXT("title"))).Value);
        Muted.Add(Field(Flag(PageInfo, TEXT("muted"))).Value);
    }
    const Obj Next = Json({{TEXT("urls"), Urls},
                           {TEXT("titles"), Titles},
                           {TEXT("current"), Current},
                           {TEXT("pins"), Pins},
                           {TEXT("muted"), Muted}});
    const Obj Prev = Child(Sessions, Key);
    if (!WebDirty && Prev && Write(Prev) == Write(Next)) return;
    Sessions->SetObjectField(Key, Next);
    WebDirty = Command(TEXT("prefs"), TEXT("browser"), Write(BrowserPrefs))->HasField(TEXT("error"));
}

void FIsland::ShutdownApps()
{
    App.Reset();
    if (BrowserState)
    {
        AppResult(TEXT("web"), Command(TEXT("web"), TEXT("hide")));
        StoreTabs();
    }
    if (EditorState)
    {
        AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("hide")));
        AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("saved-query")));
        const double Limit = FPlatformTime::Seconds() + 1.2;
        while (Flag(EditorState, TEXT("pending")) && FPlatformTime::Seconds() < Limit)
        {
            FPlatformApplicationMisc::PumpMessages(true);
            FPlatformProcess::Sleep(.01f);
            AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("status")));
        }
        if (!Flag(EditorState, TEXT("pending")) && Flag(EditorState, TEXT("dirty")))
        {
            AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("keep-drafts")));
            const double Deadline = FPlatformTime::Seconds() + 12.;
            while (Flag(EditorState, TEXT("keeping")) && FPlatformTime::Seconds() < Deadline)
            {
                FPlatformApplicationMisc::PumpMessages(true);
                FPlatformProcess::Sleep(.02f);
                AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("status")));
            }
        }
    }
    if (Projects) Command(TEXT("prefs"), TEXT("projects"), Write(Projects));
}

Obj FIsland::EditorScene(const FString& Key, const FString& Target) const
{
    const Obj Project = Child(Projects, Key);
    const Obj File = Item(Target);
    Obj Scene = Json({{TEXT("key"), Key},
                      {TEXT("name"), Str(Project, TEXT("name"))},
                      {TEXT("project"), Str(Project, TEXT("path"))},
                      {TEXT("theme"), Str(Project, TEXT("theme"), TEXT("light"))},
                      {TEXT("files"), Array(Project, TEXT("files"))},
                      {TEXT("current"), Num(Project, TEXT("current"))},
                      {TEXT("fontSize"), Num(Project, TEXT("fontSize"), 15.)},
                      {TEXT("wrap"), Flag(Project, TEXT("wrap"))},
                      {TEXT("typing"), Flag(Project, TEXT("typing"), true)}});
    if (Project && Project->HasField(TEXT("layout")))
        Scene->SetField(TEXT("layout"), Project->TryGetField(TEXT("layout")));
    if (Str(File, TEXT("kind")) == TEXT("code_pin"))
        Scene->SetObjectField(TEXT("open"),
                              Json({{TEXT("relative"), Str(File, TEXT("relative"))},
                                    {TEXT("cursor"), Json({{TEXT("line"), Num(File, TEXT("line"), 1.)},
                                                           {TEXT("column"), Num(File, TEXT("column"), 1.)}})}}));
    else if (!Str(File, TEXT("asset")).IsEmpty())
        Scene->SetObjectField(TEXT("open"),
                              Json({{TEXT("asset"), Str(File, TEXT("asset"))}, {TEXT("name"), Title(Target)}}));
    return Scene;
}

void FIsland::StartApp(const FString& Name, const FString& Value)
{
    const FString Requested = Name, Target = Value;
    if (Testing) return;
    if (Wayland && (Requested == TEXT("web") || (Requested == TEXT("editor") && Target.IsEmpty())))
    {
        LauncherAction(TEXT("apps"));
        if (Target.IsEmpty())
            Launcher->Choose(*this, Requested, false);
        else
            Launcher->OpenLinux(*this, TEXT("web"), true, {Target});
        return;
    }
    if (Requested == TEXT("desktop") || Requested == TEXT("windows"))
    {
        LauncherAction(Requested == TEXT("windows") ? TEXT("windows") : TEXT("apps"));
        if (!Target.IsEmpty()) ScreenAction(TEXT("bind"), Target);
        return;
    }
    if (Requested == TEXT("media"))
    {
        Play(Target);
        return;
    }
    if (Requested == TEXT("reader"))
    {
        const FString Asset = Str(Item(Target), TEXT("asset"));
        if (Asset.IsEmpty())
        {
            Toast(TEXT("Choose a PDF first."));
            return;
        }
        Open(TEXT("Reader"), Target);
        ReaderId = Asset;
        App = TEXT("reader");
        const Obj Info = Command(App, TEXT("open"), ReaderId, 0, AppRect());
        if (Info->HasField(TEXT("error")))
        {
            App.Reset();
            Back();
            return;
        }
        AppResult(TEXT("reader"), Info);
        return;
    }
    if (Requested == TEXT("editor"))
    {
        const Obj File = Item(Target);
        const bool Source = Str(File, TEXT("kind")) == TEXT("code_pin");
        const FString Key = Source ? Str(File, TEXT("project")) : Corner;
        const Obj Project = Child(Projects, Key);
        if (!Project)
        {
            Toast(TEXT("That work corner is unavailable."));
            return;
        }
        Open(TEXT("Editor"), Target);
        Corner = Key;
        const Obj Scene = EditorScene(Key, Target);
        App = TEXT("editor");
        const Obj Info = Command(App, TEXT("show"), Write(Scene), 0, AppRect());
        if (Info->HasField(TEXT("error")))
        {
            App.Reset();
            Back();
            return;
        }
        AppResult(TEXT("editor"), Info);
        return;
    }
    if (Requested != TEXT("web")) return;
    Open(TEXT("Browser"));
    VisitedUrl.Reset();
    WebMenu.Reset();
    WebTheater = SplitView = false;
    const bool Isolated = Flag(Child(Projects, Corner), TEXT("separate_sites"));
    if (!BrowserPrefs)
    {
        BrowserPrefs = Command(TEXT("prefs"), TEXT("browser"));
        if (BrowserPrefs->HasField(TEXT("error")))
        {
            BrowserPrefs.Reset();
            Back();
            return;
        }
        Command(TEXT("web"), TEXT("provider"), Str(BrowserPrefs, TEXT("provider")));
    }
    StoreTabs();
    Obj Info = Command(TEXT("web"), Isolated ? TEXT("workspace_local") : TEXT("workspace"), Corner, 0, AppRect());
    if (Info->HasField(TEXT("error")) || Str(Info, TEXT("workspace")) != Corner ||
        Str(Info, TEXT("profile")) != (Isolated ? Corner : FString()))
    {
        Back();
        return;
    }
    if (!RestoredBrowsers.Contains(Corner))
    {
        const Obj Session = Child(Child(BrowserPrefs, TEXT("sessions")), Corner);
        if (Array(Info, TEXT("tabs")).IsEmpty() && !Array(Session, TEXT("urls")).IsEmpty())
        {
            Info = Command(TEXT("web"), TEXT("restore"), Write(Session), 0, AppRect());
            if (Info->HasField(TEXT("error")))
            {
                Back();
                return;
            }
        }
        RestoredBrowsers.Add(Corner);
    }
    App = TEXT("web");
    AppResult(TEXT("web"), Info);
    const Obj Zooms = Child(WebActivity(Str(Info, TEXT("profile"))), TEXT("zooms"));
    if (Zooms) AppResult(TEXT("web"), Command(TEXT("web"), TEXT("zooms"), Write(Zooms)));
    if (Target.IsEmpty() && Array(Info, TEXT("tabs")).IsEmpty())
    {
        Ask(TEXT("address"));
        return;
    }
    Info = Command(App, Target.IsEmpty() ? TEXT("show") : TEXT("new"), Target, 0, AppRect());
    if (Info->HasField(TEXT("error")))
    {
        App.Reset();
        Back();
        return;
    }
    AppResult(TEXT("web"), Info);
}

void FIsland::AppResult(const FString& Service, const Obj& Result)
{
    if (!Result || Result->HasField(TEXT("error"))) return;
    const FString Source = Service;
    if (Source == TEXT("web"))
    {
        BrowserState = Result;
        if (!Flag(Result, TEXT("visible")))
        {
            WebTheater = false;
            if (SplitView)
            {
                SplitView = false;
                AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("hide")));
            }
        }
    }
    if (Source == TEXT("editor")) EditorState = Result;
    if (Source == App) AppInfo = Result;
    for (const Val& V : Array(Result, TEXT("events")))
    {
        const Obj E = V->AsObject();
        const FString Op = Str(E, TEXT("cmd")), Key = Str(E, TEXT("key"), Corner);
        const Obj Project = Child(Projects, Key);
        if (Op == TEXT("error"))
        {
            Toast(Str(E, TEXT("error")));
            continue;
        }
        if (Source == TEXT("web") && (Op == TEXT("download") || Op == TEXT("zoom_saved")))
        {
            WebNotice(E);
            continue;
        }
        if (Source == TEXT("editor"))
        {
            if (Op == TEXT("session") && Project)
            {
                if (!E->HasField(TEXT("layout"))) Project->RemoveField(TEXT("layout"));
                for (const FString K :
                     {TEXT("files"), TEXT("current"), TEXT("theme"), TEXT("fontSize"), TEXT("wrap"), TEXT("layout")})
                    if (E->HasField(K)) Project->SetField(K, E->TryGetField(K));
                SaveProjectsAt = Elapsed + .26;
                continue;
            }
            if (Op == TEXT("restored_drafts"))
            {
                Toast(TEXT("Restored unsaved Workbench tabs."));
                continue;
            }
            const FString Path = Str(E, TEXT("relative"));
            if (Op == TEXT("collect") && Project && !Path.IsEmpty())
            {
                Task(TEXT("import"), Json({{TEXT("project"), Str(Project, TEXT("path"))},
                                           {TEXT("relative"), Path},
                                           {TEXT("name"), FPaths::GetCleanFilename(Path)}}));
                continue;
            }
            if (Op == TEXT("source_pin"))
            {
                const Obj Cursor = Child(E, TEXT("cursor"));
                Obj Pin = NewItem(TEXT("code_pin"));
                Pin->SetStringField(TEXT("project"), Key);
                Pin->SetStringField(TEXT("relative"), Path);
                Pin->SetStringField(TEXT("name"), FPaths::GetCleanFilename(Path).Left(65));
                Pin->SetNumberField(TEXT("line"), Num(Cursor, TEXT("line"), 1.));
                Pin->SetNumberField(TEXT("column"), Num(Cursor, TEXT("column"), 1.));
                const bool Added = Project && !Path.IsEmpty() && PutInPockets(Rows({Pin}));
                const Obj Receipt =
                    Json({{TEXT("ticket"), Str(E, TEXT("ticket"))},
                          {TEXT("error"), Added ? TEXT("") : TEXT("This source could not be pinned.")}});
                AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("pin-result"), Write(Receipt)));
                continue;
            }
        }
        if ((App != Source && !(SplitView && Source == TEXT("editor"))) || Key != Corner || Entry ||
            !Flag(Result, TEXT("visible")))
            continue;
        if (Source == TEXT("web") &&
            (Str(E, TEXT("workspace"), Corner) != Corner ||
             (E->HasField(TEXT("source")) && Num(E, TEXT("source")) != Num(ActivePage(Result), TEXT("id")))))
            continue;
        if (Op == TEXT("exit") || Op == TEXT("island"))
            Open(TEXT(""));
        else if (Source == TEXT("reader") && Op == TEXT("back"))
            Back();
        else if (Op == TEXT("browser") || Op == TEXT("web_link") || Op == TEXT("link"))
            StartApp(TEXT("web"), Str(E, TEXT("url")));
        else if (Op == TEXT("editor"))
            StartApp(TEXT("editor"));
        else if (Op == TEXT("codex") || Op == TEXT("chat_dock"))
        {
            Open(TEXT("Pip"));
            Ask(TEXT("pip"));
        }
        else if (Op == TEXT("quick_find"))
        {
            Open(TEXT("Find"));
            Ask(TEXT("search"), Query);
        }
        else if (Op == TEXT("go_corner") || Op.StartsWith(TEXT("corner")))
        {
            const auto Keys = CornerKeys();
            const int N = Op == TEXT("go_corner") ? int(Num(E, TEXT("index"))) : FCString::Atoi(*Op.Mid(6)) - 1;
            if (Keys.IsValidIndex(N) && !Keys[N].IsEmpty())
            {
                Action(TEXT("corner:") + Keys[N]);
                StartApp(Source);
            }
        }
        else if (Source == TEXT("web"))
        {
            if (Op == TEXT("clip"))
                WebNotice(E);
            else if (Op == TEXT("tray"))
                FilesAction(TEXT("tray"), {});
            else if (Op == TEXT("photograph"))
                WorkspaceAction(TEXT("app:photograph"));
            else if (Op == TEXT("find"))
                Ask(TEXT("webfind"));
            else if (Op == TEXT("new") && !Str(E, TEXT("url")).IsEmpty())
                StartApp(TEXT("web"), Str(E, TEXT("url")));
            else if (BrowserAction(Op, {}))
                continue;
            else if (Op == TEXT("address") || Op == TEXT("new") || Op == TEXT("close") || Op == TEXT("next") ||
                     Op == TEXT("previous") || Op == TEXT("back") || Op == TEXT("forward") || Op == TEXT("reload") ||
                     Op == TEXT("mute") || Op == TEXT("larger") || Op == TEXT("smaller") || Op == TEXT("normal") ||
                     Op == TEXT("devtools") || Op == TEXT("print") || Op == TEXT("find_next") ||
                     Op == TEXT("find_prev"))
                WorkspaceAction(TEXT("app:") + Op);
        }
    }
}

bool FIsland::WorkspaceAction(const FString& Text)
{
    if (!Text.StartsWith(TEXT("app:"))) return false;
    FString Name = Text.Mid(4), Value;
    const int Separator = Name.Find(TEXT(":"));
    if (Separator >= 0)
    {
        Value = Name.Mid(Separator + 1);
        Name.LeftInline(Separator);
    }
    if (FilesAction(Name, Value)) return true;
    if (App == TEXT("web") && BrowserAction(Name, Value)) return true;
    if (Panel == TEXT("Pip") && PipAction(Name, Value)) return true;
    if (Panel == TEXT("Table") && TableAction(Name, Value)) return true;
    if (Name == TEXT("photograph") && (App == TEXT("web") || App == TEXT("editor")))
    {
        if (WebPhotoAt > 0.)
        {
            Toast(TEXT("The previous photo is still saving."));
            return true;
        }
        const Obj Photo = Command(TEXT("photo"), App);
        if (!Photo->HasField(TEXT("error"))) WebPhotoAt = Elapsed + 12.;
        return true;
    }
    if (Name == TEXT("import") || Name == TEXT("note") || Name == TEXT("link"))
        Ask(Name, Value);
    else if (Name == TEXT("prompt") || Name == TEXT("pip"))
    {
        if (Panel != TEXT("Pip")) Open(TEXT("Pip"));
        Ask(TEXT("pip"));
    }
    else if (Name == TEXT("cancel"))
    {
        for (const auto& It : Jobs)
            if (It.Value == TEXT("codex") && JobCorners.FindRef(It.Key) == Corner)
                Native.Request(TEXT("cancel"), Json({{TEXT("id"), It.Key}}));
    }
    else if (Name == TEXT("table") || Name == TEXT("versions"))
    {
        const FString Key = Value.IsEmpty() ? Selected : Value;
        const FString Asset = Str(Item(Key), TEXT("asset"));
        if (Asset.IsEmpty())
        {
            Toast(TEXT("Choose a file first."));
            return true;
        }
        if (Name == TEXT("table"))
        {
            if (Table && Flag(Table, TEXT("dirty"))) TableDrafts.Add(TableId, Table);
            Open(TEXT("Table"), Key);
            RowIndex = ColIndex = EditRow = EditColumn = 0;
            Table = TableDrafts.FindRef(Key);
            TableId = Key;
            TableWidth = int(Num(Table, TEXT("width")));
            if (Table && Flag(Table, TEXT("dirty"))) return true;
            Table.Reset();
        }
        else
        {
            Open(TEXT("Versions"), Key);
            Listing.Reset();
        }
        Task(Name,
             Json({{TEXT("action"), Name == TEXT("table") ? TEXT("read") : TEXT("list")}, {TEXT("asset"), Asset}}));
    }
    else if (Name == TEXT("copy") && Panel == TEXT("Versions"))
        Task(TEXT("versions"), Json({{TEXT("action"), TEXT("copy")},
                                     {TEXT("asset"), Str(Item(Selected), TEXT("asset"))},
                                     {TEXT("version"), Value}}));
    else if (Name == TEXT("cell") && Table)
    {
        FString Row, Column;
        if (!Value.Split(TEXT(":"), &Row, &Column)) return true;
        EditRow = FCString::Atoi(*Row);
        EditColumn = FCString::Atoi(*Column);
        const List& Data = Array(Table, TEXT("rows"));
        if (!Data.IsValidIndex(EditRow) || EditColumn < 0 || EditColumn >= TableWidth) return true;
        const List& Fields = Data[EditRow]->AsArray();
        Ask(TEXT("cell"), Fields.IsValidIndex(EditColumn) ? Fields[EditColumn]->AsString() : FString());
    }
    else if (Name == TEXT("web") || Name == TEXT("editor") || Name == TEXT("reader") || Name == TEXT("desktop") ||
             Name == TEXT("windows") || Name == TEXT("media"))
        StartApp(Name, Value.IsEmpty() && Name == TEXT("reader") ? Selected : Value);
    else if (Name == TEXT("address") || Name == TEXT("new"))
        Ask(Name, Name == TEXT("address") ? Str(ActivePage(BrowserState), TEXT("url")) : FString());
    else if (App == TEXT("web"))
    {
        if (Name == TEXT("mute")) Value = FString::FromInt(int(Num(ActivePage(BrowserState), TEXT("id"))));
        if (Name == TEXT("pin_tab") && Value.IsEmpty())
            Value = FString::FromInt(int(Num(BrowserState, TEXT("current"))));
        const Obj Result = Command(TEXT("web"), Name, Value, 0, AppRect());
        AppResult(TEXT("web"), Result);
        if (Name == TEXT("close") && Array(Result, TEXT("tabs")).IsEmpty() && !Result->HasField(TEXT("error"))) Back();
    }
    else
        return ScreenAction(Name, Value);
    return true;
}

void FIsland::Poll()
{
    if (EntryResult > 0)
        Submit(EntryValue);
    else if (EntryResult < 0)
        CancelEntry();
    if (!FileKey.IsEmpty()) UpdateFiles();
    if (Testing && Jobs.IsEmpty() && MovieId.IsEmpty() && BoundSlots.IsEmpty()) return;
    PollScreens();
    if (Elapsed >= NextPoll)
    {
        NextPoll = Elapsed + (App.IsEmpty() ? .05 : .016);
        if (WebPhotoAt > 0.)
        {
            if (Elapsed >= WebPhotoAt)
            {
                Command(TEXT("photo"), TEXT("cancel"));
                WebPhotoAt = 0.;
                Toast(TEXT("The page took too long to capture."));
            }
            else
            {
                const Obj Status = Command(TEXT("photo"), TEXT("save"));
                if (!Flag(Status, TEXT("pending")))
                {
                    WebPhotoAt = 0.;
                    const int Ticket = int(Num(Status, TEXT("id")));
                    if (Ticket > 0)
                    {
                        Jobs.Add(Ticket, TEXT("print_photo"));
                        JobParams.Add(Ticket, Json());
                        JobCorners.Add(Ticket, Corner);
                        JobItems.Add(Ticket, Selected);
                        Busy = true;
                    }
                }
            }
        }
        PollJobs();
        if (!App.IsEmpty() && !Entry)
        {
            FIntPoint Size;
            PC->GetViewportSize(Size.X, Size.Y);
            const bool Resize = Size != AppSize;
            AppSize = Size;
            const FString Source = App;
            AppResult(Source,
                      Command(Source, Resize ? TEXT("resize") : TEXT("status"), {}, 0, Resize ? AppRect() : List()));
            if (SplitView)
                AppResult(TEXT("editor"), Command(TEXT("editor"), Resize ? TEXT("resize") : TEXT("status"), {}, 0,
                                                  Resize ? EditorRect() : List()));
        }
        if (Elapsed >= NextBackground)
        {
            NextBackground = Elapsed + (Flag(EditorState, TEXT("any_terminal")) ? .052 : .165);
            if (EditorState && App != TEXT("editor") && !SplitView)
                AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("status")));
            if (BrowserState && App != TEXT("web")) AppResult(TEXT("web"), Command(TEXT("web"), TEXT("status")));
        }
    }
    if (SaveProjectsAt > 0. && Elapsed >= SaveProjectsAt)
    {
        Command(TEXT("prefs"), TEXT("projects"), Write(Projects));
        SaveProjectsAt = 0.;
    }
    if (BrowserState && Elapsed >= SaveBrowserAt)
    {
        SaveBrowserAt = Elapsed + 4.;
        StoreTabs();
    }
    if (App == TEXT("web") && Elapsed >= NextWebList)
    {
        NextWebList = Elapsed + .5;
        if (WebMenu == TEXT("downloads")) WebList(TEXT("downloads"));
        if (Flag(BrowserState, TEXT("visible")))
        {
            const Obj Active = ActivePage(BrowserState);
            const FString Url = Str(Active, TEXT("url"));
            if (Url != VisitedUrl && !Flag(Active, TEXT("loading")) &&
                (Url.StartsWith(TEXT("https://")) || Url.StartsWith(TEXT("http://"))))
            {
                VisitedUrl = Url;
                const Obj Activity = WebActivity(Str(BrowserState, TEXT("profile")));
                if (Flag(Activity, TEXT("history_on"), true))
                {
                    List Visits = Array(Activity, TEXT("visits"));
                    const double Now = double(FDateTime::UtcNow().ToUnixTimestamp());
                    Visits.Insert(Field(Json({{TEXT("url"), Url},
                                              {TEXT("title"), Str(Active, TEXT("title"))},
                                              {TEXT("time"), Now}}))
                                      .Value,
                                  0);
                    if (Visits.Num() > 700) Visits.SetNum(700);
                    Activity->SetArrayField(TEXT("visits"), Visits);
                    WebDirty = true;
                }
            }
        }
    }
    PollWatch();
    if (!Testing && RadioCorner != Corner) TuneRadio();
    if (Music)
    {
        const bool Quiet = RadioQuiet() || Flag(Settings, TEXT("paused")) || Flag(BrowserState, TEXT("audible")) ||
                           (!MovieId.IsEmpty() && !MoviePaused && !Flag(Movie, TEXT("ended")));
        if (Quiet != RadioHeld || Quiet != Music->bIsPaused)
        {
            Music->SetPaused(Quiet);
            RadioHeld = Quiet;
        }
        if (!Quiet)
        {
            SongTime += Elapsed - LastAudio;
            if (SongLength > 0. && SongTime >= SongLength) Song(1);
        }
    }
    LastAudio = Elapsed;
}
} // namespace Bay
