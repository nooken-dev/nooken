#include "Island.h"
#include "BayTiles.h"
#include "Engine/GameViewportClient.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "HAL/FileManager.h"
#include "UnrealClient.h"

namespace Bay
{
void FIsland::ClientSize(int& Width, int& HeightPixels) const
{
    PC->GetViewportSize(Width, HeightPixels);
    HeightPixels = FMath::Max(0, HeightPixels - CaptionPixels);
}

bool FIsland::ProjectPoint(const FVector& WorldPoint, Point& Pixel) const
{
    if (!PC->ProjectWorldLocationToScreen(WorldPoint, Pixel)) return false;
    Pixel.Y -= CaptionPixels;
    return true;
}

bool FIsland::ProjectRay(double X, double Y, FVector& Origin, FVector& Direction) const
{
    return PC->DeprojectScreenPositionToWorld(X, Y + CaptionPixels, Origin, Direction);
}

bool FIsland::UpdatePointer()
{
    if (WaylandTest) return true;
#if PLATFORM_LINUX
    // UE's Linux IsMouseAttached looks for physical /sys/class/input/mouse*
    // nodes. WSLg delivers valid Wayland pointer events without any nodes.
    // Slate already converted those events into local viewport pixels.
    const auto* Client = PC->GetWorld()->GetGameViewport();
    if (!Client || !Client->Viewport) return false;
    FIntPoint Pixel(-1, -1);
    Client->Viewport->GetMousePos(Pixel);
    if (Pixel.X < 0 || Pixel.Y < CaptionPixels) return false;
    Mouse = Point(Pixel.X, Pixel.Y - CaptionPixels);
#else
    float X = 0.f, Y = 0.f;
    if (!PC->GetMousePosition(X, Y)) return false;
    Mouse = Point(X, Y);
#endif
    return true;
}

// Test the catalogue bounds in local space. The decorative meshes have no
// physics bodies, so picking stays independent of their triangle counts.
static double PickDepth(const FVector& Start, const FVector& Direction, FVector Size)
{
    Size.X = FMath::Max(12., Size.X);
    Size.Y = FMath::Max(12., Size.Y);
    Size.Z = FMath::Max(10., Size.Z);
    const FVector Min(-Size.X * .5, -Size.Y * .5, 0.);
    const FVector Max(Size.X * .5, Size.Y * .5, Size.Z);
    double Near = 0., Far = 14000.;
    for (int Axis = 0; Axis < 3; ++Axis)
    {
        if (FMath::Abs(Direction[Axis]) < 1.e-7)
        {
            if (Start[Axis] < Min[Axis] || Start[Axis] > Max[Axis]) return -1.;
            continue;
        }
        const double A = (Min[Axis] - Start[Axis]) / Direction[Axis];
        const double B = (Max[Axis] - Start[Axis]) / Direction[Axis];
        Near = FMath::Max(Near, FMath::Min(A, B));
        Far = FMath::Min(Far, FMath::Max(A, B));
        if (Near > Far) return -1.;
    }
    return Near;
}

void FIsland::Aim()
{
    Hover.Reset();
    Nearby.Reset();
    UiHover = false;
    const bool HasMouse = UpdatePointer();
    for (const auto& B : Buttons)
        if (B.Box.IsInside(Mouse))
        {
            UiHover = true;
            break;
        }

    ValidGround = ProjectRay(Mouse.X, Mouse.Y, RayStart, Ray) && Ray.Z < -.001;
    if (ValidGround)
    {
        Ground = Flat(RayStart - Ray * (RayStart.Z / Ray.Z));
        if (Outside() && (FMath::Abs(Ground.X) > 19. || FMath::Abs(Ground.Y) > 15.))
            for (int I = 0; I < 3; ++I)
                Ground = Flat(RayStart + Ray * ((100. * Height(Ground) - RayStart.Z) / Ray.Z));
    }
    if (!Panel.IsEmpty() && !Editing() && Panel != TEXT("Camera")) return;
    if (ValidGround && !UiHover && !Editing() && PickMonitor()) return;
    double Closest = 14000., Reach = 190.;
    const FVector Position = World(Player, .86);
    auto Test = [&](const FString& Key, const FTransform& T, const FVector& Size, bool CanUse,
                    const FString* Kind = nullptr) {
        if (CanUse)
        {
            const FVector P = T.InverseTransformPosition(Position);
            const double Dx = FMath::Max(0., FMath::Abs(P.X) - .5 * Size.X);
            const double Dy = FMath::Max(0., FMath::Abs(P.Y) - .5 * Size.Y);
            const double Score = FMath::Sqrt(Dx * Dx + Dy * Dy) + FMath::Abs(P.Z - .5 * Size.Z) * .2;
            if (Score < Reach)
            {
                const bool Decor =
                    Kind && (*Kind == TEXT("rug") || *Kind == TEXT("stepping_stones") || *Kind == TEXT("flowers") ||
                             *Kind == TEXT("tulips") || *Kind == TEXT("sunflowers") || *Kind == TEXT("hedge") ||
                             *Kind == TEXT("fence") || *Kind == TEXT("wall") || *Kind == TEXT("window") ||
                             *Kind == TEXT("arch") || *Kind == TEXT("rose_arch"));
                if (!Decor)
                {
                    Reach = Score;
                    Nearby = Key;
                }
            }
        }
        if (!ValidGround || UiHover || (!HasMouse && !Testing)) return;
        const double Depth =
            PickDepth(T.InverseTransformPosition(RayStart), T.InverseTransformVectorNoScale(Ray), Size);
        if (Depth >= 0. && Depth < Closest)
        {
            Closest = Depth;
            Hover = Key;
        }
    };
    for (const auto& PairIt : Props)
    {
        const Prop& P = PairIt.Value;
        if (!P.Root->IsVisible() || (!Moving.IsEmpty() && (P.Id == Moving || Selection.Contains(P.Id)))) continue;
        Test(P.Id, P.Transform, P.Size, !P.Roof && !Editing(), &P.Kind);
    }
    if (Editing()) return;
    if (Outside())
    {
        for (int I = 1; I < People.Num(); ++I)
            Test(People[I].Kind, People[I].Root->GetComponentTransform(), FVector(75, 75, 135), true);
    }
    else
        Test(TEXT("exit"), Pose({0., Extents().Y - .06}, 0., 0.), FVector(40, 182, 225), true);
}

void FIsland::Open(const FString& Name, const FString& Target)
{
    const FString Next = Name, Key = Target;
    if (Next == TEXT("Corners") && (Panel == TEXT("Phone") || Panel == TEXT("Apps") || Panel.IsEmpty()))
    {
        CornerQuery.Reset();
        CornerDetail = Corner;
        ShowStored = false;
    }
    if (Lens.Active && Next != TEXT("Camera"))
    {
        Zoom = Lens.Zoom;
        Pitch = Lens.Pitch;
        Orbit = Lens.Orbit;
        if (Lens.Hidden) People[0].Root->SetHiddenInGame(false, true);
        Lens = PhotoView{};
        GestureTime = 0.;
    }
    if (!Lens.Active && Next == TEXT("Camera"))
    {
        Lens.Active = true;
        Lens.Zoom = Zoom;
        Lens.Pitch = Pitch;
        Lens.Orbit = Orbit;
    }
    if (Studio) CloseStudio(Next);
    if (PastePreview && Next != TEXT("Paste")) ClearClipboardImage();
    if (CarryDrag) ClearBrush();
    DropAction.Reset();
    CancelEntry();
    StopRoute();
    if (Focused >= 0)
    {
        ResetDesktopFocus();
        Command(TEXT("desktop"), TEXT("blur"));
        Focused = -1;
    }
    if (!App.IsEmpty())
    {
        AppResult(App, Command(App, TEXT("hide")));
        App.Reset();
    }
    if (Next.IsEmpty() || Next == TEXT("Phone") || Next == TEXT("Build"))
        Navigation.Reset();
    else if (!Panel.IsEmpty() && (Panel != Next || Key != Selected))
    {
        Navigation.Emplace(Panel, Selected);
        if (Navigation.Num() > 24) Navigation.RemoveAt(0);
    }
    if (Editing() && Next != TEXT("Build"))
    {
        ClearBrush();
        Destroy(GridRoot);
    }
    if (Next == TEXT("Build") && !Editing())
    {
        Plan = Player;
        ConstructionGrid();
        if (!Journal) Journal = Command(TEXT("prefs"), TEXT("journal"));
        if (Section.IsEmpty()) Section = TEXT("Homes");
    }
    Panel = Next;
    Selected = Key;
    if (!Testing && (Next == TEXT("Browser") || Next == TEXT("Editor") || Next == TEXT("Reader") ||
                     Next == TEXT("Table") || Next == TEXT("Pip") || Next == TEXT("Desktop")))
    {
        const FString PageName = Next == TEXT("Pip")       ? TEXT("codex")
                                 : Next == TEXT("Desktop") ? TEXT("t3")
                                                           : Next.ToLower();
        auto Project = Child(Projects, Corner);
        auto Previous = Child(Project, TEXT("resume"));
        if (Project && (Str(Previous, TEXT("page")) != PageName || Str(Previous, TEXT("id")) != Key))
        {
            Project->SetObjectField(TEXT("resume"), Json({{TEXT("page"), PageName}, {TEXT("id"), Key}}));
            SaveProjectsAt = Elapsed + .25;
        }
    }
    ParentPanel = Navigation.IsEmpty() ? FString() : Navigation.Last().Key;
    Page = 0;
    DragKey.Reset();
    HoldingRight = Dragging = Marquee = false;
    Buttons.Reset();
    if (Panel == TEXT("Build") && !Key.IsEmpty()) SelectBrush(KindOf(Key), Key);
}

void FIsland::Back()
{
    if (Entry.IsValid())
    {
        CancelEntry();
        return;
    }
    if (Focused >= 0)
    {
        if (!CancelFlatDrag()) Open(TEXT(""));
        return;
    }
    if (Editing() && !PlaceOnly && (!Brush.IsEmpty() || !Selection.IsEmpty()))
    {
        ClearBrush();
        return;
    }
    if (!Navigation.IsEmpty())
    {
        const auto Prev = Navigation.Pop();
        Panel.Reset();
        if (Prev.Key == TEXT("Browser"))
            StartApp(TEXT("web"));
        else if (Prev.Key == TEXT("Editor"))
            StartApp(TEXT("editor"), Prev.Value);
        else if (Prev.Key == TEXT("Reader"))
            StartApp(TEXT("reader"), Prev.Value);
        else
            Open(Prev.Key, Prev.Value);
        return;
    }
    if (!Panel.IsEmpty())
    {
        Open(TEXT(""));
        return;
    }
    if (Waiting || NextPoint < Route.Num())
        StopRoute();
    else if (!Hand.IsEmpty())
        Pickup(TEXT(""));
    else if (!Seat.IsEmpty())
        Seat.Reset();
    else
        Open(TEXT("Settings"));
}

void FIsland::DropIntoSlot(int Index)
{
    if (!QuickSlots.IsValidIndex(Index)) return;
    const FString Key = Moving, Target = QuickSlots[Index];
    if (Target == Key) return;
    if (Accepts(Target, Key))
    {
        StoreItem(Key, Target);
        return;
    }
    if (Str(Item(Key), TEXT("holder")) != TEXT("bag") && !StoreItem(Key, TEXT("bag"))) return;
    TArray<FString> Keys = QuickSlots;
    const int Existing = Keys.IndexOfByKey(Key);
    if (Existing != INDEX_NONE)
        Keys.Swap(Existing, Index);
    else
        Keys[Index] = Key;
    List Saved;
    for (const auto& Slot : Keys)
        Saved.Add(Field(Slot).Value);
    Settings->SetArrayField(TEXT("quick"), Saved);
    RefreshQuick();
    Save();
}

bool FIsland::PointerDrag(bool Pressed, bool Released, bool Fine, bool RotateNow)
{
    if (Editing() || (!Panel.IsEmpty() && Panel != TEXT("Pockets") && Panel != TEXT("Contents") &&
                      Panel != TEXT("Find") && Panel != TEXT("Album")))
        return false;
    auto ButtonAtPointer = [&]() {
        for (int I = Buttons.Num() - 1; I >= 0; --I)
            if (Buttons[I].Box.IsInside(Mouse)) return Buttons[I].Command;
        return FString();
    };
    if (!CarryDrag && Pressed && UiHover)
    {
        const FString Cmd = ButtonAtPointer();
        FString Key;
        if (Cmd.StartsWith(TEXT("quick:")))
        {
            const int Slot = FCString::Atoi(*Cmd.Mid(6));
            if (QuickSlots.IsValidIndex(Slot)) Key = QuickSlots[Slot];
        }
        else if (Cmd.StartsWith(TEXT("inspect:")))
            Key = Cmd.Mid(8);
        else if (Panel == TEXT("Album") && Cmd.StartsWith(TEXT("use:")))
            Key = Cmd.Mid(4);
        if (!Key.IsEmpty())
        {
            DropAction = Cmd;
            DragKey = Key;
            DragStart = Mouse;
        }
    }
    if (!CarryDrag && !DragKey.IsEmpty())
    {
        const FString Kind = KindOf(DragKey);
        const bool Portable = Flag(Spec(Kind), TEXT("small")) || Kind == TEXT("case") || Kind == TEXT("basket");
        if (Portable && Point::Distance(Mouse, DragStart) > 5.)
        {
            const FString Key = DragKey;
            Open(TEXT(""));
            CarryDrag = true;
            SelectBrush(Kind, Key);
            Dragging = true;
            Aim();
        }
        else if (!DropAction.IsEmpty())
        {
            if (Released)
            {
                const FString Cmd = DropAction;
                DragKey.Reset();
                DropAction.Reset();
                if (ButtonAtPointer() == Cmd) Action(Cmd);
            }
            return true;
        }
    }
    if (!CarryDrag) return false;
    if (RotateNow) Action(Fine ? TEXT("fine") : TEXT("rotate"));
    Preview();
    if (Released || !PC->IsInputKeyDown(EKeys::LeftMouseButton))
    {
        const FString Cmd = ButtonAtPointer();
        if (Cmd.StartsWith(TEXT("quick:")))
            DropIntoSlot(FCString::Atoi(*Cmd.Mid(6)));
        else if (Cmd == TEXT("Pockets"))
            StoreItem(Moving, TEXT("bag"));
        else if (!UiHover)
            Place();
        ClearBrush();
    }
    return true;
}

void FIsland::Input(double Dt)
{
    auto Down = [this](FKey Key) { return PC->IsInputKeyDown(Key); };
    auto Press = [this](FKey Key) { return PC->WasInputKeyJustPressed(Key); };
    auto Release = [this](FKey Key) { return PC->WasInputKeyJustReleased(Key); };
    const bool Shift = Down(EKeys::LeftShift) || Down(EKeys::RightShift);
    const bool Ctrl = Down(EKeys::LeftControl) || Down(EKeys::RightControl);
    const bool Alt = Down(EKeys::LeftAlt) || Down(EKeys::RightAlt);
    const bool Esc = Press(EKeys::Escape);
    if (Panel.IsEmpty() && !Flag(Settings, TEXT("intro")) && Focused < 0)
    {
        FirstInput |= Press(EKeys::LeftMouseButton) || Press(EKeys::RightMouseButton) || Down(EKeys::W) ||
                      Down(EKeys::A) || Down(EKeys::S) || Down(EKeys::D);
        if (FirstInput && (HintElapsed += Dt) > 13.5)
        {
            Settings->SetBoolField(TEXT("intro"), true);
            Save();
        }
    }
    if (RadioInput()) return;
    if (BagInput()) return;
    // Godot's WSL bindings use left Alt so AltGr still reaches the client.
    if (Wayland && !Entry && (Panel.IsEmpty() || Focused >= 0) && Ctrl && Down(EKeys::LeftAlt) &&
        !Down(EKeys::RightAlt))
    {
        const TCHAR* Shortcut = Shift && Press(EKeys::F)                            ? TEXT("open:nautilus")
                                : Shift && Press(EKeys::N)                          ? TEXT("open:editor")
                                : Shift && Press(EKeys::Q)                          ? TEXT("open:calculator")
                                : Shift && Press(EKeys::A)                          ? TEXT("open:t3")
                                : Shift && (Press(EKeys::B) || Press(EKeys::Enter)) ? TEXT("open:web")
                                : Press(EKeys::Enter)                               ? TEXT("open:terminal")
                                                                                    : nullptr;
        if (Shortcut)
        {
            LauncherAction(Shortcut);
            return;
        }
    }
    if (Entry.IsValid() || Focused >= 0)
    {
        if (Esc)
            Back();
        else if (Focused >= 0 && Press(EKeys::F8))
        {
            if (Wayland && Ctrl && PaneManager)
                FocusWindow(WindowManager().Next(Shift ? -1 : 1));
            else
                OpenLauncherDesk();
        }
        else if (Focused >= 0 && Press(EKeys::F9))
            Stats = !Stats;
        else if (Focused >= 0)
            DesktopInput();
        if (!DesktopQuiet()) Walk(Point::ZeroVector, false, Dt);
        return;
    }
    Aim();
    if (!BoundSlots.IsEmpty() && Panel.IsEmpty() && WindowKeys())
    {
        Walk(Point::ZeroVector, false, Dt);
        return;
    }
    if (SettingsInput()) return;
    if (LauncherInput()) return;
    if (SpatialInput())
    {
        Walk(Point::ZeroVector, false, Dt);
        return;
    }
    if (StudioInput())
    {
        Walk(Point::ZeroVector, false, Dt);
        return;
    }
    if (WorkspaceInput()) return;
    if (Panel == TEXT("Paste"))
    {
        CropImage();
        if (Ctrl && Press(EKeys::S))
        {
            SaveClipboardImage();
            return;
        }
    }
    if (Esc && (CarryDrag || !DropAction.IsEmpty()))
    {
        ClearBrush();
        DropAction.Reset();
        return;
    }
    if (PointerDrag(Press(EKeys::LeftMouseButton), Release(EKeys::LeftMouseButton), Shift, Press(EKeys::R)))
    {
        Walk(Point::ZeroVector, false, Dt);
        return;
    }
    if (ShutterTime > 0. && Elapsed >= ShutterTime && !FScreenshotRequest::IsScreenshotRequested())
    {
        ShutterTime = 0.;
        if (IFileManager::Get().FileSize(*Snapshot) > 0)
        {
            Task(TEXT("import"), Json({{TEXT("path"), Snapshot}, {TEXT("holder"), TEXT("bag")}}));
            Toast(TEXT("Photo saved to Snapshots"));
        }
        else
            Toast(TEXT("Could not save the photo"));
    }
    if (Esc)
    {
        Back();
        return;
    }
    if (Press(EKeys::F9)) Stats = !Stats;
    if (Press(EKeys::Tab))
    {
        Open(Panel == TEXT("Phone") ? TEXT("") : TEXT("Phone"));
        return;
    }
    if (Press(EKeys::F8) || (Ctrl && Down(EKeys::LeftAlt) && (Press(EKeys::SpaceBar) || Press(EKeys::A))) ||
        ((Down(EKeys::LeftCommand) || Down(EKeys::RightCommand)) && Press(EKeys::SpaceBar)))
    {
        Action(TEXT("launcher:apps"));
        return;
    }
    static const FKey Numbers[] = {EKeys::Zero, EKeys::One, EKeys::Two,   EKeys::Three, EKeys::Four,
                                   EKeys::Five, EKeys::Six, EKeys::Seven, EKeys::Eight, EKeys::Nine};
    int Digit = -1;
    for (int I = 0; I < 10; ++I)
        if (Press(Numbers[I]))
        {
            Digit = I;
            break;
        }
    if (Ctrl)
    {
        if (Digit >= 1 && Digit <= 6)
        {
            const auto ProjectKeys = CornerKeys();
            if (!ProjectKeys[Digit - 1].IsEmpty())
            {
                Open(TEXT(""));
                Action(TEXT("corner:") + ProjectKeys[Digit - 1]);
                if (Shift) ResumeCorner();
            }
            else
                Toast(TEXT("Assign this key in Project settings"));
            return;
        }
        if (Press(EKeys::V) && (Panel.IsEmpty() || Panel == TEXT("Pockets") || Panel == TEXT("Album")))
        {
            Action(TEXT("paste"));
            return;
        }
        if (Shift && Press(EKeys::Q))
        {
            Open(TEXT(""));
            return;
        }
        if (Press(EKeys::Z) || Press(EKeys::Y))
        {
            Action((Shift || Press(EKeys::Y)) ? TEXT("redo") : TEXT("undo"));
            return;
        }
        if (Editing() && Press(EKeys::D))
        {
            Action(TEXT("duplicate:") + Selected);
            return;
        }
        if (Editing() && Press(EKeys::S))
        {
            Action(TEXT("saveSet"));
            return;
        }
        if (Press(EKeys::L))
        {
            Action(TEXT("app:web"));
            if (!Wayland && !Entry) Ask(TEXT("address"));
            return;
        }
        if (Press(EKeys::K) && Alt)
        {
            Open(TEXT("Search"));
            Ask(TEXT("search"), Query);
            return;
        }
        if (Press(EKeys::K))
        {
            Action(TEXT("app:editor"));
            return;
        }
        if (Press(EKeys::J))
        {
            Open(TEXT("Pip"));
            Ask(TEXT("pip"));
            return;
        }
        if (Press(EKeys::T))
        {
            Action(TEXT("launcher:open:t3"));
            return;
        }
        if (Press(EKeys::SpaceBar))
        {
            ResumeCorner();
            return;
        }
        if (Press(EKeys::O))
        {
            Ask(TEXT("import"));
            return;
        }
        if (Press(EKeys::F))
        {
            Ask(TEXT("search"), Query);
            return;
        }
    }
    if (Alt && Digit >= 0 && Panel.IsEmpty())
    {
        if (Digit == 0)
            Open(TEXT("Keypad"));
        else
            DeskKey(Digit - 1);
        return;
    }
    if (Press(EKeys::I) && (Panel.IsEmpty() || Panel == TEXT("Pockets")))
    {
        Open(Panel.IsEmpty() ? TEXT("Pockets") : TEXT(""));
        return;
    }
    if (Press(EKeys::B) && (Panel.IsEmpty() || Editing()))
    {
        Open(Editing() ? TEXT("") : TEXT("Build"));
        return;
    }
    if (Press(EKeys::H) && (Panel.IsEmpty() || Panel == TEXT("Watch")))
    {
        Open(Panel.IsEmpty() ? TEXT("Watch") : TEXT(""));
        return;
    }
    if (Panel.IsEmpty() && !Ctrl && !Alt)
    {
        const FString Key = Hover.IsEmpty() ? Nearby : Hover;
        if (Digit >= 1 && Digit <= 6)
        {
            Action(TEXT("quick:") + FString::FromInt(Digit - 1));
            return;
        }
        if (Press(EKeys::V)) Action(TEXT("toggle:visor"));
        if (Press(EKeys::E) || Press(EKeys::SpaceBar))
        {
            if (Press(EKeys::SpaceBar) && !Hand.IsEmpty())
                Interact(Hand, true);
            else
                Interact(Key);
            return;
        }
        if (Press(EKeys::F) && !Key.IsEmpty())
        {
            Interact(Key, true);
            return;
        }
        if (Press(EKeys::X))
        {
            Action(TEXT("move:") + (Hand.IsEmpty() ? Hover : Hand));
            return;
        }
        if (Press(EKeys::C))
        {
            Open(TEXT("Camera"));
            return;
        }
        if (Press(EKeys::M))
        {
            Open(TEXT("Corners"));
            return;
        }
        if (Press(EKeys::T))
        {
            Open(TEXT("Travel"));
            return;
        }
        if (Press(EKeys::F1))
        {
            Open(TEXT("Guide"));
            return;
        }
        if (Press(EKeys::Home))
        {
            Travel(Area);
            return;
        }
    }
    if (Panel == TEXT("Camera") && (Press(EKeys::SpaceBar) || Press(EKeys::Enter) || Press(EKeys::C)))
    {
        Action(TEXT("capture"));
        return;
    }
    if (Lens.Active && Press(EKeys::G) && !Ctrl) Action(TEXT("guides"));
    if (Press(EKeys::LeftMouseButton) && UiHover)
    {
        for (int I = Buttons.Num() - 1; I >= 0; --I)
        {
            if (!Buttons[I].Box.IsInside(Mouse)) continue;
            const FString Cmd = Buttons[I].Command;
            Action(Cmd);
            return;
        }
    }
    const int Scroll = int(Press(EKeys::MouseScrollUp)) - int(Press(EKeys::MouseScrollDown));
    if (Scroll && (UiHover || (!Panel.IsEmpty() && !Editing() && Panel != TEXT("Camera"))))
        Action(Scroll > 0 ? TEXT("prev") : TEXT("next"));
    if (!Panel.IsEmpty() && !Editing() && Panel != TEXT("Camera"))
    {
        if (Press(EKeys::RightMouseButton)) Back();
        Walk(Point::ZeroVector, false, Dt);
        return;
    }
    if (Press(EKeys::RightMouseButton) && !UiHover)
    {
        LastMouse = Mouse;
        DragDistance = 0.;
        HoldingRight = true;
    }
    if (HoldingRight)
    {
        const Point Delta = Mouse - LastMouse;
        DragDistance += Delta.Size();
        LastMouse = Mouse;
        Orbit -= Delta.X * .0063;
        if (Editing())
            PlanPitch = FMath::Clamp(PlanPitch + Delta.Y * .198, 17., 85.);
        else
            Pitch = FMath::Clamp(Pitch + Delta.Y * .152, 7., 64.);
        if (!Down(EKeys::RightMouseButton))
        {
            HoldingRight = false;
            if (DragDistance < 5. && !UiHover)
            {
                if (Editing())
                    ClearBrush();
                else if (!Hover.IsEmpty() && Panel.IsEmpty())
                    Interact(Hover, true);
            }
        }
    }
    if (!UiHover && Scroll)
    {
        if (Editing())
            PlanZoom = FMath::Clamp(PlanZoom * FMath::Pow(1.104, -double(Scroll)), 3.4, 43.);
        else
            Zoom = FMath::Clamp(Zoom * FMath::Pow(1.135, -double(Scroll)), 3.31, 21.);
    }
    if (Press(EKeys::MiddleMouseButton))
    {
        Orbit = 0.;
        if (Lens.Active)
            Action(TEXT("resetLens"));
        else if (Editing())
        {
            PlanPitch = 52.;
            PlanZoom = 13.8;
        }
        else
        {
            Pitch = Outside() ? 31. : 36.;
            Zoom = Outside() ? 10.72 : 9.45;
        }
    }
    Point D = Point::ZeroVector;
    if (!Ctrl && !Alt && !Dragging)
    {
        D.X = int(Down(EKeys::D) || Down(EKeys::Right)) - int(Down(EKeys::A) || Down(EKeys::Left));
        D.Y = int(Down(EKeys::S) || Down(EKeys::Down)) - int(Down(EKeys::W) || Down(EKeys::Up));
        Orbit += Dt * 1.92 * (int(Down(EKeys::Q)) - int(Down(Editing() ? EKeys::E : EKeys::R)));
    }
    const bool Click = Press(EKeys::LeftMouseButton) && !UiHover;
    const bool Released = Release(EKeys::LeftMouseButton);
    if (Lens.Active)
    {
        if (Click)
        {
            Lens.Drag = true;
            Lens.Last = Mouse;
        }
        if (!Down(EKeys::LeftMouseButton)) Lens.Drag = false;
        if (Lens.Drag)
        {
            int Width, HeightPixels;
            ClientSize(Width, HeightPixels);
            const double Span = 2. * Distance * FMath::Tan(FMath::DegreesToRadians(19.9));
            Lens.Pan += Point(Lens.Last.X - Mouse.X, Mouse.Y - Lens.Last.Y) * (Span / FMath::Max(1, HeightPixels));
            Lens.Last = Mouse;
        }
    }
    if (Editing())
    {
        const Point Limit = Extents();
        Plan += Rotate(D.GetSafeNormal(), -Yaw) * Dt * (Shift ? 13. : 6.);
        Plan.X = FMath::Clamp(Plan.X, -Limit.X, Limit.X);
        Plan.Y = FMath::Clamp(Plan.Y, -Limit.Y, Limit.Y);
        if (Press(EKeys::G)) Action(TEXT("grid"));
        if (Press(EKeys::H)) Action(TEXT("roofs"));
        if (Press(EKeys::M) && !Selected.IsEmpty()) Action(TEXT("move:") + Selected);
        if (Press(EKeys::Delete)) EraseSelection(false);
        if (Press(EKeys::R)) Action(Shift ? TEXT("fine") : TEXT("rotate"));
        if (Press(EKeys::C)) Action(TEXT("style:") + FString::FromInt((Style + 1) % 6));
        if (Press(EKeys::LeftBracket) || Press(EKeys::RightBracket))
        {
            Lift = FMath::Clamp(Lift + (Press(EKeys::LeftBracket) ? -.05 : .05), 0., 3.);
            ReusePreview = false;
        }
        if (Click && Brush.IsEmpty())
        {
            DragStart = Mouse;
            Marquee = Ctrl || !Item(Hover);
            if (!Marquee)
            {
                if (Shift || !Selection.Contains(Hover)) SelectGroup(Hover, Shift);
                if (!Shift) DragKey = Hover;
            }
            else if (!Shift)
                SelectGroup(TEXT(""));
        }
        if (Marquee && Released)
        {
            Marquee = false;
            const FBox2D Rectangle(DragStart.ComponentMin(Mouse), DragStart.ComponentMax(Mouse));
            for (const auto& It : Props)
            {
                Point Screen;
                if (It.Value.Root->IsVisible() &&
                    ProjectPoint(It.Value.Transform.GetLocation(), Screen) &&
                    Rectangle.IsInside(Screen) && !Selection.Contains(It.Key))
                    SelectGroup(It.Key, true);
            }
        }
        if (!DragKey.IsEmpty() && Point::Distance(Mouse, DragStart) > 5.)
        {
            SelectBrush(KindOf(DragKey), DragKey);
            DragKey.Reset();
            Dragging = true;
        }
        if (!Brush.IsEmpty())
        {
            const bool PaintTiles = Flag(Spec(Brush), TEXT("paint")) || Brush == TEXT("scrub");
            if (Click && Moving.IsEmpty() && (Brush == TEXT("wall") || Brush == TEXT("fence") || Brush == TEXT("roof")))
            {
                Drawing = Dragging = true;
                StrokeStart = Ground;
            }
            if (Click && PaintTiles)
            {
                PaintStroke = Json();
                LastCell = FirstCell = FIntPoint(FMath::FloorToInt32(Ground.X), FMath::FloorToInt32(Ground.Y));
                Dragging = true;
            }
            if (PaintStroke && !UiHover && ValidGround)
                PaintLine({FMath::FloorToInt32(Ground.X), FMath::FloorToInt32(Ground.Y)}, Shift);
            Preview();
            if (Dragging && Released)
            {
                Dragging = false;
                if (!UiHover)
                    Place();
                else if (PlaceOnly)
                    Open(TEXT(""));
                else if (!PaintTiles && !Drawing)
                    ClearBrush();
                Drawing = false;
                PaintStroke.Reset();
            }
            else if ((Click && !PaintTiles && !Drawing) || Press(EKeys::Enter))
                Place();
        }
        if (Released) DragKey.Reset();
    }
    else if (Panel.IsEmpty())
    {
        if (Click)
        {
            if (!Hover.IsEmpty())
            {
                DragKey = Hover;
                DragStart = Mouse;
            }
            else if (!Hand.IsEmpty())
                Action(TEXT("move:") + Hand);
            else if (ValidGround)
                Path(Ground);
        }
        if (!DragKey.IsEmpty())
        {
            const FString Key = DragKey;
            if (Released)
            {
                DragKey.Reset();
                if (!UiHover) Interact(Key);
            }
        }
    }
    Walk(Panel.IsEmpty() || Panel == TEXT("Camera") ? D : Point::ZeroVector, Shift, Dt);
}
} // namespace Bay
