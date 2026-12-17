#include "Island.h"
#include "GameFramework/PlayerController.h"
#include "HAL/PlatformApplicationMisc.h"

namespace Bay
{
static FString CellText(const List& Data, int Row, int Column)
{
    if (!Data.IsValidIndex(Row)) return {};
    const List& Values = Data[Row]->AsArray();
    return Values.IsValidIndex(Column) ? Values[Column]->AsString() : FString();
}

static Obj GridSnapshot(const Obj& Sheet)
{
    return Json({{TEXT("rows"), Array(Sheet, TEXT("rows"))}, {TEXT("origins"), Array(Sheet, TEXT("origins"))}});
}

void FIsland::GridRows(const List& Data, const List& Origins, bool Record)
{
    int Width = 0;
    for (const Val& V : Data)
        Width = FMath::Max(Width, V->AsArray().Num());
    if (Width > 512 || Data.Num() > 50000 || int64(Width) * Data.Num() > 250000)
    {
        Toast(TEXT("A table supports 50,000 rows, 512 columns and 250,000 cells."));
        return;
    }
    if (Record)
    {
        auto& Past = SheetUndo.FindOrAdd(TableId);
        Past.Add(GridSnapshot(Table));
        if (Past.Num() > 24) Past.RemoveAt(0);
        SheetRedo.Remove(TableId);
    }
    TableWidth = Width;
    Table->SetArrayField(TEXT("rows"), Data);
    Table->SetArrayField(TEXT("origins"), Origins);
    Table->SetNumberField(TEXT("width"), Width);
    Table->SetNumberField(TEXT("serial"), ++TableSerial);
    Table->SetBoolField(TEXT("dirty"), true);
    EditRow = FMath::Clamp(EditRow, 0, FMath::Max(0, Data.Num() - 1));
    EditColumn = FMath::Clamp(EditColumn, 0, FMath::Max(0, Width - 1));
    Page = EditRow / 9;
    ColIndex = FMath::Clamp(ColIndex, FMath::Max(0, EditColumn - 2), EditColumn);
}

void FIsland::PasteRows(const List& Data, int Row, int Column)
{
    if (!Table || Data.IsEmpty() || Row < 0 || Column < 0 || Row >= 50000 || Column >= 512) return;
    List Updated = Array(Table, TEXT("rows")), Origins = Array(Table, TEXT("origins"));
    if (Row + Data.Num() > 50000)
    {
        Toast(TEXT("That paste would exceed 50,000 rows."));
        return;
    }
    while (Updated.Num() < Row + Data.Num())
    {
        Updated.Add(Field(Rows({TEXT("")})).Value);
        Origins.Add(Field(-1).Value);
    }
    for (int I = 0; I < Data.Num(); ++I)
    {
        const List& Source = Data[I]->AsArray();
        const int Needed = Column + Source.Num();
        if (Needed > 512 || int64(Needed) * Updated.Num() > 250000)
        {
            Toast(TEXT("That selection is too wide for this table."));
            return;
        }
        List Fields = Updated[Row + I]->AsArray();
        while (Fields.Num() < Needed)
            Fields.Add(Field(TEXT("")).Value);
        for (int J = 0; J < Source.Num(); ++J)
            Fields[Column + J] = Source[J];
        Updated[Row + I] = Field(Fields).Value;
    }
    EditRow = Row;
    EditColumn = Column;
    GridRows(Updated, Origins);
}

bool FIsland::TableAction(const FString& Name, const FString& Value)
{
    if (!Table || Selected != TableId) return false;
    const List& Data = Array(Table, TEXT("rows"));
    if (Data.IsEmpty() || TableWidth < 1) return false;
    if (Name == TEXT("row"))
        PasteRows(Rows({Rows({TEXT("")})}), Data.Num(), 0);
    else if (Name == TEXT("column"))
    {
        if (TableWidth >= 512 || int64(TableWidth + 1) * Data.Num() > 250000)
        {
            Toast(TEXT("This sheet has no room for another column."));
            return true;
        }
        List Updated;
        for (const auto& V : Data)
        {
            List Fields = V->AsArray();
            while (Fields.Num() <= TableWidth)
                Fields.Add(Field(TEXT("")).Value);
            Updated.Add(Field(Fields).Value);
        }
        EditColumn = TableWidth;
        GridRows(Updated, Array(Table, TEXT("origins")));
    }
    else if (Name == TEXT("header"))
        FirstHeader = !FirstHeader;
    else if (Name == TEXT("sort"))
    {
        const bool Asc = Value == TEXT("up");
        const int Skip = FirstHeader ? 1 : 0;
        struct CellOrder
        {
            FString Text;
            int Row;
            double Number;
            bool Numeric;
        };
        TArray<CellOrder> Sort;
        for (int I = Skip; I < Data.Num(); ++I)
        {
            const FString Label = CellText(Data, I, EditColumn).TrimStartAndEnd();
            Sort.Add({Label, I, FCString::Atod(*Label), Label.IsNumeric()});
        }
        Sort.StableSort([Asc](const CellOrder& A, const CellOrder& B) {
            if (A.Text.IsEmpty() != B.Text.IsEmpty()) return B.Text.IsEmpty();
            if (A.Numeric != B.Numeric) return A.Numeric;
            if (A.Numeric) return Asc ? A.Number < B.Number : A.Number > B.Number;
            const int C = A.Text.Compare(B.Text, ESearchCase::IgnoreCase);
            return Asc ? C < 0 : C > 0;
        });
        const List& Origins = Array(Table, TEXT("origins"));
        List Next = Data, Mapping = Origins;
        for (int I = 0; I < Sort.Num(); ++I)
        {
            Next[I + Skip] = Data[Sort[I].Row];
            Mapping[I + Skip] = Origins[Sort[I].Row];
        }
        GridRows(Next, Mapping);
    }
    else if (Name == TEXT("sheetundo") || Name == TEXT("sheetredo"))
    {
        const bool Forward = Name == TEXT("sheetredo");
        auto& From = (Forward ? SheetRedo : SheetUndo).FindOrAdd(TableId);
        auto& To = (Forward ? SheetUndo : SheetRedo).FindOrAdd(TableId);
        if (From.IsEmpty()) return true;
        To.Add(GridSnapshot(Table));
        const Obj Saved = From.Pop();
        GridRows(Array(Saved, TEXT("rows")), Array(Saved, TEXT("origins")), false);
    }
    else if (Name == TEXT("duplicate") || Name == TEXT("save"))
    {
        if (Name == TEXT("save") && !Flag(Table, TEXT("dirty")))
        {
            Toast(TEXT("Already saved."));
            return true;
        }
        Obj Params = Json({{TEXT("action"), Name},
                           {TEXT("asset"), Str(Table, TEXT("asset"))},
                           {TEXT("hash"), Str(Table, TEXT("hash"))},
                           {TEXT("rows"), Data},
                           {TEXT("style"), Child(Table, TEXT("style"))},
                           {TEXT("origins"), Array(Table, TEXT("origins"))},
                           {TEXT("serial"), Num(Table, TEXT("serial"))}});
        Task(TEXT("table"), Params);
    }
    else if (Name == TEXT("locate"))
    {
        int Column = 0, Letters = 0;
        while (Letters < Value.Len() && Letters < 3 && FChar::IsAlpha(Value[Letters]))
            Column = 26 * Column + FChar::ToUpper(Value[Letters++]) - TCHAR('A') + 1;
        const int Row = FCString::Atoi(*Value.Mid(Letters)) - 1;
        if (!Data.IsValidIndex(Row) || Column < 1 || Column > TableWidth)
        {
            Toast(TEXT("Choose a cell in this table."));
            return true;
        }
        EditColumn = Column - 1;
        EditRow = Row;
    }
    else if (Name == TEXT("cellfind"))
    {
        if (Value.IsEmpty()) return true;
        CellSearch = Value;
        const int Count = Data.Num() * TableWidth;
        const int Start = EditRow * TableWidth + EditColumn;
        for (int I = 1; I <= Count; ++I)
        {
            const int Offset = (Start + I) % Count;
            if (CellText(Data, Offset / TableWidth, Offset % TableWidth).Contains(Value))
            {
                EditRow = Offset / TableWidth;
                EditColumn = Offset % TableWidth;
                Page = EditRow / 9;
                ColIndex = FMath::Clamp(ColIndex, FMath::Max(0, EditColumn - 2), EditColumn);
                return true;
            }
        }
        Toast(TEXT("No matching cells."));
    }
    else
        return false;
    Page = EditRow / 9;
    ColIndex = FMath::Clamp(ColIndex, FMath::Max(0, EditColumn - 2), EditColumn);
    return true;
}

bool FIsland::WorkspaceInput()
{
    if (Panel != TEXT("Table") && Panel != TEXT("Media")) return false;
    auto Press = [this](FKey Key) { return PC->WasInputKeyJustPressed(Key); };
    if (Panel == TEXT("Media"))
    {
        if (Press(EKeys::SpaceBar)) return ScreenAction(TEXT("pause"), {});
        if (Press(EKeys::Left) || Press(EKeys::Right))
            return ScreenAction(Press(EKeys::Left) ? TEXT("rewind") : TEXT("forward"), {});
        if (Press(EKeys::Up) || Press(EKeys::Down))
            return ScreenAction(TEXT("volume"),
                                FString::SanitizeFloat(Num(Movie, TEXT("volume")) + (Press(EKeys::Up) ? 5. : -5.)));
        return false;
    }
    if (!Table || TableId != Selected || TableWidth < 1) return false;
    const List& Data = Array(Table, TEXT("rows"));
    if (Data.IsEmpty()) return false;
    const bool Ctrl = PC->IsInputKeyDown(EKeys::LeftControl) || PC->IsInputKeyDown(EKeys::RightControl);
    const bool Shift = PC->IsInputKeyDown(EKeys::LeftShift) || PC->IsInputKeyDown(EKeys::RightShift);
    if (Ctrl)
    {
        if (Press(EKeys::S)) return TableAction(Shift ? TEXT("duplicate") : TEXT("save"));
        if (Press(EKeys::Z) || Press(EKeys::Y))
            return TableAction(Shift || Press(EKeys::Y) ? TEXT("sheetredo") : TEXT("sheetundo"));
        if (Press(EKeys::G))
        {
            Ask(TEXT("locate"));
            return true;
        }
        if (Press(EKeys::F))
        {
            Ask(TEXT("cellfind"), CellSearch);
            return true;
        }
        if (Press(EKeys::V) && !Testing)
        {
            FString Block;
            FPlatformApplicationMisc::ClipboardPaste(Block);
            Task(TEXT("table"), Json({{TEXT("action"), TEXT("paste")},
                                      {TEXT("text"), Block},
                                      {TEXT("row"), EditRow},
                                      {TEXT("column"), EditColumn},
                                      {TEXT("asset"), Str(Table, TEXT("asset"))},
                                      {TEXT("serial"), Num(Table, TEXT("serial"))}}));
            return true;
        }
        if ((Press(EKeys::C) || Press(EKeys::X)) && !Testing)
        {
            FPlatformApplicationMisc::ClipboardCopy(*CellText(Data, EditRow, EditColumn));
            if (Press(EKeys::X)) PasteRows(Rows({Rows({TEXT("")})}), EditRow, EditColumn);
            return true;
        }
    }
    if (Press(EKeys::F3)) return TableAction(TEXT("cellfind"), CellSearch);
    if (Press(EKeys::Enter) || Press(EKeys::F2))
    {
        Ask(TEXT("cell"), CellText(Data, EditRow, EditColumn));
        return true;
    }
    if (Press(EKeys::Delete) || Press(EKeys::BackSpace))
    {
        PasteRows(Rows({Rows({TEXT("")})}), EditRow, EditColumn);
        return true;
    }
    if (Press(EKeys::Left) || (Press(EKeys::Tab) && Shift))
        --EditColumn;
    else if (Press(EKeys::Right) || Press(EKeys::Tab))
        ++EditColumn;
    else if (Press(EKeys::Up))
        --EditRow;
    else if (Press(EKeys::Down))
        ++EditRow;
    else if (Press(EKeys::PageUp))
        EditRow -= 9;
    else if (Press(EKeys::PageDown))
        EditRow += 9;
    else if (Press(EKeys::Home))
    {
        EditColumn = 0;
        if (Ctrl) EditRow = 0;
    }
    else if (Press(EKeys::End))
    {
        EditColumn = TableWidth - 1;
        if (Ctrl) EditRow = Data.Num() - 1;
    }
    else
        return false;
    EditColumn = FMath::Clamp(EditColumn, 0, TableWidth - 1);
    EditRow = FMath::Clamp(EditRow, 0, Data.Num() - 1);
    Page = EditRow / 9;
    ColIndex = FMath::Clamp(ColIndex, FMath::Max(0, EditColumn - 2), EditColumn);
    return true;
}
} // namespace Bay
