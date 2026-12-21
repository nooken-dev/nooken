#include "BayUI.h"
#include "Engine/Canvas.h"
#include "Engine/Texture2D.h"
#include "RHI.h"

namespace Bay
{
namespace Watch
{
static const FLinearColor Bands[] = {Dye(TEXT("17b49f")), Dye(TEXT("ff7957")), Dye(TEXT("9580e7")),
                                     Dye(TEXT("435974"))};
static const TCHAR* const Straps[] = {TEXT("Lagoon"), TEXT("Mandarin"), TEXT("Blueberry"), TEXT("Graphite")};
static const FLinearColor Ink[] = {Dye(TEXT("ff8c72")), Dye(TEXT("5ce5bc")), Dye(TEXT("ffd26c"))};
static const TCHAR* const Titles[] = {TEXT("CPU"), TEXT("Memory"), TEXT("Disk free")};
static const TCHAR* const ShortNames[] = {TEXT("CPU"), TEXT("RAM"), TEXT("FREE")};
static const FLinearColor Screen = Dye(TEXT("0e272f")), Light = Dye(TEXT("fff9eb")), Soft = Dye(TEXT("adc9c6"));

static int Band(const Obj& Settings)
{
    return FMath::Clamp(int(Num(Settings, TEXT("watch_band"))), 0, 3);
}

static FString Capacity(double Bytes)
{
    if (Bytes < 0.) return TEXT("\u2014");
    static constexpr const TCHAR* Units[] = {TEXT("B"),   TEXT("KiB"), TEXT("MiB"),
                                             TEXT("GiB"), TEXT("TiB"), TEXT("PiB")};
    int Unit = 0;
    while (Bytes >= 1024. && Unit < 5)
    {
        Bytes /= 1024.;
        ++Unit;
    }
    if (Unit && Bytes < 100.) return FString::Printf(TEXT("%.1f %s"), Bytes, Units[Unit]);
    return FString::Printf(TEXT("%.0f %s"), Bytes, Units[Unit]);
}

static FString Value(const FIsland& Game, int Metric)
{
    const double Level = Game.Wrist.Levels[Metric];
    if (Level < 0.) return TEXT("\u2014");
    if (Metric == 2) return Capacity(Num(Game.Vitals, TEXT("disk_available_bytes")));
    return FString::Printf(TEXT("%d%%"), FMath::RoundToInt32(Level * 100.));
}

static FString Detail(const FIsland& Game, int Metric)
{
    if (Game.Wrist.Levels[Metric] < 0.) return Game.Wrist.Serial < 2 ? TEXT("Measuring\u2026") : TEXT("Unavailable");
    if (Metric == 0)
    {
        const int Count = int(Num(Game.Vitals, TEXT("logical_cpus")));
        return Count > 0 ? FString::Printf(TEXT("%d logical CPUs"), Count) : FString(TEXT("System activity"));
    }
    if (Metric == 1)
    {
        const double Total = Num(Game.Vitals, TEXT("memory_total_bytes"));
        return Capacity(Total - Num(Game.Vitals, TEXT("memory_available_bytes"))) + TEXT(" of ") + Capacity(Total) +
               TEXT(" used");
    }
    return FString::Printf(TEXT("%d%% of %s free"), FMath::RoundToInt32(100. * Game.Wrist.Levels.Z),
                           *Capacity(Num(Game.Vitals, TEXT("disk_total_bytes"))));
}
} // namespace Watch

bool FIsland::ReadWatch(const Obj& Packet, double Seconds)
{
    const int Current = FMath::Max(0, int(Num(Packet, TEXT("serial"))));
    if (Current == Wrist.Serial) return false;
    if (Current < Wrist.Serial || (!Wrist.History.IsEmpty() && Seconds - Wrist.History.Last().Seconds >= 3.))
        Wrist.History.Reset();
    Wrist.Serial = Current;
    Vitals = Current ? Packet : nullptr;
    const double Cpu = Num(Vitals, TEXT("cpu_percent"), -1.);
    auto Space = [this](const TCHAR* AvailableKey, const TCHAR* TotalKey, bool Used) {
        const double Available = Num(Vitals, AvailableKey, -1.), Total = Num(Vitals, TotalKey);
        if (Total > 0. && Available >= 0. && Available <= Total)
            return Used ? 1. - Available / Total : Available / Total;
        return -1.;
    };
    const FVector Levels(Cpu >= 0. && Cpu <= 100. ? Cpu * .01 : -1.,
                         Space(TEXT("memory_available_bytes"), TEXT("memory_total_bytes"), true),
                         Space(TEXT("disk_available_bytes"), TEXT("disk_total_bytes"), false));
    Wrist.Dirty |= Levels != Wrist.Levels;
    Wrist.Levels = Levels;
    if (Current)
    {
        while (!Wrist.History.IsEmpty() && (Wrist.History[0].Seconds < Seconds - 60. || Wrist.History.Num() >= 61))
            Wrist.History.RemoveAt(0, 1, EAllowShrinking::No);
        Wrist.History.Add({Seconds, Levels});
    }
    return true;
}

void FIsland::PollWatch()
{
    if (Focused < 0) Wrist.Dock = false;
    const bool Preview = Panel == TEXT("Watch") || Wrist.Dock;
    if (!Preview)
    {
        Wrist.Metric = 0;
        Wrist.Preview = -1;
    }
    if (Preview || Flag(Settings, TEXT("watch")))
    {
        if (!Testing && (!Watching || Elapsed >= NextVital))
        {
            // Only the bridge's worker reads system counters. Repeated snapshots
            // leave both the history and the shared gauge texture untouched.
            if (ReadWatch(Native.Request(TEXT("watch")), Elapsed) && Flag(Settings, TEXT("watch"))) WatchDial();
            Watching = true;
            NextVital = Elapsed + .2;
        }
    }
    else
    {
        if (Watching && !Testing) Native.Request(TEXT("stop_watch"));
        Watching = false;
        if (Wrist.Serial) ReadWatch(nullptr, Elapsed);
    }
}

bool FIsland::WearAction(const FString& Name, const FString& Value)
{
    const bool Toggle = Name == TEXT("toggle");
    if (Name != TEXT("wear") && !(Toggle && (Value == TEXT("watch") || Value == TEXT("visor")))) return false;
    if (Value == TEXT("visor") || Value == TEXT("visorOn") || Value == TEXT("visorOff"))
    {
        const bool Wearing = Flag(Settings, TEXT("visor"));
        const bool Enable = Toggle ? !Wearing : Value == TEXT("visorOn");
        if (Enable == Wearing) return true;
        if (!Enable && (Panel == TEXT("Arrange") || SpatialFocus >= 0)) Open(TEXT(""));
        Settings->SetBoolField(TEXT("visor"), Enable);
        if (!People.IsEmpty()) Animate(People[0], People[0].Action, 0.);
        UpdateMonitors();
        if (!Testing) Audio(TEXT("foley/switch"), .5 * Num(Settings, TEXT("effects"), 1.));
        Toast(Enable ? (BoundSlots.IsEmpty() ? TEXT("Headset on   \u00b7   Choose an app or window")
                                             : TEXT("Headset on   \u00b7   Drag a screen to move it"))
                     : TEXT("Headset off"));
        Save();
        if (Enable && Toggle && Panel.IsEmpty() && Focused < 0 && BoundSlots.IsEmpty() && !Testing)
            Action(TEXT("launcher:vr"));
        return true;
    }
    if (Value == TEXT("dock") || Value == TEXT("dismiss"))
    {
        if (Value == TEXT("dock"))
            Wrist.Dock = !Wrist.Dock && Focused >= 0;
        else if (Wrist.Dock)
            Wrist.Dock = false;
        else if (Panel == TEXT("Watch"))
            Back();
        Buttons.Reset();
        PollWatch();
        return true;
    }
    if (Value.StartsWith(TEXT("metric:")))
    {
        Wrist.Metric = FMath::Clamp(FCString::Atoi(*Value.Mid(7)), 0, 2);
        return true;
    }
    const bool Worn = Flag(Settings, TEXT("watch"));
    const bool ChangeBand = Value.StartsWith(TEXT("band:"));
    if (ChangeBand)
    {
        Wrist.Preview = FMath::Clamp(FCString::Atoi(*Value.Mid(5)), 0, 3);
        if (!Worn) return true;
    }
    else if (Value != TEXT("equip") && Value != TEXT("watch"))
        return true;
    const int Strap = Wrist.Preview < 0 ? Watch::Band(Settings) : Wrist.Preview;
    const bool PutOn = ChangeBand || !Worn;
    Settings->SetBoolField(TEXT("watch"), PutOn);
    Settings->SetNumberField(TEXT("watch_band"), Strap);
    if (!People.IsEmpty())
    {
        if (PutOn)
            for (const auto& Body : People[0].Parts)
                if (Body.Name == TEXT("PuffinWatch")) RefreshWrist(Body.Node);
        Animate(People[0], People[0].Action, 0.);
    }
    if (!ChangeBand && !Testing) Audio(TEXT("foley/switch"), .5 * Num(Settings, TEXT("effects"), 1.));
    Save();
    if (Value == TEXT("equip"))
        Action(TEXT("wear:dismiss"));
    else
        PollWatch();
    return true;
}

FLinearColor FIsland::VisorFinish(int Tag, FVector P)
{
    switch (Tag)
    {
    case 1:
        return {.012f, .027f, .041f};
    case 2:
        return {.88f, .828f, .71f};
    case 3:
        return {.049f, .33f, .31f};
    case 4:
        return {.95f, .49f, .092f};
    case 5:
        return {.14f, .85f, .64f};
    default:
        break;
    }
    // Bake the broad reflected sky band into the existing opaque vertex pass.
    const double Y = (P.Z - .319) * 9., Angle = FMath::Atan2(P.Y, -P.X);
    const double Slope = Y + .2 * FMath::Cos(Angle * 4.);
    const double Shine = FMath::SmoothStep(.1, .36, Slope) * (1. - FMath::SmoothStep(.5, 1.1, Slope));
    const double Glint =
        (1. - FMath::SmoothStep(.01, .13, FMath::Abs(Slope - .38))) * FMath::SmoothStep(.25, .57, FMath::Abs(Angle));
    const FLinearColor Base = FMath::Lerp(FLinearColor(.011f, .012f, .035f), FLinearColor(.022f, .063f, .096f),
                                          float(FMath::SmoothStep(-.55, .9, Y)));
    return Base + FLinearColor(.025f, .061f, .119f, 0) * float(Shine) +
           FLinearColor(.14f, .28f, .29f, 0) * float(Glint);
}

void FIsland::RefreshWrist(Mesh* Body)
{
    if (!Body || !Display) return;
    auto* Source = Body->GetProcMeshSection(0);
    if (!Source) return;
    FProcMeshSection Band = *Source;
    const FLinearColor Strap = Watch::Bands[Watch::Band(Settings)];
    const FLinearColor Finish[] = {Strap,
                                   FMath::Lerp(Strap, FLinearColor::White, .3f),
                                   {.93f, .9f, .72f},
                                   {.99f, .48f, .083f},
                                   {.009f, .043f, .056f},
                                   {.008f, .023f, .032f}};
    for (auto& Vertex : Band.ProcVertexBuffer)
        Vertex.Color = Finish[FMath::Clamp(FMath::RoundToInt32(Vertex.UV0.X), 0, 5)].ToFColor(false);
    // UV2.x in the source tags individual finishes. Isolate the glass once
    // so changing meters updates a small texture without replacing geometry.
    if (Body->GetNumSections() == 1 && WatchDial())
    {
        FProcMeshSection Glass;
        Glass.SectionLocalBox = Source->SectionLocalBox;
        Glass.ProcVertexBuffer = Source->ProcVertexBuffer;
        Band.ProcIndexBuffer.Reset();
        for (int I = 0; I + 2 < Source->ProcIndexBuffer.Num(); I += 3)
        {
            const auto& V = Source->ProcVertexBuffer[Source->ProcIndexBuffer[I]];
            auto& Target = V.UV0.X >= 4.5 ? Glass : Band;
            Target.ProcIndexBuffer.Append(Source->ProcIndexBuffer.GetData() + I, 3);
        }
        for (auto& V : Glass.ProcVertexBuffer)
            V.UV0 = Point(.5 - V.Position.X / 5.68, .5 - V.Position.Z / 5.41);
        if (!Glass.ProcIndexBuffer.IsEmpty())
        {
            Body->SetProcMeshSection(1, Glass);
            auto* Instance = UMaterialInstanceDynamic::Create(Display, Body);
            Instance->SetTextureParameterValue(TEXT("Picture"), Wrist.Dial);
            Body->SetMaterial(1, Instance);
        }
    }
    Body->SetProcMeshSection(0, Band);
}

UTexture2D* FIsland::WatchDial()
{
    if (Wrist.Dial && !Wrist.Dirty) return Wrist.Dial;
    // Rasterize one dial for the wrist, clock, dock and face. Precompute the
    // polar geometry once. A new sample changes only the three arc lengths.
    constexpr int Side = 256;
    constexpr float Radius = 112.f;
    struct Pixel
    {
        int Offset, Ring;
        float Turn, Edge;
    };
    static const TArray<Pixel> Mask = []() {
        TArray<Pixel> Result;
        for (int Y = 0; Y < Side; ++Y)
            for (int X = 0; X < Side; ++X)
            {
                const float Dx = X + .5f - Side / 2, Dy = Y + .5f - Side / 2;
                const float R = FMath::Sqrt(Dx * Dx + Dy * Dy);
                for (int Ring = 0; Ring < 3; ++Ring)
                {
                    const float Edge = R - Radius * (1.f - Ring * .229f);
                    if (FMath::Abs(Edge) > Radius * .0795f + 1) continue;
                    const float Angle = FMath::Atan2(Dx, -Dy) / (2.f * UE_PI);
                    Result.Add({Y * Side + X, Ring, Angle < 0 ? Angle + 1.f : Angle, Edge});
                    break;
                }
            }
        return Result;
    }();
    static const FColor Bright[] = {Watch::Ink[0].ToFColor(true), Watch::Ink[1].ToFColor(true),
                                    Watch::Ink[2].ToFColor(true)};
    static const FColor Track[] = {FColor(59, 64, 65), FColor(30, 80, 78), FColor(59, 76, 64)};
    FColor Dark = Watch::Screen.ToFColor(true);
    Dark.A = 0;
    auto* Data = static_cast<FColor*>(FMemory::Malloc(Side * Side * sizeof(FColor)));
    for (int I = 0; I < Side * Side; ++I)
        Data[I] = Dark;
    constexpr float HalfWidth = Radius * .0795f;
    for (const auto& P : Mask)
    {
        FColor& C = Data[P.Offset];
        C = Track[P.Ring];
        const float Value = float(Wrist.Levels[P.Ring]);
        if (Value >= 0.)
        {
            const float Delta = FMath::Max(0.f, FMath::Min(1.f - P.Turn, P.Turn - Value));
            const float Arc = Delta * Radius * (1.f - P.Ring * .229f) * (2.f * UE_PI);
            if (Arc * Arc + P.Edge * P.Edge <= HalfWidth * HalfWidth) C = Bright[P.Ring];
        }
        C.A = uint8(255.f * FMath::Clamp(HalfWidth + .5f - FMath::Abs(P.Edge), 0.f, 1.f));
    }
    uint8* Bytes = reinterpret_cast<uint8*>(Data);
    if (!Wrist.Dial)
    {
        Wrist.Dial = UTexture2D::CreateTransient(Side, Side, PF_B8G8R8A8, NAME_None,
                                                 TConstArrayView64<uint8>(Bytes, Side * Side * 4));
        FMemory::Free(Data);
        if (!Wrist.Dial) return nullptr;
        Wrist.Dial->AddressX = Wrist.Dial->AddressY = TA_Clamp;
        Wrist.Dial->NeverStream = true;
        Wrist.Dial->SRGB = true;
        Wrist.Dial->UpdateResource();
        Owner->Resources.Add(Wrist.Dial);
    }
    else
    {
        auto* Region = new FUpdateTextureRegion2D(0, 0, 0, 0, Side, Side);
        Wrist.Dial->UpdateTextureRegions(0, 1, Region, Side * 4, 4, Bytes,
                                         [](uint8* Buffer, const FUpdateTextureRegion2D* Regions) {
                                             FMemory::Free(Buffer);
                                             delete Regions;
                                         });
    }
    Wrist.Dirty = false;
    return Wrist.Dial;
}

namespace Watch
{
static void Rings(Painter& D, Point Center, double Radius)
{
    auto* Dial = D.G.WatchDial();
    if (!Dial) return;
    const Point Half = Point(1., 1.) * Radius * (128. / 112.);
    D.Canvas->K2_DrawTexture(Dial, (Center - Half) * D.Scale, Half * 2. * D.Scale, Point(0, 0), Point(1, 1),
                             FLinearColor::White);
    if (Radius > 50.)
        for (int I = 0; I < 3; ++I)
        {
            const double Level = D.G.Wrist.Levels[I];
            if (Level < 0.) continue;
            const Point End = Center + Rotate(Point(0, -Radius * (1. - .229 * I)), Level * 2. * UE_DOUBLE_PI);
            const double Dot = D.G.Wrist.Metric == I ? 5. : 4.;
            D.Box(End.X - Dot * .5, End.Y - Dot * .5, Dot, Dot, Light, 3);
        }
    if (Radius < 28.) return;
    const Point Pulse[] = {{-15, 0}, {-7, 0}, {-3, -9}, {3, 9}, {7, 0}, {15, 0}};
    const double K = Radius / 59.;
    for (int I = 1; I < 6; ++I)
        D.Canvas->K2_DrawLine((Center + Pulse[I - 1] * K) * D.Scale, (Center + Pulse[I] * K) * D.Scale,
                              FMath::Max(1., 3.7 * K * D.Scale), Light);
}

static void Right(Painter& D, const FString& Text, double X, double Y, double Size, FLinearColor Color, double Limit)
{
    const double Width = FMath::Min(Limit, D.Measure(Text, Size));
    D.Label(Text, X - Width, Y, Size, Color, false, Limit);
}
} // namespace Watch

void FIsland::DrawWatchGlance(UCanvas* Canvas, Point Origin, double Scale, int Mode)
{
    Painter D(*this, Canvas, Scale);
    const Point At = Origin / Scale;
    const bool Desk = Mode > 0;
    const double W = Mode == 2 ? 42. : Desk ? 213. : 317., H = Desk ? 40. : 104.;
    const bool Hot = D.Hit(At.X, At.Y, W, H, Desk ? TEXT("wear:dock") : TEXT("open:Watch"));
    if (!Desk)
    {
        D.Shadow(At.X, At.Y, W, H, 31, 6);
        D.Box(At.X, At.Y, W, H, Hot ? Tone::Dark : Dye(TEXT("10363bf5")), 31);
    }
    else
        D.Box(At.X, At.Y, W, H, FLinearColor(1, 1, 1, Hot ? .24f : .11f), 14);
    if (Hot)
        D.Tip(FString::Printf(TEXT("Puffin Watch   \u00b7   CPU %s   RAM %s   Free %s"), *Watch::Value(*this, 0),
                              *Watch::Value(*this, 1), *Watch::Value(*this, 2)),
              At.X, At.Y, W, H);
    Watch::Rings(D, At + (Desk ? Point(21, 20) : Point(48, 52)), Desk ? 13. : 32.);
    if (Mode == 2) return;
    if (!Desk)
    {
        UpdateClock();
        D.Label(ClockText, At.X + 98, At.Y + 29, 30, Watch::Light, false, 86);
        D.Label(DayText, At.X + 189, At.Y + 31, 16, Watch::Soft, false, 113);
        D.Box(At.X + 98, At.Y + 49, 201, 1, FLinearColor(1, 1, 1, .16f));
    }
    for (int I = 0; I < 3; ++I)
    {
        const double X = At.X + (Desk ? 43. + I * 46. : 98. + I * 62.);
        D.Label(Watch::ShortNames[I], X, At.Y + (Desk ? 11 : 63), Desk ? 11 : 13, Watch::Ink[I]);
        D.Label(Watch::Value(*this, I), X, At.Y + (Desk ? 27 : 83),
                Desk     ? 14
                : I == 2 ? 17
                         : 19,
                Watch::Light, false,
                I == 2 ? W - (X - At.X) - 9
                : Desk ? 44
                       : 61);
    }
}

namespace Watch
{
static FLinearColor Fade(FLinearColor Color, float Alpha)
{
    Color.A = Alpha;
    return Color;
}

static void Hardware(Painter& D, double L, double T, int Strap)
{
    const FLinearColor BandColor = Bands[Strap];
    auto Box = [&](double X, double Y, double W, double H, FLinearColor Color, int R = 0) {
        D.Box(L + X, T + Y, W, H, Color, R);
    };
    D.Shadow(L + 116, T, 276, 686, 44, 16);
    Box(116, 0, 276, 686, Fade(BandColor * .34f, 1.f), 44);
    Box(119, 1, 270, 679, BandColor, 42);
    Box(126, 6, 256, 667, FMath::Lerp(BandColor, Light, .12f), 36);
    Box(128, 9, 252, 662, BandColor, 34);
    for (int Y : {18, 608})
    {
        for (int X = 148; X < 364; X += 5)
            Box(X, Y, 2, 58, FLinearColor(0, .018f, .031f, .095f));
        for (int X : {138, 370})
            for (int V = 9; V < 54; V += 10)
                Box(X, Y + V, 2, 5, Dye(TEXT("ffedc9ba")));
    }
    for (int X : {216, 254, 292})
    {
        Box(X - 7, 636, 14, 19, FMath::Lerp(BandColor, Light, .38f), 7);
        Box(X - 7, 634, 14, 18, Fade(BandColor * .10f, 1.f), 7);
    }
    D.Shadow(L + 481, T + 202, 35, 69, 12, 5);
    Box(481, 202, 35, 69, Dye(TEXT("a05c32")), 12);
    Box(490, 202, 24, 64, Dye(TEXT("ffc761")), 9);
    for (int Y = 210; Y < 263; Y += 5)
    {
        Box(494, Y, 19, 1.6, Dye(TEXT("bc6b37")));
        Box(498, Y + 2, 11, 1.2, Dye(TEXT("fff3ba")));
    }
    D.Shadow(L + 477, T + 339, 27, 101, 10, 4);
    Box(477, 339, 27, 101, Dye(TEXT("a96e44")), 10);
    Box(475, 338, 27, 96, Dye(TEXT("ffe1ad")), 10);
    D.Shadow(L + 9, T + 71, 490, 548, 109, 22);
    Box(9, 71, 490, 548, Dye(TEXT("846450")), 109);
    Box(9, 66, 490, 546, Dye(TEXT("eebe81")), 109);
    Box(10, 64, 488, 540, Dye(TEXT("fff7dd")), 108);
    Box(16, 71, 476, 530, Dye(TEXT("ffd169")), 103);
    Box(19, 75, 470, 522, Dye(TEXT("102029")), 100);
    Box(25, 81, 458, 510, Dye(TEXT("34555b")), 95);
    Box(27, 84, 454, 505, Screen, 94);
    Point Previous = Point(L + 119, T + 175) + Rotate(Point(-96, 0), .13);
    for (int I = 1; I <= 24; ++I)
    {
        const Point Here = Point(L + 119, T + 175) + Rotate(Point(-96, 0), .13 + 1.28 * I / 24.);
        D.Canvas->K2_DrawLine(Previous * D.Scale, Here * D.Scale, 2. * D.Scale, FLinearColor(.063f, .11f, .125f));
        Previous = Here;
    }
}

static void Chart(Painter& D, double L, double T)
{
    const auto& Wrist = D.G.Wrist;
    const int Metric = Wrist.Metric;
    const auto Tint = Ink[Metric];
    const double Now = Wrist.Levels[Metric];
    D.Box(L + 55, T + 387, 401, 100, Dye(TEXT("193840")), 23);
    const FString Title =
        Metric == 2 ? FString(TEXT("Island storage")) : FString(Titles[Metric]) + TEXT("  \u00b7  Last minute");
    D.Label(Title, L + 76, T + 410, 17, Light, false, 212);
    if (Now < 0.)
    {
        D.Label(Wrist.Serial < 2 ? TEXT("Taking a reading\u2026") : TEXT("Reading unavailable"), L + 76, T + 453, 17,
                Soft);
        return;
    }
    if (Metric == 2)
    {
        Right(D, Value(D.G, 2) + TEXT(" available"), L + 435, T + 410, 16, Tint, 181);
        D.Box(L + 76, T + 437, 358, 12, Screen, 6);
        if (Now > 0.) D.Box(L + 76, T + 437, FMath::Max(2., 358. * Now), 12, Tint, 6);
        D.Label(TEXT("Free to use on this volume"), L + 76, T + 465, 14, Soft);
        return;
    }
    double Peak = Now;
    for (const auto& S : Wrist.History)
        Peak = FMath::Max(Peak, S.Levels[Metric]);
    Right(D, FString::Printf(TEXT("Peak %d%%"), FMath::RoundToInt32(100. * Peak)), L + 435, T + 410, 16, Tint, 145);
    for (int Y : {430, 450, 470})
        for (int X = 76; X < 433; X += 8)
            D.Box(L + X, T + Y, 4, 1, FLinearColor(1, 1, 1, .14f));

    // Draw only elapsed sampled time. Leave blank spans where counters had
    // no valid reading rather than implying a sudden drop to zero.
    TArray<FCanvasUVTri> Fill;
    Fill.Reserve(2 * Wrist.History.Num());
    auto Triangle = [&](Point A, Point B, Point C) {
        auto& Tri = Fill.AddDefaulted_GetRef();
        Tri.V0_Pos = A * D.Scale;
        Tri.V1_Pos = B * D.Scale;
        Tri.V2_Pos = C * D.Scale;
        Tri.V0_Color = Tri.V1_Color = Tri.V2_Color = Fade(Tint, .135f);
    };
    Point Last(-1, 0);
    for (const auto& Sample : Wrist.History)
    {
        const double Level = Sample.Levels[Metric];
        if (Level < 0.)
        {
            Last.X = -1;
            continue;
        }
        const double Age = (Wrist.History.Last().Seconds - Sample.Seconds) / 60.;
        const Point At(L + 434. - 358. * Age, T + 470. - 40. * Level);
        if (Last.X >= 0. && At.X > Last.X)
        {
            Triangle(Last, At, {At.X, T + 473});
            Triangle({At.X, T + 473}, {Last.X, T + 473}, Last);
            D.Canvas->K2_DrawLine(Last * D.Scale, At * D.Scale, 2.8 * D.Scale, Tint);
        }
        Last = At;
    }
    if (!Fill.IsEmpty()) D.Canvas->K2_DrawTriangle(nullptr, MoveTemp(Fill));
    if (Last.X >= 0.)
    {
        D.Box(Last.X - 7, Last.Y - 7, 14, 14, Fade(Tint, .24f), 7);
        D.Box(Last.X - 4, Last.Y - 4, 8, 8, Tint, 4);
    }
}
} // namespace Watch

void FIsland::DrawWatch(UCanvas* Canvas)
{
    Painter D(*this, Canvas);
    UpdateClock();
    const bool Worn = Flag(Settings, TEXT("watch"));
    const int Strap = Wrist.Preview >= 0 && !Worn ? Wrist.Preview : Watch::Band(Settings);
    const double L = 86., T = (D.H - 686.) * .5;
    D.Hit(0, 0, D.W, D.H, TEXT("wear:dismiss"));
    D.Hit(L, T, 518, 686, TEXT("wear:body"));
    D.Box(0, 0, D.W, D.H, FLinearColor(.005f, .018f, .023f, .22f));
    Watch::Hardware(D, L, T, Strap);
    D.Label(TEXT("Puffin Watch"), L + 65, T + 130, 25, Watch::Light, false, 165);
    const FString System = Str(Vitals, TEXT("system"));
    Watch::Right(D, (System.IsEmpty() ? FString(TEXT("Windows")) : System) + TEXT("   \u00b7   ") + ClockText, L + 395,
                 T + 130, 17, Watch::Soft, 161);
    D.Round(TEXT("close"), TEXT("wear:dismiss"), L + 411, T + 110, 39, FLinearColor(1, 1, 1, .12f), Watch::Light);
    D.Tip(TEXT("Close watch    Esc"), L + 411, T + 110, 39, 39);
    Watch::Rings(D, Point(L + 142, T + 270), 76.);
    static const TCHAR* const Tips[] = {TEXT("Show CPU activity over the last minute"),
                                        TEXT("Show memory use over the last minute"),
                                        TEXT("Show available space on the drive that stores your island")};
    for (int I = 0; I < 3; ++I)
    {
        const double X = L + 239, Y = T + 169 + I * 70.;
        const bool Hot = D.Hit(X, Y, 217, 64, FString::Printf(TEXT("wear:metric:%d"), I));
        D.Tip(Tips[I], X, Y, 217, 64);
        if (Wrist.Metric == I || Hot)
            D.Box(X, Y, 217, 64, Watch::Fade(Watch::Ink[I], Wrist.Metric == I ? Hot ? .2f : .13f : .075f), 16);
        D.Box(X + 11, Y + 18, 8, 8, Watch::Ink[I], 4);
        D.Label(Watch::Titles[I], X + 27, Y + 21, 17, Watch::Ink[I]);
        Watch::Right(D, Watch::Value(*this, I), X + 204, Y + 21, I == 2 ? 20 : 23, Watch::Light, 90);
        D.Label(Watch::Detail(*this, I), X + 14, Y + 44, 14, Watch::Soft, false, 195, false);
    }
    Watch::Chart(D, L, T);
    D.Label(FString(Watch::Straps[Strap]) + TEXT(" band"), L + 64, T + 514, 15, Watch::Soft);
    for (int I = 0; I < 4; ++I)
    {
        const double X = L + 59 + 42. * I, Y = T + 529;
        const bool Hot = D.Hit(X, Y, 37, 37, FString::Printf(TEXT("wear:band:%d"), I));
        D.Tip(FString(Watch::Straps[I]) + TEXT(" band"), X, Y, 37, 37);
        if (I == Strap || Hot) D.Box(X + 1.5, Y + 1.5, 34, 34, I == Strap ? Watch::Light : Watch::Soft, 17);
        D.Box(X + 4.5, Y + 4.5, 28, 28, Watch::Screen, 14);
        D.Box(X + 6.5, Y + 6.5, 24, 24, Watch::Bands[I], 12);
        D.Box(X + 13, Y + 9, 10, 2, FLinearColor(1, 1, 1, .4f), 1);
        if (I == Strap) D.Glyph(TEXT("check"), X + 10.5, Y + 10.5, 16, I == 3 ? Watch::Light : Watch::Screen);
    }
    D.Label(Worn ? TEXT("On your wrist") : TEXT("Preview"), L + 366, T + 501, 14, Watch::Soft, true);
    const bool WearHot = D.Hit(L + 285, T + 517, 162, 47, TEXT("wear:equip"));
    D.Box(L + 285, T + 517, 162, 47, WearHot ? Tone::Sun : Tone::Mint, 24);
    D.Label(Worn ? TEXT("Take off") : TEXT("Wear watch"), L + 366, T + 540, 18, Tone::Dark, true);
    D.Tip(Worn ? TEXT("Remove the watch and hide live readings")
               : TEXT("Show live readings on the island and at your desk"),
          L + 285, T + 517, 162, 47);
}

void FIsland::DrawVisorTools(UCanvas* Canvas)
{
    Painter D(*this, Canvas);
    const double X = (D.W - 394.) * .5, Y = D.H - 166.;
    D.Hit(X, Y, 394, 42, TEXT("block"));
    D.Shadow(X, Y, 394, 42, 21, 4);
    D.Box(X, Y, 394, 42, Tone::Paper, 21);
    D.Badge(TEXT("visor"), X + 7, Y + 3, 36);
    auto Tool = [&](double Left, double Width, const TCHAR* Label, const TCHAR* Cmd, const TCHAR* Tip) {
        const bool Hot = D.Hit(X + Left, Y + 4, Width, 34, Cmd);
        D.Tip(Tip, X + Left, Y + 4, Width, 34);
        D.Box(X + Left, Y + 4, Width, 34, Hot ? Tone::Sun : Tone::Mint, 17);
        D.Label(Label, X + Left + Width * .5, Y + 21, 16, Tone::Dark, true, Width - 8);
    };
    Tool(48, 78, TEXT("Apps"), TEXT("launcher:vr"), TEXT("Open an app on a 3D screen"));
    Tool(131, 108, TEXT("Windows"), TEXT("launcher:vrwindows"), TEXT("Choose a running window"));
    Tool(244, 103, TEXT("Arrange"), BoundSlots.IsEmpty() ? TEXT("launcher:vr") : TEXT("monitor:edit"),
         BoundSlots.IsEmpty() ? TEXT("Choose an app to arrange") : TEXT("Arrange your 3D screens"));
    D.Round(TEXT("close"), TEXT("toggle:visor"), X + 352, Y + 4, 34, Tone::Fog, Tone::Pine);
    D.Tip(TEXT("Take off the VR headset    V"), X + 352, Y + 4, 34, 34);
}

bool FIsland::VerifyWearables()
{
    if (!Testing || People.IsEmpty()) return false;
    auto Missing = [&](const TCHAR* Why) {
        Message = Why;
        return false;
    };
    Mesh* Device = nullptr;
    Mesh* Headset = nullptr;
    for (const auto& PartInfo : People[0].Parts)
    {
        if (PartInfo.Name == TEXT("PuffinWatch")) Device = PartInfo.Node;
        if (PartInfo.Name == TEXT("Visor")) Headset = PartInfo.Node;
    }
    if (!Device || !Headset || !People[0].Clips.Contains(TEXT("watch")))
        return Missing(TEXT("Missing accessory or wrist animation"));
    const Obj Before = Copy(Settings);
    Settings->SetBoolField(TEXT("watch"), false);
    Settings->SetNumberField(TEXT("watch_band"), 0);
    Settings->SetBoolField(TEXT("visor"), false);
    Animate(People[0], TEXT("idle"), 0.);
    Open(TEXT(""));
    Open(TEXT("Watch"));
    // No system sampler, desktop process or real window is accessed in QA.
    ReadWatch(Json({{TEXT("serial"), 1}, {TEXT("disk_available_bytes"), 8}, {TEXT("disk_total_bytes"), 0}}), 0.);
    if (!Wrist.Levels.Equals(FVector(-1.)) || Watch::Value(*this, 0) != TEXT("\u2014"))
        return Missing(TEXT("Unavailable values should stay empty"));
    const Obj Packet = Json({{TEXT("serial"), 2},
                             {TEXT("memory_total_bytes"), 1000},
                             {TEXT("memory_available_bytes"), 300},
                             {TEXT("cpu_percent"), 31.5},
                             {TEXT("disk_total_bytes"), 2048},
                             {TEXT("disk_available_bytes"), 512}});
    if (!ReadWatch(Packet, 1.) || ReadWatch(Packet, 1.1) || !Wrist.Levels.Equals(FVector(.315, .7, .25)) ||
        Wrist.History.Num() != 2 || Watch::Value(*this, 0) != TEXT("32%") || Watch::Value(*this, 2) != TEXT("512 B") ||
        Watch::Capacity(1536.) != TEXT("1.5 KiB"))
        return Missing(TEXT("Duplicate sample, unit or ratio"));
    for (int I = 3; I <= 72; ++I)
    {
        Packet->SetNumberField(TEXT("serial"), I);
        ReadWatch(Packet, I - 1.);
    }
    if (Wrist.History.Num() != 61 || Wrist.History[0].Seconds != 11.) return Missing(TEXT("Last minute retention"));
    Packet->SetNumberField(TEXT("serial"), 73);
    ReadWatch(Packet, 74.);
    if (Wrist.History.Num() != 1) return Missing(TEXT("Stale readings remained in the chart"));
    Action(TEXT("wear:metric:2"));
    Action(TEXT("wear:band:1"));
    if (Wrist.Metric != 2 || Wrist.Preview != 1 || Watch::Band(Settings) != 0 || Device->IsVisible())
        return Missing(TEXT("Preview changed the saved outfit"));
    Action(TEXT("wear:equip"));
    const Obj Saved = Command(TEXT("prefs"), TEXT("settings"));
    if (!Flag(Saved, TEXT("watch")) || Watch::Band(Saved) != 1 || !Panel.IsEmpty() || !Device->IsVisible() ||
        Device->GetNumSections() != 2 || !Wrist.Dial)
        return Missing(TEXT("Wrist display or outfit save"));
    Focused = 0;
    Action(TEXT("wear:dock"));
    if (!Wrist.Dock) return Missing(TEXT("Watch did not open over desktop"));
    Action(TEXT("wear:band:3"));
    if (Watch::Band(Settings) != 3) return Missing(TEXT("Change worn band"));
    Action(TEXT("wear:equip"));
    if (Wrist.Dock || Focused != 0 || Device->IsVisible() || Watching || Wrist.Serial || !Wrist.History.IsEmpty())
        return Missing(TEXT("Taking off watch left readings or changed desktop focus"));
    Focused = -1;
    Action(TEXT("toggle:visor"));
    if (!Headset->IsVisible() || !Flag(Command(TEXT("prefs"), TEXT("settings")), TEXT("visor")))
        return Missing(TEXT("Headset visibility or save"));
    Action(TEXT("toggle:visor"));
    if (Headset->IsVisible() || Flag(Settings, TEXT("visor"))) return Missing(TEXT("Take off headset"));
    Settings = Before;
    if (Flag(Settings, TEXT("watch"))) RefreshWrist(Device);
    Animate(People[0], TEXT("idle"), 0.);
    Save();
    Message.Reset();
    ToastTime = 0.;
    UE_LOG(LogTemp, Display, TEXT("Watch readings, straps, wrist display, shelf focus and headset checked"));
    return true;
}
} // namespace Bay
