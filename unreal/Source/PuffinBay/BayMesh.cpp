#include "BayMesh.h"
#include "DynamicMeshBuilder.h"
#include "Materials/Material.h"
#include "PrimitiveSceneProxy.h"
#include "PrimitiveViewRelevance.h"
#include "SceneInterface.h"
#include "SceneManagement.h"
#include "StaticMeshResources.h"

namespace
{
struct FBaySurface
{
    FLocalVertexFactory Factory;
    FStaticMeshVertexBuffers Vertices;
    FDynamicMeshIndexBuffer32 Indices;
    UMaterialInterface* Material;

    FBaySurface(ERHIFeatureLevel::Type Feature, UMaterialInterface* Appearance, const FProcMeshSection& Source)
        : Factory(Feature, "PuffinBay"), Material(Appearance)
    {
        TArray<FDynamicMeshVertex> Packed;
        Packed.Reserve(Source.ProcVertexBuffer.Num());
        for (const auto& V : Source.ProcVertexBuffer)
        {
            auto& Vertex = Packed.Emplace_GetRef(FVector3f(V.Position), FVector3f(V.Tangent.TangentX),
                                                 FVector3f(V.Normal), FVector2f(V.UV0), V.Color);
            Vertex.TextureCoordinate[1] = FVector2f(V.UV1);
            if (V.Tangent.bFlipTangentY) Vertex.TangentZ.Vector.W = -127;
        }
        Indices.Indices = Source.ProcIndexBuffer;
        Vertices.InitFromDynamicVertex(&Factory, Packed, 2);
        BeginInitResource(&Vertices.PositionVertexBuffer);
        BeginInitResource(&Vertices.StaticMeshVertexBuffer);
        BeginInitResource(&Vertices.ColorVertexBuffer);
        BeginInitResource(&Indices);
        BeginInitResource(&Factory);
    }
    ~FBaySurface()
    {
        Factory.ReleaseResource();
        Indices.ReleaseResource();
        Vertices.ColorVertexBuffer.ReleaseResource();
        Vertices.StaticMeshVertexBuffer.ReleaseResource();
        Vertices.PositionVertexBuffer.ReleaseResource();
    }
};

class FBayProxy final : public FPrimitiveSceneProxy
{
    FMaterialRelevance Materials;
    TArray<TUniquePtr<FBaySurface>> Surfaces;

public:
    explicit FBayProxy(UBayMesh* Source)
        : FPrimitiveSceneProxy(Source), Materials(Source->GetMaterialRelevance(GetScene().GetShaderPlatform()))
    {
        for (int I = 0; I < Source->GetNumSections(); ++I)
        {
            const auto* Section = Source->GetProcMeshSection(I);
            UMaterialInterface* Look = Source->GetMaterial(I);
            if (Section && Look && Section->bSectionVisible && !Section->ProcIndexBuffer.IsEmpty())
                Surfaces.Add(MakeUnique<FBaySurface>(GetScene().GetFeatureLevel(), Look, *Section));
        }
    }

    void DrawStaticElements(FStaticPrimitiveDrawInterface* PDI) override
    {
        PDI->ReserveMemoryForMeshes(Surfaces.Num());
        for (const auto& Surface : Surfaces)
        {
            FMeshBatch Batch;
            Batch.VertexFactory = &Surface->Factory;
            Batch.MaterialRenderProxy = Surface->Material->GetRenderProxy();
            Batch.ReverseCulling = IsLocalToWorldDeterminantNegative();
            Batch.DepthPriorityGroup = SDPG_World;
            Batch.Type = PT_TriangleList;
            Batch.LODIndex = 0;
            auto& Item = Batch.Elements[0];
            Item.FirstIndex = Item.MinVertexIndex = 0;
            Item.MaxVertexIndex = Surface->Vertices.PositionVertexBuffer.GetNumVertices() - 1;
            Item.IndexBuffer = &Surface->Indices;
            Item.NumPrimitives = Surface->Indices.Indices.Num() / 3;
            PDI->DrawMesh(Batch, 1.f);
        }
    }

    FPrimitiveViewRelevance GetViewRelevance(const FSceneView* View) const override
    {
        FPrimitiveViewRelevance Flags;
        Flags.bStaticRelevance = true;
        Flags.bDrawRelevance = IsShown(View);
        Flags.bRenderInMainPass = ShouldRenderInMainPass();
        Flags.bShadowRelevance = IsShadowCast(View);
        Flags.bRenderCustomDepth = ShouldRenderCustomDepth();
        Materials.SetPrimitiveViewRelevance(Flags);
        return Flags;
    }
    bool CanBeOccluded() const override { return !Materials.bDisableDepthTest; }
    SIZE_T GetTypeHash() const override
    {
        static int Tag;
        return reinterpret_cast<SIZE_T>(&Tag);
    }
    uint32 GetMemoryFootprint() const override
    {
        uint32 Size = sizeof(*this) + GetAllocatedSize() + Surfaces.GetAllocatedSize();
        for (auto& S : Surfaces)
            Size += sizeof(FBaySurface) + S->Indices.Indices.GetAllocatedSize();
        return Size;
    }
};
} // namespace

FPrimitiveSceneProxy* UBayMesh::CreateSceneProxy()
{
    return new FBayProxy(this);
}
