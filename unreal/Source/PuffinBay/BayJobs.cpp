#include "Island.h"

namespace Bay
{
void FIsland::Task(const FString& Name, const Obj& Params)
{
    if (Testing && Name == TEXT("codex")) return;
    const Obj Result = Native.Request(TEXT("start"), Json({{TEXT("command"), Name}, {TEXT("params"), Params}}));
    const int Ticket = int(Num(Result, TEXT("id")));
    if (Ticket <= 0)
    {
        const FString Problem = Str(Result, TEXT("error"), TEXT("Could not start this job."));
        if (Name == TEXT("codex"))
        {
            PipText = Problem;
            PipDirty = true;
        }
        Toast(Problem);
        return;
    }
    Jobs.Add(Ticket, Name);
    JobParams.Add(Ticket, Params);
    JobCorners.Add(Ticket, Corner);
    JobItems.Add(Ticket, Selected);
    if (Name == TEXT("codex")) BeginPip(Ticket, Params);
    Busy = true;
}

bool FIsland::PutInPockets(const List& Items)
{
    if (Items.IsEmpty()) return true;
    TSet<int> Used;
    for (const auto& Key : Inside(TEXT("bag")))
        Used.Add(int(Num(Item(Key), TEXT("slot"))));
    int Slot = 0;
    for (const Val& Value : Items)
    {
        Obj O = Value->AsObject();
        while (Used.Contains(Slot))
            ++Slot;
        O->SetStringField(TEXT("holder"), TEXT("bag"));
        O->SetStringField(TEXT("area"), TEXT("bay"));
        O->SetNumberField(TEXT("slot"), Slot++);
    }
    if (!Commit(Json({{TEXT("put"), Items}}), false)) return false;
    RefreshQuick();
    Toast(Items.Num() == 1 ? Str(Items[0]->AsObject(), TEXT("name")) + TEXT(" delivered to your pockets.")
                           : FString::Printf(TEXT("%d items delivered to your pockets."), Items.Num()));
    return true;
}

void FIsland::Deliver(const Obj& Result)
{
    List Sources = Array(Result, TEXT("items"));
    if (Result->HasField(TEXT("asset"))) Sources.Add(Field(Result).Value);
    // Publication on the worker thread can overlap the initial recovery scan.
    // Keep the managed asset id unique across active and archived objects.
    TSet<FString> Existing;
    for (const Obj& Container : {Objects, Archive})
        if (Container)
            for (const auto& Record : Container->Values)
            {
                const Obj Value = Record.Value->AsObject();
                Existing.Add(Str(Value, TEXT("asset")));
                Existing.Add(Str(Child(Value, TEXT("item")), TEXT("asset")));
            }
    List Incoming;
    for (const Val& Value : Sources)
    {
        const Obj Data = Value->AsObject();
        const FString Asset = Str(Data, TEXT("asset"));
        const FString Kind = Str(Data, TEXT("kind"));
        if (Asset.IsEmpty() || Existing.Contains(Asset) || !Spec(Kind)) continue;
        Existing.Add(Asset);
        const FString Pressing = Str(ReplyParams, TEXT("radio_item"));
        if (!Pressing.IsEmpty() && (Item(Pressing) || Child(Archive, Pressing))) continue;
        Obj O = NewItem(Kind, Pressing);
        if (Kind == TEXT("photo"))
            if (const auto Mark = Child(ReplyParams, TEXT("postcard"))) O->SetObjectField(TEXT("postcard"), Mark);
        for (const FString K : {TEXT("name"), TEXT("filename"), TEXT("asset"), TEXT("bytes"), TEXT("text")})
            if (Data->HasField(K)) O->SetField(K, Data->TryGetField(K));
        if (!Pressing.IsEmpty())
        {
            O->SetStringField(TEXT("name"), Str(ReplyParams, TEXT("radio_name")));
            O->SetStringField(TEXT("filename"), Str(ReplyParams, TEXT("radio_name")));
        }
        Incoming.Add(Field(O).Value);
    }
    if (Incoming.Num() == 1 && LandDroppedFile(Incoming[0]->AsObject())) return;
    const FString Target = Str(ReplyParams, TEXT("holder"));
    if (BrowserPrefs && ReplyParams && ReplyParams->HasField(TEXT("download")) && !Incoming.IsEmpty())
    {
        const FString Key = Str(ReplyParams, TEXT("download"));
        Obj Activity = WebActivity(Flag(Child(Projects, Key), TEXT("separate_sites")) ? Key : FString());
        List Deliveries = Array(Activity, TEXT("deliveries"));
        const Obj File = Incoming[0]->AsObject();
        const Obj Row = Json({{TEXT("id"), Str(File, TEXT("id"))},
                              {TEXT("path"), Str(ReplyParams, TEXT("path"))},
                              {TEXT("title"), Str(File, TEXT("name"))},
                              {TEXT("time"), double(FDateTime::UtcNow().ToUnixTimestamp())},
                              {TEXT("workspace"), Key},
                              {TEXT("bytes"), Num(File, TEXT("bytes"))},
                              {TEXT("host"), TEXT("")}});
        Deliveries.Insert(Field(Row).Value, 0);
        if (Deliveries.Num() > 120) Deliveries.SetNum(120);
        Activity->SetArrayField(TEXT("deliveries"), Deliveries);
        WebDirty = true;
    }
    const Obj Container = Spec(KindOf(Target));
    const int Limit = int(Num(Container, TEXT("capacity")));
    if (Limit > 0 && !Incoming.IsEmpty())
    {
        TSet<int> Used;
        for (const auto& Key : Inside(Target))
            Used.Add(int(Num(Item(Key), TEXT("slot"))));
        int Slot = 0;
        for (const Val& Value : Incoming)
        {
            const Obj O = Value->AsObject();
            while (Used.Contains(Slot))
                ++Slot;
            O->SetStringField(TEXT("holder"), Target);
            O->SetStringField(TEXT("area"), TEXT("bay"));
            O->SetNumberField(TEXT("slot"), Slot++);
        }
        // A drop finishes asynchronously. The holder may have moved, filled
        // up, or disappeared. The native layout validator is authoritative.
        if (Slot <= Limit && Commit(Json({{TEXT("put"), Incoming}}), false))
        {
            if (KindOf(Target) == TEXT("sorter") && Flag(Item(Target), TEXT("automatic")))
            {
                TArray<FString> Keys;
                for (const auto& V : Incoming)
                    Keys.Add(Str(V->AsObject(), TEXT("id")));
                SortDelivery(Target, Keys);
                return;
            }
            Toast(FString::Printf(TEXT("Delivered %d to %s."), Incoming.Num(), *Title(Target)));
            return;
        }
    }
    if (!PutInPockets(Incoming)) return;
    if (const int Count = Array(Result, TEXT("skipped")).Num())
        Toast(FString::Printf(TEXT("Imported %d files. Skipped %d."), Incoming.Num(), Count));
}

void FIsland::Respond(const FString& Job, const Obj& Data)
{
    if (FilesReply(Job, Data)) return;
    if (DeviceReply(Job, Data)) return;
    const FString ActionName = Str(ReplyParams, TEXT("action"));
    const FString Asset = Str(ReplyParams, TEXT("asset"));
    if (Data->HasField(TEXT("error")))
    {
        const FString Problem = Str(Data, TEXT("error"));
        if (Job == TEXT("codex") && ReplyCorner == Corner) PipText = Problem;
        Toast(Problem);
        return;
    }
    if (Job == TEXT("table"))
    {
        if (ActionName == TEXT("duplicate"))
        {
            Deliver(Data);
            return;
        }
        if (ActionName == TEXT("paste"))
        {
            if (ReplyItem == TableId && Table && Num(Table, TEXT("serial")) == Num(ReplyParams, TEXT("serial")))
                PasteRows(Array(Data, TEXT("rows")), int(Num(ReplyParams, TEXT("row"))),
                          int(Num(ReplyParams, TEXT("column"))));
            else
                Toast(TEXT("The active table changed before the paste finished."));
            return;
        }
        if (Flag(Data, TEXT("conflict")))
        {
            Toast(TEXT("This file changed on disk. Your edits are still here."));
            return;
        }
        if (ActionName == TEXT("save"))
        {
            const Obj Sheet = TableId == ReplyItem ? Table : TableDrafts.FindRef(ReplyItem);
            if (Sheet && Str(Sheet, TEXT("asset")) == Asset &&
                Str(Sheet, TEXT("hash")) == Str(ReplyParams, TEXT("hash")))
            {
                Sheet->SetStringField(TEXT("hash"), Str(Data, TEXT("hash")));
                Sheet->SetBoolField(TEXT("dirty"), Num(ReplyParams, TEXT("serial")) != Num(Sheet, TEXT("serial")));
                List Mapping;
                for (int I = 0; I < Array(Sheet, TEXT("rows")).Num(); ++I)
                    Mapping.Add(Field(I).Value);
                Sheet->SetArrayField(TEXT("origins"), Mapping);
                if (!Flag(Sheet, TEXT("dirty"))) TableDrafts.Remove(ReplyItem);
            }
            if (Str(Item(ReplyItem), TEXT("asset")) == Asset)
            {
                Obj File = Copy(Item(ReplyItem));
                File->SetNumberField(TEXT("bytes"), Num(Data, TEXT("bytes")));
                if (!Commit(Json({{TEXT("put"), Rows({File})}}), false)) return;
            }
            Toast(TEXT("Spreadsheet saved."));
        }
        else if (Panel == TEXT("Table") && Selected == ReplyItem && Str(Item(ReplyItem), TEXT("asset")) == Asset)
        {
            Table = Data;
            Table->SetStringField(TEXT("asset"), Asset);
            TableId = Selected;
            TableWidth = 0;
            SheetUndo.Remove(TableId);
            SheetRedo.Remove(TableId);
            List Mapping;
            for (const auto& V : Array(Table, TEXT("rows")))
            {
                TableWidth = FMath::Max(TableWidth, V->AsArray().Num());
                Mapping.Add(Field(Mapping.Num()).Value);
            }
            Table->SetArrayField(TEXT("origins"), Mapping);
            Table->SetNumberField(TEXT("width"), TableWidth);
            Table->SetNumberField(TEXT("serial"), ++TableSerial);
        }
        return;
    }
    if (Job == TEXT("versions") && ActionName == TEXT("list"))
    {
        if (Panel == TEXT("Versions") && Selected == ReplyItem && Str(Item(ReplyItem), TEXT("asset")) == Asset)
            Listing = Data;
        return;
    }
    if (Job == TEXT("codex"))
    {
        if (ReplyCorner == Corner) PipText = Str(Data, TEXT("response"), Str(Data, TEXT("note"), TEXT("Finished.")));
        return;
    }
    if (Data->HasField(TEXT("asset")) || Data->HasField(TEXT("items"))) Deliver(Data);
}

void FIsland::PollJobs()
{
    if (!Recovered && !Testing)
    {
        Recovered = true;
        List Known;
        for (const Obj& Container : {Objects, Archive})
            if (Container)
                for (const auto& Record : Container->Values)
                {
                    const Obj Value = Record.Value->AsObject();
                    const FString Asset = Str(Value, TEXT("asset"), Str(Child(Value, TEXT("item")), TEXT("asset")));
                    if (!Asset.IsEmpty()) Known.Add(Field(Asset).Value);
                }
        Task(TEXT("recover"), Json({{TEXT("known"), Known}}));
    }
    if (Jobs.IsEmpty()) return;
    const Obj Results = Native.Request(TEXT("poll"));
    for (const Val& EntryEvent : Array(Results, TEXT("events")))
    {
        const Obj Event = EntryEvent->AsObject();
        const int Ticket = int(Num(Event, TEXT("id")));
        if (!Jobs.Contains(Ticket)) continue;
        const FString Job = Jobs[Ticket];
        const Obj Data = Child(Event, TEXT("data"));
        if (Job == TEXT("codex")) UpdatePip(Ticket, Data, Str(Event, TEXT("phase")) != TEXT("progress"));
        if (Str(Event, TEXT("phase")) == TEXT("progress")) continue;
        JobParams.RemoveAndCopyValue(Ticket, ReplyParams);
        JobCorners.RemoveAndCopyValue(Ticket, ReplyCorner);
        JobItems.RemoveAndCopyValue(Ticket, ReplyItem);
        Jobs.Remove(Ticket);
        if (Data) Respond(Job, Data);
        ReplyParams.Reset();
        if (Job == TEXT("model")) ModelJobs();
    }
    Busy = !Jobs.IsEmpty();
}
} // namespace Bay
