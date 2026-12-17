#pragma once
#include "Island.h"

namespace Bay
{
// The catalog and window picker live for this session only. A window's
// opaque token, never its visible caption or row number, selects a window.
struct FIsland::FLauncher
{
    enum class EPage
    {
        Apps,
        Windows,
        Browser,
        Defaults
    };
    EPage Mode = EPage::Apps, RootPage = EPage::Apps;
    FString Computer, Filter, Match, Opening;
    TArray<Obj> Apps, Windows, Browsers, Defaults, Visible;
    TMap<FString, FString> ByExecutable;
    TMap<FString, UTexture2D*> Pictures;
    TMap<FString, int> Counts;
    bool NewWindow = false, Scanning = false, Indexed = false;
    int Cursor = 0;
    double NextList = 0., NextCatalog = 0., NextIcon = 0.;
    FLauncher();
    void Refresh(FIsland& G, bool Force = false);
    void FilterRows(bool Reset = true);
    void Show(EPage Page, const FString& Program = {});
    void Move(int Delta);
    void Choose(FIsland& G, const FString& Program, bool AlwaysNew);
    void Connect(FIsland& G, const FString& Token);
    void Cancel(FIsland& G);
    void SetDefault(FIsland& G, const FString& Program);
    void Draw(FIsland& G, Painter& D);
    void LoadIcon(FIsland& G);
    int RowsPerPage() const { return Mode == EPage::Windows ? 7 : 16; }
    int Columns() const { return Mode == EPage::Windows ? 1 : Mode == EPage::Browser ? 3 : 4; }
    int Bound(const FIsland& G, const FString& Token) const;
    FString DisplayName(const FString& Id) const;
    FString Identity(const Obj& Data) const;
    FString CommandFor(const Obj& Data) const;
    static FString DefaultFor(const Obj& Data);
    static bool FindSlot(FIsland& G);
};
} // namespace Bay
