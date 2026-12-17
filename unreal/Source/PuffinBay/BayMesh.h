#pragma once
#include "ProceduralMeshComponent.h"
#include "BayMesh.generated.h"

// Island and actor pieces change transform, but their topology is immutable.
// Use a retained draw command for each section. Geometry edits replace the
// entire section and recreate its proxy (no incremental vertex updates).
UCLASS()
class UBayMesh : public UProceduralMeshComponent
{
    GENERATED_BODY()
public:
    FPrimitiveSceneProxy* CreateSceneProxy() override;
};
