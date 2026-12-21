#include "Island.h"
#include "BayStudio.h"
#include "GameFramework/PlayerController.h"

namespace Bay
{
static FString CellKey(const FString& AreaId, int X, int Z)
{
    return FString::Printf(TEXT("%s:%d:%d"), *AreaId, X, Z);
}

static void SetPose(const Obj& O, Point Position, double Level, double Angle)
{
    O->SetNumberField(TEXT("x"), Position.X);
    O->SetNumberField(TEXT("z"), Position.Y);
    O->SetNumberField(TEXT("y"), Level);
    O->SetNumberField(TEXT("yaw"), Angle);
}

static Point Snapped(Point P, double Step)
{
    return {FMath::GridSnap(P.X, Step), FMath::GridSnap(P.Y, Step)};
}

static void GuideRect(FProcMeshSection& Data, Point Origin, Point Size, FColor Shade)
{
    const int Base = Data.ProcVertexBuffer.Num();
    for (const Point UV : {Point(0, 0), Point(1, 0), Point(1, 1), Point(0, 1)})
    {
        auto& V = Data.ProcVertexBuffer.AddDefaulted_GetRef();
        V.Position = World(Origin + UV * Size, .021);
        V.UV0 = UV;
        V.Normal = FVector::UpVector;
        V.Color = Shade;
        Data.SectionLocalBox += V.Position;
    }
    for (int I : {0, 2, 1, 2, 0, 3})
        Data.ProcIndexBuffer.Add(Base + I);
}

void FIsland::ConstructionGrid()
{
    Destroy(GridRoot);
    GridRoot = Layer();
    FProcMeshSection Data;
    const double Step = FMath::Max(.25, Grid);
    const Point End = Extents();
    const FColor Major = Dye(TEXT("ebdca8")).ToFColor(false), Minor = Dye(TEXT("a1b68b")).ToFColor(false);
    for (double X = -End.X; X <= End.X; X += Step)
    {
        const bool Full = X == FMath::FloorToDouble(X);
        GuideRect(Data, {X, -End.Y}, {Full ? .012 : .004, End.Y * 2.}, Full ? Major : Minor);
    }
    for (double Z = -End.Y; Z <= End.Y; Z += Step)
    {
        const bool Full = Z == FMath::FloorToDouble(Z);
        GuideRect(Data, {-End.X, Z}, {End.X * 2., Full ? .012 : .004}, Full ? Major : Minor);
    }
    SectionMesh(GridRoot, Data, false);
}

void FIsland::ClearBrush()
{
    Destroy(Ghost);
    for (auto*& Root : Copies)
        Destroy(Root);
    Copies.Reset();
    PreviewKey.Reset();
    ReusePreview = false;
    CheckedPlacement.Reset();
    Selection.Reset();
    if (Editing() || CarryDrag) Selected.Reset();
    Moving.Reset();
    Brush.Reset();
    PrintBrush.Reset();
    DragKey.Reset();
    Placement.Reset();
    PaintStroke.Reset();
    Recipe.Reset();
    PlotIndex = -1;
    Drawing = OnPlot = false;
    PlacementError.Reset();
    BrushYaw = Lift = 0.;
    Dragging = Marquee = PlaceOnly = Copying = CarryDrag = false;
}

void FIsland::SelectGroup(const FString& ItemKey, bool Add)
{
    const FString Key = ItemKey;
    if (!Add) Selection.Reset();
    if (Item(Key))
    {
        const bool Remove = Add && Selection.Contains(Key);
        const FString Group = Str(Item(Key), TEXT("group"));
        auto Toggle = [&](const FString& Member) {
            if (Remove)
                Selection.Remove(Member);
            else
                Selection.AddUnique(Member);
        };
        Toggle(Key);
        if (!Group.IsEmpty())
            for (const auto& It : Objects->Values)
                if (Str(It.Value->AsObject(), TEXT("group")) == Group) Toggle(FString(It.Key));
    }
    Selected = Selection.Num() ? Selection[0] : FString();
}

void FIsland::SelectBrush(const FString& Type, const FString& ItemKey)
{
    const FString Kind = Type, Key = ItemKey;
    const Obj Existing = Item(Key);
    const Obj Info = Spec(Kind);
    if (Kind.IsEmpty())
    {
        ClearBrush();
        return;
    }
    if (!Existing && (Flag(Info, TEXT("file")) || Kind == TEXT("code_pin")))
    {
        Ask(TEXT("import"));
        return;
    }
    if (!Outside() && (Flag(Info, TEXT("yard")) || Kind == TEXT("project_home")))
    {
        Toast(TEXT("This piece belongs outside"));
        return;
    }
    if (!Editing() && !CarryDrag) Open(TEXT("Build"));
    const bool Direct = CarryDrag;
    const auto Saved = Selection;
    ClearBrush();
    CarryDrag = Direct;
    Brush = Kind;
    if (StudioState::PatternKind(Kind))
    {
        PrintBrush = Child(Existing, TEXT("pattern"));
        if (!StudioState::Valid(PrintBrush)) PrintBrush = StudioState::Starter(StudioState::DefaultDesign(Kind));
    }
    BrushSeed = Id();
    if (Brush == TEXT("project_home")) FindPlot(1);
    if (Existing)
    {
        if (Direct)
            Selection.Add(Key);
        else if (Saved.Contains(Key))
            Selection = Saved;
        else
            SelectGroup(Key);
        Moving = Selected = Key;
        Selection.Swap(0, Selection.IndexOfByKey(Key));
        BrushYaw = Num(Existing, TEXT("yaw")) + Num(Item(Str(Existing, TEXT("on"))), TEXT("yaw"));
        Style = FMath::Clamp(int(Num(Existing, TEXT("style"))), 0, 5);
        if (Str(Existing, TEXT("on")).IsEmpty() && Flag(Info, TEXT("small"))) Lift = Num(Existing, TEXT("y"));
    }
}

void FIsland::EraseSelection(bool Pack)
{
    if (Selection.IsEmpty()) return;
    List Put, Remove;
    TSet<int> Slots;
    for (const auto& BagKey : Inside(TEXT("bag")))
        Slots.Add(int(Num(Item(BagKey), TEXT("slot"))));
    int Free = 0;
    for (const auto& Key : Selection)
    {
        const auto Info = Spec(KindOf(Key));
        if (!Item(Key)) continue;
        if (Flag(Info, TEXT("file")) || KindOf(Key) == TEXT("link") || KindOf(Key) == TEXT("code_pin") || Pack)
        {
            while (Slots.Contains(Free))
                ++Free;
            Obj O = Copy(Item(Key));
            O->SetStringField(TEXT("holder"), TEXT("bag"));
            O->SetStringField(TEXT("on"), TEXT(""));
            O->SetStringField(TEXT("group"), TEXT(""));
            O->SetStringField(TEXT("area"), TEXT("bay"));
            O->SetNumberField(TEXT("slot"), Free++);
            SetPose(O, Point::ZeroVector, 0., 0.);
            Put.Add(Field(O).Value);
        }
        else
            Remove.Add(Field(Key).Value);
    }
    if (Commit(Json({{TEXT("put"), Put}, {TEXT("remove"), Remove}})))
    {
        ClearBrush();
        if (Panel == TEXT("Inspect")) Back();
    }
}

void FIsland::PaintLine(FIntPoint Cell, bool Straight)
{
    if (!PaintStroke) PaintStroke = Json();
    if (Straight)
    {
        PaintStroke = Json();
        LastCell = FirstCell;
    }
    if (Cell == LastCell && PaintStroke->Values.Num()) return;
    const Point Limit = Extents();
    Cell.X = FMath::Clamp(Cell.X, -int(Limit.X), int(Limit.X) - 1);
    Cell.Y = FMath::Clamp(Cell.Y, -int(Limit.Y), int(Limit.Y) - 1);
    LastCell.X = FMath::Clamp(LastCell.X, -int(Limit.X), int(Limit.X) - 1);
    LastCell.Y = FMath::Clamp(LastCell.Y, -int(Limit.Y), int(Limit.Y) - 1);
    const FIntPoint Delta = Cell - LastCell;
    const int Width = FMath::Abs(Delta.X) + 1;
    const int Count = Straight ? Width * (FMath::Abs(Delta.Y) + 1) - 1
                               : FMath::Max(1, FMath::Max(FMath::Abs(Delta.X), FMath::Abs(Delta.Y)));
    const Obj Tile = Json({{TEXT("kind"), Brush}, {TEXT("style"), Style}});
    for (int I = 0; I <= Count; ++I)
    {
        const int X = Straight ? FMath::Min(LastCell.X, Cell.X) + (I % Width)
                               : LastCell.X + FMath::RoundToInt32(Delta.X * double(I) / Count);
        const int Z = Straight ? FMath::Min(LastCell.Y, Cell.Y) + (I / Width)
                               : LastCell.Y + FMath::RoundToInt32(Delta.Y * double(I) / Count);
        for (int A = X - BrushRadius; A <= X + BrushRadius; ++A)
            for (int B = Z - BrushRadius; B <= Z + BrushRadius; ++B)
            {
                if (A < -Limit.X || B < -Limit.Y || A >= Limit.X || B >= Limit.Y) continue;
                const FString Name = CellKey(Area, A, B);
                if (Brush == TEXT("scrub"))
                    PaintStroke->SetField(Name, MakeShared<FJsonValueNull>());
                else
                    PaintStroke->SetObjectField(Name, Tile);
            }
    }
    LastCell = Cell;
}

Obj FIsland::BuildSet(Point AtLocation) const
{
    List Put;
    Obj FloorTiles = Json();
    auto Add = [&](const FString& Kind, double X, double Z, double Turn = 0., const Obj& Mount = nullptr) {
        Obj O = NewItem(Kind, BrushSeed + TEXT("_") + FString::FromInt(Put.Num()));
        O->SetNumberField(TEXT("style"), Style);
        if (Mount)
        {
            O->SetStringField(TEXT("on"), Str(Mount, TEXT("id")));
            SetPose(O, {X, Z}, At(Array(Spec(Str(Mount, TEXT("kind"))), TEXT("size")), 2), Turn);
        }
        else
        {
            SetPose(O, AtLocation + Rotate({X, Z}, -BrushYaw), Kind == TEXT("roof") ? 2.64 : 0., BrushYaw + Turn);
            if (Brush != TEXT("room")) O->SetStringField(TEXT("group"), BrushSeed);
        }
        Put.Add(Field(O).Value);
        return O;
    };
    if (Brush == TEXT("room"))
    {
        for (int I = 0; I < RoomWidth; ++I)
        {
            const int X = 1 - RoomWidth + I * 2;
            Add(I % 2 ? TEXT("window") : TEXT("wall"), X, -RoomDepth, UE_DOUBLE_PI);
            Add(I == RoomWidth / 2 ? TEXT("door") : TEXT("window"), X, RoomDepth);
            for (int J = 0; J < RoomDepth; ++J)
            {
                const int Z = 1 - RoomDepth + J * 2;
                const Point Center = AtLocation + Rotate({double(X), double(Z)}, -BrushYaw);
                if (Outside() && RoomRoof) Add(TEXT("roof"), X, Z);
                for (int Dx : {-1, 0})
                    for (int Dz : {-1, 0})
                        FloorTiles->SetObjectField(
                            CellKey(Area, FMath::RoundToInt32(Center.X) + Dx, FMath::RoundToInt32(Center.Y) + Dz),
                            Json({{TEXT("kind"), TEXT("floor")}, {TEXT("style"), Style}}));
            }
        }
        for (int J = 0; J < RoomDepth; ++J)
            for (int Side : {-1, 1})
                Add(J % 2 ? TEXT("wall") : TEXT("window"), RoomWidth * Side, 1 - RoomDepth + J * 2,
                    Side * UE_DOUBLE_HALF_PI);
    }
    else if (Brush == TEXT("station"))
    {
        Obj Desk = Add(TEXT("desk"), 0., 0.);
        Obj Computer = Add(TEXT("computer"), -.2, -.19, 0., Desk);
        Computer->SetStringField(TEXT("project"), Corner);
        Computer->SetStringField(TEXT("name"), Str(Child(Projects, Corner), TEXT("name")));
        Add(TEXT("keyboard"), -.26, .267, -.035, Desk)->SetStringField(TEXT("computer"), Str(Computer, TEXT("id")));
        Add(TEXT("keypad"), -.956, .267, 0., Desk)->SetStringField(TEXT("computer"), Str(Computer, TEXT("id")));
        Add(TEXT("lamp_desk"), .85, -.16, -.37, Desk);
        Add(TEXT("usb"), .694, .25, .19, Desk);
        Add(TEXT("rug"), -.04, .44);
        Add(TEXT("chair"), -.14, 1.184, UE_DOUBLE_PI + .38)
            ->SetStringField(TEXT("computer"), Str(Computer, TEXT("id")));
    }
    else if (Brush == TEXT("atelier"))
    {
        Obj Desk = Add(TEXT("desk"), 0., 0.);
        Obj Counter = Add(TEXT("table"), 2.2, 0.);
        Obj Sorter = Add(TEXT("sorter"), -.61, 0., 0., Desk);
        auto Printer = Str(Add(TEXT("plotter"), .58, 0., 0., Desk), TEXT("id"));
        auto Server = Str(Add(TEXT("nas"), 0., 0., 0., Counter), TEXT("id"));
        Sorter->SetObjectField(
            TEXT("routes"),
            Json({{TEXT("photo"), Printer}, {TEXT("code"), Server}, {TEXT("model"), Server}, {TEXT("paper"), Server}}));
        Sorter->SetBoolField(TEXT("automatic"), true);
    }
    else if (Brush == TEXT("screening"))
    {
        Add(TEXT("tv"), 0., 0.);
        Add(TEXT("sofa"), 0., 2.73, UE_DOUBLE_PI);
        Obj Counter = Add(TEXT("table"), -1.98, .38, .16);
        Add(TEXT("radio"), 0., 0., .18, Counter);
        Add(TEXT("rug"), 0., 1.58);
        Add(TEXT("case"), 1.76, .17, -.12);
    }
    Obj Patch = Json({{TEXT("put"), Put}});
    if (FloorTiles->Values.Num()) Patch->SetObjectField(TEXT("tiles"), FloorTiles);
    return Patch;
}

void FIsland::Preview()
{
    if (OnPlot && !UiHover && !Mouse.Equals(PlotMouse, 5.)) OnPlot = false;
    if (((!ValidGround || UiHover) && !OnPlot) || Brush.IsEmpty())
    {
        ReusePreview = false;
        PlacementError.Reset();
        if (Ghost) Ghost->SetVisibility(false, true);
        for (auto* Root : Copies)
            Root->SetVisibility(false, true);
        return;
    }
    const Obj Info = Spec(Brush);
    if (Brush == TEXT("paint") || Brush == TEXT("lift") || Brush == TEXT("erase")) return;
    const bool Fine = PC->IsInputKeyDown(EKeys::LeftShift) || PC->IsInputKeyDown(EKeys::RightShift);
    const bool Alt = PC->IsInputKeyDown(EKeys::LeftAlt) || PC->IsInputKeyDown(EKeys::RightAlt);
    const int Flags = int(Fine) | (int(Alt) << 1) | (int(OnPlot) << 2);
    // A still cursor can otherwise recreate every item in a large room each tick.
    if (ReusePreview && Placement && !PaintStroke && !Drawing && Hover == LastPreviewTarget &&
        LastPreviewOrigin.Equals(RayStart, .001) && LastPreviewRay.Equals(Ray, 1.e-7) && Flags == LastPreviewFlags)
        return;
    LastPreviewTarget = Hover;
    LastPreviewOrigin = RayStart;
    LastPreviewRay = Ray;
    LastPreviewFlags = Flags;
    ReusePreview = !PaintStroke && !Drawing;
    PlacementError.Reset();
    if (Flag(Info, TEXT("paint")) || Brush == TEXT("scrub"))
    {
        const bool Stroke = PaintStroke.IsValid();
        if (!Stroke)
        {
            FirstCell = LastCell = FIntPoint(FMath::FloorToInt32(Ground.X), FMath::FloorToInt32(Ground.Y));
            PaintLine(LastCell, false);
        }
        const FString Identity = Write(PaintStroke);
        if (!Ghost || PreviewKey != Identity)
        {
            Destroy(Ghost);
            Ghost = Layer();
            FProcMeshSection Data;
            const FColor DyeColor = Dye(Brush == TEXT("scrub") ? TEXT("f27b59") : TEXT("78d1b0")).ToFColor(false);
            for (const auto& It : PaintStroke->Values)
            {
                FString Prefix, X, Z;
                FString(It.Key).Split(TEXT(":"), &Prefix, &Z, ESearchCase::CaseSensitive, ESearchDir::FromEnd);
                Prefix.Split(TEXT(":"), nullptr, &X);
                GuideRect(Data, {FCString::Atoi(*X) + .025, FCString::Atoi(*Z) + .025}, {.95, .95}, DyeColor);
            }
            SectionMesh(Ghost, Data, false);
            Ghost->SetWorldLocation(FVector(0, 0, .5));
            PreviewKey = Identity;
        }
        Ghost->SetVisibility(true, true);
        Placement = Json({{TEXT("tiles"), PaintStroke}});
        if (!Stroke) PaintStroke.Reset();
        return;
    }
    Point P = Snapped(Ground, Fine ? .01 : Grid);
    if (Flag(Info, TEXT("segment")))
    {
        const Point Bias(1, 0);
        P = Snapped(Rotate(Snapped(Rotate(Ground, BrushYaw) - Bias, 2.) + Bias, -BrushYaw), .001);
    }
    else if (Flag(Info, TEXT("roof")) || Brush == TEXT("room"))
    {
        const Point Bias = Brush == TEXT("room")
                               ? Snapped(Rotate({double(RoomWidth % 2), double(RoomDepth % 2)}, -BrushYaw).GetAbs(), 1.)
                               : Point(1, 1);
        P = Snapped(Ground - Bias, 2.) + Bias;
    }
    if (Brush == TEXT("project_home"))
    {
        Obj Shell = NewItem(HomeType == 1 ? TEXT("shop") : TEXT("house"), BrushSeed);
        const Point Site = OnPlot ? Plan : P;
        SetPose(Shell, Site, 0., BrushYaw);
        Shell->SetNumberField(TEXT("style"), Style);
        Shell->SetNumberField(TEXT("size"), 1);
        Shell->SetNumberField(TEXT("wall_style"), Style);
        Shell->SetNumberField(TEXT("floor_style"), Style);
        const TCHAR* Label = HomeType == 1 ? TEXT("Workshop") : HomeType == 2 ? TEXT("Media room") : TEXT("Study");
        Shell->SetStringField(TEXT("name"), Str(Child(Projects, Corner), TEXT("name")).Left(60) + TEXT(" • ") + Label);
        Placement = Json({{TEXT("put"), Rows({Shell})}});
    }
    else if (Brush == TEXT("layout"))
    {
        Placement = Furnish(P);
        if (!Placement)
        {
            PlacementError = TEXT("This layout is unavailable");
            return;
        }
    }
    else if (Moving.IsEmpty() && (Flag(Info, TEXT("segment")) || Flag(Info, TEXT("roof"))))
    {
        Placement = SegmentPatch();
        PlacementError = Str(Placement, TEXT("error"));
    }
    else if (Brush == TEXT("room") || Brush == TEXT("station") || Brush == TEXT("atelier") ||
             Brush == TEXT("screening"))
        Placement = BuildSet(P);
    else if (!Info)
    {
        Placement.Reset();
        return;
    }
    else if (Selection.Num() > 1)
    {
        List Put;
        const Obj Primary = Item(Moving);
        const double Turn = BrushYaw - Num(Primary, TEXT("yaw"));
        for (const auto& Key : Selection)
        {
            const auto Source = Item(Key);
            if (!Source || Selection.Contains(Str(Source, TEXT("on")))) continue;
            Obj O = Copy(Source);
            if (Copying)
            {
                O->SetStringField(TEXT("id"), BrushSeed + TEXT("_") + FString::FromInt(Put.Num()));
                O->SetStringField(TEXT("group"), BrushSeed);
            }
            const Point Center = Flat(Transform(Source).GetLocation());
            const Point Anchor = Flat(Transform(Primary).GetLocation());
            const double Level = Str(Source, TEXT("on")).IsEmpty() ? Num(Source, TEXT("y")) : 0.;
            SetPose(O, P + Rotate(Center - Anchor, -Turn), Level, Num(Source, TEXT("yaw")) + Turn);
            O->SetStringField(TEXT("area"), Area);
            O->SetStringField(TEXT("holder"), TEXT(""));
            O->SetStringField(TEXT("on"), TEXT(""));
            O->SetNumberField(TEXT("slot"), 0);
            Put.Add(Field(O).Value);
        }
        Placement = Json({{TEXT("put"), Put}});
    }
    else
    {
        Obj O = Moving.IsEmpty() ? NewItem(Brush, BrushSeed) : Copy(Item(Moving));
        if (Copying)
        {
            O->SetStringField(TEXT("id"), BrushSeed);
            O->SetStringField(TEXT("group"), TEXT(""));
        }
        O->SetStringField(TEXT("area"), Area);
        O->SetStringField(TEXT("holder"), TEXT(""));
        O->SetStringField(TEXT("on"), TEXT(""));
        O->SetNumberField(TEXT("slot"), 0);
        if (CarryDrag) O->SetStringField(TEXT("group"), TEXT(""));
        O->SetNumberField(TEXT("style"), Style);
        if (PrintBrush && StudioState::PatternKind(Brush)) O->SetObjectField(TEXT("pattern"), PrintBrush);
        if (Brush == TEXT("computer") && !O->HasField(TEXT("project"))) O->SetStringField(TEXT("project"), Corner);
        if (Flag(Info, TEXT("room")) && !O->HasField(TEXT("size"))) O->SetNumberField(TEXT("size"), 1);
        const bool Wall = Flag(Info, TEXT("wall"));
        const bool Small = Flag(Info, TEXT("small"));
        double Y = Flag(Info, TEXT("roof")) ? 2.64 : Small ? Lift : 0.;
        double Angle = BrushYaw;
        const auto& Size = Array(Info, TEXT("size"));
        FString Mount = Hover;
        if (Item(Mount) && !Str(Item(Mount), TEXT("on")).IsEmpty()) Mount = Str(Item(Mount), TEXT("on"));
        const Obj Parent = Item(Mount);
        const FString SurfaceKind = Str(Parent, TEXT("kind"));
        const auto Surface = Spec(SurfaceKind);
        if (Parent && Moving != Mount &&
            ((Small && !Alt && Flag(Surface, TEXT("surface"))) ||
             (Wall && (SurfaceKind == TEXT("wall") || SurfaceKind == TEXT("window")))))
        {
            const auto Support = Transform(Parent);
            const auto Start = Support.InverseTransformPosition(RayStart);
            const auto Direction = Support.InverseTransformVectorNoScale(Ray);
            const auto& Dimensions = Array(Surface, TEXT("size"));
            O->SetStringField(TEXT("on"), Mount);
            if (Wall)
            {
                const double Side = Start.X > 0. ? -1. : 1.;
                const double Freedom = FMath::Max(0., (At(Dimensions, 0) - At(Size, 0)) * .5);
                const double Depth = FMath::Abs(Direction.X) < .00001 ? -1. : (-13.1 * Side - Start.X) / Direction.X;
                const auto Hit = Start + Direction * Depth;
                if (Depth < 0.) PlacementError = TEXT("Aim at a wall face");
                P = Point(FMath::Clamp(FMath::GridSnap(Hit.Y * .01, .05), -Freedom, Freedom), .131 * Side);
                Y = FMath::Clamp(FMath::GridSnap(Hit.Z * .01 - At(Size, 2) * .5, .05) + Lift, .44,
                                 At(Dimensions, 2) - At(Size, 2) - .05);
                Angle = Side > 0. ? 0. : UE_DOUBLE_PI;
            }
            else
            {
                const Obj Shelves = Child(Surface, TEXT("shelves"));
                Y = Shelves ? At(Array(Shelves, TEXT("levels")), Shelf) : At(Dimensions, 2);
                Angle = FMath::UnwindRadians(BrushYaw - Num(Parent, TEXT("yaw")));
                const double Nearest = FMath::GridSnap(Angle, UE_DOUBLE_HALF_PI);
                if (FMath::Abs(Angle - Nearest) < .26) Angle = Nearest;
                const double Sin = FMath::Abs(FMath::Sin(Angle)), Cos = FMath::Abs(FMath::Cos(Angle));
                const double Width = Num(Shelves, TEXT("width"), At(Dimensions, 0));
                const double Depth = Num(Shelves, TEXT("depth"), At(Dimensions, 1));
                const double Dx = FMath::Max(0., (Width - At(Size, 0) * Cos - At(Size, 1) * Sin) * .5);
                const double Dz = FMath::Max(0., (Depth - At(Size, 0) * Sin - At(Size, 1) * Cos) * .5);
                const Point Hit = Snapped(Flat(Start + Direction * ((Y * 100. - Start.Z) / Direction.Z)), .025);
                P = Point(FMath::Clamp(Hit.X, -Dx, Dx), FMath::Clamp(Hit.Y, -Dz, Dz));
            }
        }
        else if (Wall)
        {
            PlacementError = TEXT("Aim at a wall panel");
            if (!Outside())
            {
                const auto Half = Extents();
                const auto Start = Flat(RayStart);
                const auto Direction = Flat(Ray) * 100.;
                double Best = 1.e6;
                for (auto& Face : Walls)
                {
                    if (!Face.Value->IsVisible()) continue;
                    const Point Normal = Face.Key;
                    const double Toward = Point::DotProduct(Normal, Direction);
                    if (Toward > -.00001) continue;
                    const double DistanceToWall = Point::DotProduct(Normal.GetAbs(), Half) - .051;
                    const double Depth = (-DistanceToWall - Point::DotProduct(Start, Normal)) / Toward;
                    const Point Hit = Start + Direction * Depth;
                    const double HeightAt = RayStart.Z * .01 + Ray.Z * Depth;
                    if (Depth < 0. || Depth >= Best || HeightAt < 0. || HeightAt > 2.64 || FMath::Abs(Hit.X) > Half.X ||
                        FMath::Abs(Hit.Y) > Half.Y)
                        continue;
                    Best = Depth;
                    P = Snapped(Hit, .05);
                    if (FMath::Abs(Normal.X) > .5)
                        P.X = Hit.X;
                    else
                        P.Y = Hit.Y;
                    Angle = FMath::Atan2(Normal.X, Normal.Y);
                    Y = FMath::Clamp(FMath::GridSnap(HeightAt - At(Size, 2) * .5, .05) + Lift, .44, 2.59 - At(Size, 2));
                    PlacementError.Reset();
                }
            }
        }
        SetPose(O, P, Y, Angle);
        Placement = Json({{TEXT("put"), Rows({O})}});
    }

    // Reuse preview meshes as the mouse moves. A new transaction is checked
    // only when a snapped coordinate, angle, style or support has changed.
    const List& Put = Array(Placement, TEXT("put"));
    FString ModelKey = FString::FromInt(Style);
    for (const Val& V : Put)
        ModelKey += TEXT("/") + Str(V->AsObject(), TEXT("kind"));
    if (PreviewKey != ModelKey || Copies.Num() != Put.Num())
    {
        for (auto*& Root : Copies)
            Destroy(Root);
        Copies.Reset();
        for (const Val& V : Put)
        {
            auto* Root = Layer();
            const auto O = V->AsObject();
            const auto Design = Child(O, TEXT("pattern"));
            Prop Details;
            if (!Miniature(Root, O))
                Model(Root, Str(O, TEXT("kind")), Num(O, TEXT("style")), Design ? &Details : nullptr);
            if (Design && Details.Screen) SetScreen(Details.Screen, PatternTexture(Design));
            Copies.Add(Root);
        }
        PreviewKey = ModelKey;
    }
    TMap<FString, FTransform> Locations;
    for (int I = 0; I < Put.Num(); ++I)
    {
        const auto O = Put[I]->AsObject();
        FTransform T = Pose(XY(O), Num(O, TEXT("y")), Num(O, TEXT("yaw")));
        const FString ParentId = Str(O, TEXT("on"));
        if (auto* Relative = Locations.Find(ParentId))
            T *= *Relative;
        else if (auto Parent = Item(ParentId))
            T *= Transform(Parent);
        Locations.Add(Str(O, TEXT("id")), T);
        T.AddToTranslation(FVector(0, 0, 1.1));
        Copies[I]->SetWorldTransform(T);
        Copies[I]->SetVisibility(true, true);
    }
    const FString Fingerprint = Write(Placement);
    if (PlacementError.IsEmpty())
    {
        if (Fingerprint != CheckedPlacement)
        {
            Obj Request = Copy(Placement);
            Request->SetNumberField(TEXT("revision"), Num(State, TEXT("revision")));
            Request->SetArrayField(TEXT("player"), Rows({Area, Player.X, Player.Y}));
            const auto Reply = Native.Request(TEXT("validate"), Request);
            CheckedError = Str(Reply, TEXT("error"));
            CheckedPlacement = Fingerprint;
        }
        PlacementError = CheckedError;
    }
}

void FIsland::Place()
{
    if (Brush.IsEmpty() || UiHover || !ValidGround) return;
    if (!Moving.IsEmpty() && KindOf(Hover) == TEXT("board") && !Copying)
    {
        const FString ProjectKey = Str(Item(Hover), TEXT("project"), Corner);
        if (Child(Projects, ProjectKey)) Corner = ProjectKey;
        if (PinReference(Moving))
        {
            if (PlaceOnly)
                Open(TEXT(""));
            else
                ClearBrush();
            return;
        }
    }
    if (Brush == TEXT("paint") || Brush == TEXT("lift") || Brush == TEXT("erase"))
    {
        if (!Item(Hover)) return;
        if (Brush == TEXT("paint"))
        {
            Obj O = Copy(Item(Hover));
            O->SetNumberField(TEXT("style"), Style);
            Commit(Json({{TEXT("put"), Rows({O})}}));
        }
        else if (Brush == TEXT("lift"))
            SelectBrush(KindOf(Hover), Hover);
        else
        {
            SelectGroup(Hover);
            EraseSelection(false);
        }
        return;
    }
    if (!Moving.IsEmpty() && !Copying && Accepts(Hover, Moving))
    {
        if (StoreItem(Moving, Hover))
        {
            const bool CloseAfter = PlaceOnly, Direct = CarryDrag;
            const auto Target = Hover;
            const auto TargetKind = KindOf(Target);
            ClearBrush();
            if (CloseAfter) Open(TEXT(""));
            if (Direct &&
                (TargetKind == TEXT("tv") || TargetKind == TEXT("radio") || TargetKind == TEXT("wall_cinema")))
            {
                const auto Files = Inside(Target);
                if (Files.Num() && KindOf(Files[0]) != TEXT("photo"))
                {
                    CaptureDevice = Target;
                    Play(Files[0]);
                }
            }
        }
        return;
    }
    if (!Placement) return;
    if (!PlacementError.IsEmpty())
    {
        Toast(PlacementError);
        return;
    }
    const bool Home = Brush == TEXT("project_home");
    if (Home && Array(Placement, TEXT("put")).IsEmpty()) return;
    if (!Commit(Home ? ProjectHome(Array(Placement, TEXT("put"))[0]->AsObject()) : Placement)) return;
    Gesture = TEXT("build");
    GestureTime = Elapsed + .53;
    Audio(TEXT("fx/build"), Num(Settings, TEXT("effects"), 1.) * .56);
    if (PlaceOnly)
        Open(TEXT(""));
    else if (Home || !Moving.IsEmpty() || Brush == TEXT("layout") || Brush == TEXT("station") ||
             Brush == TEXT("screening") || Brush == TEXT("atelier"))
        ClearBrush();
    else
    {
        BrushSeed = Id();
        Placement.Reset();
        CheckedPlacement.Reset();
    }
}
} // namespace Bay
