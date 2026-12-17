#include "Island.h"
#include "BayTiles.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"
#include "InputCoreTypes.h"
#include "Misc/App.h"
#include "RHI.h"
#if PLATFORM_WINDOWS
#include "Windows/WindowsHWrapper.h"
#endif

namespace Bay
{
void FIsland::ReleaseFrame(int Slot)
{
    UTexture2D* Texture = nullptr;
    if (Slot == -1)
    {
        Texture = Video;
        Video = nullptr;
        if (PlaybackScreen.IsValid()) PlaybackScreen->SetMaterial(0, Paint);
        PlaybackScreen.Reset();
    }
    else
        Frames.RemoveAndCopyValue(Slot, Texture);
    if (Texture) Owner->Resources.Remove(Texture);
}

void FIsland::Frame(int Slot)
{
    if (!Native.Frame) return;
    Pixels Image = Native.Frame(Slot);
    if (!Image.Data || !Image.Bytes) return;
    if (Slot == -1)
    {
        // The player renders a 16:9 canvas. Its status width and height are
        // the original recording size, independent of the output quality.
        for (int Width : {640, 1280, 1920})
        {
            if (Image.Bytes != SIZE_T(Width) * Width * 9 / 16 * 4) continue;
            Image.Width = Width;
            Image.Height = Width * 9 / 16;
            break;
        }
    }
    if (Image.Width <= 0 || Image.Height <= 0 || Image.Width > 16384 || Image.Height > 16384 ||
        Image.Bytes != SIZE_T(Image.Width) * Image.Height * 4)
        return;
    // Crop the client once, during the upload copy both views already need.
    // Calculator draws a draggable native title bar inside its client.
    const int SourcePitch = Image.Width * 4;
    if (Slot >= 0)
    {
        const FIntRect Region = ScreenRegion(Slot, {Image.Width, Image.Height});
        Image.Data += Region.Min.Y * SourcePitch + Region.Min.X * 4;
        Image.Width = Region.Width();
        Image.Height = Region.Height();
        Image.Bytes = SIZE_T(Image.Width) * Image.Height * 4;
    }
    auto CopyPixels = [&](uint8* Dest) {
        if (SourcePitch == Image.Width * 4)
            FMemory::Memcpy(Dest, Image.Data, Image.Bytes);
        else
            for (int Y = 0; Y < Image.Height; ++Y)
                FMemory::Memcpy(Dest + Y * Image.Width * 4, Image.Data + Y * SourcePitch, Image.Width * 4);
    };
    UTexture2D* Texture = Slot == -1 ? Video : Frames.FindRef(Slot);
    if (!Texture || Texture->GetSizeX() != Image.Width || Texture->GetSizeY() != Image.Height)
    {
        // Create once per resolution change. Desktop capture is already BGRA
        // and mpv is RGBA, so neither needs a software red/blue swap.
        TArray64<uint8> Cropped;
        if (SourcePitch != Image.Width * 4)
        {
            Cropped.SetNumUninitialized(Image.Bytes);
            CopyPixels(Cropped.GetData());
            Image.Data = Cropped.GetData();
        }
        Texture = UTexture2D::CreateTransient(Image.Width, Image.Height, Slot == -1 ? PF_R8G8B8A8 : PF_B8G8R8A8,
                                              NAME_None, TConstArrayView64<uint8>(Image.Data, int64(Image.Bytes)));
        if (!Texture) return;
        ReleaseFrame(Slot);
        Texture->NeverStream = true;
        Texture->SRGB = true;
        Texture->UpdateResource();
        Owner->Resources.Add(Texture);
        if (Slot == -1)
            Video = Texture;
        else
            Frames.Add(Slot, Texture);
        return;
    }
    // The next bridge call can reuse its CPU buffer. Keep one independent
    // copy until the render thread has consumed it, without a GPU fence.
    uint8* Data = static_cast<uint8*>(FMemory::Malloc(Image.Bytes));
    CopyPixels(Data);
    auto* Region = new FUpdateTextureRegion2D(0, 0, 0, 0, Image.Width, Image.Height);
    Texture->UpdateTextureRegions(0, 1, Region, Image.Width * 4, 4, Data,
                                  [](uint8* PixelsData, const FUpdateTextureRegion2D* Regions) {
                                      FMemory::Free(PixelsData);
                                      delete Regions;
                                  });
}

void FIsland::Play(const FString& Id)
{
    const FString Key = Id;
    const FString Asset = Str(Item(Key), TEXT("asset"));
    if (Asset.IsEmpty())
    {
        Toast(TEXT("Choose a recording first."));
        return;
    }
    if (MovieId == Key && !Flag(Movie, TEXT("ended")) && !Movie->HasField(TEXT("error")))
    {
        Open(TEXT("Media"), Key);
        return;
    }
    const Obj Options = Json({{TEXT("asset"), Asset},
                              {TEXT("silent"), Testing},
                              {TEXT("volume"), Num(Settings, TEXT("media_volume"), 70.)},
                              {TEXT("quality"), Quality >= 3   ? TEXT("high")
                                                : Quality == 0 ? TEXT("low")
                                                               : TEXT("medium")},
                              {TEXT("repeat"), Repeating}});
    const Obj Result = Command(TEXT("media"), TEXT("open"), Write(Options));
    if (Result->HasField(TEXT("error"))) return;
    ReleaseFrame(-1);
    Movie = Result;
    MovieId = Key;
    MovieOptions = false;
    TracksInfo.Reset();
    MoviePaused = false;
    NextMovie = 0.;
    Open(TEXT("Media"), Key);
}

bool FIsland::ScreenAction(const FString& Name, const FString& Value)
{
    if (Name == TEXT("slot"))
        DeskSlot = FMath::Clamp(FCString::Atoi(*Value), 0, 9);
    else if (Name == TEXT("maximize") && Focused >= 0)
        ToggleFlatSize();
    else if (Name == TEXT("release"))
        ForgetWindow(DeskSlot);
    else if (Name == TEXT("handover") && !Testing && BoundSlots.Contains(DeskSlot))
    {
        Open(TEXT(""));
        Command(TEXT("desktop"), TEXT("desktop"), {}, DeskSlot);
    }
    else if (Name == TEXT("spatial") && !Testing)
    {
        if (PaneManager) PaneManager->Select(DeskSlot);
        if (!Flag(Settings, TEXT("visor"))) Action(TEXT("wear:visorOn"));
        if (Monitor* M = Monitors.Find(DeskSlot); M && M->Area != Area) Arrange(DeskSlot, *M);
        Open(TEXT(""));
    }
    else if (Name == TEXT("bind") && !Testing)
    {
        const Obj Result = Command(TEXT("desktop"), TEXT("bind"), Value, DeskSlot);
        if (!Result->HasField(TEXT("error")))
        {
            ReleaseFrame(DeskSlot);
            ScreenViews.Add(DeskSlot).Info = Result;
            BoundSlots.Add(DeskSlot);
            AddWindow(DeskSlot);
            AwaitingDesk = DeskSlot;
            LaunchSlot = -1;
            Toast(FString::Printf(TEXT("Window connected to monitor %d."), DeskSlot + 1));
        }
    }
    else if (Name == TEXT("focus"))
    {
        if (!BoundSlots.Contains(DeskSlot))
        {
            StartApp(TEXT("desktop"));
            return true;
        }
        FocusWindow(DeskSlot);
    }
    else if (Name == TEXT("launch") && !Testing)
    {
        const Obj Result = Command(TEXT("desktop"), TEXT("launch"), Value);
        if (Flag(Result, TEXT("pending")))
            LaunchSlot = DeskSlot;
        else if (!Result->HasField(TEXT("error")))
            Listing = Command(TEXT("desktop"), TEXT("list"));
    }
    else if (Name == TEXT("stop"))
    {
        Movie = Command(TEXT("media"), TEXT("stop"));
        MovieId.Reset();
        MoviePaused = false;
        CaptureDevice.Reset();
        ReleaseFrame(-1);
        if (Panel == TEXT("Media")) Back();
    }
    else if (!MovieId.IsEmpty())
    {
        if (Name == TEXT("playback"))
        {
            MovieOptions = !MovieOptions;
            if (MovieOptions && Str(Movie, TEXT("state")) == TEXT("ready"))
                TracksInfo = Command(TEXT("media"), TEXT("tracks"));
        }
        else if (Name == TEXT("track"))
        {
            TArray<int> Choices;
            if (Value == TEXT("subtitle")) Choices.Add(0);
            for (const auto& V : Array(TracksInfo, TEXT("tracks")))
            {
                const Obj Info = V->AsObject();
                if (Str(Info, TEXT("kind")) == (Value == TEXT("audio") ? TEXT("audio") : TEXT("sub")))
                    Choices.Add(int(Num(Info, TEXT("id"))));
            }
            if (Choices.IsEmpty()) return true;
            const int Next = (Choices.IndexOfByKey(int(Num(Movie, Value))) + 1) % Choices.Num();
            Command(TEXT("media"), Value, FString::FromInt(Choices[Next]));
        }
        else if (Name == TEXT("pause"))
        {
            if (Flag(Movie, TEXT("ended"))) Command(TEXT("media"), TEXT("seek"), TEXT("0"));
            MoviePaused = !MoviePaused && !Flag(Movie, TEXT("ended"));
            Command(TEXT("media"), TEXT("pause"), MoviePaused ? TEXT("yes") : TEXT("no"));
        }
        else if (Name == TEXT("loop"))
        {
            Repeating = !Repeating;
            Command(TEXT("media"), TEXT("loop"), Repeating ? TEXT("yes") : TEXT("no"));
            Toast(Repeating ? TEXT("Repeating this recording.") : TEXT("Repeat turned off."));
        }
        else if (Name == TEXT("forward") || Name == TEXT("rewind"))
        {
            const double AtTime = FMath::Clamp(Num(Movie, TEXT("position")) + (Name == TEXT("forward") ? 10. : -10.),
                                               0., Num(Movie, TEXT("duration")));
            Command(TEXT("media"), TEXT("seek"), FString::SanitizeFloat(AtTime));
        }
        else if (Name == TEXT("volume") || Name == TEXT("speed") || Name == TEXT("seek") || Name == TEXT("audio") ||
                 Name == TEXT("subtitle") || Name == TEXT("large") || Name == TEXT("raise") ||
                 Name == TEXT("sidecar") || Name == TEXT("delay") || Name == TEXT("quality"))
        {
            const Obj Result = Command(TEXT("media"), Name, Value);
            if (Name == TEXT("volume") && !Result->HasField(TEXT("error")))
                Settings->SetNumberField(TEXT("media_volume"), FMath::Clamp(FCString::Atod(*Value), 0., 100.));
        }
        else
            return false;
    }
    else
        return false;
    return true;
}

void FIsland::PollScreens()
{
    if (!MovieId.IsEmpty())
    {
        Frame(-1);
        if (Elapsed >= NextMovie)
        {
            NextMovie = Elapsed + .084;
            Movie = Command(TEXT("media"), TEXT("status"));
            MoviePaused = Flag(Movie, TEXT("paused")) || Flag(Movie, TEXT("ended"));
            if (Movie->HasField(TEXT("error")) || !Item(MovieId))
            {
                ScreenAction(TEXT("stop"), {});
            }
            else if (Video)
            {
                const Prop* Device = Props.Find(CaptureDevice);
                Mesh* Screen = Device && Str(Item(MovieId), TEXT("holder")) == CaptureDevice ? Device->Screen : nullptr;
                if (PlaybackScreen.Get() != Screen)
                {
                    if (PlaybackScreen.IsValid()) PlaybackScreen->SetMaterial(0, Paint);
                    PlaybackScreen = Screen;
                    if (Screen) SetScreen(Screen, Video);
                }
            }
        }
    }
    if (Testing || (BoundSlots.IsEmpty() && LaunchSlot < 0)) return;
    if (LaunchSlot >= 0 && (DeskSlot != LaunchSlot || Panel != TEXT("Desktop") || Focused >= 0))
    {
        Command(TEXT("desktop"), TEXT("cancel_launch"));
        LaunchSlot = -1;
    }
    if (AwaitingDesk >= 0 &&
        (DeskSlot != AwaitingDesk || Panel != TEXT("Desktop") || Focused >= 0 || !BoundSlots.Contains(AwaitingDesk)))
        AwaitingDesk = -1;
    const bool Active = Focused >= 0 && (!PaneManager || PaneManager->Front == Focused);
    if (Active) Frame(Focused);
    if (Elapsed >= NextPreview)
    {
        NextPreview = Elapsed + 1. / 30.;
        const bool SlowFrame = Elapsed >= NextDormant;
        if (SlowFrame) NextDormant = Elapsed + .35;
        const bool Headset = Flag(Settings, TEXT("visor"));
        for (int Slot : BoundSlots)
        {
            if (Active && Slot == Focused) continue;
            // Hidden workspaces only need enough activity to notice a closed
            // source. Keep every visible tile and headset monitor live.
            const bool Visible = Focused >= 0 && SpatialFocus < 0
                                     ? PaneManager && PaneManager->Visible.Contains(Slot)
                                     : (Headset && ScreenShown(Slot)) || (Panel == TEXT("Desktop") && Slot == DeskSlot);
            if (!Visible && !SlowFrame && Slot != AwaitingDesk) continue;
            Frame(Slot);
        }
    }
    if (Elapsed < NextDesk) return;
    NextDesk = Elapsed + (LaunchSlot >= 0 || Focused >= 0 ? .084 : .35);
    ResizeWindows();
    if (LaunchSlot >= 0)
    {
        const Obj StateInfo = Command(TEXT("desktop"), TEXT("launch_status"));
        if (!Flag(StateInfo, TEXT("pending")))
        {
            const FString Token = Str(StateInfo, TEXT("token"));
            const int Slot = LaunchSlot;
            LaunchSlot = -1;
            if (!Token.IsEmpty())
            {
                DeskSlot = Slot;
                ScreenAction(TEXT("bind"), Token);
            }
        }
    }
    const Obj Info = Command(TEXT("desktop"), TEXT("info"));
    for (const auto& V : Array(Info, TEXT("monitors")))
    {
        const Obj Monitor = V->AsObject();
        const FString Status = Str(Monitor, TEXT("state"));
        const int Slot = int(Num(Monitor, TEXT("id"), -1));
        if (!BoundSlots.Contains(Slot)) continue;
        auto& View = ScreenViews.FindOrAdd(Slot);
        View.Info = Monitor;
        if (Slot == Focused && View.Active && int(Num(Info, TEXT("active"), -1)) != Focused) View.ResetInput();
        if (View.ResizePending && Elapsed >= View.Deadline) View.ResizePending = false;
        if (Slot == Focused && View.Resume && (!FApp::HasFocus() || Elapsed >= View.Deadline)) View.Resume = false;
        if (Slot == Focused && View.Resume && !View.ResizePending && Status == TEXT("live"))
        {
            View.Resume = false;
            const Obj Reply = Command(TEXT("desktop"), TEXT("focus"), {}, Slot);
            View.Active = int(Num(Reply, TEXT("active"), -1)) == Slot;
            DeskPoint = FIntPoint(-1, -1);
        }
        if (Slot == AwaitingDesk && Status == TEXT("live") && Frames.FindRef(Slot) && FApp::HasFocus())
        {
            AwaitingDesk = -1;
            if (LauncherVR)
            {
                LauncherVR = false;
                ScreenAction(TEXT("spatial"), {});
            }
            else
                ScreenAction(TEXT("focus"), {});
        }
        if (Status != TEXT("closed") && Status != TEXT("error")) continue;
        ForgetWindow(Slot);
        Toast(Str(Monitor, TEXT("error"), TEXT("The connected window closed.")));
    }
}

static int CharacterForKey(int VirtualKey, int Default, bool Shift)
{
#if PLATFORM_WINDOWS
    BYTE State[256] = {};
    WCHAR Characters[4] = {};
    State[VK_SHIFT] = Shift ? 0x80 : 0;
    State[VK_CAPITAL] = GetKeyState(VK_CAPITAL) & 1;
    State[VK_NUMLOCK] = GetKeyState(VK_NUMLOCK) & 1;
    const auto Layout = GetKeyboardLayout(0);
    const int Count =
        ToUnicodeEx(VirtualKey, MapVirtualKeyExW(VirtualKey, MAPVK_VK_TO_VSC, Layout), State, Characters, 4, 4, Layout);
    return Count == 1 ? int(Characters[0]) : 0;
#else
    return Default;
#endif
}

void FIsland::DesktopInput()
{
    if (Panel != TEXT("Desktop") || Focused < 0 || !BoundSlots.Contains(Focused)) return;
    if (!FApp::HasFocus())
    {
        if (PaneManager) PaneManager->Capture = {};
        if (auto* View = ScreenViews.Find(Focused); View && (View->Active || View->Resume))
        {
            if (!Testing) Command(TEXT("desktop"), TEXT("blur"));
            View->ResetInput();
            DeskPoint = FIntPoint(-1, -1);
            LastDeskClick = -1.;
        }
        return;
    }
    // A menu or window gesture can span the key-up of a key already held
    // in the client. Retire those keys before assigning input to the overlay.
    if (!Testing && PaneManager &&
        (Wrist.Dock || !PaneManager->Menu.IsEmpty() || PaneManager->Capture.Kind != FWindowManager::Grab::None))
    {
        if (auto* View = ScreenViews.Find(Focused); View && View->Active && !View->Keys.IsEmpty())
        {
            for (int Code : View->Keys)
                Command(TEXT("key"), {}, {}, Focused, Rows({Code, 0, 0, 0}));
            View->Keys.Reset();
        }
    }
    if (WindowKeys()) return;
    int W = 0, H = 0;
    PC->GetViewportSize(W, H);
    if (W <= 0 || H <= 64) return;
    auto Down = [this](const FKey& Key) { return PC->IsInputKeyDown(Key); };
    auto Press = [this](const FKey& Key) { return PC->WasInputKeyJustPressed(Key); };
    auto Up = [this](const FKey& Key) { return PC->WasInputKeyJustReleased(Key); };
    const bool Shift = Down(EKeys::LeftShift) || Down(EKeys::RightShift);
    const bool Ctrl = Down(EKeys::LeftControl) || Down(EKeys::RightControl);
    const bool Alt = Down(EKeys::LeftAlt) || Down(EKeys::RightAlt);
    float X = 0.f, Y = 0.f;
    const bool Pointing = PC->GetMousePosition(X, Y);
    if (Pointing) Mouse = Point(X, Y);
    FIntPoint Pixel(-1, -1);
    if (SpatialFocus != Focused && FlatInput({double(W), double(H)}, Pixel, Pointing)) return;
    // A press may have switched the keyboard seat. Read the active slot
    // only after hit-testing so the click and its release have one owner.
    UTexture2D* Texture = Frames.FindRef(Focused);
    if (Testing || !Texture || Focused < 0 || !BoundSlots.Contains(Focused) ||
        (PaneManager && (PaneManager->Front != Focused || !PaneManager->Here(Focused))))
        return;
    auto& View = ScreenViews.FindOrAdd(Focused);
    const int Width = Texture->GetSizeX(), HeightPx = Texture->GetSizeY();
    const bool OnScreen = Pointing && (SpatialFocus != Focused || SpatialPixel(Width, HeightPx, Pixel)) && Pixel.X >= 0;
    if (!OnScreen)
    {
        if (SpatialFocus == Focused && Pointing && !View.Held && Press(EKeys::LeftMouseButton))
        {
            Open(TEXT(""));
            return;
        }
        Pixel = DeskPoint;
    }
    else
        Pixel += View.Offset;
    if (!View.Active)
    {
        // Windows may have suspended the source or taken focus during Alt+Tab.
        // Require a fresh click, and never replay the click into another app.
        if (OnScreen && Press(EKeys::LeftMouseButton) && !View.ResizePending)
        {
            const Obj Info = Command(TEXT("desktop"), TEXT("focus"), {}, Focused);
            View.Active = int(Num(Info, TEXT("active"), -1)) == Focused;
            DeskPoint = FIntPoint(-1, -1);
        }
        return;
    }
    const int ButtonsDown = (Down(EKeys::LeftMouseButton) ? 1 : 0) | (Down(EKeys::RightMouseButton) ? 2 : 0) |
                            (Shift ? 4 : 0) | (Ctrl ? 8 : 0) | (Down(EKeys::MiddleMouseButton) ? 16 : 0);
    auto Send = [&](int Code) {
        Command(TEXT("pointer"), {}, {}, Focused, Rows({Code, Pixel.X, Pixel.Y, ButtonsDown}));
    };
    if (OnScreen && DeskPoint != Pixel)
    {
        DeskPoint = Pixel;
        Send(0);
    }
    const FKey MouseButtons[] = {EKeys::LeftMouseButton, EKeys::RightMouseButton, EKeys::MiddleMouseButton};
    for (int I = 0; I < 3; ++I)
    {
        if (OnScreen && Press(MouseButtons[I]))
        {
            View.Held |= 1 << I;
            const bool Double = ClickButton == I + 1 && Elapsed - LastDeskClick < .45 &&
                                FMath::Abs(ClickPoint.X - Pixel.X) < 5 && FMath::Abs(ClickPoint.Y - Pixel.Y) < 5;
            Send((Double ? 11 : 1) + I);
            LastDeskClick = Double ? -1. : Elapsed;
            ClickButton = I + 1;
            ClickPoint = Pixel;
        }
        if (Up(MouseButtons[I]) && (View.Held & (1 << I)))
        {
            View.Held &= ~(1 << I);
            Send(-1 - I);
        }
    }
    if (OnScreen && Press(EKeys::MouseScrollUp)) Send(Shift ? 6 : 4);
    if (OnScreen && Press(EKeys::MouseScrollDown)) Send(Shift ? 7 : 5);

    if (DesktopKeys.IsEmpty())
    {
        TArray<FKey> All;
        EKeys::GetAllKeys(All);
        for (const FKey& Key : All)
        {
            if (Key.IsGamepadKey() || Key.IsMouseButton() || Key.IsModifierKey() || Key == EKeys::Escape ||
                Key == EKeys::F8 || Key == EKeys::F9)
                continue;
            const uint32 *VK = nullptr, *Character = nullptr;
            FInputKeyManager::Get().GetCodesFromKey(Key, VK, Character);
            if (VK && *VK > 0 && *VK <= 254) DesktopKeys.Add(Key);
        }
    }
    const int Modifiers = int(Shift) + 2 * int(Ctrl) + 4 * int(Alt);
    for (const FKey& Key : DesktopKeys)
    {
        const bool DownNow = Press(Key), Released = Up(Key);
        if (!DownNow && !Released) continue;
        const uint32 *VK = nullptr, *Character = nullptr;
        FInputKeyManager::Get().GetCodesFromKey(Key, VK, Character);
        if (!VK) continue;
        const int Code = int(*VK);
        if (DownNow)
        {
            if (Alt && (Key == EKeys::Tab || Key == EKeys::F4)) continue;
            View.Keys.Add(Code);
            const int Unicode = CharacterForKey(Code, Character ? int(*Character) : 0, Shift);
            Command(TEXT("key"), {}, {}, Focused, Rows({Code, Unicode, 1, Modifiers}));
        }
        if (Released && View.Keys.Remove(Code)) Command(TEXT("key"), {}, {}, Focused, Rows({Code, 0, 0, Modifiers}));
    }
}
} // namespace Bay
