#include "Meridian.h"

#include "Components/SceneComponent.h"
#include "Engine/World.h"
#include "HAL/FileManager.h"
#include "Materials/MaterialInterface.h"
#include "Misc/CommandLine.h"
#include "Misc/Parse.h"
#include "ProceduralMeshComponent.h"
#include "Serialization/Archive.h"
#include "SceneView.h"
#include "SceneViewExtension.h"

namespace
{
    // Godot foliage and cloth have open back faces. A two-sided rasterizer
    // for this world lets us submit the source triangles exactly once.
    class FSurveyView final : public FWorldSceneViewExtension
    {
    public:
        FSurveyView(const FAutoRegister& AutoRegister, UWorld* World)
            : FWorldSceneViewExtension(AutoRegister, World)
        {
        }

        virtual void SetupView(FSceneViewFamily&, FSceneView& View) override
        {
            View.bRenderSceneTwoSided = true;
        }
    };

    // MRD1 is a little-endian stream of 32-bit floats and explicit RGBA bytes.
    struct FStoredVertex
    {
        float X, Y, Z;
        uint8 R, G, B, A;
    };
    static_assert(sizeof(FStoredVertex) == 16);

    FVector ToUnreal(float X, float Y, float Z)
    {
        return FVector(-double(Z), double(X), double(Y));
    }

    bool IsValidPosition(const FVector& Position)
    {
        return !Position.ContainsNaN() && Position.GetAbsMax() < 1.e6;
    }

    // A single procedural component per exported prop would be expensive. Group
    // adjacent geometry into bounded batches, each with one material and draw.
    class FSurveyBatch
    {
    public:
        FSurveyBatch(UWorld* World, UMaterialInterface* InMaterial)
            : Material(InMaterial)
        {
            Geometry = World->SpawnActor<AActor>();
            USceneComponent* Anchor = NewObject<USceneComponent>(Geometry);
            Anchor->SetMobility(EComponentMobility::Static);
            Geometry->SetRootComponent(Anchor);
            Anchor->RegisterComponent();
        }

        bool Add(FArchive& Input, bool bSkipDome)
        {
            if (Input.TotalSize() - Input.Tell() < 8)
            {
                return false;
            }
            uint32 VertexCount, IndexCount;
            Input << VertexCount << IndexCount;
            const int64 Bytes = sizeof(FStoredVertex) * int64(VertexCount) + sizeof(uint32) * int64(IndexCount);
            if (Input.IsError() || !VertexCount || !IndexCount || IndexCount % 3 ||
                VertexCount > 4000000 || IndexCount > 24000000 ||
                Bytes > Input.TotalSize() - Input.Tell())
            {
                return false;
            }

            if (bSkipDome)
            {
                Input.Seek(Input.Tell() + Bytes);
                return !Input.IsError();
            }
            if (Section.ProcVertexBuffer.Num() + VertexCount > 65536 ||
                Section.ProcIndexBuffer.Num() + IndexCount > 393216)
            {
                Flush();
            }
            Vertices.SetNumUninitialized(VertexCount, EAllowShrinking::No);
            Input.Serialize(Vertices.GetData(), sizeof(FStoredVertex) * VertexCount);
            const int32 FirstIndex = Section.ProcIndexBuffer.AddUninitialized(IndexCount);
            uint32* Indices = Section.ProcIndexBuffer.GetData() + FirstIndex;
            Input.Serialize(Indices, sizeof(uint32) * IndexCount);
            if (Input.IsError())
            {
                return false;
            }

            const uint32 Offset = Section.ProcVertexBuffer.Num();
            const int32 FirstVertex = Section.ProcVertexBuffer.AddDefaulted(VertexCount);
            FProcMeshVertex* Output = Section.ProcVertexBuffer.GetData() + FirstVertex;
            for (const FStoredVertex& Stored : Vertices)
            {
                const FVector Position = ToUnreal(Stored.X, Stored.Y, Stored.Z);
                if (!IsValidPosition(Position))
                {
                    return false;
                }
                FProcMeshVertex& V = *Output++;
                V.Position = Position * 100.;
                V.Color = FColor(Stored.R, Stored.G, Stored.B, Stored.A);
                Section.SectionLocalBox += V.Position;
            }
            for (uint32 I = 0; I < IndexCount; ++I)
            {
                if (Indices[I] >= VertexCount)
                {
                    return false;
                }
                Indices[I] += Offset;
            }
            TotalVertices += VertexCount;
            SourceTriangles += IndexCount / 3;
            return true;
        }

        void Flush()
        {
            if (Section.ProcVertexBuffer.IsEmpty())
            {
                return;
            }
            UProceduralMeshComponent* Mesh = NewObject<UProceduralMeshComponent>(Geometry);
            Mesh->SetupAttachment(Geometry->GetRootComponent());
            Mesh->SetMobility(EComponentMobility::Static);
            Mesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
            Mesh->SetGenerateOverlapEvents(false);
            Mesh->SetCanEverAffectNavigation(false);
            Mesh->SetCastShadow(false);
            Mesh->SetMaterial(0, Material);
            Mesh->SetProcMeshSection(0, Section);
            Mesh->RegisterComponent();
            Section.Reset();
            ++Batches;
        }

        int32 TotalVertices = 0;
        int32 SourceTriangles = 0;
        int32 Batches = 0;

    private:
        UMaterialInterface* Material;
        AActor* Geometry;
        FProcMeshSection Section;
        TArray<FStoredVertex> Vertices;
    };
}

bool AMeridianSurveyor::LoadLandscape(const FString& Path)
{
    const double Start = FPlatformTime::Seconds();
    TUniquePtr<FArchive> File(IFileManager::Get().CreateFileReader(*Path));
    if (!File.IsValid() || File->TotalSize() < 36 || File->TotalSize() > 256LL * 1024 * 1024)
    {
        return false;
    }
    uint32 Signature, MeshCount;
    float X, Y, Z, DX, DY, DZ;
    *File << Signature << X << Y << Z << DX << DY << DZ << VerticalFov << MeshCount;
    const FVector Position = ToUnreal(X, Y, Z);
    const FVector Forward = ToUnreal(DX, DY, DZ);
    if (File->IsError() || Signature != 0x3144524D || !MeshCount || MeshCount > 1000000 ||
        !IsValidPosition(Position) || !IsValidPosition(Forward) || Forward.IsNearlyZero() ||
        !(VerticalFov > 1.f && VerticalFov < 175.f))
    {
        return false;
    }

    UMaterialInterface* Material = LoadObject<UMaterialInterface>(nullptr,
        TEXT("/Engine/EngineDebugMaterials/VertexColorViewMode_ColorOnly.VertexColorViewMode_ColorOnly"));
    if (!Material)
    {
        UE_LOG(LogTemp, Error, TEXT("Meridian requires the engine's unlit vertex-color material."));
        return false;
    }

    MeshVisibility = FSceneViewExtensions::NewExtension<FSurveyView>(GetWorld());
    FString PaintingPath;
    bool bPainted = false;
    if (FParse::Value(FCommandLine::Get(), TEXT("MeridianSky="), PaintingPath))
    {
        bPainted = LoadPaintedSky(PaintingPath);
        if (!bPainted)
        {
            UE_LOG(LogTemp, Warning, TEXT("Meridian could not read %s. Using the final MRD sky mesh."), *PaintingPath);
        }
    }
    FSurveyBatch Geometry(GetWorld(), Material);
    for (uint32 MeshIndex = 0; MeshIndex < MeshCount; ++MeshIndex)
    {
        if (!Geometry.Add(*File, bPainted && MeshIndex + 1 == MeshCount))
        {
            UE_LOG(LogTemp, Error, TEXT("Meridian malformed mesh %u at byte %lld"), MeshIndex, File->Tell());
            return false;
        }
    }
    if (File->Tell() != File->TotalSize() || !File->Close())
    {
        return false;
    }
    Geometry.Flush();
    Home = Position * 100.;
    Heading = Forward.Rotation();
    SetActorLocationAndRotation(Home, Heading);

    UE_LOG(LogTemp, Display, TEXT("Meridian loaded %u meshes, %d vertices, %d triangles, %d batches in %.1f ms. Vertical FOV %.2f."),
        MeshCount, Geometry.TotalVertices, Geometry.SourceTriangles, Geometry.Batches,
        (FPlatformTime::Seconds() - Start) * 1000., VerticalFov);
    return true;
}
