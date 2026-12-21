#include "Island.h"

namespace Bay
{
// Use the same route planner as the player, with its independent worker
// request slot. Task events can change the destination mid-walk.
bool FIsland::MoveWorker(Citizen& Worker, double Dt)
{
    if (PipTickets.IsEmpty() && WorkerCelebrate <= Elapsed)
    {
        if (!WorkerArea.IsEmpty())
        {
            if (!Outside()) Worker.Root->SetVisibility(false, true);
            WorkerArea.Reset();
            WorkerProject.Reset();
            WorkerStep.Reset();
            Worker.Timer = .6;
            Worker.Goal = Worker.Home;
        }
        return false;
    }
    int Ticket = PipTickets.FindRef(Corner);
    if (!PipQuestions.IsEmpty()) Ticket = PipQuestions.CreateConstIterator().Key();
    if (!Ticket && !PipTickets.IsEmpty()) Ticket = PipTickets.CreateConstIterator().Value();
    const FString Project = JobCorners.FindRef(Ticket);
    const auto TaskInfo = PipTasks.FindRef(Ticket);
    const bool Asking = PipQuestions.Contains(Ticket);
    const FString Work = Asking     ? TEXT("question")
                         : TaskInfo ? Str(TaskInfo, TEXT("activity"), TEXT("think"))
                                    : TEXT("done");
    const bool Finding = Work == TEXT("search") || Work == TEXT("read");
    const FString Mode = Asking ? TEXT("ask") : Finding ? TEXT("find") : TEXT("desk");
    const bool EntryChanged = WorkerArea != Area;
    if (EntryChanged)
    {
        if (!Outside())
            Worker.Position = {-.9, Extents().Y - 1.};
        else if (!WorkerArea.IsEmpty())
            Worker.Position = Worker.Home;
        Worker.Root->SetVisibility(true, true);
        WorkerArea = Area;
    }
    if (EntryChanged || Mode != WorkerStep || Project != WorkerProject ||
        (Asking && Elapsed >= WorkerRepath && Point::Distance(WorkerFacing, Player) > .7))
    {
        WorkerStep = Mode;
        WorkerProject = Project;
        WorkerFacing = Player;
        WorkerGoal = Player + Rotate({-1.25, .6}, -Yaw);
        WorkerRepath = Elapsed + .75;
        if (!Asking && TaskInfo)
        {
            double Best = TNumericLimits<double>::Max();
            for (const auto& It : Props)
            {
                const auto& P = It.Value;
                const bool Files = P.Kind == TEXT("bookcase") || P.Kind == TEXT("cabinet") || P.Kind == TEXT("shelf") ||
                                   P.Kind == TEXT("case");
                if (Finding ? !Files : P.Kind != TEXT("computer")) continue;
                Point Centre = Flat(P.Transform.GetLocation());
                double Cost = Point::Distance(Centre, Worker.Position);
                if (!Finding && Str(Item(P.Id), TEXT("project")) != Project) Cost += 90.;
                if (Cost >= Best) continue;
                WorkerFacing = Centre;
                WorkerGoal = Centre + Flat(P.Transform.TransformVectorNoScale(FVector(-115, -102, 0)));
                Best = Cost;
            }
        }
        WorkerWaiting = TaskInfo.IsValid();
        if (WorkerWaiting)
            Native.Request(TEXT("worker_path"),
                           Json({{TEXT("area"), Area}, {TEXT("from"), Worker.Position}, {TEXT("to"), WorkerGoal}}));
        WorkerPoll = Elapsed;
        PipRoute.Reset();
        WorkerWaypoint = 0;
    }
    if (WorkerWaiting && Elapsed >= WorkerPoll)
    {
        WorkerPoll = Elapsed + .04;
        const auto Reply = Native.Request(TEXT("worker_route"));
        if (Reply->HasTypedField<EJson::Array>(TEXT("points")))
        {
            for (const auto& Value : Array(Reply, TEXT("points")))
                PipRoute.Emplace(At(Value->AsArray(), 0), At(Value->AsArray(), 1));
            WorkerWaiting = false;
        }
    }
    while (PipRoute.IsValidIndex(WorkerWaypoint) && Point::Distance(Worker.Position, PipRoute[WorkerWaypoint]) < .085)
        ++WorkerWaypoint;
    const bool Walking = PipRoute.IsValidIndex(WorkerWaypoint);
    const Point Delta = (Walking ? PipRoute[WorkerWaypoint] : WorkerFacing) - Worker.Position;
    if (Walking)
    {
        auto Step =
            Native.Move(Area, Worker.Position, Delta.GetSafeNormal() * FMath::Min(Delta.Size(), Dt * 1.72), .315f);
        if (Shore(Step)) Worker.Position = Step;
    }
    if (Delta.Size() > .01)
        Worker.Heading +=
            FMath::FindDeltaAngleRadians(Worker.Heading, FMath::Atan2(Delta.X, Delta.Y)) * (1. - FMath::Exp(-11. * Dt));
    Worker.Root->SetWorldTransform(Pose(Worker.Position, Height(Worker.Position), Worker.Heading));
    const FString Clip = Walking ? (Work == TEXT("carry") || Finding ? TEXT("carry_walk") : TEXT("walk")) : Work;
    Animate(Worker, Clip, Dt);
    return true;
}
} // namespace Bay
