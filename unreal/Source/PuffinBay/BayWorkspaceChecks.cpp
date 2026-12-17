#include "Island.h"

namespace Bay
{
static bool HasMiniature(USceneComponent* Root, const FProcMeshSection* Cached)
{
    if (!Root || !Cached || Cached->ProcVertexBuffer.Num() < 12) return false;
    TArray<USceneComponent*> Parts;
    Root->GetChildrenComponents(true, Parts);
    for (USceneComponent* PartNode : Parts)
    {
        const auto* Sculpture = Cast<Mesh>(PartNode);
        if (!Sculpture || !Sculpture->IsRegistered() || !Sculpture->ComponentHasTag(TEXT("BayMiniature"))) continue;
        auto* SectionData = CastChecked<Mesh>(PartNode)->GetProcMeshSection(0);
        if (!SectionData || SectionData->ProcIndexBuffer.Num() != Cached->ProcIndexBuffer.Num()) return false;
        // Fixture.obj has four faces. Its first 12 vertices must sit on the
        // bed and remain inside the original scale model's support footprint.
        for (int I = 0; I < 12; ++I)
        {
            const auto& Vertex = SectionData->ProcVertexBuffer[I];
            if (FMath::Abs(Vertex.Position.X) > 15.81 || FMath::Abs(Vertex.Position.Y) > 24.41 ||
                Vertex.Position.Z < 6.49 || Vertex.Position.Z > 42.71 || !Vertex.Normal.IsNormalized() ||
                !Vertex.Position.Equals(Cached->ProcVertexBuffer[I].Position) ||
                Vertex.Color != Cached->ProcVertexBuffer[I].Color)
                return false;
        }
        return true;
    }
    return false;
}

bool FIsland::VerifyMiniature(const FString& Key)
{
    if (!Testing || !Profile.Contains(TEXT("/Saved/QA/"))) return false;
    const FString Asset = Str(Item(Key), TEXT("asset"));
    const FString CacheBase = Profile / TEXT("Preview") / TEXT("Models") / Asset;
    const FString PriorHand = Hand;
    if (!Transfer(Key, TEXT("bag"))) return false;
    Hand = Key;
    Equip();
    const double Limit = FPlatformTime::Seconds() + 5.;
    while (!Jobs.IsEmpty() && FPlatformTime::Seconds() < Limit)
    {
        PollJobs();
        FPlatformProcess::Sleep(.002f);
    }
    const auto GeometryData = ModelCache.FindRef(Asset);
    if (!HasMiniature(Held, GeometryData.Get()) ||
        IFileManager::Get().FileSize(*(CacheBase + TEXT(".mini"))) != 4 + 4 * 72 ||
        IFileManager::Get().FileExists(*(CacheBase + TEXT(".positions"))))
    {
        Toast(TEXT("An uninspected OBJ did not mount in hand."));
        return false;
    }

    if (!Transfer(Key, TEXT("reserve")) || !Props.Contains(TEXT("reserve")) ||
        !HasMiniature(Props[TEXT("reserve")].Root, GeometryData.Get()))
    {
        Toast(TEXT("Missing shelf miniature."));
        return false;
    }
    Obj Placed = Copy(Item(Key));
    Placed->SetStringField(TEXT("holder"), TEXT(""));
    Placed->SetStringField(TEXT("on"), TEXT("deck"));
    Placed->SetNumberField(TEXT("slot"), 0);
    Placed->SetNumberField(TEXT("y"), .72);
    Placed->SetNumberField(TEXT("z"), .48);
    if (!Commit(Json({{TEXT("put"), Rows({Placed})}}), false)) return false;
    if (!Props.Contains(Key) || !HasMiniature(Props[Key].Root, GeometryData.Get()) ||
        ModelCache.FindRef(Asset) != GeometryData || !Jobs.IsEmpty())
    {
        Toast(TEXT("Tabletop miniature did not reuse the handheld mesh."));
        return false;
    }
    if (!Transfer(Key, TEXT("dev_nas")) || Props.Contains(Key)) return false;
    Hand = PriorHand;
    Equip();
    return true;
}

// This runs only in the disposable QA profile. No browser view is created
// and no request is sent to an assistant or to the Windows desktop.
bool FIsland::VerifyWorkspace()
{
    if (!Testing || Measuring || !Profile.Contains(TEXT("/Saved/QA/"))) return false;
    auto Settle = [&]() {
        const double Deadline = FPlatformTime::Seconds() + 5.;
        while (!Jobs.IsEmpty() && FPlatformTime::Seconds() < Deadline)
        {
            PollJobs();
            if (!Jobs.IsEmpty()) FPlatformProcess::Sleep(.002f);
        }
        return Jobs.IsEmpty();
    };
    const TArray<FString> Before = Inside(TEXT("bag"));
    Task(TEXT("import"),
         Json({{TEXT("name"), TEXT("QA table.csv")}, {TEXT("text"), TEXT("Label,Count\r\nBerry,007\r\n")}}));
    if (!Settle()) return false;
    const auto After = Inside(TEXT("bag"));
    if (After.Num() != Before.Num() + 1) return false;
    FString Key;
    for (const auto& Added : After)
        if (!Before.Contains(Added)) Key = Added;
    if (Key.IsEmpty() || Str(Item(Key), TEXT("asset")).IsEmpty()) return false;

    auto Cell = [&]() -> FString {
        const List& Data = Array(Table, TEXT("rows"));
        if (!Data.IsValidIndex(1)) return {};
        const List& Cells = Data[1]->AsArray();
        return Cells.IsValidIndex(1) ? Cells[1]->AsString() : FString();
    };
    WorkspaceAction(TEXT("app:table:") + Key);
    if (!Settle() || Cell() != TEXT("007")) return false;
    WorkspaceAction(TEXT("app:cell:1:1"));
    if (!Entry || Prompt != TEXT("cell")) return false;
    Submit(TEXT("008,9"));
    if (Cell() != TEXT("008,9") || !Flag(Table, TEXT("dirty"))) return false;
    WorkspaceAction(TEXT("app:save"));
    if (!Settle() || Flag(Table, TEXT("dirty"))) return false;
    WorkspaceAction(TEXT("app:table:") + Key);
    if (!Settle() || Cell() != TEXT("008,9")) return false;
    WorkspaceAction(TEXT("app:versions:") + Key);
    if (!Settle() || Array(Listing, TEXT("versions")).IsEmpty()) return false;
    WorkspaceAction(TEXT("app:copy:") + Str(Array(Listing, TEXT("versions"))[0]->AsObject(), TEXT("id")));
    if (!Settle() || Inside(TEXT("bag")).Num() != Before.Num() + 2) return false;
    Obj Remove = Json();
    for (const auto& Added : Inside(TEXT("bag")))
        if (!Before.Contains(Added)) Remove->SetStringField(Added, TEXT("Pockets"));
    if (!Commit(Json({{TEXT("shelve"), Remove}}), false) || Inside(TEXT("bag")).Num() != Before.Num()) return false;
    Table.Reset();
    Listing.Reset();
    TableId.Reset();
    Open(TEXT(""));

#if PLATFORM_WINDOWS
    BrowserPrefs = Json();
    BrowserState = Command(TEXT("web"), TEXT("workspace_local"), Corner);
    if (Str(BrowserState, TEXT("profile")) != Corner) return false;
    BrowserState =
        Command(TEXT("web"), TEXT("restore"), Write(Json({{TEXT("urls"), Rows({TEXT("https://example.invalid/")})}})));
    if (Array(BrowserState, TEXT("tabs")).Num() != 1 ||
        !Flag(Array(BrowserState, TEXT("tabs"))[0]->AsObject(), TEXT("pending")))
        return false;
    if (!BrowserAction(TEXT("pin"), {}) || Array(BrowserPrefs, TEXT("stars")).Num() != 1) return false;
    if (WebActivity(Corner) == WebActivity({})) return false;
    BrowserState = Command(TEXT("web"), TEXT("close"));
    if (!Array(BrowserState, TEXT("tabs")).IsEmpty()) return false;
    BrowserPrefs.Reset();
    BrowserState.Reset();
    WebDirty = false;
#else
    // Linux browsers have a Wayland surface in place of a WebView2 tab set.
    // A boot-time WebView status query must leave that client untouched.
    const Obj WebStatus = Command(TEXT("web"), TEXT("status"));
    if (WebStatus->HasField(TEXT("error")) || Flag(WebStatus, TEXT("available")) ||
        !Array(WebStatus, TEXT("tabs")).IsEmpty())
        return false;
#endif

    constexpr int TestTicket = 777;
    const Obj Question =
        Json({{TEXT("id"), TEXT("colour")}, {TEXT("options"), Rows({Json({{TEXT("label"), TEXT("Gold")}})})}});
    PipTickets.Add(Corner, TestTicket);
    PipQuestions.Add(TestTicket, Json({{TEXT("request"), TEXT("test")}, {TEXT("questions"), Rows({Question})}}));
    if (!PipAction(TEXT("option"), TEXT("0")) || Str(PipAnswers, TEXT("colour")) != TEXT("Gold")) return false;
    QuestionToken = TEXT("stale");
    QuestionTicket = TestTicket;
    PipReply(TEXT("Blue"));
    if (Str(PipAnswers, TEXT("colour")) != TEXT("Gold")) return false;
    PipQuestions.Remove(TestTicket);
    PipTickets.Remove(Corner);
    QuestionTicket = 0;
    QuestionToken.Reset();
    PipRequest.Reset();
    PipAnswers.Reset();
    const FString MeshFile = Profile / TEXT("Fixture.obj");
    const FString Tetrahedron = TEXT("v 0 0 0\nv 1 0 0\nv 0 1 0\nv 0 0 1\nf 1 3 2\nf 1 2 4\nf 1 4 3\nf 2 3 4\n");
    if (!FFileHelper::SaveStringToFile(Tetrahedron, *MeshFile, FFileHelper::EEncodingOptions::ForceUTF8WithoutBOM))
        return false;
    Task(TEXT("import"), Json({{TEXT("path"), MeshFile}, {TEXT("holder"), TEXT("sort_machine")}}));
    if (!Settle()) return false;
    FString ModelKey;
    for (const auto& K : Inside(TEXT("dev_nas")))
        if (Str(Item(K), TEXT("filename")) == TEXT("Fixture.obj")) ModelKey = K;
    if (ModelKey.IsEmpty())
    {
        Toast(TEXT("Sorter did not send OBJ to the NAS."));
        return false;
    }
    if (!VerifyMiniature(ModelKey)) return false;
    WorkspaceAction(TEXT("app:files:") + ModelKey);
    if (!Settle()) return false;
    const double ModelDeadline = FPlatformTime::Seconds() + 5.;
    while (ModelBuild && FPlatformTime::Seconds() < ModelDeadline)
    {
        UpdateFiles();
        FPlatformProcess::Sleep(.002f);
    }
    if (!ModelStand || Num(ModelReport, TEXT("triangles")) != 4 || !Flag(ModelReport, TEXT("closed")))
    {
        Toast(TEXT("OBJ geometry or preview failed. ") + FileStatus);
        return false;
    }
    WorkspaceAction(TEXT("app:modelview:paint"));
    WorkspaceAction(TEXT("app:modelview:axis"));
    WorkspaceAction(TEXT("app:modelview:set"));
    const FString ModelAsset = Str(Item(ModelKey), TEXT("asset"));
    const auto Appearance = Child(Child(Settings, TEXT("model_looks")), ModelAsset);
    if (!Flag(Appearance, TEXT("y")) || Num(Appearance, TEXT("paint")) != 1)
    {
        Toast(TEXT("Saving the miniature finish failed."));
        return false;
    }
    USceneComponent* DisplayRoot = Layer();
    const bool Mounted = Miniature(DisplayRoot, Item(ModelKey));
    const auto SurfaceData = ModelCache.FindRef(ModelAsset);
    const bool Correct = Mounted && HasMiniature(DisplayRoot, SurfaceData.Get()) &&
                         SurfaceData->ProcVertexBuffer[0].Color == ModelColor(1);
    Destroy(DisplayRoot);
    if (!Correct)
    {
        Toast(TEXT("The saved miniature pose was not restored."));
        return false;
    }
    Open(TEXT(""));
    UpdateFiles();
    if (ModelStand) return false;

    // Verify file selection without creating a drag or accessing the clipboard.
    const FString Asset = Str(Item(ModelKey), TEXT("asset"));
    const FString SelectionJson = FString::Printf(TEXT("[\"%s\"]"), *Asset);
    if (Str(Command(TEXT("handoff"), TEXT("path"), SelectionJson), TEXT("path")).IsEmpty()) return false;
    const FString ZipFile = Profile / TEXT("Round trip.zip");
    Task(TEXT("export"),
         Json({{TEXT("path"), ZipFile}, {TEXT("items"), Rows({Item(ModelKey), Item(TEXT("gift_snap"))})}}));
    if (!Settle() || IFileManager::Get().FileSize(*ZipFile) <= 0) return false;
    Task(TEXT("unpack"), Json({{TEXT("path"), ZipFile}}));
    if (!Settle() || Inside(TEXT("bag")).Num() != Before.Num() + 2)
    {
        Toast(TEXT("ZIP round trip failed."));
        return false;
    }
    WorkspaceAction(TEXT("app:proof:gift_snap"));
    WorkspaceAction(TEXT("app:recipe:shape"));
    WorkspaceAction(TEXT("app:recipe:rotation"));
    WorkspaceAction(TEXT("app:recipe:finish"));
    if (!Proof || Str(PrintRecipe, TEXT("shape")) != TEXT("square"))
    {
        Toast(TEXT("Photo proof failed."));
        return false;
    }
    WorkspaceAction(TEXT("app:print"));
    if (!Settle() || Inside(TEXT("bag")).Num() != Before.Num() + 3)
    {
        Toast(TEXT("Plotter delivery failed."));
        return false;
    }
    Open(TEXT(""));
    UpdateFiles();
    Obj Cleanup = Json({{ModelKey, TEXT("NAS")}});
    for (const auto& K : Inside(TEXT("bag")))
        if (!Before.Contains(K)) Cleanup->SetStringField(K, TEXT("Pockets"));
    if (!Commit(Json({{TEXT("shelve"), Cleanup}}), false) || Inside(TEXT("bag")).Num() != Before.Num()) return false;
    UE_LOG(LogTemp, Display,
           TEXT("BAY WORKSPACE passed: file delivery, spreadsheet, versions, browser status, Pip questions, OBJ, "
                "miniature hand/shelf/table, sorter, tray, ZIP, plotter"));
    return true;
}
} // namespace Bay
