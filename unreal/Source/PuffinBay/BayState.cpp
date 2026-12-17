#include "Island.h"
#include "HAL/FileManager.h"
#include "Misc/FileHelper.h"
#include "Misc/Paths.h"

namespace Bay
{
bool Services::Bind()
{
#if PLATFORM_LINUX
    const FString Dll =
        FPaths::ConvertRelativePathToFull(FPaths::ProjectDir() / TEXT("Binaries/Linux/libBayServices.so"));
#else
    const FString Dll =
        FPaths::ConvertRelativePathToFull(FPaths::ProjectDir() / TEXT("Binaries/Win64/BayServices.dll"));
#endif
    Library = FPlatformProcess::GetDllHandle(*Dll);
    if (!Library) return false;
    Send = reinterpret_cast<decltype(Send)>(FPlatformProcess::GetDllExport(Library, TEXT("bay_call")));
    Free = reinterpret_cast<decltype(Free)>(FPlatformProcess::GetDllExport(Library, TEXT("bay_free")));
    Sweep = reinterpret_cast<decltype(Sweep)>(FPlatformProcess::GetDllExport(Library, TEXT("bay_walk")));
    Frame = reinterpret_cast<decltype(Frame)>(FPlatformProcess::GetDllExport(Library, TEXT("bay_frame_v2")));
    return Send && Free && Sweep && Frame;
}

Obj Services::Request(const FString& Op, const Obj& Body) const
{
    const FString Data = Body ? Write(Body) : TEXT("{}");
    char* Result = Send(TCHAR_TO_UTF8(*Op), TCHAR_TO_UTF8(*Data), Window);
    Obj Reply = Result ? Read(UTF8_TO_TCHAR(Result)) : nullptr;
    Free(Result);
    return Reply ? Reply : Json({{TEXT("error"), TEXT("Invalid service response")}});
}

Point Services::Move(const FString& Area, Point From, Point Delta, float Radius) const
{
    Pair P = Sweep(TCHAR_TO_UTF8(*Area), {float(From.X), float(From.Y)}, {float(Delta.X), float(Delta.Y)}, Radius);
    return {P.X, P.Y};
}

void FIsland::Toast(const FString& Line)
{
    Message = Line;
    ToastTime = Elapsed + 3.;
}

bool FIsland::LoadState()
{
#if PLATFORM_LINUX
    FString DataHome = FPlatformMisc::GetEnvironmentVariable(TEXT("XDG_DATA_HOME"));
    if (DataHome.IsEmpty()) DataHome = FPlatformMisc::GetEnvironmentVariable(TEXT("HOME")) / TEXT(".local/share");
    Profile = DataHome / TEXT("puffin-bay/island-unreal");
#else
    Profile = FPlatformMisc::GetEnvironmentVariable(TEXT("APPDATA")) / TEXT("GameOS") / TEXT("Puffin Bay Unreal");
#endif
    if (Testing || WaylandTest) Profile = FPaths::ProjectSavedDir() / TEXT("QA") / Id();
    Profile = FPaths::ConvertRelativePathToFull(Profile);
    State = Native.Request(TEXT("open"), Json({{TEXT("root"), Profile},
                                               {TEXT("outline"), Array(Meta, TEXT("outline"))},
                                               {TEXT("wayland"), Wayland},
                                               {TEXT("wayland_qa"), WaylandTest}}));
    Error = Str(State, TEXT("error"));
    if (!Error.IsEmpty()) return false;
    Opened = true;
    Settings = Command(TEXT("prefs"), TEXT("settings"));
    Projects = Command(TEXT("prefs"), TEXT("projects"));
    Devices = Command(TEXT("prefs"), TEXT("devices"));
    DeviceReadings = Json();
    if (Settings->HasField(TEXT("error")) || Projects->HasField(TEXT("error")) || Devices->HasField(TEXT("error")))
    {
        Error = TEXT("Cannot read workspace preferences. Existing files were left intact.");
        return false;
    }
    bool CreatedProjects = false;
    for (const FString Key : {TEXT("studio"), TEXT("paper")})
    {
        if (Projects->HasField(Key)) continue;
        CreatedProjects = true;
        const FString Path = Profile / (Key == TEXT("studio") ? TEXT("Studio") : TEXT("Field Notes"));
        IFileManager::Get().MakeDirectory(*Path, true);
        Projects->SetObjectField(
            Key, Json({{TEXT("name"), Key == TEXT("studio") ? TEXT("Seaside Studio") : TEXT("Field Notes")},
                       {TEXT("path"), Path},
                       {TEXT("thread"), TEXT("")},
                       {TEXT("files"), List()},
                       {TEXT("notes"), TEXT("")}}));
    }
    if (CreatedProjects) Command(TEXT("prefs"), TEXT("projects"), Write(Projects));
    if (Num(State, TEXT("revision")) == 0)
    {
        const Obj Seed = Copy(Child(Meta, TEXT("seed")));
        List Put = Array(Seed, TEXT("put"));
        int Slot = 4;
        for (const Val& Delivery : Array(Meta, TEXT("welcome")))
        {
            const Obj Gift = Delivery->AsObject();
            Obj Params = Copy(Child(Gift, TEXT("params")));
            if (Params->HasField(TEXT("path")))
            {
                const FString Leaf = Str(Params, TEXT("path"));
                TArray<uint8> Bytes;
                if (FPaths::GetCleanFilename(Leaf) != Leaf ||
                    !FFileHelper::LoadFileToArray(Bytes, *DataPath(FString(TEXT("Welcome")) / Leaf)))
                {
                    Error = TEXT("Missing bundled welcome media.");
                    return false;
                }
                const FString To = Profile / TEXT("Welcome") / Leaf;
                if (!FFileHelper::SaveArrayToFile(Bytes, *To))
                {
                    Error = TEXT("Could not stage welcome file.");
                    return false;
                }
                Params->SetStringField(TEXT("path"), To);
            }
            const Obj Data = Native.Request(TEXT("import"), Params);
            if (Data->HasField(TEXT("error")))
            {
                Error = Str(Data, TEXT("error"));
                return false;
            }
            const FString Holder = Str(Gift, TEXT("holder"));
            Obj O = NewItem(Str(Data, TEXT("kind")), Str(Gift, TEXT("id")));
            for (const FString K : {TEXT("name"), TEXT("filename"), TEXT("asset"), TEXT("bytes"), TEXT("text")})
                if (Data->HasField(K)) O->SetField(K, Data->TryGetField(K));
            O->SetStringField(TEXT("holder"), Holder);
            O->SetNumberField(TEXT("slot"), Holder == TEXT("bag") ? Slot++ : 0);
            Put.Add(Field(O).Value);
        }
        Seed->SetArrayField(TEXT("put"), Put);
        Seed->SetNumberField(TEXT("revision"), 0);
        Error = Str(Native.Request(TEXT("change"), Seed), TEXT("error"));
        if (!Error.IsEmpty()) return false;
        State = Native.Request(TEXT("load"));
        Settings->SetBoolField(TEXT("souvenirs"), true);
        Command(TEXT("prefs"), TEXT("settings"), Write(Settings));
    }
    Objects = Child(State, TEXT("objects"));
    Tiles = Child(State, TEXT("tiles"));
    Islands = Child(State, TEXT("islands"));
    Archive = Child(State, TEXT("archive"));
    if (!Islands) Islands = Json();
    if (!Archive) Archive = Json();
    if (!Objects || !Tiles)
    {
        Error = TEXT("Missing island records.");
        return false;
    }
    const List& Where = Array(Settings, TEXT("where"));
    if (Where.Num() == 4)
    {
        const FString Place = Where[0]->AsString();
        if (Place == TEXT("bay") || Islands->HasField(Place) || Flag(Spec(KindOf(Place)), TEXT("room")))
        {
            Area = Place;
            Player = Point(At(Where, 1), At(Where, 2));
            Heading = At(Where, 3);
        }
    }
    Hand = Str(Settings, TEXT("hand"));
    if (Str(Item(Hand), TEXT("holder")) != TEXT("bag")) Hand.Reset();
    Corner = Str(Settings, TEXT("corner"), TEXT("studio"));
    if (!Child(Projects, Corner)) Corner = TEXT("studio");
    Orbit = Num(Settings, TEXT("view"));
    Pitch = Num(Settings, TEXT("pitch"), 31.);
    Zoom = Num(Settings, TEXT("zoom"), 10.72);
    Weather = Stress ? TEXT("Rain") : Str(Settings, TEXT("weather"), TEXT("Clear"));
    Light = Stress ? TEXT("Sunset") : Str(Settings, TEXT("lighting"), TEXT("Day"));
    Quality = Stress ? 3 : FMath::Clamp(int(Num(Settings, TEXT("quality"), 2)), 0, 3);
    Vsync = !Testing && !WaylandTest && Flag(Settings, TEXT("vsync"), true);
    Stats = !Testing && Flag(Settings, TEXT("fps"));
    Station = Str(Settings, TEXT("station"), TEXT("island"));
    RefreshQuick();
    if (Flag(State, TEXT("recovered"))) Toast(TEXT("Recovered the last good island revision"));
    return true;
}

void FIsland::Save()
{
    if (!Ready) return;
    Settings->SetArrayField(TEXT("where"), Rows({Area, Player.X, Player.Y, Heading}));
    Settings->SetStringField(TEXT("corner"), Corner);
    Settings->SetStringField(TEXT("hand"), Hand);
    RememberRadio();
    Settings->SetNumberField(TEXT("view"), Lens.Active ? Lens.Orbit : Orbit);
    Settings->SetNumberField(TEXT("pitch"), Lens.Active ? Lens.Pitch : Pitch);
    Settings->SetNumberField(TEXT("zoom"), Lens.Active ? Lens.Zoom : Zoom);
    Settings->SetStringField(TEXT("weather"), Weather);
    Settings->SetStringField(TEXT("lighting"), Light);
    Settings->SetNumberField(TEXT("quality"), Quality);
    Settings->SetBoolField(TEXT("vsync"), Vsync);
    const FString Why = Str(Command(TEXT("prefs"), TEXT("settings"), Write(Settings)), TEXT("error"));
    if (!Why.IsEmpty()) Toast(Why);
}

Point FIsland::Extents() const
{
    if (Outside()) return {19, 15};
    const int Size = Num(Item(Area), TEXT("size"), 1);
    return Size == 0 ? Point(4, 4) : Size == 2 ? Point(8, 6) : Point(6, 5);
}

FTransform FIsland::Transform(const Obj& O) const
{
    FTransform Result = Pose(XY(O), Num(O, TEXT("y")), Num(O, TEXT("yaw")));
    const Obj Parent = Item(Str(O, TEXT("on")));
    if (Parent) Result *= Transform(Parent);
    return Result;
}

FString FIsland::Title(const FString& Key) const
{
    if (Key == TEXT("bag")) return TEXT("Pockets");
    if (Key.StartsWith(TEXT("monitor:"))) return FString::Printf(TEXT("Screen %d"), FCString::Atoi(*Key.Mid(8)) + 1);
    if (Key == TEXT("bay")) return TEXT("Puffin Bay");
    if (Key == TEXT("otter")) return TEXT("Pip");
    if (Key == TEXT("puffin")) return TEXT("Puffin");
    if (Child(Islands, Key)) return Str(Child(Islands, Key), TEXT("name"));
    auto O = Item(Key);
    if (!O) O = Child(Child(Archive, Key), TEXT("item"));
    const FString Name = Str(O, TEXT("name"));
    return Name.IsEmpty() ? Str(Spec(Str(O, TEXT("kind"))), TEXT("name"), Key) : Name;
}

TArray<FString> FIsland::Inside(const FString& Key) const
{
    TArray<FString> Items;
    for (const auto& It : Objects->Values)
        if (Str(It.Value->AsObject(), TEXT("holder")) == Key) Items.Add(FString(It.Key));
    Items.Sort(
        [this](const FString& A, const FString& B) { return Num(Item(A), TEXT("slot")) < Num(Item(B), TEXT("slot")); });
    return Items;
}

TArray<FString> FIsland::Quick() const
{
    TArray<FString> Keys;
    for (const Val& V : Array(Settings, TEXT("quick")))
        if (Str(Item(V->AsString()), TEXT("holder")) == TEXT("bag")) Keys.AddUnique(V->AsString());
    for (const auto& Key : Inside(TEXT("bag")))
        Keys.AddUnique(Key);
    if (Keys.Num() > 6) Keys.SetNum(6);
    return Keys;
}

Obj FIsland::NewItem(const FString& Kind, const FString& Key) const
{
    return Json({{TEXT("id"), Key.IsEmpty() ? Id() : Key},
                 {TEXT("kind"), Kind},
                 {TEXT("area"), Area},
                 {TEXT("holder"), TEXT("")},
                 {TEXT("on"), TEXT("")},
                 {TEXT("x"), 0},
                 {TEXT("y"), Flag(Spec(Kind), TEXT("roof")) ? 2.64 : 0.},
                 {TEXT("z"), 0},
                 {TEXT("yaw"), 0},
                 {TEXT("style"), 0},
                 {TEXT("slot"), 0},
                 {TEXT("name"), TEXT("")},
                 {TEXT("group"), TEXT("")},
                 {TEXT("open"), false}});
}

bool FIsland::Transfer(const FString& Key, const FString& Holder)
{
    Obj O = Copy(Item(Key));
    if (!O->HasField(TEXT("id")) || Holder == Key) return false;
    TSet<int> Used;
    for (const auto& ChildKey : Inside(Holder))
        Used.Add(int(Num(Item(ChildKey), TEXT("slot"))));
    int Slot = 0;
    while (Used.Contains(Slot))
        ++Slot;
    for (const FString K : {TEXT("x"), TEXT("y"), TEXT("z"), TEXT("yaw")})
        O->SetNumberField(K, 0);
    O->SetStringField(TEXT("on"), TEXT(""));
    O->SetStringField(TEXT("group"), TEXT(""));
    O->SetStringField(TEXT("area"), TEXT("bay"));
    O->SetStringField(TEXT("holder"), Holder);
    O->SetNumberField(TEXT("slot"), Slot);
    return Commit(Json({{TEXT("put"), Rows({O})}}));
}

bool FIsland::Commit(const Obj& Patch, bool Record, bool Replay)
{
    Obj Request = Copy(Patch);
    Request->SetNumberField(TEXT("revision"), Num(State, TEXT("revision")));
    Request->SetArrayField(TEXT("player"), Rows({Area, Player.X, Player.Y}));
    Obj Result = Native.Request(TEXT("change"), Request);
    if (Result->HasField(TEXT("error")))
    {
        Toast(Str(Result, TEXT("error")));
        return false;
    }
    TSet<FString> Changed;
    List Restore, Remove;
    Obj Reverse = Json();
    auto Touch = [&](const FString& Key) {
        Changed.Add(Key);
        auto Old = Item(Key);
        if (Old)
        {
            Changed.Add(Str(Old, TEXT("holder")));
            Restore.Add(Field(Old).Value);
        }
        else
            Remove.Add(Field(Key).Value);
    };
    for (const auto& V : Array(Patch, TEXT("put")))
    {
        auto O = V->AsObject();
        FString Key = Str(O, TEXT("id"));
        Touch(Key);
        Changed.Add(Str(O, TEXT("holder")));
        Objects->SetObjectField(Key, O);
    }
    for (const auto& V : Array(Patch, TEXT("remove")))
    {
        Touch(V->AsString());
        Objects->RemoveField(V->AsString());
    }
    Reverse->SetArrayField(TEXT("put"), Restore);
    Reverse->SetArrayField(TEXT("remove"), Remove);
    for (const FString Group : {TEXT("tiles"), TEXT("islands")})
    {
        auto Edits = Child(Patch, Group);
        if (!Edits) continue;
        auto Target = Group == TEXT("tiles") ? Tiles : Islands;
        Obj Prior = Json();
        for (const auto& It : Edits->Values)
        {
            Prior->SetField(It.Key,
                            Target->HasField(It.Key) ? Target->TryGetField(It.Key) : MakeShared<FJsonValueNull>());
            if (It.Value->IsNull())
                Target->RemoveField(It.Key);
            else
                Target->SetField(It.Key, It.Value);
        }
        Reverse->SetObjectField(Group, Prior);
        if (Group == TEXT("tiles")) Floor();
    }
    if (const auto Archived = Child(Result, TEXT("archived")))
    {
        for (const auto& It : Archived->Values)
        {
            Changed.Add(FString(It.Key));
            Objects->RemoveField(It.Key);
            Archive->SetField(It.Key, It.Value);
        }
        Record = false;
    }
    for (const auto& V : Array(Result, TEXT("restored")))
    {
        const FString Key = Str(V->AsObject(), TEXT("id"));
        Objects->SetField(Key, V);
        Archive->RemoveField(Key);
        Changed.Add(Key);
        Record = false;
    }
    if (Record)
    {
        Undo.Emplace(Reverse, Patch);
        if (Undo.Num() > 80) Undo.RemoveAt(0);
        Redo.Reset();
    }
    else if (!Replay)
    {
        Undo.Reset();
        Redo.Reset();
    }
    State->SetNumberField(TEXT("revision"), Num(Result, TEXT("revision")));
    if (!Hand.IsEmpty() && Str(Item(Hand), TEXT("holder")) != TEXT("bag"))
    {
        Hand.Reset();
        Equip();
    }
    RefreshQuick();
    if (Changed.Contains(Area))
        Rebuild();
    else
        Refresh(Changed);
    StopRoute();
    return true;
}

void FIsland::History(bool Forward)
{
    auto& From = Forward ? Redo : Undo;
    auto& To = Forward ? Undo : Redo;
    if (From.IsEmpty())
    {
        Toast(Forward ? TEXT("Nothing to redo") : TEXT("Nothing to undo"));
        return;
    }
    auto Change = From.Last();
    if (Commit(Forward ? Change.Value : Change.Key, false, true))
    {
        To.Add(From.Pop());
        Toast(Forward ? TEXT("Redone") : TEXT("Undone"));
    }
}
} // namespace Bay
