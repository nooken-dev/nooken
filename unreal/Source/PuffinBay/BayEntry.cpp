#include "Island.h"
#include "Engine/GameViewportClient.h"
#include "Engine/World.h"
#include "Framework/Application/SlateApplication.h"
#include "Styling/CoreStyle.h"
#include "Widgets/Input/SButton.h"
#include "Widgets/Input/SEditableTextBox.h"
#include "Widgets/Layout/SBorder.h"
#include "Widgets/Layout/SBox.h"
#include "Widgets/SBoxPanel.h"
#include "Widgets/Text/STextBlock.h"
#if PLATFORM_WINDOWS
#include "Windows/WindowsHWrapper.h"
#include "Windows/AllowWindowsPlatformTypes.h"
#include <commdlg.h>
#include "Windows/HideWindowsPlatformTypes.h"
#endif

namespace Bay
{
static bool FilePicker(int64 Window, List& Paths)
{
#if PLATFORM_WINDOWS
    void* Module = FPlatformProcess::GetDllHandle(TEXT("comdlg32.dll"));
    if (!Module) return false;
    auto Pick =
        reinterpret_cast<decltype(&GetOpenFileNameW)>(FPlatformProcess::GetDllExport(Module, TEXT("GetOpenFileNameW")));
    TArray<TCHAR> Buffer;
    Buffer.SetNumZeroed(65536);
    OPENFILENAMEW Request = {};
    Request.lStructSize = sizeof(Request);
    Request.hwndOwner = reinterpret_cast<HWND>(Window);
    Request.lpstrTitle = TEXT("Copy files into Puffin Bay");
    Request.lpstrFilter = TEXT("All files\0*.*\0");
    Request.lpstrFile = Buffer.GetData();
    Request.nMaxFile = Buffer.Num();
    Request.Flags = OFN_ALLOWMULTISELECT | OFN_EXPLORER | OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR |
                    OFN_HIDEREADONLY;
    if (Pick && Pick(&Request))
    {
        const FString First = Buffer.GetData();
        const TCHAR* Next = Buffer.GetData() + First.Len() + 1;
        if (!*Next)
            Paths.Add(Field(First).Value);
        else
            for (; *Next; Next += FCString::Strlen(Next) + 1)
                Paths.Add(Field(First / Next).Value);
    }
    FPlatformProcess::FreeDllHandle(Module);
    return Pick != nullptr;
#else
    return false;
#endif
}

static FString PromptTitle(const FString& Mode)
{
    if (Mode == TEXT("appsearch")) return TEXT("Search installed apps");
    if (Mode == TEXT("cornersearch")) return TEXT("Search work corners");
    if (Mode == TEXT("cornernotes")) return TEXT("For next time");
    if (Mode == TEXT("address") || Mode == TEXT("web") || Mode == TEXT("new"))
        return TEXT("Search or enter a web address");
    if (Mode == TEXT("webfind")) return TEXT("Find on this page");
    if (Mode == TEXT("link")) return TEXT("Save a website to your pockets");
    if (Mode == TEXT("note")) return TEXT("Write a note");
    if (Mode == TEXT("cell")) return TEXT("Edit cell");
    if (Mode == TEXT("locate")) return TEXT("Go to a cell, such as C4");
    if (Mode == TEXT("cellfind")) return TEXT("Find in this table");
    if (Mode == TEXT("import")) return TEXT("Copy a file from this path");
    if (Mode == TEXT("folder")) return TEXT("Link a work folder? Edits affect the original files.");
    if (Mode == TEXT("device-printer")) return TEXT("Printer address");
    if (Mode == TEXT("device-dashboard")) return TEXT("Dashboard URL");
    if (Mode == TEXT("device-address")) return TEXT("Home Assistant server");
    if (Mode == TEXT("device-token")) return TEXT("Home Assistant API token");
    if (Mode == TEXT("device-name")) return TEXT("Name your device");
    if (Mode == TEXT("layout")) return TEXT("Name this layout");
    if (Mode == TEXT("caption")) return TEXT("Desk key caption");
    if (Mode == TEXT("draft")) return TEXT("Desk key draft");
    if (Mode == TEXT("webset")) return TEXT("Desk key URLs (separate with spaces)");
    if (Mode == TEXT("addnote")) return TEXT("Board note");
    if (Mode == TEXT("projectname")) return TEXT("Rename project");
    if (Mode == TEXT("projectmodel")) return TEXT("Codex model");
    if (Mode == TEXT("projecteffort")) return TEXT("Reasoning effort");
    if (Mode == TEXT("patternname")) return TEXT("Name your pattern");
    if (Mode == TEXT("threadhex")) return TEXT("Thread colour (six hex digits)");
    if (Mode == TEXT("postcardcaption")) return TEXT("Postcard caption");
    if (Mode == TEXT("printname")) return TEXT("Name this print");
    if (Mode == TEXT("exportpath")) return TEXT("Export a copy to a new file");
    if (Mode == TEXT("traysearch")) return TEXT("Find a file on the island");
    if (Mode == TEXT("search") || Mode == TEXT("find")) return TEXT("Search Puffin Bay");
    if (Mode == TEXT("corner") || Mode == TEXT("project")) return TEXT("New work corner");
    if (Mode == TEXT("island")) return TEXT("Name your island");
    if (Mode == TEXT("rename")) return TEXT("Rename");
    if (Mode == TEXT("pip")) return TEXT("Ask Pip about this work corner");
    if (Mode == TEXT("answer")) return TEXT("Answer Pip's question");
    return Mode;
}

void FIsland::Ask(const FString& Mode, const FString& Initial)
{
    CancelEntry();
    if (Mode == TEXT("pip"))
    {
        if (!LoadChats()) return;
        if (PipTickets.Contains(Corner))
        {
            Open(TEXT("Pip"));
            return;
        }
        PipDraftCorner = Corner;
        PromptCanEdit = PipEditCorner == Corner;
    }
    if (Mode == TEXT("import") && Initial.IsEmpty() && !Testing)
    {
        List Paths;
        if (FilePicker(Native.Window, Paths))
        {
            if (Paths.Num() > 64)
                Toast(TEXT("Choose up to 64 files at once."));
            else if (!Paths.IsEmpty())
            {
                const FString Inbox = Str(Child(Projects, Corner), TEXT("inbox"));
                const bool UseInbox =
                    KindOf(Inbox) == TEXT("sorter") && Str(Item(Inbox), TEXT("holder")) != TEXT("bag");
                Task(TEXT("file_set"),
                     Json({{TEXT("paths"), Paths}, {TEXT("holder"), UseInbox ? Inbox : FString(TEXT("bag"))}}));
            }
            return;
        }
    }
    auto* Viewport = Owner->GetWorld()->GetGameViewport();
    if (!Viewport || !FSlateApplication::IsInitialized()) return;
    if (!App.IsEmpty()) AppResult(App, Command(App, TEXT("hide")));
    if (TrayBrowser)
    {
        AppResult(TEXT("web"), Command(TEXT("web"), TEXT("hide")));
        TraySize = FIntPoint::ZeroValue;
    }
    Prompt = Mode;
    const TWeakPtr<FIsland> Weak = Owner->Game;
    const auto Accept = [Weak]() {
        if (auto Self = Weak.Pin(); Self && Self->Entry)
        {
            Self->EntryValue = Self->Entry->GetText().ToString();
            Self->EntryResult = 1;
        }
        return FReply::Handled();
    };
    const auto Dismiss = [Weak]() {
        if (auto Self = Weak.Pin()) Self->EntryResult = -1;
        return FReply::Handled();
    };
    InputLayer =
        SNew(SBox)
            .HAlign(HAlign_Center)
            .VAlign(VAlign_Center)[SNew(SBox).WidthOverride(
                580.f)[SNew(SBorder)
                           .BorderImage(FCoreStyle::Get().GetBrush(TEXT("WhiteBrush")))
                           .BorderBackgroundColor(Dye(TEXT("173e40")))
                           .Padding(FMargin(26.f, 22.f))
                               [SNew(SVerticalBox) +
                                SVerticalBox::Slot().AutoHeight().Padding(0.f, 0.f, 0.f, 16.f)
                                    [SNew(STextBlock)
                                         .Text(FText::FromString(Mode == TEXT("pip")
                                                                     ? (PromptCanEdit
                                                                            ? TEXT("Pip can edit files in ")
                                                                            : TEXT("Ask Pip in read-only mode in ")) +
                                                                           Str(Child(Projects, Corner), TEXT("name"))
                                                                     : PromptTitle(Mode)))
                                         .AutoWrapText(true)
                                         .ColorAndOpacity(FLinearColor::White)
                                         .Font(FCoreStyle::GetDefaultFontStyle(TEXT("Bold"), 16))] +
                                SVerticalBox::Slot().AutoHeight()
                                    [SAssignNew(Entry, SEditableTextBox)
                                         .Text(FText::FromString(Initial))
                                         .IsPassword(Mode == TEXT("device-token"))
                                         .Font(FCoreStyle::GetDefaultFontStyle(TEXT("Regular"), 14))
                                         .SelectAllTextWhenFocused(true)
                                         .ClearKeyboardFocusOnCommit(false)
                                         .OnKeyDownHandler_Lambda([Dismiss](const FGeometry&, const FKeyEvent& Key) {
                                             return Key.GetKey() == EKeys::Escape ? Dismiss() : FReply::Unhandled();
                                         })
                                         .OnTextCommitted_Lambda([Weak](const FText& Text, ETextCommit::Type Reason) {
                                             if (auto Self = Weak.Pin(); Self && Reason == ETextCommit::OnEnter)
                                             {
                                                 Self->EntryValue = Text.ToString();
                                                 Self->EntryResult = 1;
                                             }
                                         })] +
                                SVerticalBox::Slot()
                                    .AutoHeight()
                                    .HAlign(HAlign_Right)
                                    .Padding(0.f, 16.f, 0.f, 0.f)
                                        [SNew(SHorizontalBox) +
                                         SHorizontalBox::Slot().AutoWidth().Padding(
                                             0.f, 0.f, 8.f, 0.f)[SNew(SButton)
                                                                     .Text(FText::FromString(TEXT("Cancel")))
                                                                     .ContentPadding(FMargin(14.f, 6.f))
                                                                     .OnClicked_Lambda(Dismiss)] +
                                         SHorizontalBox::Slot()
                                             .AutoWidth()[SNew(SButton)
                                                              .Text(FText::FromString(Mode == TEXT("pip") ? TEXT("Send")
                                                                                                          : TEXT("OK")))
                                                              .ContentPadding(FMargin(24.f, 6.f))
                                                              .OnClicked_Lambda(Accept)]]]]];
    Viewport->AddViewportWidgetContent(InputLayer.ToSharedRef(), 100);
    FSlateApplication::Get().SetKeyboardFocus(Entry, EFocusCause::SetDirectly);
}

void FIsland::CancelEntry()
{
    if (!InputLayer) return;
    if (auto* WorldPtr = Owner->GetWorld())
        if (auto* Viewport = WorldPtr->GetGameViewport())
            Viewport->RemoveViewportWidgetContent(InputLayer.ToSharedRef());
    Entry.Reset();
    InputLayer.Reset();
    EntryValue.Reset();
    Prompt.Reset();
    EntryResult = 0;
    if (FSlateApplication::IsInitialized()) FSlateApplication::Get().SetAllUserFocusToGameViewport();
    if (App == TEXT("web") && !Array(BrowserState, TEXT("tabs")).IsEmpty())
        AppResult(TEXT("web"), Command(TEXT("web"), TEXT("show"), {}, 0, AppRect()));
    else if (App == TEXT("web"))
        WebList(TEXT("home"));
    else if (App == TEXT("reader"))
        AppResult(TEXT("reader"), Command(TEXT("reader"), TEXT("open"), ReaderId, 0, AppRect()));
    else if (App == TEXT("editor"))
        StartApp(TEXT("editor"));
}

void FIsland::Submit(const FString& Text)
{
    const FString Mode = Prompt, Raw = Text, Value = Text.TrimStartAndEnd();
    CancelEntry();
    if (Mode == TEXT("appsearch"))
    {
        LauncherAction(TEXT("search:") + Value);
        return;
    }
    if (Mode == TEXT("cornersearch"))
    {
        CornerQuery = Value;
        Page = 0;
        return;
    }
    if (Mode == TEXT("cornernotes"))
    {
        if (!Child(Projects, CornerDetail)) return;
        Obj Next = Copy(Projects);
        Obj Project = Copy(Child(Next, CornerDetail));
        Project->SetStringField(TEXT("notes"), Value.Left(32768));
        Next->SetObjectField(CornerDetail, Project);
        if (!Command(TEXT("prefs"), TEXT("projects"), Write(Next))->HasField(TEXT("error"))) Projects = Next;
        return;
    }
    if (Mode.StartsWith(TEXT("device-")))
    {
        DeviceSubmit(Mode, Raw);
        return;
    }
    if (Mode == TEXT("printname") || Mode == TEXT("exportpath") || Mode == TEXT("traysearch"))
    {
        FilesAction(Mode, Value);
        return;
    }
    if (Mode == TEXT("cell"))
    {
        const List& RowsData = Array(Table, TEXT("rows"));
        if (!RowsData.IsValidIndex(EditRow)) return;
        const List& Cells = RowsData[EditRow]->AsArray();
        if (Cells.IsValidIndex(EditColumn) && Cells[EditColumn]->AsString() == Raw) return;
        PasteRows(Rows({Rows({Raw})}), EditRow, EditColumn);
    }
    else if (Mode == TEXT("locate") || Mode == TEXT("cellfind"))
        TableAction(Mode, Value);
    else if (Mode == TEXT("webfind"))
        AppResult(TEXT("web"), Command(TEXT("web"), TEXT("find"), Value));
    else if (Mode == TEXT("address") || Mode == TEXT("web") || Mode == TEXT("new"))
    {
        if (Value.IsEmpty()) return;
        if (App != TEXT("web"))
            StartApp(TEXT("web"), Value);
        else
        {
            WebMenu.Reset();
            const bool Create = Mode == TEXT("new") || Array(BrowserState, TEXT("tabs")).IsEmpty();
            AppResult(TEXT("web"), Command(TEXT("web"), Create ? TEXT("new") : TEXT("go"), Value, 0, AppRect()));
        }
    }
    else if (Mode == TEXT("link"))
    {
        if (!Value.StartsWith(TEXT("https://")) && !Value.StartsWith(TEXT("http://")))
        {
            Toast(TEXT("Enter a link beginning with https:// or http://."));
            return;
        }
        Obj Link = NewItem(TEXT("link"));
        Link->SetStringField(TEXT("url"), Value);
        Link->SetStringField(TEXT("name"), Value.Left(65));
        PutInPockets(Rows({Link}));
    }
    else if (Mode == TEXT("note"))
        Task(TEXT("import"), Json({{TEXT("name"), TEXT("Note.txt")}, {TEXT("text"), Raw}}));
    else if (Mode == TEXT("import") && !Value.IsEmpty())
        Task(TEXT("import"), Json({{TEXT("path"), Value.TrimQuotes()}}));
    else if (Mode == TEXT("pip"))
        SendPip(Raw);
    else if (Mode == TEXT("answer"))
        PipReply(Value);
    else if (Mode == TEXT("folder"))
        LinkDroppedFolder(Value);
    else
        GameplaySubmit(Mode, Value);
}
} // namespace Bay
