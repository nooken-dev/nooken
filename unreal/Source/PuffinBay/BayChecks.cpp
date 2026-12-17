#include "Island.h"

namespace Bay
{
void FIsland::Verify()
{
    if (!Testing || !Profile.Contains(TEXT("/Saved/QA/")))
    {
        Fail(TEXT("Unexpected QA profile"));
        return;
    }
    if (Props.Num() < 145 || !Props.Contains(TEXT("shore")) || !Props.Contains(TEXT("cottage")) ||
        Inside(TEXT("bag")).Num() != 8 || !Item(TEXT("gift_record")) || Archive->Values.Num() != 0 ||
        People.Num() != 3 || People[0].Parts.Num() < 25 || !Shore({0., 28.}) || Shore({40., 40.}))
    {
        Fail(TEXT("Startup content or shoreline failed"));
        return;
    }
    for (const auto& It : Catalog->Values)
    {
        if (!Flag(It.Value->AsObject(), TEXT("paint")) && Array(Child(Meta, TEXT("models")), FString(It.Key)).IsEmpty())
        {
            Fail(TEXT("Missing catalogue model ") + FString(It.Key));
            return;
        }
    }
    Point Hit = Native.Move(Area, {-4.14, 3.6}, {0., -4.});
    if (Hit.Y < 2.)
    {
        Fail(TEXT("House collision failed"));
        return;
    }
    Obj Bad = NewItem(TEXT("house"));
    Bad->SetNumberField(TEXT("x"), Player.X);
    Bad->SetNumberField(TEXT("z"), Player.Y);
    if (Commit(Json({{TEXT("put"), Rows({Bad})}})))
    {
        Fail(TEXT("Overlapping house accepted"));
        return;
    }
    const FString Key = TEXT("pocket_usb");
    if (!Transfer(Key, TEXT("trunk")))
    {
        Fail(TEXT("USB transfer: ") + Message);
        return;
    }
    History(false);
    if (Str(Item(Key), TEXT("holder")) != TEXT("bag"))
    {
        Fail(TEXT("Undo transfer"));
        return;
    }
    History(true);
    if (Str(Item(Key), TEXT("holder")) != TEXT("trunk"))
    {
        Fail(TEXT("Redo transfer"));
        return;
    }
    History(false);
    if (!Commit(Json({{TEXT("shelve"), Json({{TEXT("gift_snap"), TEXT("Pockets")}})}})) ||
        !Child(Archive, TEXT("gift_snap")) || !Commit(Json({{TEXT("retrieve"), Json({{TEXT("gift_snap"), 6}})}})))
    {
        Fail(TEXT("Archive round trip: ") + Message);
        return;
    }
    Travel(TEXT("cottage"));
    if (!Props.Contains(TEXT("cove")) || Props.Contains(TEXT("shore")) || Walls.IsEmpty())
    {
        Fail(TEXT("Interior"));
        return;
    }
    Travel(TEXT("bay"));
    Player = {.16, 4.95};
    Heading = .02;
    Camera(0, true);
    UpdatePeople(.01, 0.);
    Save();
    const auto Saved = Native.Request(TEXT("load"));
    if (Num(Saved, TEXT("revision")) != Num(State, TEXT("revision")) ||
        !Child(Child(Saved, TEXT("objects")), TEXT("gift_snap")))
    {
        Fail(TEXT("Revision round trip"));
        return;
    }
    if (!VerifySound())
    {
        Fail(TEXT("Vorbis decoder"));
        return;
    }
    const double NormalZoom = Zoom;
    Open(TEXT("Camera"));
    Action(TEXT("lens:2"));
    Action(TEXT("guides"));
    Action(TEXT("hideMe"));
    Lens.Pan = Point(9., 1.);
    Camera(0., true);
    Save();
    if (!Lens.Guides || !Lens.Hidden || Lens.Offset.X != 6. || Zoom != 5.36 ||
        Num(Settings, TEXT("zoom")) != NormalZoom)
    {
        Fail(TEXT("Photo controls or saved framing"));
        return;
    }
    Open(TEXT(""));
    Camera(0., true);
    if (Lens.Active || Zoom != NormalZoom || People[0].Root->bHiddenInGame)
    {
        Fail(TEXT("Leaving camera"));
        return;
    }
    if (!VerifyBuilder())
    {
        Fail(TEXT("Builder verification ") + Message);
        return;
    }
    if (!VerifyStudio())
    {
        Fail(TEXT("Studio verification ") + Message);
        return;
    }
    if (QuickSlots.Num() != 6)
    {
        Fail(TEXT("Quick slots"));
        return;
    }
    Action(TEXT("quick:0"));
    if (!Held || Hand != QuickSlots[0])
    {
        Fail(TEXT("Equipping first quick slot"));
        return;
    }
    Action(TEXT("stow"));
    if (Held || !Hand.IsEmpty())
    {
        Fail(TEXT("Stowing carried item"));
        return;
    }
    const FString DeskLamp = TEXT("shore_light");
    bool On = Flag(Item(DeskLamp), TEXT("lit"), true);
    Interact(DeskLamp);
    if (Flag(Item(DeskLamp), TEXT("lit"), true) == On)
    {
        Fail(TEXT("Lamp toggle"));
        return;
    }
    History(false);
    if (Flag(Item(DeskLamp), TEXT("lit"), true) != On)
    {
        Fail(TEXT("Lamp undo"));
        return;
    }
    // Test monitor geometry with an island picture. Never enumerate or
    // capture an actual desktop window from the automated run.
    Settings->SetBoolField(TEXT("visor"), true);
    Frames.Add(0, Picture(DataPath(TEXT("miniatures0.png"))));
    BoundSlots.Add(0);
    UpdateMonitors();
    auto* First = Monitors.Find(0);
    if (!First || !First->Surface || !First->Surface->IsVisible())
    {
        Fail(TEXT("Monitor texture"));
        return;
    }
    const FVector Before = First->Root->GetComponentLocation();
    MonitorAction(TEXT("left"));
    if (First->Root->GetComponentLocation().Equals(Before))
    {
        Fail(TEXT("Monitor arrangement"));
        return;
    }
    if (!VerifySpatial())
    {
        Fail(TEXT("Spatial screen gestures"));
        return;
    }
    BoundSlots.Reset();
    Frames.Reset();
    UpdateMonitors();
    Settings->SetBoolField(TEXT("visor"), false);
    if (Monitors.Num())
    {
        Fail(TEXT("Screen release"));
        return;
    }
    if (!VerifyWorkspace())
    {
        Fail(TEXT("Workspace checks failed: ") + Message);
        return;
    }
    for (const FString Clip : {TEXT("search"), TEXT("command"), TEXT("read"), TEXT("carry_walk"), TEXT("question")})
        if (!People[1].Clips.Contains(Clip))
        {
            Fail(TEXT("Missing Pip assignment animation"));
            return;
        }
    const Point Destination = Player + Point(0., .7);
    Native.Request(TEXT("worker_path"),
                   Json({{TEXT("area"), Area}, {TEXT("from"), Player}, {TEXT("to"), Destination}}));
    const double Limit = FPlatformTime::Seconds() + 2.;
    Obj PathData;
    do
    {
        PathData = Native.Request(TEXT("worker_route"));
        if (PathData->HasTypedField<EJson::Array>(TEXT("points"))) break;
        FPlatformProcess::Sleep(.002f);
    } while (FPlatformTime::Seconds() < Limit);
    if (Array(PathData, TEXT("points")).IsEmpty())
    {
        Fail(TEXT("Worker path"));
        return;
    }
    if (FParse::Param(FCommandLine::Get(), TEXT("BayMediaTest")))
    {
        Play(TEXT("gift_tape"));
        const double Timeout = FPlatformTime::Seconds() + 7.;
        while (!Video && !MovieId.IsEmpty() && FPlatformTime::Seconds() < Timeout)
        {
            Frame(-1);
            if (!Video) FPlatformProcess::Sleep(.01f);
        }
        if (!Video)
        {
            Fail(TEXT("Missing movie frame: ") + Message);
            return;
        }
        ScreenAction(TEXT("pause"), {});
        ScreenAction(TEXT("stop"), {});
        if (Video || !MovieId.IsEmpty())
        {
            Fail(TEXT("Media stop"));
            return;
        }
        UE_LOG(LogTemp, Display, TEXT("BAY MEDIA passed: silent decode, GPU texture, pause and release"));
    }
    Message.Reset();
}

// Exercise each menu on an actual rendered frame, including travel back
// from the catalogue. No automated step binds a live app or sends a prompt.
bool FIsland::VerifyPanels()
{
    static const TCHAR* Sequence[] = {
        TEXT("Phone"),   TEXT("Pockets"), TEXT("Inspect"), TEXT("Photo"),    TEXT("Contents"),
        TEXT("Archive"), TEXT("Find"),    TEXT("Watch"),   TEXT("Settings"), TEXT("Outfits"),
        TEXT("Travel"),  TEXT("Corners"), TEXT("Apps"),    TEXT("Pip"),      TEXT("Guide"),
        TEXT("Desktop"), TEXT("Table"),   TEXT("Project"), TEXT("Keypad"),   TEXT("Assignment"),
        TEXT("Board"),   TEXT("Album"),   TEXT("Search"),  TEXT("Devices"),  TEXT("Home Assistant"),
        TEXT("Radio"),   TEXT("Camera"),  TEXT("Build"),   TEXT(""),
    };
    if (ProbeStep > 0 && Buttons.IsEmpty())
    {
        Fail(TEXT("Empty HUD for ") + Panel);
        return false;
    }
    if (ProbeStep < UE_ARRAY_COUNT(Sequence))
    {
        FString Next = Sequence[ProbeStep++];
        Open(Next, Next == TEXT("Contents")                           ? TEXT("trunk")
                   : Next == TEXT("Photo") || Next == TEXT("Inspect") ? TEXT("gift_snap")
                                                                      : TEXT(""));
        if (Editing()) Camera(0., true);
        return false;
    }
    FString Requested;
    if (FParse::Value(FCommandLine::Get(), TEXT("BayPanel="), Requested)) Open(Requested);
    Camera(0., true);
    GestureTime = 0.;
    UpdatePeople(.01, 0.);
    UE_LOG(LogTemp, Display,
           TEXT("BAY VERIFY passed: art, shore, collision, placement rejection, pockets, undo/redo, archive, rooms, "
                "save reload, audio, camera, quick slots, lamps, visor, flat screens, menus"));
    return true;
}
} // namespace Bay
