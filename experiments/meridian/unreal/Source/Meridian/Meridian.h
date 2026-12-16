#pragma once

#include "CoreMinimal.h"
#include "GameFramework/GameModeBase.h"
#include "GameFramework/Pawn.h"
#include "Meridian.generated.h"

UCLASS()
class AMeridianGameMode final : public AGameModeBase
{
    GENERATED_BODY()
public:
    AMeridianGameMode();
};

UCLASS()
class AMeridianSurveyor final : public APawn
{
    GENERATED_BODY()
public:
    AMeridianSurveyor();
    virtual void BeginPlay() override;
    virtual void Tick(float DeltaSeconds) override;
    virtual void CalcCamera(float DeltaTime, FMinimalViewInfo& OutResult) override;

private:
    TSharedPtr<class FWorldSceneViewExtension, ESPMode::ThreadSafe> MeshVisibility;
    FVector Home = FVector::ZeroVector;
    FRotator Heading = FRotator::ZeroRotator;
    float VerticalFov = 55.f;
    float TravelSpeed = 750.f;
    FString CapturePath;
    int32 ControlCheck = -1;
    void VerifyControls();
    int32 Draws = 0;
    bool bSweep = false;
    void CountDraw(class FViewport* DrawnViewport);
    int32 WarmupFrames = 180;
    int32 ProbeFrames = 0;
    double LastTimestamp = 0;
    TArray<double> FrameTimes;
    bool bAwaitingImage = false;
    bool LoadPaintedSky(const FString& Path);
    bool LoadLandscape(const FString& Path);
    void MoveSurveyor(float DeltaSeconds);
    void RunProbe();
};
