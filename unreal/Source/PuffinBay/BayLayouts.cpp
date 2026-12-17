#include "Island.h"
#include "GameFramework/PlayerController.h"

namespace Bay
{
static void RecipePosition(const Obj& O, Point P, double Y, double A)
{
    O->SetNumberField(TEXT("x"), P.X);
    O->SetNumberField(TEXT("z"), P.Y);
    O->SetNumberField(TEXT("y"), Y);
    O->SetNumberField(TEXT("yaw"), A);
}

static void CopyFinish(const Obj& Source, const Obj& Target)
{
    for (const FString K : {TEXT("letters"), TEXT("modifiers"), TEXT("accent"), TEXT("wall_style"), TEXT("floor_style"),
                            TEXT("size"), TEXT("automatic"), TEXT("lit"), TEXT("pattern")})
        if (Source->HasField(K)) Target->SetField(K, Source->TryGetField(K));
}

Obj FIsland::CopyFurniture() const
{
    // Saved furniture uses indices for internal links. Files, project paths
    // and container contents belong to the originals and are never copied.
    TArray<FString> Parts;
    auto Allowed = [&](const FString& Key) {
        const FString Kind = KindOf(Key);
        return Item(Key) && Str(Item(Key), TEXT("holder")).IsEmpty() && !Flag(Spec(Kind), TEXT("file")) &&
               Kind != TEXT("link") && Kind != TEXT("code_pin");
    };
    for (const auto& Key : Selection)
        if (Allowed(Key) && !Selection.Contains(Str(Item(Key), TEXT("on"))))
        {
            if (Flag(Spec(KindOf(Key)), TEXT("wall"))) return nullptr;
            Parts.AddUnique(Key);
        }
    if (Parts.IsEmpty()) return nullptr;
    const int Roots = Parts.Num();
    for (const auto& It : Objects->Values)
    {
        const FString Parent = Str(It.Value->AsObject(), TEXT("on"));
        if (Parts.Contains(Parent) && Allowed(FString(It.Key))) Parts.AddUnique(FString(It.Key));
    }
    const Point Pivot = Flat(Transform(Item(Parts[0])).GetLocation());
    List Items;
    FString Icon = KindOf(Parts[0]);
    bool Yard = false, Structure = false;
    for (const auto& Key : Parts)
    {
        const auto Source = Item(Key);
        const FString Kind = KindOf(Key), Parent = Str(Source, TEXT("on"));
        if (Kind == TEXT("computer")) Icon = TEXT("computer");
        const auto Info = Spec(Kind);
        Yard |= Flag(Info, TEXT("yard"));
        Structure |= Flag(Info, TEXT("segment")) || Flag(Info, TEXT("roof"));
        const int Index = Parts.IndexOfByKey(Parent);
        const int Computer = Parts.IndexOfByKey(Str(Source, TEXT("computer")));
        auto O = Json({{TEXT("kind"), Kind}, {TEXT("style"), Num(Source, TEXT("style"))}, {TEXT("support"), Index}});
        if (Index >= 0)
            RecipePosition(O, XY(Source), Num(Source, TEXT("y")), Num(Source, TEXT("yaw")));
        else
            RecipePosition(O, Flat(Transform(Source).GetLocation()) - Pivot,
                           Parent.IsEmpty() ? Num(Source, TEXT("y")) : 0.,
                           Num(Source, TEXT("yaw")) + Num(Item(Parent), TEXT("yaw")));
        if (Computer >= 0) O->SetNumberField(TEXT("pc"), Computer);
        if (auto Routes = Child(Source, TEXT("routes")))
        {
            Obj Targets = Json();
            for (const auto& Link : Routes->Values)
            {
                const int To = Parts.IndexOfByKey(Link.Value->AsString());
                if (To >= 0) Targets->SetNumberField(Link.Key, To);
            }
            O->SetObjectField(TEXT("routes"), Targets);
        }
        CopyFinish(Source, O);
        Items.Add(Field(O).Value);
    }
    return Json({{TEXT("name"), Str(Spec(Icon), TEXT("name")) + TEXT(" set")},
                 {TEXT("icon"), Icon},
                 {TEXT("style"), Num(Item(Parts[0]), TEXT("style"))},
                 {TEXT("pieces"), Items},
                 {TEXT("yard"), Yard},
                 {TEXT("structure"), Structure},
                 {TEXT("roots"), Roots}});
}

Obj FIsland::Furnish(Point Anchor) const
{
    List Put;
    const auto& Pieces = Array(Recipe, TEXT("pieces"));
    auto Ref = [&](int Index) { return BrushSeed + TEXT("_") + FString::FromInt(Index); };
    for (const auto& EntryPart : Pieces)
    {
        const auto PartInfo = EntryPart->AsObject();
        const auto Kind = Str(PartInfo, TEXT("kind"));
        if (!Spec(Kind) || Flag(Spec(Kind), TEXT("file")) || Kind == TEXT("link") || Kind == TEXT("code_pin"))
            return nullptr;
        auto O = NewItem(Kind, Ref(Put.Num()));
        const int Index = int(Num(PartInfo, TEXT("support"), -1.));
        if (Index >= 0)
        {
            if (Index >= Put.Num()) return nullptr;
            O->SetStringField(TEXT("on"), Ref(Index));
            RecipePosition(O, XY(PartInfo), Num(PartInfo, TEXT("y")), Num(PartInfo, TEXT("yaw")));
        }
        else
        {
            if (Num(Recipe, TEXT("roots")) > 1) O->SetStringField(TEXT("group"), BrushSeed);
            RecipePosition(O, Anchor + Rotate(XY(PartInfo), -BrushYaw), Num(PartInfo, TEXT("y")),
                           Num(PartInfo, TEXT("yaw")) + BrushYaw);
        }
        O->SetNumberField(TEXT("style"), LayoutDye >= 0 ? LayoutDye : Num(PartInfo, TEXT("style")));
        if (Kind == TEXT("computer"))
        {
            O->SetStringField(TEXT("project"), Corner);
            O->SetStringField(TEXT("name"), Str(Child(Projects, Corner), TEXT("name")));
        }
        if (PartInfo->HasField(TEXT("pc"))) O->SetStringField(TEXT("computer"), Ref(int(Num(PartInfo, TEXT("pc")))));
        if (auto Routes = Child(PartInfo, TEXT("routes")))
        {
            Obj Targets = Json();
            for (const auto& Link : Routes->Values)
                Targets->SetStringField(Link.Key, Ref(int(Link.Value->AsNumber())));
            O->SetObjectField(TEXT("routes"), Targets);
        }
        CopyFinish(PartInfo, O);
        Put.Add(Field(O).Value);
    }
    return Json({{TEXT("put"), Put}});
}

void FIsland::UseRecipe(const Obj& Source)
{
    if (!Source || Array(Source, TEXT("pieces")).IsEmpty())
    {
        Toast(TEXT("Select furniture or scenery first"));
        return;
    }
    if (Flag(Source, TEXT("yard")) && !Outside())
    {
        Toast(TEXT("This set belongs outdoors"));
        return;
    }
    SelectBrush(TEXT("layout"));
    Recipe = Source;
    LayoutDye = -1;
    Style = int(Num(Source, TEXT("style")));
}

void FIsland::PutRecipe(const FString& Label)
{
    auto Record = CopyFurniture();
    if (!Record || Label.IsEmpty())
    {
        Toast(TEXT("Select furniture and give it a name"));
        return;
    }
    if (!Journal) Journal = Command(TEXT("prefs"), TEXT("journal"));
    if (!Journal || Journal->HasField(TEXT("error"))) return;
    Record->SetStringField(TEXT("name"), Label.Left(48));
    Record->SetStringField(TEXT("uid"), Id());
    Obj Next = Copy(Journal);
    List All = Array(Journal, TEXT("layouts"));
    All.Insert(Field(Record).Value, 0);
    Next->SetArrayField(TEXT("layouts"), All);
    if (Command(TEXT("prefs"), TEXT("journal"), Write(Next))->HasField(TEXT("error"))) return;
    Journal = Next;
    LayoutIndex = 0;
    Toast(TEXT("Saved ") + Str(Record, TEXT("name")));
}

void FIsland::FindPlot(int Step)
{
    const auto Reply =
        Native.Request(TEXT("plots"), Json({{TEXT("area"), Area}, {TEXT("at"), Player}, {TEXT("yaw"), BrushYaw}}));
    const auto& Locations = Array(Reply, TEXT("points"));
    if (Locations.IsEmpty())
    {
        Toast(TEXT("Choose an open site by hand"));
        OnPlot = false;
        return;
    }
    PlotIndex = (PlotIndex + Step + Locations.Num()) % Locations.Num();
    auto& PairOfCoordinates = Locations[PlotIndex]->AsArray();
    Plan = Point(At(PairOfCoordinates, 0), At(PairOfCoordinates, 1));
    PlanZoom = 18.3;
    PlanPitch = 40.;
    PlotMouse = Mouse;
    OnPlot = true;
}

Obj FIsland::ProjectHome(const Obj& House) const
{
    List Put = Rows({House});
    const FString Key = Str(House, TEXT("id"));
    auto Add = [&](const FString& Kind, const FString& Suffix, double X, double Z, double Angle = 0., int Shift = 0,
                   double Y = 0., const Obj& Support = nullptr) {
        Obj O = NewItem(Kind, Key + TEXT("_") + Suffix);
        O->SetStringField(TEXT("area"), Key);
        O->SetNumberField(TEXT("style"), (Style + Shift) % 6);
        if (Support)
        {
            O->SetStringField(TEXT("on"), Str(Support, TEXT("id")));
            if (Y == 0.) Y = At(Array(Spec(Str(Support, TEXT("kind"))), TEXT("size")), 2);
        }
        RecipePosition(O, {X, Z}, Y, Angle);
        Put.Add(Field(O).Value);
        return O;
    };
    auto Desk = Add(TEXT("workbench"), TEXT("pc_desk"), -3.12, -2.98, .08);
    auto Computer = Add(TEXT("computer"), TEXT("pc"), -.2, -.19, 0., 0, 0., Desk);
    Computer->SetStringField(TEXT("project"), Corner);
    Computer->SetStringField(TEXT("name"), Str(Child(Projects, Corner), TEXT("name")));
    Add(TEXT("keyboard"), TEXT("pc_keys"), -.26, .267, -.035, 0, 0., Desk)
        ->SetStringField(TEXT("computer"), Key + TEXT("_pc"));
    Add(TEXT("keypad"), TEXT("pc_pad"), -.956, .267, 0., 0, 0., Desk)
        ->SetStringField(TEXT("computer"), Key + TEXT("_pc"));
    Add(TEXT("lamp_desk"), TEXT("pc_light"), .85, -.16, -.37, 0, 0., Desk);
    Add(TEXT("usb"), TEXT("pc_stick"), .694, .25, .19, 0, 0., Desk);
    const Point Rug = Point(-3.12, -2.98) + Rotate({-.04, .44}, -.08);
    const Point Chair = Point(-3.12, -2.98) + Rotate({-.14, 1.184}, -.08);
    Add(TEXT("rug"), TEXT("pc_rug"), Rug.X, Rug.Y, .08);
    Add(TEXT("desk_chair"), TEXT("pc_seat"), Chair.X, Chair.Y, .46 + UE_DOUBLE_PI)
        ->SetStringField(TEXT("computer"), Key + TEXT("_pc"));
    Add(TEXT("wall_clock"), TEXT("clock"), -5., -4.949, 0., 0, 1.49);
    Add(TEXT("calendar"), TEXT("calendar"), -1.13, -4.949, 0., 2, 1.27);
    Add(TEXT("wall_shelf"), TEXT("mail"), 1.13, -4.949, 0., 1, 1.47);
    Add(TEXT("hanging_vines"), TEXT("vine"), 4.94, -4.949, 0., 3, 1.02);
    Add(TEXT("wall_light"), TEXT("sconce"), -5.949, -2.39, UE_DOUBLE_HALF_PI, 1, 1.43);
    Add(TEXT("floor_plant"), TEXT("green"), -5.14, -4.07, .28, 3);
    Add(TEXT("board"), TEXT("board"), .12, -3.32, -.15, 1)->SetStringField(TEXT("project"), Corner);
    if (HomeType == 0)
    {
        Add(TEXT("shelf"), TEXT("books"), 5.48, 3.32, -UE_DOUBLE_HALF_PI, 1);
        Add(TEXT("plant"), TEXT("leaves"), 2.73, -4.32, -.07, 3);
        Add(TEXT("cabinet"), TEXT("cabinet"), 5.25, -2.59, -UE_DOUBLE_HALF_PI);
        Add(TEXT("rug"), TEXT("lounge"), 3.38, .37, -.16, 3);
        Add(TEXT("sofa"), TEXT("seat"), 3.3, -.54, -.16, 1);
        Add(TEXT("lamp"), TEXT("floorlight"), 5.26, -.28, .26, 1);
        auto Coffee = Add(TEXT("tea_table"), TEXT("tea"), 3.14, 1.07, -.14);
        Add(TEXT("radio"), TEXT("radio"), -.3, -.04, .10, 0, 0., Coffee);
        Add(TEXT("plant"), TEXT("fern"), 5.17, 1.69, -.19, 1);
        Add(TEXT("book_divider"), TEXT("library"), -3.32, .57, 0., 2);
        auto Album = Add(TEXT("table"), TEXT("album"), -4.44, 3.16, .1, 1);
        Add(TEXT("frame"), TEXT("frame"), 0., -.09, .17, 0, 0., Album);
        Add(TEXT("case"), TEXT("chest"), -2.34, 3.17, .14, 4);
        Add(TEXT("basket"), TEXT("basket"), 3.89, 3.56, .04);
    }
    else if (HomeType == 1)
    {
        Add(TEXT("shelf"), TEXT("supplies"), 5.41, 3.34, -UE_DOUBLE_HALF_PI, 1);
        Add(TEXT("plant"), TEXT("greenery"), 3.82, -4.23, .21, 4);
        Add(TEXT("printer"), TEXT("printer"), 2.68, -2.57, -.17)->SetNumberField(TEXT("printer"), 0);
        auto Parts = Add(TEXT("table"), TEXT("supplies_table"), 4.91, -2.35, -.16, 2);
        Add(TEXT("toolbox"), TEXT("box"), .02, .05, .03, 0, 0., Parts);
        auto Rack = Add(TEXT("desk"), TEXT("rack"), 2.32, .33, 0., 1);
        auto Sorter = Add(TEXT("sorter"), TEXT("sort"), -.61, 0., 0., 0, 0., Rack);
        Sorter->SetBoolField(TEXT("automatic"), true);
        Sorter->SetObjectField(TEXT("routes"), Json({{TEXT("photo"), Key + TEXT("_press")},
                                                     {TEXT("code"), Key + TEXT("_nas")},
                                                     {TEXT("paper"), Key + TEXT("_nas")},
                                                     {TEXT("model"), Key + TEXT("_nas")}}));
        Add(TEXT("plotter"), TEXT("press"), .58, 0., 0., 0, 0., Rack);
        auto DataDesk = Add(TEXT("table"), TEXT("data"), 4.78, .46, .02, 2);
        Add(TEXT("nas"), TEXT("nas"), 0., 0., 0., 0, 0., DataDesk);
        Add(TEXT("cabinet"), TEXT("filing"), -5.15, .05, UE_DOUBLE_HALF_PI, 2);
        Add(TEXT("lamp"), TEXT("lamp"), -5.14, 1.73, .14, 4);
        Add(TEXT("rug"), TEXT("benchmat"), -3.29, 2.66, 0., 2);
        Add(TEXT("sofa"), TEXT("seat"), -3.12, 3.42, UE_DOUBLE_PI, 4);
        Add(TEXT("basket"), TEXT("basket"), 4.15, 3.4, .19, 2);
        Add(TEXT("case"), TEXT("goods"), 2.98, 3.56, -.16, 3);
    }
    else
    {
        Add(TEXT("wall_cinema"), TEXT("screen"), 5.949, 2.52, -UE_DOUBLE_HALF_PI, 2, 1.04);
        Add(TEXT("rug"), TEXT("movie_mat"), 3.46, -.88, 0., 5);
        Add(TEXT("tv"), TEXT("tv"), 3.52, -2.99);
        Add(TEXT("sofa"), TEXT("audience"), 3.52, -.06, UE_DOUBLE_PI, 3);
        Add(TEXT("lamp"), TEXT("light"), 5.1, -3.57, -.04, 5);
        Add(TEXT("case"), TEXT("tapes"), 5.27, -1.64, -UE_DOUBLE_HALF_PI, 2);
        Add(TEXT("plant"), TEXT("palm"), 1.92, -2.64, .08, 4);
        auto DisplayRack = Add(TEXT("display_rack"), TEXT("display"), -5.37, 1.97, UE_DOUBLE_HALF_PI, 1);
        Add(TEXT("frame"), TEXT("display_photo"), -.41, 0., 0., 1, 1.74, DisplayRack);
        Add(TEXT("tuner"), TEXT("display_dial"), .46, 0., 0., 4, 1.02, DisplayRack);
        Add(TEXT("usb"), TEXT("display_stick"), -.43, 0., 0., 5, .30, DisplayRack);
        Add(TEXT("tea_table"), TEXT("vinyl"), -3.03, 1.6, .14, 1);
        Add(TEXT("rug"), TEXT("salon"), -3.28, 2.21, .14);
        Add(TEXT("desk_chair"), TEXT("director"), -3.05, 3.27, UE_DOUBLE_PI + .34, 2);
        auto Rack = Add(TEXT("table"), TEXT("music"), 3.64, 2.95, -.12);
        Add(TEXT("radio"), TEXT("stereo"), 0., -.12, .2, 0, 0., Rack);
        Add(TEXT("basket"), TEXT("records"), 5.18, 3.08, -.15, 3);
        Add(TEXT("cabinet"), TEXT("archive"), -5.22, -.27, UE_DOUBLE_HALF_PI, 4);
    }
    return Json({{TEXT("put"), Put}});
}

Obj FIsland::SegmentPatch() const
{
    const bool Roof = Brush == TEXT("roof");
    const bool Draw = Drawing && Point::Distance(StrokeStart, Ground) > .65;
    const auto Family = [](const FString& Kind) {
        if (Kind == TEXT("roof")) return 1;
        if (Kind == TEXT("wall") || Kind == TEXT("window") || Kind == TEXT("arch") || Kind == TEXT("door")) return 2;
        if (Kind == TEXT("fence") || Kind == TEXT("gate")) return 3;
        return 0;
    };
    const int Group = Family(Brush);
    double HeadingAngle = BrushYaw;
    Point Center = Draw ? StrokeStart : Ground;
    const Point Delta = Ground - StrokeStart;
    const bool AlongZ = FMath::Abs(Delta.Y) > FMath::Abs(Delta.X);
    if (Draw && !Roof && AlongZ != (FMath::Abs(FMath::Sin(HeadingAngle)) > .5)) HeadingAngle += UE_DOUBLE_HALF_PI;
    auto Snap = [&](Point P) {
        if (Roof) return Point(1. + FMath::GridSnap(P.X - 1., 2.), 1. + FMath::GridSnap(P.Y - 1., 2.));
        const auto Local = Rotate(P, HeadingAngle);
        auto Snapped = Rotate({1. + FMath::GridSnap(Local.X - 1., 2.), FMath::GridSnap(Local.Y, 2.)}, -HeadingAngle);
        return Point(FMath::GridSnap(Snapped.X, .001), FMath::GridSnap(Snapped.Y, .001));
    };
    Center = Snap(Center);
    if (!Draw && !Roof && Item(Hover) && Group != 0 && Family(KindOf(Hover)) == Group && KindOf(Hover) != Brush &&
        !PC->IsInputKeyDown(EKeys::LeftAlt) && !PC->IsInputKeyDown(EKeys::RightAlt))
    {
        Center = XY(Item(Hover));
        HeadingAngle = Num(Item(Hover), TEXT("yaw"));
    }
    Point Span(0., 0.);
    if (Draw && Roof)
        Span = (Snap(Ground) - Center) * .5;
    else if (Draw && AlongZ)
        Span.Y = FMath::RoundToDouble((Ground.Y - Center.Y) * .5);
    else if (Draw)
        Span.X = FMath::RoundToDouble((Ground.X - Center.X) * .5);
    const int W = FMath::Min(20, int(FMath::Abs(Span.X)) + 1);
    const int H = FMath::Min(16, int(FMath::Abs(Span.Y)) + 1);
    if (W * H > 100) return Json({{TEXT("error"), TEXT("Draw up to 100 roof tiles at a time")}});
    List Put;
    for (int X = 0; X < W; ++X)
        for (int Z = 0; Z < H; ++Z)
        {
            const Point Pos = Center + Point(X * FMath::Sign(Span.X), Z * FMath::Sign(Span.Y)) * 2.;
            Obj O = NewItem(Brush, BrushSeed + TEXT("_") + FString::FromInt(Put.Num()));
            RecipePosition(O, Pos, Roof ? 2.64 : 0., HeadingAngle);
            if (Group)
            {
                for (const auto& It : Props)
                {
                    if (Family(It.Value.Kind) != Group ||
                        Point::DistSquared(Flat(It.Value.Transform.GetLocation()), Pos) > .0001)
                        continue;
                    const auto Prev = Item(It.Key);
                    if (!Roof && FMath::Abs(FMath::Sin(Num(Prev, TEXT("yaw")) - HeadingAngle)) > .001) continue;
                    if (Draw && It.Value.Kind != Brush)
                    {
                        O.Reset();
                        break;
                    }
                    O = Copy(Prev);
                    O->SetStringField(TEXT("kind"), Brush);
                    if (It.Value.Kind != Brush) O->SetBoolField(TEXT("open"), false);
                    break;
                }
            }
            if (!O) continue;
            O->SetNumberField(TEXT("style"), Style);
            Put.Add(Field(O).Value);
        }
    if (Put.IsEmpty()) return Json({{TEXT("error"), TEXT("An opening is already here")}});
    return Json({{TEXT("put"), Put}});
}

bool FIsland::BuilderAction(const FString& Name, const FString& Value)
{
    if (Name == TEXT("saveSet"))
    {
        auto Layout = CopyFurniture();
        if (Layout)
            Ask(TEXT("layout"), Str(Layout, TEXT("name")));
        else
            Toast(TEXT("Select furniture or scenery to save"));
    }
    else if (Name == TEXT("layout") || Name == TEXT("nextSet"))
    {
        const auto& All = Array(Journal, TEXT("layouts"));
        if (!All.IsValidIndex(LayoutIndex)) return true;
        if (Name == TEXT("layout"))
            UseRecipe(All[LayoutIndex]->AsObject());
        else
            LayoutIndex = (LayoutIndex + 1) % All.Num();
    }
    else if (Name == TEXT("pack"))
        EraseSelection(true);
    else if (Name == TEXT("home"))
        HomeType = FMath::Clamp(FCString::Atoi(*Value), 0, 2);
    else if (Name == TEXT("plot"))
        FindPlot(1);
    else if (Name == TEXT("center"))
    {
        const bool Over = UiHover, Hit = ValidGround;
        UiHover = false;
        ValidGround = true;
        OnPlot = true;
        PlotMouse = Mouse;
        Preview();
        Place();
        UiHover = Over;
        ValidGround = Hit;
    }
    else
        return false;
    return true;
}

bool FIsland::VerifyBuilder()
{
    if (!Testing || !Profile.Contains(TEXT("/Saved/QA/"))) return false;
    // All proposals target an empty island created only in the candidate.
    // validate never persists the candidate or touches the live scene.
    FIsland Test;
    Test.Catalog = Catalog;
    Test.Projects = Projects;
    Test.Corner = Corner;
    Test.Area = TEXT("bay_") + Id();
    Test.Islands = Json({{Test.Area, Json({{TEXT("name"), TEXT("Placement check")}, {TEXT("style"), TEXT("bay")}})}});
    Test.Objects = Json();
    Test.BrushSeed = Id();
    auto Accept = [&](const Obj& Changes) {
        if (!Changes)
        {
            Message = TEXT("Missing placement candidate");
            return false;
        }
        Obj Patch = Copy(Changes);
        Patch->SetObjectField(TEXT("islands"), Test.Islands);
        Patch->SetNumberField(TEXT("revision"), Num(State, TEXT("revision")));
        Obj Reply = Native.Request(TEXT("validate"), Patch);
        if (!Reply || Reply->HasField(TEXT("error")))
        {
            Message = Test.Brush + TEXT("    ") + Str(Reply, TEXT("error"));
            UE_LOG(LogTemp, Error, TEXT("BAY builder check: %s"), *Message);
            return false;
        }
        return true;
    };
    Test.Brush = TEXT("project_home");
    for (int Type = 0; Type < 3; ++Type)
    {
        Test.HomeType = Type;
        auto House = Test.NewItem(Type == 1 ? TEXT("shop") : TEXT("house"));
        House->SetNumberField(TEXT("size"), 1);
        if (!Accept(Test.ProjectHome(House))) return false;
    }
    for (const FString Type : {TEXT("room"), TEXT("station"), TEXT("atelier"), TEXT("screening")})
    {
        Test.Brush = Type;
        auto Candidate = Test.BuildSet({1., 0.});
        if (Array(Candidate, TEXT("put")).IsEmpty() || !Accept(Candidate)) return false;
        if (Type == TEXT("station"))
        {
            for (const auto& V : Array(Candidate, TEXT("put")))
            {
                auto O = V->AsObject();
                Test.Objects->SetObjectField(Str(O, TEXT("id")), O);
                if (Str(O, TEXT("on")).IsEmpty()) Test.Selection.Add(Str(O, TEXT("id")));
            }
            Test.Recipe = Test.CopyFurniture();
            Test.BrushSeed = Id();
            Test.BrushYaw = UE_DOUBLE_HALF_PI;
            if (!Test.Recipe || !Accept(Test.Furnish({-2., 1.}))) return false;
            Test.BrushYaw = 0.;
        }
    }
    Test.Brush = TEXT("wall");
    Test.Drawing = true;
    Test.StrokeStart = {1., 0.};
    Test.Ground = {7., 0.};
    auto Line = Test.SegmentPatch();
    if (Array(Line, TEXT("put")).Num() != 4 || !Accept(Line)) return false;
    Test.Brush = TEXT("path");
    Test.FirstCell = Test.LastCell = FIntPoint(1, 1);
    Test.PaintLine(FIntPoint(3, 2), true);
    if (!Test.PaintStroke || Test.PaintStroke->Values.Num() != 6 || !Accept(Json({{TEXT("tiles"), Test.PaintStroke}})))
        return false;
    UE_LOG(LogTemp, Display,
           TEXT("BAY builder check passed: furnished homes, room, furniture sets, layout copy, wall and tile strokes"));
    return true;
}
} // namespace Bay
