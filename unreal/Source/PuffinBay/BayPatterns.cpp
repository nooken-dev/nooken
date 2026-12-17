#include "BayStudio.h"
#include "BayMotifs.inl"
#include "GameFramework/PlayerController.h"
#include "Engine/Texture2D.h"

namespace Bay
{
void FIsland::CloseStudio(const FString& Next)
{
    if (!Studio || Next == TEXT("Patterns") || Next == TEXT("Postcards")) return;
    if (Studio->Dirty) Studio->Persist(*this, false);
    Studio.Reset();
}

void FIsland::StudioAction(const FString& Value)
{
    using Mode = StudioState::Page;
    FString Name = Value, Arg;
    Value.Split(TEXT(":"), &Name, &Arg);
    const int N = FCString::Atoi(*Arg);
    if (Name == TEXT("open") || Name == TEXT("edit") || Name == TEXT("fromphoto"))
    {
        auto S = MakeShared<StudioState>();
        const FString Photo = Selected;
        if (Name == TEXT("edit"))
            S->Origin = Arg;
        else if ((Panel == TEXT("Inspect") || Editing()) && StudioState::PatternKind(KindOf(Selected)))
            S->Origin = Selected;
        if (StudioState::PatternKind(Brush)) S->Kind = Brush;
        if (Item(S->Origin)) S->Kind = KindOf(S->Origin);
        S->Finish = int(Num(Item(S->Origin), TEXT("style"), Style)) % 6;
        S->Source = S->Origin.IsEmpty() ? TEXT("studio") : S->Origin;
        S->Library = Command(TEXT("prefs"), TEXT("patterns"));
        auto Design = Child(Item(S->Origin), TEXT("pattern"));
        if (!StudioState::Valid(Design)) Design = PrintBrush;
        if (!StudioState::Valid(Design))
            for (const auto& Draft : Array(S->Library, TEXT("drafts")))
            {
                if (Draft->Type != EJson::Object) continue;
                const auto Record = Draft->AsObject();
                if (Str(Record, TEXT("source")) != S->Source || !StudioState::Valid(Child(Record, TEXT("value"))))
                    continue;
                Design = Child(Record, TEXT("value"));
                break;
            }
        S->Design =
            StudioState::Valid(Design) ? Copy(Design) : StudioState::Starter(StudioState::DefaultDesign(S->Kind));
        Open(TEXT("Patterns"));
        Studio = S;
        if (Name == TEXT("fromphoto") && !S->ReadPhoto(*this, Photo)) Toast(TEXT("This photo has no local preview"));
        return;
    }
    if (Name == TEXT("postcards") || Name == TEXT("postcard"))
    {
        const FString Photo = Selected;
        Open(TEXT("Postcards"));
        Studio = MakeShared<StudioState>();
        Studio->ListPhotos(*this, true);
        if (Name == TEXT("postcard") && !Studio->ReadPhoto(*this, Photo))
            Toast(TEXT("This photo has no local preview"));
        return;
    }
    if (Name == TEXT("resume"))
    {
        FString Key = Selected;
        if (Studio && Studio->Photos.IsValidIndex(Studio->CardIndex)) Key = Studio->Photos[Studio->CardIndex];
        const auto Project = Str(Child(Item(Key), TEXT("postcard")), TEXT("corner"));
        if (!Child(Projects, Project))
        {
            Toast(TEXT("The project is no longer available"));
            return;
        }
        Corner = Project;
        Save();
        ResumeCorner();
        return;
    }
    if (!Studio) return;
    auto& S = *Studio;
    if (Name == TEXT("pencil") || Name == TEXT("erase") || Name == TEXT("fill") || Name == TEXT("sample"))
        S.Tool = Name;
    else if (Name == TEXT("mirrorX"))
        S.MirrorX = !S.MirrorX;
    else if (Name == TEXT("mirrorY"))
        S.MirrorY = !S.MirrorY;
    else if (Name == TEXT("grid"))
        S.Grid = !S.Grid;
    else if (Name == TEXT("turn"))
        S.Turn();
    else if (Name == TEXT("undo") || Name == TEXT("redo"))
        S.ChangeHistory(Name == TEXT("redo"));
    else if (Name == TEXT("save"))
    {
        if (S.Persist(*this, true)) Toast(TEXT("Saved a copy to the pattern library"));
    }
    else if (Name == TEXT("export"))
        Toast(S.Print(*this) ? TEXT("Pattern sent to your pockets") : TEXT("Could not export this pattern"));
    else if (Name == TEXT("name"))
        Ask(TEXT("patternname"), Str(S.Design, TEXT("name")));
    else if (Name == TEXT("mix"))
    {
        S.Mixed = Dye(Str(S.Design, TEXT("palette")).Mid(6 * S.Thread, 6)).LinearRGBToHSV();
        S.Adjust = 0;
        S.View = Mode::Mixer;
    }
    else if (Name == TEXT("hex"))
        Ask(TEXT("threadhex"), S.Mixed.HSVToLinearRGB().ToFColor(true).ToHex().Left(6));
    else if (Name == TEXT("setcolor"))
    {
        S.View = Mode::Cloth;
        StudioSubmit(TEXT("threadhex"), S.Mixed.HSVToLinearRGB().ToFColor(true).ToHex().Left(6));
    }
    else if (Name == TEXT("thread"))
    {
        const bool OpenMixer = N == S.Thread && Elapsed - S.LastThreadClick < .38;
        S.Thread = FMath::Clamp(N, 0, 15);
        S.LastThreadClick = Elapsed;
        if (S.Tool != TEXT("fill")) S.Tool = TEXT("pencil");
        if (OpenMixer) StudioAction(TEXT("mix"));
    }
    else if (Name == TEXT("blank"))
    {
        S.Remember();
        S.Design->SetStringField(TEXT("pixels"), FString::ChrN(576, '0'));
        S.Design->SetStringField(TEXT("name"), TEXT("Untitled"));
    }
    else if (Name == TEXT("palette"))
    {
        S.Remember();
        S.PaletteIndex = (S.PaletteIndex + N + 6) % 6;
        S.Design->SetStringField(TEXT("palette"), Stitches::Palettes[S.PaletteIndex]);
    }
    else if (Name == TEXT("kind") && StudioState::PatternKind(Arg))
    {
        S.Kind = Arg;
        S.Dirty = true;
    }
    else if (Name == TEXT("trim"))
    {
        S.Finish = (S.Finish + 1) % 6;
        S.Dirty = true;
    }
    else if (Name == TEXT("library"))
        S.ListDesigns(N);
    else if (Name == TEXT("load") && S.Designs.IsValidIndex(N))
    {
        S.Remember();
        S.Design = Copy(S.Designs[N]->AsObject());
        S.View = Mode::Cloth;
    }
    else if (Name == TEXT("discard") && S.LibraryTab == 1 && S.Designs.IsValidIndex(N))
    {
        List Next = S.Designs;
        Next.RemoveAt(N);
        auto Updated = Copy(S.Library);
        Updated->SetArrayField(TEXT("library"), Next);
        if (!Command(TEXT("prefs"), TEXT("patterns"), Write(Updated))->HasField(TEXT("error")))
        {
            S.Library = Updated;
            S.ListDesigns(1);
        }
    }
    else if (Name == TEXT("prev"))
        S.Sheet = FMath::Max(0, S.Sheet - 1);
    else if (Name == TEXT("next"))
        ++S.Sheet;
    else if (Name == TEXT("cloth"))
        S.View = Mode::Cloth;
    else if (Name == TEXT("choose"))
        S.ListPhotos(*this, false);
    else if (Name == TEXT("collection"))
        S.ListPhotos(*this, true);
    else if (Name == TEXT("image"))
    {
        if (!S.ReadPhoto(*this, Arg)) Toast(TEXT("Could not load this photograph"));
    }
    else if (Name == TEXT("method"))
    {
        S.Method = (S.Method + 1) % 3;
        S.SamplePhoto();
    }
    else if (Name == TEXT("center") || Name == TEXT("zoom"))
    {
        if (Name == TEXT("center"))
        {
            S.Crop = Point(.5, .5);
            S.Zoom = 1.;
        }
        else
            S.Zoom = FMath::Clamp(S.Zoom * (N > 0 ? 1.12 : 1. / 1.12), 1., 6.);
        if (S.View == Mode::Crop) S.SamplePhoto();
    }
    else if (Name == TEXT("transfer") && S.Sample)
    {
        S.Remember();
        S.Design = Copy(S.Sample);
        S.View = Mode::Cloth;
    }
    else if (Name == TEXT("wear") || Name == TEXT("plain"))
    {
        if (Name == TEXT("wear"))
            Settings->SetObjectField(TEXT("shirt_pattern"), Copy(S.Design));
        else
            Settings->RemoveField(TEXT("shirt_pattern"));
        Dress();
        Save();
        Toast(Name == TEXT("wear") ? TEXT("Pattern applied to your shirt") : TEXT("Original shirt restored"));
    }
    else if (Name == TEXT("apply") && Item(S.Origin))
    {
        Obj Changed = Copy(Item(S.Origin));
        Changed->SetObjectField(TEXT("pattern"), Copy(S.Design));
        Changed->SetNumberField(TEXT("style"), S.Finish);
        if (Commit(Json({{TEXT("put"), Rows({Changed})}})))
        {
            if (Hand == S.Origin) Equip();
            Toast(TEXT("Applied pattern to ") + Title(S.Origin));
            Back();
        }
    }
    else if (Name == TEXT("place"))
    {
        const auto Pattern = Copy(S.Design);
        const FString Kind = S.Kind;
        const int Trim = S.Finish;
        Open(TEXT("Build"));
        SelectBrush(Kind);
        Style = Trim;
        PrintBrush = Pattern;
    }
    else if (Name == TEXT("caption"))
        Ask(TEXT("postcardcaption"), S.Caption);
    else if (Name == TEXT("stamp"))
        S.Stamp = FMath::Clamp(N, 0, 2);
    else if (Name == TEXT("corner"))
        S.PrintCorner = !S.PrintCorner;
    else if (Name == TEXT("print"))
    {
        if (S.PrintCard(*this))
            Toast(TEXT("Postcard sent to your pockets"));
        else
            Toast(TEXT("Could not print the postcard"));
    }
    else if (Name == TEXT("browse") && S.Photos.Num())
        S.CardIndex = (S.CardIndex + N + S.Photos.Num()) % S.Photos.Num();
    else if (Name == TEXT("locate") && S.Photos.IsValidIndex(S.CardIndex))
    {
        const auto Key = S.Photos[S.CardIndex];
        auto O = Item(Key);
        for (int I = 0; I < 10 && O; ++I)
        {
            const auto Holder = Str(O, TEXT("holder")), Support = Str(O, TEXT("on"));
            if (Holder == TEXT("bag"))
            {
                Open(TEXT("Inspect"), Key);
                return;
            }
            if (Holder.IsEmpty() && Support.IsEmpty()) break;
            O = Item(Holder.IsEmpty() ? Support : Holder);
        }
        if (!O) return;
        const auto Destination = Str(O, TEXT("area"));
        const auto Location = XY(O);
        Travel(Destination);
        const Point Landing = Location + Rotate({0., 1.1}, -Num(O, TEXT("yaw")));
        if (Shore(Landing)) Player = Native.Move(Area, Landing, Point::ZeroVector);
        Camera(0., true);
        Toast(Title(Key) + TEXT(" • ") + Title(Str(O, TEXT("id"))));
    }
}

bool FIsland::StudioSubmit(const FString& Mode, const FString& Value)
{
    if (!Studio) return false;
    auto& S = *Studio;
    if (Mode == TEXT("patternname"))
    {
        S.Remember();
        S.Design->SetStringField(TEXT("name"), Value.IsEmpty() ? TEXT("Untitled") : Value.Left(40));
    }
    else if (Mode == TEXT("threadhex"))
    {
        FString Color = Value.ToLower();
        Color.RemoveFromStart(TEXT("#"));
        bool Valid = Color.Len() == 6;
        for (TCHAR C : Color)
            Valid &= FChar::IsHexDigit(C);
        if (!Valid)
        {
            Toast(TEXT("Use six hexadecimal digits"));
            return true;
        }
        if (S.View == StudioState::Page::Mixer)
        {
            S.Mixed = Dye(Color).LinearRGBToHSV();
            return true;
        }
        S.Remember();
        auto Threads = Str(S.Design, TEXT("palette"));
        Threads = Threads.Left(S.Thread * 6) + Color + Threads.Mid(S.Thread * 6 + 6);
        S.Design->SetStringField(TEXT("palette"), Threads);
    }
    else if (Mode == TEXT("postcardcaption"))
        S.Caption = Value.Left(64);
    else
        return false;
    return true;
}

bool FIsland::StudioInput()
{
    if (!Studio || (Panel != TEXT("Patterns") && Panel != TEXT("Postcards"))) return false;
    using Mode = StudioState::Page;
    auto& S = *Studio;
    auto Hit = [this](FKey Key) { return PC->WasInputKeyJustPressed(Key); };
    auto Down = [this](FKey Key) { return PC->IsInputKeyDown(Key); };
    const bool Ctrl = Down(EKeys::LeftControl) || Down(EKeys::RightControl);
    const bool Shift = Down(EKeys::LeftShift) || Down(EKeys::RightShift);
    const bool Inside = S.Bounds.bIsValid && S.Bounds.IsInside(Mouse);
    if (Hit(EKeys::Escape))
    {
        if (S.View == Mode::Cloth || S.View == Mode::Collection)
            Back();
        else if (Panel == TEXT("Patterns"))
            S.View = Mode::Cloth;
        else
            S.ListPhotos(*this, true);
        return true;
    }
    if (S.View == Mode::Cloth)
    {
        if (Ctrl && Hit(EKeys::S))
            StudioAction(TEXT("save"));
        else if (Ctrl && Hit(EKeys::Z))
            S.ChangeHistory(Shift);
        else if (Ctrl && Hit(EKeys::Y))
            S.ChangeHistory(true);
        else if (Hit(EKeys::B))
            StudioAction(TEXT("pencil"));
        else if (Hit(EKeys::E))
            StudioAction(TEXT("erase"));
        else if (Hit(EKeys::G))
            StudioAction(TEXT("fill"));
        else if (Hit(EKeys::I))
            StudioAction(TEXT("sample"));
        else if (Hit(EKeys::R))
            StudioAction(TEXT("turn"));
        else if (Hit(EKeys::X))
            StudioAction(TEXT("mirrorX"));
        else if (Hit(EKeys::Y))
            StudioAction(TEXT("mirrorY"));
        else if (Hit(EKeys::H))
            StudioAction(TEXT("grid"));
        if (Inside)
        {
            const Point UV = (Mouse - S.Bounds.Min) / S.Bounds.GetSize();
            const FIntPoint Cell(FMath::Clamp(int(UV.X * 24), 0, 23), FMath::Clamp(int(UV.Y * 24), 0, 23));
            if (Hit(EKeys::RightMouseButton) || (Hit(EKeys::LeftMouseButton) && S.Tool == TEXT("sample")))
            {
                auto Pixels = Str(S.Design, TEXT("pixels"));
                S.Thread = FParse::HexDigit(Pixels[Cell.X + 24 * Cell.Y]);
                S.Tool = TEXT("pencil");
            }
            else if (Hit(EKeys::LeftMouseButton))
            {
                S.Remember();
                if (S.Tool == TEXT("fill"))
                    S.Fill(Cell);
                else
                {
                    S.Drawing = true;
                    S.Paint(Cell, Shift);
                }
            }
            else if (S.Drawing && Cell != S.Previous)
                S.Paint(Cell, true);
        }
        if (!Down(EKeys::LeftMouseButton)) S.Drawing = false;
    }
    else if (S.View == Mode::Mixer)
    {
        if (Hit(EKeys::LeftMouseButton))
            S.Adjust = Inside ? 1 : S.HueRibbon.bIsValid && S.HueRibbon.IsInside(Mouse) ? 2 : 0;
        if (!Down(EKeys::LeftMouseButton)) S.Adjust = 0;
        if (S.Adjust == 1)
        {
            const auto Unit = (Mouse - S.Bounds.Min) / S.Bounds.GetSize();
            S.Mixed.G = FMath::Clamp(Unit.X, 0., 1.);
            S.Mixed.B = FMath::Clamp(1. - Unit.Y, 0., 1.);
        }
        if (S.Adjust == 2)
            S.Mixed.R = FMath::Clamp((Mouse.X - S.HueRibbon.Min.X) / S.HueRibbon.GetSize().X, 0., 1.) * 359.99;
    }
    else if (S.View == Mode::Press || S.View == Mode::Crop)
    {
        if (Ctrl && Hit(EKeys::S) && S.View == Mode::Press) StudioAction(TEXT("print"));
        if (Inside && Hit(EKeys::LeftMouseButton))
        {
            S.Panning = true;
            S.LastMouse = Mouse;
        }
        if (!Down(EKeys::LeftMouseButton)) S.Panning = false;
        if (S.Panning && Mouse != S.LastMouse)
        {
            const Point Pan = S.Crop - (Mouse - S.LastMouse) / S.Bounds.GetSize() * (2. / S.Zoom);
            S.Crop = {FMath::Clamp(Pan.X, 0., 1.), FMath::Clamp(Pan.Y, 0., 1.)};
            S.LastMouse = Mouse;
            if (S.View == Mode::Crop) S.SamplePhoto();
        }
        if (Hit(EKeys::MouseScrollUp)) StudioAction(TEXT("zoom:1"));
        if (Hit(EKeys::MouseScrollDown)) StudioAction(TEXT("zoom:-1"));
    }
    else if (S.View == Mode::Collection)
    {
        if (Hit(EKeys::Left)) StudioAction(TEXT("browse:-1"));
        if (Hit(EKeys::Right)) StudioAction(TEXT("browse:1"));
    }
    else
    {
        if (Hit(EKeys::MouseScrollUp)) StudioAction(TEXT("prev"));
        if (Hit(EKeys::MouseScrollDown)) StudioAction(TEXT("next"));
    }
    if (Hit(EKeys::LeftMouseButton))
    {
        for (int I = Buttons.Num() - 1; I >= 0; --I)
            if (Buttons[I].Box.IsInside(Mouse))
            {
                const auto Cmd = Buttons[I].Command;
                Action(Cmd);
                break;
            }
    }
    return true;
}

bool FIsland::VerifyStudio()
{
    using Mode = StudioState::Page;
    if (!Testing || !Profile.Contains(TEXT("/Saved/QA/"))) return false;
    auto Check = [this](bool Passed, const FString& Stage) {
        if (!Passed)
        {
            Message = Stage;
            UE_LOG(LogTemp, Error, TEXT("BAY studio check failed: %s"), *Stage);
        }
        return Passed;
    };
    for (int I = 0; I < 10; ++I)
        if (!Check(StudioState::Valid(StudioState::Starter(I)), TEXT("starter patterns"))) return false;
    Open(TEXT("Photo"), TEXT("gift_snap"));
    StudioAction(TEXT("fromphoto"));
    if (!Check(Studio && Studio->View == Mode::Crop && StudioState::Valid(Studio->Sample), TEXT("photo sampling")))
        return false;
    StudioAction(TEXT("transfer"));
    StudioAction(TEXT("blank"));
    auto& S = *Studio;
    S.MirrorX = S.MirrorY = true;
    S.Remember();
    S.Paint({0, 0}, false);
    S.Paint({5, 5}, true);
    auto Pixels = Str(S.Design, TEXT("pixels"));
    if (!Check(Pixels[0] == '3' && Pixels[23] == '3' && Pixels[575] == '3' && Pixels[125] == '3',
               TEXT("mirrored stroke")))
        return false;
    S.ChangeHistory(false);
    if (!Check(Str(S.Design, TEXT("pixels"))[0] == '0', TEXT("undo stitch"))) return false;
    S.ChangeHistory(true);
    S.Thread = 7;
    S.Fill({12, 12});
    S.Turn();
    StudioSubmit(TEXT("patternname"), TEXT("Reef"));
    StudioSubmit(TEXT("threadhex"), TEXT("37aabb"));
    if (!Check(S.Persist(*this, true) && S.Print(*this, true), TEXT("library and pattern PNG"))) return false;
    const auto Saved = Command(TEXT("prefs"), TEXT("patterns"));
    if (!Check(Array(Saved, TEXT("library")).Num() && Array(Saved, TEXT("drafts")).Num(),
               TEXT("pattern library reopen")))
        return false;
    const auto Pattern = Copy(S.Design);
    if (!Check(PatternTexture(Pattern) != nullptr, TEXT("texture upload"))) return false;
    StudioAction(TEXT("wear"));
    StudioAction(TEXT("plain"));
    StudioAction(TEXT("place"));
    if (!Check(Editing() && PrintBrush && Write(PrintBrush) == Write(Pattern), TEXT("placement handoff"))) return false;
    const FString QAKey = TEXT("bay_") + Id();
    auto O = NewItem(TEXT("crest_rug"));
    O->SetStringField(TEXT("area"), QAKey);
    O->SetObjectField(TEXT("pattern"), PrintBrush);
    auto Proposal = Json(
        {{TEXT("put"), Rows({O})},
         {TEXT("revision"), Num(State, TEXT("revision"))},
         {TEXT("islands"), Json({{QAKey, Json({{TEXT("name"), TEXT("Pattern QA")}, {TEXT("style"), TEXT("bay")}})}})}});
    if (!Check(!Native.Request(TEXT("validate"), Proposal)->HasField(TEXT("error")), TEXT("pattern validation")))
        return false;
    Open(TEXT(""));
    Open(TEXT("Photo"), TEXT("gift_snap"));
    StudioAction(TEXT("postcard"));
    if (!Check(Studio && Studio->View == Mode::Press, TEXT("postcard source"))) return false;
    StudioSubmit(TEXT("postcardcaption"), TEXT("A day on the island"));
    StudioAction(TEXT("stamp:1"));
    StudioAction(TEXT("corner"));
    if (!Check(Studio->PrintCard(*this, true), TEXT("postcard 1500 x 1000 PNG"))) return false;
    Open(TEXT(""));
    UE_LOG(LogTemp, Display,
           TEXT("BAY studio check passed: motifs, import, painting, history, library, material, clothing, placement, "
                "pattern and postcard PNGs"));
    return true;
}
} // namespace Bay
