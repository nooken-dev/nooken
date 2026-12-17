#include "Island.h"
#include "Engine/GameEngine.h"
#include "Engine/GameViewportClient.h"
#include "Engine/World.h"
#include "Framework/Application/SlateApplication.h"
#include "GameFramework/PlayerController.h"
#include "GenericPlatform/GenericApplication.h"
#include "GenericPlatform/GenericWindow.h"
#include "HAL/FileManager.h"
#include "Input/DragAndDrop.h"
#include "Misc/CommandLine.h"
#include "Misc/Paths.h"
#include "Styling/CoreStyle.h"
#include "UnrealClient.h"
#include "Widgets/Layout/SBorder.h"
#include "Widgets/SCompoundWidget.h"
#include "Widgets/SWindow.h"
#include "Widgets/Text/STextBlock.h"
#if PLATFORM_WINDOWS
#include "Windows/WindowsHWrapper.h"
#elif PLATFORM_LINUX
#include "Rendering/DrawElements.h"
#include "Widgets/Input/SButton.h"
#include "Widgets/Layout/SBox.h"
#include "Widgets/SBoxPanel.h"
#endif

namespace Bay
{
#if PLATFORM_WINDOWS || PLATFORM_LINUX
namespace
{
#if PLATFORM_WINDOWS
using FGameWindowHandle = HWND;
#else
using FGameWindowHandle = void*;

// WSLg has no server-side decorations and the engine's SDL build omits
// libdecor. A Slate title zone lets SDL issue the native Wayland move
// request with the press serial, without guessing the host window position.
constexpr float CaptionHeight = 32.f;

class SBayTitle final : public SBorder
{
public:
    EWindowZone::Type GetWindowZoneOverride() const override { return EWindowZone::TitleBar; }
};

enum class ECaptionButton
{
    Minimize,
    Maximize,
    Close
};

class SBayCaptionButton final : public SButton
{
public:
    SLATE_BEGIN_ARGS(SBayCaptionButton) {}
    SLATE_END_ARGS()

    void Construct(const FArguments&, TWeakPtr<SWindow> InWindow, ECaptionButton InAction)
    {
        Window = InWindow;
        Control = InAction;
        SButton::Construct(SButton::FArguments()
                               .IsFocusable(false)
                               .ButtonStyle(FCoreStyle::Get(), "NoBorder")
                               .OnClicked(this, &SBayCaptionButton::Activate));
    }

    FVector2D ComputeDesiredSize(float) const override { return {46., CaptionHeight}; }

    int32 OnPaint(const FPaintArgs&, const FGeometry& Area, const FSlateRect&, FSlateWindowElementList& Out,
                  int32 Layer, const FWidgetStyle&, bool) const override
    {
        const auto Geometry = Area.ToPaintGeometry();
        if (IsHovered())
            FSlateDrawElement::MakeBox(Out, Layer, Geometry, FCoreStyle::Get().GetBrush(TEXT("WhiteBrush")),
                                       ESlateDrawEffect::None, Control == ECaptionButton::Close ? Dye(TEXT("cb4548"))
                                                                                                : Dye(TEXT("326766")));
        auto Stroke = [&](TArray<FVector2f> Points) {
            FSlateDrawElement::MakeLines(Out, Layer + 1, Geometry, MoveTemp(Points), ESlateDrawEffect::None,
                                         FLinearColor::White, true, 1.35f);
        };
        const auto Win = Window.Pin();
        if (Control == ECaptionButton::Close)
        {
            Stroke({{18, 11}, {28, 21}});
            Stroke({{18, 21}, {28, 11}});
        }
        else if (Control == ECaptionButton::Minimize)
            Stroke({{17, 19}, {29, 19}});
        else if (Win && Win->IsWindowMaximized())
        {
            Stroke({{20, 13}, {20, 10}, {29, 10}, {29, 19}, {26, 19}});
            Stroke({{17, 13}, {26, 13}, {26, 22}, {17, 22}, {17, 13}});
        }
        else
            Stroke({{18, 11}, {28, 11}, {28, 21}, {18, 21}, {18, 11}});
        return Layer + 1;
    }

private:
    TWeakPtr<SWindow> Window;
    ECaptionButton Control;
    FReply Activate()
    {
        const auto Win = Window.Pin();
        if (!Win || !Win->GetNativeWindow()) return FReply::Handled();
        if (Control == ECaptionButton::Close)
            Win->RequestDestroyWindow();
        else if (Control == ECaptionButton::Minimize)
            Win->Minimize();
        else if (Win->IsWindowMaximized())
            Win->Restore();
        else
            Win->Maximize();
        return FReply::Handled();
    }
};

TSharedRef<SWidget> MakeCaption(TWeakPtr<SWindow> Window)
{
    const auto* White = FCoreStyle::Get().GetBrush(TEXT("WhiteBrush"));
    auto Title = SNew(SBayTitle)
                     .Padding(FMargin(14.f, 0.f))
                     .VAlign(VAlign_Center)
                     .BorderImage(White)
                     .BorderBackgroundColor(FLinearColor::Transparent)
                         [SNew(STextBlock)
                              .Visibility(EVisibility::HitTestInvisible)
                              .Text(FText::FromString(TEXT("Puffin Bay")))
                              .Font(FCoreStyle::GetDefaultFontStyle(TEXT("Bold"), 10))
                              .ColorAndOpacity(FLinearColor::White)];
    auto Row = SNew(SHorizontalBox);
    Row->AddSlot().FillWidth(1.f)[Title];
    for (const auto Button : {ECaptionButton::Minimize, ECaptionButton::Maximize, ECaptionButton::Close})
        Row->AddSlot().AutoWidth()[SNew(SBayCaptionButton, Window, Button)];
    return SNew(SBox).HeightOverride(CaptionHeight)[SNew(SBorder)
                                                       .BorderImage(White)
                                                       .BorderBackgroundColor(Dye(TEXT("153f40")))
                                                       .Padding(0.f)[Row]];
}
#endif

// Same record as the original game: monitor slot, fraction of free space on
// each axis, client width/height in pixels, and the maximized state.
bool ValidPlacement(const List& Row)
{
    if (Row.Num() != 6 || !Row[5] || Row[5]->Type != EJson::Boolean) return false;
    for (int I = 0; I < 5; ++I)
        if (!Row[I] || Row[I]->Type != EJson::Number || !FMath::IsFinite(At(Row, I))) return false;
    const double Slot = At(Row, 0);
    return Slot >= 0. && Slot <= 256. && Slot == int(Slot) && At(Row, 1) >= 0. && At(Row, 1) <= 1. &&
           At(Row, 2) >= 0. && At(Row, 2) <= 1. && At(Row, 3) >= 1. && At(Row, 3) <= 65536. && At(Row, 4) >= 1. &&
           At(Row, 4) <= 65536.;
}

bool CanDrop(const FIsland& Game)
{
    return Game.Ready && !Game.Testing && !Game.Busy && !Game.Entry && !Game.Dragging && Game.Focused < 0 &&
           Game.WindowState.IsValid();
}

FString DropHolder(FIsland& Game, Point AtPoint)
{
    FString Target;
    FString Destination = Str(Child(Game.Projects, Game.Corner), TEXT("inbox"));
    if (Game.KindOf(Destination) != TEXT("sorter") || Str(Game.Item(Destination), TEXT("holder")) == TEXT("bag"))
        Destination = TEXT("bag");
    if (Game.Panel == TEXT("Pockets") || Game.Panel == TEXT("Album")) return TEXT("bag");
    if (Game.Panel == TEXT("Contents"))
        Target = Game.Selected;
    else if (Game.Panel.IsEmpty())
    {
        if ((Game.Mouse - AtPoint).SizeSquared() < 36.) Target = Game.Hover;
        for (const Button& ActionButton : Game.Buttons)
        {
            if (!ActionButton.Box.IsInside(AtPoint)) continue;
            if (ActionButton.Command == TEXT("Pockets")) return TEXT("bag");
            if (ActionButton.Command.StartsWith(TEXT("quick:")))
            {
                Destination = TEXT("bag");
                const int Index = FCString::Atoi(*ActionButton.Command.Mid(6));
                Target = Game.QuickSlots.IsValidIndex(Index) ? Game.QuickSlots[Index] : FString();
            }
            break;
        }
    }
    const FString Kind = Game.KindOf(Target);
    if (Kind == TEXT("computer"))
    {
        const auto Drives = Game.Inside(Target);
        return Drives.IsEmpty() ? TEXT("bag") : Drives[0];
    }
    return Num(Game.Spec(Kind), TEXT("capacity")) > 0. ? Target : Destination;
}
} // namespace

struct FIsland::FWindowState
{
    TWeakObjectPtr<UGameViewportClient> Viewport;
    TWeakPtr<SWindow> Window;
    TSharedPtr<SWidget> DropTarget;
#if PLATFORM_LINUX
    TSharedPtr<SWidget> Caption;
    void UpdateCaption(FIsland& Game, const TSharedPtr<SWindow>& Win)
    {
        if (!Caption) return;
        Caption->SetVisibility(Fullscreen ? EVisibility::Collapsed : EVisibility::SelfHitTestInvisible);
        const float Scale = FSlateApplication::Get().GetApplicationScale() * Win->GetDPIScaleFactor();
        Game.CaptionPixels = Fullscreen ? 0 : FMath::RoundToInt(CaptionHeight * Scale);
    }
#endif
    Obj Layout;
    FGameWindowHandle Handle = nullptr;
    double NextCheck = 0.;
    bool Fullscreen = false;
    TArray<FString> Files;
    int NextFile = 0;
    FString Folder, Holder;
    FString LandingArea, Support;
    FVector Origin, Direction;
    FTransform SupportPose;
    Point GroundPoint;
    double Rotation = 0.;

    void Remember()
    {
        const auto Win = Window.Pin();
        if (!Win || !Win->GetNativeWindow() || Win->GetNativeWindow()->GetOSWindowHandle() != Handle ||
            !Win->IsVisible() || Win->IsWindowMinimized() || Win->GetWindowMode() != EWindowMode::Windowed ||
            !Viewport.IsValid() || !Viewport->Viewport)
            return;
#if PLATFORM_WINDOWS
        const auto& Displays = FSlateApplication::Get().GetCachedDisplayMetricsByRef().MonitorInfo;
        const int Slot = Viewport->Viewport->GetCurrentMonitorIndex();
        if (!Displays.IsValidIndex(Slot)) return;
#else
        const int Slot = FMath::Max(Viewport->Viewport->GetCurrentMonitorIndex(), 0);
#endif
        const List& Previous = Array(Layout, TEXT("island"));
        const bool Valid = ValidPlacement(Previous);
        const bool Maximized = Win->IsWindowMaximized();
        double X = .5, Y = .5;
        int Width = 1600, Height = 960;
        if (Maximized)
        {
            if (Valid)
            {
                X = At(Previous, 1);
                Y = At(Previous, 2);
                Width = int(At(Previous, 3));
                Height = int(At(Previous, 4));
            }
        }
        else
        {
#if PLATFORM_WINDOWS
            WINDOWINFO Info{};
            Info.cbSize = sizeof(Info);
            if (!::GetWindowInfo(Handle, &Info)) return;
            const auto& Work = Displays[Slot].WorkArea;
            const RECT& Frame = Info.rcWindow;
            Width = Info.rcClient.right - Info.rcClient.left;
            Height = Info.rcClient.bottom - Info.rcClient.top;
            if (Width < 1 || Height < 1 || Frame.right <= Work.Left || Frame.bottom <= Work.Top ||
                Frame.left >= Work.Right || Frame.top >= Work.Bottom)
                return;
            const int FreeX = Work.Right - Work.Left - (Frame.right - Frame.left);
            const int FreeY = Work.Bottom - Work.Top - (Frame.bottom - Frame.top);
            if (FreeX > 0) X = FMath::Clamp(double(Frame.left - Work.Left) / FreeX, 0., 1.);
            if (FreeY > 0) Y = FMath::Clamp(double(Frame.top - Work.Top) / FreeY, 0., 1.);
#else
            // Wayland owns the toplevel position. Save the client dimensions
            // in the same Slate units that Resize takes, including at high DPI.
            const FVector2f Client = Win->GetClientSizeInScreen();
            Width = FMath::RoundToInt(Client.X);
            Height = FMath::RoundToInt(Client.Y);
            if (Width <= 0 || Height <= 0) return;
#endif
        }
        if (Valid && At(Previous, 0) == Slot && At(Previous, 1) == X && At(Previous, 2) == Y &&
            At(Previous, 3) == Width && At(Previous, 4) == Height && Previous[5]->AsBool() == Maximized)
            return;
        Layout->SetArrayField(TEXT("island"), Rows({Slot, X, Y, Width, Height, Maximized}));
    }

    void Restore()
    {
        const auto Win = Window.Pin();
        if (!Win || !Win->GetNativeWindow() || Win->GetWindowMode() != EWindowMode::Windowed || !Viewport.IsValid() ||
            !Viewport->Viewport)
            return;
        const auto& Displays = FSlateApplication::Get().GetCachedDisplayMetricsByRef().MonitorInfo;
        if (Displays.IsEmpty()) return;
        const List& Saved = Array(Layout, TEXT("island"));
        const bool Valid = ValidPlacement(Saved);
        const int Current = Viewport->Viewport->GetCurrentMonitorIndex();
#if PLATFORM_WINDOWS
        const int Slot = Valid && Displays.IsValidIndex(int(At(Saved, 0)))
                             ? int(At(Saved, 0))
                             : FMath::Clamp(Current, 0, Displays.Num() - 1);
        const auto Work = Displays[Slot].WorkArea;
        const int W = Work.Right - Work.Left, H = Work.Bottom - Work.Top;
        if (W <= 0 || H <= 0) return;
        if (Win->IsWindowMaximized()) Win->Restore();
        // Move to the target monitor before measuring its non-client frame.
        // DPI and taskbar insets can differ on adjacent monitors.
        constexpr uint32 Flags = SWP_NOZORDER | SWP_NOACTIVATE;
        if (Current != Slot) ::SetWindowPos(Handle, nullptr, Work.Left, Work.Top, 0, 0, Flags | SWP_NOSIZE);
        WINDOWINFO Info{};
        Info.cbSize = sizeof(Info);
        if (!::GetWindowInfo(Handle, &Info)) return;
        const int ClientW = Info.rcClient.right - Info.rcClient.left,
                  ClientH = Info.rcClient.bottom - Info.rcClient.top;
        const int BorderW = Info.rcWindow.right - Info.rcWindow.left - ClientW;
        const int BorderH = Info.rcWindow.bottom - Info.rcWindow.top - ClientH;
        const int MaxW = FMath::Max(W - BorderW, 1), MaxH = FMath::Max(H - BorderH, 1);
        const int MinW = FMath::Min(1000, MaxW), MinH = FMath::Min(654, MaxH);
        FWindowSizeLimits Limits = Win->GetSizeLimits();
        Win->SetSizeLimits(Limits.SetMinWidth(float(MinW)).SetMinHeight(float(MinH)));
        const int Width = FMath::Clamp(Valid ? int(At(Saved, 3)) : ClientW, MinW, MaxW);
        const int Height = FMath::Clamp(Valid ? int(At(Saved, 4)) : ClientH, MinH, MaxH);
        const int Left = Work.Left + FMath::RoundToInt32((MaxW - Width) * (Valid ? At(Saved, 1) : .5));
        const int Top = Work.Top + FMath::RoundToInt32((MaxH - Height) * (Valid ? At(Saved, 2) : .5));
        ::SetWindowPos(Handle, nullptr, Left, Top, Width + BorderW, Height + BorderH, Flags);
        if (Valid && Saved[5]->AsBool()) Win->Maximize();
#else
        if (!Valid) return;
        const auto& Work = Displays[FMath::Clamp(Current, 0, Displays.Num() - 1)].WorkArea;
        const int W = Work.Right - Work.Left, H = Work.Bottom - Work.Top;
        if (W <= 0 || H <= 0) return;
        if (Win->IsWindowMaximized())
        {
            if (Saved[5]->AsBool()) return;
            Win->Restore();
        }
        const int Width = FMath::Clamp(int(At(Saved, 3)), FMath::Min(1000, W), W);
        const int Height = FMath::Clamp(int(At(Saved, 4)), FMath::Min(654, H), H);
        Win->Resize(FVector2f(float(Width), float(Height)));
        if (Saved[5]->AsBool()) Win->Maximize();
#endif
    }

    void Accept(FIsland& Game, const TArray<FString>& Paths, Point Position)
    {
        Holder = DropHolder(Game, Position);
        int Folders = 0;
        for (const FString& Path : Paths)
        {
            if (Path.IsEmpty() || FPaths::IsRelative(Path)) continue;
            if (IFileManager::Get().DirectoryExists(*Path))
            {
                if (++Folders == 1) Folder = Path;
            }
            else
                Files.Add(Path);
        }
        if (Folders > 1) Game.Toast(TEXT("Link one folder at a time. Drop the next folder when ready."));
        LandingArea.Reset();
        if (Files.Num() != 1 || Holder != TEXT("bag") || !Game.Panel.IsEmpty()) return;
        for (const Button& B : Game.Buttons)
            if (B.Box.IsInside(Position)) return;
        if (!Game.ProjectRay(Position.X, Position.Y, Origin, Direction) || Direction.Z >= -.001)
            return;
        // Keep the ray and support at release, independent of later camera or
        // object movement while the service is copying and decoding the file.
        const FString Target = (Game.Mouse - Position).SizeSquared() < 36. ? Game.Hover : FString();
        const FString Kind = Game.KindOf(Target);
        Support.Reset();
        if (Flag(Game.Spec(Kind), TEXT("surface")))
        {
            Support = Target;
            SupportPose = Game.Transform(Game.Item(Target));
        }
        else
        {
            if (!Target.IsEmpty() && Kind != TEXT("rug") && Kind != TEXT("crest_rug") &&
                Kind != TEXT("stepping_stones"))
                return;
            GroundPoint = Flat(Origin - Direction * (Origin.Z / Direction.Z));
            if (Game.Outside())
                for (int I = 0; I < 3; ++I)
                    GroundPoint =
                        Flat(Origin + Direction * ((100. * Game.Height(GroundPoint) - Origin.Z) / Direction.Z));
            GroundPoint = Point(FMath::GridSnap(GroundPoint.X, .05), FMath::GridSnap(GroundPoint.Y, .05));
        }
        LandingArea = Game.Area;
        Rotation = Game.Yaw;
    }

    void DeliverNext(FIsland& Game)
    {
        if (!CanDrop(Game)) return;
        if (NextFile < Files.Num())
        {
            // The service copies up to 64 files in one inventory transaction.
            // Wait for each result before assigning the next set of slots.
            List Paths;
            while (NextFile < Files.Num() && Paths.Num() < 64)
                Paths.Add(Field(Files[NextFile++]).Value);
            Game.Task(
                TEXT("file_set"),
                Json({{TEXT("paths"), Paths}, {TEXT("holder"), Holder}, {TEXT("landing"), !LandingArea.IsEmpty()}}));
            if (NextFile == Files.Num())
            {
                Files.Empty();
                NextFile = 0;
            }
        }
        else if (!Folder.IsEmpty())
        {
            Game.Ask(TEXT("folder"), Folder);
            Folder.Reset();
        }
    }
};

// The viewport overlay only exists during an external file drag. Normal mouse
// input, camera capture and Slate keyboard focus stay with the game.
class SBayDropTarget final : public SCompoundWidget
{
public:
    SLATE_BEGIN_ARGS(SBayDropTarget) {}
    SLATE_END_ARGS()

    void Construct(const FArguments&, const TSharedPtr<FIsland>& Game)
    {
        Island = Game;
        ChildSlot[SNew(SBorder)
                      .BorderImage(FCoreStyle::Get().GetBrush(TEXT("WhiteBrush")))
                      .BorderBackgroundColor(FLinearColor(.02f, .12f, .11f, .45f))
                      .HAlign(HAlign_Center)
                      .VAlign(VAlign_Center)[SNew(SBorder)
                                                 .BorderImage(FCoreStyle::Get().GetBrush(TEXT("WhiteBrush")))
                                                 .BorderBackgroundColor(Dye(TEXT("115851")))
                                                 .Padding(FMargin(26.f, 18.f))
                                                     [SNew(STextBlock)
                                                          .Text(FText::FromString(
                                                              TEXT("Drop to copy files or link a work folder")))
                                                          .Font(FCoreStyle::GetDefaultFontStyle(TEXT("Bold"), 17))
                                                          .ColorAndOpacity(FLinearColor::White)]]];
    }

    FReply OnDragOver(const FGeometry&, const FDragDropEvent& Event) override
    {
        const auto Operation = Event.GetOperationAs<FExternalDragOperation>();
        const auto Game = Island.Pin();
        return Game && CanDrop(*Game) && Operation && Operation->HasFiles() ? FReply::Handled() : FReply::Unhandled();
    }

    FReply OnDrop(const FGeometry& Geometry, const FDragDropEvent& Event) override
    {
        const auto Operation = Event.GetOperationAs<FExternalDragOperation>();
        const auto Game = Island.Pin();
        if (!Game || !CanDrop(*Game) || !Operation || !Operation->HasFiles()) return FReply::Unhandled();
        const auto Viewport = Game->WindowState->Viewport.Get();
        if (!Viewport || !Viewport->Viewport) return FReply::Unhandled();
        const FVector2f Local = Geometry.AbsoluteToLocal(Event.GetScreenSpacePosition());
        const FVector2f Size = Geometry.GetLocalSize();
        const FIntPoint Pixels = Viewport->Viewport->GetSizeXY();
        if (Size.X <= 0.f || Size.Y <= 0.f) return FReply::Unhandled();
        const Point AtPixel(Local.X * Pixels.X / Size.X, Local.Y * Pixels.Y / Size.Y - Game->CaptionPixels);
        if (AtPixel.Y < 0.) return FReply::Unhandled();
        Game->WindowState->Accept(*Game, Operation->GetFiles(), AtPixel);
        return FReply::Handled();
    }

private:
    TWeakPtr<FIsland> Island;
};
#endif

void FIsland::InitWindow()
{
    if (!FSlateApplication::IsInitialized()) return;
    auto* Viewport = Owner->GetWorld()->GetGameViewport();
    if (!Viewport) return;
    auto Win = Viewport->GetWindow();
    // Packaged games can enter BeginPlay while the loading screen still owns
    // the Slate content. Only the matching game engine can supply that window.
    if (!Win)
    {
        const auto* Engine = Cast<UGameEngine>(GEngine);
        if (Engine && Engine->GameViewport == Viewport) Win = Engine->GameViewportWindow.Pin();
    }
    if (!Win || !Win->GetNativeWindow()) return;
    void* Handle = Win->GetNativeWindow()->GetOSWindowHandle();
    if (!Handle) return;
#if PLATFORM_WINDOWS
    unsigned long ProcessId = 0;
    if (!::GetWindowThreadProcessId(static_cast<HWND>(Handle), &ProcessId) || ProcessId != ::GetCurrentProcessId())
        return;
#endif
    Native.Window = reinterpret_cast<int64>(Handle);
#if PLATFORM_WINDOWS || PLATFORM_LINUX
    if (Testing || Owner->GetWorld()->WorldType == EWorldType::PIE) return;
#if PLATFORM_WINDOWS
    UE_LOG(LogTemp, Display, TEXT("Bay attached to game window in process %lu"), ProcessId);
#endif
    WindowState = MakeShared<FWindowState>();
    WindowState->Viewport = Viewport;
    WindowState->Window = Win;
    WindowState->Handle = static_cast<FGameWindowHandle>(Handle);
    TArray<FString> Arguments;
    FString(FCommandLine::Get()).ParseIntoArrayWS(Arguments);
    if (Arguments.Contains(TEXT("--reset-windows")) || FParse::Param(FCommandLine::Get(), TEXT("reset-windows")))
    {
        Settings->RemoveField(TEXT("window_layout"));
        Settings->SetBoolField(TEXT("fullscreen"), false);
    }
    WindowState->Layout = Child(Settings, TEXT("window_layout"));
    if (!WindowState->Layout)
    {
        WindowState->Layout = Json();
        Settings->SetObjectField(TEXT("window_layout"), WindowState->Layout);
    }
    WindowState->Fullscreen = Win->GetWindowMode() != EWindowMode::Windowed;
#if PLATFORM_LINUX
    if (FParse::Param(FCommandLine::Get(), TEXT("BayWaylandFrame")) && Win->HasOverlay())
    {
        WindowState->Caption = MakeCaption(WindowState->Window);
        Win->AddOverlaySlot().VAlign(VAlign_Top)[WindowState->Caption.ToSharedRef()];
        WindowState->UpdateCaption(*this, Win);
    }
#endif
    if (!WindowState->Fullscreen)
    {
        WindowState->Restore();
        WindowState->Remember();
    }
#endif
}

void FIsland::PollWindow()
{
#if PLATFORM_WINDOWS || PLATFORM_LINUX
    if (Testing || !FSlateApplication::IsInitialized()) return;
#if PLATFORM_WINDOWS && !UE_BUILD_SHIPPING
    static const bool TestHandle = FParse::Param(FCommandLine::Get(), TEXT("BayTestWindowHandle"));
    if (TestHandle && Elapsed >= .25 && (WindowState || Elapsed >= 5.))
    {
        // The bridge checks the caller's HWND and PID before looking up a
        // selection token. An unissued token must reach that second check.
        const Obj Reply = Command(TEXT("desktop"), TEXT("bind"), TEXT("unissued-qa-token"));
        if (!WindowState ||
            Str(Reply, TEXT("error")) != TEXT("That window is no longer available. Choose another window."))
            Fail(TEXT("The Windows desktop bridge did not accept the game window."));
        else
        {
            UE_LOG(LogTemp, Display, TEXT("Bay HWND guard passed"));
            FPlatformMisc::RequestExitWithStatus(false, 0);
        }
        return;
    }
#endif
    if (!WindowState)
    {
        if (Owner->GetWorld()->WorldType != EWorldType::PIE) InitWindow();
        return;
    }
    auto& StateRef = *WindowState;
    auto* Viewport = StateRef.Viewport.Get();
    if (!Viewport || Elapsed >= StateRef.NextCheck)
    {
        const auto Win = StateRef.Window.Pin();
        if (!Viewport || Viewport != Owner->GetWorld()->GetGameViewport() || !Win || !Win->GetNativeWindow() ||
            Win->GetNativeWindow()->GetOSWindowHandle() != StateRef.Handle)
        {
            CloseWindow();
            InitWindow();
            return;
        }
        StateRef.NextCheck = Elapsed + .2;
        const bool Full = Win->GetWindowMode() != EWindowMode::Windowed;
        if (Full != StateRef.Fullscreen)
        {
            // F11 and Alt+Enter are handled by the Unreal viewport.
            StateRef.Fullscreen = Full;
            Settings->SetBoolField(TEXT("fullscreen"), Full);
            if (!Full) StateRef.Restore();
        }
        else if (Full != Flag(Settings, TEXT("fullscreen")))
        {
            if (!Full) StateRef.Remember();
            Viewport->HandleToggleFullscreenCommand();
        }
        else if (!Full)
            StateRef.Remember();
#if PLATFORM_LINUX
        StateRef.UpdateCaption(*this, Win);
#endif
    }
    auto& Slate = FSlateApplication::Get();
    const bool Drag = Slate.IsDragDropping() && CanDrop(*this) && StateRef.Files.IsEmpty() && StateRef.Folder.IsEmpty();
    if (Drag && !StateRef.DropTarget)
    {
        const auto Operation = Slate.GetDragDroppingContent();
        if (Operation && Operation->IsOfType<FExternalDragOperation>() &&
            StaticCastSharedPtr<FExternalDragOperation>(Operation)->HasFiles())
        {
            StateRef.DropTarget = SNew(SBayDropTarget, Owner->Game);
            Viewport->AddViewportWidgetContent(StateRef.DropTarget.ToSharedRef(), 90);
        }
    }
    else if (!Drag && StateRef.DropTarget)
    {
        Viewport->RemoveViewportWidgetContent(StateRef.DropTarget.ToSharedRef());
        StateRef.DropTarget.Reset();
    }
    if (!StateRef.Files.IsEmpty() || !StateRef.Folder.IsEmpty()) StateRef.DeliverNext(*this);
#endif
}

void FIsland::CloseWindow()
{
#if PLATFORM_WINDOWS || PLATFORM_LINUX
    if (!WindowState) return;
    CaptionPixels = 0;
    if (FSlateApplication::IsInitialized())
    {
#if PLATFORM_LINUX
        if (auto Win = WindowState->Window.Pin(); Win && WindowState->Caption)
            Win->RemoveOverlaySlot(WindowState->Caption.ToSharedRef());
#endif
        WindowState->Remember();
        if (auto* Viewport = WindowState->Viewport.Get(); Viewport && WindowState->DropTarget)
            Viewport->RemoveViewportWidgetContent(WindowState->DropTarget.ToSharedRef());
    }
    WindowState.Reset();
    Native.Window = 0;
#endif
}

bool FIsland::LandDroppedFile(const Obj& Pocket)
{
#if PLATFORM_WINDOWS || PLATFORM_LINUX
    if (!WindowState || !Flag(ReplyParams, TEXT("landing")) || WindowState->LandingArea != Area) return false;
    const auto& Drop = *WindowState;
    const auto Info = Spec(Str(Pocket, TEXT("kind")));
    if (!Flag(Info, TEXT("file")) || !Flag(Info, TEXT("small"))) return false;
    Point Position = Point::ZeroVector;
    double Level = 0., Angle = Drop.Rotation;
    if (Drop.Support.IsEmpty())
        Position = Drop.GroundPoint;
    else
    {
        const auto Base = Item(Drop.Support);
        const auto Surface = Spec(KindOf(Drop.Support));
        if (!Base || !Flag(Surface, TEXT("surface")) || !Str(Base, TEXT("holder")).IsEmpty() ||
            Str(Base, TEXT("area")) != Area || !Transform(Base).Equals(Drop.SupportPose))
            return false;
        const FVector Start = Drop.SupportPose.InverseTransformPosition(Drop.Origin);
        const FVector Direction = Drop.SupportPose.InverseTransformVectorNoScale(Drop.Direction);
        const auto& Size = Array(Info, TEXT("size"));
        const auto& Dimensions = Array(Surface, TEXT("size"));
        const Obj Shelves = Child(Surface, TEXT("shelves"));
        const auto& ShelfLevels = Array(Shelves, TEXT("levels"));
        const double Width = Num(Shelves, TEXT("width"), At(Dimensions, 0));
        const double Depth = Num(Shelves, TEXT("depth"), At(Dimensions, 1));
        Level = ShelfLevels.IsEmpty() ? At(Dimensions, 2) : ShelfLevels.Last()->AsNumber();
        double Time = (100. * Level - Start.Z) / Direction.Z;
        if (Time < 0.) return false;
        Position = Flat(Start + Direction * Time);
        if (!ShelfLevels.IsEmpty() && (FMath::Abs(Position.X) > Width * .5 || FMath::Abs(Position.Y) > Depth * .5))
        {
            // Pick through the middle of the rack to reach its lower shelves.
            const bool Edge = FMath::Abs(Direction.X) < .12;
            const double Axis = Edge ? Direction.Y : Direction.X;
            if (FMath::Abs(Axis) < .00001) return false;
            Time = -(Edge ? Start.Y : Start.X) / Axis;
            if (Time < 0.) return false;
            const auto Hit = Start + Direction * Time;
            const double AimHeight = Hit.Z * .01 - (Edge ? At(Size, 2) * .33 : FMath::Min(.29, At(Size, 2) * .36));
            for (const Val& Row : ShelfLevels)
                if (FMath::Abs(Row->AsNumber() - AimHeight) < FMath::Abs(Level - AimHeight)) Level = Row->AsNumber();
            Position = Flat(Hit);
        }
        Angle = FMath::UnwindRadians(Angle - Num(Base, TEXT("yaw")));
        const double Aligned = FMath::GridSnap(Angle, UE_DOUBLE_HALF_PI);
        if (FMath::Abs(Angle - Aligned) < (Shelves ? .245 : .26)) Angle = Aligned;
        const double Sin = FMath::Abs(FMath::Sin(Angle)), Cos = FMath::Abs(FMath::Cos(Angle));
        const double Dx = FMath::Max(0., (Width - At(Size, 0) * Cos - At(Size, 1) * Sin) * .5);
        const double Dz = FMath::Max(0., (Depth - At(Size, 0) * Sin - At(Size, 1) * Cos) * .5);
        Position.X = FMath::Clamp(FMath::GridSnap(Position.X, .025), -Dx, Dx);
        Position.Y = FMath::Clamp(FMath::GridSnap(Position.Y, .025), -Dz, Dz);
    }
    const Obj Placed = Copy(Pocket);
    Placed->SetStringField(TEXT("on"), Drop.Support);
    Placed->SetNumberField(TEXT("x"), Position.X);
    Placed->SetNumberField(TEXT("y"), Level);
    Placed->SetNumberField(TEXT("z"), Position.Y);
    Placed->SetNumberField(TEXT("yaw"), Angle);
    const Obj Patch = Json({{TEXT("put"), Rows({Placed})}});
    if (!Commit(Patch)) return false;
    // Undo returns the managed copy to Pockets, preserving the imported asset.
    if (!Undo.IsEmpty() && Undo.Last().Value == Patch)
    {
        TSet<int> Used;
        for (const FString& Key : Inside(TEXT("bag")))
            Used.Add(int(Num(Item(Key), TEXT("slot"))));
        int Slot = 0;
        while (Used.Contains(Slot))
            ++Slot;
        const Obj Stored = Copy(Pocket);
        Stored->SetStringField(TEXT("area"), TEXT("bay"));
        Stored->SetStringField(TEXT("holder"), TEXT("bag"));
        Stored->SetNumberField(TEXT("slot"), Slot);
        Undo.Last().Key = Json({{TEXT("put"), Rows({Stored})}});
    }
    Toast(Str(Placed, TEXT("name")) + TEXT(" placed. Ctrl + Z to return it to Pockets."));
    return true;
#else
    return false;
#endif
}

void FIsland::LinkDroppedFolder(const FString& Folder)
{
    if (Testing) return;
    FString Path = Folder.TrimStartAndEnd().TrimQuotes();
    FPaths::NormalizeDirectoryName(Path);
    if (Path.IsEmpty() || FPaths::IsRelative(Path) || !FPaths::CollapseRelativeDirectories(Path) ||
        !IFileManager::Get().DirectoryExists(*Path))
    {
        Toast(TEXT("Choose an existing work folder."));
        return;
    }
    for (const auto& PairIt : Projects->Values)
    {
        const FString Existing = Str(PairIt.Value->AsObject(), TEXT("path"));
        if (!Existing.IsEmpty() && FPaths::IsSamePath(Existing, Path))
        {
            Corner = PairIt.Key;
            Save();
            Open(TEXT("Corners"));
            return;
        }
    }
    // Link only after the player accepts the path. No directory is copied,
    // created or edited when a folder is dropped into the game.
    const FString Key = Id();
    const FString Name = FPaths::GetCleanFilename(Path);
    const Obj Next = Copy(Projects);
    Next->SetObjectField(Key, Json({{TEXT("name"), Name.IsEmpty() ? Path : Name.Left(72)},
                                    {TEXT("path"), Path},
                                    {TEXT("thread"), TEXT("")},
                                    {TEXT("files"), List()},
                                    {TEXT("notes"), TEXT("")}}));
    if (Command(TEXT("prefs"), TEXT("projects"), Write(Next))->HasField(TEXT("error"))) return;
    Projects = Next;
    Corner = Key;
    Save();
    Open(TEXT("Corners"));
}
} // namespace Bay
