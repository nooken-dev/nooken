#include "Bay.h"
#include "Island.h"
#include "Camera/CameraTypes.h"
#include "CanvasTypes.h"
#include "Engine/Canvas.h"
#include "Engine/GameViewportClient.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "UnrealClient.h"
#include "RenderingThread.h"
#include "RenderTimer.h"
#include "DynamicRHI.h"
#include "RHICommandList.h"
#include "HAL/IConsoleManager.h"

APuffinBayGameMode::APuffinBayGameMode()
{
    DefaultPawnClass = ABayPlayer::StaticClass();
    HUDClass = ABayHUD::StaticClass();
}

ABayPlayer::ABayPlayer()
{
    PrimaryActorTick.bCanEverTick = true;
    SetRootComponent(CreateDefaultSubobject<USceneComponent>(TEXT("Island")));
    bUseControllerRotationYaw = false;
}

void ABayPlayer::BeginPlay()
{
    Super::BeginPlay();
    Game = MakeShared<Bay::FIsland>();
    if (!Game->Init(this)) Game->Fail(Game->Error);
}

void ABayPlayer::EndPlay(const EEndPlayReason::Type Reason)
{
    UGameViewportClient::OnViewportRendered().RemoveAll(this);
    if (Game) Game->Close();
    Game.Reset();
    Super::EndPlay(Reason);
}

void ABayPlayer::Tick(float DeltaSeconds)
{
    Super::Tick(DeltaSeconds);
    if (Game && Game->Ready) Game->Tick(DeltaSeconds);
}

void ABayPlayer::CalcCamera(float Dt, FMinimalViewInfo& View)
{
    if (!Game || !Game->Ready)
    {
        Super::CalcCamera(Dt, View);
        return;
    }
    View.Location = Game->Eye;
    View.Rotation = (Game->Look - Game->Eye).Rotation();
    if (Game->Lens.Active)
    {
        const auto Pan = Game->Lens.Offset;
        View.Location += View.Rotation.RotateVector(FVector(0., Pan.X, Pan.Y)) * 100.;
    }
    View.bConstrainAspectRatio = false;
    View.AspectRatioAxisConstraint = AspectRatio_MaintainYFOV;
    View.AspectRatio = 1.f;
    View.FOV = 39.8f;
    View.DesiredFOV = 39.8f;
}

void ABayHUD::DrawHUD()
{
    Super::DrawHUD();
    auto* Player = Cast<ABayPlayer>(GetOwningPawn());
    if (!Player || !Player->Game || !Player->Game->Ready) return;
    const int Top = Player->Game->CaptionPixels;
    if (Top == 0)
    {
        Player->Game->Draw(Canvas);
        return;
    }
    if (Canvas->SizeY <= Top) return;
    Canvas->Canvas->PushRelativeTransform(FTranslationMatrix(FVector(0., Top, 0.)));
    Canvas->SizeY -= Top;
    Player->Game->Draw(Canvas);
    Canvas->SizeY += Top;
    Canvas->Canvas->PopTransform();
}

namespace Bay
{
void FIsland::Fail(const FString& Why)
{
    UE_LOG(LogTemp, Error, TEXT("Puffin Bay failed: %s"), *Why);
    Ready = false;
    FPlatformMisc::RequestExitWithStatus(false, 3);
}

bool FIsland::Init(ABayPlayer* PlayerPawn)
{
    Owner = PlayerPawn;
    PC = Cast<APlayerController>(Owner->GetController());
    if (!PC) PC = Owner->GetWorld()->GetFirstPlayerController();
    auto* Viewport = Owner->GetWorld()->GetGameViewport();
    if (!PC || !Viewport)
    {
        Error = TEXT("No local viewport");
        return false;
    }
    // The Entry map can choose a player start above the floor. The pawn
    // owns world-space layers, including the character roots and the coast.
    UE_LOG(LogTemp, Display, TEXT("Bay origin: %s"), *Owner->GetActorLocation().ToString());
    Owner->SetActorTransform(FTransform::Identity);
    PC->SetViewTarget(Owner);
    PC->bShowMouseCursor = true;
    PC->SetInputMode(FInputModeGameAndUI()
                         .SetLockMouseToViewportBehavior(EMouseLockMode::DoNotLock)
                         .SetHideCursorDuringCapture(false));
    Viewport->EngineShowFlags.SetPostProcessing(false);
    Viewport->EngineShowFlags.SetTonemapper(false);
    Measuring = FParse::Param(FCommandLine::Get(), TEXT("BayMeasure"));
    Stress = FParse::Param(FCommandLine::Get(), TEXT("BayStress"));
    Testing = Measuring || FParse::Param(FCommandLine::Get(), TEXT("BayVerify"));
    Wayland = !Testing && (PLATFORM_LINUX || !FParse::Param(FCommandLine::Get(), TEXT("WindowsApps")));
#if !UE_BUILD_SHIPPING
    WaylandTest = Wayland && FParse::Param(FCommandLine::Get(), TEXT("BayWaylandTest"));
#endif
    UE_LOG(LogTemp, Display, TEXT("Bay desktop: %s"),
           Testing   ? TEXT("offline")
           : Wayland ? TEXT("Wayland")
                     : TEXT("Windows"));
    if (Testing || WaylandTest) FParse::Value(FCommandLine::Get(), TEXT("BayCapture="), Capture);
    if (!Native.Bind())
    {
        Error = TEXT("Build the BayServices library for this platform first");
        return false;
    }
    if (!LoadArt())
    {
        Error = TEXT("Missing or invalid island art. Rebuild the content.");
        return false;
    }
    if (!LoadState()) return false;
    for (FString Kind : {TEXT("player"), TEXT("otter"), TEXT("puffin")})
    {
        Citizen& P = People.AddDefaulted_GetRef();
        P.Kind = Kind;
        P.Position = P.Goal = P.Home = Kind == TEXT("otter") ? Point(-1.61, 3.89) : Point(3.74, 4.67);
        P.Timer = Kind == TEXT("otter") ? 6. : 8.;
        P.Heading = Kind == TEXT("otter") ? .52 : -.68;
        BuildActor(P);
    }
    Rebuild();
    UpdatePeople(.001, 0.);
    if (Testing)
    {
        UGameViewportClient::OnViewportRendered().AddWeakLambda(Owner, [this, Viewport](FViewport* Source) {
            if (Viewport->Viewport == Source) ++Draws;
        });
    }
    else
    {
        MixAmbience();
        TuneRadio();
    }
#if PLATFORM_LINUX
    // Dozen cannot compile all of Unreal's speculative PSOs. Submit the
    // island's real draw states once, including objects outside the starting
    // view, so their first appearance during a camera turn doesn't stall.
    if (FParse::Param(FCommandLine::Get(), TEXT("BayDozen")))
    {
        auto* Cull = IConsoleManager::Get().FindConsoleVariable(TEXT("r.Visibility.FrustumCull.Enabled"));
        if (Cull && Cull->GetBool())
        {
            Cull->SetWithCurrentPriority(0);
            IslandWarmup = UGameViewportClient::OnViewportRendered().AddWeakLambda(
                Owner, [this, Viewport](FViewport* Source) {
                    if (Viewport->Viewport == Source) FinishIslandWarmup();
                });
        }
    }
#endif
    Ready = true;
    InitWindow();
    UE_LOG(LogTemp, Display, TEXT("Bay ready: %d props, %d citizens, %d catalogue entries"), Props.Num(), People.Num(),
           Catalog->Values.Num());
    return true;
}

#if PLATFORM_LINUX
void FIsland::FinishIslandWarmup()
{
    if (!IslandWarmup.IsValid()) return;
    if (auto* Cull = IConsoleManager::Get().FindConsoleVariable(TEXT("r.Visibility.FrustumCull.Enabled")))
    {
        Cull->SetWithCurrentPriority(1);
        UE_LOG(LogTemp, Display, TEXT("Bay island warmup finished, frustum culling=%d"), int(Cull->GetBool()));
    }
    UGameViewportClient::OnViewportRendered().Remove(IslandWarmup);
    IslandWarmup.Reset();
}
#endif

void FIsland::Close()
{
#if PLATFORM_LINUX
    FinishIslandWarmup();
#endif
    if (!Opened) return;
    CloseWindow();
    CloseStudio(TEXT(""));
    if (EditorState || BrowserState) ShutdownApps();
    Save();
    CancelEntry();
    Native.Request(TEXT("close"));
    Opened = false;
    Ready = false;
    // WebView2 can still have callbacks pending when the OS tears down the
    // window. Keep the DLL loaded through process exit.
}

Obj FIsland::Command(const FString& Service, const FString& Cmd, const FString& Value, int Slot, const List& Rect)
{
    auto Reply = Native.Request(
        Service, Json({{TEXT("command"), Cmd}, {TEXT("value"), Value}, {TEXT("slot"), Slot}, {TEXT("rect"), Rect}}));
    if (Reply->HasField(TEXT("error"))) Toast(Str(Reply, TEXT("error")));
    return Reply;
}

void FIsland::Tick(double Dt)
{
    Elapsed += Dt;
    PollWindow();
    FPS = FMath::Lerp(FPS, 1. / FMath::Max(Dt, .00001), 1. - FMath::Exp(-Dt * 3.));
    if (Testing)
        Probe(Dt);
    else
        Input(Dt);
    if (!Testing && Elapsed >= NextMix) MixAmbience();
    if (!DesktopQuiet())
    {
        if (Light == TEXT("Local time") && Elapsed >= NextSun) Environment(true);
        Camera(Dt);
    }
    Poll();
    if (!BoundSlots.IsEmpty() || !Monitors.IsEmpty()) UpdateMonitors();
#if !UE_BUILD_SHIPPING
    if (WaylandTest) CheckWayland();
#endif
    if (Elapsed > AutoSave + 18.)
    {
        AutoSave = Elapsed;
        Save();
    }
}

static void Drain()
{
    ENQUEUE_RENDER_COMMAND(BayBoundary)(
        [](FRHICommandListImmediate& RHICmdList) { RHICmdList.SubmitAndBlockUntilGPUIdle(); });
    FlushRenderingCommands();
}

void FIsland::Probe(double Dt)
{
    Aim();
    if (Complete)
    {
        if (!FScreenshotRequest::IsScreenshotRequested())
        {
            const bool Saved = Capture.IsEmpty() || IFileManager::Get().FileSize(*Capture) > 0;
            FPlatformMisc::RequestExitWithStatus(false, Saved ? 0 : 4);
        }
        return;
    }
    if (!Started)
    {
        Walk({0, 0}, false, Dt);
        if (Elapsed < 1.5 || Draws < 90) return;
        if (Measuring)
        {
            const auto ReadInt = [](const TCHAR* Name) {
                auto* Var = IConsoleManager::Get().FindConsoleVariable(Name);
                return Var ? Var->GetInt() : -1;
            };
            const int MSAA = ReadInt(TEXT("r.MSAACount")), Percent = ReadInt(TEXT("r.ScreenPercentage"));
            UE_LOG(LogTemp, Display, TEXT("BAY VIEW quality=%d msaa=%d screen_pct=%d weather=%s light=%s"), Quality,
                   MSAA, Percent, *Weather, *Light);
            if (MSAA != SamplesForQuality() || Percent != 100 || ReadInt(TEXT("r.VSync")) != 0 ||
                ReadInt(TEXT("r.AntiAliasingMethod")) != 3)
            {
                Fail(TEXT("Unexpected graphics settings for the measured walk"));
                return;
            }
        }
        if (!Measuring)
        {
            if (ProbeStep == 0) Verify();
            if (!Ready || !VerifyPanels()) return;
        }
        if (!Ready) return;
        Drain();
        Draws = 0;
        ProbeStart = LastFrame = FPlatformTime::Seconds();
        Started = true;
        return;
    }
    const double Now = FPlatformTime::Seconds();
    const double T = Now - ProbeStart;
    Samples.Add((Now - LastFrame) * 1000.);
    GameMS += FPlatformTime::ToMilliseconds(GGameThreadTime);
    RenderMS += FPlatformTime::ToMilliseconds(GRenderThreadTime);
    RhiMS += FPlatformTime::ToMilliseconds(GRHIThreadTime);
    GpuMS += FPlatformTime::ToMilliseconds(RHIGetGPUFrameCycles());
    LastFrame = Now;
    if (Measuring && T < 6.95)
    {
        const double Z = T < 1.68 ? -1. : T >= 1.89 && T < 3.57 ? 1. : 0.;
        const double X = T >= 5.9 && T < 6.22 ? -1. : T >= 6.34 && T < 6.66 ? 1. : 0.;
        const bool Run = (T >= .32 && T < 1.44) || (T >= 2.08 && T < 3.42);
        Orbit += Dt * 1.92 * (int(T >= 3.7 && T < 4.62) - int(T >= 4.83 && T < 5.75));
        Walk({X, Z}, Run, Dt);
        return;
    }
    Drain();
    const double Seconds = FPlatformTime::Seconds() - ProbeStart;
    if (Measuring)
    {
        if (Draws != Samples.Num() || Travelled < 8.)
        {
            Fail(TEXT("Walk or draw count failed"));
            return;
        }
        Samples.Last() += (Seconds - T) * 1000.;
        Samples.Sort();
        const auto Size = Owner->GetWorld()->GetGameViewport()->Viewport->GetSizeXY();
        const int N = Samples.Num();
        UE_LOG(LogTemp, Display, TEXT("BAY TIMING averages in ms: game=%.3f render=%.3f rhi=%.3f gpu=%.3f"), GameMS / N,
               RenderMS / N, RhiMS / N, GpuMS / N);
        UE_LOG(LogTemp, Display,
               TEXT("BAY BENCH %dx%d stress=%d draws=%d fps=%.2f median_ms=%.3f p95_ms=%.3f p99_ms=%.3f max_ms=%.3f "
                    "walked_m=%.2f"),
               Size.X, Size.Y, int(Stress), Draws, Draws / Seconds, Samples[N / 2], Samples[N * 95 / 100],
               Samples[N * 99 / 100], Samples.Last(), Travelled);
    }
    UE_LOG(LogTemp, Display, TEXT("Bay frame: player=%s body=%s floor=%s eye=%s"),
           *People[0].Root->GetComponentLocation().ToString(),
           *People[0].Parts[0].Node->GetComponentLocation().ToString(),
           *Layers[TEXT("floor")]->GetComponentLocation().ToString(), *Eye.ToString());
    if (!Capture.IsEmpty()) FScreenshotRequest::RequestScreenshot(Capture, false, false);
    Complete = true;
}
} // namespace Bay
