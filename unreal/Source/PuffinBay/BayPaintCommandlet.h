#pragma once
#include "CoreMinimal.h"
#include "Commandlets/Commandlet.h"
#include "BayPaintCommandlet.generated.h"

// Generates the small set of shared cookable materials from source.
UCLASS()
class UBayPaintCommandlet : public UCommandlet
{
    GENERATED_BODY()
public:
    virtual int32 Main(const FString& Params) override;
};
