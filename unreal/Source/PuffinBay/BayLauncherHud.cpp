#include "BayLauncher.h"
#include "BayUI.h"
#include "Engine/Canvas.h"
#include "Engine/Texture2D.h"
#include "ImageUtils.h"
#include "Misc/Base64.h"

namespace Bay
{
void FIsland::FLauncher::LoadIcon(FIsland& G)
{
    if (G.Testing || G.Elapsed < NextIcon || Pictures.Num() >= 512) return;
    const int Begin = (Cursor / RowsPerPage()) * RowsPerPage();
    // Only upload visible icons. A slow shortcut scan never blocks a card.
    for (int I = Begin; I < FMath::Min(Begin + RowsPerPage(), Visible.Num()); ++I)
    {
        const FString Id = Mode == EPage::Windows ? Identity(Visible[I]) : Str(Visible[I], TEXT("id"));
        if (Id.IsEmpty() || Id == TEXT("none") || Id == TEXT("browser") || Id == TEXT("web") || Pictures.Contains(Id))
            continue;
        if (G.Wayland)
        {
            // Linux returns a small, normalized PNG in the catalog response.
            // Decode one visible icon per frame without another WSL round trip.
            const FString* Encoded = IconData.Find(Id);
            if (!Encoded) continue;
            TArray<uint8> Png;
            UTexture2D* Icon = FBase64::Decode(*Encoded, Png) ? FImageUtils::ImportBufferAsTexture2D(Png) : nullptr;
            if (Icon) G.Owner->Resources.Add(Icon);
            Pictures.Add(Id, Icon);
            return;
        }
        const Obj Result = G.Command(TEXT("desktop"), TEXT("catalog_icon"), Id);
        if (Flag(Result, TEXT("pending")))
        {
            NextIcon = G.Elapsed + .15;
            return;
        }
        TArray<uint8> Pixels;
        UTexture2D* Texture = nullptr;
        constexpr int Size = 48;
        if (FBase64::Decode(Str(Result, TEXT("pixels")), Pixels) && Pixels.Num() == Size * Size * 4)
        {
            Texture = UTexture2D::CreateTransient(Size, Size, PF_B8G8R8A8, NAME_None,
                                                  TConstArrayView64<uint8>(Pixels.GetData(), Pixels.Num()));
            if (Texture)
            {
                Texture->NeverStream = true;
                Texture->SRGB = true;
                Texture->UpdateResource();
                G.Owner->Resources.Add(Texture);
            }
        }
        if (Texture || !Scanning)
            Pictures.Add(Id, Texture);
        else
            NextIcon = G.Elapsed + .15;
        return;
    }
}

void FIsland::FLauncher::Draw(FIsland& G, Painter& D)
{
    using namespace Tone;
    const bool IsWindows = Mode == EPage::Windows;
    const bool Browser = Mode == EPage::Browser;
    const bool IsDefault = Mode == EPage::Defaults;
    const bool Picking = IsWindows || Mode == EPage::Apps;
    const bool Launching = G.LaunchSlot >= 0 || (G.Wayland && G.AwaitingDesk >= 0 && !Opening.IsEmpty());
    const bool LinuxApps = G.Wayland && Mode == EPage::Apps;
    const bool Choosing = IsWindows && !Match.IsEmpty();
    const bool Connected = G.BoundSlots.Contains(G.DeskSlot);
    // Fit smaller catalogs without moving the search box as the player types.
    const double Unused = !G.Wayland && Mode == EPage::Apps && !Apps.IsEmpty()
                              ? (4 - FMath::Clamp((Apps.Num() + 3) / 4, 2, 4)) * 105.
                              : 0.;
    const double Width = 894., HeightPx = Browser ? 415. : IsDefault ? 543. : 802. - Unused;
    const double Left = (D.W - Width) * .5, Top = (D.H - HeightPx) * .5;
    const double X = Left + 26., Y = Top + 23., Span = Width - 52.;
    D.Hit(0., 0., D.W, D.H, TEXT("launcher:close"));
    D.Hit(Left, Top, Width, HeightPx, TEXT("block"));
    D.Box(0., 0., D.W, D.H, FLinearColor(.012f, .03f, .04f, .37f));
    D.Shadow(Left, Top, Width, HeightPx, 32, 10);
    D.Box(Left, Top, Width, HeightPx, Paper, 32);
    D.Badge(G.LauncherVR ? TEXT("visor") : IsDefault ? TEXT("settings") : TEXT("desktop_browser"), X, Y, 53.);
    const FString Head = Browser     ? TEXT("Choose a browser")
                         : IsDefault ? TEXT("Computer shortcut")
                         : Choosing  ? DisplayName(Match)
                         : IsWindows ? TEXT("Open windows")
                                     : TEXT("All apps");
    D.Label(Head, X + 68, Y + 14, 29, Dark, false, 321);
    const FString Desk = Str(Child(G.Projects, G.LauncherOwner()), TEXT("name"), G.Title(Computer));
    const FString Subtitle = IsDefault      ? TEXT("Choose what opens when you use this computer")
                             : G.LauncherVR ? TEXT("Connect a screen to your visor")
                             : G.Wayland    ? Desk + TEXT("   /   Linux")
                             : Browser      ? TEXT("On your PC or in Puffin Bay")
                             : Choosing     ? TEXT("Choose a window or open a new one")
                                            : Desk + FString::Printf(TEXT("   /   Monitor %d"), G.DeskSlot + 1);
    D.Label(Subtitle, X + 68, Y + 42, 15, Soft, false, IsDefault ? 520. : 320., false);
    if (Launching)
    {
        D.Label(TEXT("Opening ") + Opening + TEXT("..."), X + 408, Y + 25, 17, Pine, false, 240);
        D.Key(TEXT("Cancel"), TEXT("launcher:cancel"), X + 659, Y + 4, 113, 42);
    }
    else if (Choosing)
        D.Key(TEXT("New window"), TEXT("launcher:new:") + Match, X + 611, Y + 4, 161, 42);
    else if (!IsDefault && !IsWindows)
    {
        D.Key(TEXT("Open or resume"), TEXT("launcher:reuse"), X + 400, Y + 4, 189, 42, !NewWindow);
        D.Key(TEXT("New window"), TEXT("launcher:fresh"), X + 598, Y + 4, 174, 42, NewWindow);
    }
    else if (IsWindows)
        D.Label(TEXT("Click a window to connect it"), X + 487, Y + 25, 16, Soft, false, 280, false);
    D.Round(TEXT("close"), TEXT("launcher:close"), X + Span - 44, Y + 3, 44);

    if (Picking)
    {
        D.Key(TEXT("All apps"), TEXT("launcher:apps"), X, Y + 73, 113, 45, !IsWindows);
        D.Key(TEXT("Windows"), TEXT("launcher:windows"), X + 122, Y + 73, 132, 45, IsWindows);
        const bool CanManage = G.KindOf(Computer) == TEXT("computer");
        const double SearchX = X + 271, SearchW = Span - 271 - (CanManage ? 109. : 55.);
        const bool Hot = D.Hit(SearchX, Y + 73, SearchW - (Filter.IsEmpty() ? 0 : 42), 45, TEXT("launcher:find"));
        D.Box(SearchX, Y + 73, SearchW, 45, Hot ? Mint : White, 16);
        D.Glyph(TEXT("find"), SearchX + 14, Y + 84, 23, Pine);
        D.Label(Filter.IsEmpty() ? IsWindows ? TEXT("Search windows") : TEXT("Search apps") : Filter, SearchX + 48,
                Y + 95, 17, Filter.IsEmpty() ? Soft : Ink, false, SearchW - 96, false);
        if (!Filter.IsEmpty())
            D.Round(TEXT("close"), TEXT("launcher:search:"), SearchX + SearchW - 37, Y + 79, 33, Fog);
        D.Round(TEXT("reload"), TEXT("launcher:refresh"), X + Span - (CanManage ? 98 : 44), Y + 73, 44, Mint);
        if (CanManage) D.Round(TEXT("pin"), TEXT("launcher:manage:") + Computer, X + Span - 44, Y + 73, 44, Mint);
    }
    const int Count = Visible.Num(), PerPage = RowsPerPage(), Sheet = Cursor / PerPage;
    const int LastSheet = FMath::Max(0, (Count - 1) / PerPage);
    const int Start = Sheet * PerPage;
    const double GridY = Y + (Picking ? 135. : 81.);
    auto Image = [&](const FString& Id, const FString& Art, double IX, double IY, double Size) {
        if (UTexture2D* Texture = Pictures.FindRef(Id))
            D.Canvas->K2_DrawTexture(Texture, Point(IX, IY) * D.Scale, Point(Size, Size) * D.Scale, Point(0, 0),
                                     Point(1, 1), FLinearColor::White, BLEND_Translucent);
        else
            D.Badge(Art, IX, IY, Size);
    };
    const FString SelectedDefault = IsDefault ? DefaultFor(G.Item(Computer), G.Wayland) : FString();
    for (int I = Start; I < FMath::Min(Start + PerPage, Count); ++I)
    {
        const Obj Data = Visible[I];
        const int Index = I - Start;
        const FString Id = IsWindows ? Identity(Data) : Str(Data, TEXT("id"));
        const int Cols = Browser ? FMath::Clamp(Count, 1, 3) : Columns();
        const double W = IsWindows ? Span : (Span - (Cols - 1) * 12.) / Cols;
        const double H = IsWindows ? 53. : Browser ? 145. : 95.;
        const double A = X + (Index % Cols) * (W + 12.), B = GridY + (Index / Cols) * (H + (IsWindows ? 7. : 10.));
        const bool Hot = D.Hit(A, B, W, H, TEXT("launcher:") + CommandFor(Data));
        const bool Active = I == Cursor;
        const bool Pinned = IsDefault && Id == SelectedDefault;
        if (Active || Hot) D.Box(A - 2, B - 2, W + 4, H + 4, Hot ? Tone::Sun : Teal, 19);
        D.Box(A, B, W, H, Hot ? Mint : Active ? Sea : White, 17);
        if (IsWindows)
        {
            const int Slot = Bound(G, Str(Data, TEXT("token")));
            Image(Id, G.LauncherBadge(Data), A + 12, B + 8, 37);
            FString Caption = Str(Data, TEXT("title")).Replace(TEXT("\n"), TEXT(" ")).Replace(TEXT("\r"), TEXT(" "));
            if (Caption.Len() > 66) Caption = Caption.Left(63) + TEXT("...");
            D.Label(Caption, A + 66, B + 16, 17, Ink, false, W - 250.);
            const FString ComputerId = Str(Data, TEXT("computer"));
            const FString Exe = G.Wayland ? DisplayName(Id) + TEXT("   /   ") +
                                                Str(Child(G.Projects, ComputerId), TEXT("name"), G.Title(ComputerId))
                                          : Str(Data, TEXT("exe"));
            const FString Detail = Flag(Data, TEXT("minimized"))
                                       ? Exe + TEXT("   /   Minimized")
                                       : Exe + FString::Printf(TEXT("   /   %d x %d"), int(Num(Data, TEXT("width"))),
                                                               int(Num(Data, TEXT("height"))));
            D.Label(Detail, A + 66, B + 37, 14, Soft, false, W - 250., false);
            D.Label(Slot >= 0 ? FString::Printf(TEXT("Monitor %d"), Slot + 1) : TEXT("Connect"), A + W - 100, B + 26,
                    16, Pine, true, 110);
            D.Glyph(Slot >= 0 ? TEXT("check") : TEXT("right"), A + W - 41, B + 16, 21, Pine);
        }
        else
        {
            const double Size = Browser ? 64. : 47.;
            Image(Id, Str(Data, TEXT("badge"), TEXT("devices")), A + (W - Size) * .5, B + (Browser ? 21. : 10.), Size);
            FString Label = Str(Data, TEXT("name"));
            if (Label.Len() > 27)
            {
                D.Tip(Label, A, B, W, H);
                Label = Label.Left(24) + TEXT("...");
            }
            D.Label(Label, A + W * .5, B + H - (Browser ? 31. : 20.), Browser ? 18 : 16, Ink, true, W - 18.);
            const int OpenCount = Counts.FindRef(Id);
            if (Pinned)
            {
                D.Box(A + W - 37, B + 9, 27, 27, Pine, 14);
                D.Glyph(TEXT("check"), A + W - 32, B + 14, 17, White);
            }
            else if (OpenCount && !IsDefault)
            {
                D.Box(A + W - 37, B + 9, 28, 24, Pine, 12);
                D.Label(FString::FromInt(OpenCount), A + W - 23, B + 21, 14, White, true, 24);
            }
        }
    }
    if (Count == 0)
    {
        const double EmptyY = GridY - Unused * .5;
        D.Badge(TEXT("find"), X + Span * .5 - 32, EmptyY + 132, 64);
        D.Label(Scanning && !IsWindows ? TEXT("Looking for installed apps...")
                : IsWindows            ? TEXT("No matching windows")
                                       : TEXT("No matching apps"),
                X + Span * .5, EmptyY + 224, 23, Dark, true);
        D.Label(Filter.IsEmpty() ? TEXT("Refresh to check again") : TEXT("Try a shorter search"), X + Span * .5,
                EmptyY + 258, 17, Soft, true, 440, false);
    }

    if (Picking)
    {
        const double Foot = Y + 565. - Unused;
        const FString Summary = FString::Printf(TEXT("%d %s"), Count,
                                                IsWindows ? (Count == 1 ? TEXT("window") : TEXT("windows"))
                                                          : (Count == 1 ? TEXT("app") : TEXT("apps")));
        D.Label(Summary, X + 3, Foot + 21, 17, Pine, false, 122);
        D.Label(IsWindows ? TEXT("Enter to connect   /   F5 to refresh")
                          : TEXT("Type to search   /   Shift + Enter for a new window"),
                X + 125, Foot + 21, 15, Soft, false, 453, false);
        D.Label(FString::Printf(TEXT("%d / %d"), Sheet + 1, LastSheet + 1), X + Span - 150, Foot + 21, 17, Ink, true,
                75);
        D.Round(TEXT("left"), Sheet > 0 ? TEXT("launcher:prev") : TEXT(""), X + Span - 93, Foot + 1, 40,
                Sheet > 0 ? Mint : Fog);
        D.Round(TEXT("right"), Sheet < LastSheet ? TEXT("launcher:next") : TEXT(""), X + Span - 40, Foot + 1, 40,
                Sheet < LastSheet ? Mint : Fog);
    }
    if (IsDefault)
    {
        D.Key(TEXT("Back to all apps"), TEXT("launcher:apps"), X, Y + 425, 195, 44);
        D.Label(TEXT("Current shortcut   /   ") + DisplayName(SelectedDefault), X + 216, Y + 447, 17, Soft, false, 611,
                false);
    }
    else
    {
        const double Row = Top + HeightPx - 132.;
        D.Box(X, Row - 12, Span, 2, Fog);
        if (LinuxApps)
        {
            const FString Preferred = BrowserFor(G, G.LauncherOwner());
            D.Label(TEXT("Open links on this computer with"), X + 2, Row + 25, 18, Dark, false, 440);
            for (int I = 0; I < Browsers.Num(); ++I)
            {
                const FString Id = Str(Browsers[I], TEXT("id"));
                D.Key(DisplayName(Id), TEXT("launcher:prefer:") + Id, X + Span - (Browsers.Num() - I) * 191 + 8,
                      Row + 4, 183, 42, Id == Preferred);
            }
            D.Label(NewWindow ? TEXT("Choose an app to open a separate window.")
                              : TEXT("Choose an app to open it or resume its last window on this computer."),
                    X + 3, Row + 83, 16, Soft, false, 634, false);
            if (!G.BoundSlots.IsEmpty())
                D.Key(TEXT("Workspace"), TEXT("launcher:workspace"), X + Span - 179, Row + 61, 179, 42);
            return;
        }
        D.Label(TEXT("Monitors"), X + 2, Row + 25, 18, Dark);
        for (int Slot = 0; Slot < 10; ++Slot)
        {
            const double SX = X + 113 + Slot * 54.;
            const bool Used = G.BoundSlots.Contains(Slot);
            D.Key(FString::FromInt(Slot + 1), FString::Printf(TEXT("launcher:slot:%d"), Slot), SX, Row + 4, 47, 42,
                  Slot == G.DeskSlot);
            if (Used) D.Box(SX + 17, Row + 39, 13, 4, Slot == G.DeskSlot ? Tone::Sun : Pine, 2);
        }
        D.Label(FString::Printf(TEXT("%d of 10 connected"), G.BoundSlots.Num()), X + Span - 90, Row + 25, 16, Soft,
                true, 180, false);
        if (Connected)
        {
            const auto* View = G.ScreenViews.Find(G.DeskSlot);
            const FString Caption = View ? Str(View->Info, TEXT("title"), TEXT("Connected")) : TEXT("Connected");
            D.Label(Caption.Left(36), X + 3, Row + 83, 16, Dark, false, 324);
            D.Key(TEXT("Resume"), TEXT("launcher:resume"), X + 337, Row + 61, G.Wayland ? 218 : 115, 42, true);
            if (!G.Wayland) D.Key(TEXT("On PC"), TEXT("launcher:pc"), X + 461, Row + 61, 94, 42);
            D.Key(TEXT("Visor"), TEXT("launcher:visor"), X + 564, Row + 61, 103, 42);
            D.Key(TEXT("Disconnect"), TEXT("launcher:disconnect"), X + 676, Row + 61, 166, 42);
        }
        else
        {
            D.Label(G.LauncherVR ? TEXT("Your next window will appear in the visor.")
                                 : TEXT("Connected windows stay open when you return to the island."),
                    X + 3, Row + 83, 16, Soft, false, 609, false);
            if (Browser)
                D.Key(TEXT("All apps"), TEXT("launcher:apps"), X + Span - 179, Row + 61, 179, 42);
            else if (G.BoundSlots.Num() > 0)
                D.Key(TEXT("Workspace"), TEXT("launcher:workspace"), X + Span - 179, Row + 61, 179, 42);
        }
    }
}

bool FIsland::DrawLauncher(UCanvas* Canvas)
{
    if (Panel != TEXT("Desktop") || Focused >= 0) return false;
    if (!Launcher) Launcher = MakeShared<FLauncher>(Wayland);
    if (!Launcher->Indexed) Launcher->Refresh(*this);
    Launcher->LoadIcon(*this);
    Painter D(*this, Canvas);
    Launcher->Draw(*this, D);
    return true;
}
} // namespace Bay
