#include "Island.h"

namespace Bay
{
FColor FIsland::ModelColor(int Index) const
{
    static const FColor Colors[] = {Dye(TEXT("1ca58c")).ToFColor(false), Dye(TEXT("ef7057")).ToFColor(false),
                                    Dye(TEXT("eeaa31")).ToFColor(false), Dye(TEXT("5683c4")).ToFColor(false),
                                    Dye(TEXT("ae76b6")).ToFColor(false), Dye(TEXT("f4ecdb")).ToFColor(false)};
    return Colors[FMath::Clamp(Index, 0, 5)];
}

// Rounded slate print bed. The foot, rim and sculpture share one retained
// section and one draw command per visible object.
static void PrintBed(FProcMeshSection& Data)
{
    constexpr int Steps = 48;
    constexpr double Heights[] = {0., 1.25, 4.32, 5.72, 6.4};
    constexpr double Widths[] = {.93, 1., 1., 1., .954};
    const FColor Slate(16, 29, 33), Gold(227, 120, 29), Foot(6, 8, 11);
    auto Add = [&](FVector P, FVector N, FColor Color) {
        auto& V = Data.ProcVertexBuffer.AddDefaulted_GetRef();
        V.Position = P;
        V.Normal = N;
        V.Tangent.TangentX =
            FVector::CrossProduct(N, FMath::Abs(N.Z) > .98 ? FVector::RightVector : FVector::UpVector).GetSafeNormal();
        V.Color = Color;
        Data.SectionLocalBox += P;
    };
    auto Segment = [](int I) {
        const double Angle = UE_DOUBLE_TWO_PI * I / Steps;
        const double X = FMath::Cos(Angle), Y = FMath::Sin(Angle);
        const double Scale = FMath::Pow(FMath::Pow(FMath::Abs(X), 7.) + FMath::Pow(FMath::Abs(Y), 7.), -1. / 7.);
        return FVector(18.5 * X * Scale, 27. * Y * Scale, 0.);
    };
    for (int I = 0; I < Steps; ++I)
    {
        const FVector A = Segment(I), B = Segment(I + 1);
        for (int J = 0; J < 4; ++J)
        {
            const FVector P = A * Widths[J] + FVector(0, 0, Heights[J]);
            const FVector Q = B * Widths[J] + FVector(0, 0, Heights[J]);
            const FVector R = A * Widths[J + 1] + FVector(0, 0, Heights[J + 1]);
            const FVector S = B * Widths[J + 1] + FVector(0, 0, Heights[J + 1]);
            const FVector Normal = FVector::CrossProduct(Q - P, R - P).GetSafeNormal();
            const FColor Color = J == 0 ? Foot : J == 2 ? Gold : Slate;
            const int K = Data.ProcVertexBuffer.Num();
            Add(P, Normal, Color);
            Add(Q, Normal, Color);
            Add(R, Normal, Color);
            Add(S, Normal, Color);
            Data.ProcIndexBuffer.Append(
                {uint32(K), uint32(K + 2), uint32(K + 1), uint32(K + 2), uint32(K + 3), uint32(K + 1)});
        }
        for (int J : {0, 4})
        {
            const FVector Normal = J == 0 ? -FVector::UpVector : FVector::UpVector;
            const FVector C(0., 0., Heights[J]);
            const FColor Color = J == 0 ? Foot : Slate;
            const int K = Data.ProcVertexBuffer.Num();
            Add(C, Normal, Color);
            Add(A * Widths[J] + C, Normal, Color);
            Add(B * Widths[J] + C, Normal, Color);
            Data.ProcIndexBuffer.Append({uint32(K), uint32(K + (J ? 2 : 1)), uint32(K + (J ? 1 : 2))});
        }
    }
}

static TSharedPtr<FProcMeshSection> ReadMiniature(const FString& Path, const Obj& Appearance, FColor Tint)
{
    const int64 Size = IFileManager::Get().FileSize(*Path);
    if (Size < 76 || Size > 1200 * 72 + 4 || (Size - 4) % 72) return {};
    TArray<uint8> Bytes;
    if (!FFileHelper::LoadFileToArray(Bytes, *Path) || Bytes.Num() != Size ||
        FMemory::Memcmp(Bytes.GetData(), "PBM1", 4) != 0)
        return {};
    const int Count = int((Size - 4) / 24);
    const auto* Source = reinterpret_cast<const float*>(Bytes.GetData() + 4);
    auto VectorAt = [Source](int I) { return FVector(-Source[3 * I + 2], Source[3 * I], Source[3 * I + 1]); };
    FBox Bounds(ForceInit);
    for (int I = 0; I < Count; ++I)
    {
        const FVector P = VectorAt(I), N = VectorAt(I + Count);
        if (P.ContainsNaN() || N.ContainsNaN() || P.SizeSquared() > 3.001 ||
            !FMath::IsNearlyEqual(N.SizeSquared(), 1., .0001))
            return {};
        Bounds += P;
    }
    double Angle = Num(Appearance, TEXT("yaw"));
    if (!FMath::IsFinite(Angle)) Angle = 0.;
    FQuat PoseRotation(FVector::UpVector, -Angle);
    if (Flag(Appearance, TEXT("y"))) PoseRotation *= FQuat(FVector::RightVector, -UE_DOUBLE_HALF_PI);
    const FBox Rotated = Bounds.TransformBy(FTransform(PoseRotation));
    const FVector Span = Rotated.GetSize().ComponentMax(FVector(.0001));
    const double Scale = FMath::Min3(31.6 / Span.X, 48.8 / Span.Y, 36.2 / Span.Z);
    const FVector Off =
        -FVector(Rotated.GetCenter().X, Rotated.GetCenter().Y, Rotated.Min.Z) * Scale + FVector(0, 0, 6.5);
    auto Data = MakeShared<FProcMeshSection>();
    Data->ProcVertexBuffer.Reserve(Count + 1100);
    Data->ProcIndexBuffer.Reserve(Count + 1440);
    for (int I = 0; I < Count; ++I)
    {
        auto& V = Data->ProcVertexBuffer.AddDefaulted_GetRef();
        V.Position = PoseRotation.RotateVector(VectorAt(I)) * Scale + Off;
        V.Normal = PoseRotation.RotateVector(VectorAt(I + Count));
        V.Tangent.TangentX =
            FVector::CrossProduct(V.Normal, FMath::Abs(V.Normal.Z) > .98 ? FVector::RightVector : FVector::UpVector)
                .GetSafeNormal();
        V.Color = Tint;
        Data->SectionLocalBox += V.Position;
        Data->ProcIndexBuffer.Add(I + 2 - 2 * (I % 3));
    }
    PrintBed(*Data);
    return Data;
}

static bool Displayable(const FString& Asset, const FString& Extension)
{
    if (Asset.Len() != 32 || (Extension != TEXT("obj") && Extension != TEXT("stl") && Extension != TEXT("3mf")))
        return false;
    for (TCHAR C : Asset)
        if (!FChar::IsHexDigit(C)) return false;
    return true;
}

bool FIsland::Miniature(USceneComponent* Root, const Obj& O)
{
    if (!Root || Str(O, TEXT("kind")) != TEXT("model")) return false;
    const FString Asset = Str(O, TEXT("asset"));
    if (!Displayable(Asset, FPaths::GetExtension(Str(O, TEXT("filename"))).ToLower())) return false;
    auto& Mounts = ModelMounts.FindOrAdd(Asset);
    Mounts.RemoveAll([](const auto& Ref) { return !Ref.IsValid(); });
    Mounts.AddUnique(TWeakObjectPtr<USceneComponent>(Root));
    if (!ModelCache.Contains(Asset) && !MissingModels.Contains(Asset))
    {
        const Obj Appearance = Child(Child(Settings, TEXT("model_looks")), Asset);
        const auto Surface = ReadMiniature(Profile / TEXT("Preview") / TEXT("Models") / (Asset + TEXT(".mini")),
                                           Appearance, ModelColor(int(Num(Appearance, TEXT("paint")))));
        if (Surface)
        {
            if (ModelCache.Num() >= 64)
            {
                auto It = ModelCache.CreateIterator();
                It.RemoveCurrent();
            }
            ModelCache.Add(Asset, Surface);
        }
        else
        {
            ModelQueue.AddUnique(Asset);
            ModelJobs();
        }
    }
    if (const auto* Found = ModelCache.Find(Asset))
    {
        auto* M = SectionMesh(Root, **Found);
        if (!M) return false;
        M->ComponentTags.Add(TEXT("BayMiniature"));
        M->SetVisibility(Root->IsVisible());
        return true;
    }
    return false;
}

void FIsland::DisplayContents(USceneComponent* Root, const FString& Key)
{
    const FString Kind = KindOf(Key);
    if (Kind != TEXT("shelf") && Kind != TEXT("case") && Kind != TEXT("basket")) return;
    const auto Contents = Inside(Key);
    for (int I = 0; I < FMath::Min(Contents.Num(), Kind == TEXT("shelf") ? 6 : 3); ++I)
    {
        const Obj Stored = Item(Contents[I]);
        const FString Type = Str(Stored, TEXT("kind"));
        const List& Dims = Array(Spec(Type), TEXT("size"));
        if (Dims.Num() < 3) continue;
        double Scale =
            FMath::Min(1., FMath::Min3(.37 / FMath::Max(.001, At(Dims, 0)), .365 / FMath::Max(.001, At(Dims, 1)),
                                       .50 / FMath::Max(.001, At(Dims, 2))));
        FVector Location = World({(I % 3 - 1) * .424, .043}, .48 + (I / 3) * .665);
        if (Kind == TEXT("case"))
        {
            Scale *= .59;
            Location = World({(I - 1) * .268, .012}, .164);
        }
        if (Kind == TEXT("basket"))
        {
            Scale *= .54;
            Location = World({(I - 1) * .212, .01}, .416);
        }
        auto* Slot = NewObject<USceneComponent>(Owner);
        Slot->SetupAttachment(Root);
        Slot->SetRelativeTransform(FTransform(FQuat::Identity, Location, FVector(Scale)));
        Slot->RegisterComponent();
        if (Miniature(Slot, Stored)) continue;
        Prop Details;
        Model(Slot, Type, int(Num(Stored, TEXT("style"))), &Details);
        if (Details.Screen && Type == TEXT("photo"))
            SetScreen(Details.Screen,
                      Picture(Profile / TEXT("Objects") / Str(Stored, TEXT("asset")) / TEXT("thumb.png")));
    }
}

void FIsland::RefreshModel(const FString& Asset)
{
    ModelQueue.Remove(Asset);
    ModelCache.Remove(Asset);
    MissingModels.Remove(Asset);
    auto Targets = ModelMounts.FindRef(Asset);
    ModelMounts.Remove(Asset);
    const Obj O =
        Json({{TEXT("kind"), TEXT("model")}, {TEXT("asset"), Asset}, {TEXT("filename"), TEXT("preview.obj")}});
    for (auto& Ref : Targets)
    {
        auto* Root = Ref.Get();
        if (!Root || !Root->IsRegistered()) continue;
        const auto Previous = Root->GetAttachChildren();
        if (Miniature(Root, O))
            for (USceneComponent* ChildNode : Previous)
                if (Cast<Mesh>(ChildNode)) ChildNode->DestroyComponent();
    }
}

void FIsland::ModelJobs()
{
    if (Jobs.FindKey(TEXT("model"))) return;
    if (!PendingModel.IsEmpty())
    {
        const FString Target = PendingModel;
        PendingModel.Reset();
        if (Target == Selected && FilePane == TEXT("model") && Panel == TEXT("Inspect"))
        {
            const FString Asset = Str(Item(Target), TEXT("asset"));
            ModelQueue.Remove(Asset);
            Task(TEXT("model"), Json({{TEXT("asset"), Asset}}));
            return;
        }
    }
    while (!ModelQueue.IsEmpty())
    {
        const FString Asset = ModelQueue.Pop();
        const auto* Targets = ModelMounts.Find(Asset);
        if (!Targets || MissingModels.Contains(Asset) || ModelCache.Contains(Asset) ||
            !Targets->ContainsByPredicate([](const auto& Ref) { return Ref.IsValid(); }))
            continue;
        Task(TEXT("model"), Json({{TEXT("asset"), Asset}, {TEXT("miniature"), true}}));
        return;
    }
}

void FIsland::PaintModel()
{
    if (!ModelStand) return;
    for (USceneComponent* Node : ModelStand->GetAttachChildren())
        if (auto* M = Cast<Mesh>(Node))
            if (auto* SectionData = M->GetProcMeshSection(0))
            {
                const FColor Tint = ModelColor(ModelPaint);
                for (auto& V : SectionData->ProcVertexBuffer)
                    V.Color = Tint;
                M->MarkRenderStateDirty();
            }
}

void FIsland::SaveModelLook()
{
    if (!ModelStand || !Flag(ModelReport, TEXT("miniature"))) return;
    const FString Asset = Str(Item(FileKey), TEXT("asset"));
    ModelSpin = false;
    const Obj Looks = Copy(Child(Settings, TEXT("model_looks")));
    Looks->SetObjectField(Asset, Json({{TEXT("paint"), ModelPaint},
                                       {TEXT("yaw"), FMath::DegreesToRadians(-ModelHeading)},
                                       {TEXT("y"), ModelYUp}}));
    Settings->SetObjectField(TEXT("model_looks"), Looks);
    RefreshModel(Asset);
    Save();
    Toast(TEXT("Miniature updated."));
}
} // namespace Bay
