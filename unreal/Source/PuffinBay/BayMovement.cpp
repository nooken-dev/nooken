#include "Island.h"

namespace Bay
{
double FIsland::Height(Point P) const
{
    if (!Outside()) return .014;
    if (FMath::Abs(P.X) < 19 && FMath::Abs(P.Y) < 15)
        return Tiles->HasField(
                   FString::Printf(TEXT("%s:%d:%d"), *Area, int(FMath::FloorToInt(P.X)), int(FMath::FloorToInt(P.Y))))
                   ? .013
                   : .002;
    const auto* H = reinterpret_cast<const float*>(Terrain.GetData());
    Point Cell = P * 10. + Point(260, 210);
    int X = FMath::FloorToInt(Cell.X), Y = FMath::FloorToInt(Cell.Y);
    if (X < 0 || X >= 520 || Y < 0 || Y >= 510) return -2.;
    int I = Y * 521 + X;
    return FMath::BiLerp(double(H[I]), double(H[I + 1]), double(H[I + 521]), double(H[I + 522]), Cell.X - X,
                         Cell.Y - Y) +
           .003;
}

bool FIsland::Shore(Point P) const
{
    if (!Outside() || (FMath::Abs(P.X) <= 19 && FMath::Abs(P.Y) <= 15)) return true;
    bool In = false;
    Point A = Boundary.Last();
    for (Point B : Boundary)
    {
        if ((A.Y > P.Y) != (B.Y > P.Y) && P.X < (B.X - A.X) * (P.Y - A.Y) / (B.Y - A.Y) + A.X) In = !In;
        A = B;
    }
    return In;
}

void FIsland::Path(Point Target)
{
    StopRoute();
    if (!Shore(Target))
    {
        Toast(TEXT("Choose a spot on land or the pier"));
        return;
    }
    Native.Request(TEXT("path"), Json({{TEXT("area"), Area}, {TEXT("from"), Player}, {TEXT("to"), Target}}));
    Waiting = true;
}

void FIsland::StopRoute()
{
    if (Waiting) Native.Request(TEXT("cancel_path"));
    Waiting = false;
    Route.Reset();
    NextPoint = 0;
}

void FIsland::Walk(Point Movement, bool Run, double Dt)
{
    Dt = FMath::Min(Dt, .066);
    const double Rate = Run ? 5.45 : 2.94;
    if (!Movement.IsNearlyZero()) StopRoute();
    if (Waiting)
    {
        auto Reply = Native.Request(TEXT("route"));
        if (Reply->HasTypedField<EJson::Array>(TEXT("points")))
        {
            for (const auto& V : Array(Reply, TEXT("points")))
                Route.Emplace(At(V->AsArray(), 0), At(V->AsArray(), 1));
            Waiting = false;
            if (!Route.Num()) Toast(TEXT("No clear path to that spot"));
        }
    }
    Point Direction = Rotate(Movement, -Yaw).GetSafeNormal();
    while (NextPoint < Route.Num())
    {
        Point To = Route[NextPoint] - Player;
        bool Last = NextPoint == Route.Num() - 1;
        if (To.Size() < (Last ? .018 : .093))
        {
            ++NextPoint;
            continue;
        }
        Direction = To.GetSafeNormal() * FMath::Min(1., FMath::Sqrt(To.Size() * 52.) / Rate);
        break;
    }
    if (!Direction.IsNearlyZero()) Seat.Reset();
    const Point Change = Direction * Rate - Velocity;
    Velocity += Change.GetClampedToMaxSize((Direction.IsNearlyZero() ? 39. : 28.) * Dt);
    const Point Start = Player;
    if (Seat.IsEmpty() && !Velocity.IsNearlyZero())
    {
        Point Delta = Velocity * Dt;
        Point End = Native.Move(Area, Start, Delta);
        if (!Shore(End))
        {
            End = Native.Move(Area, Start, {Delta.X, 0});
            if (!Shore(End)) End = Native.Move(Area, Start, {0, Delta.Y});
        }
        if (Shore(End)) Player = End;
        Heading +=
            FMath::FindDeltaAngleRadians(Heading, FMath::Atan2(Velocity.X, Velocity.Y)) * (1. - FMath::Exp(-19. * Dt));
    }
    double Metres = Point::Distance(Player, Start);
    if (Started && !Complete) Travelled += Metres;
    const double Speed = Metres / FMath::Max(.00001, Dt);
    if (!Testing && Speed > .2 && Elapsed > LastStep)
    {
        const FString Surface = !Outside()              ? TEXT("wood")
                                : Height(Player) < -.07 ? TEXT("sand")
                                : Height(Player) > .01  ? TEXT("stone")
                                                        : TEXT("grass");
        Audio(TEXT("step/") + Surface + FString::FromInt(Rng.RandRange(0, 2)),
              .34 * Num(Settings, TEXT("footsteps"), 1.));
        LastStep = Elapsed + .5 / (.8 + .515 * FMath::Sqrt(Speed) + .088 * Speed);
    }
    UpdatePeople(Dt, Speed);
}

void FIsland::UpdatePeople(double Dt, double Speed)
{
    Citizen& Main = People[0];
    auto T = Pose(Player, Height(Player), Heading);
    FString Clip = Speed > 3.7 ? TEXT("run") : Speed > .12 ? TEXT("walk") : TEXT("idle");
    if (!Hand.IsEmpty()) Clip = Speed > .12 ? TEXT("carry_walk") : TEXT("carry");
    if (!Panel.IsEmpty() && !Editing() && Panel != TEXT("Camera"))
        Clip = Panel == TEXT("Watch") ? (Flag(Settings, TEXT("watch")) ? TEXT("watch") : TEXT("idle")) : TEXT("phone");
    if (!Seat.IsEmpty() && Props.Contains(Seat))
    {
        T = Props[Seat].Transform;
        T.AddToTranslation(FVector(0, 0, 10));
        Clip = KindOf(Seat) == TEXT("desk_chair") ? TEXT("work") : TEXT("sit");
    }
    if (Elapsed < GestureTime)
    {
        Clip = Gesture;
        if (Lens.Active && Seat.IsEmpty())
        {
            const Point TowardLens = Flat(Eye) - Player;
            T = Pose(Player, Height(Player), FMath::Atan2(TowardLens.X, TowardLens.Y));
        }
    }
    Main.Root->SetWorldTransform(T);
    Animate(Main, Clip, Dt);
    if (Held)
    {
        const List& Size = Array(Spec(KindOf(Hand)), TEXT("size"));
        const double Scale = FMath::Min(1., .49 / FMath::Max3(At(Size, 0), At(Size, 1), At(Size, 2)));
        Held->SetWorldTransform(Pose({0, 0}, -.5 * At(Size, 2) * Scale, 0, Scale) * Main.Socket * T);
        Held->SetVisibility(Clip.StartsWith(TEXT("carry")), true);
    }
    const bool Working = MoveWorker(People[1], Dt);
    if (!Outside()) return;
    for (int I = 1; I < People.Num(); ++I)
    {
        if (I == 1 && Working) continue;
        Citizen& Friend = People[I];
        Friend.Timer -= Dt;
        if (Friend.Timer <= 0.)
        {
            Friend.Timer = Rng.FRandRange(4, 9);
            Friend.Goal = Friend.Home + Point(Rng.FRandRange(-3, 3), Rng.FRandRange(-3, 3));
        }
        Point To = Friend.Goal - Friend.Position;
        const Point Away = Friend.Position - Player;
        if (Away.Size() < .89) To = Away.GetSafeNormal() * 1.4;
        const bool Move = To.Size() > .08;
        if (Move)
        {
            Friend.Heading +=
                FMath::FindDeltaAngleRadians(Friend.Heading, FMath::Atan2(To.X, To.Y)) * (1. - FMath::Exp(-12. * Dt));
            auto Next = Native.Move(Area, Friend.Position, To.GetSafeNormal() * 1.15 * Dt, .315f);
            if (Shore(Next)) Friend.Position = Next;
        }
        Friend.Root->SetWorldTransform(Pose(Friend.Position, Height(Friend.Position), Friend.Heading));
        Animate(Friend,
                Selected == Friend.Kind && !Panel.IsEmpty() ? TEXT("wave")
                : Move                                      ? TEXT("walk")
                                                            : TEXT("idle"),
                Dt);
    }
}

void FIsland::Camera(double Dt, bool Snap)
{
    double K = Snap ? 1. : 1. - FMath::Exp(-14. * Dt);
    Yaw += FMath::FindDeltaAngleRadians(Yaw, Orbit) * K;
    Tilt = FMath::Lerp(Tilt, Editing() ? PlanPitch : Pitch, K);
    Distance = FMath::Lerp(Distance, Editing() ? PlanZoom : Zoom, K);
    const Point Out = Rotate({0, 1}, -Yaw);
    const double FloorAtPlayer = Height(Player);
    const FVector Target = Editing() ? World(Plan, .16) : World(Player - Out * .67, FloorAtPlayer + 1.21);
    const FVector Body = World(Player, FloorAtPlayer + .89);
    Look = Snap ? Target : FMath::Lerp(Look, Target, 1. - FMath::Exp(-13. * Dt));
    const double Angle = FMath::DegreesToRadians(Tilt);
    Eye = Look + World(Out * FMath::Cos(Angle), FMath::Sin(Angle)) * Distance;
    if (Lens.Active)
    {
        const double Lower = -FMath::Clamp(Eye.Z * .01 - .46, .1, 4.);
        Lens.Pan.X = FMath::Clamp(Lens.Pan.X, -6., 6.);
        Lens.Pan.Y = FMath::Clamp(Lens.Pan.Y, Lower, 4.);
        Lens.Offset = Snap ? Lens.Pan : FMath::Lerp(Lens.Offset, Lens.Pan, 1. - FMath::Exp(-20. * Dt));
        Lens.Offset.Y = FMath::Max(Lower, Lens.Offset.Y);
    }
    if (Rain) Rain->SetWorldLocation(World(Player));
    for (auto& Face : Walls)
    {
        bool Show = Point::DotProduct(Face.Key, Out) > -.42 &&
                    Point::DotProduct(Face.Key, Flat(Eye)) + Point::DotProduct(Face.Key.GetAbs(), Extents()) >= .14;
        if (Show != Face.Value->IsVisible()) Face.Value->SetVisibility(Show, true);
    }
    for (auto& It : Props)
    {
        Prop& P = It.Value;
        bool Visible = true;
        if (P.Roof && HideRoof) Visible = false;
        if (P.Occluder && !Editing() && !P.Wall && P.Kind != TEXT("arch") && P.Kind != TEXT("rose_arch"))
        {
            const FVector A = P.Transform.InverseTransformPosition(Eye);
            const FVector B = P.Transform.InverseTransformPosition(Body);
            const FBox Box(FVector(-P.Size.X * .5, -P.Size.Y * .5, 0), FVector(P.Size.X * .5, P.Size.Y * .5, P.Size.Z));
            if (FMath::LineBoxIntersection(Box, A, B, B - A)) Visible = false;
        }
        if (!Moving.IsEmpty() && !Copying && (P.Id == Moving || Selection.Contains(P.Id))) Visible = false;
        if (P.Root->IsVisible() != Visible) P.Root->SetVisibility(Visible, true);
        if (P.Rotor && Flag(Item(P.Id), TEXT("lit"))) P.Rotor->SetRelativeRotation(FRotator(0, 0, Elapsed * 730));
    }
}

void FIsland::Travel(const FString& To)
{
    if (To != TEXT("bay") && !Child(Islands, To) && !Flag(Spec(KindOf(To)), TEXT("room"))) return;
    StopRoute();
    Seat.Reset();
    Point AtLocation(.16, 4.95);
    if (!Outside() && Str(Item(Area), TEXT("area")) == To)
        AtLocation = XY(Item(Area)) + Rotate({0., 3.2}, -Num(Item(Area), TEXT("yaw")));
    Area = To;
    if (!Outside()) AtLocation = Point(0., Extents().Y - 1.);
    Player = Native.Move(Area, AtLocation, Point::ZeroVector);
    Velocity = Point::ZeroVector;
    Zoom = Outside() ? 10.72 : 9.45;
    Pitch = Outside() ? 31. : 36.;
    Heading = Outside() ? .02 : UE_DOUBLE_PI;
    Orbit = 0.;
    Open(TEXT(""));
    Rebuild();
    Save();
    Toast(Title(Area));
}
} // namespace Bay
