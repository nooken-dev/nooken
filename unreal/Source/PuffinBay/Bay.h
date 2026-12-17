#pragma once
#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"
#include "GameFramework/Pawn.h"
#include "GameFramework/HUD.h"
#include "Bay.generated.h"

namespace Bay
{
struct FIsland;
}

UCLASS()
class APuffinBayGameMode : public AGameModeBase
{
    GENERATED_BODY()
public:
    APuffinBayGameMode();
};

UCLASS()
class ABayPlayer : public APawn
{
    GENERATED_BODY()
public:
    ABayPlayer();
    virtual void BeginPlay() override;
    virtual void EndPlay(const EEndPlayReason::Type Reason) override;
    virtual void Tick(float DeltaSeconds) override;
    virtual void CalcCamera(float DeltaTime, FMinimalViewInfo& View) override;
    TSharedPtr<Bay::FIsland> Game;
    UPROPERTY(Transient)
    TArray<TObjectPtr<UObject>> Resources;
};

UCLASS()
class ABayHUD : public AHUD
{
    GENERATED_BODY()
public:
    virtual void DrawHUD() override;
};
