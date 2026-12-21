#include "Island.h"
#include "BayLauncher.h"
#include "BayTiles.h"
#include "HAL/PlatformApplicationMisc.h"
#include "Engine/Texture2D.h"

namespace Bay
{
TArray<FString> FIsland::CornerKeys() const
{
    TArray<FString> Keys;
    Keys.SetNum(6);
    auto Allowed = [&](const FString& Key) {
        const auto Hidden = Child(Settings, TEXT("corners_away"));
        return Child(Projects, Key) && !Keys.Contains(Key) && (!Hidden || !Hidden->HasField(Key));
    };
    const auto& Saved = Array(Settings, TEXT("corner_slots"));
    for (int I = 0; I < 6 && Saved.IsValidIndex(I); ++I)
    {
        const auto Key = Saved[I]->AsString();
        if (Allowed(Key)) Keys[I] = Key;
    }
    if (!Settings->HasField(TEXT("corner_slots")))
    {
        TArray<FString> Ordered;
        for (const auto& V : Array(Settings, TEXT("project_order")))
            Ordered.AddUnique(V->AsString());
        Ordered.AddUnique(TEXT("studio"));
        Ordered.AddUnique(TEXT("paper"));
        for (const auto& It : Projects->Values)
            Ordered.AddUnique(FString(It.Key));
        int Slot = 0;
        for (const auto& Key : Ordered)
            if (Slot < 6 && Allowed(Key)) Keys[Slot++] = Key;
    }
    return Keys;
}

bool FIsland::SaveProject(const Obj& Project)
{
    if (!Project || !Child(Projects, Corner)) return false;
    Obj Next = Copy(Projects);
    Next->SetObjectField(Corner, Project);
    if (Command(TEXT("prefs"), TEXT("projects"), Write(Next))->HasField(TEXT("error"))) return false;
    Projects = Next;
    return true;
}

void FIsland::ResumeCorner()
{
    const auto Last = Child(Child(Projects, Corner), TEXT("resume"));
    const FString View = Str(Last, TEXT("page")), Target = Str(Last, TEXT("id"));
    if (View == TEXT("editor"))
        StartApp(TEXT("editor"), Target);
    else if (View == TEXT("codex"))
        Open(TEXT("Pip"));
    else if (View == TEXT("reader") && Item(Target))
        StartApp(TEXT("reader"), Target);
    else if (View == TEXT("table") && Item(Target))
        WorkspaceAction(TEXT("app:table:") + Target);
    else if (View == TEXT("t3"))
    {
        // The last computer is safe to remember. A window handle is only
        // meaningful in the live session that granted access to it.
        const FString Desk = KindOf(Target) == TEXT("computer") ? Target : Corner;
        if (PaneManager &&
            PaneManager->Order.ContainsByPredicate([&](int Index) { return WindowBelongsTo(Index, Desk); }))
            WindowAction(TEXT("computer:") + Desk);
        else if (Desk != Corner)
            LauncherAction(TEXT("computer:") + Desk);
        else
            StartApp(TEXT("desktop"));
    }
    else
        StartApp(TEXT("web"));
}

bool FIsland::AddCard(const Obj& Card)
{
    Obj Project = Copy(Child(Projects, Corner));
    Obj Board = Copy(Child(Project, TEXT("board")));
    List Cards = Array(Board, TEXT("cards"));
    const auto Kind = Str(Card, TEXT("kind"));
    if (Cards.Num() >= 200)
    {
        Toast(TEXT("This board is full"));
        return false;
    }
    for (const auto& V : Cards)
    {
        const auto Other = V->AsObject();
        if (Str(Other, TEXT("kind")) != Kind) continue;
        if ((Kind == TEXT("item") && Str(Other, TEXT("item")) == Str(Card, TEXT("item"))) ||
            (Kind == TEXT("web") && Str(Other, TEXT("url")) == Str(Card, TEXT("url")) &&
             Str(Other, TEXT("quote")) == Str(Card, TEXT("quote"))))
        {
            Toast(TEXT("Already on this board"));
            return true;
        }
    }
    const int PageNumber = Cards.Num() / 20;
    const int Slot = Cards.Num() % 20;
    Card->SetStringField(TEXT("uid"), Id());
    Card->SetStringField(TEXT("added"), FDateTime::UtcNow().ToIso8601());
    Card->SetNumberField(TEXT("page"), PageNumber);
    Card->SetNumberField(TEXT("x"), 14. + (Slot % 5) * 211.);
    Card->SetNumberField(TEXT("y"), 14. + (Slot / 5) * 165.);
    Cards.Add(Field(Card).Value);
    Board->SetArrayField(TEXT("cards"), Cards);
    if (!Board->HasField(TEXT("threads"))) Board->SetArrayField(TEXT("threads"), List());
    Board->SetNumberField(TEXT("version"), 1);
    Board->SetNumberField(TEXT("page"), PageNumber);
    Project->SetObjectField(TEXT("board"), Board);
    if (!SaveProject(Project)) return false;
    Toast(TEXT("Pinned to ") + Str(Project, TEXT("name")));
    return true;
}

bool FIsland::PinPage(const FString& Label, const FString& Url, const FString& Text)
{
    FString Scheme, Rest;
    if (!Url.Split(TEXT("://"), &Scheme, &Rest) || !(Scheme == TEXT("http") || Scheme == TEXT("https")) ||
        Rest.IsEmpty())
        return false;
    FString Host = Rest;
    Rest.Split(TEXT("/"), &Host, nullptr);
    if (Host.Contains(TEXT("@")) || Host.IsEmpty()) return false;
    return AddCard(Json({{TEXT("kind"), TEXT("web")},
                         {TEXT("title"), Label.IsEmpty() ? Host : Label.Left(96)},
                         {TEXT("url"), Url},
                         {TEXT("quote"), Text.TrimStartAndEnd().Left(6000)},
                         {TEXT("note"), TEXT("")},
                         {TEXT("hue"), 3}}));
}

bool FIsland::PinReference(const FString& Key)
{
    const Obj O = Item(Key);
    if (!O || (!Flag(Spec(KindOf(Key)), TEXT("file")) && KindOf(Key) != TEXT("link"))) return false;
    return AddCard(Json({{TEXT("kind"), TEXT("item")},
                         {TEXT("item"), Key},
                         {TEXT("title"), Title(Key).Left(96)},
                         {TEXT("filename"), Str(O, TEXT("filename"))},
                         {TEXT("url"), Str(O, TEXT("url"))},
                         {TEXT("note"), TEXT("")},
                         {TEXT("hue"), 5}}));
}

Obj FIsland::DeskBinding(int Index) const
{
    const auto& Saved = Array(Child(Projects, Corner), TEXT("desk_keys"));
    if (Saved.IsValidIndex(Index) && Saved[Index]->Type == EJson::Object) return Saved[Index]->AsObject();
    static const TCHAR* Defaults[] = {TEXT("resume"), TEXT("browser"),  TEXT("editor"), TEXT("codex"), TEXT("board"),
                                      TEXT("drawer"), TEXT("projects"), TEXT("bag"),    TEXT("find")};
    static const TCHAR* Labels[] = {TEXT("Resume"), TEXT("Browser"), TEXT("Code"),    TEXT("Pip"), TEXT("Pinboard"),
                                    TEXT("Drawer"), TEXT("Corners"), TEXT("Pockets"), TEXT("Find")};
    if (Index < 0 || Index >= 9) return Json();
    if (Wayland)
    {
        if (Index == 1)
            return Json({{TEXT("action"), Defaults[Index]},
                         {TEXT("label"),
                          FLauncher::BrowserFor(*this, Corner) == TEXT("chrome") ? TEXT("Chrome") : TEXT("Firefox")},
                         {TEXT("hue"), Index}});
        if (Index == 2)
            return Json({{TEXT("action"), Defaults[Index]}, {TEXT("label"), TEXT("Mousepad")}, {TEXT("hue"), Index}});
        if (Index == 5)
            return Json({{TEXT("action"), Defaults[Index]}, {TEXT("label"), TEXT("Files")}, {TEXT("hue"), Index}});
    }
    return Json({{TEXT("action"), Defaults[Index]}, {TEXT("label"), Labels[Index]}, {TEXT("hue"), Index % 8}});
}

void FIsland::DeskKey(int Index)
{
    const auto Binding = DeskBinding(Index);
    const FString Name = Str(Binding, TEXT("action")), Target = Str(Binding, TEXT("target"));
    if (Name == TEXT("resume"))
        ResumeCorner();
    else if (Wayland && Name == TEXT("drawer"))
        LauncherAction(TEXT("open:nautilus"));
    else if (Wayland && Name == TEXT("split"))
    {
        StartApp(TEXT("web"));
        StartApp(TEXT("editor"));
    }
    else if (Name == TEXT("browser") || Name == TEXT("split"))
        StartApp(TEXT("web"));
    else if (Name == TEXT("editor") || Name == TEXT("drawer"))
        StartApp(TEXT("editor"));
    else if (Name == TEXT("codex"))
        Open(TEXT("Pip"));
    else if (Name == TEXT("draft"))
    {
        Open(TEXT("Pip"));
        Ask(TEXT("pip"), Str(Binding, TEXT("body")));
    }
    else if (Name == TEXT("board"))
        Open(TEXT("Board"));
    else if (Name == TEXT("projects"))
        Open(TEXT("Corners"));
    else if (Name == TEXT("bag"))
        Open(TEXT("Pockets"));
    else if (Name == TEXT("find"))
        Open(TEXT("Find"));
    else if (Name == TEXT("album"))
        Open(TEXT("Album"));
    else if (Name == TEXT("item"))
    {
        if (Child(Archive, Target))
            Open(TEXT("Archive"));
        else if (Item(Target))
            Interact(Target);
        else
            Toast(TEXT("This item is no longer available"));
    }
    else if (Name == TEXT("corner"))
    {
        if (!Child(Projects, Target))
        {
            Toast(TEXT("Choose a different corner for this key"));
            return;
        }
        Corner = Target;
        ResumeCorner();
    }
    else if (Name == TEXT("visit"))
    {
        auto O = Item(Target);
        if (O && Item(Str(O, TEXT("on")))) O = Item(Str(O, TEXT("on")));
        if (O && Str(O, TEXT("holder")).IsEmpty())
        {
            Travel(Str(O, TEXT("area")));
            Point Landing = XY(O) + Rotate({0., 1.4}, -Num(O, TEXT("yaw")));
            if (Shore(Landing)) Player = Native.Move(Area, Landing, Point::ZeroVector);
            Camera(0., true);
        }
    }
    else if (Name == TEXT("web"))
    {
        TArray<FString> Sites;
        Str(Binding, TEXT("addresses")).ParseIntoArrayWS(Sites);
        if (Wayland && !Sites.IsEmpty())
        {
            LauncherAction(TEXT("apps"));
            Launcher->OpenLinux(*this, TEXT("web"), true, Sites);
            return;
        }
        for (int I = 0; I < 4 && Sites.IsValidIndex(I); ++I)
        {
            if (I == 0)
                StartApp(TEXT("web"), Sites[I]);
            else if (App == TEXT("web"))
                AppResult(TEXT("web"), Command(TEXT("web"), TEXT("new"), Sites[I], 0, AppRect()));
        }
    }
    else if (Name == TEXT("clear"))
        Toast(TEXT("Assign an action with Alt + 0"));
    else
        StartApp(TEXT("desktop"));
}

static void SetBinding(FIsland& Game, int Index, const Obj& Next)
{
    if (Index < 0 || Index >= 9) return;
    List Bank;
    for (int I = 0; I < 9; ++I)
        Bank.Add(Field(I == Index ? Next : Game.DeskBinding(I)).Value);
    Obj Project = Copy(Child(Game.Projects, Game.Corner));
    Project->SetArrayField(TEXT("desk_keys"), Bank);
    if (Game.SaveProject(Project)) Game.Open(TEXT("Keypad"));
}

void FIsland::AssignCornerSlot(const FString& Id, int Index)
{
    if (Index < 0 || Index >= 6 || !Child(Projects, Id)) return;
    auto Keys = CornerKeys();
    const int Prior = Keys.IndexOfByKey(Id);
    if (Prior == Index)
        Keys[Index].Reset();
    else
    {
        if (Prior >= 0) Keys[Prior] = Keys[Index];
        Keys[Index] = Id;
    }
    List Slots;
    for (const auto& Key : Keys)
        Slots.Add(Field(Key).Value);
    Settings->SetArrayField(TEXT("corner_slots"), Slots);
    Save();
}

bool FIsland::DeskAction(const FString& Name, const FString& Value)
{
    const int Index = FCString::Atoi(*Value);
    if (Name == TEXT("paste"))
    {
        if (ReadClipboardImage()) return true;
        FString Paste;
        FPlatformApplicationMisc::ClipboardPaste(Paste);
        if (Paste.IsEmpty())
        {
            Toast(TEXT("Copy text or a web address first"));
            return true;
        }
        if (Paste.Len() > 131072)
        {
            Toast(TEXT("Bring in long text as a file"));
            return true;
        }
        const bool Web = Paste.StartsWith(TEXT("https://")) || Paste.StartsWith(TEXT("http://"));
        Ask(Web ? TEXT("link") : TEXT("note"), Paste);
    }
    else if (Name == TEXT("saveImage"))
        SaveClipboardImage();
    else if (Name == TEXT("resetImage") && PastePreview)
        PasteRect = FIntRect(0, 0, PastePreview->GetSizeX(), PastePreview->GetSizeY());
    else if (Name == TEXT("resume"))
        ResumeCorner();
    else if (Name == TEXT("key"))
        DeskKey(Index);
    else if (Name == TEXT("editkey"))
    {
        DeskEdit = FMath::Clamp(Index, 0, 8);
        Open(TEXT("Assignment"));
    }
    else if (Name == TEXT("keybind"))
    {
        if (Value == TEXT("web") || Value == TEXT("draft"))
            Ask(Value == TEXT("web") ? TEXT("webset") : TEXT("draft"));
        else
        {
            Obj Key = Json({{TEXT("action"), Value}, {TEXT("label"), Value}, {TEXT("hue"), DeskEdit % 8}});
            if (Value == TEXT("item"))
            {
                if (Hand.IsEmpty())
                {
                    Toast(TEXT("Hold the item first"));
                    return true;
                }
                Key->SetStringField(TEXT("target"), Hand);
                Key->SetStringField(TEXT("label"), Title(Hand).Left(22));
            }
            if (Value == TEXT("corner"))
            {
                Key->SetStringField(TEXT("target"), Corner);
                Key->SetStringField(TEXT("label"), Str(Child(Projects, Corner), TEXT("name")).Left(22));
            }
            SetBinding(*this, DeskEdit, Key);
        }
    }
    else if (Name == TEXT("caption"))
        Ask(TEXT("caption"), Str(DeskBinding(DeskEdit), TEXT("label")));
    else if (Name == TEXT("slot") && Index >= 0 && Index < 6)
    {
        AssignCornerSlot(Corner, Index);
    }
    else if (Name == TEXT("profile"))
    {
        Obj Project = Copy(Child(Projects, Corner));
        if (Value == TEXT("separate_sites") || Value == TEXT("typing") || Value == TEXT("wrap"))
        {
            Project->SetBoolField(Value, !Flag(Project, Value));
            SaveProject(Project);
        }
        else
            Ask(TEXT("project") + Value, Str(Project, Value));
    }
    else if (Name == TEXT("reference"))
        PinReference(Hand);
    else if (Name == TEXT("card") || Name == TEXT("unpin"))
    {
        Obj Project = Copy(Child(Projects, Corner));
        Obj Board = Copy(Child(Project, TEXT("board")));
        List Cards = Array(Board, TEXT("cards"));
        if (!Cards.IsValidIndex(Index)) return true;
        auto Card = Cards[Index]->AsObject();
        if (Name == TEXT("unpin"))
        {
            const auto Uid = Str(Card, TEXT("uid"));
            List Threads = Array(Board, TEXT("threads"));
            Threads.RemoveAll([&](const Val& Link) {
                return Link->Type == EJson::Array &&
                       Link->AsArray().ContainsByPredicate([&](const Val& V) { return V->AsString() == Uid; });
            });
            Board->SetArrayField(TEXT("threads"), Threads);
            Cards.RemoveAt(Index);
            Board->SetArrayField(TEXT("cards"), Cards);
            Project->SetObjectField(TEXT("board"), Board);
            SaveProject(Project);
        }
        else if (Str(Card, TEXT("kind")) == TEXT("item"))
        {
            const auto Key = Str(Card, TEXT("item"));
            if (Item(Key))
                Interact(Key);
            else if (Child(Archive, Key))
                Open(TEXT("Archive"));
        }
        else if (Str(Card, TEXT("kind")) == TEXT("web"))
            StartApp(TEXT("web"), Str(Card, TEXT("url")));
        else
        {
            Selected = Str(Card, TEXT("uid"));
            Ask(TEXT("editnote"), Str(Card, TEXT("note")));
        }
    }
    else
        return false;
    return true;
}

bool FIsland::DeskSubmit(const FString& Mode, const FString& Text)
{
    if (Mode == TEXT("projectname") || Mode == TEXT("projectmodel") || Mode == TEXT("projecteffort"))
    {
        auto Project = Copy(Child(Projects, Corner));
        if (Mode == TEXT("projectname") && Text.IsEmpty()) return true;
        Project->SetStringField(Mode.Mid(7), Text.Left(96));
        SaveProject(Project);
    }
    else if (Mode == TEXT("addnote") && !Text.IsEmpty())
        AddCard(Json({{TEXT("kind"), TEXT("note")},
                      {TEXT("title"), Text.Left(48)},
                      {TEXT("note"), Text.Left(8000)},
                      {TEXT("hue"), 0}}));
    else if (Mode == TEXT("editnote"))
    {
        Obj Project = Copy(Child(Projects, Corner));
        Obj Board = Copy(Child(Project, TEXT("board")));
        List Cards = Array(Board, TEXT("cards"));
        for (auto& Card : Cards)
        {
            if (Str(Card->AsObject(), TEXT("uid")) != Selected) continue;
            auto Note = Copy(Card->AsObject());
            Note->SetStringField(TEXT("note"), Text.Left(8000));
            Note->SetStringField(TEXT("title"), Text.Left(48));
            Card = Field(Note).Value;
            break;
        }
        Board->SetArrayField(TEXT("cards"), Cards);
        Project->SetObjectField(TEXT("board"), Board);
        SaveProject(Project);
    }
    else if (Mode == TEXT("caption") || Mode == TEXT("draft") || Mode == TEXT("webset"))
    {
        Obj Binding = Copy(DeskBinding(DeskEdit));
        if (Mode == TEXT("caption"))
            Binding->SetStringField(TEXT("label"), Text.Left(22));
        else if (Mode == TEXT("draft"))
            Binding = Json(
                {{TEXT("action"), TEXT("draft")}, {TEXT("label"), TEXT("Draft")}, {TEXT("body"), Text.Left(4096)}});
        else
        {
            TArray<FString> Sites;
            Text.ParseIntoArrayWS(Sites);
            if (Sites.IsEmpty() || Sites.Num() > 4)
            {
                Toast(TEXT("Choose one to four links"));
                return true;
            }
            for (const auto& Site : Sites)
                if (!Site.StartsWith(TEXT("https://")) && !Site.StartsWith(TEXT("http://")))
                {
                    Toast(TEXT("Choose an HTTP or HTTPS link"));
                    return true;
                }
            Binding = Json({{TEXT("action"), TEXT("web")},
                            {TEXT("label"), TEXT("Web set")},
                            {TEXT("addresses"), FString::Join(Sites, TEXT("\n"))}});
        }
        SetBinding(*this, DeskEdit, Binding);
    }
    else
        return false;
    return true;
}
} // namespace Bay
