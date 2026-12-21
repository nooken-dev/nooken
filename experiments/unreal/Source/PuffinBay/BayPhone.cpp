#include "BayUI.h"
#include "BayLauncher.h"

namespace Bay
{
using namespace Tone;
namespace
{
struct PhoneApp
{
    const TCHAR *Icon, *Caption, *Command;
};
constexpr PhoneApp HomeScreen[] = {{TEXT("work"), TEXT("Corners"), TEXT("Corners")},
                                   {TEXT("browser"), TEXT("Browser"), TEXT("app:web")},
                                   {TEXT("agent"), TEXT("Codex"), TEXT("Pip")},
                                   {TEXT("t3"), TEXT("T3 Code"), TEXT("launcher:open:t3")},
                                   {TEXT("desktop_browser"), TEXT("Web on PC"), TEXT("launcher:browser")},
                                   {TEXT("wechat"), TEXT("WeChat"), TEXT("launcher:open:wechat")},
                                   {TEXT("editor"), TEXT("Code"), TEXT("app:editor")},
                                   {TEXT("devices"), TEXT("Devices"), TEXT("Devices")},
                                   {TEXT("find"), TEXT("Locate"), TEXT("Find")},
                                   {TEXT("bag"), TEXT("Pockets"), TEXT("Pockets")},
                                   {TEXT("camera"), TEXT("Camera"), TEXT("Camera")},
                                   {TEXT("album"), TEXT("Album"), TEXT("Album")},
                                   {TEXT("build"), TEXT("Build"), TEXT("Build")},
                                   {TEXT("style"), TEXT("Outfits"), TEXT("Outfits")},
                                   {TEXT("settings"), TEXT("Settings"), TEXT("Settings")}};
PhoneApp PhoneTile(const FIsland& G, int Index)
{
    if (G.Wayland) switch (Index)
        {
        case 1:
            return {TEXT("browser"),
                    FIsland::FLauncher::BrowserFor(G, G.Corner) == TEXT("chrome") ? TEXT("Chrome") : TEXT("Firefox"),
                    TEXT("launcher:open:web")};
        case 2:
            return {TEXT("agent"), TEXT("Pip chat"), TEXT("Pip")};
        case 4:
            return {TEXT("work"), TEXT("OpenCode"), TEXT("launcher:open:opencode")};
        case 5:
            return {TEXT("desktop_browser"), TEXT("All apps"), TEXT("launcher:apps")};
        case 6:
            return {TEXT("mousepad"), TEXT("Mousepad"), TEXT("launcher:open:editor")};
        case 8:
            return {TEXT("find"), TEXT("Quick find"), TEXT("Find")};
        }
    return HomeScreen[Index];
}
} // namespace

void FIsland::DrawPhone(Painter& D)
{
    const double X = 86, Y = D.H * .5 - 420;
    D.Hit(0, 0, D.W, D.H, TEXT("close"));
    D.Box(0, 0, D.W, D.H, FLinearColor(.006f, .035f, .04f, .17f));
    D.Hit(X, Y, 454, 840, TEXT("block"));
    D.Shadow(X, Y, 454, 840, 65, 15);
    D.Box(X, Y, 454, 840, Dark, 65);
    D.Box(X + 5, Y + 5, 444, 830, Dye(TEXT("48ad96")), 59);
    D.Box(X + 13, Y + 13, 428, 814, Dye(TEXT("f9f5dc")), 52);
    D.Box(X + 173, Y + 14, 107, 30, Dark, 15);
    D.Box(X + 258, Y + 24, 11, 11, Dye(TEXT("58968f")), 6);
    D.Label(ClockText, X + 40, Y + 40, 19, Dark);
    D.Glyph(TEXT("wifi"), X + 357, Y + 29, 22, Dark);
    D.Glyph(TEXT("battery"), X + 388, Y + 27, 26, Dark);
    const bool Tasks = !PipTickets.IsEmpty() || !PipQuestions.IsEmpty();
    const bool Over = D.Hit(X + 40, Y + 64, 374, 84, TEXT("Corners"));
    D.Box(X + 40, Y + 64, 374, 84, Over ? Sea : Mint, 26);
    D.Icon(TEXT("otter"), 0, X + 53, Y + 76, 60);
    D.Label(Str(Child(Projects, Corner), TEXT("name")), X + 124, Y + 91, 21, Dark, false, Tasks ? 176 : 229);
    D.Label(Tasks ? PipQuestions.IsEmpty() ? TEXT("Pip is working") : TEXT("Pip needs your input")
                  : TEXT("Puffin Bay   ·   ") + DayText,
            X + 124, Y + 116, 15, Pine, false, Tasks ? 176 : 229, false);
    if (Tasks) D.Round(TEXT("agent"), TEXT("Pip"), X + 308, Y + 85, 41, Tone::Sun, Ink);
    D.Round(TEXT("right"), TEXT("Corners"), X + 360, Y + 85, 41, White);
    for (int I = 0; I < UE_ARRAY_COUNT(HomeScreen); ++I)
    {
        const auto Tile = PhoneTile(*this, I);
        const double CX = X + 100 + (I % 3) * 127, CY = Y + 191 + (I / 3) * 101;
        const bool Hot = D.Hit(CX - 59, CY - 43, 118, 101, Tile.Command);
        if (Hot) D.Box(CX - 56, CY - 40, 112, 98, Mint, 25);
        const double Edge = Hot ? 68 : 63;
        D.Badge(Tile.Icon, CX - Edge * .5, CY - Edge * .5, Edge);
        D.Label(Tile.Caption, CX, CY + 46, 17, Ink, true, 118);
    }
    const FString SongId = TrackName.IsEmpty() ? TEXT("sprout") : TrackName;
    const auto& TrackInfo = Array(Child(Meta, TEXT("tracks")), SongId);
    const bool RadioHot = D.Hit(X + 40, Y + 665, 320, 49, TEXT("Radio"));
    D.Box(X + 40, Y + 665, 320, 49, RadioHot ? Tone::Sun : Dye(TEXT("ffe6b6")), 18);
    if (InterfaceTiles.Contains(TEXT("art/") + SongId))
        D.Badge(TEXT("art/") + SongId, X + 46, Y + 671, 37);
    else
        D.Icon(TEXT("tuner"), 0, X + 46, Y + 671, 37);
    D.Label(TrackInfo.IsEmpty() ? TEXT("Cove Radio") : TrackInfo[0]->AsString(), X + 94, Y + 689, 17, Dark, false, 211);
    D.Glyph(TEXT("note"), X + 316, Y + 678, 22);
    D.Round(Flag(Settings, TEXT("paused")) || Num(Settings, TEXT("music"), .3) <= .0001 ? TEXT("play") : TEXT("pause"),
            TEXT("toggle:paused"), X + 367, Y + 666, 47, Pine, White);
    auto Tray = [&](double L, double Width, const FString& Label, const FString& Glyph, const FString& Cmd) {
        const bool Hot = D.Hit(X + L, Y + 724, Width, 51, Cmd);
        D.Box(X + L, Y + 724, Width, 51, Hot ? Tone::Sun : Fog, 19);
        D.Glyph(Glyph, X + L + 13, Y + 737, 24, Ink);
        D.Label(Label, X + L + Width * .5 + 17, Y + 749, 17, Ink, true, Width - 51);
    };
    Tray(40, 164, TEXT("Now playing"), TEXT("note"), TEXT("Playing"));
    Tray(216, 137, TEXT("Islands"), TEXT("location"), TEXT("Travel"));
    D.Round(TEXT("help"), TEXT("Guide"), X + 365, Y + 725, 49, Fog, Ink);
    const bool ExitHot = D.Hit(X + 40, Y + 780, 374, 35, TEXT("close"));
    D.Box(X + 166, Y + 796, 122, 7, ExitHot ? Teal : Dark, 4);
    auto Side = [&](int Offset, const FString& IconName, const FString& Cmd, const FString& Hint) {
        const double Top = Y + 38 + Offset;
        D.Shadow(565, Top, 52, 52, 26);
        D.Round(IconName, Cmd, 565, Top, 52, Paper, Ink);
        D.Tip(Hint, 565, Top, 52, 52);
    };
    Side(0, TEXT("close"), TEXT("close"), TEXT("Close phone    Tab"));
    Side(64, TEXT("grid"), TEXT("launcher:apps"), TEXT("All apps    F8"));
    Side(128, TEXT("split"), TEXT("launcher:windows"), TEXT("Manage running windows"));
    Side(192, TEXT("keyboard"), TEXT("Keypad"), TEXT("Desk keys    Alt + 0"));
}

bool FIsland::VerifyInterface()
{
    auto Check = [this](const FString& IconName) {
        if (!InterfaceAtlas || !InterfaceTiles.Contains(IconName))
        {
            Message = TEXT("Missing artwork ") + IconName;
            return false;
        }
        return true;
    };
    for (const auto& Tile : HomeScreen)
        if (!Check(Tile.Icon)) return false;
    for (const auto* IconName : {TEXT("phone"), TEXT("visor"), TEXT("watch"), TEXT("art/sprout"), TEXT("line/wifi"),
                                 TEXT("line/close"), TEXT("line/dwindle")})
        if (!Check(IconName)) return false;

    Action(TEXT("Phone"));
    Action(TEXT("Corners"));
    if (Panel != TEXT("Corners") || Navigation.IsEmpty() || Navigation.Last().Key != TEXT("Phone")) return false;
    Action(TEXT("back"));
    if (Panel != TEXT("Phone")) return false;
    Action(TEXT("close"));
    return Panel.IsEmpty() && Navigation.IsEmpty();
}
} // namespace Bay
