#include "Island.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/PointLightComponent.h"
#include "Engine/Texture2D.h"
#include "HAL/IConsoleManager.h"

namespace Bay
{
static void Quad(FProcMeshSection& Data, FVector P, FVector X, FVector Y, FColor Color, Point Tag)
{
    const int Start = Data.ProcVertexBuffer.Num();
    const FVector Normal = FVector::CrossProduct(X, Y).GetSafeNormal();
    for (Point UV : {Point(0, 0), Point(1, 0), Point(1, 1), Point(0, 1)})
    {
        auto& V = Data.ProcVertexBuffer.AddDefaulted_GetRef();
        V.Position = P + X * UV.X + Y * UV.Y;
        V.UV0 = UV;
        V.UV1 = Tag;
        V.Normal = Normal;
        V.Color = Color;
        Data.SectionLocalBox += V.Position;
    }
    for (int I : {0, 2, 1, 2, 0, 3})
        Data.ProcIndexBuffer.Add(Start + I);
}

// Screen bindings last only for the session. Keep the surface anchored at
// the binding position while the player walks or travels to another area.
void FIsland::Arrange(int Slot, Monitor& M)
{
    const double Offset = Slot % 3 == 0 ? 0. : Slot % 3 == 1 ? -3.54 : 3.54;
    const Point Local(Offset, -1.64 + Offset * Offset * .045);
    const FVector Centre = World(Player + Rotate(Local, -Yaw), Height(Player) + 2.61 + 2.13 * (Slot / 3));
    const double Pan = FMath::RadiansToDegrees(Yaw + FMath::Atan2(Offset, 10.));
    M.Area = Area;
    M.Root->SetWorldTransform(FTransform(FRotator(-14., Pan, 0.), Centre));
}

void FIsland::UpdateMonitors()
{
    for (auto It = Monitors.CreateIterator(); It; ++It)
    {
        if (!BoundSlots.Contains(It.Key()))
        {
            Destroy(It.Value().Root);
            It.RemoveCurrent();
        }
    }
    const bool Show =
        Flag(Settings, TEXT("visor")) && (Focused < 0 || SpatialFocus == Focused) && App.IsEmpty() && !Editing();
    for (int Slot : BoundSlots)
    {
        Monitor& M = Monitors.FindOrAdd(Slot);
        if (!M.Root)
        {
            M.Root = Layer();
            Arrange(Slot, M);
        }
        auto* FrameTexture = Frames.FindRef(Slot);
        if (FrameTexture && M.Displayed.Get() != FrameTexture)
        {
            const double Aspect = double(FrameTexture->GetSizeX()) / FMath::Max(1, FrameTexture->GetSizeY());
            M.HalfSize = FVector(0, FMath::Min(160., 90. * Aspect), FMath::Min(90., 160. / Aspect));
            FProcMeshSection Screen, Rim;
            const FVector Top(0, -M.HalfSize.Y, M.HalfSize.Z);
            const FVector Across(0, 2 * M.HalfSize.Y, 0), Down(0, 0, -2 * M.HalfSize.Z);
            Quad(Screen, Top, Across, Down, FColor::White, {0, 0});
            Quad(Rim, Top + FVector(2, -3.8, 3.8), Across + FVector(0, 7.6, 0), Down - FVector(0, 0, 7.6),
                 FColor(24, 51, 56), {0, 0});
            if (!M.Surface)
                M.Surface = SectionMesh(M.Root, Screen, false);
            else
                M.Surface->SetProcMeshSection(0, Screen);
            M.Surface->SetProcMeshSection(1, Rim);
            M.Surface->SetMaterial(1, Paint);
            SetScreen(M.Surface, FrameTexture);
            M.Displayed = FrameTexture;
        }
        const bool Visible = Show && M.Area == Area && FrameTexture && ScreenShown(Slot);
        if (M.Root->IsVisible() != Visible || (M.Surface && M.Surface->IsVisible() != Visible))
            M.Root->SetVisibility(Visible, true);
    }
    UpdateSpatial();
}

void FIsland::MonitorAction(const FString& Value)
{
    if (SpatialAction(Value)) return;
    auto* M = Monitors.Find(DeskSlot);
    if (!M)
    {
        Toast(TEXT("Choose a window for this screen first"));
        return;
    }
    USceneComponent* Root = M->Root;
    if (Value == TEXT("here"))
    {
        Arrange(DeskSlot, *M);
        return;
    }
    if (Value == TEXT("larger") || Value == TEXT("smaller"))
    {
        Root->SetWorldScale3D(
            FVector(FMath::Clamp(Root->GetComponentScale().X * (Value == TEXT("larger") ? 1.1 : 1. / 1.1), .32, 3.)));
        return;
    }
    FRotator Facing = Root->GetComponentRotation();
    if (Value == TEXT("turnL")) Facing.Yaw -= 7.5;
    if (Value == TEXT("turnR")) Facing.Yaw += 7.5;
    if (Value == TEXT("tiltU")) Facing.Pitch -= 5.;
    if (Value == TEXT("tiltD")) Facing.Pitch += 5.;
    Facing.Pitch = FMath::Clamp(Facing.Pitch, -80., 80.);
    Root->SetWorldRotation(Facing);
    const double Side = int(Value == TEXT("right")) - int(Value == TEXT("left"));
    const double HeightDelta = int(Value == TEXT("up")) - int(Value == TEXT("down"));
    const double Depth = int(Value == TEXT("near")) - int(Value == TEXT("far"));
    Root->AddWorldOffset(World(Rotate(Point(Side, Depth) * .32, -Yaw), HeightDelta * .24));
}

void FIsland::Floor()
{
    auto& Root = Layers.FindOrAdd(TEXT("floor"));
    Destroy(Root);
    Root = Layer();
    const bool Outdoor = Outside();
    Point Half = Extents();
    FProcMeshSection Data;
    for (int X = -int(Half.X); X < Half.X; ++X)
        for (int Z = -int(Half.Y); Z < Half.Y; ++Z)
        {
            Obj Tile = Child(Tiles, FString::Printf(TEXT("%s:%d:%d"), *Area, X, Z));
            if (!Tile && Outdoor) continue;
            FString Type = Str(Tile, TEXT("kind"), TEXT("floor"));
            int Index = FMath::Clamp(int(Num(Tile, TEXT("style"), Num(Item(Area), TEXT("floor_style")))), 0, 5);
            const bool PathTile = Type == TEXT("path");
            static const TCHAR* Sand[] = {TEXT("ead09d"), TEXT("c7835d"), TEXT("b8b6ac"),
                                          TEXT("e7dec3"), TEXT("bcb59c"), TEXT("b6a0a7")};
            static const TCHAR* Timber[] = {TEXT("d49358"), TEXT("c17354"), TEXT("926952"),
                                            TEXT("f5d0a0"), TEXT("7caca3"), TEXT("e7c677")};
            FLinearColor Color = Dye(PathTile ? Sand[Index] : Timber[Index]);
            Point Tag(PathTile ? 2 : 7, 0);
            if (Type == TEXT("water")) Tag = Point(3, 0);
            if (Type == TEXT("meadow"))
            {
                Tag.X = 1;
                Color = Dye(TEXT("79ab50"));
            }
            Quad(Data, World(Point(X, Z), .008), FVector(0, 100, 0), FVector(-100, 0, 0), Color.ToFColor(false), Tag);
        }
    SectionMesh(Root, Data, false);
}

void FIsland::Room()
{
    Point Half = Extents();
    int Finish = Num(Item(Area), TEXT("wall_style"));
    auto Wall = [&](const FString& Kind, Point P, double Angle, double Width = 1.) {
        auto T = Pose(P, 0., Angle);
        T.SetScale3D(FVector(1, Width, 1));
        auto* L = Layer(T);
        Model(L, Kind, Finish);
        Walls.Emplace(Rotate(Point(0, 1), -Angle), L);
    };
    for (int Side : {-1, 1})
    {
        for (int X = -int(Half.X) + 1; X < Half.X; X += 2)
        {
            if (Side == 1 && FMath::Abs(X) == 1) continue;
            Wall(Side < 0 && FMath::Abs(X) == 3 ? TEXT("window") : TEXT("wall"), Point(X, (Half.Y + .08) * Side),
                 Side > 0 ? UE_DOUBLE_PI : 0.);
        }
        for (int Z = -int(Half.Y) + 1; Z < Half.Y; Z += 2)
            Wall(FMath::Abs(Z) <= 1 ? TEXT("window") : TEXT("wall"), Point(Side * (Half.X + .08), Z),
                 -Side * UE_DOUBLE_HALF_PI);
    }
    Wall(TEXT("arch"), Point(0, Half.Y + .08), UE_DOUBLE_PI);
    for (double X : {-1.5, 1.5})
        Wall(TEXT("wall"), Point(X, Half.Y + .08), UE_DOUBLE_PI, .5);
}

void FIsland::AddProp(const FString& Key)
{
    Obj O = Item(Key);
    if (!O || !Str(O, TEXT("holder")).IsEmpty()) return;
    Obj Support = Item(Str(O, TEXT("on")));
    if (Str(Support ? Support : O, TEXT("area")) != Area) return;
    const FString Kind = Str(O, TEXT("kind"));
    Obj Info = Spec(Kind);
    const List& S = Array(Info, TEXT("size"));
    auto T = Transform(O);
    T.AddToTranslation(FVector(0, 0, 1.1));
    Prop& P = Props.Add(Key);
    P.Id = Key;
    P.Kind = Kind;
    P.Transform = T;
    P.Size = FVector(At(S, 1), At(S, 0), At(S, 2)) * 100.;
    P.Roof = Flag(Info, TEXT("roof"));
    P.Wall = Flag(Info, TEXT("wall"));
    P.Occluder = P.Roof || P.Size.Z + T.GetLocation().Z > 118;
    P.Root = Layer(T);
    const FString Shape =
        (Kind == TEXT("door") || Kind == TEXT("gate")) && Flag(O, TEXT("open")) ? Kind + TEXT("_open") : Kind;
    if (Kind != TEXT("model") || !Miniature(P.Root, O)) Model(P.Root, Shape, Num(O, TEXT("style")), &P);
    if (Kind == TEXT("case") || Kind == TEXT("shelf") || Kind == TEXT("basket")) DisplayContents(P.Root, Key);
    if (P.Screen && Child(O, TEXT("pattern"))) SetScreen(P.Screen, PatternTexture(Child(O, TEXT("pattern"))));
    if (P.Screen)
    {
        Obj Image = O;
        if (Kind != TEXT("photo"))
        {
            const auto Kids = Inside(Key);
            if (Kids.Num()) Image = Item(Kids[0]);
        }
        if (Str(Image, TEXT("kind")) == TEXT("photo") && Image->HasField(TEXT("asset")))
            SetScreen(P.Screen, Picture(Profile / TEXT("Objects") / Str(Image, TEXT("asset")) / TEXT("preview.png")));
    }
    if ((Kind == TEXT("lamp") || Kind == TEXT("lamp_desk") || Kind == TEXT("wall_light")) && Flag(O, TEXT("lit"), true))
    {
        auto* Bulb = NewObject<UPointLightComponent>(Owner);
        Bulb->SetupAttachment(P.Root);
        Bulb->SetRelativeLocation(FVector(-18, 0, Kind == TEXT("lamp") ? 209 : 45));
        Bulb->SetAttenuationRadius(Kind == TEXT("lamp") ? 445.f : 188.f);
        Bulb->SetCastShadows(false);
        Bulb->SetLightColor(Dye(TEXT("ffb668")));
        Bulb->SetIntensity(Kind == TEXT("lamp") ? float(2200 * Night) : 180.f);
        Bulb->RegisterComponent();
    }
}

void FIsland::Refresh(const TSet<FString>& Changed)
{
    TSet<FString> Keys = Changed;
    for (const auto& It : Objects->Values)
    {
        FString Parent = Str(It.Value->AsObject(), TEXT("on"));
        if (!Parent.IsEmpty() && Changed.Contains(Parent)) Keys.Add(FString(It.Key));
    }
    for (const auto& Key : Keys)
    {
        if (Prop* P = Props.Find(Key))
        {
            Destroy(P->Root);
            Props.Remove(Key);
        }
        AddProp(Key);
    }
    if (Keys.Contains(Hand)) Equip();
}

void FIsland::Rebuild()
{
    for (auto& It : Props)
        Destroy(It.Value.Root);
    Props.Reset();
    for (auto& It : Layers)
        Destroy(It.Value);
    Layers.Reset();
    for (auto& It : Walls)
        Destroy(It.Value);
    Walls.Reset();
    if (Outside())
    {
        auto* Root = Layer();
        Layers.Add(TEXT("coast"), Root);
        Model(Root, TEXT("coast_") + Str(Child(Islands, Area), TEXT("style"), TEXT("bay")), 0);
        FProcMeshSection Sky;
        for (int I = 0; I < 64; ++I)
        {
            FVector A = World(Rotate({0, 102}, I * UE_DOUBLE_TWO_PI / 64.), 58.);
            FVector B = World(Rotate({0, 102}, (I + 1) * UE_DOUBLE_TWO_PI / 64.), 58.);
            Quad(Sky, A, B - A, FVector(0, 0, -9800), FColor::White, {9, 0});
        }
        Quad(Sky, FVector(-10500, -10500, -4000), FVector(21000, 0, 0), FVector(0, 21000, 0), FColor::White, {9, 0});
        SectionMesh(Root, Sky, false);
    }
    else
        Room();
    Floor();
    for (const auto& It : Objects->Values)
        AddProp(FString(It.Key));
    for (int I = 1; I < People.Num(); ++I)
        People[I].Root->SetVisibility(Outside(), true);
    Equip();
    Environment();
    Plan = Player;
    Camera(0, true);
}

void FIsland::Dress()
{
    BuildActor(People[0]);
    Equip();
}

void FIsland::Equip()
{
    Destroy(Held);
    Obj O = Item(Hand);
    if (!O) return;
    Held = Layer();
    if (!Miniature(Held, O)) Model(Held, Str(O, TEXT("kind")), Num(O, TEXT("style")));
    DisplayContents(Held, Hand);
}

void FIsland::Environment(bool ClockOnly)
{
    Night = Light == TEXT("Sunset") ? .53 : Light == TEXT("Night") ? .98 : 0.;
    if (Light == TEXT("Local time"))
    {
        auto Now = FDateTime::Now();
        NextSun = Elapsed + 60. - Now.GetSecond();
        double Hour = Now.GetHour() + Now.GetMinute() / 60.;
        Night = 1. - FMath::SmoothStep(4.9, 8.1, Hour) + FMath::SmoothStep(16.3, 20.1, Hour);
    }
    const bool Wet = Outside() && Weather == TEXT("Rain"), Snow = Outside() && Weather == TEXT("Snow");
    auto Mix = [](FLinearColor A, FLinearColor B, double T) { return A + (B - A) * float(T); };
    auto Ambient = Mix(FLinearColor(.44f, .49f, .57f), FLinearColor(.15f, .225f, .46f), Night);
    Paint->SetVectorParameterValue(TEXT("Ambient"), Ambient);
    Paint->SetVectorParameterValue(TEXT("Weather"), FLinearColor(float(Wet), float(Snow), float(Night)));
    Sun->SetWorldRotation(FRotator(-47. + 15. * FMath::Sin(Night * UE_DOUBLE_PI), 36. + Night * 26., 0));
    Sun->SetIntensity(float((Wet ? 2.18 : 3.15) * (1. - .84 * Night)));
    Sun->SetLightColor(Mix(Mix(Dye(TEXT("fff2da")), Dye(TEXT("ffac61")), FMath::Sin(Night * UE_DOUBLE_PI)),
                           Dye(TEXT("a6bfff")), Night * Night));
    Sun->SetDynamicShadowCascades(Quality < 2 ? 1 : 2);
    Sun->SetDynamicShadowDistanceMovableLight(Quality == 0 ? 1800.f : 3700.f);
    for (auto& It : Props)
    {
        if (It.Value.Kind != TEXT("lamp")) continue;
        for (USceneComponent* C : It.Value.Root->GetAttachChildren())
            if (auto* L = Cast<UPointLightComponent>(C)) L->SetIntensity(float(2200 * Night));
    }
    if (ClockOnly) return;
    auto Set = [](const TCHAR* Name, int V) {
        if (auto* C = IConsoleManager::Get().FindConsoleVariable(Name); C && C->GetInt() != V)
            C->Set(V, ECVF_SetByCode);
    };
    Set(TEXT("r.VSync"), int(Vsync));
    Set(TEXT("r.MSAACount"), SamplesForQuality());
    Set(TEXT("r.Shadow.MaxCSMResolution"), Quality == 0 ? 1024 : Quality == 3 ? 4096 : 2048);
    Precipitation();
}

void FIsland::Precipitation()
{
    Destroy(Rain);
    if (!Outside() || (Weather != TEXT("Rain") && Weather != TEXT("Snow"))) return;
    const bool Snow = Weather == TEXT("Snow");
    FProcMeshSection Data;
    FRandomStream Seed(94);
    for (int I = 0; I < (Snow ? 2100 : 3900); ++I)
    {
        FVector P(Seed.FRandRange(-1250, 1250), Seed.FRandRange(-1350, 1350), 0);
        Point Tag(8, Seed.FRand());
        double D = Snow ? 3.8 : .94;
        Quad(Data, P, FVector(0, D, 0), FVector(0, Snow ? 0. : -1.7, Snow ? 3.8 : 17.),
             Snow ? FColor::White : FColor(148, 198, 235), Tag);
    }
    Rain = Layer();
    auto* M = SectionMesh(Rain, Data, false);
    M->SetBoundsScale(2.f);
}
} // namespace Bay
