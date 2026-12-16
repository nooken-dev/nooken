#include "Meridian.h"

#include "Camera/CameraTypes.h"
#include "Components/SceneComponent.h"
#include "Engine/GameViewportClient.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/PlayerInput.h"
#include "HAL/FileManager.h"
#include "InputCoreTypes.h"
#include "InputKeyEventArgs.h"
#include "Misc/CommandLine.h"
#include "Misc/Parse.h"
#include "Misc/Paths.h"
#include "Modules/ModuleManager.h"
#include "RenderingThread.h"
#include "RHICommandList.h"
#include "UnrealClient.h"

IMPLEMENT_PRIMARY_GAME_MODULE(FDefaultGameModuleImpl, Meridian, "Meridian");

namespace
{
    // Synchronize only at the boundaries of a benchmark, never during play.
    void FinishSubmittedFrames()
    {
        ENQUEUE_RENDER_COMMAND(MeridianFrameBoundary)([](FRHICommandListImmediate& Commands)
        {
            Commands.SubmitAndBlockUntilGPUIdle();
        });
        FlushRenderingCommands();
    }
}

AMeridianGameMode::AMeridianGameMode()
{
    DefaultPawnClass = AMeridianSurveyor::StaticClass();
}

AMeridianSurveyor::AMeridianSurveyor()
{
    PrimaryActorTick.bCanEverTick = true;
    SetRootComponent(CreateDefaultSubobject<USceneComponent>(TEXT("SurveyCamera")));
    bUseControllerRotationYaw = false;
}

void AMeridianSurveyor::BeginPlay()
{
    Super::BeginPlay();
    FString Path;
    if (!FParse::Value(FCommandLine::Get(), TEXT("MeridianScene="), Path))
    {
        Path = FPaths::ProjectContentDir() / TEXT("Meridian/Landscape.mrd");
    }
    if (!LoadLandscape(Path))
    {
        UE_LOG(LogTemp, Error, TEXT("Meridian could not open a valid MRD1 landscape at %s"), *Path);
        FPlatformMisc::RequestExitWithStatus(false, 2);
        return;
    }
    // Colors are baked to sRGB by the shared exporter. Bypass cinematic color
    // grading and exposure; DisplayGamma=1 in this project preserves those bytes.
    if (UGameViewportClient* Viewport = GetWorld()->GetGameViewport())
    {
        Viewport->EngineShowFlags.SetPostProcessing(false);
        Viewport->EngineShowFlags.SetTonemapper(false);
        Viewport->EngineShowFlags.SetEyeAdaptation(false);
        Viewport->EngineShowFlags.SetMotionBlur(false);
        Viewport->EngineShowFlags.SetBloom(false);
    }
    if (APlayerController* PC = Cast<APlayerController>(GetController()))
    {
        PC->SetViewTarget(this);
        PC->SetInputMode(FInputModeGameOnly());
    }

    FParse::Value(FCommandLine::Get(), TEXT("MeridianShot="), CapturePath);
    FParse::Value(FCommandLine::Get(), TEXT("MeridianWarmup="), WarmupFrames);
    FParse::Value(FCommandLine::Get(), TEXT("MeridianFrames="), ProbeFrames);
    if (!CapturePath.IsEmpty() && ProbeFrames <= 0)
    {
        ProbeFrames = 1;
    }
    WarmupFrames = FMath::Clamp(WarmupFrames, 1, 100000);
    ProbeFrames = FMath::Clamp(ProbeFrames, 0, 1000000);
    FrameTimes.Reserve(ProbeFrames);
    if (ProbeFrames)
    {
        bSweep = FParse::Param(FCommandLine::Get(), TEXT("MeridianSweep"));
        if (FParse::Param(FCommandLine::Get(), TEXT("MeridianVerifyControls")))
        {
            ControlCheck = 0;
        }
        UGameViewportClient::OnViewportRendered().AddUObject(this, &AMeridianSurveyor::CountDraw);
    }
}

void AMeridianSurveyor::CalcCamera(float DeltaTime, FMinimalViewInfo& OutResult)
{
    OutResult.Location = GetActorLocation();
    OutResult.Rotation = GetActorRotation();
    OutResult.bConstrainAspectRatio = false;
    OutResult.AspectRatioAxisConstraint = AspectRatio_MaintainYFOV;
    // Unreal expects a horizontal FOV at a reference aspect ratio. A square
    // reference makes both angles equal while keeping vertical framing on resize.
    OutResult.AspectRatio = 1.f;
    OutResult.FOV = VerticalFov;
    OutResult.DesiredFOV = VerticalFov;
}

void AMeridianSurveyor::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    if (ControlCheck >= 0)
    {
        VerifyControls();
    }
    else if (ProbeFrames > 0)
    {
        RunProbe();
    }
    else
    {
        MoveSurveyor(DeltaSeconds);
    }
}

void AMeridianSurveyor::MoveSurveyor(float DeltaSeconds)
{
    APlayerController* PC = Cast<APlayerController>(GetController());
    if (!PC)
    {
        return;
    }
    if (PC->WasInputKeyJustPressed(EKeys::Escape))
    {
        FPlatformMisc::RequestExit(false);
        return;
    }
    if (PC->WasInputKeyJustPressed(EKeys::Home) || PC->WasInputKeyJustPressed(EKeys::R))
    {
        SetActorLocationAndRotation(Home, Heading);
        TravelSpeed = 750.f;
        return;
    }
    if (PC->WasInputKeyJustPressed(EKeys::MouseScrollUp))
    {
        TravelSpeed = FMath::Min(TravelSpeed * 1.25f, 20000.f);
    }
    if (PC->WasInputKeyJustPressed(EKeys::MouseScrollDown))
    {
        TravelSpeed = FMath::Max(TravelSpeed * 0.8f, 50.f);
    }

    const auto Axis = [PC](FKey Positive, FKey Negative)
    {
        return int32(PC->IsInputKeyDown(Positive)) - int32(PC->IsInputKeyDown(Negative));
    };
    float DX = 0.f, DY = 0.f;
    if (PC->PlayerInput && PC->IsInputKeyDown(EKeys::RightMouseButton))
    {
        DX = PC->PlayerInput->GetRawKeyValue(EKeys::MouseX);
        DY = PC->PlayerInput->GetRawKeyValue(EKeys::MouseY);
    }
    FRotator Rotation = GetActorRotation();
    Rotation.Yaw += DX * 0.18 + Axis(EKeys::Right, EKeys::Left) * DeltaSeconds * 70.;
    Rotation.Pitch = FMath::Clamp(Rotation.Pitch + DY * 0.18 + Axis(EKeys::Up, EKeys::Down) * DeltaSeconds * 60., -89.5, 89.5);
    const FVector Forward = Rotation.Vector();
    const FVector Right = FVector::CrossProduct(FVector::UpVector, Forward).GetSafeNormal();
    const FVector Direction = Forward * Axis(EKeys::W, EKeys::S) + Right * Axis(EKeys::D, EKeys::A)
                            + FVector::UpVector * Axis(EKeys::E, EKeys::Q);
    const double Speed = TravelSpeed * (PC->IsInputKeyDown(EKeys::LeftShift) ? 4. : 1.);
    SetActorLocationAndRotation(GetActorLocation() + Direction.GetSafeNormal() * Speed * FMath::Min(DeltaSeconds, 0.1f), Rotation);
}

// Only the offscreen smoke test opts in. Input is local to this player
// controller. No Windows cursor movement or operating-system input events.
void AMeridianSurveyor::VerifyControls()
{
    APlayerController* PC = Cast<APlayerController>(GetController());
    if (!PC)
    {
        UE_LOG(LogTemp, Error, TEXT("Meridian control check has no local player."));
        FPlatformMisc::RequestExitWithStatus(false, 5);
        return;
    }
    const auto Key = [PC](FKey K, EInputEvent Action, float Value)
    {
        PC->InputKey(FInputKeyEventArgs::CreateSimulated(K, Action, Value));
    };
    MoveSurveyor(1.f / 60.f);
    const bool AtHome = Home.Equals(GetActorLocation(), 0.1);
    const bool FacingHome = Heading.Equals(GetActorRotation(), 0.1);
    bool Passed = true;
    switch (ControlCheck++)
    {
    case 0:
        Key(EKeys::W, IE_Pressed, 1.f);
        Key(EKeys::Right, IE_Pressed, 1.f);
        break;
    case 1:
        Passed = !AtHome && !FacingHome;
        Key(EKeys::W, IE_Released, 0.f);
        Key(EKeys::Right, IE_Released, 0.f);
        Key(EKeys::R, IE_Pressed, 1.f);
        break;
    case 2:
        Passed = AtHome && FacingHome;
        Key(EKeys::R, IE_Released, 0.f);
        Key(EKeys::RightMouseButton, IE_Pressed, 1.f);
        Key(EKeys::MouseX, IE_Axis, 20.f);
        Key(EKeys::MouseY, IE_Axis, 10.f);
        break;
    default:
        Passed = AtHome && !FacingHome;
        Key(EKeys::RightMouseButton, IE_Released, 0.f);
        if (Passed)
        {
            SetActorLocationAndRotation(Home, Heading);
            ControlCheck = -1;
            UE_LOG(LogTemp, Display, TEXT("Meridian controls verified: movement, arrow turn, reset and right-drag."));
        }
        break;
    }
    if (!Passed)
    {
        UE_LOG(LogTemp, Error, TEXT("Meridian control check failed at stage %d."), ControlCheck);
        FPlatformMisc::RequestExitWithStatus(false, 5);
    }
}

void AMeridianSurveyor::CountDraw(FViewport* DrawnViewport)
{
    const UGameViewportClient* Game = GetWorld()->GetGameViewport();
    if (Game && Game->Viewport == DrawnViewport)
    {
        ++Draws;
    }
}

void AMeridianSurveyor::RunProbe()
{
    if (bAwaitingImage)
    {
        if (!FScreenshotRequest::IsScreenshotRequested())
        {
            const bool Saved = IFileManager::Get().FileSize(*CapturePath) > 0;
            UE_LOG(LogTemp, Display, TEXT("Meridian capture %s at %s"), Saved ? TEXT("complete") : TEXT("failed"), *CapturePath);
            FPlatformMisc::RequestExitWithStatus(false, Saved ? 0 : 3);
        }
        return;
    }
    if (WarmupFrames > 0)
    {
        if (--WarmupFrames == 0)
        {
            FinishSubmittedFrames();
            Draws = 0;
            LastTimestamp = FPlatformTime::Seconds();
        }
        return;
    }

    if (FrameTimes.Num() + 1 == ProbeFrames)
    {
        FinishSubmittedFrames();
    }
    const double Now = FPlatformTime::Seconds();
    FrameTimes.Add((Now - LastTimestamp) * 1000.);
    LastTimestamp = Now;
    if (FrameTimes.Num() < ProbeFrames)
    {
        if (bSweep)
        {
            const double Phase = UE_TWO_PI * FrameTimes.Num() / ProbeFrames;
            const FVector Right = FVector::CrossProduct(FVector::UpVector, Heading.Vector()).GetSafeNormal();
            const FVector Offset = Right * (130. * FMath::Sin(Phase)) + FVector::UpVector * (30. * (1. - FMath::Cos(Phase)));
            SetActorLocationAndRotation(Home + Offset, Heading + FRotator(0., -7. * FMath::Sin(Phase), 0.));
        }
        return;
    }
    SetActorLocationAndRotation(Home, Heading);
    if (Draws != ProbeFrames)
    {
        UE_LOG(LogTemp, Error, TEXT("Meridian expected %d viewport draws, received %d."), ProbeFrames, Draws);
        FPlatformMisc::RequestExitWithStatus(false, 4);
        return;
    }
    // QPC wall time between actual game ticks. Never use -benchmark's synthetic
    // timestep. Keep PNG readback and compression outside the measurement.
    double TotalMs = 0;
    for (double Ms : FrameTimes)
    {
        TotalMs += Ms;
    }
    FrameTimes.Sort();
    FIntPoint Size(0, 0);
    if (UGameViewportClient* Viewport = GetWorld()->GetGameViewport(); Viewport && Viewport->Viewport)
    {
        Size = Viewport->Viewport->GetSizeXY();
    }
    UE_LOG(LogTemp, Display, TEXT("Meridian measurement %dx%d frames=%d fps=%.2f mean_ms=%.3f p50_ms=%.3f p95_ms=%.3f max_ms=%.3f draws=%d sweep=%d"),
        Size.X, Size.Y, ProbeFrames, ProbeFrames * 1000. / TotalMs, TotalMs / ProbeFrames,
        FrameTimes[(ProbeFrames - 1) / 2], FrameTimes[(ProbeFrames * 95 - 1) / 100], FrameTimes.Last(), Draws, int32(bSweep));

    if (CapturePath.IsEmpty())
    {
        FPlatformMisc::RequestExit(false);
    }
    else
    {
        FScreenshotRequest::RequestScreenshot(CapturePath, false, false);
        bAwaitingImage = true;
    }
}
