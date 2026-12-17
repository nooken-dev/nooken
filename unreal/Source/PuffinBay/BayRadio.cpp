#include "BayUI.h"
#include "Components/AudioComponent.h"
#include "Engine/Canvas.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"
#include "InputCoreTypes.h"

namespace Bay
{
struct FRadioState
{
    enum Slider
    {
        None,
        Position,
        Volume,
        Scroll
    };
    int Drag = None;
    FBox2D Bounds[4]{};
    double Fraction = 0., Started = 0.;
    FString Displayed;
};

namespace Cove
{
constexpr int Visible = 6;
static const TCHAR* const Stations[] = {TEXT("island"), TEXT("sun"), TEXT("jazz"), TEXT("studio"), TEXT("quiet")};
static const FLinearColor Labels[] = {Dye(TEXT("faebca")), Dye(TEXT("ffdb8b")), Dye(TEXT("e3d8f6")),
                                      Dye(TEXT("b1e7ee")), Dye(TEXT("c8edda"))};

static FString Title(const FIsland& G, const FString& Track, int Field = 0)
{
    const auto& Row = Array(Child(G.Meta, TEXT("tracks")), Track);
    return Row.IsValidIndex(Field) ? Row[Field]->AsString() : FString(TEXT("Cove Radio"));
}

static FString ItemId(const FString& Key, bool Audio)
{
    if (Audio && Key == TEXT("tidepool")) return TEXT("gift_record");
    return (Audio ? FString(TEXT("cove_record_")) : FString(TEXT("cove_art_"))) + Key;
}

static FString Artwork(const FString& Key)
{
    return DataPath(TEXT("audio/art/") + Key + TEXT(".png"));
}

static bool Pending(const FIsland& G, const FString& Id)
{
    for (const auto& Entry : G.JobParams)
        if (Str(Entry.Value, TEXT("radio_item")) == Id) return true;
    return false;
}

static void Collect(FIsland& G, bool Audio)
{
    if (Array(Child(G.Meta, TEXT("tracks")), G.TrackName).IsEmpty()) return;
    const auto Id = ItemId(G.TrackName, Audio);
    if (Pending(G, Id)) return;
    if (G.Item(Id))
    {
        G.Open(TEXT("Inspect"), Id);
        return;
    }
    if (Child(G.Archive, Id))
    {
        G.Open(TEXT("Archive"));
        return;
    }
    if (G.Testing) return;
    const auto Path =
        Audio ? DataPath(G.TrackName == TEXT("tidepool") ? FString(TEXT("audio/tidepool.ogg"))
                                                         : TEXT("audio/songs/") + G.TrackName + TEXT(".ogg"))
              : Artwork(G.TrackName);
    const auto Filename = Title(G, G.TrackName) + (Audio ? TEXT(".ogg") : TEXT(" cover.png"));
    G.Task(TEXT("import"), Json({{TEXT("path"), FPaths::ConvertRelativePathToFull(Path)},
                                 {TEXT("radio_item"), Id},
                                 {TEXT("radio_name"), Filename}}));
}

static FString Start(const FIsland& G)
{
    if (G.Station != TEXT("island")) return FString();
    if (G.Night >= .78) return TEXT("lanterns");
    if (G.Night >= .4) return TEXT("docklights");
    if (G.Editing()) return TEXT("paperboats");
    if (!G.Outside()) return TEXT("tidepool");
    if (G.Weather == TEXT("Snow")) return TEXT("dew");
    if (G.Weather == TEXT("Rain")) return TEXT("fog");
    return TEXT("sprout");
}

static void Volume(FIsland& G, double Gain, bool Release)
{
    const double Level = FMath::Clamp(Gain, 0., 1.);
    G.Settings->SetNumberField(TEXT("music"), Level);
    if (G.Music)
        G.Music->SetVolumeMultiplier(float(Level));
    else if (Release && Level > .0001)
    {
        G.RadioSeek = G.SongTime;
        G.Song();
    }
}

static void Slide(FIsland& G, Point Mouse, bool Released)
{
    auto& State = *G.Radio;
    const auto& B = State.Bounds[State.Drag];
    if (!B.bIsValid)
    {
        State.Drag = FRadioState::None;
        return;
    }
    const auto& Tracks = Array(Child(G.Meta, TEXT("stations")), G.Station);
    const bool Scroll = State.Drag == FRadioState::Scroll;
    const int Extra = FMath::Max(0, Tracks.Num() - Visible);
    const double Axis = Scroll ? (Mouse.Y - B.Min.Y) / FMath::Max(1., B.GetSize().Y)
                               : (Mouse.X - B.Min.X) / FMath::Max(1., B.GetSize().X);
    State.Fraction = FMath::Clamp(Axis, 0., 1.);
    if (Scroll) G.Page = FMath::RoundToInt32(State.Fraction * Extra);
    if (State.Drag == FRadioState::Volume) Volume(G, FMath::RoundToDouble(State.Fraction * 100.) * .01, Released);
    if (!Released) return;
    if (State.Drag == FRadioState::Position && G.SongLength > 0.)
    {
        // Restart the stream once when the thumb is released, never per pixel.
        G.RadioSeek = FMath::Min(G.SongLength * State.Fraction, FMath::Max(0., G.SongLength - .05));
        G.Song();
    }
    State.Drag = FRadioState::None;
    if (!Scroll) G.Save();
}
} // namespace Cove

bool FIsland::RadioQuiet() const
{
    if (DesktopQuiet() || Num(Settings, TEXT("music"), .42) <= .0001) return true;
    const bool Work = Focused >= 0 || !App.IsEmpty() || Panel == TEXT("Pip") || Panel == TEXT("Board") ||
                      Panel == TEXT("Table") || Panel == TEXT("Reader");
    return Work && !Flag(Child(Settings, TEXT("radio_desks")), Corner);
}

void FIsland::RememberRadio()
{
    if (RadioCorner.IsEmpty() || TrackName.IsEmpty()) return;
    auto Tuning = Child(Child(Settings, TEXT("radio_corners")), RadioCorner);
    if (!Tuning) Tuning = Settings;
    Tuning->SetStringField(TEXT("station"), Station);
    Tuning->SetStringField(TEXT("song"), TrackName);
    Tuning->SetNumberField(TEXT("song_at"), SongTime);
}

void FIsland::TuneRadio()
{
    const Obj Corners = Child(Settings, TEXT("radio_corners"));
    const auto Next = Child(Corners, Corner);
    const bool Shared = !RadioCorner.IsEmpty() && !Child(Corners, RadioCorner) && !Next;
    RememberRadio();
    RadioCorner = Corner;
    if (Shared) return;
    if (!Settings->HasField(TEXT("music"))) Settings->SetNumberField(TEXT("music"), .42);
    const auto Source = Next ? Next : Settings;
    Station = Str(Source, TEXT("station"), TEXT("island"));
    if (Array(Child(Meta, TEXT("stations")), Station).IsEmpty()) Station = TEXT("island");
    const auto& Tracks = Array(Child(Meta, TEXT("stations")), Station);
    TrackName = Str(Source, TEXT("song"));
    if (Tracks.ContainsByPredicate([this](const auto& V) { return V->AsString() == TrackName; }))
        RadioSeek = FMath::Clamp(Num(Source, TEXT("song_at")), 0., 3600.);
    else
        TrackName = Cove::Start(*this);
    Song();
}

bool FIsland::RadioInput()
{
    if (Panel != TEXT("Radio"))
    {
        if (Radio) Radio.Reset();
        return false;
    }
    if (Entry || Focused >= 0) return false;
    const auto Press = [this](const FKey& K) { return PC->WasInputKeyJustPressed(K); };
    if (Radio && Radio->Drag != FRadioState::None)
    {
        float X = 0, Y = 0;
        if (PC->GetMousePosition(X, Y)) Mouse = Point(X, Y);
        Cove::Slide(*this, Mouse, !PC->IsInputKeyDown(EKeys::LeftMouseButton));
        return true;
    }
    if (PC->IsInputKeyDown(EKeys::LeftControl) || PC->IsInputKeyDown(EKeys::RightControl) ||
        PC->IsInputKeyDown(EKeys::LeftShift) || PC->IsInputKeyDown(EKeys::RightShift) ||
        PC->IsInputKeyDown(EKeys::LeftAlt) || PC->IsInputKeyDown(EKeys::RightAlt))
        return false;
    if (Press(EKeys::SpaceBar))
        Action(TEXT("toggle:paused"));
    else if (Press(EKeys::Left))
        Action(TEXT("previousSong"));
    else if (Press(EKeys::Right))
        Action(TEXT("nextSong"));
    else
        return false;
    return true;
}

bool FIsland::RadioAction(const FString& Name, const FString& Value)
{
    const bool Toggle = Name == TEXT("toggle") && Value == TEXT("paused");
    const bool Select =
        Name == TEXT("station") || Name == TEXT("song") || Name == TEXT("nextSong") || Name == TEXT("previousSong");
    if (!Toggle && !Select && Name != TEXT("radio")) return false;
    if (Toggle || Select)
    {
        const bool Muted = Num(Settings, TEXT("music"), .42) <= .0001;
        const bool Pause = Toggle && !Flag(Settings, TEXT("paused")) && !Muted;
        if (Name == TEXT("station"))
        {
            if (Station == Value || Array(Child(Meta, TEXT("stations")), Value).IsEmpty()) return true;
            Station = Value;
            TrackName = Cove::Start(*this);
            Audio(TEXT("foley/dial"), Num(Settings, TEXT("effects"), 1.) * .55);
        }
        if (Name == TEXT("song"))
        {
            if (!Array(Child(Meta, TEXT("stations")), Station).ContainsByPredicate([&](const auto& V) {
                    return V->AsString() == Value;
                }))
                return true;
            TrackName = Value;
        }
        if (Muted) Cove::Volume(*this, .42, false);
        Settings->SetBoolField(TEXT("paused"), Pause);
        if (Select)
            Song(Name == TEXT("nextSong") ? 1 : Name == TEXT("previousSong") ? -1 : 0);
        else if (Music)
            Music->SetPaused(Pause || RadioQuiet());
        else if (!Pause)
        {
            RadioSeek = SongTime;
            Song();
        }
        Save();
        return true;
    }
    if (Value == TEXT("record") || Value == TEXT("art"))
    {
        Cove::Collect(*this, Value == TEXT("record"));
        return true;
    }
    if (Value == TEXT("place"))
    {
        Open(TEXT("Build"), TEXT("tuner"));
        return true;
    }
    if (Value == TEXT("personal"))
    {
        RememberRadio();
        auto Corners = Copy(Child(Settings, TEXT("radio_corners")));
        if (Child(Corners, Corner))
        {
            Corners->RemoveField(Corner);
            Settings->SetObjectField(TEXT("radio_corners"), Corners);
            RadioCorner.Reset();
            TuneRadio();
        }
        else
        {
            Corners->SetObjectField(Corner, Json());
            Settings->SetObjectField(TEXT("radio_corners"), Corners);
        }
        Save();
        return true;
    }
    if (Value == TEXT("work"))
    {
        auto Desks = Copy(Child(Settings, TEXT("radio_desks")));
        Desks->SetBoolField(Corner, !Flag(Desks, Corner));
        Settings->SetObjectField(TEXT("radio_desks"), Desks);
        Save();
        return true;
    }
    if (Radio && Panel == TEXT("Radio"))
    {
        Radio->Drag = Value == TEXT("seek")     ? FRadioState::Position
                      : Value == TEXT("volume") ? FRadioState::Volume
                                                : FRadioState::Scroll;
        Cove::Slide(*this, Mouse, false);
    }
    return true;
}

namespace Cove
{
using namespace Tone;

static FString Time(double Seconds)
{
    const int T = FMath::Max(0, int(Seconds));
    return FString::Printf(TEXT("%d:%02d"), T / 60, T % 60);
}

static void Slider(Painter& D, int Index, const FString& Command, double X, double Y, double W, double Fraction)
{
    auto& State = *D.G.Radio;
    const bool Hot = D.Hit(X - 6, Y - 15, W + 12, 30, Command);
    State.Bounds[Index] = FBox2D(Point(X + 9.5, Y - 15) * D.Scale, Point(X + W - 9.5, Y + 15) * D.Scale);
    const double Fill = 9.5 + FMath::Clamp(Fraction, 0., 1.) * (W - 19.);
    D.Box(X, Y - 3, W, 6, Dye(TEXT("4f807a")), 3);
    if (Fill > 0.) D.Box(X, Y - 3, Fill, 6, Sun, 3);
    const double R = Hot || State.Drag == Index ? 11. : 9.5;
    D.Box(X + Fill - R, Y - R, R * 2, R * 2, Paper, 12);
    D.Box(X + Fill - R + 2, Y - R + 2, R * 2 - 4, R * 2 - 4, Sun, 10);
}

static void ButtonAt(Painter& D, double X, double Y, double W, const FString& Label, const FString& Command,
                     const FString& Icon, FLinearColor Bg = Fog, FLinearColor Fg = Pine, double H = 47.,
                     double Size = 17.)
{
    const bool Hot = D.Hit(X, Y, W, H, Command);
    D.Box(X, Y, W, H, Hot ? Sun : Bg, 17);
    D.Glyph(Icon, X + (H < 46 ? 6 : 13), Y + H * .5 - 12, 24, Hot ? Dark : Fg);
    D.Label(Label, X + W * .5 + 13, Y + H * .5, Size, Hot ? Dark : Fg, true, W - 45.);
}

static void Sleeve(Painter& D, double X, double Y, const FString& Track, int StationIndex)
{
    const Point Center(X + 222, Y + 138);
    auto Disc = [&](double R, FLinearColor Color) { D.Box(Center.X - R, Center.Y - R, R * 2, R * 2, Color, 126); };
    static const auto Vinyl = Dye(TEXT("131e28")), Groove = Dye(TEXT("324651"));
    D.Box(Center.X - 126, Center.Y - 120, 252, 252, Dye(TEXT("09161744")), 126);
    Disc(126, Vinyl);
    for (int R = 123; R >= 63; R -= 4)
    {
        Disc(R, Groove);
        Disc(R - (R % 3 ? 1.4 : 2.2), Vinyl);
    }
    Disc(61, Labels[StationIndex]);
    Disc(57, Dye(TEXT("a28f6c")));
    Disc(55, Labels[StationIndex]);
    for (int I = 0; I < 6; ++I)
    {
        const double Phase = D.G.SongTime * .92 + I * UE_DOUBLE_PI / 3.;
        Point A = Center + Rotate(Point(52, 0), Phase);
        for (int J = 1; J <= 8; ++J)
        {
            const Point B = Center + Rotate(Point(52, 0), Phase + J * .05875);
            if (B.X > X + 260) D.Canvas->K2_DrawLine(A * D.Scale, B * D.Scale, 2. * D.Scale, Dark);
            A = B;
        }
    }
    const double Shift = 27. * FMath::Pow(1. - FMath::Clamp((D.G.Elapsed - D.G.Radio->Started) / .34, 0., 1.), 3.);
    const Point At(X + 10. + Shift, Y + 7.);
    D.Shadow(At.X, At.Y + 2, 264, 264, 14, 5);
    D.Box(At.X, At.Y + 2, 264, 263, Dye(TEXT("121921")), 14);
    auto* Cover = D.G.Picture(Artwork(Track));
    if (!Cover)
    {
        D.Badge(TEXT("art/") + Track, At.X, At.Y, 262);
        return;
    }
    // A rounded textured fan preserves detail in the jacket at high DPI.
    // The smaller playlist thumbnails share the original interface atlas.
    static const TArray<Point> Edge = []() {
        TArray<Point> Points;
        const Point Corners[] = {{13, 13}, {249, 13}, {249, 249}, {13, 249}};
        for (int C = 0; C < 4; ++C)
            for (int I = 0; I <= 8; ++I)
                Points.Add(Corners[C] + Rotate(Point(-13, 0), (C + I / 8.) * UE_DOUBLE_HALF_PI));
        return Points;
    }();
    TArray<FCanvasUVTri> Jacket;
    Jacket.SetNum(Edge.Num());
    for (int I = 0; I < Edge.Num(); ++I)
    {
        const Point A = Edge[I], B = Edge[(I + 1) % Edge.Num()];
        auto& Tri = Jacket[I];
        Tri.V0_Pos = (At + Point(131, 131)) * D.Scale;
        Tri.V1_Pos = (At + A) * D.Scale;
        Tri.V2_Pos = (At + B) * D.Scale;
        Tri.V0_UV = Point(.5, .5);
        Tri.V1_UV = A / 262.;
        Tri.V2_UV = B / 262.;
        Tri.V0_Color = Tri.V1_Color = Tri.V2_Color = FLinearColor::White;
    }
    D.Canvas->K2_DrawTriangle(Cover, MoveTemp(Jacket));
}
} // namespace Cove

void FIsland::DrawRadio(Painter& D)
{
    using namespace Tone;
    if (!Radio) Radio = MakeShared<FRadioState>();
    const double L = (D.W - 934.) * .5, T = (D.H - 766.) * .5;
    const Obj Names = Child(Meta, TEXT("stationNames"));
    const List& Tracks = Array(Child(Meta, TEXT("stations")), Station);
    if (Tracks.IsEmpty()) return;
    const auto Track = TrackName.IsEmpty() ? Tracks[0]->AsString() : TrackName;
    if (Radio->Displayed != Track)
    {
        Radio->Started = Radio->Displayed.IsEmpty() ? Elapsed - .34 : Elapsed;
        Radio->Displayed = Track;
        const int Index = Tracks.IndexOfByPredicate([&](const auto& V) { return V->AsString() == Track; });
        if (Index < Page || Index >= Page + Cove::Visible) Page = Index - Cove::Visible + 1;
    }
    D.Hit(0, 0, D.W, D.H, TEXT("back"));
    D.Hit(L, T, 934, 766, TEXT("block"));
    D.Box(0, 0, D.W, D.H, FLinearColor(.01f, .04f, .05f, .33f));
    D.Shadow(L, T, 934, 766, 36, 12);
    D.Box(L, T, 934, 766, Paper, 36);
    D.Icon(TEXT("tuner"), 0, L + 30, T + 21, 58);
    D.Label(TEXT("Cove Radio"), L + 106, T + 50, 30, Dark);
    const bool Paused = Flag(Settings, TEXT("paused"));
    const double Level = Num(Settings, TEXT("music"), .42);
    const bool Silent = Paused || Level <= .0001;
    D.KeyCap(TEXT("Space"), L + 603, T + 37, 62, 27, Fog);
    D.Label(Silent ? TEXT("Play") : TEXT("Pause"), L + 677, T + 50, 16, Soft);
    D.Box(L + 733, T + 37, 57, 27, Fog, 9);
    D.Glyph(TEXT("left"), L + 739, T + 41, 18, Ink);
    D.Glyph(TEXT("right"), L + 765, T + 41, 18, Ink);
    D.Label(TEXT("Skip"), L + 801, T + 50, 16, Soft);
    D.Round(TEXT("close"), TEXT("back"), L + 866, T + 28, 43, Fog, Ink);
    D.Tip(TEXT("Back    Esc"), L + 866, T + 28, 43, 43);
    int Pick = 0;
    for (int I = 0; I < 5; ++I)
    {
        const FString Key = Cove::Stations[I];
        const bool On = Key == Station;
        if (On) Pick = I;
        const double X = L + 25 + I * 178.4;
        const bool Hot = D.Hit(X, T + 92, 170.4, 44, TEXT("station:") + Key);
        D.Box(X, T + 92, 170.4, 44, On ? Hot ? Teal : Pine : Hot ? Sea : Fog, 16);
        D.Label(Str(Names, Key), X + 85, T + 114, 18, On ? White : Pine, true, 155);
    }
    D.Box(L + 25, T + 149, 416, 531, Dark, 23);
    Cove::Sleeve(D, L + 55, T + 165, Track, Pick);
    D.Label(Cove::Title(*this, Track), L + 233, T + 465, 25, White, true, 383);
    const FString Status = Paused      ? TEXT("Paused")
                           : Silent    ? TEXT("Muted")
                           : RadioHeld ? TEXT("Listening to media")
                           : Music     ? TEXT("Playing")
                                       : TEXT("Tuning\u2026");
    D.Label(Status + TEXT("   \u00b7   ") + Str(Names, Station), L + 233, T + 500, 17, Dye(TEXT("a2e3d2")), true, 393);
    const double At = Radio->Drag == FRadioState::Position ? SongLength * Radio->Fraction : SongTime;
    D.Label(Cove::Time(At), L + 59, T + 540, 16, White, true, 39);
    D.Label(Cove::Time(SongLength), L + 406, T + 540, 16, White, true, 39);
    Cove::Slider(D, FRadioState::Position, SongLength > 0. ? TEXT("radio:seek") : TEXT("block"), L + 86, T + 540, 294,
                 SongLength > 0. ? At / SongLength : 0.);
    const FLinearColor GhostButton(1, 1, 1, .1f);
    D.Round(TEXT("previous"), TEXT("previousSong"), L + 136, T + 566, 46, GhostButton, White);
    D.Round(Silent ? TEXT("play") : TEXT("pause"), TEXT("toggle:paused"), L + 203, T + 560, 59, Teal, White);
    D.Round(TEXT("next"), TEXT("nextSong"), L + 283, T + 566, 46, GhostButton, White);
    D.Tip(TEXT("Previous track"), L + 136, T + 566, 46, 46);
    D.Tip(Silent ? TEXT("Play Cove Radio") : TEXT("Pause Cove Radio"), L + 203, T + 560, 59, 59);
    D.Tip(TEXT("Next track"), L + 283, T + 566, 46, 46);
    D.Glyph(Level > 0. ? TEXT("volume") : TEXT("mute"), L + 84, T + 636, 24, White);
    Cove::Slider(D, FRadioState::Volume, TEXT("radio:volume"), L + 120, T + 648, 207, Level);
    D.Label(FString::Printf(TEXT("%d%%"), FMath::RoundToInt32(Level * 100.)), L + 364, T + 648, 16, White, true, 43);
    D.Tip(TEXT("Radio volume"), L + 114, T + 633, 219, 30);

    D.Box(L + 455, T + 149, 454, 531, White, 23);
    D.Label(TEXT("Track list"), L + 481, T + 177, 22, Dark);
    D.Label(TEXT("Choose a song to play"), L + 725, T + 176, 15, Soft, false, 166, false);
    const int Extra = FMath::Max(0, Tracks.Num() - Cove::Visible);
    Page = FMath::Clamp(Page, 0, Extra);
    if (Extra)
    {
        const double H = 415. * Cove::Visible / Tracks.Num();
        D.Hit(L + 885, T + 200, 20, 415, TEXT("radio:scroll"));
        D.Box(L + 892, T + 200, 6, 415, Fog, 3);
        D.Box(L + 892, T + 200 + (415. - H) * Page / Extra, 6, H, Dye(TEXT("9bc6b6")), 3);
        Radio->Bounds[FRadioState::Scroll] =
            FBox2D(Point(L + 885, T + 200 + H * .5) * D.Scale, Point(L + 905, T + 615 - H * .5) * D.Scale);
    }
    for (int I = 0; I < Cove::Visible && Page + I < Tracks.Num(); ++I)
    {
        const auto Key = Tracks[Page + I]->AsString();
        const bool Active = Key == Track;
        const double Y = T + 200 + I * 70.;
        const bool Hot = D.Hit(L + 466, Y, 419, 67, TEXT("song:") + Key);
        if (Hot || Active) D.Box(L + 466, Y, 419, 67, Hot ? Tone::Sun : Mint, 15);
        D.Badge(TEXT("art/") + Key, L + 473, Y + 7, 53);
        D.Label(Cove::Title(*this, Key), L + 538, Y + 22, 19, Ink, false, 290);
        D.Label(Cove::Title(*this, Key, 1), L + 538, Y + 46, 16, Soft, false, 307, false);
        if (Active) D.Glyph(TEXT("note"), L + 842, Y + 21, 24);
    }
    for (int I = 0; I < 2; ++I)
    {
        const auto IdKey = Cove::ItemId(Track, I == 0);
        const bool Found = Item(IdKey) || Child(Archive, IdKey);
        const bool WaitingForItem = Cove::Pending(*this, IdKey);
        const FString Label = WaitingForItem ? TEXT("Preparing\u2026")
                              : Found        ? I ? TEXT("Find cover") : TEXT("Find record")
                                     : I ? TEXT("Print cover")
                                             : TEXT("Take record");
        Cove::ButtonAt(D, L + 466 + 219 * I, T + 623, 213, Label, I ? TEXT("radio:art") : TEXT("radio:record"),
                       I ? TEXT("camera") : TEXT("note"), Fog, Pine, 45, 16);
    }
    const bool Own = Child(Child(Settings, TEXT("radio_corners")), Corner).IsValid();
    const bool Work = Flag(Child(Settings, TEXT("radio_desks")), Corner);
    D.Icon(TEXT("computer"), 1, L + 25, T + 692, 52);
    D.Label(Str(Child(Projects, Corner), TEXT("name"), Corner), L + 89, T + 706, 18, Ink, false, 293);
    D.Label(Own ? TEXT("Own station and listening position") : TEXT("Playing the shared island station"), L + 89,
            T + 731, 16, Soft, false, 293, false);
    Cove::ButtonAt(D, L + 396, T + 695, 162, TEXT("Own station"), TEXT("radio:personal"),
                   Own ? TEXT("check") : TEXT("minus"), Own ? Mint : Fog);
    Cove::ButtonAt(D, L + 570, T + 695, 167, TEXT("Play at work"), TEXT("radio:work"),
                   Work ? TEXT("check") : TEXT("minus"), Work ? Mint : Fog);
    Cove::ButtonAt(D, L + 749, T + 695, 160, TEXT("Place radio"), TEXT("radio:place"), TEXT("plus"), Pine, White);
    D.Tip(Own ? TEXT("Return to the shared station and song")
              : TEXT("Remember the station and position in this corner"),
          L + 396, T + 695, 162, 47);
    D.Tip(TEXT("Keep the radio playing in work apps. Videos take priority."), L + 570, T + 695, 167, 47);
}

bool FIsland::VerifyRadio()
{
    if (!Testing) return false;
    auto Missing = [this](const TCHAR* Why) {
        Message = Why;
        return false;
    };
    const auto Before = Settings;
    Settings = Copy(Before);
    const FString Previous = Corner;
    const FString OriginalTrack = TrackName, OriginalStation = Station;
    Settings->SetObjectField(TEXT("radio_corners"), Json());
    Settings->SetObjectField(TEXT("radio_desks"), Json());
    Open(TEXT(""));
    Open(TEXT("Radio"));
    TuneRadio();
    Action(TEXT("station:sun"));
    Action(TEXT("song:sprout"));
    Action(TEXT("nextSong"));
    if (TrackName != TEXT("cove")) return Missing(TEXT("Next track"));
    Action(TEXT("previousSong"));
    if (TrackName != TEXT("sprout")) return Missing(TEXT("Previous track"));
    Action(TEXT("toggle:paused"));
    if (!Flag(Settings, TEXT("paused"))) return Missing(TEXT("Pause"));
    Cove::Volume(*this, 0., true);
    Action(TEXT("toggle:paused"));
    if (Flag(Settings, TEXT("paused")) || Num(Settings, TEXT("music")) <= 0.) return Missing(TEXT("Unmute and play"));
    SongTime = 25.;
    Action(TEXT("radio:personal"));
    Action(TEXT("station:jazz"));
    SongTime = 18.;
    Action(TEXT("radio:work"));
    if (!Flag(Child(Settings, TEXT("radio_desks")), Corner)) return Missing(TEXT("Work playback preference"));
    Corner = Previous == TEXT("studio") ? TEXT("paper") : TEXT("studio");
    TuneRadio();
    if (Station != TEXT("sun") || TrackName != TEXT("sprout") || SongTime != 25.)
        return Missing(TEXT("Shared playhead"));
    Corner = Previous;
    TuneRadio();
    if (Station != TEXT("jazz") || TrackName != TEXT("docklights") || SongTime != 18.)
        return Missing(TEXT("Personal playhead"));
    Action(TEXT("radio:personal"));
    if (Station != TEXT("sun") || TrackName != TEXT("sprout")) return Missing(TEXT("Rejoin the shared station"));
    for (const auto& It : Child(Meta, TEXT("tracks"))->Values)
        if (!InterfaceTiles.Contains(TEXT("art/") + FString(It.Key)) ||
            IFileManager::Get().FileSize(*Cove::Artwork(FString(It.Key))) <= 0)
            return Missing(TEXT("Album art"));
    Action(TEXT("song:tidepool"));
    Action(TEXT("radio:record"));
    if (Panel != TEXT("Inspect") || Selected != TEXT("gift_record")) return Missing(TEXT("Find existing pressing"));
    Open(TEXT(""));
    Settings = Before;
    RadioCorner.Reset();
    TrackName = OriginalTrack;
    Station = OriginalStation;
    SongTime = SongLength = RadioSeek = 0.;
    Save();
    UE_LOG(LogTemp, Display, TEXT("Checked radio stations, controls, album art and independent playheads"));
    return true;
}
} // namespace Bay
