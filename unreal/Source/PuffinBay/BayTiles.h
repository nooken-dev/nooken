#pragma once
#include "BayData.h"

namespace Bay
{
// Rectangles, hit tests and the native client resize contract all use physical pixels.
// The layout outlives focus, while process identities only live in the capture service.
struct FWindowManager
{
    enum class Mode
    {
        Dwindle,
        Floating,
        Tiled
    };
    enum class Grab
    {
        None,
        Move,
        Resize,
        Swap,
        Split
    };
    static constexpr double Title = 30., Margin = 10., Gap = 12.;
    struct Pane
    {
        int Page = 1, Instance = 1;
        FString Owner, AppId;
        bool Hidden = false, Free = false, Measured = false;
        FBox2D Frame{ForceInit}, FloatBox{ForceInit};
        Point Natural{640., 420.};
        Point SnapEdge = Point::ZeroVector;
    };
    struct Node
    {
        explicit Node(int InSlot) : Slot(InSlot) {}
        int Slot, Axis = 0;
        double Ratio = .5;
        Point Units = Point::ZeroVector;
        TSharedPtr<Node> A, B;
    };
    struct Desk
    {
        Mode Layout = Mode::Dwindle;
        int Number = 1, NextAxis = -1;
        double Ratio = .5;
        TSharedPtr<Node> Trees[10];
        TSharedPtr<Node>& Root() { return Trees[Number - 1]; }
    };
    struct Divider
    {
        TSharedPtr<Node> Split;
        FBox2D Room, Bar;
        int Axis;
        double Low, High;
        double Width() const;
        double Cut(Point P) const;
        FBox2D Preview(Point P) const;
    };
    struct Drag
    {
        Grab Kind = Grab::None;
        int Slot = -1;
        bool Right = false, Restored = false;
        Point Origin = Point::ZeroVector, Edge = Point::ZeroVector;
        FBox2D Original{ForceInit}, Preview{ForceInit};
        int DividerIndex = -1, Target = -1;
    } Capture;
    struct ReturnPoint
    {
        FString Owner;
        int Page = 1, Slot = -1, Depth = 0;
        bool Direct = false, Maximized = false, Frameless = false;
    };
    TOptional<ReturnPoint> LauncherSeat;
    TMap<int, Pane> Panels;
    TMap<FString, Desk> Computers;
    TArray<int> Order, Stack, Visible;
    TArray<Divider> Dividers;
    FString Owner, Menu;
    int Front = -1, Max = -1, Full = -1, TapSlot = -1;
    Point LastTap = Point::ZeroVector, Viewport{1600., 960.};
    FBox2D Room{Point(10., 10.), Point(1590., 880.)};
    bool Changed = true, Quiet = false;
    double TapTime = -1., Settle = 0.;
    double Scale() const;
    Desk& Current() { return Computers.FindOrAdd(Owner); }
    const Desk& Current() const { return Computers.FindChecked(Owner); }
    bool Here(int Slot) const;
    bool Floating(int Slot) const;
    int First() const;
    int Next(int Delta) const;
    int At(Point P, int Except = -1) const;
    int Neighbor(int Slot, Point Direction) const;
    TArray<int> Tasks() const;
    void Add(int Slot, const FString& Computer, Point Size);
    void Remove(int Slot);
    void Select(int Slot);
    void Page(int Number, int Move = -1);
    void ToggleFloat(int Slot);
    void Swap(int A, int B);
    void Reflow(Point Extent);
    bool Flip(int Slot);
    void SetDivider(int Index, Point P);
    int DividerFor(int Slot, int Axis) const;
    FBox2D Snap(Point P, Point* OutEdge = nullptr) const;
    FBox2D Snapped(Point Edge) const;
    static Point Grip(FBox2D Bounds, Point P);
    FBox2D Fit(FBox2D Original) const;
    FBox2D Move(FBox2D Original, Point Edge, Point Delta) const;
    static FBox2D Picture(FBox2D Box, FIntPoint Pixels, bool Frameless);
    static FIntPoint Pixel(FBox2D Box, FIntPoint Pixels, Point P, bool Held);
    static bool Test();

private:
    void Insert(int Slot);
    void Grid(const TArray<int>& Slots);
    Point Measure(Node& N);
    void Project(const TSharedPtr<Node>& N, FBox2D Box, Point GapSize, Point Unit);
};
} // namespace Bay
