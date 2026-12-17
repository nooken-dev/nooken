#include "Island.h"
#include "Async/Async.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"

namespace Bay
{
struct FIsland::FModelBuild
{
    FProcMeshSection Surface;
    TAtomic<bool> Finished{false};
    bool Good = false;
};

void FIsland::PrepareModel(const Obj& Report)
{
    const FString Asset = Str(Item(FileKey), TEXT("asset"));
    const FString Path = Profile / TEXT("Preview") / TEXT("Models") / (Asset + TEXT(".positions"));
    const int Triangles = int(Num(Report, TEXT("triangles")));
    if (Asset.Len() != 32 || Triangles < 1 || Triangles > 500000 ||
        IFileManager::Get().FileSize(*Path) != int64(Triangles) * 72)
    {
        FileStatus = TEXT("The model preview is incomplete.");
        return;
    }
    ModelReport = Report;
    FileStatus = TEXT("Preparing the model…");
    ModelBuild = MakeShared<FModelBuild>();
    // The worker builds inert geometry only. No UObject is read or touched
    // off the game thread and a superseded preview can't attach itself later.
    (void)Async(EAsyncExecution::ThreadPool, [Build = ModelBuild, Path, Triangles, Tint = ModelColor(ModelPaint)]() {
        TArray<uint8> Data;
        if (FFileHelper::LoadFileToArray(Data, *Path) && Data.Num() == Triangles * 72)
        {
            auto& Surface = Build->Surface;
            const int Count = Triangles * 3;
            const float* Positions = reinterpret_cast<const float*>(Data.GetData());
            const float* Normals = Positions + Count * 3;
            Surface.ProcVertexBuffer.AddDefaulted(Count);
            Surface.ProcIndexBuffer.SetNumUninitialized(Count);
            Build->Good = true;
            for (int I = 0; I < Count; ++I)
            {
                auto& Vertex = Surface.ProcVertexBuffer[I];
                const int Offset = 3 * I;
                Vertex.Position = FVector(-Positions[Offset + 2], Positions[Offset], Positions[Offset + 1]);
                Vertex.Normal = FVector(-Normals[Offset + 2], Normals[Offset], Normals[Offset + 1]);
                if (Vertex.Position.ContainsNaN() || Vertex.Normal.ContainsNaN() || Vertex.Position.GetAbsMax() > 1.01)
                {
                    Build->Good = false;
                    break;
                }
                Vertex.Tangent.TangentX =
                    FVector::CrossProduct(Vertex.Normal,
                                          FMath::Abs(Vertex.Normal.Z) > .98 ? FVector::RightVector : FVector::UpVector)
                        .GetSafeNormal();
                Vertex.Color = Tint;
                Surface.SectionLocalBox += Vertex.Position;
                Surface.ProcIndexBuffer[I] = I + 2 - 2 * (I % 3);
            }
        }
        Build->Finished.Store(true);
    });
}

void FIsland::PrintProof()
{
    if (Proof)
    {
        Owner->Resources.Remove(Proof);
        Proof = nullptr;
    }
    if (!PrintRecipe) return;
    UTexture2D* Original = Picture(Profile / TEXT("Objects") / Str(PrintRecipe, TEXT("asset")) / TEXT("preview.png"));
    if (!Original || !Original->GetPlatformData() || Original->GetPlatformData()->Mips.IsEmpty()) return;
    if (Original->GetPixelFormat() != PF_B8G8R8A8 && Original->GetPixelFormat() != PF_R8G8B8A8) return;
    auto& Mip = Original->GetPlatformData()->Mips[0];
    const int Width = Mip.SizeX, HeightPx = Mip.SizeY;
    if (Width < 1 || HeightPx < 1 || Mip.BulkData.GetBulkDataSize() != int64(Width) * HeightPx * 4) return;
    const int Rotation = int(Num(PrintRecipe, TEXT("rotation"))) % 4;
    const int W = Rotation % 2 ? HeightPx : Width, H = Rotation % 2 ? Width : HeightPx;
    const FString Shape = Str(PrintRecipe, TEXT("shape")), Finish = Str(PrintRecipe, TEXT("finish"));
    const double Ratio = Shape == TEXT("square")      ? 1.
                         : Shape == TEXT("portrait")  ? .8
                         : Shape == TEXT("landscape") ? 1.5
                         : Shape == TEXT("wide")      ? 16. / 9.
                                                      : double(W) / H;
    const int CW = FMath::Clamp(FMath::RoundToInt(H * Ratio), 1, W);
    const int CH = FMath::Clamp(FMath::RoundToInt(W / Ratio), 1, H);
    const double Scale = FMath::Min(480. / CW, 300. / CH);
    const int U = FMath::Max(1, FMath::RoundToInt(CW * Scale)), V = FMath::Max(1, FMath::RoundToInt(CH * Scale));
    TArray<uint8> Data;
    Data.SetNumUninitialized(U * V * 4);
    const FColor* Input = static_cast<const FColor*>(Mip.BulkData.LockReadOnly());
    auto Byte = [](float X) { return uint8(FMath::Clamp(FMath::RoundToInt(X), 0, 255)); };
    if (Input)
    {
        for (int Y = 0; Y < V; ++Y)
            for (int X = 0; X < U; ++X)
            {
                const int PX = (W - CW) / 2 + X * CW / U, PY = (H - CH) / 2 + Y * CH / V;
                const int SX = Rotation == 1   ? PY
                               : Rotation == 2 ? Width - 1 - PX
                               : Rotation == 3 ? Width - 1 - PY
                                               : PX;
                const int SY = Rotation == 1   ? HeightPx - 1 - PX
                               : Rotation == 2 ? HeightPx - 1 - PY
                               : Rotation == 3 ? PX
                                               : PY;
                FColor Color = Input[SY * Width + SX];
                if (Original->GetPixelFormat() == PF_R8G8B8A8) Swap(Color.R, Color.B);
                const float Luma = .299f * Color.R + .587f * Color.G + .114f * Color.B;
                if (Finish == TEXT("mono")) Color = FColor(Byte(Luma), Byte(Luma), Byte(Luma), Color.A);
                if (Finish == TEXT("honey"))
                    Color = FColor(Byte(Color.R * 1.08f + 10), Byte(Color.G * 1.01f + 4), Byte(Color.B * .86f + 4),
                                   Color.A);
                if (Finish == TEXT("blue"))
                    Color = FColor(Byte(Color.R * .89f), Byte(Color.G * 1.02f + 4), Byte(Color.B * 1.1f + 8), Color.A);
                if (Finish == TEXT("paper"))
                    Color = FColor(Byte(Luma * 1.02f + 26), Byte(Luma * .88f + 17), Byte(Luma * .78f + 8), Color.A);
                FMemory::Memcpy(Data.GetData() + (Y * U + X) * 4, &Color, 4);
            }
    }
    Mip.BulkData.Unlock();
    if (!Input) return;
    Proof =
        UTexture2D::CreateTransient(U, V, PF_B8G8R8A8, NAME_None, TConstArrayView64<uint8>(Data.GetData(), Data.Num()));
    if (Proof)
    {
        Proof->SRGB = true;
        Proof->UpdateResource();
        Owner->Resources.Add(Proof);
    }
}

void FIsland::UpdateFiles()
{
    if (FileKey.IsEmpty()) return;
    if (FilePane.IsEmpty() || Panel != TEXT("Inspect") || Selected != FileKey || !Item(FileKey))
    {
        if (TrayBrowser && App != TEXT("web")) AppResult(TEXT("web"), Command(TEXT("web"), TEXT("hide")));
        TrayBrowser = false;
        FileKey.Reset();
        FilePane.Reset();
        FileChoices.Reset();
        ModelBuild.Reset();
        ModelReport.Reset();
        PrintRecipe.Reset();
        Destroy(ModelStand);
        if (Proof)
        {
            Owner->Resources.Remove(Proof);
            Proof = nullptr;
        }
        return;
    }
    int W = 0, H = 0;
    PC->GetViewportSize(W, H);
    if (W < 1 || H < 1) return;
    const double HudScale = FMath::Max(.35, FMath::Min(H / 900., W / 1280.));
    if (TrayBrowser && Entry)
    {
        if (TraySize != FIntPoint::ZeroValue)
        {
            AppResult(TEXT("web"), Command(TEXT("web"), TEXT("hide")));
            TraySize = FIntPoint::ZeroValue;
        }
        return;
    }
    if (TrayBrowser && TraySize != FIntPoint(W, H))
    {
        const List Rect = Rows({0, 0, FMath::Max(1, int(W - 485. * HudScale)), H});
        AppResult(TEXT("web"),
                  Command(TEXT("web"), TraySize == FIntPoint::ZeroValue ? TEXT("show") : TEXT("resize"), {}, 0, Rect));
        TraySize = FIntPoint(W, H);
    }
    if (FilePane != TEXT("model")) return;
    if (ModelBuild && ModelBuild->Finished.Load())
    {
        if (ModelBuild->Good)
        {
            ModelStand = Layer();
            SectionMesh(ModelStand, ModelBuild->Surface, false);
            FileStatus.Reset();
            ModelAt = Elapsed;
        }
        else
            FileStatus = TEXT("This preview could not be opened.");
        ModelBuild.Reset();
    }
    if (!ModelStand) return;
    if (ModelSpin) ModelHeading += FMath::Min(.05, Elapsed - ModelAt) * 38.;
    ModelAt = Elapsed;
    const FQuat Facing = (Look - Eye).Rotation().Quaternion();
    const double HeightAtStand = 2. * 145. * FMath::Tan(FMath::DegreesToRadians(39.8 * .5));
    const double Offset = HeightAtStand * .5 * 470. * HudScale / H;
    const FVector Location = Eye + Facing.RotateVector(FVector(145., -Offset, 0.));
    const double Size = HeightAtStand * .27 * ModelScale;
    FQuat Rotation = Facing * FRotator(ModelTilt, ModelHeading, 0.).Quaternion();
    if (ModelYUp) Rotation *= FQuat(FVector::RightVector, -UE_DOUBLE_HALF_PI);
    ModelStand->SetWorldTransform(FTransform(Rotation, Location, FVector(Size)));
}
} // namespace Bay
