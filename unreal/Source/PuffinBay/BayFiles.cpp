#include "Island.h"
#include "Engine/Texture2D.h"
#include "HAL/PlatformApplicationMisc.h"

namespace Bay
{
static FString TypeForSorter(const FString& Kind)
{
    return Kind == TEXT("mail") || Kind == TEXT("pdf") || Kind == TEXT("sheet") ? FString(TEXT("paper")) : Kind;
}

void FIsland::SortDelivery(const FString& Sorter, const TArray<FString>& Keys)
{
    if (KindOf(Sorter) != TEXT("sorter")) return;
    const Obj Routes = Child(Item(Sorter), TEXT("routes"));
    const auto Items = Keys.IsEmpty() ? Inside(Sorter) : Keys;
    TMap<FString, TSet<int>> Occupied;
    List Moves;
    for (const FString& Key : Items)
    {
        if (Str(Item(Key), TEXT("holder")) != Sorter) continue;
        const FString Destination = Str(Routes, TypeForSorter(KindOf(Key)));
        if (Destination.IsEmpty() || KindOf(Destination) == TEXT("sorter") || !Accepts(Destination, Key)) continue;
        if (!Occupied.Contains(Destination))
        {
            auto& Slots = Occupied.Add(Destination);
            for (const FString& Other : Inside(Destination))
                Slots.Add(int(Num(Item(Other), TEXT("slot"))));
        }
        auto& Used = Occupied[Destination];
        int Slot = 0;
        while (Used.Contains(Slot))
            ++Slot;
        if (Slot >= int(Num(Spec(KindOf(Destination)), TEXT("capacity")))) continue;
        Used.Add(Slot);
        Obj Move = Copy(Item(Key));
        Move->SetStringField(TEXT("holder"), Destination);
        Move->SetNumberField(TEXT("slot"), Slot);
        Moves.Add(Field(Move).Value);
    }
    if (!Moves.IsEmpty() && !Commit(Json({{TEXT("put"), Moves}}))) return;
    Toast(FString::Printf(TEXT("Sorted %d. Left %d in the tray."), Moves.Num(), Items.Num() - Moves.Num()));
}

void FIsland::FilePage(const FString& Name)
{
    FilePane = Name;
    Page = 0;
    FileChoices.Reset();
    const FString Key = FileKey;
    if (Name == TEXT("model"))
    {
        const Obj LookData = Child(Child(Settings, TEXT("model_looks")), Str(Item(Key), TEXT("asset")));
        ModelHeading = LookData ? -FMath::RadiansToDegrees(Num(LookData, TEXT("yaw"))) : 25.;
        ModelYUp = Flag(LookData, TEXT("y"));
        ModelPaint = FMath::Clamp(int(Num(LookData, TEXT("paint"))), 0, 5);
        ModelTilt = 15.;
        ModelScale = 1.;
        ModelSpin = false;
        ModelReport.Reset();
        ModelBuild.Reset();
        Destroy(ModelStand);
        FileStatus = TEXT("Reading geometry…");
        PendingModel = Key;
        ModelJobs();
        return;
    }
    if (Name == TEXT("plotter"))
    {
        const auto Contents = Inside(Key);
        const Obj Photo = KindOf(Key) == TEXT("photo") ? Item(Key) : Contents.Num() ? Item(Contents[0]) : nullptr;
        if (Str(Photo, TEXT("kind")) != TEXT("photo"))
        {
            FilePage(TEXT("choosephoto"));
            return;
        }
        PrintRecipe =
            Json({{TEXT("asset"), Str(Photo, TEXT("asset"))},
                  {TEXT("shape"), TEXT("original")},
                  {TEXT("finish"), TEXT("natural")},
                  {TEXT("rotation"), 0},
                  {TEXT("jpeg"), false},
                  {TEXT("edge"), 3072},
                  {TEXT("name"), FPaths::GetBaseFilename(Str(Photo, TEXT("filename"))).Left(70) + TEXT(" print")}});
        PrintProof();
        return;
    }
    if (Name == TEXT("sorter"))
    {
        FileChoices = {TEXT("photo"), TEXT("tape"),  TEXT("disc"),    TEXT("code"),
                       TEXT("paper"), TEXT("model"), TEXT("archive"), TEXT("link")};
        return;
    }
    if (Name != TEXT("tray") && Name != TEXT("routes") && Name != TEXT("choosephoto")) return;
    for (const auto& PairIt : Objects->Values)
    {
        const FString IdKey = FString(PairIt.Key);
        const Obj O = PairIt.Value->AsObject();
        const FString Kind = Str(O, TEXT("kind"));
        if (Name == TEXT("routes"))
        {
            if (Kind == TEXT("sorter") || Num(Spec(Kind), TEXT("capacity")) < 1) continue;
            const List& Allows = Array(Spec(Kind), TEXT("accept"));
            if (!Allows.ContainsByPredicate([&](const Val& V) {
                    const FString Type = V->AsString();
                    return Type == RouteKind || (Type == TEXT("file") && Flag(Spec(RouteKind), TEXT("file"))) ||
                           (Type == TEXT("small") && Flag(Spec(RouteKind), TEXT("small")));
                }))
                continue;
        }
        else if (Name == TEXT("choosephoto"))
        {
            if (Kind != TEXT("photo") || Str(O, TEXT("asset")).IsEmpty()) continue;
        }
        else if (Str(O, TEXT("asset")).IsEmpty() || (!FileSearch.IsEmpty() && !Title(IdKey).Contains(FileSearch) &&
                                                     !Str(O, TEXT("filename")).Contains(FileSearch) &&
                                                     !Title(Str(O, TEXT("holder"))).Contains(FileSearch)))
            continue;
        FileChoices.Add(IdKey);
    }
    FileChoices.Sort(
        [this](const FString& A, const FString& B) { return Title(A).Compare(Title(B), ESearchCase::IgnoreCase) < 0; });
}

static FString CycleValue(const FString& Current, std::initializer_list<const TCHAR*> Options)
{
    bool Found = false;
    for (const TCHAR* Option : Options)
    {
        if (Found) return Option;
        Found = Current == Option;
    }
    return *Options.begin();
}

bool FIsland::FilesAction(const FString& Op, const FString& Value)
{
    if (Op == TEXT("tray") || Op == TEXT("files") || Op == TEXT("proof"))
    {
        TrayBrowser = Op == TEXT("tray") && App == TEXT("web") && !Array(BrowserState, TEXT("tabs")).IsEmpty();
        FString Key = Value.IsEmpty() ? Selected : Value;
        if (Op == TEXT("tray") && !Item(Key))
        {
            for (const auto& It : Objects->Values)
                if (!Str(It.Value->AsObject(), TEXT("asset")).IsEmpty())
                {
                    Key = FString(It.Key);
                    break;
                }
        }
        const Obj O = Item(Key);
        if (!O)
        {
            Toast(TEXT("Bring in an island file first."));
            return true;
        }
        if (Panel != TEXT("Inspect") || Selected != Key) Open(TEXT("Inspect"), Key);
        FileKey = Key;
        FileStatus.Reset();
        if (Op == TEXT("tray"))
        {
            FileSearch.Reset();
            TrayKeys.Reset();
            if (!Value.IsEmpty() && !Str(O, TEXT("asset")).IsEmpty()) TrayKeys.Add(Key);
            TraySize = FIntPoint::ZeroValue;
            FilePage(TEXT("tray"));
        }
        else
            FilePage(Op == TEXT("proof") ? FString(TEXT("plotter")) : KindOf(Key));
        return true;
    }
    if (Op == TEXT("export"))
    {
        const Obj O = Item(Value);
        if (!O) return true;
        FString Filename = Str(O, TEXT("filename"));
        if (KindOf(Value) == TEXT("usb") || KindOf(Value) == TEXT("nas"))
        {
            List Files;
            for (const FString& Key : Inside(Value))
            {
                const Obj Source = Item(Key);
                if (!Str(Source, TEXT("asset")).IsEmpty() || KindOf(Key) == TEXT("link"))
                    Files.Add(Field(Source).Value);
            }
            if (Files.IsEmpty())
            {
                Toast(TEXT("Add files or web links to the drive first."));
                return true;
            }
            Filename = TEXT("Island files.zip");
            Outgoing = Json({{TEXT("items"), Files}});
        }
        else
        {
            if (Str(O, TEXT("asset")).IsEmpty()) return true;
            Outgoing = Json({{TEXT("asset"), Str(O, TEXT("asset"))}});
        }
        Ask(TEXT("exportpath"), FString(FPlatformProcess::UserDir()) / FPaths::GetCleanFilename(Filename));
        return true;
    }
    if (Op == TEXT("exportpath"))
    {
        if (!Outgoing || Value.IsEmpty()) return true;
        Outgoing->SetStringField(TEXT("path"), Value.TrimQuotes());
        Task(TEXT("export"), Outgoing);
        Outgoing.Reset();
        return true;
    }
    if (Op == TEXT("unpack"))
    {
        Task(TEXT("info"), Json({{TEXT("asset"), Str(Item(Value), TEXT("asset"))}, {TEXT("purpose"), TEXT("unpack")}}));
        return true;
    }
    if (Panel != TEXT("Inspect") || Selected != FileKey || FilePane.IsEmpty()) return false;
    if (Op == TEXT("fileback"))
    {
        if (FilePane == TEXT("routes"))
            FilePage(TEXT("sorter"));
        else if (TrayBrowser)
            Back();
        else
            FilePane.Reset();
    }
    else if (Op == TEXT("printname") && PrintRecipe)
        PrintRecipe->SetStringField(TEXT("name"), Value.Left(120));
    else if (Op == TEXT("traysearch"))
    {
        FileSearch = Value;
        FilePage(TEXT("tray"));
    }
    else if (Op == TEXT("filterfiles"))
        Ask(TEXT("traysearch"), FileSearch);
    else if (Op == TEXT("selectfile"))
    {
        if (!TrayKeys.Remove(Value) && Item(Value))
        {
            if (TrayKeys.Num() < 32)
                TrayKeys.Add(Value);
            else
                Toast(TEXT("Select up to 32 files."));
        }
    }
    else if (Op == TEXT("clearfiles"))
        TrayKeys.Reset();
    else if (Op == TEXT("handoff"))
    {
        if (Testing || (Value != TEXT("path") && Value != TEXT("copy") && Value != TEXT("drag"))) return true;
        List Assets;
        for (const FString& Key : TrayKeys)
        {
            const FString Asset = Str(Item(Key), TEXT("asset"));
            if (!Asset.IsEmpty()) Assets.Add(Field(Asset).Value);
        }
        if (Assets.IsEmpty())
        {
            Toast(TEXT("Select at least one file."));
            return true;
        }
        FString Raw;
        auto Writer = TJsonWriterFactory<TCHAR, TCondensedJsonPrintPolicy<TCHAR>>::Create(&Raw);
        FJsonSerializer::Serialize(Assets, Writer);
        const Obj Result = Command(TEXT("handoff"), Value, Raw);
        if (Result->HasField(TEXT("error"))) return true;
        if (Value == TEXT("path")) FPlatformApplicationMisc::ClipboardCopy(*Str(Result, TEXT("path")));
        if (Value != TEXT("drag"))
            Toast(Value == TEXT("path") ? TEXT("Copied file paths.") : TEXT("Copied files to the clipboard."));
    }
    else if (Op == TEXT("sortnow"))
        SortDelivery(FileKey);
    else if (Op == TEXT("automatic"))
    {
        const Obj Sorter = Copy(Item(FileKey));
        Sorter->SetBoolField(TEXT("automatic"), !Flag(Sorter, TEXT("automatic")));
        Commit(Json({{TEXT("put"), Rows({Sorter})}}));
    }
    else if (Op == TEXT("inbox"))
    {
        const Obj Project = Child(Projects, Corner);
        if (!Project) return true;
        const bool Enabled = Str(Project, TEXT("inbox")) == FileKey;
        if (!Enabled && Str(Item(FileKey), TEXT("holder")) == TEXT("bag"))
        {
            Toast(TEXT("Place the sorter on the island first."));
            return true;
        }
        Project->SetStringField(TEXT("inbox"), Enabled ? FString() : FileKey);
        Command(TEXT("prefs"), TEXT("projects"), Write(Projects));
    }
    else if (Op == TEXT("route"))
    {
        RouteKind = Value;
        FilePage(TEXT("routes"));
    }
    else if (Op == TEXT("routeinto"))
    {
        Obj Sorter = Copy(Item(FileKey));
        Obj Routes = Copy(Child(Sorter, TEXT("routes")));
        if (Value.IsEmpty())
            Routes->RemoveField(RouteKind);
        else
            Routes->SetStringField(RouteKind, Value);
        Sorter->SetObjectField(TEXT("routes"), Routes);
        if (Commit(Json({{TEXT("put"), Rows({Sorter})}}))) FilePage(TEXT("sorter"));
    }
    else if (Op == TEXT("choosephoto"))
        FilePage(TEXT("choosephoto"));
    else if (Op == TEXT("insertphoto"))
    {
        if (KindOf(Value) == TEXT("photo") && StoreItem(Value, FileKey)) FilePage(TEXT("plotter"));
    }
    else if (Op == TEXT("print") && PrintRecipe)
    {
        Obj Params = Copy(PrintRecipe);
        Params->SetStringField(TEXT("holder"), TEXT("bag"));
        Task(TEXT("print"), Params);
    }
    else if (Op == TEXT("recipe") && PrintRecipe)
    {
        if (Value == TEXT("name"))
        {
            Ask(TEXT("printname"), Str(PrintRecipe, TEXT("name")));
            return true;
        }
        if (Value == TEXT("rotation")) PrintRecipe->SetNumberField(Value, (int(Num(PrintRecipe, Value)) + 1) % 4);
        if (Value == TEXT("jpeg")) PrintRecipe->SetBoolField(Value, !Flag(PrintRecipe, Value));
        if (Value == TEXT("shape"))
            PrintRecipe->SetStringField(
                Value, CycleValue(Str(PrintRecipe, Value), {TEXT("original"), TEXT("square"), TEXT("portrait"),
                                                            TEXT("landscape"), TEXT("wide")}));
        if (Value == TEXT("finish"))
            PrintRecipe->SetStringField(
                Value, CycleValue(Str(PrintRecipe, Value),
                                  {TEXT("natural"), TEXT("mono"), TEXT("honey"), TEXT("blue"), TEXT("paper")}));
        if (Value == TEXT("edge"))
        {
            const int Edge = int(Num(PrintRecipe, Value));
            PrintRecipe->SetNumberField(Value, Edge == 3072 ? 1024 : Edge == 1024 ? 2048 : 3072);
        }
        PrintProof();
    }
    else if (Op == TEXT("modelview"))
    {
        if (Value == TEXT("left")) ModelHeading -= 15.;
        if (Value == TEXT("right")) ModelHeading += 15.;
        if (Value == TEXT("up")) ModelTilt += 15.;
        if (Value == TEXT("down")) ModelTilt -= 15.;
        if (Value == TEXT("in")) ModelScale = FMath::Min(2., ModelScale * 1.15);
        if (Value == TEXT("out")) ModelScale = FMath::Max(.3, ModelScale / 1.15);
        if (Value == TEXT("spin")) ModelSpin = !ModelSpin;
        if (Value == TEXT("paint"))
        {
            ModelPaint = (ModelPaint + 1) % 6;
            PaintModel();
        }
        if (Value == TEXT("axis")) ModelYUp = !ModelYUp;
        if (Value == TEXT("set")) SaveModelLook();
        if (Value == TEXT("reset"))
        {
            ModelHeading = 25.;
            ModelTilt = 15.;
            ModelScale = 1.;
            ModelSpin = false;
        }
    }
    else
        return false;
    return true;
}

bool FIsland::FilesReply(const FString& Job, const Obj& Data)
{
    if (Job == TEXT("model"))
    {
        const FString Asset = Str(ReplyParams, TEXT("asset"));
        if (Flag(Data, TEXT("miniature")))
            RefreshModel(Asset);
        else
            MissingModels.Add(Asset);
        if (Flag(ReplyParams, TEXT("miniature"))) return true;
        if (Panel != TEXT("Inspect") || FilePane != TEXT("model") || Selected != ReplyItem ||
            Str(Item(Selected), TEXT("asset")) != Str(ReplyParams, TEXT("asset")))
            return true;
        FileStatus = Str(Data, TEXT("error"));
        if (FileStatus.IsEmpty()) PrepareModel(Data);
        return true;
    }
    if (Data->HasField(TEXT("error"))) return false;
    if (Job == TEXT("export"))
    {
        Toast(TEXT("Saved a copy to ") + Str(Data, TEXT("path")));
        return true;
    }
    if (Job == TEXT("info") && Str(ReplyParams, TEXT("purpose")) == TEXT("unpack"))
    {
        Task(TEXT("unpack"), Json({{TEXT("path"), Str(Data, TEXT("path"))}}));
        return true;
    }
    return false;
}
} // namespace Bay
