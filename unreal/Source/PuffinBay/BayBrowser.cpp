#include "Island.h"

namespace Bay
{
Obj FIsland::WebActivity(const FString& ProfileKey)
{
    if (ProfileKey.IsEmpty()) return BrowserPrefs;
    Obj Profiles = Child(BrowserPrefs, TEXT("corners"));
    if (!Profiles)
    {
        Profiles = Json();
        BrowserPrefs->SetObjectField(TEXT("corners"), Profiles);
    }
    Obj Activity = Child(Profiles, ProfileKey);
    if (!Activity)
    {
        Activity = Json({{TEXT("history_on"), Flag(BrowserPrefs, TEXT("history_on"), true)}});
        Profiles->SetObjectField(ProfileKey, Activity);
    }
    return Activity;
}

void FIsland::WebNotice(const Obj& Event)
{
    const FString Op = Str(Event, TEXT("cmd"));
    if (Op == TEXT("zoom_saved"))
    {
        const Obj Activity = WebActivity(Str(Event, TEXT("profile")));
        const Obj Zooms = Copy(Child(Activity, TEXT("zooms")));
        const double Scale = Num(Event, TEXT("value"), 1.);
        if (Scale == 1.)
            Zooms->RemoveField(Str(Event, TEXT("site")));
        else
            Zooms->SetNumberField(Str(Event, TEXT("site")), Scale);
        Activity->SetObjectField(TEXT("zooms"), Zooms);
        WebDirty = true;
    }
    else if (Op == TEXT("download"))
    {
        const FString Path = Str(Event, TEXT("path"));
        if (!Flag(Event, TEXT("ok")) || Path.IsEmpty())
        {
            Toast(Str(Event, TEXT("error"), TEXT("Page could not be saved.")));
            return;
        }
        const FString Key = Str(Event, TEXT("workspace"), Corner);
        const Obj Project = Child(Projects, Key);
        Task(TEXT("import"),
             Json({{TEXT("path"), Path}, {TEXT("download"), Key}, {TEXT("holder"), Str(Project, TEXT("inbox"))}}));
    }
    else if (Op == TEXT("clip"))
    {
        const List& Tabs = Array(BrowserState, TEXT("tabs"));
        const int Index = int(Num(BrowserState, TEXT("current")));
        if (!Tabs.IsValidIndex(Index) || Str(Event, TEXT("url")) != Str(Tabs[Index]->AsObject(), TEXT("url"))) return;
        const FString Text =
            Str(Event, TEXT("title")) + TEXT("\n") + Str(Event, TEXT("url")) + TEXT("\n\n") + Str(Event, TEXT("text"));
        if (Str(Event, TEXT("receiver")) == TEXT("board"))
            PinPage(Str(Event, TEXT("title")), Str(Event, TEXT("url")), Str(Event, TEXT("text")));
        else if (Str(Event, TEXT("receiver")) == TEXT("codex"))
        {
            Open(TEXT("Pip"));
            Ask(TEXT("pip"), Text);
        }
        else
            Task(TEXT("import"), Json({{TEXT("name"), TEXT("Web excerpt.txt")}, {TEXT("text"), Text}}));
    }
}

void FIsland::WebList(const FString& Menu)
{
    if (WebMenu != Menu) Page = 0;
    WebMenu = Menu;
    if (Flag(BrowserState, TEXT("visible"))) AppResult(TEXT("web"), Command(TEXT("web"), TEXT("hide")));
    WebRows.Reset();
    auto Add = [&](const FString& Label, const FString& Op) { WebRows.Emplace(Label, TEXT("app:") + Op); };
    const Obj Activity = WebActivity(Str(BrowserState, TEXT("profile")));
    if (Menu == TEXT("tabs"))
    {
        int Index = 0;
        for (const Val& V : Array(BrowserState, TEXT("tabs")))
        {
            const Obj Tab = V->AsObject();
            const FString Prefix = (Index == int(Num(BrowserState, TEXT("current"))) ? TEXT("Current  ") : TEXT(""));
            Add(Prefix + Str(Tab, TEXT("title"), Str(Tab, TEXT("url"))) +
                    (Flag(Tab, TEXT("muted")) ? TEXT("   [muted]") : TEXT("")),
                TEXT("tab:") + FString::FromInt(Index++));
        }
        for (const auto& It : Projects->Values)
        {
            const FString Key = FString(It.Key);
            if (Key == Corner) continue;
            const Obj Session = Child(Child(BrowserPrefs, TEXT("sessions")), Key);
            const List &Urls = Array(Session, TEXT("urls")), &Titles = Array(Session, TEXT("titles"));
            for (int I = 0; I < Urls.Num(); ++I)
                Add(Str(It.Value->AsObject(), TEXT("name")) + TEXT("   /   ") +
                        (Titles.IsValidIndex(I) ? Titles[I]->AsString() : Urls[I]->AsString()),
                    TEXT("othertab:") + FString::FromInt(I) + TEXT(":") + Key);
        }
    }
    else if (Menu == TEXT("history") || Menu == TEXT("favorites"))
    {
        const bool Stars = Menu == TEXT("favorites");
        if (!Stars)
            Add(Flag(Activity, TEXT("history_on"), true) ? TEXT("Pause history") : TEXT("Record history"),
                TEXT("historytoggle"));
        for (const auto& V : Array(Stars ? BrowserPrefs : Activity, Stars ? TEXT("stars") : TEXT("visits")))
        {
            const Obj Record = V->AsObject();
            const FString Url = Str(Record, TEXT("url"));
            Add(Str(Record, TEXT("title"), Url) + TEXT("    ") + Url, TEXT("visit:") + Url);
        }
    }
    else if (Menu == TEXT("downloads"))
    {
        for (const auto& V : Array(BrowserState, TEXT("downloads")))
        {
            const Obj TransferInfo = V->AsObject();
            const FString Token = Str(TransferInfo, TEXT("id"));
            const double Total = Num(TransferInfo, TEXT("total"));
            const FString Label =
                Str(TransferInfo, TEXT("title")) +
                (Total > 0. ? FString::Printf(TEXT("  %.0f%%"), Num(TransferInfo, TEXT("bytes")) * 100. / Total)
                            : FString());
            const bool Paused = Flag(TransferInfo, TEXT("paused"));
            Add((Paused ? TEXT("Resume   ") : TEXT("Pause   ")) + Label,
                (Paused ? TEXT("resume_download:") : TEXT("pause_download:")) + Token);
            Add(TEXT("Cancel   ") + Label, TEXT("cancel_download:") + Token);
        }
        for (const auto& V : Array(Activity, TEXT("deliveries")))
        {
            const Obj Delivery = V->AsObject();
            const FString Key = Str(Delivery, TEXT("id"));
            Add(Str(Delivery, TEXT("title")) + (Item(Key) ? TEXT("   /   View item") : TEXT("   /   View archive")),
                TEXT("received:") + Key);
        }
    }
    else if (Menu == TEXT("provider"))
    {
        for (const FString Provider : {TEXT("DuckDuckGo"), TEXT("Bing"), TEXT("Google"), TEXT("Brave")})
            Add(Provider + (Provider == Str(BrowserPrefs, TEXT("provider"), TEXT("DuckDuckGo"))
                                ? TEXT("   /   Current provider")
                                : TEXT("")),
                TEXT("engine:") + Provider);
    }
    else
    {
        Add(TEXT("Search or enter an address"), TEXT("address"));
        Add(TEXT("Favorites"), TEXT("favorites"));
        Add(TEXT("History"), TEXT("history"));
        Add(TEXT("Downloads"), TEXT("downloads"));
        Add(TEXT("Island file tray"), TEXT("tray"));
        Add(TEXT("Reopen a closed tab"), TEXT("reopen"));
        Add(TEXT("Search engine"), TEXT("provider"));
        if (Array(BrowserState, TEXT("tabs")).Num())
        {
            Add(TEXT("Add or remove favorite"), TEXT("pin"));
            Add(TEXT("Pin or unpin this tab"), TEXT("pin_tab"));
            Add(TEXT("Mute or unmute this tab"), TEXT("mute"));
            Add(TEXT("Find on this page"), TEXT("find"));
            Add(TEXT("Save a web link to pockets"), TEXT("compass"));
            Add(TEXT("Pin this page and selection to the board"), TEXT("clip:board"));
            Add(TEXT("Save selected text to pockets"), TEXT("clip:notes"));
            Add(TEXT("Ask Pip about selected text"), TEXT("clip:codex"));
            Add(TEXT("Save page as a PDF"), TEXT("save_pdf"));
            Add(TEXT("Take a page photo"), TEXT("photograph"));
            Add(TEXT("Print page"), TEXT("print"));
            Add(TEXT("Zoom in"), TEXT("larger"));
            Add(TEXT("Zoom out"), TEXT("smaller"));
            Add(TEXT("Reset zoom"), TEXT("normal"));
            Add(TEXT("Open developer tools"), TEXT("devtools"));
        }
    }
}

bool FIsland::BrowserAction(const FString& Name, const FString& Value)
{
    const Obj Deck = BrowserState;
    const List& Pages = Array(Deck, TEXT("tabs"));
    const int Current = int(Num(BrowserState, TEXT("current")));
    const Obj Tab = Pages.IsValidIndex(Current) ? Pages[Current]->AsObject() : nullptr;
    const FString Url = Str(Tab, TEXT("url"));
    const Obj Activity = WebActivity(Str(BrowserState, TEXT("profile")));
    if (Name == TEXT("menu") || Name == TEXT("home") || Name == TEXT("downloads") || Name == TEXT("history") ||
        Name == TEXT("favorites") || Name == TEXT("tabs") || Name == TEXT("provider") || Name == TEXT("favorites_bar"))
    {
        WebList(Name == TEXT("favorites_bar") ? TEXT("favorites") : Name);
        return true;
    }
    if (Name == TEXT("engine"))
    {
        BrowserPrefs->SetStringField(TEXT("provider"), Value);
        WebDirty = true;
        AppResult(TEXT("web"), Command(TEXT("web"), TEXT("provider"), Value));
        WebList(TEXT("provider"));
        return true;
    }
    if (Name == TEXT("historytoggle"))
    {
        Activity->SetBoolField(TEXT("history_on"), !Flag(Activity, TEXT("history_on"), true));
        WebDirty = true;
        WebList(TEXT("history"));
        return true;
    }
    if (Name == TEXT("pause_download") || Name == TEXT("resume_download") || Name == TEXT("cancel_download"))
    {
        AppResult(TEXT("web"), Command(TEXT("web"), Name, Value));
        WebList(TEXT("downloads"));
        return true;
    }
    if (Name == TEXT("received"))
    {
        if (Item(Value))
            Open(TEXT("Inspect"), Value);
        else
            Open(TEXT("Archive"));
        return true;
    }
    if (Name == TEXT("othertab"))
    {
        FString Index, Key;
        if (Value.Split(TEXT(":"), &Index, &Key) && Child(Projects, Key))
        {
            Action(TEXT("corner:") + Key);
            StartApp(TEXT("web"));
            if (App == TEXT("web") && Corner == Key && !Entry) WorkspaceAction(TEXT("app:tab:") + Index);
        }
        return true;
    }
    if (Name == TEXT("close"))
    {
        if (Tab && Flag(Activity, TEXT("history_on"), true) &&
            (Url.StartsWith(TEXT("http://")) || Url.StartsWith(TEXT("https://"))))
        {
            List Closed = Array(Activity, TEXT("closed"));
            Closed.Insert(Field(Url).Value, 0);
            if (Closed.Num() > 22) Closed.SetNum(22);
            Activity->SetArrayField(TEXT("closed"), Closed);
            WebDirty = true;
        }
        const Obj Info = Command(TEXT("web"), TEXT("close"), Value, 0, AppRect());
        AppResult(TEXT("web"), Info);
        if (!Info->HasField(TEXT("error")))
        {
            if (Array(Info, TEXT("tabs")).IsEmpty())
                WebList(TEXT("home"));
            else if (!WebMenu.IsEmpty())
                WebList(TEXT("tabs"));
        }
        return true;
    }
    if (Name == TEXT("pin") && !Url.IsEmpty())
    {
        List Stars = Array(BrowserPrefs, TEXT("stars"));
        const int Index =
            Stars.IndexOfByPredicate([&](const Val& V) { return Str(V->AsObject(), TEXT("url")) == Url; });
        if (Index >= 0)
            Stars.RemoveAt(Index);
        else
            Stars.Insert(Field(Json({{TEXT("title"), Str(Tab, TEXT("title"))}, {TEXT("url"), Url}})).Value, 0);
        BrowserPrefs->SetArrayField(TEXT("stars"), Stars);
        WebDirty = true;
        if (!WebMenu.IsEmpty()) WebList(TEXT("favorites"));
        return true;
    }
    if (Name == TEXT("visit") || Name == TEXT("reopen"))
    {
        List Closed = Array(Activity, TEXT("closed"));
        if (Name == TEXT("reopen") && Closed.IsEmpty())
        {
            WebList(TEXT("history"));
            return true;
        }
        const FString Address = Name == TEXT("reopen") ? Closed[0]->AsString() : Value;
        WebMenu.Reset();
        const Obj Info = Command(TEXT("web"), TEXT("new"), Address, 0, AppRect());
        AppResult(TEXT("web"), Info);
        if (!Info->HasField(TEXT("error")) && Name == TEXT("reopen"))
        {
            Closed.RemoveAt(0);
            Activity->SetArrayField(TEXT("closed"), Closed);
            WebDirty = true;
        }
        return true;
    }
    if (Name == TEXT("escape") && !WebTheater) return true;
    if (!WebMenu.IsEmpty())
    {
        WebMenu.Reset();
        if (Tab) AppResult(TEXT("web"), Command(TEXT("web"), TEXT("show"), {}, 0, AppRect()));
    }
    if (Name == TEXT("resume"))
    {
        if (!Tab) Ask(TEXT("address"));
        return true;
    }
    if (Name == TEXT("theater") || Name == TEXT("escape"))
    {
        WebTheater = !WebTheater;
        AppResult(TEXT("web"), Command(TEXT("web"), TEXT("resize"), {}, 0, AppRect()));
        if (SplitView) AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("resize"), {}, 0, EditorRect()));
        return true;
    }
    if (Name == TEXT("split") && Tab)
    {
        if (SplitView)
        {
            SplitView = false;
            AppResult(TEXT("editor"), Command(TEXT("editor"), TEXT("hide")));
        }
        else
        {
            const Obj Info = Command(TEXT("editor"), TEXT("show"), Write(EditorScene(Corner, {})), 0, EditorRect());
            SplitView = !Info->HasField(TEXT("error"));
            AppResult(TEXT("editor"), Info);
        }
        AppResult(TEXT("web"), Command(TEXT("web"), TEXT("resize"), {}, 0, AppRect()));
        return true;
    }
    if (Name == TEXT("compass") && Tab)
    {
        Obj Link = NewItem(TEXT("link"));
        Link->SetStringField(TEXT("url"), Url);
        Link->SetStringField(TEXT("name"), Str(Tab, TEXT("title"), Url).Left(65));
        PutInPockets(Rows({Link}));
        return true;
    }
    if (Name == TEXT("find"))
    {
        Ask(TEXT("webfind"));
        return true;
    }
    if (Name.IsNumeric() && Name.Len() == 1 && Tab)
    {
        const int Index = Name == TEXT("9") ? Pages.Num() - 1 : FCString::Atoi(*Name) - 1;
        if (Pages.IsValidIndex(Index))
            AppResult(TEXT("web"), Command(TEXT("web"), TEXT("tab"), FString::FromInt(Index), 0, AppRect()));
        return true;
    }
    return false;
}
} // namespace Bay
