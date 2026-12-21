#include "Island.h"

#include "Engine/Texture2D.h"
#include "ImageUtils.h"
#include "Misc/FileHelper.h"
#include "Components/DirectionalLightComponent.h"

namespace Bay
{
static FTransform Decode(const float* F)
{
    // Reflection (-z,x,y) changes the handedness of the rotation axis.
    FQuat Q(F[5], -F[3], -F[4], F[6]);
    Q.Normalize();
    return FTransform(Q, FVector(-F[2], F[0], F[1]) * 100., FVector(F[9], F[7], F[8]));
}

static FTransform Rest(const Obj& PartData)
{
    float F[10];
    const auto& P = Array(PartData, TEXT("pose"));
    for (int I = 0; I < 10; ++I)
        F[I] = At(P, I);
    return Decode(F);
}

bool FIsland::LoadArt()
{
    FString Text;
    if (!FFileHelper::LoadFileToString(Text, *DataPath(TEXT("Island.json"))) || !(Meta = Read(Text)) ||
        Num(Meta, TEXT("format")) != 2 || !FFileHelper::LoadFileToString(Text, *DataPath(TEXT("catalog.json"))) ||
        !(Catalog = Read(Text)) || !FFileHelper::LoadFileToArray(Geometry, *DataPath(TEXT("Meshes.bin"))) ||
        Geometry.Num() < 4 || FMemory::Memcmp(Geometry.GetData(), "BAY2", 4) ||
        !FFileHelper::LoadFileToArray(Terrain, *DataPath(TEXT("Coast.bin"))) || Terrain.Num() != 521 * 511 * 4)
        return false;

    InterfaceAtlas = Picture(DataPath(TEXT("Interface.png")));
    const Obj Tileset = Child(Meta, TEXT("ui"));
    if (!InterfaceAtlas || !Tileset) return false;
    for (const auto& Pair : Tileset->Values)
    {
        const auto& Rect = Pair.Value->AsArray();
        if (Rect.Num() != 3) return false;
        InterfaceTiles.Add(FString(Pair.Key), FVector3d(At(Rect, 0) / InterfaceAtlas->GetSizeX(),
                                                        At(Rect, 1) / InterfaceAtlas->GetSizeY(), At(Rect, 2)));
    }
    auto* Base = LoadObject<UMaterialInterface>(nullptr, TEXT("/Game/Paint/Island.Island"));
    Display = LoadObject<UMaterialInterface>(nullptr, TEXT("/Game/Paint/Screen.Screen"));
    if (!Base || !Display) return false;
    Paint = UMaterialInstanceDynamic::Create(Base, Owner);
    Owner->Resources.Add(Paint);
    Owner->Resources.Add(Display);
    int Bank = 0;
    for (const FString Group : {TEXT("kit"), TEXT("scenery"), TEXT("garden")})
    {
        const auto& RowsOfColors = Array(Meta, Group);
        if (RowsOfColors.Num() != 6) return false;
        int StyleIndex = 0;
        for (const auto& Row : RowsOfColors)
        {
            const auto& Colors = Row->AsArray();
            auto& Saved = Palettes[Bank][StyleIndex++];
            for (const auto& V : Colors)
                if (V->Type == EJson::String) Saved.Add(Dye(V->AsString()));
            if (Bank > 0)
            {
                int N = Colors.Num();
                Saved.Add(FLinearColor(At(Colors, N - 3), At(Colors, N - 2), At(Colors, N - 1)));
            }
            if (Saved.Num() != (Bank == 0 ? 21 : Bank == 1 ? 6 : 7)) return false;
        }
        ++Bank;
    }
    int Slot = 0;
    for (const auto& V : Array(Meta, TEXT("icons")))
        Icons.Add(V->AsString(), Slot++);
    for (const auto& V : Array(Meta, TEXT("outline")))
        Boundary.Emplace(At(V->AsArray(), 0), At(V->AsArray(), 1));
    Sun = NewObject<UDirectionalLightComponent>(Owner);
    Sun->SetupAttachment(Owner->GetRootComponent());
    Sun->SetMobility(EComponentMobility::Movable);
    Sun->SetDynamicShadowDistanceMovableLight(3700.f);
    Sun->SetDynamicShadowCascades(2);
    Sun->SetShadowBias(.38f);
    Sun->RegisterComponent();
    return !Boundary.IsEmpty();
}

USceneComponent* FIsland::Layer(const FTransform& TransformData)
{
    auto* Root = NewObject<USceneComponent>(Owner);
    Root->SetupAttachment(Owner->GetRootComponent());
    Root->SetRelativeTransform(TransformData);
    Root->RegisterComponent();
    return Root;
}

void FIsland::Destroy(USceneComponent*& Root)
{
    if (!Root) return;
    TArray<USceneComponent*> Children;
    Root->GetChildrenComponents(true, Children);
    for (int I = Children.Num() - 1; I >= 0; --I)
        Children[I]->DestroyComponent();
    Root->DestroyComponent();
    Root = nullptr;
}

Mesh* FIsland::SectionMesh(USceneComponent* Parent, const FProcMeshSection& Data, bool Shadow)
{
    if (Data.ProcIndexBuffer.IsEmpty()) return nullptr;
    Mesh* M = NewObject<Mesh>(Owner);
    M->SetupAttachment(Parent);
    M->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    M->SetGenerateOverlapEvents(false);
    M->SetCanEverAffectNavigation(false);
    M->SetCastShadow(Shadow);
    M->SetMaterial(0, Paint);
    M->SetProcMeshSection(0, Data);
    M->RegisterComponent();
    return M;
}

bool FIsland::Append(FProcMeshSection& Target, const Obj& PartData, const FTransform& Local, int Finish)
{
    const List& Info = Array(Child(Meta, TEXT("meshes")), Str(PartData, TEXT("mesh")));
    const int64 Offset = At(Info, 0), Count = At(Info, 1), Indices = At(Info, 2);
    const int64 Normals = At(Info, 3), Colors = At(Info, 4), UVs = At(Info, 5);
    if (Offset < 4 || Offset % 4 || Count < 1 || Count > 4000000 || Indices < 3 || Indices % 3 || Indices > 24000000 ||
        (Normals && Normals != Count) || (Colors && Colors != Count) || (UVs && UVs != Count) ||
        Offset + 12 * (Count + Normals) + 16 * Colors + 8 * UVs + 4 * Indices > Geometry.Num())
        return false;

    const float* Pos = reinterpret_cast<const float*>(Geometry.GetData() + Offset);
    const float* N = Pos + Count * 3;
    const float* C = N + Normals * 3;
    const float* Tex = C + Colors * 4;
    const auto* Index = reinterpret_cast<const uint32*>(Tex + UVs * 2);
    const int Start = Target.ProcVertexBuffer.Num();
    const int First = Target.ProcIndexBuffer.Num();
    Target.ProcIndexBuffer.AddUninitialized(Indices);
    for (int I = 0; I < Indices; ++I)
    {
        if (Index[I] >= Count)
        {
            Target.ProcIndexBuffer.SetNum(First);
            return false;
        }
        // The basis conversion reflects one axis. Restore clockwise fronts
        // so Unreal's two-sided lighting uses the authored normals.
        Target.ProcIndexBuffer[First + I] = Start + Index[I - I % 3 + 2 - I % 3];
    }

    const FString Shader = Str(PartData, TEXT("shader"));
    const bool Scenery = Shader == TEXT("form"), Garden = Shader == TEXT("garden"), Clothes = Shader == TEXT("fabric");
    const bool Lawn = Shader == TEXT("meadow"), Sea = Shader == TEXT("water"), Screen = Shader == TEXT("postcard");
    const bool InsideKit = Shader == TEXT("interiors"), Glaze = Shader == TEXT("glaze");
    const auto& Palette = Palettes[Scenery ? 1 : Garden ? 2 : 0][FMath::Clamp(Finish, 0, 5)];
    static constexpr int Swatch[] = {0,  1,  1, 1, 2, 2, 3, 3, 5, 6,  7,  13, 11, 4,
                                     10, 12, 0, 0, 0, 0, 0, 5, 9, 11, 12, 0,  0};
    Target.ProcVertexBuffer.AddDefaulted(Count);
    for (int I = 0; I < Count; ++I)
    {
        FProcMeshVertex& Vertex = Target.ProcVertexBuffer[Start + I];
        const FVector P(-Pos[I * 3 + 2], Pos[I * 3], Pos[I * 3 + 1]);
        Vertex.Position = Local.TransformPosition(P * 100.);
        Vertex.Normal =
            Normals ? Local.TransformVectorNoScale(FVector(-N[I * 3 + 2], N[I * 3], N[I * 3 + 1])) : FVector::UpVector;
        Vertex.Tangent.TangentX =
            FVector::CrossProduct(Vertex.Normal,
                                  FMath::Abs(Vertex.Normal.Z) > .98 ? FVector::RightVector : FVector::UpVector)
                .GetSafeNormal();
        Target.SectionLocalBox += Vertex.Position;
        const double U = UVs ? Tex[I * 2] : 0., V = UVs ? Tex[I * 2 + 1] : 0.;
        const int Tag = FMath::RoundToInt(U * 32.);
        FLinearColor Pigment = Colors ? FLinearColor(C[I * 4], C[I * 4 + 1], C[I * 4 + 2]) : FLinearColor::White;
        Vertex.UV0 = Point(U, V);
        Vertex.UV1 = Point::ZeroVector;
        if (Clothes)
        {
            const int Slot = FMath::Clamp(int(U * 64), 0, 63);
            Pigment = Fabric[Slot] * float(V * 1.5);
        }
        else if (Lawn)
        {
            Pigment = FLinearColor(.337f, .57f, .136f);
            Vertex.UV1.X = 1;
        }
        else if (Sea)
            Vertex.UV1.X = 3;
        else if (Screen)
            Vertex.UV1.X = 6;
        else if (Scenery || Garden)
        {
            int Choice = -1;
            if (Garden)
            {
                if (Tag == 4 || Tag == 16) Choice = 0;
                if (Tag == 6) Choice = 1;
                if (Tag == 14) Choice = 2;
                if (Tag == 26 || Tag == 27 || Tag == 31) Choice = 3;
                if (Tag == 28) Choice = 4;
                if (Tag == 23) Choice = 5;
                if (Tag == 12 || Tag == 15) Choice = 6;
                if (Tag == 24 || Tag == 25)
                {
                    Pigment = FLinearColor(.054f, .48f, .43f);
                    Vertex.UV1.X = 10;
                }
            }
            else
            {
                if (Tag == 4) Choice = 0;
                if (Tag == 5) Choice = 1;
                if (Tag == 6 || Tag == 16) Choice = 2;
                if (Tag == 14) Choice = 3;
                if (Tag == 13) Choice = 4;
                if (Tag == 12 || Tag == 15) Choice = 5;
            }
            if (Choice >= 0) Pigment *= Palette[Choice];
            if (V > 0. && Vertex.UV1.X == 0) Vertex.UV1 = Point(4, FMath::Min(1., V));
        }
        else if (InsideKit)
            Pigment *= Palette[Swatch[FMath::Clamp(Tag, 0, 26)]];
        else if (Glaze)
        {
            Pigment *= Palette[FMath::Clamp(int(U), 0, 20)];
            if (int(V) == 16)
            {
                Vertex.UV0 = Point(P.Y, -P.X);
                Vertex.UV1.X = 5;
            }
        }
        else if (Shader == TEXT("visor"))
            Pigment = VisorFinish(FMath::RoundToInt32(U), P);
        else if (Shader == TEXT("fall"))
        {
            Pigment = FLinearColor(.36f, .85f, 1);
            Vertex.UV1.X = 11;
        }
        Vertex.Color = Pigment.ToFColor(false);
    }
    return true;
}

void FIsland::Model(USceneComponent* Root, const FString& Key, int Finish, Prop* Details)
{
    FProcMeshSection Batch;
    for (const auto& V : Array(Child(Meta, TEXT("models")), Key))
    {
        const Obj Data = V->AsObject();
        const FString Name = Str(Data, TEXT("name"));
        const bool Screen = Details && (Name == TEXT("Screen") || Name == TEXT("Weave")),
                   Rotor = Details && Name == TEXT("Rotor");
        if (Screen || Rotor || Key.StartsWith(TEXT("coast_")))
        {
            FProcMeshSection PartMesh;
            Append(PartMesh, Data, Rotor ? FTransform::Identity : Rest(Data), Finish);
            Mesh* M = SectionMesh(Root, PartMesh, !Screen && Name != TEXT("Tide") && Name != TEXT("Meadow"));
            if (Screen) Details->Screen = M;
            if (Rotor && M)
            {
                Details->Rotor = M;
                M->SetRelativeTransform(Rest(Data));
            }
        }
        else
            Append(Batch, Data, Rest(Data), Finish);
    }
    SectionMesh(Root, Batch);
}

UTexture2D* FIsland::Picture(const FString& Path)
{
    if (auto P = Images.Find(Path)) return *P;
    TArray<uint8> Data;
    if (!FFileHelper::LoadFileToArray(Data, *Path)) return nullptr;
    UTexture2D* Tex = FImageUtils::ImportBufferAsTexture2D(Data);
    if (Tex)
    {
        Owner->Resources.Add(Tex);
        Images.Add(Path, Tex);
    }
    return Tex;
}

void FIsland::SetScreen(Mesh* Screen, UTexture2D* Image)
{
    if (!Screen || !Image) return;
    auto* Instance = UMaterialInstanceDynamic::Create(Display, Owner);
    Instance->SetTextureParameterValue(TEXT("Picture"), Image);
    Screen->SetMaterial(0, Instance);
}

void FIsland::BuildActor(Citizen& Person)
{
    Destroy(Person.Root);
    Person.Parts.Reset();
    Person.Root = Layer();
    Fabric.Reset();
    const int Outfit = Person.Kind == TEXT("player") ? FMath::Clamp(int(Num(Settings, TEXT("outfit"))), 0, 3) : 0;
    const auto& Row = Array(Meta, TEXT("outfits"))[Outfit]->AsArray();
    for (const auto& V : Row)
        Fabric.Add(Dye(V->AsString()));
    if (Person.Kind == TEXT("player"))
    {
        for (const FString Key : {TEXT("hair"), TEXT("skin")})
        {
            int Choice = Num(Settings, Key);
            if (!Array(Meta, Key).IsValidIndex(Choice)) continue;
            int Slot = Key == TEXT("hair") ? 8 : 11;
            for (const auto& V : Array(Meta, Key)[Choice]->AsArray())
                Fabric[Slot++] = Dye(V->AsString());
        }
    }
    for (const auto& V : Array(Child(Meta, TEXT("models")), Person.Kind))
    {
        const Obj Data = V->AsObject();
        FProcMeshSection Piece;
        if (!Append(Piece, Data, FTransform::Identity, 0))
        {
            Fail(TEXT("Invalid character surface"));
            return;
        }
        Person.Parts.Add({Str(Data, TEXT("name")), Rest(Data), SectionMesh(Person.Root, Piece)});
        if (Person.Parts.Last().Name == TEXT("PuffinWatch") && Flag(Settings, TEXT("watch")))
            RefreshWrist(Person.Parts.Last().Node);
    }
    if (Person.Kind == TEXT("player")) DyeOutfit();
    const Obj Clips = Child(Child(Meta, TEXT("clips")), Person.Kind);
    const int64 Stride = (Person.Parts.Num() + 1) * 11 * sizeof(float);
    for (const auto& It : Clips->Values)
    {
        const List& A = It.Value->AsArray();
        const int64 Offset = At(A, 0);
        int Count = At(A, 1);
        if (Offset < 4 || Offset % 4 || Count < 1 || Offset + Stride * Count > Geometry.Num() || At(A, 2) <= 0)
        {
            Fail(TEXT("Invalid animation stream"));
            return;
        }
        Person.Clips.Add(FString(It.Key),
                         {reinterpret_cast<const float*>(Geometry.GetData() + Offset), Count, At(A, 2)});
    }
    Animate(Person, TEXT("idle"), 0.);
}

void FIsland::Animate(Citizen& Person, const FString& Clip, double Dt)
{
    const Track* Anim = Person.Clips.Find(Clip);
    if (!Anim) Anim = Person.Clips.Find(TEXT("idle"));
    if (!Anim) return;
    if (Person.Action != Clip)
    {
        Person.Phase = 0.;
        Person.Action = Clip;
    }
    Person.Phase = FMath::Fmod(Person.Phase + Dt / Anim->Duration, 1.);
    const double Step = Person.Phase * Anim->Count;
    const int Frame = FMath::FloorToInt(Step);
    const int Count = Person.Parts.Num();
    const float* A = Anim->Data + Frame * (Count + 1) * 11;
    const float* B = Anim->Data + ((Frame + 1) % Anim->Count) * (Count + 1) * 11;
    int Hat = Num(Settings, TEXT("hat")) - 1;
    if (Hat < 0) Hat = Num(Settings, TEXT("outfit"));
    for (int I = 0; I <= Count; ++I, A += 11, B += 11)
    {
        FTransform T;
        T.Blend(Decode(A), Decode(B), Step - Frame);
        if (I == Count)
        {
            Person.Socket = T;
            break;
        }
        Part& Body = Person.Parts[I];
        bool Show = A[10] > .5f;
        if (Person.Kind == TEXT("player"))
        {
            if (Body.Name == TEXT("Visor")) Show = Flag(Settings, TEXT("visor"));
            if (Body.Name == TEXT("PuffinWatch")) Show = Flag(Settings, TEXT("watch"));
            if (Body.Name == TEXT("HatPost")) Show = Hat == 0;
            if (Body.Name == TEXT("HatBow")) Show = Hat == 1;
            if (Body.Name == TEXT("HatSprout") || Body.Name == TEXT("Daisy")) Show = Hat == 2;
            if (Body.Name == TEXT("HatStraw")) Show = Hat == 3;
            if (Body.Name == TEXT("Locks")) Show = Hat == 0 || Hat == 3;
            if (Body.Name == TEXT("LocksFree")) Show = Hat != 0 && Hat != 3;
        }
        Body.Node->SetVisibility(Show);
        if (Show) Body.Node->SetRelativeTransform(T);
    }
}
} // namespace Bay
