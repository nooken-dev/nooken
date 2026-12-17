#include "Island.h"
#include "Components/AudioComponent.h"
#include "HAL/FileManager.h"
#include "UnrealClient.h"

namespace Bay
{
void FIsland::RefreshQuick()
{
    QuickSlots = Quick();
}

void FIsland::NextSlot(const FString& Key)
{
    if (Str(Item(Key), TEXT("holder")) != TEXT("bag")) return;
    List Next;
    Next.Add(Field(Key).Value);
    for (const auto& Existing : QuickSlots)
        if (Existing != Key && Next.Num() < 6) Next.Add(Field(Existing).Value);
    Settings->SetArrayField(TEXT("quick"), Next);
    RefreshQuick();
    Save();
}

void FIsland::Pickup(const FString& Key)
{
    const FString Target = Key;
    if (!Target.IsEmpty() &&
        (!Item(Target) || (Str(Item(Target), TEXT("holder")) != TEXT("bag") && !Transfer(Target, TEXT("bag")))))
        return;
    Seat.Reset();
    Hand = Target;
    Equip();
    if (!Panel.IsEmpty()) Open(TEXT(""));
    Gesture = Hand.IsEmpty() ? TEXT("stow") : TEXT("pickup");
    GestureTime = Elapsed + .42;
    Audio(Hand.IsEmpty() ? TEXT("fx/drop") : TEXT("fx/pickup"), .57 * Num(Settings, TEXT("effects"), 1.));
    if (!Hand.IsEmpty()) Toast(TEXT("Holding ") + Title(Hand) + TEXT("    X to place"));
    Save();
}

bool FIsland::Accepts(const FString& Container, const FString& Key) const
{
    if (Container == Key || Key.IsEmpty() || !Item(Key)) return false;
    if (Container == TEXT("bag")) return true;
    const FString Kind = KindOf(Key);
    const Obj Info = Spec(Kind);
    for (const Val& V : Array(Spec(KindOf(Container)), TEXT("accept")))
    {
        const FString Type = V->AsString();
        if (Type == Kind || (Type == TEXT("small") && Flag(Info, TEXT("small"))) ||
            (Type == TEXT("file") && Flag(Info, TEXT("file"))))
            return true;
    }
    return false;
}

bool FIsland::StoreItem(const FString& Key, const FString& Container)
{
    // Both slot assignments must be in one revision when exchanging media.
    const FString Source = Key, Target = Container;
    if (!Accepts(Target, Source))
    {
        Toast(TEXT("Choose a compatible item to store"));
        return false;
    }
    if (Str(Item(Source), TEXT("holder")) == Target) return true;
    const auto Contents = Inside(Target);
    if (Contents.Num() && Num(Spec(KindOf(Target)), TEXT("capacity")) == 1)
    {
        Obj Insert = Copy(Item(Source)), Eject = Copy(Item(Contents[0]));
        TSet<int> Slots;
        for (const auto& ChildKey : Inside(TEXT("bag")))
            if (ChildKey != Source) Slots.Add(int(Num(Item(ChildKey), TEXT("slot"))));
        int Free = 0;
        while (Slots.Contains(Free))
            ++Free;
        for (Obj EntryItem : {Insert, Eject})
        {
            EntryItem->SetStringField(TEXT("area"), TEXT("bay"));
            EntryItem->SetStringField(TEXT("on"), TEXT(""));
            EntryItem->SetStringField(TEXT("group"), TEXT(""));
            for (const FString K : {TEXT("x"), TEXT("y"), TEXT("z"), TEXT("yaw")})
                EntryItem->SetNumberField(K, 0.);
        }
        Insert->SetStringField(TEXT("holder"), Target);
        Insert->SetNumberField(TEXT("slot"), 0);
        Eject->SetStringField(TEXT("holder"), TEXT("bag"));
        Eject->SetNumberField(TEXT("slot"), Free);
        if (!Commit(Json({{TEXT("put"), Rows({Insert, Eject})}}))) return false;
    }
    else if (!Transfer(Source, Target))
        return false;
    Gesture = TEXT("place");
    GestureTime = Elapsed + .5;
    Audio(TEXT("fx/drop"), .55 * Num(Settings, TEXT("effects"), 1.));
    Toast(Title(Source) + TEXT("  •  ") + Title(Target));
    if (KindOf(Target) == TEXT("sorter") && Flag(Item(Target), TEXT("automatic"))) SortDelivery(Target, {Source});
    return true;
}

void FIsland::Interact(const FString& ItemKey, bool Inspect)
{
    const FString Key = ItemKey;
    StopRoute();
    if (Key.StartsWith(TEXT("monitor:")))
    {
        DeskSlot = FCString::Atoi(*Key.Mid(8));
        WorkspaceAction(TEXT("app:focus"));
        return;
    }
    if (Key.IsEmpty())
    {
        if (Hand.IsEmpty())
            Open(TEXT("Phone"));
        else
            Open(TEXT("Inspect"), Hand);
        return;
    }
    if (Key == TEXT("exit"))
    {
        Travel(Str(Item(Area), TEXT("area"), TEXT("bay")));
        return;
    }
    if (Key == TEXT("otter") || Key == TEXT("puffin"))
    {
        if (Key == TEXT("otter") && !WorkerProject.IsEmpty() && Child(Projects, WorkerProject)) Corner = WorkerProject;
        Gesture = TEXT("greet");
        GestureTime = Elapsed + 1.15;
        Open(Key == TEXT("otter") ? TEXT("Pip") : TEXT("Guide"), Key);
        return;
    }
    const Obj O = Item(Key);
    if (!O) return;
    if (Inspect)
    {
        Open(TEXT("Inspect"), Key);
        return;
    }
    const FString Kind = KindOf(Key);
    const Obj Info = Spec(Kind);
    if (Accepts(Key, Hand))
    {
        const FString Inserted = Hand;
        if (!StoreItem(Inserted, Key)) return;
        if (Kind == TEXT("computer"))
        {
            Open(TEXT("Contents"), Inserted);
            return;
        }
        if (Num(Info, TEXT("capacity")) != 1) return;
    }
    if (Flag(Info, TEXT("room")))
    {
        Travel(Key);
        return;
    }
    const bool Door = Kind == TEXT("door") || Kind == TEXT("gate");
    if (Door || Kind == TEXT("lamp_desk") || Kind == TEXT("lamp") || Kind == TEXT("wall_light") || Kind == TEXT("fan"))
    {
        const FString Property = Door ? TEXT("open") : TEXT("lit");
        Obj Next = Copy(O);
        Next->SetBoolField(Property, !Flag(O, Property, !Door && Kind != TEXT("fan")));
        if (Commit(Json({{TEXT("put"), Rows({Next})}})))
        {
            Audio(Door ? TEXT("fx/door") : TEXT("fx/click"), .55 * Num(Settings, TEXT("effects"), 1.));
            Gesture = TEXT("tap");
            GestureTime = Elapsed + .45;
            if (Panel == TEXT("Inspect")) Open(TEXT(""));
        }
        return;
    }
    if (Flag(Info, TEXT("seat")) && Props.Contains(Key))
    {
        if (Seat == Key)
            Seat.Reset();
        else
        {
            Seat = Key;
            Velocity = Point::ZeroVector;
            const Point Chair = Flat(Props[Seat].Transform.GetLocation());
            const Point Stand = Chair + Rotate({0., .90}, -Num(O, TEXT("yaw")));
            if (Shore(Stand)) Player = Native.Move(Area, Stand, Point::ZeroVector);
            Heading = Num(O, TEXT("yaw"));
        }
        Open(TEXT(""));
        return;
    }
    if (Kind == TEXT("computer") || Kind == TEXT("code_pin"))
    {
        const FString Project = Str(O, TEXT("project"), Corner);
        if (Child(Projects, Project)) Corner = Project;
        if (Kind == TEXT("code_pin"))
            StartApp(TEXT("editor"), Key);
        else if (Flag(O, TEXT("open_t3")) || !Str(O, TEXT("open_native")).IsEmpty())
            LauncherAction(TEXT("computer:") + Key);
        else
            Open(TEXT("Apps"), Key);
    }
    else if (Kind == TEXT("link"))
        StartApp(TEXT("web"), Str(O, TEXT("url"), TEXT("https://duckduckgo.com/")));
    else if (Kind == TEXT("crest_rug") || Kind == TEXT("garden_flag") || Kind == TEXT("studio_sign"))
        StudioAction(TEXT("edit:") + Key);
    else if (Kind == TEXT("photo"))
        Open(TEXT("Photo"), Key);
    else if (Kind == TEXT("tape") || Kind == TEXT("disc"))
    {
        CaptureDevice.Reset();
        Play(Key);
    }
    else if (Kind == TEXT("tv") || Kind == TEXT("wall_cinema") || Kind == TEXT("frame") || Kind == TEXT("wall_frame") ||
             Kind == TEXT("radio"))
    {
        const auto Files = Inside(Key);
        if (Files.IsEmpty())
            Open(TEXT("Contents"), Key);
        else if (KindOf(Files[0]) == TEXT("photo"))
            Open(TEXT("Photo"), Files[0]);
        else
        {
            CaptureDevice = Key;
            Play(Files[0]);
        }
    }
    else if (Kind == TEXT("tuner"))
        Open(TEXT("Radio"), Key);
    else if (Kind == TEXT("cabinet"))
    {
        if (Flag(Spec(KindOf(Hand)), TEXT("file")) || KindOf(Hand) == TEXT("link") || KindOf(Hand) == TEXT("code_pin"))
            Action(TEXT("archive:") + Hand);
        else
            Open(TEXT("Archive"), Key);
    }
    else if (Kind == TEXT("mailbox"))
        Open(TEXT("Pockets"));
    else if (Kind == TEXT("board"))
    {
        const FString ProjectKey = Str(O, TEXT("project"), Corner);
        if (Child(Projects, ProjectKey)) Corner = ProjectKey;
        if (!PinReference(Hand)) Open(TEXT("Board"), Key);
    }
    else if (Kind == TEXT("toolbox"))
        Open(TEXT("Project"), Key);
    else if (Kind == TEXT("printer") || Kind == TEXT("hub"))
        Open(TEXT("Devices"), Key);
    else if (Kind == TEXT("keypad") || Kind == TEXT("keyboard"))
    {
        const auto ProjectKey = Str(Item(Str(O, TEXT("computer"))), TEXT("project"), Str(O, TEXT("project"), Corner));
        if (Child(Projects, ProjectKey)) Corner = ProjectKey;
        Open(TEXT("Keypad"), Key);
    }
    else if (Kind == TEXT("display_rack"))
        Open(TEXT("Contents"), Key);
    else if (Kind == TEXT("model") || Kind == TEXT("plotter") || Kind == TEXT("sorter"))
        WorkspaceAction(TEXT("app:files:") + Key);
    else if (Num(Info, TEXT("capacity")) > 0)
        Open(TEXT("Contents"), Key);
    else if (Kind == TEXT("pdf"))
        StartApp(TEXT("reader"), Key);
    else if (Flag(Info, TEXT("file")))
    {
        const FString Ext = FPaths::GetExtension(Str(O, TEXT("filename"))).ToLower();
        if (Ext == TEXT("csv") || Ext == TEXT("tsv"))
            WorkspaceAction(TEXT("app:table:") + Key);
        else if (Flag(O, TEXT("text")))
            StartApp(TEXT("editor"), Key);
        else
            Open(TEXT("Inspect"), Key);
    }
    else
        Open(TEXT("Inspect"), Key);
}

void FIsland::GameplaySubmit(const FString& Mode, const FString& Text)
{
    const FString Value = Text.TrimStartAndEnd();
    if (StudioSubmit(Mode, Value)) return;
    if (DeskSubmit(Mode, Value)) return;
    if (Mode == TEXT("layout"))
    {
        PutRecipe(Value);
        return;
    }
    if (Mode == TEXT("search") || Mode == TEXT("find"))
    {
        Query = Value;
        if (Editing())
        {
            Section = TEXT("Find");
            Page = 0;
        }
        else if (Panel == TEXT("Search"))
            Page = 0;
        else
            Open(TEXT("Find"));
        return;
    }
    if (Value.IsEmpty())
    {
        Toast(TEXT("Enter a name first"));
        return;
    }
    if (Mode == TEXT("island"))
    {
        const FString Key = TEXT("bay_") + Id();
        const Obj Region =
            Json({{TEXT("name"), Value.Left(52)}, {TEXT("style"), NewRegion.IsEmpty() ? TEXT("bay") : NewRegion}});
        if (Commit(Json({{TEXT("islands"), Json({{Key, Region}})}}), false)) Travel(Key);
    }
    else if (Mode == TEXT("project") || Mode == TEXT("corner"))
    {
        const FString Key = Id();
        const FString Path = Profile / TEXT("Projects") / Key;
        if (!IFileManager::Get().MakeDirectory(*Path, true))
        {
            Toast(TEXT("Could not create this work folder"));
            return;
        }
        Obj Next = Copy(Projects);
        Next->SetObjectField(Key, Json({{TEXT("name"), Value.Left(72)},
                                        {TEXT("path"), Path},
                                        {TEXT("thread"), TEXT("")},
                                        {TEXT("files"), List()},
                                        {TEXT("notes"), TEXT("")}}));
        if (Command(TEXT("prefs"), TEXT("projects"), Write(Next))->HasField(TEXT("error"))) return;
        Projects = Next;
        Corner = Key;
        CornerQuery.Reset();
        CornerDetail = Key;
        ShowStored = false;
        Save();
        Open(TEXT("Corners"));
    }
    else if (Mode == TEXT("rename") && Item(Selected))
    {
        Obj Renamed = Copy(Item(Selected));
        Renamed->SetStringField(TEXT("name"), Value.Left(128));
        Commit(Json({{TEXT("put"), Rows({Renamed})}}));
    }
}

void FIsland::Action(const FString& CommandLine)
{
    FString Name = CommandLine, Value;
    CommandLine.Split(TEXT(":"), &Name, &Value);
    if (Name == TEXT("wm"))
    {
        WindowAction(Value);
        return;
    }
    if (Name == TEXT("launcher"))
    {
        LauncherAction(Value);
        return;
    }
    if (SettingsAction(Name, Value)) return;
    if (RadioAction(Name, Value)) return;
    if (Name == TEXT("hub"))
    {
        HubAction(Value);
        return;
    }
    if (WearAction(Name, Value)) return;
    if (BagAction(Name, Value)) return;
    if (Name == TEXT("studio"))
    {
        StudioAction(Value);
        return;
    }
    if (Name == TEXT("monitor"))
    {
        MonitorAction(Value);
        return;
    }
    if (Name == TEXT("device"))
    {
        DeviceAction(Value);
        return;
    }
    if (Name == TEXT("block") || Name.IsEmpty()) return;
    ReusePreview = false;
    if (Name == TEXT("app"))
    {
        WorkspaceAction(CommandLine);
        return;
    }
    if (BuilderAction(Name, Value)) return;
    if (DeskAction(Name, Value)) return;
    const int Index = FCString::Atoi(*Value);
    const FString Key = Value.IsEmpty() ? Selected : Value;
    if (Name == TEXT("columns"))
        ColIndex = FMath::Max(0, ColIndex + Index);
    else if (Name == TEXT("open"))
        Open(Value);
    else if (Name == TEXT("back"))
        Back();
    else if (Name == TEXT("close"))
        Open(TEXT(""));
    else if (Name == TEXT("next"))
        ++Page;
    else if (Name == TEXT("prev"))
        Page = FMath::Max(0, Page - 1);
    else if (Name == TEXT("inspect") || Name == TEXT("use"))
        Interact(Key, Name == TEXT("inspect"));
    else if (Name == TEXT("contents"))
        Open(TEXT("Contents"), Key);
    else if (Name == TEXT("hold"))
        Pickup(Hand == Key ? FString() : Key);
    else if (Name == TEXT("stow"))
        Pickup(TEXT(""));
    else if (Name == TEXT("pin"))
        NextSlot(Key);
    else if (Name == TEXT("quick"))
    {
        if (!QuickSlots.IsValidIndex(Index))
            Ask(TEXT("import"));
        else if (QuickSlots[Index] == Hand)
            Open(TEXT("Inspect"), Hand);
        else
            Pickup(QuickSlots[Index]);
    }
    else if (Name == TEXT("take"))
    {
        if (StoreItem(Key, TEXT("bag")) && Panel == TEXT("Inspect")) Back();
    }
    else if (Name == TEXT("store"))
        StoreItem(Hand, Key);
    else if (Name == TEXT("archive") && Item(Key))
    {
        auto O = Item(Key);
        const FString Holder = Str(O, TEXT("holder"));
        const FString Place = Title(Holder.IsEmpty() ? Str(O, TEXT("area"), Area) : Holder);
        if (Commit(Json({{TEXT("shelve"), Json({{Key, Place}})}})))
        {
            if (Panel == TEXT("Inspect")) Back();
            Toast(TEXT("Moved to Island Archive"));
        }
    }
    else if ((Name == TEXT("restore") || Name == TEXT("return")) && Child(Archive, Key))
    {
        TSet<int> Slots;
        for (const auto& SlotKey : Inside(TEXT("bag")))
            Slots.Add(int(Num(Item(SlotKey), TEXT("slot"))));
        int Free = 0;
        while (Slots.Contains(Free))
            ++Free;
        Obj Restore = Json();
        if (Name == TEXT("return"))
            Restore->SetField(Key, MakeShared<FJsonValueNull>());
        else
            Restore->SetNumberField(Key, Free);
        if (Commit(Json({{TEXT("retrieve"), Restore}}))) Toast(TEXT("Restored ") + Title(Key));
    }
    else if (Name == TEXT("move") || Name == TEXT("duplicate"))
    {
        if (!Item(Key)) return;
        if (Name == TEXT("duplicate") && (Flag(Spec(KindOf(Key)), TEXT("file")) || KindOf(Key) == TEXT("code_pin")))
        {
            Toast(TEXT("Use a fresh import to copy this file"));
            return;
        }
        const bool FromWorld = !Editing();
        if (FromWorld) Open(TEXT("Build"));
        if (Name == TEXT("duplicate") && Str(Item(Key), TEXT("holder")).IsEmpty())
        {
            if (!Selection.Contains(Key)) SelectGroup(Key);
            UseRecipe(CopyFurniture());
            return;
        }
        SelectBrush(KindOf(Key), Key);
        Copying = Name == TEXT("duplicate");
        PlaceOnly = FromWorld && Key == Hand && !Copying;
    }
    else if (Name == TEXT("remove"))
    {
        if (Item(Key)) SelectGroup(Key);
        EraseSelection(false);
    }
    else if (Name == TEXT("brush"))
        SelectBrush(Value);
    else if (Name == TEXT("section"))
    {
        Section = Value;
        Page = 0;
    }
    else if (Name == TEXT("cancel"))
    {
        if (PlaceOnly)
            Open(TEXT(""));
        else
            ClearBrush();
    }
    else if (Name == TEXT("place"))
        Place();
    else if (Name == TEXT("style"))
    {
        Style = FMath::Clamp(Index, 0, 5);
        if (Brush == TEXT("layout")) LayoutDye = Style;
        PreviewKey.Reset();
        if (Brush.IsEmpty() && Selection.Num())
        {
            List Put;
            for (const auto& SelectedKey : Selection)
            {
                Obj O = Copy(Item(SelectedKey));
                O->SetNumberField(TEXT("style"), Style);
                Put.Add(Field(O).Value);
            }
            Commit(Json({{TEXT("put"), Put}}));
        }
    }
    else if (Name == TEXT("group") || Name == TEXT("ungroup"))
    {
        const FString Group = Name == TEXT("group") ? Id() : FString();
        List Put;
        for (const auto& SelectedKey : Selection)
        {
            Obj O = Copy(Item(SelectedKey));
            O->SetStringField(TEXT("group"), Group);
            Put.Add(Field(O).Value);
        }
        if (Put.Num()) Commit(Json({{TEXT("put"), Put}}));
    }
    else if (Name == TEXT("rotate") || Name == TEXT("fine"))
    {
        if (Brush.IsEmpty() && Item(Selected)) SelectBrush(KindOf(Selected), Selected);
        const bool Fine = Name == TEXT("fine") && !Flag(Spec(Brush), TEXT("segment")) &&
                          !Flag(Spec(Brush), TEXT("roof")) && Brush != TEXT("room") && !Flag(Recipe, TEXT("structure"));
        BrushYaw = FMath::UnwindRadians(BrushYaw + (Fine ? UE_DOUBLE_PI / 12. : UE_DOUBLE_HALF_PI));
        if (Brush == TEXT("project_home") && OnPlot)
        {
            PlotIndex = -1;
            FindPlot(1);
        }
    }
    else if (Name == TEXT("radius"))
        BrushRadius = FMath::Clamp(Index, 0, 2);
    else if (Name == TEXT("roomwidth"))
        RoomWidth = FMath::Clamp(Index, 2, 5);
    else if (Name == TEXT("roomdepth"))
        RoomDepth = FMath::Clamp(Index, 2, 5);
    else if (Name == TEXT("roomroof"))
        RoomRoof = !RoomRoof;
    else if (Name == TEXT("shelf"))
        Shelf = FMath::Clamp(Index, 0, 2);
    else if (Name == TEXT("grid"))
    {
        Grid = Grid == .5 ? .25 : Grid == .25 ? .05 : .5;
        ConstructionGrid();
    }
    else if (Name == TEXT("roofs"))
        HideRoof = !HideRoof;
    else if (Name == TEXT("redo") || Name == TEXT("undo"))
    {
        ClearBrush();
        History(Name == TEXT("redo"));
    }
    else if (Name == TEXT("travel"))
        Travel(Key);
    else if (Name == TEXT("newisland"))
    {
        NewRegion = Value;
        Ask(TEXT("island"));
    }
    else if (Name == TEXT("newcorner"))
        Ask(TEXT("project"));
    else if (Name == TEXT("corner") && Child(Projects, Key))
    {
        Corner = Key;
        Save();
        Toast(Str(Child(Projects, Corner), TEXT("name")));
    }
    else if (Name == TEXT("ask"))
        Ask(Value, Value == TEXT("rename") ? Title(Selected) : FString());
    else if (Name == TEXT("rename"))
    {
        Selected = Key;
        Ask(TEXT("rename"), Title(Key));
    }
    else if (Name == TEXT("guides"))
        Lens.Guides = !Lens.Guides;
    else if (Name == TEXT("lens") && Index >= 0 && Index < UE_ARRAY_COUNT(PhotoView::Lenses))
        Zoom = PhotoView::Lenses[Index];
    else if (Name == TEXT("resetLens"))
    {
        Zoom = Lens.Zoom;
        Pitch = Lens.Pitch;
        Orbit = Lens.Orbit;
        Lens.Pan = Point::ZeroVector;
    }
    else if (Name == TEXT("hideMe"))
    {
        Lens.Hidden = !Lens.Hidden;
        People[0].Root->SetHiddenInGame(Lens.Hidden, true);
        GestureTime = 0.;
    }
    else if (Name == TEXT("photoPose") && Lens.Active && !Lens.Hidden && Seat.IsEmpty())
    {
        if (GestureTime <= Elapsed)
            Action(TEXT("pose:wave"));
        else if (Gesture == TEXT("wave"))
            Action(TEXT("pose:joy"));
        else if (Gesture == TEXT("joy"))
            Action(TEXT("pose:thinking"));
        else if (Gesture == TEXT("thinking"))
            Action(TEXT("pose:sleepy"));
        else
            GestureTime = 0.;
    }
    else if (Name == TEXT("pose") && !Lens.Hidden && Seat.IsEmpty())
    {
        GestureTime = Lens.Active ? (Gesture == Value && GestureTime > Elapsed ? 0. : TNumericLimits<double>::Max())
                                  : Elapsed + 2.2;
        Gesture = Value;
    }
    else if (Name == TEXT("capture"))
    {
        if (FScreenshotRequest::IsScreenshotRequested()) return;
        Audio(TEXT("fx/camera"), Num(Settings, TEXT("effects"), 1.) * .58);
        const FString Directory = Profile / TEXT("Snapshots");
        if (!IFileManager::Get().MakeDirectory(*Directory, true))
        {
            Toast(TEXT("Could not create the photo folder"));
            return;
        }
        Snapshot = Directory / (TEXT("Puffin Bay ") + FDateTime::Now().ToString(TEXT("%Y-%m-%d %H.%M.%S")) + TEXT(" ") +
                                Id().Left(6) + TEXT(".png"));
        ShutterTime = Elapsed + .18;
        FScreenshotRequest::RequestScreenshot(Snapshot, false, false);
    }
    else if (Name == TEXT("light") || Name == TEXT("weather") || Name == TEXT("quality"))
    {
        if (Name == TEXT("light")) Light = Value;
        if (Name == TEXT("weather")) Weather = Value;
        if (Name == TEXT("quality")) Quality = FMath::Clamp(Index, 0, 3);
        Environment();
        Save();
    }
    else if (Name == TEXT("toggle"))
    {
        const bool Enabled = Value == TEXT("vsync") ? !Vsync : !Flag(Settings, Value);
        Settings->SetBoolField(Value, Enabled);
        if (Value == TEXT("vsync"))
        {
            Vsync = Enabled;
            Environment();
        }
        if (Value == TEXT("watch") || Value == TEXT("visor")) Dress();
        Save();
    }
    else if (Name == TEXT("cycle"))
    {
        const FString Options = Value == TEXT("outfit") ? TEXT("outfits") : Value == TEXT("hat") ? TEXT("hats") : Value;
        const int Count = Array(Meta, Options).Num();
        if (Count > 0)
        {
            Settings->SetNumberField(Value, (int(Num(Settings, Value)) + 1) % Count);
            Dress();
            Save();
        }
    }
    else if (Name == TEXT("volume"))
    {
        double Gain = Num(Settings, Value, Value == TEXT("music") ? .3 : Value == TEXT("ambience") ? .57 : 1.) + .1;
        if (Gain > 1.001) Gain = 0.;
        Settings->SetNumberField(Value, Gain);
        if (Value == TEXT("music"))
        {
            if (Music)
                Music->SetVolumeMultiplier(Gain);
            else
                Song();
        }
        if (Value == TEXT("ambience")) NextMix = 0.;
        if (Value == TEXT("effects")) Audio(TEXT("fx/click"), Gain);
        Save();
    }
    else if (Name == TEXT("quit"))
    {
        Save();
        FPlatformMisc::RequestExit(false);
    }
    else if (!WorkspaceAction(CommandLine) && Value.IsEmpty() && FChar::IsUpper(Name[0]))
        Open(Name);
}
} // namespace Bay
