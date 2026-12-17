#include "Island.h"

namespace Bay
{
Obj FIsland::Device(const FString& Key) const
{
    if (Key.IsEmpty()) return nullptr;
    for (const FString Group : {TEXT("printers"), TEXT("hubs")})
        for (auto& Value : Array(Devices, Group))
            if (Str(Value->AsObject(), TEXT("id")) == Key) return Value->AsObject();
    return nullptr;
}

void FIsland::PersistDevices(const Obj& Updated)
{
    if (!Command(TEXT("prefs"), TEXT("devices"), Write(Updated))->HasField(TEXT("error"))) Devices = Updated;
}

void FIsland::DeviceSubmit(const FString& Mode, const FString& Text)
{
    if (Testing) return;
    const FString Value = Text.TrimStartAndEnd();
    if (Value.IsEmpty()) return;
    if (Mode == TEXT("device-address"))
    {
        PairAddress = Value;
        if (Value.StartsWith(TEXT("http://")))
            Open(TEXT("Trust network"));
        else if (Value.StartsWith(TEXT("https://")))
            Ask(TEXT("device-token"));
        else
            Toast(TEXT("Enter the full Home Assistant URL"));
        return;
    }
    if (Mode == TEXT("device-token"))
    {
        if (PairAddress.IsEmpty()) return;
        auto Request = Json({{TEXT("op"), TEXT("pair")},
                             {TEXT("url"), PairAddress},
                             {TEXT("token"), Value},
                             {TEXT("allow_http"), Panel == TEXT("Trust network")}});
        Task(TEXT("home"), Request);
        // The native worker already owns its request. Never store a token
        // in a pending UI job, a saved device, a toast or a diagnostic.
        Request->RemoveField(TEXT("token"));
        PairAddress.Reset();
        if (Panel == TEXT("Trust network")) Back();
        return;
    }
    Obj Next = Copy(Devices);
    if (Mode == TEXT("device-name"))
    {
        if (!Device(DeviceId) || Value.Len() > 48)
        {
            Toast(TEXT("Use a name up to 48 characters long"));
            return;
        }
        for (FString Group : {TEXT("printers"), TEXT("hubs")})
        {
            List Items = Array(Devices, Group);
            for (auto& V : Items)
            {
                if (Str(V->AsObject(), TEXT("id")) != DeviceId) continue;
                Obj Edited = Copy(V->AsObject());
                Edited->SetStringField(TEXT("name"), Value);
                V = Field(Edited).Value;
            }
            Next->SetArrayField(Group, Items);
        }
    }
    else
    {
        bool Printer = Mode == TEXT("device-printer");
        const auto Address = Command(Printer ? TEXT("printer_address") : TEXT("dashboard_address"), TEXT(""), Value);
        if (Address->HasField(TEXT("error"))) return;
        const FString Group = Printer ? TEXT("printers") : TEXT("hubs");
        const FString FieldName = Printer ? TEXT("host") : TEXT("url");
        const FString Normal = Str(Address, FieldName);
        if (Normal.IsEmpty()) return;
        List Entries = Array(Next, Group);
        for (auto& V : Entries)
            if (Str(V->AsObject(), FieldName) == Normal)
            {
                Toast(TEXT("This device is already paired"));
                return;
            }
        DeviceId = Id();
        Entries.Add(Field(Json({{TEXT("id"), DeviceId},
                                {TEXT("type"), Printer ? TEXT("moonraker") : TEXT("dashboard")},
                                {FieldName, Normal},
                                {TEXT("name"), Normal.Left(48)}}))
                        .Value);
        Next->SetArrayField(Group, Entries);
        if (KindOf(Selected) == (Printer ? TEXT("printer") : TEXT("hub")))
        {
            auto Links = Copy(Child(Devices, TEXT("bindings")));
            Links->SetStringField(Selected, DeviceId);
            Next->SetObjectField(TEXT("bindings"), Links);
        }
    }
    PersistDevices(Next);
}

void FIsland::DeviceAction(const FString& Value)
{
    if (Testing) return;
    if (Value == TEXT("printer") || Value == TEXT("dashboard") || Value == TEXT("address") || Value == TEXT("token"))
    {
        Ask(TEXT("device-") + Value);
        return;
    }
    if (Value == TEXT("home"))
    {
        Open(TEXT("Home Assistant"));
        Task(TEXT("home"), Json({{TEXT("op"), TEXT("status")}}));
        return;
    }
    if (Value == TEXT("refresh") || Value == TEXT("forget"))
    {
        Task(TEXT("home"), Json({{TEXT("op"), Value}, {TEXT("site"), Str(HomeState, TEXT("site"))}}));
        return;
    }
    if (Value.StartsWith(TEXT("control:")))
    {
        TArray<FString> Parts;
        Value.ParseIntoArray(Parts, TEXT(":"));
        if (Parts.Num() != 3) return;
        Obj Args = Json({{TEXT("op"), TEXT("control")},
                         {TEXT("site"), Str(HomeState, TEXT("site"))},
                         {TEXT("entity"), Parts[1]},
                         {TEXT("action"), Parts[2]}});
        if (Parts[2].IsNumeric())
        {
            Args->SetStringField(TEXT("action"), TEXT("level"));
            Args->SetNumberField(TEXT("level"), FCString::Atoi(*Parts[2]));
        }
        Task(TEXT("home"), Args);
        return;
    }
    if (Value.StartsWith(TEXT("pick:")))
    {
        DeviceId = Value.Mid(5);
        return;
    }
    const Obj Info = Device(DeviceId);
    if (!Info) return;
    if (Value == TEXT("open"))
    {
        if (Info->HasField(TEXT("url")))
            StartApp(TEXT("web"), Str(Info, TEXT("url")));
        else
            Task(TEXT("printer"), Json({{TEXT("host"), Str(Info, TEXT("host"))}}));
    }
    if (Value == TEXT("rename")) Ask(TEXT("device-name"), Str(Info, TEXT("name")));
    if (Value == TEXT("attach") || Value == TEXT("detach") || Value == TEXT("remove"))
    {
        auto Next = Copy(Devices);
        auto Bindings = Copy(Child(Next, TEXT("bindings")));
        if (Value == TEXT("remove"))
        {
            for (const FString Group : {TEXT("printers"), TEXT("hubs")})
            {
                List Items = Array(Next, Group);
                Items.RemoveAll([&](const Val& V) { return Str(V->AsObject(), TEXT("id")) == DeviceId; });
                Next->SetArrayField(Group, Items);
            }
            for (auto It = Bindings->Values.CreateIterator(); It; ++It)
                if (It.Value()->AsString() == DeviceId) It.RemoveCurrent();
            DeviceReadings->RemoveField(DeviceId);
            DeviceId.Reset();
        }
        else if (KindOf(Selected) == (Info->HasField(TEXT("url")) ? TEXT("hub") : TEXT("printer")))
            Bindings->SetStringField(Selected, Value == TEXT("detach") ? FString() : DeviceId);
        Next->SetObjectField(TEXT("bindings"), Bindings);
        PersistDevices(Next);
    }
}

bool FIsland::DeviceReply(const FString& Job, const Obj& Data)
{
    if (Job != TEXT("home") && Job != TEXT("printer")) return false;
    if (Data->HasField(TEXT("error")))
    {
        Toast(Str(Data, TEXT("error")));
        return true;
    }
    if (Job == TEXT("printer"))
    {
        for (auto& V : Array(Devices, TEXT("printers")))
            if (Str(V->AsObject(), TEXT("host")) == Str(ReplyParams, TEXT("host")))
                DeviceReadings->SetObjectField(Str(V->AsObject(), TEXT("id")), Data);
    }
    else if (Obj Changed = Child(Data, TEXT("device")))
    {
        if (HomeState && Str(HomeState, TEXT("site")) == Str(Data, TEXT("site")))
        {
            List Items = Array(HomeState, TEXT("devices"));
            for (auto& V : Items)
                if (Str(V->AsObject(), TEXT("entity")) == Str(Changed, TEXT("entity"))) V = Field(Changed).Value;
            HomeState->SetArrayField(TEXT("devices"), Items);
            if (Flag(Data, TEXT("pending"))) Toast(TEXT("Device command sent. Refresh to see the latest reading."));
        }
    }
    else
        HomeState = Data;
    return true;
}
} // namespace Bay
