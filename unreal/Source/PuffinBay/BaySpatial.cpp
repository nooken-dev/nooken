#include "Island.h"
#include "CanvasItem.h"
#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "Engine/Font.h"
#include "GameFramework/PlayerController.h"
#include "Misc/App.h"

namespace Bay
{
namespace
{
constexpr double Rim = 3.8;
constexpr double Grip = Rim * .6;
constexpr double MinScale = .18, MaxScale = 4.;
const Point CornerSign[4] = {{-1., 1.}, {1., 1.}, {1., -1.}, {-1., -1.}};

struct FScreenHit
{
    double Distance = 0.;
    FVector Local = FVector::ZeroVector;
};

// The screen lies on local X=0, with its top left at (-half Y, +half Z).
// Retaining the inverse scale on the ray keeps distances comparable across panels.
bool ScreenHit(const FTransform& Pose, const FVector& Half, const FVector& Start, const FVector& Direction,
               double Margin, FScreenHit& Hit)
{
    const auto Origin = Pose.InverseTransformPosition(Start);
    const auto Dir = Pose.InverseTransformVector(Direction);
    if (Dir.X <= 1.e-7 || Origin.X >= 0.) return false;
    Hit.Distance = -Origin.X / Dir.X;
    Hit.Local = Origin + Hit.Distance * Dir;
    return FMath::Abs(Hit.Local.Y) <= Half.Y + Margin && FMath::Abs(Hit.Local.Z) <= Half.Z + Margin;
}

FIntPoint ClientPixel(const FVector& Local, const FVector& Half, int Width, int HeightPx)
{
    const int X = FMath::FloorToInt32((.5 + Local.Y / (2. * Half.Y)) * Width);
    const int Y = FMath::FloorToInt32((.5 - Local.Z / (2. * Half.Z)) * HeightPx);
    return {FMath::Clamp(X, 0, Width - 1), FMath::Clamp(Y, 0, HeightPx - 1)};
}

FVector GripPoint(Point Sign, const FVector& Half)
{
    return FVector(0., Sign.X * (Half.Y + Grip), Sign.Y * (Half.Z + Grip));
}

struct FScreenOutline
{
    Point Points[4];
    bool Project(const FIsland& Game, const FIsland::Monitor& M)
    {
        const auto& Pose = M.Root->GetComponentTransform();
        for (int I = 0; I < 4; ++I)
            if (!Game.PC->ProjectWorldLocationToScreen(Pose.TransformPosition(GripPoint(CornerSign[I], M.HalfSize)),
                                                       Points[I]))
                return false;
        return true;
    }

    Point Edge(Point AtPoint) const
    {
        Point Hot = Point::ZeroVector;
        double Nearest = 12.;
        for (int I = 0; I < 4; ++I)
        {
            const Point A = Points[I], B = Points[(I + 1) % 4], Opposite = Points[(I + 2) % 4];
            const Point Side = B - A;
            const double Span = Side.Size();
            if (Span < .001) continue;
            const double Thickness = FMath::Abs(Point::CrossProduct(Side / Span, Opposite - A));
            const double Limit = FMath::Min(12., Thickness * .22);
            if ((AtPoint - A).Size() < FMath::Min(Limit * 1.55, Span * .34)) return CornerSign[I];
            const double Along = FMath::Clamp(Point::DotProduct(AtPoint - A, Side) / (Span * Span), 0., 1.);
            const double Gap = (AtPoint - A - Along * Side).Size();
            if (Gap < Limit && Gap < Nearest)
            {
                Nearest = Gap;
                Hot = (CornerSign[I] + CornerSign[(I + 1) % 4]) * .5;
            }
        }
        return Hot;
    }
};

FVector ResizePivot(const FTransform& Pose, const FVector& Half, const FVector& Grab, Point Edge)
{
    FVector Anchor = Pose.InverseTransformPosition(Grab);
    if (Edge.X != 0.) Anchor.Y = -(Half.Y + Grip) * Edge.X;
    if (Edge.Y != 0.) Anchor.Z = -(Half.Z + Grip) * Edge.Y;
    return Pose.TransformPosition(Anchor);
}

FTransform ResizePanel(const FTransform& Pose, const FVector& Grab, const FVector& Pivot, const FVector& Target)
{
    const FVector Arm = Grab - Pivot;
    const double Ratio = FVector::DotProduct(Arm, Target - Pivot) / FMath::Max(.0001, Arm.SizeSquared());
    const double Old = Pose.GetScale3D().X;
    const double Size = FMath::Clamp(Old * Ratio, MinScale, MaxScale);
    return FTransform(Pose.GetRotation(), Pivot + (Pose.GetLocation() - Pivot) * (Size / Old), FVector(Size));
}

bool OnPlane(const FVector& Start, const FVector& Dir, const FVector& Origin, const FVector& Normal, FVector& Hit)
{
    const double Dot = FVector::DotProduct(Dir, Normal);
    if (FMath::Abs(Dot) < 1.e-6) return false;
    const double Distance = FVector::DotProduct(Origin - Start, Normal) / Dot;
    if (Distance < 0.) return false;
    Hit = Start + Dir * Distance;
    return true;
}

bool Readable(FTransform& Pose, const FVector& Half, const FVector& Eye, const FVector& Forward, double Floor)
{
    FVector Position = Pose.GetLocation();
    const FVector Across = Pose.GetScaledAxis(EAxis::Y) * (Half.Y + Grip);
    const FVector Up = Pose.GetScaledAxis(EAxis::Z) * (Half.Z + Grip);
    Position.Z = FMath::Max(Position.Z, Floor + 2.5 + FMath::Abs(Across.Z) + FMath::Abs(Up.Z));
    const double Nearest = FVector::DotProduct(Position - Eye, Forward) -
                           FMath::Abs(FVector::DotProduct(Across, Forward)) -
                           FMath::Abs(FVector::DotProduct(Up, Forward));
    if (Nearest <= 25. || FVector::DotProduct(Pose.GetUnitAxis(EAxis::X), (Position - Eye).GetSafeNormal()) <= .08)
        return false;
    Pose.SetLocation(Position);
    return true;
}
} // namespace

bool FIsland::SpatialPixel(int Width, int HeightPx, FIntPoint& Pixel) const
{
    const auto* M = Monitors.Find(SpatialFocus);
    if (!M || !M->Surface || !M->Root->IsVisible() || Width <= 0 || HeightPx <= 0 || M->Area != Area) return false;
    FVector Start, Direction;
    FScreenHit Hit;
    if (!PC->DeprojectScreenPositionToWorld(Mouse.X, Mouse.Y, Start, Direction) ||
        !ScreenHit(M->Root->GetComponentTransform(), M->HalfSize, Start, Direction, 0., Hit))
        return false;
    Pixel = ClientPixel(Hit.Local, M->HalfSize, Width, HeightPx);
    return true;
}

bool FIsland::PickMonitor()
{
    const bool Group = Panel == TEXT("Arrange");
    if (Monitors.IsEmpty() || UiHover || (!Panel.IsEmpty() && !Group)) return false;
    int Slot = -1;
    double Nearest = 14000.;
    for (const auto& It : Monitors)
    {
        const Monitor& M = It.Value;
        if (!M.Surface || !M.Root->IsVisible() || M.Area != Area) continue;
        FScreenHit Hit;
        if (!ScreenHit(M.Root->GetComponentTransform(), M.HalfSize, RayStart, Ray, Rim, Hit) || Hit.Distance >= Nearest)
            continue;
        Nearest = Hit.Distance;
        Slot = It.Key;
    }
    if (Slot < 0) return false;
    if (!Group)
    {
        const FVector End = RayStart + Ray * Nearest;
        for (const auto& It : Props)
        {
            const Prop& P = It.Value;
            if (!P.Root->IsVisible()) continue;
            const FVector A = P.Transform.InverseTransformPosition(RayStart);
            const FVector B = P.Transform.InverseTransformPosition(End);
            const FBox Box(FVector(-P.Size.X * .5, -P.Size.Y * .5, 0.),
                           FVector(P.Size.X * .5, P.Size.Y * .5, P.Size.Z));
            if (FMath::LineBoxIntersection(Box, A, B, B - A)) return false;
        }
    }
    Hover = Nearby = TEXT("monitor:") + FString::FromInt(Slot);
    return true;
}

struct FIsland::FSpatial
{
    int HeldSlot = -1;
    bool Turning = false, Moved = false, Fine = false;
    Point Start, Last, Edge;
    FTransform Initial;
    FVector Grab, Pivot;
    double Depth = 0.;
    struct FPlacement
    {
        FString Area;
        FTransform Transform;
    };
    TMap<int, FPlacement> Saved;
    FVector GroupEye, GroupLook, GroupForward;
    FIntPoint ViewSize = FIntPoint::ZeroValue;
    int VisibleCount = 0;

    void Cancel(FIsland& Game)
    {
        if (auto* M = Game.Monitors.Find(HeldSlot)) M->Root->SetWorldTransform(Initial);
        HeldSlot = -1;
    }

    void Begin(FIsland& Game, int Slot, const FScreenHit& Hit, bool RightButton)
    {
        Game.StopRoute();
        Game.Velocity = Point::ZeroVector;
        Game.HoldingRight = false;
        Game.DragKey.Reset();
        Game.DeskSlot = HeldSlot = Slot;
        Turning = RightButton;
        Moved = false;
        Start = Last = Game.Mouse;
        const auto& M = Game.Monitors.FindChecked(Slot);
        Initial = M.Root->GetComponentTransform();
        Grab = Initial.TransformPosition(Hit.Local);
        Depth = FVector::DotProduct(Grab - Game.Eye, (Game.Look - Game.Eye).GetSafeNormal());
        FScreenOutline Outline;
        Edge = !Turning && Outline.Project(Game, M) ? Outline.Edge(Start) : Point::ZeroVector;
        Pivot = ResizePivot(Initial, M.HalfSize, Grab, Edge);
    }

    static void Place(FIsland& Game, Monitor& M, FTransform Pose)
    {
        if (Readable(Pose, M.HalfSize, Game.Eye, (Game.Look - Game.Eye).GetSafeNormal(),
                     100. * Game.Height(Flat(Pose.GetLocation()))))
            M.Root->SetWorldTransform(Pose);
    }

    void Motion(FIsland& Game, Monitor& M, int Wheel, bool Shift)
    {
        const bool MoveDepth = Wheel && !Turning && Edge.IsZero();
        if (Game.Mouse == Last && !MoveDepth) return;
        Last = Game.Mouse;
        if (!MoveDepth && !Moved && (Last - Start).SizeSquared() < 25.) return;
        Moved = true;
        int W, H;
        Game.PC->GetViewportSize(W, H);
        const Point AtPoint(FMath::Clamp(Last.X, 0., double(W)), FMath::Clamp(Last.Y, 0., double(H)));
        const FVector Forward = (Game.Look - Game.Eye).GetSafeNormal();
        FTransform Pose = Initial;
        if (Turning)
        {
            const Point Delta = AtPoint - Start;
            const FVector Right = FVector::CrossProduct(FVector::UpVector, Forward).GetSafeNormal();
            const FVector Up = FVector::CrossProduct(Forward, Right);
            const auto Rotation = Shift ? FQuat((Game.Eye - Initial.GetLocation()).GetSafeNormal(), .008 * Delta.X)
                                        : FQuat(Up, -.008 * Delta.X) * FQuat(Right, -.008 * Delta.Y);
            Pose.SetRotation((Rotation * Initial.GetRotation()).GetNormalized());
        }
        else
        {
            FVector From, Direction, Target;
            if (!Game.PC->DeprojectScreenPositionToWorld(AtPoint.X, AtPoint.Y, From, Direction)) return;
            if (!Edge.IsZero())
            {
                if (!OnPlane(From, Direction, Initial.GetLocation(), Initial.GetUnitAxis(EAxis::X), Target)) return;
                Pose = ResizePanel(Initial, Grab, Pivot, Target);
            }
            else
            {
                if (MoveDepth) Depth = FMath::Clamp(Depth * FMath::Pow(1.09, -double(Wheel)), 70., 6000.);
                if (!OnPlane(From, Direction, Game.Eye + Forward * Depth, Forward, Target)) return;
                Pose.SetLocation(Initial.GetLocation() + Target - Grab);
            }
        }
        Place(Game, M, Pose);
    }

    void SaveGroup(FIsland& Game)
    {
        Saved.Reset();
        for (const auto& It : Game.Monitors)
            Saved.Add(It.Key, FPlacement{It.Value.Area, It.Value.Root->GetComponentTransform()});
        GroupForward = (Game.Look - Game.Eye).GetSafeNormal();
        ViewSize = FIntPoint::ZeroValue;
    }

    // Fit all projected corners once per layout or viewport-size change.
    // Holding this view steady keeps drag coordinates independent of the edit.
    void FrameGroup(FIsland& Game)
    {
        int W = 0, H = 0, Count = 0;
        Game.PC->GetViewportSize(W, H);
        for (const auto& It : Game.Monitors)
            if (It.Value.Root->IsVisible() && It.Value.Surface) ++Count;
        if (!Count || W <= 0 || H <= 0) return;
        if (ViewSize != FIntPoint(W, H) || VisibleCount != Count)
        {
            const FVector Right = FVector::CrossProduct(FVector::UpVector, GroupForward).GetSafeNormal();
            const FVector Up = FVector::CrossProduct(GroupForward, Right);
            FBox Bounds(ForceInit);
            TArray<FVector, TInlineAllocator<40>> Corners;
            for (const auto& It : Game.Monitors)
            {
                const auto& M = It.Value;
                if (!M.Root->IsVisible() || !M.Surface) continue;
                for (const Point Sign : CornerSign)
                {
                    const FVector P = M.Root->GetComponentTransform().TransformPosition(GripPoint(Sign, M.HalfSize));
                    const FVector Local(P | GroupForward, P | Right, P | Up);
                    Bounds += Local;
                    Corners.Add(Local);
                }
            }
            // Obtain the actual horizontal/vertical slopes, including any
            // aspect-ratio constraints applied by the player's viewport.
            FVector O, Mid, Side;
            const double Inset = FMath::Min(H * .20, 122.);
            if (!Game.PC->DeprojectScreenPositionToWorld(W * .5, H * .5, O, Mid) ||
                !Game.PC->DeprojectScreenPositionToWorld(W - 54., Inset, O, Side))
                return;
            const FVector Horizontal = FVector::CrossProduct(FVector::UpVector, Mid).GetSafeNormal();
            const FVector Vertical = FVector::CrossProduct(Mid, Horizontal);
            const double SlopeX = FMath::Max(.01, FMath::Abs((Side | Horizontal) / (Side | Mid)));
            const double SlopeY = FMath::Max(.01, FMath::Abs((Side | Vertical) / (Side | Mid)));
            const FVector Center = Bounds.GetCenter();
            double Back = 100.;
            for (const FVector& P : Corners)
            {
                const FVector Offset = P - Center;
                Back = FMath::Max(Back,
                                  FMath::Max(FMath::Abs(Offset.Y) / SlopeX, FMath::Abs(Offset.Z) / SlopeY) - Offset.X);
            }
            GroupLook = GroupForward * Center.X + Right * Center.Y + Up * Center.Z;
            GroupEye = GroupLook - GroupForward * (Back + 4.);
            ViewSize = FIntPoint(W, H);
            VisibleCount = Count;
        }
        Game.Eye = GroupEye;
        Game.Look = GroupLook;
    }
};

void FIsland::UpdateSpatial()
{
    if (SpatialFocus >= 0 && (SpatialFocus != Focused || !BoundSlots.Contains(SpatialFocus))) SpatialFocus = -1;
    if (Monitors.IsEmpty())
    {
        if (Panel == TEXT("Arrange")) Open(TEXT(""));
        Spatial.Reset();
        return;
    }
    if (!Spatial) Spatial = MakeShared<FSpatial>();
    if (Panel == TEXT("Arrange"))
    {
        if (!Flag(Settings, TEXT("visor")))
        {
            Open(TEXT(""));
            return;
        }
        if (Spatial->Saved.IsEmpty()) Spatial->SaveGroup(*this);
        Spatial->FrameGroup(*this);
    }
    else if (!Spatial->Saved.IsEmpty())
        Spatial->Saved.Reset();
    if (Spatial->HeldSlot >= 0 &&
        (!Monitors.Contains(Spatial->HeldSlot) || (!Panel.IsEmpty() && Panel != TEXT("Arrange"))))
        Spatial->Cancel(*this);
}

bool FIsland::SpatialAction(const FString& Value)
{
    if (Value == TEXT("done"))
    {
        Open(TEXT(""));
        return true;
    }
    if (Monitors.IsEmpty()) return false;
    if (!Spatial) Spatial = MakeShared<FSpatial>();
    if (Value == TEXT("edit"))
    {
        if (!Flag(Settings, TEXT("visor"))) Action(TEXT("toggle:visor"));
        if (!Monitors.Contains(DeskSlot) || !ScreenShown(DeskSlot))
        {
            DeskSlot = -1;
            for (const auto& It : Monitors)
                if (ScreenShown(It.Key))
                {
                    DeskSlot = It.Key;
                    break;
                }
            if (DeskSlot < 0)
            {
                DeskSlot = 0;
                Toast(TEXT("Restore a window from the dock to arrange it."));
                return true;
            }
        }
        Spatial->SaveGroup(*this);
        Spatial->Fine = false;
        auto& M = Monitors.FindChecked(DeskSlot);
        if (M.Area != Area) Arrange(DeskSlot, M);
        Open(TEXT("Arrange"));
        return true;
    }
    if (Value == TEXT("fine"))
    {
        Spatial->Fine = !Spatial->Fine;
        return true;
    }
    if (Value == TEXT("gather") || Value == TEXT("undo"))
    {
        for (auto& It : Monitors)
        {
            if (!ScreenShown(It.Key)) continue;
            if (Value == TEXT("gather"))
                Arrange(It.Key, It.Value);
            else if (const auto* Previous = Spatial->Saved.Find(It.Key))
            {
                It.Value.Area = Previous->Area;
                It.Value.Root->SetWorldTransform(Previous->Transform);
            }
        }
        Spatial->ViewSize = FIntPoint::ZeroValue;
        return true;
    }
    if (Value == TEXT("face"))
    {
        if (auto* M = Monitors.Find(DeskSlot))
        {
            FTransform Pose = M->Root->GetComponentTransform();
            Pose.SetRotation((Look - Eye).Rotation().Quaternion());
            FSpatial::Place(*this, *M, Pose);
        }
        return true;
    }
    return false;
}

bool FIsland::SpatialInput()
{
    if (!Spatial || Monitors.IsEmpty() || Testing) return false;
    const bool Group = Panel == TEXT("Arrange");
    auto& Edit = *Spatial;
    if ((!Group && !Panel.IsEmpty()) || !Flag(Settings, TEXT("visor")) || CarryDrag || Dragging || HoldingRight)
    {
        if (Edit.HeldSlot >= 0) Edit.Cancel(*this);
        return false;
    }
    auto Down = [this](const FKey& Key) { return PC->IsInputKeyDown(Key); };
    auto Press = [this](const FKey& Key) { return PC->WasInputKeyJustPressed(Key); };
    const bool Shift = Down(EKeys::LeftShift) || Down(EKeys::RightShift);
    const int Wheel = int(Press(EKeys::MouseScrollUp)) - int(Press(EKeys::MouseScrollDown));
    const bool Left = Press(EKeys::LeftMouseButton), Right = Press(EKeys::RightMouseButton);
    if (Edit.HeldSlot < 0)
    {
        if (Group)
        {
            if (Press(EKeys::Escape))
            {
                SpatialAction(TEXT("undo"));
                Open(TEXT(""));
                return true;
            }
            if (Press(EKeys::V))
            {
                Action(TEXT("toggle:visor"));
                Open(TEXT(""));
                return true;
            }
            if (Press(EKeys::F8))
            {
                StartApp(TEXT("desktop"));
                return true;
            }
            if (Press(EKeys::F9)) Stats = !Stats;
            if ((Down(EKeys::LeftControl) || Down(EKeys::RightControl)) && Press(EKeys::Z))
            {
                SpatialAction(TEXT("undo"));
                return true;
            }
            if (Left && UiHover)
            {
                for (const Button& B : Buttons)
                    if (B.Box.IsInside(Mouse))
                    {
                        const FString Op = B.Command;
                        Action(Op);
                        break;
                    }
                return true;
            }
        }
        // The ordinary prop picker skips menu panels and rays above the
        // horizon. Both can still point directly at a headset display.
        if ((Group || !ValidGround) && !UiHover && PC->DeprojectScreenPositionToWorld(Mouse.X, Mouse.Y, RayStart, Ray))
            PickMonitor();
        if (UiHover || !Hover.StartsWith(TEXT("monitor:")))
        {
            if (Group && Left && !UiHover) Open(TEXT(""));
            return Group;
        }
        const int Slot = FCString::Atoi(*Hover.Mid(8));
        auto* M = Monitors.Find(Slot);
        if (!M || !M->Root->IsVisible()) return Group;
        if (!Group && Shift && Press(EKeys::E))
        {
            FocusWindow(Slot, true);
            return true;
        }
        if (Group && Wheel)
        {
            DeskSlot = Slot;
            FTransform Pose = M->Root->GetComponentTransform();
            if (Shift)
            {
                const FVector Arm = Pose.GetLocation() - Eye;
                Pose.SetLocation(Eye + Arm.GetSafeNormal() * FMath::Clamp(Arm.Size() - Wheel * 38., 90., 6000.));
            }
            else
                Pose.SetScale3D(
                    FVector(FMath::Clamp(Pose.GetScale3D().X * FMath::Pow(1.1, double(Wheel)), MinScale, MaxScale)));
            FSpatial::Place(*this, *M, Pose);
            return true;
        }
        if (!Left && !Right) return Group;
        FScreenHit Hit;
        if (!ScreenHit(M->Root->GetComponentTransform(), M->HalfSize, RayStart, Ray, Rim, Hit)) return Group;
        Edit.Begin(*this, Slot, Hit, Right);
    }

    // The press owns its release, even if the cursor crossed another panel
    // or part of the HUD. Only a tap can switch focus to a Windows client.
    auto* M = Monitors.Find(Edit.HeldSlot);
    const FKey ButtonKey = Edit.Turning ? EKeys::RightMouseButton : EKeys::LeftMouseButton;
    const bool Released = PC->WasInputKeyJustReleased(ButtonKey);
    if (!M || !M->Root->IsVisible() || Press(EKeys::Escape) || !FApp::HasFocus() || (!Down(ButtonKey) && !Released))
    {
        Edit.Cancel(*this);
        return true;
    }
    Edit.Motion(*this, *M, Wheel, Shift);
    if (Released)
    {
        DeskSlot = Edit.HeldSlot;
        Edit.HeldSlot = -1;
        if (!Edit.Moved && !Group)
        {
            if (Edit.Turning)
                StartApp(TEXT("desktop"));
            else
                ScreenAction(TEXT("focus"), {});
        }
    }
    return true;
}

bool FIsland::DrawSpatial(UCanvas* Canvas)
{
    const bool Group = Panel == TEXT("Arrange");
    const bool Direct = Focused >= 0 && Focused == SpatialFocus;
    if (Focused >= 0 && !Direct) return DrawFlat(Canvas);
    if (!Spatial || (!Direct && !Group && (!Panel.IsEmpty() || Focused >= 0 || !App.IsEmpty()))) return false;
    const auto& Edit = *Spatial;
    int Hot = Edit.HeldSlot;
    if (Hot < 0 && Hover.StartsWith(TEXT("monitor:"))) Hot = FCString::Atoi(*Hover.Mid(8));
    if (!Group && !Direct && Hot < 0) return false;
    if (Direct) Hot = Focused;

    const double W = Canvas->SizeX, H = Canvas->SizeY;
    const double Ui = FMath::Clamp(FMath::Min(W / 1280., H / 900.), .45, 1.8);
    const auto Paper = Dye(TEXT("fff9e9")), Pine = Dye(TEXT("115851")), Gold = Dye(TEXT("ffda82"));
    const auto Mint = Dye(TEXT("ccf2df")), Ink = Dye(TEXT("153e40"));
    auto Dot = [&](Point P, double R, FLinearColor Tint) { Canvas->K2_DrawPolygon(nullptr, P, Point(R, R), 20, Tint); };
    auto Pill = [&](Point P, double Width, double Ht, FLinearColor Tint) {
        const double Arm = (Width - Ht) * .5;
        Canvas->K2_DrawTexture(nullptr, P - Point(Arm, Ht * .5), Point(Arm * 2., Ht), Point(0., 0.), Point(1., 1.),
                               Tint);
        Dot(P - Point(Arm, 0.), Ht * .5, Tint);
        Dot(P + Point(Arm, 0.), Ht * .5, Tint);
    };
    auto TextAt = [&](const FString& Text, Point P, double Size, FLinearColor Tint) {
        const FSlateFontInfo Font(GEngine->GetMediumFont(), FMath::Max(7, FMath::RoundToInt32(Size * Ui * .78)),
                                  TEXT("Bold"));
        FCanvasTextStringViewItem Glyphs(P, FStringView(Text), Font, Tint);
        Glyphs.bCentreX = Glyphs.bCentreY = true;
        Canvas->DrawItem(Glyphs);
    };
    auto ButtonAt = [&](const FString& Label, const FString& Op, double X, double Y, double Width,
                        bool Active = false) {
        const Point P(W * .5 + X * Ui, Y * Ui), Half(Width * Ui * .5, 20. * Ui);
        const FBox2D Box(P - Half, P + Half);
        Buttons.Add({Box, Op});
        const bool Over = Box.IsInside(Mouse);
        Pill(P, Width * Ui, 40. * Ui, Over ? Gold : Active ? Pine : Mint);
        TextAt(Label, P, 16., Active && !Over ? Paper : Ink);
    };

    for (const auto& It : Monitors)
    {
        const auto& M = It.Value;
        if ((!Group && It.Key != Hot) || !M.Surface || !M.Root->IsVisible()) continue;
        FScreenOutline Outline;
        if (!Outline.Project(*this, M)) continue;
        const bool Highlight = Hot == It.Key;
        const Point Edge = Highlight ? (Edit.HeldSlot >= 0 ? Edit.Edge : Outline.Edge(Mouse)) : Point::ZeroVector;
        Point Low = Outline.Points[0], High = Low;
        for (int I = 0; I < 4; ++I)
        {
            const Point A = Outline.Points[I], B = Outline.Points[(I + 1) % 4];
            Low = Low.ComponentMin(A);
            High = High.ComponentMax(A);
            if (Highlight || It.Key == DeskSlot) Canvas->K2_DrawLine(A, B, 2.f, Direct ? Mint : Gold);
        }
        if (Direct) continue;
        if (Highlight || It.Key == DeskSlot)
            for (int I = 0; I < 4; ++I)
            {
                const bool Active = Point::DotProduct(CornerSign[I], Edge) >= 1.;
                const double Radius = Active ? 6. : 4.5;
                Dot(Outline.Points[I], Radius + 2., Ink);
                Dot(Outline.Points[I], Radius, Active ? Gold : Paper);
            }
        if (Group)
        {
            const Point Marker = (Outline.Points[0] + Outline.Points[1]) * .5;
            Dot(Marker, 16. * Ui, It.Key == DeskSlot ? Gold : Paper);
            TextAt(FString::FromInt(It.Key + 1), Marker, 17., Ink);
        }
        else
        {
            FString Tip;
            if (Edit.HeldSlot < 0)
                Tip = Edge.IsZero()
                          ? TEXT("Click to open     Drag to move     Right drag to turn     Shift + E to use here")
                          : TEXT("Drag this handle to resize the screen");
            else if (Edit.Turning)
                Tip = TEXT("Shift to roll     Esc to cancel");
            else if (!Edge.IsZero())
                Tip = FString::Printf(TEXT("Size %.0f%%     Esc to cancel"), 100. * M.Root->GetComponentScale().X);
            else
                Tip = TEXT("Scroll for depth     Esc to cancel");
            const double Width = FMath::Min(W - 20., (Tip.Len() * 9. + 40.) * Ui);
            const double X = FMath::Clamp((Low.X + High.X) * .5, Width * .5 + 8., W - Width * .5 - 8.);
            const double Y = Low.Y > 132. * Ui ? Low.Y - 38. * Ui : High.Y + 38. * Ui;
            if (Y > 24. * Ui && Y < H - 24. * Ui)
            {
                Pill({X, Y}, Width, 41. * Ui, Ink);
                TextAt(Tip, {X, Y}, 16., Paper);
            }
        }
    }
    if (!Group && !Direct) return false;
    if (Direct)
    {
        const Point Center(W * .5, H - 41. * Ui);
        Pill(Center, 430. * Ui, 46. * Ui, Ink);
        TextAt(FString::Printf(TEXT("Screen %d      Esc or click outside to leave"), Focused + 1), Center, 17., Paper);
        return true;
    }

    const auto* M = Monitors.Find(DeskSlot);
    const double Scale = M ? M->Root->GetComponentScale().X : 1.;
    Pill({W * .5, 53. * Ui}, 882. * Ui, 66. * Ui, Paper);
    TextAt(FString::Printf(TEXT("Screen %d     %.0f%%"), DeskSlot + 1, Scale * 100.), {W * .5 - 338. * Ui, 53. * Ui},
           19., Ink);
    ButtonAt(TEXT("Face me"), TEXT("monitor:face"), -196., 53., 104.);
    ButtonAt(TEXT("Gather here"), TEXT("monitor:gather"), -68., 53., 136.);
    ButtonAt(TEXT("Adjust"), TEXT("monitor:fine"), 55., 53., 94., Edit.Fine);
    ButtonAt(TEXT("Focus"), TEXT("app:focus"), 155., 53., 90.);
    ButtonAt(TEXT("Undo"), TEXT("monitor:undo"), 253., 53., 90.);
    ButtonAt(TEXT("Done"), TEXT("monitor:done"), 362., 53., 112., true);
    if (Edit.Fine)
    {
        static const TCHAR* Labels[] = {TEXT("Left"),    TEXT("Right"),     TEXT("Up"),     TEXT("Down"),
                                        TEXT("Closer"),  TEXT("Farther"),   TEXT("Turn L"), TEXT("Turn R"),
                                        TEXT("Tilt up"), TEXT("Tilt down"), TEXT("Larger"), TEXT("Smaller"),
                                        TEXT("Reset")};
        static const TCHAR* Ops[] = {TEXT("left"),   TEXT("right"),   TEXT("up"),    TEXT("down"),  TEXT("near"),
                                     TEXT("far"),    TEXT("turnL"),   TEXT("turnR"), TEXT("tiltU"), TEXT("tiltD"),
                                     TEXT("larger"), TEXT("smaller"), TEXT("here")};
        Pill({W * .5, 123. * Ui}, 1216. * Ui, 58. * Ui, Paper);
        for (int I = 0; I < UE_ARRAY_COUNT(Ops); ++I)
            ButtonAt(Labels[I], FString(TEXT("monitor:")) + Ops[I], (I - 6) * 92., 123., 86.);
    }
    const Point Footer(W * .5, H - 46. * Ui);
    Pill(Footer, 1070. * Ui, 54. * Ui, Ink);
    TextAt(TEXT("Drag to move      Right drag to turn      Shift + right drag to roll      Wheel for size      Shift + "
                "wheel for depth      Esc to cancel"),
           Footer, 16., Paper);
    return true;
}

bool FIsland::VerifySpatial() const
{
    if (!VerifyFlat()) return false;
    // Synthetic geometry only. No Windows clients are touched during QA.
    const FVector Half(0., 160., 90.);
    const FTransform Pose(FRotator(-17., 23., 9.), FVector(400., -120., 310.), FVector(1.25));
    const FVector Local(0., 80.125, 44.875);
    const FVector Grab = Pose.TransformPosition(Local);
    const FVector Normal = Pose.GetUnitAxis(EAxis::X);
    FScreenHit Hit;
    if (!ScreenHit(Pose, Half, Grab - Normal * 635., Normal, 0., Hit) || !Hit.Local.Equals(Local, .001) ||
        !FMath::IsNearlyEqual(Hit.Distance, 635., .001) ||
        ClientPixel(Hit.Local, Half, 1280, 720) != FIntPoint(960, 180))
        return false;
    if (ScreenHit(Pose, Half, Grab + Normal * 635., -Normal, 0., Hit)) return false;
    const FScreenOutline Outline{{{100., 100.}, {500., 100.}, {500., 300.}, {100., 300.}}};
    if (Outline.Edge({102., 101.}) != Point(-1., 1.) || Outline.Edge({497., 170.}) != Point(1., 0.) ||
        !Outline.Edge({300., 200.}).IsZero())
        return false;
    for (const Point Edge : {Point(1., 0.), Point(-1., 1.), Point(0., -1.)})
    {
        const FVector Handle = Pose.TransformPosition(GripPoint(Edge, Half));
        const FVector Pivot = ResizePivot(Pose, Half, Handle, Edge);
        const FVector Target = Pivot + (Handle - Pivot) * 1.4;
        const auto Resized = ResizePanel(Pose, Handle, Pivot, Target);
        if (!Resized.TransformPosition(Pose.InverseTransformPosition(Pivot)).Equals(Pivot, .001) ||
            !Resized.TransformPosition(Pose.InverseTransformPosition(Handle)).Equals(Target, .001))
            return false;
    }
    FVector Projected;
    const FVector Forward = FVector::ForwardVector;
    if (!OnPlane(FVector(3., .3, .6), FVector(1., .1, .2).GetSafeNormal(), Forward * 500., Forward, Projected) ||
        !Projected.Equals(FVector(500., 50., 100.), .001))
        return false;
    FTransform Test(FVector(550., 0., 1.));
    if (!Readable(Test, Half, FVector::ZeroVector, Forward, 0.) || Test.GetLocation().Z < 92.) return false;
    Test.SetLocation(FVector(10., 0., 100.));
    return !Readable(Test, Half, FVector::ZeroVector, Forward, 0.);
}
} // namespace Bay
