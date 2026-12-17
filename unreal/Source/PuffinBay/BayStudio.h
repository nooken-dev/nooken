#pragma once

#include "Island.h"

namespace Bay
{
struct StudioState
{
    enum class Page
    {
        Cloth,
        Library,
        Photos,
        Crop,
        Collection,
        Press,
        Mixer
    };
    Page View = Page::Cloth;
    Obj Design, Library, Sample;
    TArray<Obj> Undo, Redo;
    FString Origin, Kind = TEXT("crest_rug"), Source, ImageKey, Caption, Date, Tool = TEXT("pencil");
    TArray<FString> Photos;
    bool MissingStamp[3] = {};
    List Designs;
    int Thread = 3, Finish = 0, PaletteIndex = 0, Sheet = 0, Method = 0, Stamp = 0, CardIndex = 0, LibraryTab = 0;
    bool MirrorX = false, MirrorY = false, Grid = true, Drawing = false, Panning = false, PrintCorner = true,
         Dirty = false;
    Point Crop = {.5, .5}, LastMouse = {0., 0.};
    double Zoom = 1.;
    FBox2D Bounds = FBox2D(ForceInit);
    FBox2D HueRibbon = FBox2D(ForceInit);
    FLinearColor Mixed = FLinearColor::White;
    int Adjust = 0;
    double LastThreadClick = -1.;
    FIntPoint Previous = {-1, -1}, Resolution = {0, 0};
    TArray64<uint8> SourcePixels;
    void Remember();
    void Paint(FIntPoint Cell, bool Line);
    void Fill(FIntPoint Cell);
    void Turn();
    void ChangeHistory(bool Forward);
    void ListDesigns(int Tab);
    void ListPhotos(FIsland& Game, bool CardsOnly);
    bool ReadPhoto(FIsland& Game, const FString& Key);
    void SamplePhoto();
    bool Persist(FIsland& Game, bool Archive);
    bool Print(FIsland& Game, bool Verify = false);
    void DrawPostcard(FIsland& Game, UCanvas* Canvas, Point OriginPx, double Scale, bool Interactive);
    bool PrintCard(FIsland& Game, bool Verify = false);
    static bool Valid(const Obj& Design);
    static Obj Starter(int Index);
    static bool PatternKind(const FString& Kind);
    static int DefaultDesign(const FString& Kind);
    static bool SavePixels(FIsland& Game, const TArray<FColor>& Pixels, FIntPoint Size, const FString& Directory,
                           const FString& Name, const Obj& Mark = nullptr, bool Verify = false);
};
} // namespace Bay
