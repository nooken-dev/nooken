#include "BayUI.h"
#include "Components/AudioComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "GameFramework/PlayerController.h"
#include "HAL/PlatformProcess.h"
#include <array>

namespace Bay
{
namespace Options
{
using namespace Tone;

struct Hint
{
    const TCHAR *Key, *Description;
};
struct Chapter
{
    const TCHAR *Name, *Badge, *Icon, *Heading, *First, *Second, *Primary, *Action, *Secondary, *Also;
    Hint Keys[8];
};
// Keep the Godot guide's chapter order and routes. Each row describes an
// action that is available in the island, an app, or the desktop manager.
constexpr Chapter Guide[] = {{TEXT("Explore"),
                              TEXT("game"),
                              TEXT("house"),
                              TEXT("Make yourself at home"),
                              TEXT("Click on empty ground to walk there. Click a cottage door to go"),
                              TEXT("inside or leave."),
                              TEXT("Open phone"),
                              TEXT("Phone"),
                              TEXT("Find a prop"),
                              TEXT("Find"),
                              {{TEXT("WASD / arrows"), TEXT("Walk. Hold Shift to run.")},
                               {TEXT("Right drag"), TEXT("Turn and tilt the camera. Scroll to zoom.")},
                               {TEXT("Middle click"), TEXT("Reset your view. F11 switches full screen.")},
                               {TEXT("Click / E"), TEXT("Use a prop or talk to a neighbour.")},
                               {TEXT("Right click / F"), TEXT("Inspect an object and see its actions.")},
                               {TEXT("Tab"), TEXT("Open or put away your phone.")},
                               {TEXT("H"), TEXT("Check Puffin Watch for CPU, memory and disk space.")},
                               {TEXT("Esc"), TEXT("Go back, free your hands or open settings.")}}},
                             {TEXT("Files"),
                              TEXT("bag"),
                              TEXT("usb"),
                              TEXT("Pack a USB drive"),
                              TEXT("Bring a copy of a file onto the island. Put it on a shelf, in your"),
                              TEXT("pockets or on a USB drive."),
                              TEXT("Open pockets"),
                              TEXT("Pockets"),
                              TEXT("Bring in a file"),
                              TEXT("app:import"),
                              {{TEXT("Drop / Ctrl + O"), TEXT("Import a copy of a file.")},
                               {TEXT("I"), TEXT("Look in your pockets.")},
                               {TEXT("1 to 6"), TEXT("Choose an item from your quick slots.")},
                               {TEXT("Space"), TEXT("Inspect the item in your hands.")},
                               {TEXT("Drag"), TEXT("Move a small item to a new spot.")},
                               {TEXT("Ctrl + V"), TEXT("Paste a copied image onto the island.")},
                               {TEXT("Ctrl + F"), TEXT("Find a prop or file.")},
                               {TEXT("Ctrl + Z"), TEXT("Undo a move.")}}},
                             {TEXT("Build"),
                              TEXT("build"),
                              TEXT("door"),
                              TEXT("Shape a room"),
                              TEXT("Choose furniture, set it down, then try another finish. Select a"),
                              TEXT("group of decorations to move or save as a set."),
                              TEXT("Start building"),
                              TEXT("Build"),
                              TEXT("Open map"),
                              TEXT("Travel"),
                              {{TEXT("B"), TEXT("Open or close the build catalogue.")},
                               {TEXT("Click"), TEXT("Select an object or place the current item.")},
                               {TEXT("Shift + click"), TEXT("Select more than one object.")},
                               {TEXT("Right click"), TEXT("Put away the current tool.")},
                               {TEXT("X"), TEXT("Move the item you are pointing at.")},
                               {TEXT("Ctrl + D"), TEXT("Duplicate a selection.")},
                               {TEXT("Ctrl + S"), TEXT("Save a group for later.")},
                               {TEXT("Ctrl + Z / Y"), TEXT("Undo or redo a build action.")}}},
                             {TEXT("Work"),
                              TEXT("work"),
                              TEXT("computer"),
                              TEXT("Set up a work corner"),
                              TEXT("Give each project a corner for its files, tabs and desk keys."),
                              TEXT("Choose a computer to set a default desktop app."),
                              TEXT("Work corners"),
                              TEXT("Corners"),
                              TEXT("All apps"),
                              TEXT("launcher:apps"),
                              {{TEXT("M"), TEXT("See projects and assigned computers.")},
                               {TEXT("Ctrl + 1 to 6"), TEXT("Switch to an assigned corner.")},
                               {TEXT("Add Shift"), TEXT("Switch corners and resume the last task.")},
                               {TEXT("Ctrl + Space"), TEXT("Resume this corner.")},
                               {TEXT("Ctrl + L"), TEXT("Open or resume your browser.")},
                               {TEXT("Ctrl + K"), TEXT("Open your editor.")},
                               {TEXT("Ctrl + J"), TEXT("Start a Codex conversation.")},
                               {TEXT("Ctrl + T"), TEXT("Open T3 Code.")}}},
                             {TEXT("Media"),
                              TEXT("radio"),
                              TEXT("tv"),
                              TEXT("Play your collection"),
                              TEXT("Choose an island radio station or bring in a recording. Use a TV"),
                              TEXT("to play a video while you walk around."),
                              TEXT("View album"),
                              TEXT("Album"),
                              TEXT("Cove Radio"),
                              TEXT("Radio"),
                              {{TEXT("C"), TEXT("Take your camera out or capture a picture.")},
                               {TEXT("G"), TEXT("Show composition guides in the camera.")},
                               {TEXT("Drag"), TEXT("Turn the camera to frame a shot.")},
                               {TEXT("Wheel"), TEXT("Zoom the lens.")},
                               {TEXT("Album"), TEXT("See your snapshots and imported pictures.")},
                               {TEXT("Cove Radio"), TEXT("Change station or skip a song.")},
                               {TEXT("Settings"), TEXT("Adjust music independently from island effects.")},
                               {TEXT("Esc"), TEXT("Return to the island.")}}},
                             {TEXT("Travel"),
                              TEXT("home"),
                              TEXT("windmill"),
                              TEXT("Find a place to settle"),
                              TEXT("Visit your other islands and rooms from the map. Return to your"),
                              TEXT("work corner when you are ready."),
                              TEXT("Open map"),
                              TEXT("Travel"),
                              TEXT("Work corners"),
                              TEXT("Corners"),
                              {{TEXT("T"), TEXT("Open the travel map.")},
                               {TEXT("Home"), TEXT("Return to this area's starting point.")},
                               {TEXT("Click a door"), TEXT("Step inside or leave a cottage.")},
                               {TEXT("Right drag"), TEXT("Look around the island.")},
                               {TEXT("Shift"), TEXT("Run while walking.")},
                               {TEXT("M"), TEXT("Visit another project.")},
                               {TEXT("F1"), TEXT("Open this guide.")}}},
                             {TEXT("Patterns"),
                              TEXT("style"),
                              TEXT("shirt"),
                              TEXT("Design a pattern"),
                              TEXT("Paint a tile in Pattern Studio or start from a picture. Save it"),
                              TEXT("to try on clothes and decorations."),
                              TEXT("Pattern Studio"),
                              TEXT("studio:open"),
                              TEXT("View album"),
                              TEXT("Album"),
                              {{TEXT("Outfits"), TEXT("Choose a style, hair and a hat.")},
                               {TEXT("Design a pattern"), TEXT("Start a new design.")},
                               {TEXT("Ctrl + V"), TEXT("Paste a copied picture on the island.")},
                               {TEXT("Album"), TEXT("Choose a picture for a design.")},
                               {TEXT("V"), TEXT("Put on or remove the headset.")},
                               {TEXT("H"), TEXT("Open your watch.")}}},
                             {TEXT("Saves"),
                              TEXT("settings"),
                              TEXT("case"),
                              TEXT("Keep a private copy"),
                              TEXT("Puffin Bay saves changes on this computer. Close the game before"),
                              TEXT("copying its save folder to a private backup."),
                              TEXT("Backups"),
                              TEXT("Backups"),
                              TEXT("Settings"),
                              TEXT("Settings"),
                              {{TEXT("Settings"), TEXT("Changes save automatically on this PC.")},
                               {TEXT("Save folder"), TEXT("Keep your island and project data together.")},
                               {TEXT("Linked projects"), TEXT("Back up external project folders separately.")},
                               {TEXT("Quit game"), TEXT("Finish editing and quit before copying files.")},
                               {TEXT("F9"), TEXT("Show the frame rate and resource use.")},
                               {TEXT("F11"), TEXT("Switch full screen on or off.")}}},
                             {TEXT("Browser"),
                              TEXT("browser"),
                              TEXT("link"),
                              TEXT("Keep a page beside you"),
                              TEXT("Use the island browser for saved tabs or choose Chrome or Edge"),
                              TEXT("to bring a PC window into your workspace."),
                              TEXT("Open browser"),
                              TEXT("app:web"),
                              TEXT("PC browser"),
                              TEXT("launcher:browser"),
                              {{TEXT("Ctrl + L"), TEXT("Focus the address bar from the island.")},
                               {TEXT("Tabs"), TEXT("Open another page or switch tabs.")},
                               {TEXT("Menu"), TEXT("Browse history, downloads and favourites.")},
                               {TEXT("Work corners"), TEXT("Keep tab sessions with each project.")},
                               {TEXT("PC browser"), TEXT("Choose a running browser or open a new window.")},
                               {TEXT("Esc"), TEXT("Return to the previous screen.")}}},
                             {TEXT("Web tools"),
                              TEXT("find"),
                              TEXT("shelf"),
                              TEXT("Bookmarks and file sharing"),
                              TEXT("Use the browser menu to find previous pages and downloads."),
                              TEXT("The file tray lets you choose island files for the web."),
                              TEXT("File tray"),
                              TEXT("guideweb:tray"),
                              TEXT("Downloads"),
                              TEXT("guideweb:downloads"),
                              {{TEXT("Favourites"), TEXT("Keep links close by.")},
                               {TEXT("History"), TEXT("Find a recently visited address.")},
                               {TEXT("Downloads"), TEXT("See the files you brought in from the web.")},
                               {TEXT("Island file tray"), TEXT("Choose a file from your pockets.")},
                               {TEXT("Reopen tab"), TEXT("Recover a tab you closed.")},
                               {TEXT("Search engine"), TEXT("Choose which provider handles your searches.")}}},
                             {TEXT("Workbench"),
                              TEXT("editor"),
                              TEXT("keyboard"),
                              TEXT("Read and edit side by side"),
                              TEXT("Open the current project's files in Workbench. Keep native tools"),
                              TEXT("beside each other on the desktop."),
                              TEXT("Workbench"),
                              TEXT("app:editor"),
                              TEXT("All apps"),
                              TEXT("launcher:apps"),
                              {{TEXT("Ctrl + K"), TEXT("Open Workbench from the island.")},
                               {TEXT("Ctrl + S"), TEXT("Save the current file in the editor.")},
                               {TEXT("Ctrl + F"), TEXT("Find text in the editor.")},
                               {TEXT("Work corners"), TEXT("Change the project folder.")},
                               {TEXT("Ctrl + T"), TEXT("Launch T3 Code from the island.")},
                               {TEXT("F8"), TEXT("Open the app library from the island.")}}},
                             {TEXT("Transfers"),
                              TEXT("work"),
                              TEXT("nas"),
                              TEXT("Copy between desk and disk"),
                              TEXT("Drop files into Puffin Bay or use the import action. Check the"),
                              TEXT("destination before saving a copy outside your island."),
                              TEXT("Bring in a file"),
                              TEXT("app:import"),
                              TEXT("Work corners"),
                              TEXT("Corners"),
                              {{TEXT("Ctrl + O"), TEXT("Import a file.")},
                               {TEXT("Ctrl + V"), TEXT("Import an image from the clipboard.")},
                               {TEXT("I"), TEXT("Check the contents of your pockets.")},
                               {TEXT("USB drive"), TEXT("Move island files from one computer to another.")},
                               {TEXT("M"), TEXT("Choose a project for your work.")},
                               {TEXT("Ctrl + K"), TEXT("Open the editor.")}}},
                             {TEXT("Desk keys"),
                              TEXT("keyboard"),
                              TEXT("keypad"),
                              TEXT("Give a key a job"),
                              TEXT("Each work corner has nine shortcuts. Choose a key to change its"),
                              TEXT("action and keep the tools you use most close by."),
                              TEXT("Open desk keys"),
                              TEXT("Keypad"),
                              TEXT("Work corners"),
                              TEXT("Corners"),
                              {{TEXT("Alt + 0"), TEXT("Open the desk keypad.")},
                               {TEXT("Alt + 1 to 9"), TEXT("Use an assigned action.")},
                               {TEXT("Edit keys"), TEXT("Choose a key to change its action.")},
                               {TEXT("M"), TEXT("Choose the corner whose keys you want to edit.")},
                               {TEXT("Ctrl + Space"), TEXT("Resume your last task in this corner.")}}},
                             {TEXT("Codex"),
                              TEXT("agent"),
                              TEXT("otter"),
                              TEXT("Review before you send"),
                              TEXT("Open a chat for the current project. Review the task and any"),
                              TEXT("questions from Pip before continuing."),
                              TEXT("Open Codex"),
                              TEXT("Pip"),
                              TEXT("Work corners"),
                              TEXT("Corners"),
                              {{TEXT("Ctrl + J"), TEXT("Open Codex from the island.")},
                               {TEXT("New chat"), TEXT("Start a separate conversation.")},
                               {TEXT("Pip"), TEXT("Check the status of work in progress.")},
                               {TEXT("Ctrl + K"), TEXT("Open the editor.")},
                               {TEXT("Ctrl + T"), TEXT("Open T3 Code from the island.")}}},
                             {TEXT("Pinboard"),
                              TEXT("album"),
                              TEXT("board"),
                              TEXT("Gather your references"),
                              TEXT("Keep references and notes together on a project board. Switch"),
                              TEXT("corners to see the board for a different project."),
                              TEXT("Pinboard"),
                              TEXT("Board"),
                              TEXT("Open browser"),
                              TEXT("app:web"),
                              {{TEXT("M"), TEXT("Choose a project.")},
                               {TEXT("Board"), TEXT("Review this corner's notes and links.")},
                               {TEXT("Reference"), TEXT("Attach an item from your hands.")},
                               {TEXT("Open browser"), TEXT("Look up a page to keep with your work.")},
                               {TEXT("Ctrl + F"), TEXT("Find a reference on the island.")}}},
                             {TEXT("Workshop"),
                              TEXT("devices"),
                              TEXT("printer"),
                              TEXT("Build a workshop"),
                              TEXT("Arrange devices on the island. Bring in a file to work on and"),
                              TEXT("keep the finished result in your pockets."),
                              TEXT("Devices"),
                              TEXT("Devices"),
                              TEXT("Start building"),
                              TEXT("Build"),
                              {{TEXT("B"), TEXT("Choose a device to place.")},
                               {TEXT("Click / E"), TEXT("Use the device you are facing.")},
                               {TEXT("Right click / F"), TEXT("See the device's actions.")},
                               {TEXT("Ctrl + O"), TEXT("Bring in a file.")},
                               {TEXT("I"), TEXT("Look in your pockets for finished work.")}}},
                             {TEXT("PC apps"),
                              TEXT("desktop_browser"),
                              TEXT("computer"),
                              TEXT("Bring a window to your desk"),
                              TEXT("Choose All apps to launch an installed program. Select a specific"),
                              TEXT("window to connect an app that is already running."),
                              TEXT("All apps"),
                              TEXT("launcher:apps"),
                              TEXT("Windows"),
                              TEXT("launcher:windows"),
                              {{TEXT("F8"), TEXT("Open All apps on the island or Windows at your desk.")},
                               {TEXT("Type"), TEXT("Filter the list by app or window title.")},
                               {TEXT("Enter"), TEXT("Open the selected app or connect its window.")},
                               {TEXT("Shift + Enter"), TEXT("Request a new app window.")},
                               {TEXT("F5"), TEXT("Refresh the list of apps and windows.")},
                               {TEXT("Ctrl + T"), TEXT("Open T3 Code from the island.")},
                               {TEXT("V"), TEXT("Wear the visor to arrange screens around you.")},
                               {TEXT("Disconnect"), TEXT("Leave the app running on your PC.")}}},
                             {TEXT("Windows"),
                              TEXT("split"),
                              TEXT("computer"),
                              TEXT("Manage your desktop"),
                              TEXT("Hold Ctrl and left Alt for these shortcuts. Drag a title bar to"),
                              TEXT("move a window or drag its edges to resize it."),
                              TEXT("All apps"),
                              TEXT("launcher:apps"),
                              TEXT("Windows"),
                              TEXT("launcher:windows"),
                              {{TEXT("L / J"), TEXT("Cycle layouts or flip the split.")},
                               {TEXT("T / F"), TEXT("Toggle floating or frameless full screen.")},
                               {TEXT("M / W"), TEXT("Minimise or disconnect a window.")},
                               {TEXT("Arrows"), TEXT("Select a pane. Add Shift to swap panes.")},
                               {TEXT("1 to 0"), TEXT("Switch workspaces. Add Shift to send a pane.")},
                               {TEXT("+ / -"), TEXT("Adjust the split. Add Shift to change height.")},
                               {TEXT("A / Enter"), TEXT("Open All apps. Esc returns to the island.")},
                               {TEXT("P / slash"), TEXT("Pause the island or show all desktop shortcuts.")}}}};

// Keep page numbers stable when a player switches desktop backends.
const Chapter& GuideTopic(bool Wayland, int Page)
{
    static const auto LinuxGuide = [] {
        auto Topics = std::to_array(Guide);
        for (auto& Topic : Topics)
        {
            const FString Name = Topic.Name;
            if (Name == TEXT("Browser"))
            {
                Topic.First = TEXT("Choose a browser in All apps. Each computer remembers");
                Topic.Second = TEXT("which browser to use for links and desk keys.");
                Topic.Secondary = TEXT("Choose browser");
                Topic.Keys[0] = {TEXT("Ctrl + L"), TEXT("Open your preferred browser from the island.")};
                Topic.Keys[4] = {TEXT("New window"), TEXT("Open a separate browser profile.")};
            }
            else if (Name == TEXT("Web tools"))
            {
                Topic.Second = TEXT("Open Files to browse your Linux home folder.");
                Topic.Primary = TEXT("Open browser");
                Topic.Action = TEXT("app:web");
                Topic.Secondary = TEXT("All apps");
                Topic.Also = TEXT("launcher:apps");
                Topic.Keys[3] = {TEXT("Ctrl + J"), TEXT("Show downloads in the active browser.")};
            }
            else if (Name == TEXT("Workbench"))
            {
                Topic.Name = Topic.Primary = TEXT("Mousepad");
                Topic.First = TEXT("Open a document in Mousepad and keep your terminal");
                Topic.Second = TEXT("or browser beside it on the same desktop.");
                Topic.Keys[0] = {TEXT("Ctrl + K"), TEXT("Open Mousepad from the island.")};
                Topic.Keys[3] = {TEXT("Ctrl + O"), TEXT("Choose a document in Mousepad.")};
            }
            else if (Name == TEXT("PC apps"))
            {
                Topic.Name = TEXT("Linux apps");
                Topic.First = TEXT("Open a Linux app on your desk. Select Windows to find");
                Topic.Second = TEXT("an app you left running in this session.");
                Topic.Keys[7] = {TEXT("Disconnect"), TEXT("Keep an app running in the Windows list.")};
            }
            else if (Name == TEXT("Windows"))
            {
                Topic.Keys[2] = {TEXT("M / W"), TEXT("Minimize a window or ask the app to close.")};
                Topic.Keys[6] = {TEXT("A / Enter"), TEXT("Open All apps or launch a terminal.")};
            }
        }
        return Topics;
    }();
    return Wayland ? LinuxGuide[Page] : Guide[Page];
}

struct PanelArt
{
    FIsland& G;
    Painter& D;
    double X, Y, W, H;
    PanelArt(FIsland& Game, Painter& PainterRef, double Width, double Height, const FString& Label,
             const FString& Subtitle, const FString& Badge)
        : G(Game), D(PainterRef), X((D.W - Width) * .5), Y((D.H - Height) * .5), W(Width), H(Height)
    {
        D.Hit(0, 0, D.W, D.H, TEXT("close"));
        D.Hit(X, Y, W, H, TEXT("block"));
        D.Box(0, 0, D.W, D.H, FLinearColor(.015f, .034f, .027f, .29f));
        D.Shadow(X, Y, W, H, 35, 12);
        D.Box(X, Y, W, H, Paper, 35);
        double L = X + 25;
        if (!G.Navigation.IsEmpty())
        {
            D.Round(TEXT("back"), TEXT("back"), L, Y + 31, 42);
            L += 55;
        }
        if (Badge == TEXT("guide") && G.Icons.Contains(TEXT("puffin")))
            D.Icon(TEXT("puffin"), 0, L, Y + 21, 62);
        else
            D.Badge(Badge == TEXT("guide") ? TEXT("game") : Badge, L, Y + 26, 54);
        L += Badge == TEXT("guide") ? 75. : 68.;
        D.Label(Label, L, Y + 41, 31, Ink, false, W - 240);
        D.Label(Subtitle, L, Y + 72, 17, Soft, false, W - 240);
        D.Round(TEXT("close"), TEXT("close"), X + W - 68, Y + 31, 43, Fog, Ink);
    }

    void Control(const FString& Label, const FString& Cmd, const FString& Symbol, double A, double B, double Width,
                 FLinearColor Bg = Fog, double Height = 46, double Size = 18)
    {
        const bool Hot = D.Hit(A, B, Width, Height, Cmd);
        const FLinearColor Fg = Hot ? Ink : Bg == Pine ? White : Bg == Mint ? Pine : Ink;
        D.Box(A, B, Width, Height, Hot ? Tone::Sun : Bg, 17);
        if (Symbol == TEXT("style"))
            D.Badge(Symbol, A + 16, B + Height * .5 - 12, 24);
        else if (!Symbol.IsEmpty())
            D.Glyph(Symbol, A + 13, B + Height * .5 - 12, 24, Fg);
        D.Label(Label, A + Width * .5 + (Symbol.IsEmpty() ? 0. : 14.), B + Height * .5, Size, Fg, true,
                Width - (Symbol.IsEmpty() ? 13. : 50.));
    }

    void Heading(const FString& Title, const FString& Glyph, double A, double B)
    {
        D.Glyph(Glyph, A, B - 12, 24);
        D.Label(Title, A + 35, B, 21, Dark);
    }

    void Switch(const FString& Label, const FString& Command, bool Enabled, double A, double B, double Width,
                const FString& Tip = {})
    {
        const bool Hot = D.Hit(A, B - 20, Width, 40, Command);
        if (!Tip.IsEmpty()) D.Tip(Tip, A, B - 20, Width, 40);
        D.Label(Label, A, B, 18, Ink, false, Width - 105.);
        const double Left = A + Width - 90.;
        D.Box(Left, B - 19, 90, 38, Hot ? Tone::Sun : Enabled ? Mint : Fog, 19);
        D.Glyph(Enabled ? TEXT("check") : TEXT("minus"), Left + 13, B - 9, 18, Enabled ? Pine : Soft);
        D.Label(Enabled ? TEXT("On") : TEXT("Off"), Left + 59, B, 17, Pine, true);
    }

    void Level(const FString& Key, const FString& Title, double Fallback, double A, double B, double Width)
    {
        const double Gain = FMath::Clamp(Num(G.Settings, Key, Fallback), 0., 1.);
        D.Label(Title, A, B, 18, Ink, false, Width - 66.);
        D.Label(FString::Printf(TEXT("%d%%"), int(FMath::RoundToInt(Gain * 100.))), A + Width - 22, B, 17, Pine, true,
                48);
        const double Pos = A + 12 + (Width - 24) * Gain;
        const bool Hot = D.Hit(A, B + 17, Width, 34, TEXT("gain:") + Key);
        D.Box(A, B + 30, Width, 8, Dye(TEXT("d2dad5")), 4);
        D.Box(A, B + 30, Pos - A, 8, Teal, 4);
        D.Box(Pos - 12, B + 22, 24, 24, Hot || G.AdjustingVolume == Key ? Teal : Pine, 12);
        D.Box(Pos - 8, B + 26, 16, 16, White, 8);
    }

    void Choices(const FString& Action, const FString& Current, double A, double B,
                 std::initializer_list<FString> Labels)
    {
        const double Cell = 443. / Labels.size();
        int Index = 0;
        for (const auto& Label : Labels)
        {
            const double Left = A + Cell * Index;
            const FString Value = Action == TEXT("quality") ? FString::FromInt(Index) : Label;
            const bool Selected = Current == Value;
            const bool Hot = D.Hit(Left, B, Cell - 5, 43, Action + TEXT(":") + Value);
            D.Box(Left, B, Cell - 5, 43, Hot ? Tone::Sun : Selected ? Pine : Fog, 16);
            D.Label(Label, Left + (Cell - 5) * .5, B + 21.5, 18, Selected && !Hot ? White : Ink, true, Cell - 12);
            ++Index;
        }
    }

    void Preferences()
    {
        const double A = X + 43, B = X + 531;
        D.Box(X + 25, Y + 99, 474, 511, White, 24);
        D.Box(X + 513, Y + 99, 406, 511, White, 24);
        Heading(TEXT("Island light"), TEXT("sun"), A, Y + 130);
        Choices(TEXT("light"), G.Light, A, Y + 158, {TEXT("Day"), TEXT("Sunset"), TEXT("Night"), TEXT("Local time")});
        Heading(TEXT("Weather"), TEXT("cloud"), A, Y + 228);
        Choices(TEXT("weather"), G.Weather, A, Y + 256, {TEXT("Clear"), TEXT("Rain"), TEXT("Snow")});
        Heading(TEXT("Graphics"), TEXT("spark"), A, Y + 326);
        Choices(TEXT("quality"), FString::FromInt(G.Quality), A, Y + 354,
                {TEXT("Light"), TEXT("Balanced"), TEXT("High"), TEXT("Ultra")});
        constexpr const TCHAR* Detail[] = {
            TEXT("Shorter shadows and full-resolution menus"), TEXT("Soft shadows and 2x anti-aliasing"),
            TEXT("Soft shadows and 4x anti-aliasing"), TEXT("Detailed shadows and 8x anti-aliasing")};
        const FString CurrentDetail = G.SamplesForQuality() == (1 << G.Quality) ? Detail[FMath::Clamp(G.Quality, 0, 3)]
                                      : G.Quality == 3 ? TEXT("Detailed shadows and 4x anti-aliasing")
                                                       : TEXT("Soft shadows and full-resolution menus");
        D.Label(CurrentDetail, A, Y + 421, 16, Soft, false, 438);
        Switch(TEXT("Island shadows"), TEXT("pref:shadows"), Flag(G.Settings, TEXT("shadows"), true), A, Y + 475, 438,
               TEXT("Turn off sun shadows to reduce GPU load"));
        Switch(TEXT("VSync"), TEXT("toggle:vsync"), G.Vsync, A, Y + 525, 438,
               TEXT("Synchronise with your display to prevent tearing"));
        Switch(TEXT("Full screen"), TEXT("toggle:fullscreen"), Flag(G.Settings, TEXT("fullscreen")), A, Y + 575, 438,
               TEXT("F11 toggles full screen"));
        Heading(TEXT("Sound"), TEXT("volume"), B, Y + 130);
        Level(TEXT("effects"), TEXT("Actions"), .73, B, Y + 174, 370);
        Level(TEXT("ambience"), TEXT("Sea, birds and weather"), .57, B, Y + 258, 370);
        Level(TEXT("music"), TEXT("Cove Radio"), .30, B, Y + 342, 370);
        Control(TEXT("Stations and songs"), TEXT("Radio"), TEXT("note"), B, Y + 409, 207, Mint, 40, 16);
        Control(TEXT("Steps & keys"), TEXT("SoundDetail"), TEXT("volume"), B + 214, Y + 409, 156, Fog, 40, 16);
        Switch(TEXT("Workbench typing"), TEXT("pref:typing"), Flag(Child(G.Projects, G.Corner), TEXT("typing"), true),
               B, Y + 478, 370, TEXT("Typing sounds in this corner's editor"));
        Switch(TEXT("Bird calls"), TEXT("pref:wildlife"), Flag(G.Settings, TEXT("wildlife"), true), B, Y + 526, 370);
        Switch(TEXT("Show frame rate"), TEXT("pref:fps"), G.Stats, B, Y + 574, 370,
               TEXT("Press F9 to show or hide performance readings"));
        Control(TEXT("Controls"), TEXT("Guide"), TEXT("help"), X + 25, Y + 626, 143);
        Control(TEXT("Outfits"), TEXT("Outfits"), TEXT("style"), X + 178, Y + 626, 130);
        Control(TEXT("Backups"), TEXT("Backups"), TEXT("history"), X + 318, Y + 626, 142);
        const bool Hot = D.Hit(X + 646, Y + 625, 140, 48, TEXT("ConfirmQuit"));
        if (Hot) D.Box(X + 646, Y + 625, 140, 48, Dye(TEXT("ffeddb")), 17);
        D.Label(TEXT("Quit game"), X + 716, Y + 649, 18, Dye(TEXT("a5422e")), true);
        Control(TEXT("Done"), TEXT("close"), TEXT("check"), X + 790, Y + 625, 129, Pine, 48);
    }

    void Chapters()
    {
        const double L = X + 25., R = X + 431., Top = Y + 99.;
        const int Count = UE_ARRAY_COUNT(Guide);
        G.Page = FMath::Clamp(G.Page, 0, Count - 1);
        D.Box(L, Top, 388, 572, Dye(TEXT("f0ecdc")), 24);
        D.Box(R, Top, 776, 572, White, 24);
        D.Glyph(TEXT("sun"), L + 42, Top + 15, 22);
        D.Label(TEXT("Island life"), L + 72, Top + 26, 18, Pine);
        D.Glyph(TEXT("laptop"), L + 216, Top + 15, 22);
        D.Label(TEXT("At your desk"), L + 246, Top + 26, 18, Pine);
        for (int I = 0; I < Count; ++I)
        {
            const auto& Topic = GuideTopic(G.Wayland, I);
            const bool Island = I < 8, Active = I == G.Page;
            const double A = L + 11 + (Island ? 0. : 187.);
            const double Step = Island ? 64. : 51.4;
            const double B = Top + 52 + Step * (Island ? I : I - 8), Height = Step - 6;
            const bool Hot = D.Hit(A, B, 179, Height, TEXT("chapter:") + FString::FromInt(I));
            if (Hot || Active) D.Box(A, B, 179, Height, Hot ? Tone::Sun : Pine, 17);
            D.Badge(Topic.Badge, A + 10, B + Height * .5 - 16, 32);
            D.Label(Topic.Name, A + 54, B + Height * .5, 18, Active && !Hot ? White : Ink, false, 118);
        }
        const auto& C = GuideTopic(G.Wayland, G.Page);
        D.Box(R + 15, Top + 15, 746, 122, Mint, 20);
        if (G.Icons.Contains(C.Icon))
            D.Icon(C.Icon, 0, R + 35, Top + 28, 96);
        else
            D.Badge(C.Badge, R + 46, Top + 39, 74);
        D.Label(C.Heading, R + 155, Top + 48, 25, Dark, false, 582);
        D.Label(C.First, R + 155, Top + 81, 18, Dark, false, 586);
        D.Label(C.Second, R + 155, Top + 108, 18, Dark, false, 586);
        for (int I = 0; I < 8; ++I)
        {
            const Hint& Row = C.Keys[I];
            if (!Row.Key) break;
            const double B = Top + 166. + 52.5 * I;
            const double Width = FMath::Clamp(D.Measure(Row.Key, 18) + 24., 42., 179.);
            D.Box(R + 105 - Width * .5, B - 16, Width, 34, Dye(TEXT("dce5d6")), 12);
            D.Box(R + 106 - Width * .5, B - 15, Width - 2, 30, Dye(TEXT("edf2e7")), 11);
            D.Label(Row.Key, R + 105, B, 18, Dark, true, Width - 12);
            D.Label(Row.Description, R + 210, B, 19, Ink, false, 544);
        }
        const double Bottom = Y + 686.;
        D.Round(TEXT("left"), TEXT("prev"), L, Bottom + 2, 45, Fog, Ink);
        D.Label(FString::Printf(TEXT("%d / %d"), G.Page + 1, Count), L + 85, Bottom + 24, 18, Ink, true, 75);
        D.Round(TEXT("right"), TEXT("next"), L + 128, Bottom + 2, 45, Fog, Ink);
        D.Label(TEXT("Left / Right to browse"), L + 198, Bottom + 24, 16, Soft);
        D.KeyCap(TEXT("F1"), L + 515, Bottom + 12, 36, 25, White);
        D.Label(TEXT("Guide on the island"), L + 562, Bottom + 24, 16, Soft);
        const double Primary = FMath::Clamp(D.Measure(C.Primary, 18) + 72., 160., 217.);
        const double Secondary = FMath::Clamp(D.Measure(C.Secondary, 18) + 37., 122., 186.);
        Control(C.Secondary, C.Also, {}, X + W - 36 - Primary - Secondary, Bottom, Secondary, Mint, 49);
        Control(C.Primary, C.Action, TEXT("right"), X + W - 25 - Primary, Bottom, Primary, Pine, 49);
    }

    void SoundDetail()
    {
        D.Box(X + 25, Y + 100, W - 50, 156, White, 22);
        Heading(TEXT("Footsteps"), TEXT("volume"), X + 47, Y + 128);
        Level(TEXT("footsteps"), TEXT("Walking and running"), 1., X + 47, Y + 177, W - 94);
        D.Box(X + 25, Y + 273, W - 50, 132, White, 22);
        Heading(TEXT("Workbench"), TEXT("keyboard"), X + 47, Y + 304);
        Switch(TEXT("Typing sounds in this work corner"), TEXT("pref:typing"),
               Flag(Child(G.Projects, G.Corner), TEXT("typing"), true), X + 47, Y + 360, W - 94);
        Control(TEXT("Back"), TEXT("back"), TEXT("back"), X + W - 153, Y + 421, 128, Pine);
    }

    void Backups()
    {
        D.Box(X + 25, Y + 100, W - 50, 196, White, 22);
        Heading(TEXT("Before you close the game"), TEXT("folder"), X + 45, Y + 130);
        D.Label(TEXT("Finish imports and save your work. Choose Show save folder, then quit"), X + 45, Y + 161, 18, Ink,
                false, W - 90);
        D.Label(TEXT("the game and close any editors using island files."), X + 45, Y + 187, 18, Ink, false, W - 90);
        Heading(TEXT("When the island is closed"), TEXT("history"), X + 45, Y + 232);
        D.Label(TEXT("Copy the entire Puffin Bay Unreal folder to a private backup location."), X + 45, Y + 265, 18,
                Ink, false, W - 90);
        D.Box(X + 25, Y + 311, W - 50, 129, Dye(TEXT("ffeddb")), 22);
        D.Label(TEXT("Keep your backup private"), X + 45, Y + 342, 20, Dye(TEXT("a5422e")));
        D.Label(TEXT("This folder can include local code, chats and browser data. Store it securely."), X + 45, Y + 374,
                17, Ink, false, W - 90);
        D.Label(TEXT("Back up project folders linked from elsewhere separately."), X + 45, Y + 401, 17, Ink, false,
                W - 90);
        Control(TEXT("Show save folder"), TEXT("pref:folder"), TEXT("folder"), X + 25, Y + 461, 222, Pine);
        Control(TEXT("Back"), TEXT("back"), TEXT("back"), X + W - 153, Y + 461, 128);
    }

    void Confirm()
    {
        D.Box(X + 25, Y + 99, W - 50, 112, White, 22);
        D.Label(TEXT("Finish any file transfers and save your open work first."), X + 47, Y + 136, 18, Ink, false,
                W - 94);
        D.Label(TEXT("Connected PC windows will stay open on your desktop."), X + 47, Y + 175, 18, Ink, false, W - 94);
        Control(TEXT("Keep playing"), TEXT("back"), TEXT("back"), X + 25, Y + 232, 185);
        Control(TEXT("Save and quit"), TEXT("quit"), TEXT("check"), X + W - 221, Y + 232, 196, Pine);
    }
};
} // namespace Options

bool FIsland::DrawSettings(Painter& D)
{
    using Options::PanelArt;
    if (Panel == TEXT("Settings"))
        PanelArt(*this, D, 944, 694, TEXT("Settings"), TEXT("Changes save automatically on this computer."),
                 TEXT("settings"))
            .Preferences();
    else if (Panel == TEXT("Guide"))
        PanelArt(*this, D, 1232, 756, TEXT("Island guide"), TEXT("Skipper's shortcuts for getting around Puffin Bay."),
                 TEXT("guide"))
            .Chapters();
    else if (Panel == TEXT("SoundDetail"))
        PanelArt(*this, D, 762, 488, TEXT("Steps & keys"),
                 TEXT("Set your footstep volume and Workbench typing sounds."), TEXT("settings"))
            .SoundDetail();
    else if (Panel == TEXT("Backups"))
        PanelArt(*this, D, 823, 531, TEXT("Island backups"),
                 TEXT("Keep a copy of your Unreal island on this computer."), TEXT("settings"))
            .Backups();
    else if (Panel == TEXT("ConfirmQuit"))
        PanelArt(*this, D, 654, 300, TEXT("Quit Puffin Bay?"), TEXT("Your island will be saved before closing."),
                 TEXT("settings"))
            .Confirm();
    else
        return false;
    return true;
}

void FIsland::SetSoundLevel(double Position, bool Finish)
{
    const double Gain = FMath::RoundToInt(FMath::Clamp(Position, 0., 1.) * 100.) * .01;
    Settings->SetNumberField(AdjustingVolume, Gain);
    if (!Testing)
    {
        if (AdjustingVolume == TEXT("music") && Music)
            Music->SetVolumeMultiplier(float(Gain));
        else if (AdjustingVolume == TEXT("ambience"))
            NextMix = 0.;
    }
    if (Finish)
    {
        if (!Testing)
        {
            if (AdjustingVolume == TEXT("effects")) Audio(TEXT("fx/click"), Gain);
            if (AdjustingVolume == TEXT("footsteps")) Audio(TEXT("step/grass0"), Gain * .34);
            if (AdjustingVolume == TEXT("music") && !Music && Gain > 0. && !Flag(Settings, TEXT("paused"))) Song();
            Save();
        }
        AdjustingVolume.Reset();
        VolumeBar = FBox2D(ForceInit);
    }
}

bool FIsland::SettingsInput()
{
    if (!AppliedShadows && Sun)
    {
        AppliedShadows = true;
        Sun->SetCastShadows(Flag(Settings, TEXT("shadows"), true));
    }
    const auto Press = [&](const FKey& Key) { return PC->WasInputKeyJustPressed(Key); };
    if (Panel == TEXT("Guide"))
    {
        if (Press(EKeys::Left) || Press(EKeys::PageUp)) return SettingsAction(TEXT("prev"), {});
        if (Press(EKeys::Right) || Press(EKeys::PageDown)) return SettingsAction(TEXT("next"), {});
    }
    if (AdjustingVolume.IsEmpty()) return false;
    const double Size = FMath::Max(1., VolumeBar.GetSize().X);
    const bool Finish =
        !PC->IsInputKeyDown(EKeys::LeftMouseButton) || (Panel != TEXT("Settings") && Panel != TEXT("SoundDetail"));
    SetSoundLevel((Mouse.X - VolumeBar.Min.X) / Size, Finish);
    return true;
}

bool FIsland::SettingsAction(const FString& Name, const FString& Value)
{
    if (Panel == TEXT("Guide") && (Name == TEXT("chapter") || Name == TEXT("prev") || Name == TEXT("next")))
    {
        constexpr int Count = UE_ARRAY_COUNT(Options::Guide);
        Page = Name == TEXT("chapter") ? FMath::Clamp(FCString::Atoi(*Value), 0, Count - 1)
                                       : (Page + (Name == TEXT("next") ? 1 : Count - 1)) % Count;
        return true;
    }
    if (Panel == TEXT("Guide") && Name == TEXT("guideweb"))
    {
        StartApp(TEXT("web"));
        if (App == TEXT("web")) WorkspaceAction(TEXT("app:") + Value);
        return true;
    }
    if ((Panel == TEXT("Settings") || Panel == TEXT("SoundDetail")) && Name == TEXT("gain"))
    {
        for (const auto& Button : Buttons)
        {
            if (Button.Command != TEXT("gain:") + Value) continue;
            AdjustingVolume = Value;
            VolumeBar = Button.Box;
            const double Padding = VolumeBar.GetSize().Y * (12. / 34.);
            VolumeBar.Min.X += Padding;
            VolumeBar.Max.X -= Padding;
            SetSoundLevel((Mouse.X - VolumeBar.Min.X) / FMath::Max(1., VolumeBar.GetSize().X), false);
            break;
        }
        return true;
    }
    if (Name != TEXT("pref")) return false;
    if (Value == TEXT("folder") && Panel == TEXT("Backups"))
    {
        if (!Testing && !Profile.IsEmpty()) FPlatformProcess::ExploreFolder(*Profile);
    }
    else if (Value == TEXT("typing"))
    {
        Obj Project = Copy(Child(Projects, Corner));
        Project->SetBoolField(Value, !Flag(Project, Value, true));
        if (!Testing) SaveProject(Project);
    }
    else if (Value == TEXT("shadows") || Value == TEXT("wildlife") || Value == TEXT("fps"))
    {
        const bool Enabled = Value == TEXT("fps") ? !Stats : !Flag(Settings, Value, true);
        Settings->SetBoolField(Value, Enabled);
        if (Value == TEXT("fps")) Stats = Enabled;
        if (Value == TEXT("shadows") && Sun && !Testing) Sun->SetCastShadows(Enabled);
        if (!Testing) Save();
    }
    return true;
}

bool FIsland::VerifySettings()
{
    if (!Testing) return false;
    const Obj Previous = Settings;
    const bool PriorStats = Stats;
    Settings = Copy(Previous);
    Open(TEXT("Settings"));
    SettingsAction(TEXT("pref"), TEXT("fps"));
    bool Valid = Stats != PriorStats && Flag(Settings, TEXT("fps")) == Stats;
    AdjustingVolume = TEXT("effects");
    SetSoundLevel(1.2, false);
    Valid &= Num(Settings, TEXT("effects")) == 1.;
    SetSoundLevel(.572, true);
    Valid &= FMath::IsNearlyEqual(Num(Settings, TEXT("effects")), .57) && AdjustingVolume.IsEmpty();
    Open(TEXT("Guide"));
    SettingsAction(TEXT("prev"), {});
    Valid &= Page == UE_ARRAY_COUNT(Options::Guide) - 1;
    SettingsAction(TEXT("next"), {});
    Valid &= Page == 0;
    for (const auto& Topic : Options::Guide)
        Valid &= Topic.Keys[0].Key && Topic.Heading && Topic.Action && Topic.Also;
    Open(TEXT(""));
    Stats = PriorStats;
    Settings = Previous;
    if (!Valid) Message = TEXT("Check guide paging and sound sliders");
    return Valid;
}
} // namespace Bay
