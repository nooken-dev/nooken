#include "Island.h"

namespace Bay
{
static double UnixNow()
{
    return double(FDateTime::UtcNow().ToUnixTimestamp());
}

static FString ShortLabel(const FString& Line)
{
    FString Label = Line.TrimStartAndEnd().Left(64);
    const int Break = Label.Find(TEXT("\n"));
    if (Break != INDEX_NONE) Label.LeftInline(Break);
    return Label.IsEmpty() ? TEXT("New conversation") : Label;
}

bool FIsland::LoadChats()
{
    if (TaskLog) return !TaskLog->HasField(TEXT("error"));
    TaskLog = Command(TEXT("prefs"), TEXT("tasks"));
    if (TaskLog->HasField(TEXT("error"))) return false;
    for (const auto& It : Projects->Values)
    {
        const FString Key = FString(It.Key);
        const Obj Project = It.Value->AsObject();
        if (Child(Project, TEXT("chats"))) continue;
        const Obj Chats = Json();
        Project->SetObjectField(TEXT("chats"), Chats);
        TMap<FString, FString> ThreadIds;
        for (const Val& V : Array(TaskLog, Key))
        {
            const Obj Turn = V->AsObject();
            const FString Thread = Str(Turn, TEXT("thread"));
            FString& Local = ThreadIds.FindOrAdd(Thread);
            if (Local.IsEmpty()) Local = Id();
            Turn->SetStringField(TEXT("chat"), Local);
            if (!Chats->HasField(Local))
                Chats->SetObjectField(
                    Local, Json({{TEXT("thread"), Thread}, {TEXT("name"), ShortLabel(Str(Turn, TEXT("prompt")))}}));
            Child(Chats, Local)->SetNumberField(TEXT("last"), Num(Turn, TEXT("when")));
        }
        const FString Thread = Str(Project, TEXT("thread"));
        if (!Thread.IsEmpty() && !ThreadIds.Contains(Thread))
        {
            const FString Local = Id();
            ThreadIds.Add(Thread, Local);
            Chats->SetObjectField(
                Local,
                Json({{TEXT("thread"), Thread}, {TEXT("last"), 0}, {TEXT("name"), TEXT("Previous conversation")}}));
        }
        Project->SetStringField(TEXT("chat"), Thread.IsEmpty() ? FString() : ThreadIds.FindRef(Thread));
    }
    return true;
}

TArray<FString> FIsland::ChatKeys() const
{
    TArray<FString> Keys;
    const Obj Chats = Child(Child(Projects, Corner), TEXT("chats"));
    if (Chats)
        for (const auto& It : Chats->Values)
            Keys.Add(FString(It.Key));
    Keys.Sort([&](const FString& A, const FString& B) {
        const double ATime = Num(Child(Chats, A), TEXT("last")), BTime = Num(Child(Chats, B), TEXT("last"));
        return ATime == BTime ? A < B : ATime > BTime;
    });
    return Keys;
}

void FIsland::SendPip(const FString& Text)
{
    if (Testing || Text.TrimStartAndEnd().IsEmpty() || PipDraftCorner != Corner || !LoadChats()) return;
    if (PipTickets.Contains(Corner))
    {
        Toast(TEXT("Pip is already working in this corner."));
        return;
    }
    const Obj Project = Child(Projects, Corner);
    if (!Project) return;
    const Obj Chat = Child(Child(Project, TEXT("chats")), Str(Project, TEXT("chat")));
    const bool WriteAccess = PromptCanEdit && PipEditCorner == Corner;
    PipEditCorner.Reset();
    PromptCanEdit = false;
    if (Panel != TEXT("Pip")) Open(TEXT("Pip"));
    PipView.Reset();
    Task(TEXT("codex"), Json({{TEXT("prompt"), Text},
                              {TEXT("project"), Str(Project, TEXT("path"))},
                              {TEXT("thread"), Str(Chat, TEXT("thread"), Str(Project, TEXT("thread")))},
                              {TEXT("fork"), Str(Chat, TEXT("fork"))},
                              {TEXT("edit"), WriteAccess},
                              {TEXT("model"), Str(Project, TEXT("model"))},
                              {TEXT("effort"), Str(Project, TEXT("effort"))}}));
}

void FIsland::BeginPip(int Ticket, const Obj& Params)
{
    PipDirty = true;
    const Obj Project = Child(Projects, Corner);
    Obj Chats = Child(Project, TEXT("chats"));
    if (!Chats)
    {
        Chats = Json();
        Project->SetObjectField(TEXT("chats"), Chats);
    }
    FString Local = Str(Project, TEXT("chat"));
    const FString PromptText = Str(Params, TEXT("prompt"));
    if (Local.IsEmpty() || !Chats->HasField(Local))
    {
        Local = Id();
        Project->SetStringField(TEXT("chat"), Local);
        Chats->SetObjectField(
            Local, Json({{TEXT("name"), ShortLabel(PromptText)}, {TEXT("thread"), Str(Params, TEXT("thread"))}}));
    }
    const double Now = UnixNow();
    const Obj Chat = Child(Chats, Local);
    Chat->SetNumberField(TEXT("last"), Now);
    Chat->RemoveField(TEXT("draft"));
    const Obj Turn = Json({{TEXT("prompt"), PromptText},
                           {TEXT("plain"), PromptText},
                           {TEXT("response"), TEXT("")},
                           {TEXT("state"), TEXT("Connecting")},
                           {TEXT("note"), TEXT("Starting Codex")},
                           {TEXT("edit"), Flag(Params, TEXT("edit"))},
                           {TEXT("pending"), true},
                           {TEXT("when"), Now},
                           {TEXT("model"), TEXT("")},
                           {TEXT("changed"), List()},
                           {TEXT("chat"), Local},
                           {TEXT("photos"), List()},
                           {TEXT("labels"), List()},
                           {TEXT("thread"), Str(Params, TEXT("thread"))}});
    List HistoryRows = Array(TaskLog, Corner);
    HistoryRows.Add(Field(Turn).Value);
    TaskLog->SetArrayField(Corner, HistoryRows);
    PipTasks.Add(Ticket, Turn);
    PipTickets.Add(Corner, Ticket);
    PipText = TEXT("Connecting");
    Page = 0;
    Command(TEXT("prefs"), TEXT("projects"), Write(Projects));
    Command(TEXT("prefs"), TEXT("tasks"), Write(TaskLog));
}

void FIsland::UpdatePip(int Ticket, const Obj& Data, bool Done)
{
    const Obj Turn = PipTasks.FindRef(Ticket);
    if (!Turn || !Data) return;
    PipDirty = true;
    const FString Key = JobCorners.FindRef(Ticket);
    const Obj Project = Child(Projects, Key);
    const FString Thread = Str(Data, TEXT("thread"));
    const FString Local = Str(Turn, TEXT("chat"));
    if (!Thread.IsEmpty() && Project && Str(Project, TEXT("path")) == Str(JobParams.FindRef(Ticket), TEXT("project")))
    {
        if (const Obj Chat = Child(Child(Project, TEXT("chats")), Local))
        {
            Chat->SetStringField(TEXT("thread"), Thread);
            Chat->RemoveField(TEXT("fork"));
        }
        if (Str(Project, TEXT("chat")) == Local) Project->SetStringField(TEXT("thread"), Thread);
        Turn->SetStringField(TEXT("thread"), Thread);
        SaveProjectsAt = Elapsed + .26;
    }
    for (const FString K : {TEXT("model"), TEXT("state"), TEXT("note"), TEXT("response"), TEXT("changed"), TEXT("diff"),
                            TEXT("activity")})
        if (Data->HasField(K)) Turn->SetField(K, Data->TryGetField(K));
    if (Data->HasField(TEXT("delta")))
    {
        const bool Same = Str(Data, TEXT("item")) == Str(Turn, TEXT("item"));
        Turn->SetStringField(TEXT("response"),
                             (Same ? Str(Turn, TEXT("response")) : FString()) + Str(Data, TEXT("delta")));
        Turn->SetStringField(TEXT("item"), Str(Data, TEXT("item")));
    }
    if (Data->HasField(TEXT("question")))
    {
        if (const Obj Form = Child(Data, TEXT("question")))
        {
            PipQuestions.Add(Ticket, Form);
            Toast(TEXT("Pip needs your input in ") + Str(Project, TEXT("name")));
        }
        else
            PipQuestions.Remove(Ticket);
    }
    if (Data->HasField(TEXT("activity")) && Data->HasField(TEXT("note")))
    {
        auto& Recent = PipSteps.FindOrAdd(Ticket);
        const FString Step = Str(Data, TEXT("note"));
        if (Recent.IsEmpty() || Recent.Last() != Step) Recent.Add(Step);
        if (Recent.Num() > 12) Recent.RemoveAt(0);
    }
    if (Key == Corner) PipText = Str(Turn, TEXT("note"));
    if (!Done) return;
    const FString Problem = Str(Data, TEXT("error"));
    Turn->SetBoolField(TEXT("pending"), false);
    Turn->SetStringField(TEXT("state"), Problem.IsEmpty()                  ? TEXT("Done")
                                        : Problem.Contains(TEXT("cancel")) ? TEXT("Stopped")
                                                                           : TEXT("Failed"));
    Turn->SetStringField(TEXT("note"), Problem.IsEmpty() ? TEXT("Task finished") : Problem);
    Turn->SetNumberField(TEXT("finished"), UnixNow());
    if (Panel != TEXT("Pip") || Key != Corner || Str(Project, TEXT("chat")) != Local)
        Turn->SetBoolField(TEXT("unread"), true);
    if (Problem.IsEmpty()) WorkerCelebrate = Elapsed + 1.4;
    PipTasks.Remove(Ticket);
    PipTickets.Remove(Key);
    PipQuestions.Remove(Ticket);
    PipSteps.Remove(Ticket);
    Command(TEXT("prefs"), TEXT("projects"), Write(Projects));
    Command(TEXT("prefs"), TEXT("tasks"), Write(TaskLog));
    Toast(TEXT("Pip   /   ") + Str(Project, TEXT("name")) + TEXT("   /   ") + Str(Turn, TEXT("state")));
}

Obj FIsland::PipQuestion()
{
    const int Ticket = PipTickets.FindRef(Corner);
    const Obj Form = PipQuestions.FindRef(Ticket);
    if (!Form) return nullptr;
    const FString Request = Str(Form, TEXT("request"));
    if (PipRequest != Request)
    {
        PipRequest = Request;
        PipAnswers = Json();
        PipQuestionIndex = 0;
        Page = 0;
    }
    const List& Questions = Array(Form, TEXT("questions"));
    return Questions.IsValidIndex(PipQuestionIndex) ? Questions[PipQuestionIndex]->AsObject() : nullptr;
}

void FIsland::PipReply(const FString& Text)
{
    const Obj Question = PipQuestion();
    if (!Question || QuestionToken != PipRequest || QuestionTicket != PipTickets.FindRef(Corner)) return;
    if (Text.IsEmpty() || Text.Len() > 4096)
    {
        Toast(TEXT("Enter an answer of up to 4096 characters."));
        return;
    }
    PipAnswers->SetStringField(Str(Question, TEXT("id")), Text);
}

bool FIsland::PipAction(const FString& Name, const FString& Value)
{
    if (!LoadChats()) return false;
    const Obj Project = Child(Projects, Corner);
    const Obj Chats = Child(Project, TEXT("chats"));
    const int Ticket = PipTickets.FindRef(Corner);
    const Obj Form = PipQuestions.FindRef(Ticket);
    const Obj Question = PipQuestion();
    if (Name == TEXT("compose"))
    {
        const Obj Chat = Child(Chats, Str(Project, TEXT("chat")));
        Ask(TEXT("pip"), Str(Chat, TEXT("draft")));
    }
    else if (Name == TEXT("permission"))
    {
        PipEditCorner = PipEditCorner == Corner ? FString() : Corner;
    }
    else if (Name == TEXT("chats") || Name == TEXT("activity") || Name == TEXT("conversation") ||
             Name == TEXT("changes"))
    {
        PipView = Name;
        Page = 0;
    }
    else if (Name == TEXT("chat") || Name == TEXT("newchat") || Name == TEXT("branch"))
    {
        if (Ticket > 0)
        {
            Toast(TEXT("Finish this turn before switching chats."));
            return true;
        }
        FString Local = Value;
        if (Name == TEXT("newchat")) Local.Reset();
        if (Name == TEXT("branch") && Chats)
        {
            const FString Source = Str(Project, TEXT("chat"));
            const Obj Parent = Child(Chats, Source);
            if (Str(Parent, TEXT("thread")).IsEmpty())
            {
                Toast(TEXT("Choose a conversation to branch first."));
                return true;
            }
            Local = Id();
            Chats->SetObjectField(Local, Json({{TEXT("name"), TEXT("Branch of ") + Str(Parent, TEXT("name")).Left(54)},
                                               {TEXT("thread"), TEXT("")},
                                               {TEXT("last"), UnixNow()},
                                               {TEXT("parent"), Source},
                                               {TEXT("fork"), Str(Parent, TEXT("thread"))}}));
        }
        if (!Local.IsEmpty() && !Child(Chats, Local)) return true;
        Project->SetStringField(TEXT("chat"), Local);
        Project->SetStringField(TEXT("thread"), Str(Child(Chats, Local), TEXT("thread")));
        SaveProjectsAt = Elapsed + .26;
        PipView.Reset();
        PipEditCorner.Reset();
        PipText.Reset();
        Page = 0;
    }
    else if (Name == TEXT("option") && Question)
    {
        const List& Choices = Array(Question, TEXT("options"));
        const int Index = FCString::Atoi(*Value);
        if (Choices.IsValidIndex(Index))
            PipAnswers->SetStringField(Str(Question, TEXT("id")), Str(Choices[Index]->AsObject(), TEXT("label")));
    }
    else if (Name == TEXT("answer") && Question && Flag(Question, TEXT("isOther")))
    {
        QuestionTicket = Ticket;
        QuestionToken = PipRequest;
        Ask(TEXT("answer"), Str(PipAnswers, Str(Question, TEXT("id"))));
    }
    else if (Name == TEXT("question") && Question)
    {
        const int Count = Array(Form, TEXT("questions")).Num();
        PipQuestionIndex = (PipQuestionIndex + Count + (Value == TEXT("previous") ? -1 : 1)) % Count;
        Page = 0;
    }
    else if (Name == TEXT("send") && Question && Value == PipRequest)
    {
        const Obj Args = Json({{TEXT("id"), Ticket}, {TEXT("request"), PipRequest}, {TEXT("answers"), PipAnswers}});
        const Obj Result =
            Native.Request(TEXT("start"), Json({{TEXT("command"), TEXT("codex_answer")}, {TEXT("params"), Args}}));
        if (Flag(Result, TEXT("accepted")))
        {
            PipQuestions.Remove(Ticket);
            PipAnswers.Reset();
            PipRequest.Reset();
            Toast(TEXT("Answer sent to Pip."));
        }
        else
            Toast(Str(Result, TEXT("error"), TEXT("Answer each question before sending.")));
    }
    else
        return false;
    return true;
}

void FIsland::ChatLines()
{
    if (!LoadChats()) return;
    const Obj Project = Child(Projects, Corner);
    const FString Local = Str(Project, TEXT("chat"));
    if (!PipDirty && LastPipCorner == Corner && LastPipView == PipView && LastPipChat == Local) return;
    LastPipCorner = Corner;
    LastPipView = PipView;
    LastPipChat = Local;
    PipDirty = false;
    const int Ticket = PipTickets.FindRef(Corner);
    const Obj Turn = PipTasks.FindRef(Ticket);
    FString Body;
    if (PipView == TEXT("activity"))
    {
        const auto* Steps = PipSteps.Find(Ticket);
        if (Steps) Body = FString::Join(*Steps, TEXT("\n"));
        if (Body.IsEmpty()) Body = Str(Turn, TEXT("note"), TEXT("No recent activity."));
    }
    else
    {
        const List& Records = Array(TaskLog, Corner);
        for (int I = Records.Num() - 1; I >= 0; --I)
        {
            const Obj ItemInfo = Records[I]->AsObject();
            if (Str(ItemInfo, TEXT("chat")) != Local) continue;
            if (PipView == TEXT("changes"))
            {
                Body = Str(ItemInfo, TEXT("diff"), TEXT("No changes in this turn."));
                break;
            }
            const FString MessageText = Str(ItemInfo, TEXT("response"));
            Body += TEXT("You   ") + Str(ItemInfo, TEXT("plain"), Str(ItemInfo, TEXT("prompt"))) + TEXT("\n\nPip   ") +
                    (MessageText.IsEmpty() ? Str(ItemInfo, TEXT("note")) : MessageText) + TEXT("\n\n");
        }
        if (Body.IsEmpty())
            Body = TEXT("Ask Pip to read your project or help with a task. Sending a message uses your configured "
                        "Codex account.");
    }
    if (Body == PipCache) return;
    PipCache = MoveTemp(Body);
    PipLines.Reset();
    TArray<FString> Lines;
    PipCache.ParseIntoArrayLines(Lines, false);
    for (FString& Line : Lines)
    {
        int Begin = 0;
        while (Line.Len() - Begin > 44)
        {
            int End = Begin + 44;
            while (End > Begin + 22 && !FChar::IsWhitespace(Line[End]))
                --End;
            if (End == Begin + 22) End = Begin + 44;
            PipLines.Add(Line.Mid(Begin, End - Begin));
            Begin = End;
            while (Begin < Line.Len() && FChar::IsWhitespace(Line[Begin]))
                ++Begin;
        }
        PipLines.Add(Line.Mid(Begin));
    }
}
} // namespace Bay
