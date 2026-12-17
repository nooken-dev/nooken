#include "BayTiles.h"

namespace Bay
{
namespace
{
using Branch = TSharedPtr<FWindowManager::Node>;
const Point MinWindow(208., 134.);

Branch Leaf(const Branch& N, int Slot)
{
    if (!N || N->Slot == Slot) return N;
    if (auto A = Leaf(N->A, Slot)) return A;
    return Leaf(N->B, Slot);
}
Branch Prune(Branch N, int Slot)
{
    if (!N || N->Slot == Slot) return nullptr;
    if (N->Slot >= 0) return N;
    N->A = Prune(N->A, Slot);
    N->B = Prune(N->B, Slot);
    return !N->A ? N->B : !N->B ? N->A : N;
}
Point RoundXY(Point P)
{
    return {FMath::RoundToDouble(P.X), FMath::RoundToDouble(P.Y)};
}
FBox2D Part(FBox2D Room, int Axis, int Index, int Count, double Gap, double Ratio = .5)
{
    Gap = FMath::Min(Gap, FMath::FloorToDouble(Room.GetSize()[Axis] / (2. * Count - 1.)));
    const double Free = Room.GetSize()[Axis] - (Count - 1) * Gap;
    auto Edge = [&](int I) { return FMath::RoundToDouble(Free * (Count == 2 && I == 1 ? Ratio : double(I) / Count)); };
    Room.Max[Axis] = Room.Min[Axis] + Edge(Index + 1) + Index * Gap;
    Room.Min[Axis] += Edge(Index) + Index * Gap;
    return Room;
}
} // namespace

double FWindowManager::Scale() const
{
    return FMath::Clamp(FMath::Min(Viewport.X / 1340., Viewport.Y / 940.), .68, 1.6);
}
bool FWindowManager::Here(int Slot) const
{
    const auto* P = Panels.Find(Slot);
    return P && P->Owner == Owner && P->Page == Current().Number && !P->Hidden;
}
bool FWindowManager::Floating(int Slot) const
{
    return Current().Layout == Mode::Floating || Panels[Slot].Free;
}
TArray<int> FWindowManager::Tasks() const
{
    TArray<int> Result;
    for (int I : Order)
        if (Panels[I].Owner == Owner) Result.Add(I);
    return Result;
}
int FWindowManager::First() const
{
    for (int I = Stack.Num() - 1; I >= 0; --I)
        if (Here(Stack[I])) return Stack[I];
    return -1;
}
int FWindowManager::Next(int Delta) const
{
    const int Start = Front < 0 ? (Delta < 0 ? 0 : -1) : Order.IndexOfByKey(Front);
    for (int I = 1; I <= Order.Num(); ++I)
    {
        const int Slot = Order[(Start + Delta * I + Order.Num()) % Order.Num()];
        if (Panels[Slot].Owner == Owner && Panels[Slot].Page == Current().Number) return Slot;
    }
    return -1;
}
int FWindowManager::At(Point P, int Except) const
{
    for (int I = Visible.Num() - 1; I >= 0; --I)
    {
        const int Slot = Visible[I];
        if (Slot != Except && Panels[Slot].Frame.IsInsideOrOn(P)) return Slot;
    }
    return -1;
}
int FWindowManager::Neighbor(int Slot, Point Direction) const
{
    if (!Visible.Contains(Slot)) return First();
    const auto From = Panels[Slot].Frame;
    const int Axis = FMath::Abs(Direction.X) >= FMath::Abs(Direction.Y) ? 0 : 1;
    const int Across = 1 - Axis;
    const double Sign = Direction[Axis];
    int Result = -1;
    bool Aligned = false;
    double BestDistance = TNumericLimits<double>::Max(), BestGap = TNumericLimits<double>::Max();
    for (int Other : Visible)
    {
        const auto To = Panels[Other].Frame;
        const Point D = To.GetCenter() - From.GetCenter();
        if (D[Axis] * Sign <= 0.) continue;
        const bool Match = From.Max[Across] > To.Min[Across] && To.Max[Across] > From.Min[Across];
        if (Aligned && !Match) continue;
        const double Distance = D.SizeSquared();
        const double Space =
            Match ? FMath::Max(0., Sign > 0. ? To.Min[Axis] - From.Max[Axis] : From.Min[Axis] - To.Max[Axis]) : 0.;
        if (Match == Aligned && (Space > BestGap || (Space == BestGap && Distance >= BestDistance))) continue;
        Aligned = Match;
        BestDistance = Distance;
        BestGap = Space;
        Result = Other;
    }
    return Result;
}
void FWindowManager::Add(int Slot, const FString& Computer, Point Size)
{
    Remove(Slot);
    Owner = Computer;
    Pane& P = Panels.Add(Slot);
    P.Owner = Owner;
    P.Page = Current().Number;
    P.Natural = Size;
    Order.Add(Slot);
    Insert(Slot);
    Select(Slot);
}
void FWindowManager::Insert(int Slot)
{
    Branch& Root = Current().Root();
    if (!Root)
    {
        Root = MakeShared<Node>(Slot);
        return;
    }
    Branch Anchor = Leaf(Root, Front);
    if (!Anchor || Front < 0 || !Here(Front))
    {
        Anchor.Reset();
        for (int I = Stack.Num() - 1; I >= 0 && !Anchor; --I)
            if (Here(Stack[I]) && !Floating(Stack[I])) Anchor = Leaf(Root, Stack[I]);
        if (!Anchor)
        {
            Anchor = Root;
            while (Anchor->B)
                Anchor = Anchor->B;
        }
    }
    const auto& Original = Panels[Anchor->Slot];
    Point Size = Original.Frame.bIsValid ? Original.Frame.GetSize() : Room.GetSize();
    Anchor->Axis = Current().NextAxis < 0 ? (Size.X >= Size.Y ? 0 : 1) : Current().NextAxis;
    Current().NextAxis = -1;
    Anchor->A = MakeShared<Node>(Anchor->Slot);
    Anchor->B = MakeShared<Node>(Slot);
    Anchor->Slot = -1;
    Anchor->Ratio = Anchor == Root ? Current().Ratio : .5;
    const auto Pressure = [&]() {
        const Point Required = Measure(*Root) * (MinWindow + Point(Gap, Gap)) / (Room.GetSize() + Point(Gap, Gap));
        return FMath::Max(Required.X, Required.Y);
    };
    const double Need = Pressure();
    if (Need > 1.)
    {
        Anchor->Axis = 1 - Anchor->Axis;
        if (Pressure() >= Need) Anchor->Axis = 1 - Anchor->Axis;
    }
}
void FWindowManager::Remove(int Slot)
{
    Pane P;
    if (!Panels.RemoveAndCopyValue(Slot, P)) return;
    Branch& Root = Computers.FindChecked(P.Owner).Trees[P.Page - 1];
    Root = Prune(Root, Slot);
    Order.Remove(Slot);
    Stack.Remove(Slot);
    Visible.Remove(Slot);
    if (Slot == Front) Front = First();
    if (Slot == Max) Max = -1;
    if (Slot == Full) Full = -1;
    Capture = {};
    Changed = true;
}
void FWindowManager::Select(int Slot)
{
    if (!Panels.Contains(Slot)) return;
    auto& P = Panels[Slot];
    Owner = P.Owner;
    Current().Number = P.Page;
    P.Hidden = false;
    Front = Slot;
    if (Max != Slot) Max = -1;
    if (Full != Slot) Full = -1;
    Stack.Remove(Slot);
    Stack.Add(Slot);
    Menu.Reset();
    Changed = true;
}
void FWindowManager::Page(int Number, int MoveSlot)
{
    Desk& D = Current();
    Number = FMath::Clamp(Number, 1, 10);
    auto* P = Panels.Find(MoveSlot);
    const bool Moving = P && P->Owner == Owner && P->Page != Number;
    if (Moving) D.Trees[P->Page - 1] = Prune(D.Trees[P->Page - 1], MoveSlot);
    D.Number = Number;
    Front = First();
    if (Moving)
    {
        P->Page = Number;
        Insert(MoveSlot);
        Select(MoveSlot);
    }
    Full = Max = -1;
    Capture = {};
    Changed = true;
}
void FWindowManager::ToggleFloat(int Slot)
{
    if (!Here(Slot)) return;
    auto& P = Panels[Slot];
    if (Current().Layout == Mode::Floating)
    {
        // T is a single-window command even in an all-floating layout.
        Current().Layout = Mode::Dwindle;
        for (int I : Order)
            if (Panels[I].Owner == Owner && Panels[I].Page == Current().Number) Panels[I].Free = I != Slot;
    }
    else
        P.Free = !P.Free;
    Max = Full = -1;
    Changed = true;
}
void FWindowManager::Swap(int A, int B)
{
    if (A == B || !Here(A) || !Here(B)) return;
    auto X = Leaf(Current().Root(), A);
    auto Y = Leaf(Current().Root(), B);
    if (!X || !Y) return;
    ::Swap(X->Slot, Y->Slot);
    Order.Swap(Order.IndexOfByKey(A), Order.IndexOfByKey(B));
    ::Swap(Panels[A].FloatBox, Panels[B].FloatBox);
    ::Swap(Panels[A].SnapEdge, Panels[B].SnapEdge);
    ::Swap(Panels[A].Free, Panels[B].Free);
    Changed = true;
}
double FWindowManager::Divider::Width() const
{
    return Room.GetSize()[Axis] - Bar.GetSize()[Axis];
}
double FWindowManager::Divider::Cut(Point P) const
{
    return FMath::Clamp(FMath::RoundToDouble(P[Axis] - Room.Min[Axis] - Bar.GetSize()[Axis] * .5), Low, High);
}
FBox2D FWindowManager::Divider::Preview(Point P) const
{
    FBox2D Box = Bar;
    Box.Min[Axis] = Room.Min[Axis] + Cut(P);
    Box.Max[Axis] = Box.Min[Axis] + Bar.GetSize()[Axis];
    return Box;
}
void FWindowManager::SetDivider(int Index, Point P)
{
    if (!Dividers.IsValidIndex(Index)) return;
    const auto& D = Dividers[Index];
    const double Ratio = D.Cut(P) / FMath::Max(1., D.Width());
    if (D.Split) D.Split->Ratio = Ratio;
    if (!D.Split || D.Split == Current().Root()) Current().Ratio = Ratio;
    Changed = true;
}
int FWindowManager::DividerFor(int Slot, int Axis) const
{
    if (!Here(Slot)) return -1;
    const auto& PaneBox = Panels[Slot].Frame;
    for (int I = Dividers.Num() - 1; I >= 0; --I)
    {
        const auto& D = Dividers[I];
        if ((Axis < 0 || D.Axis == Axis) && D.Room.IsInside(PaneBox.GetCenter()) &&
            (PaneBox.Min[D.Axis] == D.Bar.Max[D.Axis] || PaneBox.Max[D.Axis] == D.Bar.Min[D.Axis]))
            return I;
    }
    return -1;
}
bool FWindowManager::Flip(int Slot)
{
    const int I = DividerFor(Slot, -1);
    if (I < 0)
    {
        if (!Here(Slot) || Floating(Slot)) return false;
        int& NextSplit = Current().NextAxis;
        NextSplit = NextSplit < 0 ? (Room.GetSize().X >= Room.GetSize().Y ? 1 : 0) : 1 - NextSplit;
        return true;
    }
    if (!Dividers[I].Split) return false;
    auto& Split = *Dividers[I].Split;
    Split.Axis = 1 - Split.Axis;
    Changed = true;
    return true;
}
// Count space in visible leaves. Minimized/floating leaves keep their place,
// but cannot consume a pane or leave a divider behind.
Point FWindowManager::Measure(Node& N)
{
    if (N.Slot >= 0) return N.Units = Here(N.Slot) && !Floating(N.Slot) ? Point(1., 1.) : Point::ZeroVector;
    Point A = Measure(*N.A), B = Measure(*N.B);
    N.Units = A.ComponentMax(B);
    N.Units[N.Axis] = A[N.Axis] + B[N.Axis];
    return N.Units;
}
void FWindowManager::Project(const Branch& N, FBox2D Box, Point GapSize, Point Unit)
{
    if (N->Slot >= 0)
    {
        Panels[N->Slot].Frame = Box;
        return;
    }
    if (N->A->Units.IsZero())
    {
        Project(N->B, Box, GapSize, Unit);
        return;
    }
    if (N->B->Units.IsZero())
    {
        Project(N->A, Box, GapSize, Unit);
        return;
    }
    const int Axis = N->Axis;
    const double G = GapSize[Axis], Free = Box.GetSize()[Axis] - G, Stride = Unit[Axis] + G;
    const double Lo = N->A->Units[Axis] * Stride - G, Hi = Free - (N->B->Units[Axis] * Stride - G);
    const double Cut = FMath::Clamp(FMath::RoundToDouble(Free * N->Ratio), Lo, Hi);
    auto A = Box, B = Box, Bar = Box;
    A.Max[Axis] = Bar.Min[Axis] = Box.Min[Axis] + Cut;
    B.Min[Axis] = Bar.Max[Axis] = A.Max[Axis] + G;
    Dividers.Add(Divider{N, Box, Bar, Axis, Lo, Hi});
    Project(N->A, A, GapSize, Unit);
    Project(N->B, B, GapSize, Unit);
}
void FWindowManager::Grid(const TArray<int>& Slots)
{
    const int Count = Slots.Num();
    const Point Size = Room.GetSize();
    const double Aspect = Size.X / Size.Y;
    if (Count == 2 || (Count == 3 && Aspect > .64 && Aspect < 2.2))
    {
        const int Axis = Aspect >= 1. ? 0 : 1;
        const double Width = Size[Axis] - Gap;
        const double Min = FMath::Clamp(MinWindow[Axis] / Width, .2, .5);
        const double Ratio = FMath::Clamp(Current().Ratio, Min, 1. - Min);
        const auto A = Part(Room, Axis, 0, 2, Gap, Ratio), B = Part(Room, Axis, 1, 2, Gap, Ratio);
        Panels[Slots[0]].Frame = A;
        for (int I = 1; I < Count; ++I)
            Panels[Slots[I]].Frame = Part(B, 1 - Axis, I - 1, Count - 1, Gap);
        FBox2D Bar = Room;
        Bar.Min[Axis] = A.Max[Axis];
        Bar.Max[Axis] = B.Min[Axis];
        Dividers.Add(Divider{nullptr, Room, Bar, Axis, Width * Min, Width * (1. - Min)});
        return;
    }
    const double Ideal = FMath::Sqrt(1.3 * Count / Aspect);
    const int Bottom = FMath::Clamp(FMath::FloorToInt((Size.Y + Gap) / (MinWindow.Y + Gap)), 1, Count);
    const int Across = FMath::Max(1, FMath::FloorToInt((Size.X + Gap) / (MinWindow.X + Gap)));
    int RowCount = FMath::Min(Bottom, (Count + Across - 1) / Across);
    double Best = 100.;
    for (int N = RowCount; N <= Bottom; ++N)
    {
        const double Cost = FMath::Abs(Ideal - N) + (Count % N ? .16 : 0.);
        if (Cost < Best)
        {
            Best = Cost;
            RowCount = N;
        }
    }
    if (Count == 3) RowCount = Aspect > 1. ? 1 : 3;
    int I = 0;
    for (int Y = 0; Y < RowCount; ++Y)
    {
        const int Bands = RowCount - Y, Columns = (Count - I + Bands - 1) / Bands;
        const auto Band = Part(Room, 1, Y, RowCount, Gap);
        for (int X = 0; X < Columns; ++X)
            Panels[Slots[I++]].Frame = Part(Band, 0, X, Columns, Gap);
    }
}
void FWindowManager::Reflow(Point Extent)
{
    if (!Changed && Extent == Viewport) return;
    if (Extent != Viewport) Capture = {};
    Viewport = Extent;
    Room =
        FBox2D(Point(Margin, Margin),
               (Extent - Point(Margin, Margin + FMath::CeilToDouble(70. * Scale()))).ComponentMax(Point(170., 130.)));
    Changed = false;
    Visible.Reset();
    Dividers.Reset();
    if (Here(Full) || Here(Max))
    {
        const int Slot = Here(Full) ? Full : Max;
        Panels[Slot].Frame = Slot == Full ? FBox2D(Point::ZeroVector, Extent) : Room;
        Visible.Add(Slot);
        return;
    }
    for (int Slot : Order)
        if (Here(Slot) && !Floating(Slot)) Visible.Add(Slot);
    if (!Visible.IsEmpty())
    {
        Branch Root = Current().Root();
        if (Current().Layout == Mode::Tiled || !Root)
            Grid(Visible);
        else
        {
            const Point Count = Measure(*Root);
            Point G(Gap, Gap), Unit = MinWindow;
            for (int I = 0; I < 2; ++I)
            {
                G[I] = FMath::Min(Gap, FMath::FloorToDouble(Room.GetSize()[I] / (4. * Count[I] - 1.)));
                const double Share = (Room.GetSize()[I] - (Count[I] - 1.) * G[I]) / Count[I];
                Unit[I] = FMath::Min(Unit[I], FMath::FloorToDouble(Share));
            }
            Project(Root, Room, G, Unit);
        }
    }
    for (int Slot : Stack)
    {
        if (!Here(Slot) || !Floating(Slot)) continue;
        auto& P = Panels[Slot];
        if (!P.FloatBox.bIsValid)
        {
            const Point Size = P.Natural.ComponentMin(Room.GetSize() * .85).ComponentMax(MinWindow);
            const Point AtPos =
                RoundXY((Room.GetSize() - Size) * .5) + Room.Min + Point(1., 1.) * (Order.IndexOfByKey(Slot) % 6) * 26.;
            P.FloatBox = FBox2D(AtPos, AtPos + Size);
        }
        P.Frame = P.SnapEdge.IsZero() ? Fit(P.FloatBox) : Snapped(P.SnapEdge);
        Visible.Add(Slot);
    }
}
FBox2D FWindowManager::Fit(FBox2D Original) const
{
    const Point Size = RoundXY(Original.GetSize()).ComponentMax(MinWindow).ComponentMin(Room.GetSize());
    const Point AtPos = RoundXY(Original.Min).ComponentMax(Room.Min).ComponentMin(Room.Max - Size);
    return FBox2D(AtPos, AtPos + Size);
}
FBox2D FWindowManager::Snap(Point P, Point* OutEdge) const
{
    constexpr double Range = 24.;
    if (!Room.ExpandBy(Range).IsInside(P)) return FBox2D(ForceInit);
    const Point Delta = (P - Room.Min).GetAbs().ComponentMin((P - Room.Max).GetAbs());
    const Point Edge(Delta.X > Range            ? 0.
                     : P.X < Room.GetCenter().X ? -1.
                                                : 1.,
                     Delta.Y > Range            ? 0.
                     : P.Y < Room.GetCenter().Y ? -1.
                                                : 1.);
    if (OutEdge) *OutEdge = Edge;
    return Snapped(Edge);
}
FBox2D FWindowManager::Snapped(Point Edge) const
{
    if (Edge.X != 0.)
    {
        FBox2D Half = Part(Room, 0, Edge.X < 0. ? 0 : 1, 2, Gap);
        return Edge.Y != 0. ? Part(Half, 1, Edge.Y < 0. ? 0 : 1, 2, Gap) : Half;
    }
    if (Edge.Y != 0.) return Edge.Y < 0. ? Room : Part(Room, 1, 1, 2, Gap);
    return FBox2D(ForceInit);
}
Point FWindowManager::Grip(FBox2D Bounds, Point P)
{
    if (!Bounds.ExpandBy(8.).IsInside(P)) return Point::ZeroVector;
    Point Edge(P.X < Bounds.Min.X    ? -1.
               : P.X >= Bounds.Max.X ? 1.
                                     : 0.,
               P.Y < Bounds.Min.Y + 3. ? -1.
               : P.Y >= Bounds.Max.Y   ? 1.
                                       : 0.);
    if (Edge.Y != 0. && FMath::Min(P.X - Bounds.Min.X, Bounds.Max.X - P.X) < 16.)
        Edge.X = P.X < Bounds.GetCenter().X ? -1. : 1.;
    if (Edge.X != 0. && FMath::Min(P.Y - Bounds.Min.Y, Bounds.Max.Y - P.Y) < 16.)
        Edge.Y = P.Y < Bounds.GetCenter().Y ? -1. : 1.;
    return Edge;
}
FBox2D FWindowManager::Move(FBox2D Original, Point Edge, Point Delta) const
{
    Delta = RoundXY(Delta);
    if (Edge.IsZero()) return Fit({Original.Min + Delta, Original.Max + Delta});
    const Point Minimum = MinWindow.ComponentMin(Original.GetSize());
    const Point A = (Original.Min - Edge.ComponentMin(Point::ZeroVector) * Delta)
                        .ComponentMax(Room.Min)
                        .ComponentMin(Original.Max - Minimum);
    const Point B =
        (Original.Max + Edge.ComponentMax(Point::ZeroVector) * Delta).ComponentMin(Room.Max).ComponentMax(A + Minimum);
    return FBox2D(A, B);
}
FBox2D FWindowManager::Picture(FBox2D Box, FIntPoint Pixels, bool Frameless)
{
    Box.Min.Y += Frameless ? 0. : FMath::Min(Title, Box.GetSize().Y - 1.);
    const Point Natural(FMath::Max(Pixels.X, 1), FMath::Max(Pixels.Y, 1));
    const Point Ratio = Box.GetSize() / Natural;
    const Point Size = RoundXY(Natural * FMath::Min3(1., Ratio.X, Ratio.Y)).ComponentMax(Point(1., 1.));
    const Point FirstPixel = RoundXY(Box.GetCenter() - Size * .5);
    return FBox2D(FirstPixel, FirstPixel + Size);
}
FIntPoint FWindowManager::Pixel(FBox2D Box, FIntPoint Pixels, Point P, bool Held)
{
    const Point UV = (P - Box.Min) / Box.GetSize();
    if (!Held && (UV.X < 0. || UV.Y < 0. || UV.X >= 1. || UV.Y >= 1.)) return {-1, -1};
    return {FMath::Clamp(FMath::FloorToInt32(UV.X * Pixels.X), 0, Pixels.X - 1),
            FMath::Clamp(FMath::FloorToInt32(UV.Y * Pixels.Y), 0, Pixels.Y - 1)};
}

bool FWindowManager::Test()
{
    const FIntPoint Size(800, 600);
    const FBox2D Frame({240., 125.}, {1040., 755.});
    const auto Box = Picture(Frame, Size, false);
    if (Box.Min != Point(240., 155.) || Pixel(Box, Size, Box.Min, false) != FIntPoint::ZeroValue ||
        Pixel(Box, Size, Box.Max, false).X != -1 || Pixel(Box, Size, Box.Max, true) != FIntPoint(799, 599) ||
        Pixel(Box, Size, Box.GetCenter(), false) != FIntPoint(400, 300) || !Grip(Frame, Box.Min).IsZero() ||
        Grip(Frame, Frame.Max + Point(3., 3.)) != Point(1., 1.))
        return false;
    FWindowManager M;
    const auto Reflow = [&]() { M.Reflow({1440., 960.}); };
    const auto Push = [&](int I) {
        M.Add(I, TEXT("shore"), {640., 420.});
        Reflow();
    };
    Push(0);
    Push(1);
    Push(2);
    if (M.Visible.Num() != 3 || M.Dividers.Num() != 2 || M.Neighbor(2, {0., -1.}) != 1 ||
        M.At(M.Panels[0].Frame.GetCenter()) != 0)
        return false;
    M.SetDivider(0, {818., 550.});
    Reflow();
    const auto Left = M.Panels[0].Frame;
    if (Left.Max.X != 812. || !M.Flip(2)) return false;
    Reflow();
    if (M.Panels[1].Frame.Max.X >= M.Panels[2].Frame.Min.X) return false;
    M.Swap(0, 2);
    Reflow();
    if (M.Panels[2].Frame != Left || M.Next(1) != 1) return false;
    M.Panels[2].Hidden = M.Changed = true;
    M.Front = M.First();
    Reflow();
    if (M.Front != 1 || M.Visible.Num() != 2 || M.Dividers.Num() != 1) return false;
    M.Select(2);
    M.ToggleFloat(2);
    Reflow();
    const auto Original = M.Panels[2].Frame;
    if (M.At(Original.GetCenter()) != 2 || !M.Floating(2)) return false;
    const auto Stretch = M.Move(Original, {-1., -1.}, {-48., -60.});
    const auto Shift = M.Move(Original, Point::ZeroVector, {-900., -900.});
    if (Stretch.Max != Original.Max || Stretch.Min != Original.Min - Point(48., 60.) || Shift.Min != M.Room.Min ||
        Shift.GetSize() != Original.GetSize() || M.Snap(M.Room.Min).Max.X >= M.Room.GetCenter().X)
        return false;
    M.Snap(Point(1., M.Room.GetCenter().Y), &M.Panels[2].SnapEdge);
    M.Reflow({1000., 654.});
    if (M.Panels[2].Frame.Min != M.Room.Min ||
        FMath::Abs(M.Panels[2].Frame.GetSize().X * 2. + Gap - M.Room.GetSize().X) > 1.)
        return false;
    Reflow();
    if (FMath::Abs(M.Panels[2].Frame.GetSize().X * 2. + Gap - M.Room.GetSize().X) > 1.) return false;
    M.Full = 2;
    M.Changed = true;
    Reflow();
    if (M.Visible.Num() != 1 || M.Panels[2].Frame.Max != M.Viewport || M.Panels[2].Frame.Min != Point::ZeroVector)
        return false;
    M.Page(2, 2);
    Reflow();
    if (M.Visible.Num() != 1 || M.Front != 2 || M.Full >= 0) return false;
    M.Page(1);
    Reflow();
    if (M.Visible.Num() != 2 || M.Here(2)) return false;
    M.Add(3, TEXT("studio"), {400., 200.});
    Reflow();
    if (M.Visible.Num() != 1 || M.Tasks().Num() != 1) return false;
    M.Remove(3);
    M.Select(0);
    M.Remove(2);
    for (int I = 2; I < 10; ++I)
        Push(I);
    for (auto Layout : {Mode::Dwindle, Mode::Tiled})
        for (auto Extent : {Point(680., 380.), Point(2560., 1080.), Point(800., 1600.)})
        {
            M.Current().Layout = Layout;
            M.Changed = true;
            M.Reflow(Extent);
            if (M.Visible.Num() != 10) return false;
            for (int Id : M.Visible)
            {
                const auto& R = M.Panels[Id].Frame;
                if (R.GetSize().X <= 1. || R.GetSize().Y <= 1. || !M.Room.IsInsideOrOn(R.Min) ||
                    !M.Room.IsInsideOrOn(R.Max))
                    return false;
                for (int Other : M.Visible)
                    if (Id != Other && R.Intersect(M.Panels[Other].Frame)) return false;
            }
        }
    return true;
}
} // namespace Bay
