#include "BayStudio.h"
#include "BayMotifs.inl"
#include "IImageWrapper.h"
#include "IImageWrapperModule.h"
#include "ImageUtils.h"
#include "HAL/FileManager.h"
#include "Misc/FileHelper.h"
#include "Modules/ModuleManager.h"

namespace Bay
{
static constexpr TCHAR ThreadCodes[] = TEXT("0123456789abcdef");

bool StudioState::Valid(const Obj& Doc)
{
    if (!Doc || Doc->Values.Num() != 3) return false;
    auto Check = [](const FString& Hex, int Length) {
        if (Hex.Len() != Length) return false;
        for (TCHAR C : Hex)
            if (!FChar::IsHexDigit(C) || FChar::IsUpper(C)) return false;
        return true;
    };
    const auto Label = Str(Doc, TEXT("name"));
    return !Label.TrimStartAndEnd().IsEmpty() && Label.Len() <= 40 && Check(Str(Doc, TEXT("palette")), 96) &&
           Check(Str(Doc, TEXT("pixels")), 576);
}

bool StudioState::PatternKind(const FString& Type)
{
    return Type == TEXT("crest_rug") || Type == TEXT("garden_flag") || Type == TEXT("studio_sign");
}

int StudioState::DefaultDesign(const FString& Type)
{
    return Type == TEXT("garden_flag") ? 0 : Type == TEXT("studio_sign") ? 3 : 1;
}

Obj StudioState::Starter(int Index)
{
    const auto& Entry = Stitches::Starters[FMath::Clamp(Index, 0, int(UE_ARRAY_COUNT(Stitches::Starters)) - 1)];
    return Json({{TEXT("name"), Entry.Name},
                 {TEXT("palette"), Stitches::Palettes[Entry.Choice]},
                 {TEXT("pixels"), Entry.Pixels}});
}

void StudioState::Remember()
{
    Undo.Add(Copy(Design));
    if (Undo.Num() > 96) Undo.RemoveAt(0);
    Redo.Reset();
    Dirty = true;
}

void StudioState::ChangeHistory(bool Forward)
{
    auto& From = Forward ? Redo : Undo;
    auto& To = Forward ? Undo : Redo;
    if (From.IsEmpty()) return;
    To.Add(Copy(Design));
    Design = From.Pop();
    Drawing = false;
    Dirty = true;
}

void StudioState::Paint(FIntPoint Cell, bool Line)
{
    FString Pixels = Str(Design, TEXT("pixels"));
    if (Pixels.Len() != 576) return;
    const TCHAR Color = ThreadCodes[Tool == TEXT("erase") ? 0 : Thread];
    const FIntPoint A = Line && Previous.X >= 0 ? Previous : Cell;
    const FIntPoint Delta = Cell - A;
    const int Steps = FMath::Max3(FMath::Abs(Delta.X), FMath::Abs(Delta.Y), 1);
    for (int I = 0; I <= Steps; ++I)
    {
        const int X = A.X + FMath::RoundToInt32(Delta.X * double(I) / Steps);
        const int Y = A.Y + FMath::RoundToInt32(Delta.Y * double(I) / Steps);
        Pixels[X + 24 * Y] = Color;
        if (MirrorX) Pixels[23 - X + 24 * Y] = Color;
        if (MirrorY) Pixels[X + 24 * (23 - Y)] = Color;
        if (MirrorX && MirrorY) Pixels[23 - X + 24 * (23 - Y)] = Color;
    }
    Previous = Cell;
    Design->SetStringField(TEXT("pixels"), Pixels);
}

void StudioState::Fill(FIntPoint Cell)
{
    FString Pixels = Str(Design, TEXT("pixels"));
    if (Pixels.Len() != 576) return;
    const int AtCell = Cell.X + Cell.Y * 24;
    const TCHAR From = Pixels[AtCell], To = ThreadCodes[Thread];
    if (From == To) return;
    TArray<int> Stack{AtCell};
    if (MirrorX) Stack.Add(23 - Cell.X + 24 * Cell.Y);
    if (MirrorY) Stack.Add(Cell.X + 24 * (23 - Cell.Y));
    if (MirrorX && MirrorY) Stack.Add(23 - Cell.X + 24 * (23 - Cell.Y));
    while (Stack.Num())
    {
        int I = Stack.Pop(EAllowShrinking::No);
        if (Pixels[I] != From) continue;
        Pixels[I] = To;
        if (I >= 24) Stack.Add(I - 24);
        if (I < 552) Stack.Add(I + 24);
        if (I % 24 > 0) Stack.Add(I - 1);
        if (I % 24 < 23) Stack.Add(I + 1);
    }
    Design->SetStringField(TEXT("pixels"), Pixels);
}

void StudioState::Turn()
{
    Remember();
    const auto Before = Str(Design, TEXT("pixels"));
    FString Pixels = Before;
    for (int X = 0; X < 24; ++X)
        for (int Y = 0; Y < 24; ++Y)
            Pixels[23 - Y + 24 * X] = Before[X + 24 * Y];
    Design->SetStringField(TEXT("pixels"), Pixels);
}

void StudioState::ListDesigns(int Tab)
{
    View = Page::Library;
    Sheet = 0;
    LibraryTab = Tab;
    Designs.Reset();
    if (Tab == 0)
    {
        for (int I = 0; I < UE_ARRAY_COUNT(Stitches::Starters); ++I)
            Designs.Add(Field(Starter(I)).Value);
    }
    else
    {
        for (const auto& V : Array(Library, Tab == 1 ? TEXT("library") : TEXT("drafts")))
        {
            if (V->Type != EJson::Object) continue;
            auto O = Tab == 1 ? V->AsObject() : Child(V->AsObject(), TEXT("value"));
            if (Valid(O)) Designs.Add(Field(O).Value);
        }
    }
}

void StudioState::ListPhotos(FIsland& Game, bool CardsOnly)
{
    Sheet = 0;
    View = CardsOnly ? Page::Collection : Page::Photos;
    Photos.Reset();
    for (const auto& It : Game.Objects->Values)
    {
        auto O = It.Value->AsObject();
        if (Str(O, TEXT("kind")) != TEXT("photo") || Str(O, TEXT("asset")).IsEmpty()) continue;
        if (CardsOnly && Str(Child(O, TEXT("postcard")), TEXT("corner")) != Game.Corner) continue;
        Photos.Add(FString(It.Key));
    }
    Photos.Sort([&](const FString& A, const FString& B) {
        if (CardsOnly)
            return Num(Child(Game.Item(A), TEXT("postcard")), TEXT("at")) >
                   Num(Child(Game.Item(B), TEXT("postcard")), TEXT("at"));
        return Game.Title(A) < Game.Title(B);
    });
    CardIndex = 0;
}

bool StudioState::ReadPhoto(FIsland& Game, const FString& Key)
{
    const FString Asset = Str(Game.Item(Key), TEXT("asset"));
    if (Asset.IsEmpty() || FPaths::GetCleanFilename(Asset) != Asset || Asset.Contains(TEXT(".."))) return false;
    const FString Path = Game.Profile / TEXT("Objects") / Asset / TEXT("preview.png");
    if (!Game.Picture(Path)) return false;
    SourcePixels.Empty();
    if (Game.Panel == TEXT("Patterns"))
    {
        auto& Codec = FModuleManager::LoadModuleChecked<IImageWrapperModule>(TEXT("ImageWrapper"));
        auto Decoder = Codec.CreateImageWrapper(EImageFormat::PNG);
        TArray<uint8> Bytes;
        if (!Decoder || !FFileHelper::LoadFileToArray(Bytes, *Path) ||
            !Decoder->SetCompressed(Bytes.GetData(), Bytes.Num()))
            return false;
        if (Decoder->GetWidth() < 1 || Decoder->GetHeight() < 1 || Decoder->GetWidth() > 8192 ||
            Decoder->GetHeight() > 8192)
            return false;
        Resolution = {int(Decoder->GetWidth()), int(Decoder->GetHeight())};
        if (!Decoder->GetRaw(ERGBFormat::BGRA, 8, SourcePixels) ||
            SourcePixels.Num() != int64(Resolution.X) * Resolution.Y * 4)
            return false;
    }
    ImageKey = Key;
    Crop = Point(.5, .5);
    Zoom = 1.;
    Panning = false;
    if (Game.Panel == TEXT("Patterns"))
    {
        View = Page::Crop;
        SamplePhoto();
    }
    else
    {
        View = Page::Press;
        Caption = FPaths::GetBaseFilename(Game.Title(Key)).Left(60);
        Date = FDateTime::Now().ToString(TEXT("%d %b %Y")).ToUpper();
    }
    return true;
}

void StudioState::SamplePhoto()
{
    if (SourcePixels.IsEmpty()) return;
    const double Span = FMath::Min(Resolution.X, Resolution.Y) / Zoom;
    const Point Start = Point(Resolution.X - Span, Resolution.Y - Span) * Crop;
    FLinearColor Cells[576];
    for (int Y = 0; Y < 24; ++Y)
        for (int X = 0; X < 24; ++X)
        {
            FLinearColor Color = FLinearColor::Black;
            for (int I = 0; I < 4; ++I)
                for (int J = 0; J < 4; ++J)
                {
                    int Px = FMath::Clamp(int(Start.X + (X + (I + .5) * .25) * Span / 24.), 0, Resolution.X - 1);
                    int Py = FMath::Clamp(int(Start.Y + (Y + (J + .5) * .25) * Span / 24.), 0, Resolution.Y - 1);
                    const uint8* Data = SourcePixels.GetData() + 4 * (Px + Py * Resolution.X);
                    auto Texel = FLinearColor::FromSRGBColor(FColor(Data[2], Data[1], Data[0]));
                    Color += FMath::Lerp(FLinearColor(.98f, .93f, .81f), Texel, Data[3] / 255.f) * (1.f / 16.f);
                }
            Color.A = 1.f;
            Cells[X + Y * 24] = Color;
        }
    if (Method == 1)
        for (auto& C : Cells)
        {
            const float Grey = C.GetLuminance();
            C = ((C - FLinearColor(Grey, Grey, Grey)) * 1.45f + FLinearColor(Grey, Grey, Grey)) * 1.12f -
                FLinearColor(.025f, .025f, .025f, 0.f);
            C = C.GetClamped();
            C.A = 1.f;
        }
    FLinearColor Threads[16];
    auto Distance = [](const FLinearColor& A, const FLinearColor& B) {
        auto Offset = A - B;
        return Offset.R * Offset.R + Offset.G * Offset.G + Offset.B * Offset.B;
    };
    if (Method == 2)
    {
        const FString Palette = Str(Design, TEXT("palette"));
        for (int I = 0; I < 16; ++I)
            Threads[I] = Dye(Palette.Mid(I * 6, 6));
    }
    else
    {
        // Deterministic farthest-point seeds, followed by four Lloyd passes.
        Threads[0] = Cells[0];
        for (int I = 1; I < 16; ++I)
        {
            float Best = -1.;
            for (const auto& C : Cells)
            {
                float Min = 4.f;
                for (int J = 0; J < I; ++J)
                    Min = FMath::Min(Min, Distance(C, Threads[J]));
                if (Min > Best)
                {
                    Best = Min;
                    Threads[I] = C;
                }
            }
        }
    }
    FString Pixels = FString::ChrN(576, '0');
    for (int Pass = Method == 2 ? 4 : 0; Pass <= 4; ++Pass)
    {
        FLinearColor Sum[16] = {};
        for (auto& C : Sum)
            C = FLinearColor::Transparent;
        int Totals[16] = {};
        for (int I = 0; I < 576; ++I)
        {
            int Index = 0;
            float Best = 4.f;
            for (int J = 0; J < 16; ++J)
            {
                float D = Distance(Cells[I], Threads[J]);
                if (D < Best)
                {
                    Best = D;
                    Index = J;
                }
            }
            Sum[Index] += Cells[I];
            ++Totals[Index];
            Pixels[I] = ThreadCodes[Index];
        }
        if (Pass < 4)
            for (int I = 0; I < 16; ++I)
                if (Totals[I]) Threads[I] = Sum[I] * (1.f / Totals[I]);
    }
    FString Palette;
    for (const auto& C : Threads)
        Palette += C.ToFColor(true).ToHex().Left(6).ToLower();
    Sample = Json({{TEXT("name"), TEXT("Photo study")}, {TEXT("palette"), Palette}, {TEXT("pixels"), Pixels}});
}

bool StudioState::Persist(FIsland& Game, bool Archive)
{
    if (!Library || Library->HasField(TEXT("error")) || !Valid(Design)) return false;
    auto Next = Copy(Library);
    List Drafts = Array(Library, TEXT("drafts"));
    Drafts.RemoveAll(
        [&](const Val& V) { return V->Type == EJson::Object && Str(V->AsObject(), TEXT("source")) == Source; });
    Drafts.Insert(Field(Json({{TEXT("source"), Source},
                              {TEXT("kind"), Kind},
                              {TEXT("style"), Finish},
                              {TEXT("value"), Copy(Design)}}))
                      .Value,
                  0);
    if (Drafts.Num() > 12) Drafts.SetNum(12);
    Next->SetArrayField(TEXT("drafts"), Drafts);
    List DesignsToSave = Array(Library, TEXT("library"));
    if (Archive)
    {
        const auto Encoded = Write(Design);
        const bool Exists = DesignsToSave.ContainsByPredicate(
            [&](const Val& V) { return V->Type == EJson::Object && Write(V->AsObject()) == Encoded; });
        if (!Exists && DesignsToSave.Num() >= 64)
        {
            Game.Toast(TEXT("The pattern library holds 64 designs"));
            return false;
        }
        if (!Exists) DesignsToSave.Insert(Field(Copy(Design)).Value, 0);
    }
    Next->SetArrayField(TEXT("library"), DesignsToSave);
    if (Game.Command(TEXT("prefs"), TEXT("patterns"), Write(Next))->HasField(TEXT("error"))) return false;
    Library = Next;
    Dirty = false;
    return true;
}

bool StudioState::SavePixels(FIsland& Game, const TArray<FColor>& Pixels, FIntPoint Size, const FString& Directory,
                             const FString& Name, const Obj& Mark, bool Verify)
{
    if (Pixels.Num() != Size.X * Size.Y || (Verify && (!Game.Testing || !Game.Profile.Contains(TEXT("/Saved/QA/")))))
        return false;
    const auto Folder = Game.Profile / Directory;
    const FString Leaf = FPaths::MakeValidFileName(Name).Left(60);
    if (!IFileManager::Get().MakeDirectory(*Folder, true)) return false;
    FString File = Folder / (Leaf + TEXT(".png"));
    for (int N = 2; IFileManager::Get().FileExists(*File); ++N)
        File = Folder / (Leaf + FString::Printf(TEXT(" (%d).png"), N));
    TArray64<uint8> Compressed;
    FImageUtils::PNGCompressImageArray(Size.X, Size.Y, Pixels, Compressed);
    if (Compressed.IsEmpty() || !FFileHelper::SaveArrayToFile(Compressed, *File)) return false;
    if (Verify) return IFileManager::Get().FileSize(*File) > 0;
    Obj Params = Json({{TEXT("path"), File}, {TEXT("holder"), TEXT("bag")}});
    if (Mark) Params->SetObjectField(TEXT("postcard"), Mark);
    Game.Task(TEXT("import"), Params);
    return true;
}

bool StudioState::Print(FIsland& Game, bool Verify)
{
    if (!Valid(Design)) return false;
    const auto Palette = Str(Design, TEXT("palette")), Pixels = Str(Design, TEXT("pixels"));
    FColor Threads[16];
    for (int I = 0; I < 16; ++I)
        Threads[I] = FColor::FromHex(Palette.Mid(6 * I, 6));
    TArray<FColor> Raster;
    Raster.SetNumUninitialized(768 * 768);
    for (int Y = 0; Y < 768; ++Y)
        for (int X = 0; X < 768; ++X)
            Raster[X + 768 * Y] = Threads[FParse::HexDigit(Pixels[X / 32 + (Y / 32) * 24])];
    return SavePixels(Game, Raster, {768, 768}, TEXT("Patterns"), Str(Design, TEXT("name")), nullptr, Verify);
}
} // namespace Bay
