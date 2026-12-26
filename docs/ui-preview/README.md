# Interactive UI reference

Start with [Screen patterns](../ui-preview.html#guide-composition). Try **Show spacing**, follow the sample shortcut into Edit HUD, cancel removal and go Back. The example uses its own data. The [audit and design decisions](../UiAudit.md) describe how the rules apply to the game.

Open [the offline preview](../ui-preview.html) from the checkout or jump directly to [settings](../ui-preview.html#settings), [stock settings](../ui-preview.html#config), [agent characters](../ui-preview.html#agents), [the kitchen sink](../ui-preview.html#kitchen-sink) or [motion and states](../ui-preview.html#motion-states). The HTML loads local styles, scripts, fonts and artwork directly from the repository. Choose **UI guide** on the island to open the [guide](../ui-preview.html#guide). Its chapter picker and side tabs share the game’s controls and theme.

Open [Customize](../ui-preview.html#customize) and choose a different finish for the USB drive. The picture uses the same miniature sheets as the game. The check keeps its contrasting background on every color.

Use [Color & materials](../ui-preview.html#guide) to compare light and dark roles. [Type & spacing](../ui-preview.html#guide-type), [Buttons & states](../ui-preview.html#guide-buttons), [Fields & choices](../ui-preview.html#guide-fields) and [Navigation](../ui-preview.html#guide-navigation) cover layout and input. [Symbols & lists](../ui-preview.html#guide-symbols) includes a searchable Ink gallery. [HUD & feedback](../ui-preview.html#guide-hud) and [Plugins](../ui-preview.html#guide-plugins) link to working examples. [Variables](../ui-preview.html#guide-variables) searches the bundled metrics, colors, roles and settings. Draft changes in Stock settings leave these defaults intact.

Click the dock’s location badge for the quick switcher. Choose **All locations** or press **T** to open [Travel](../ui-preview.html#islands). Search by name or type and choose **Visit** on the matching row. Use **New location** to create an island, an office, or a Moon base. Each saved destination keeps its own furnishings and last room. Use the map action on an island’s row or **Local controls** to change Office floors or return to the Moon landing site.

Visit **Office** from an island to see your character summon a door. Click the door, press W or Up Arrow to enter sooner, or watch the character walk through automatically. Visit **Moon** from the island to see the rocket flight or from the Office to see the teleport pad. Reduced motion skips the travel clips and keeps the sky still. Use Q or R for a second view or click the habitat to go inside. **Build on the Moon** shows the eight pieces in all six finishes. The [test guide](../../tests/README.md) describes how to capture the scenes and trips.

In [Settings](../ui-preview.html#settings), press **Ctrl + F**, type **Widgets** and press **Enter**. Back returns to **Island HUD** with **Edit HUD** focused. Open **Edit HUD** to try **Clear this corner** or **Restore defaults**. Each explains the effect before asking for confirmation. Press **Esc** to cancel and return to the same button. In **Desktop → Customize dock**, **Add separators** offers reusable dividers and splitters.

Open [Devices](../ui-preview.html#devices) from **Settings → Integrations**. Search the installed devices on the left and choose one to see its controls on the right. Enter opens the first search result. On narrow screens use the Devices arrow or Esc to return to the filtered list. Pairing and editing in the preview use local sample data.

In [Keyboard shortcuts](../ui-preview.html#keys), search for **Terminal** and choose its binding. A shortcut that’s already in use shows the action that would lose it. **Cancel** starts focused. Press **Tab** to reach **Replace**, or **Esc** to leave both shortcuts unchanged. While this choice is open, the recorder ignores other shortcuts.

Open [Island controls](../ui-preview.html#help) from **Settings → Controls**. **F1** and Skipper lead to the same guide in the game. Open [Pockets](../ui-preview.html#bag) with **I** and the [Build catalog](../ui-preview.html#build) from Builder’s catalog action.

Select the printer on the island to open its [centered panel](../ui-preview.html#device_detail). Try **Manage links → Unlink** to see the linking choices, then select **Link printer** to restore the sample connection. **Camera** shows a bundled image rendered from the game’s U1 model.

[Tailscale](../ui-preview.html#tailscale) has a searchable device list, connection options, Transfers and Settings. The [Watch](../ui-preview.html#watch) shows CPU, memory and disk activity. Select a reading to change the chart or a swatch to try a strap. Find the Conference TV, whiteboard, banner and other stock furniture in [Build](../ui-preview.html#build).

Open the [Conference TV](../ui-preview.html#conference_tv), choose **Share screen**, and select a sample window. Return to the TV to try **Stop sharing**. The game projects windows running inside the Linux or WSL player.

The sample ZIP in [Plugins](../ui-preview.html#plugins) lets you try host-rendered [commands and items](../ui-preview.html#hello_settings), a HUD status line and a [file preview](../ui-preview.html#plugin_file_viewer). Open the installed plugin and enable it to find its actions next to its settings. Use **Remove plugin** to try the confirmation and return to the Plugins list.

Choose **Preview Neutral UI** or **Preview Clearline** in the [Plugins chapter](../ui-preview.html#guide-plugins) to apply the chosen theme to the sample screens. Try Settings, the island HUD and Edit HUD at wide and narrow widths in both appearances. Select the active theme's preview button again to return to the stock interface.

The [Clearline chapter](../ui-preview.html#guide-clearline) shows the bar HUD it brings. Under Clearline, the island HUD becomes pill bars sized by `[ui.bars]` in [ui-bars.toml](../../game/config.d/ui-bars.toml), and Menu and Settings open in one window between the bars. [bars.js](bars.js) ports the game's `BarsKit` sizing rule and [scripts/ui_preview.py](../../scripts/ui_preview.py) fails the build if `kit.gd` `SIZES` and `[ui.bars]` disagree. The generator writes the `--bars-*` colors from the stock `bars.*` roles, resolved through the theme's colors in both appearances.

In **Game UI**, open **Settings → Integrations → Plugins → Install from ZIP** to choose Harbor Notes, Harbor Colors, Harbor Paint, Neutral UI, Clearline, or Harbor Robot. Review and enable each sample in Plugins. Harbor Notes adds a placeable marker and a viewer for **Letter from Pip.txt** in Pockets. Harbor Colors repaints the sample through Paint. Harbor Paint updates shared colors and metrics. Neutral UI and Clearline also change the interface font, symbols and layout. Open **Harbor Robot** in Plugins and select **Preview**, then choose **Play as character**. Remove a sample from its plugin settings. Game UI stores its samples in a disposable profile.


The demo opens on a furnished island with example printer, system monitor and clock widgets. Try Pockets with I, Settings with Esc and the screen directory with /. The preview keeps edits in memory and resets on reload. Its example devices, accounts and apps never connect to external services.

From the Moon landing site, select **Drive Lunar rover** to board. The movement keys play a recorded drive in the preview. Press **E** or **Esc** to get off. The [HUD guide](../ui-preview.html#guide-hud) opens the same example.

Open [First launch](../ui-preview.html#install_choice) and select a temporary trial or install for your account to register a Fedora or CachyOS sign-in session with administrator approval. Continue to the practice island. Use WASD or the arrow keys to walk and use + and − or two-finger scrolling to zoom. **Skip tutorial** opens agent setup. The [plugin chooser](../ui-preview.html#tour_plugins) comes next, followed by the furnished village. On a fresh profile, the chooser enables Nooken Watch, VR Headset, Moon and Office. Try [Linux desktop setup](../ui-preview.html#desktop_setup) for the separate alongside or dedicated desktop flow.

After **Try without installing**, open **F1 → Saves** or **Settings → System → Quit game…** to see what happens to the trial island on exit. Closing the game window also asks for confirmation during a portable trial. Choose **Stay here** to keep playing. To keep saves between sessions, choose **Install for this account** at first launch.

The native player starts on a navy boot frame. The [loading preview](../ui-preview.html#loading) shows the Nooken wordmark over the coastal illustration with cyan progress and a status message. In portrait, the illustration sits above the wordmark and progress. Open [Loading failure](../ui-preview.html#loading_failed) to check the error and keyboard focus on Close.

In the [tutorial](../ui-preview.html#tutorial), finish Settings to pick an agent by its app icon. Choose a missing agent to see the offline installation sample. Try **Finish sample sign-in**, copy the example prompt and use **Run sample build** to see how the live tutorial waits for a saved cottage.

Right-click an island object or point at it and press F to open its actions in a centered window. Try the chest or **Island notes.md**. Use Tab to move between actions and Esc to close. Click the file or press E to open the sample in a managed app window. **Open in default app** in File details opens the same app window.

Drag a file or **Photo stand** from Pockets or a numbered circle onto the ground. The stand lands as a parcel. Click the parcel or point at it and press E to open Builder, then click a spot to place the stand. Press Esc to leave the parcel where it landed.

In **Builder → Garden**, paint a **Stream** on the open ground. Try a **Potted palm** from **Homeware** over the sample stream to see the blocked preview, then choose **River steps** or **River stone** to place a piece in open water. Dragging a file from Pockets over the same stream shows the blocked drop. Paint **Meadow** for rooted flowers, or put seasonally available food on a table.

Open [System](../ui-preview.html#system) to change **Language**. Auto follows the system language and falls back to English. Choose a language and confirm **Save and reload** to apply it in the game. The offline guide previews the picker and confirmation in English. System also shows the running development version. Both update choices use sample commits. Cancel the restart to return to System or choose **Save and restart** to see the newer version.

The dock is visible on the island and in [Work Focus](../ui-preview.html#desktop). Open **Work** to change computers or enter Work Focus. The plus opens the launcher. Use **Work → Customize dock** to change the edge, visibility or shortcut order. With the dock at the bottom, the numbered pockets move to the top. Choose **Pockets position** in **Settings → Island HUD** to keep them at the top or bottom instead. On small screens, hover or focus an icon to read its name and scroll the dock to reach additional controls. Right-click a running window for actions such as Maximize and Close. Layout offers Dwindle, Tiled, Floating and Niri. Window layout uses the game’s animated layout diagrams. The preview moves above the controls when space is tight.

Click the location badge to choose a destination while walking. In an app view, click the badge to return to the world. Right-click the badge or focus it and press Shift + F10 to open the destinations from the app view.

[Window appearance](../ui-preview.html#window_appearance_stock) opens the game’s field groups with a live preview beside them. Open **Windows** to show several windows inside one desktop. Choose running apps on this workspace, the island map or a view from the island camera. Hide the title bar and hover the upper corner of the focused window to reveal its controls. The layout picker here affects only the preview. Drag a floating window to an edge to see it settle into place, and pull it away to restore its previous size. With focus in the preview desktop, **Super + Shift + Esc** also restores a maximized window. Scroll through Niri columns with the mouse wheel. App content starts at actual pixel size. Use **Fit entire window** to see all of a large app. Your open apps keep their size and position.

With no running apps, the game shows the island map and camera together. The component guide starts with the same pair and uses an offline camera image. In **Game UI**, the island camera keeps updating while its tile is visible. Resize the browser window to switch between the stacked and side-by-side previews. In supported browsers, use **Windows → Add window** once per app you want to show in the component guide. Each window needs your permission. Its image stays local. Turning it off in **Windows** or leaving Window appearance ends sharing.

The [Launcher](../ui-preview.html#launcher) opens from the dock, Super + Space or Ctrl + Alt + K. It suggests frequently used apps and searches across windows, files and game actions. Use Tab or Shift + Tab to cycle filters and keep focus in Search. Enter on an **App** result opens a new window each time. Enter on a **Windows** result focuses that window. Press Shift + Enter on a window result to open another window of that app. The preview starts with sample usage and updates suggestions as you choose apps. Use **Agents** to find installed agent apps and their open windows. The preview’s sample history resets on reload.

Open [All apps](../ui-preview.html#app_library) with Super + Alt + Space or Ctrl + Alt + A. Grid and List share search, selection and pagination. The preview remembers the chosen layout in browsers that allow local file storage. Use Settings → Desktop → App shortcuts to manage entries for Linux programs that lack a launcher.

In the native player the launcher shows apps Nooken can find on the system. Browser follows the system web association and Terminal follows the configured terminal when available. A shortcut for an unavailable app is hidden from the island dock. The practice lesson uses a second installed app for its window layout exercise.

Right-click an app in All apps, the Launcher or the island HUD, or select one and press Shift + F10, to open its [App keyboard shortcut](../ui-preview.html#app_key_shortcut). Running apps offer the same editor in their dock menu. Type or record a letter with optional modifiers. Confirm **Replace shortcut** if the same keys already belong to an app or an island action. Look for the keycap at the top right of a grid tile or the right end of a list or search result. On the island HUD it stays at the lower right of the button. Removing or changing its shortcut restores the displaced game binding.

Use [Keyboard shortcuts](../ui-preview.html#keys) to search actions and try editing a shortcut. At compact sizes choose a **Shortcut group** and page through the results. Reset opens with **Cancel** focused. The Settings book uses the game’s logical canvas at supported game window sizes. At smaller browser sizes the title opens a compact picker with the same categories.

Open [Performance](../ui-preview.html#stats) for sample game FPS, frame time, hardware readings and app capture. Use **F9** on the island or **Super + F9** on the desktop to show or hide the overlay. Drag its title bar to move it.

Open [Displays](../ui-preview.html#displays) from Display & graphics. The dedicated Linux sample has two outputs. Select DP-1 and set **Horizontal (X)** to `-2560` to place it to the left of the built-in display. **Apply positions** saves the example. **Move game here** changes the selected game output. The Navigation chapter also shows the single-display state. In [the WSL preview](../ui-preview.html?platform=wsl#displays), physical arrangement belongs to Windows Settings.

In the guide’s [Navigation](../ui-preview.html#guide-navigation) chapter, open sample Linux connectivity and computer settings states. The [WSL System preview](../ui-preview.html?platform=wsl#system) shows the game’s System category on WSL. [Screen sharing](../ui-preview.html#share_picker) shows consent, source selection and the banner with its Stop sharing action. App windows show the window title above the app name. The list grows to fit the available space and scrolls when it fills the dialog. While sharing, change **Sharing banner position** in **Settings → Desktop**. Auto uses the edge opposite the dock. The [Linux file chooser](../ui-preview.html#file_picker) shows the game window frame around an example chooser. Your installed portal and applications supply the live contents.

Right-click a sample worker for the [agent menu](../ui-preview.html#worker_menu) or a HUD shortcut or widget for its corresponding [Edit HUD](../ui-preview.html#hud_shortcuts) section. Hover or use keyboard focus to read the action tooltip.

The current destination appears first in [Travel](../ui-preview.html#islands). Press Enter in Search to open the first match. Choose an island and select **Open map** to drop a pin, inspect a building, or edit a saved island's name and landscape.

Right-click the chest on the island to open [Storage](../ui-preview.html#storage). **Store here** moves a compatible item from Pockets and **Move to Pockets** takes a stored item out. Select the item name for details. Use **Import files** in Storage or Pockets to choose local files. The photo viewer’s **Display in a frame** action lists compatible holders and shows **Swap** when the selected frame already holds a print.

In [Builder](../ui-preview.html#builder), drag across open ground or Shift-click pieces to select them. Press Ctrl + A to select every placed piece in the current area, including pieces beyond the camera view. Choose a swatch under **Finish** to repaint the selection and its paintable attachments. Ctrl + Z restores their individual finishes. Use **Save set** or Ctrl + S to keep the arrangement, then open **Your layouts** from Builder or its catalog to use it again. The layout library and inventory reset with the preview session.


## Keep game and preview together

1. Update the game and the matching screen in this directory together. [menu-preview.source.html](menu-preview.source.html) contains the page shell, [base.css](base.css) contains the shared styles, and [preview.js](preview.js) sets up the shared controls and guide navigation. Edit the examples in [kitchen-sink.html](kitchen-sink.html) and [kitchen-sink.js](kitchen-sink.js). [guide.js](guide.js) holds the guide chapters. [island.js](island.js) owns game navigation, with separate scripts and styles for settings, apps, HUD, dock and other screens. Reload the browser after changing JavaScript or CSS. The [script and stylesheet order](../../scripts/ui_preview.py) keeps shared controls available before screen setup.
2. Register new destinations with `register('page_id', …)` using the native ID. Use the aliases in [ui_preview.py](../../scripts/ui_preview.py) only when the same editor already has an established preview URL. Add new settings pages by key to `settingsPages`. Order, icons, parent links and labels come from [menu_book.gd](../../game/ui/menu_book.gd).
3. From the repository root, use Python 3.11 or newer.

   ```sh
   python3 scripts/ui_guide.py
   python3 scripts/ui_guide.py --check
   python3 -m unittest tests.ui.test_ui_preview
   python3 -m tests.ui.smoke_preview
   ```

4. The smoke test uses Chrome, Chromium or Edge with a temporary profile. Use `--browser <path>` if the executable is outside the normal installation locations. It opens the offline routes in both appearances at 1920 × 1080, 1000 × 654 and 390 × 844. Review corresponding game screens at the two supported game sizes. Check keyboard focus, Back, hover, disabled states and long or empty content. Commit any changes the generator makes to `ui-preview.html` and [generated files](generated/) with the source edits.

The builder reads stock TOML, Paint metrics and curves, Ink paths, choice labels, menu destinations, character rules, settings illustrations and app badges. Edit those values at their source and regenerate. The scene captures, outfit previews and item sheet are stored in [assets](assets/). The two sample photos use a dedicated generated script so cropping and ZIP export can read their pixels and bytes on local file pages. Keep machine-local data, profiles and credentials outside the reference.

The check detects missing routes, mismatched settings pages, an outdated preview and changed game UI sources. It cannot infer the appearance of a custom-drawn widget. Review those changes side by side with the game before updating the generated file.

## Publish a UI plugin guide

1. Add a dedicated chapter in [guide.js](guide.js), register its route in [preview.js](preview.js), and link it from the [Plugins chapter](../ui-preview.html#guide-plugins). Keep its examples in these preview sources and link to the shared Paint and navigation chapters for common rules.
2. Demonstrate the plugin's entry points, layout, settings, keyboard actions and focus, and applicable states such as empty, loading, error and disabled. Use sample data, and show the named Paint roles and metrics where they define the interface. Check the chapter in both appearances at desktop and compact widths.
3. Run the [preview checks](#keep-game-and-preview-together). Publish the browser guide alongside the matching plugin release. Link directly to the chapter from the release notes and from the plugin's README or source index. Open the published link in a browser to verify the guide and its examples.

For a separate plugin package, publish a self-contained HTML export alongside its ZIP. Generate it from the same preview sources and use that export when sharing the preview outside the checkout.

```sh
python3 scripts/ui_guide.py --standalone target/ui-preview-standalone.html
```

## Capture game and guide pixels together

Use `--sample-host` with the HTML preview to give the native test session offline Linux devices, computer settings, Tailscale responses and the same app listing as the Omarchy Web fixture. This keeps the app IDs in a hover index reproducible. Native app launch cases still use real local clients. This also enables the native shortcut editor on a private Sway output under WSL. The actual WSL player uses Windows for these controls. Leave this flag off to exercise the host configuration.

The [pixel audit](../../scripts/ui_pixels.py) runs the live game UI and the offline preview at the same physical resolution. It uses a private Sway output with scale 1, disposable island profiles, and temporary Chromium contexts with network access disabled. The capture hides the island camera and its vignette, leaving game controls, HUD, in-panel artwork, focus and motion active. Live Web comparisons feed the desktop settings and radios the same fictional data on both sides. The HTML component comparison can read native computer controls with host changes disabled and personal labels replaced.

On Linux, prepare an isolated copy of the playable game project with its imported assets and native extension. The combined audit also needs Sway, `swaymsg`, `dbus-run-session`, Chrome or Chromium, Python 3.11 or newer, and Pillow. Use the Godot executable and Wayland library from that build.

```sh
python3 scripts/ui_pixels.py --godot /path/to/godot-4.8 \
  --project /path/to/audit-copy/game \
  --compositor-library /path/to/libnooken_wayland.so \
  --out target/ui-pixels/run
```

When running against Omarchy over SSH, launch the command with `systemd-run --user --pipe --wait --collect` and absolute paths. This runs the reader in the graphical user's service environment, where the native clock, accounts, tray and sound controls are available.

Open `report.html` from the output. Search by screen or interaction, then move the pointer across the game and guide capture to compare the pixels at the same coordinates. The original PNGs are full-size. The magenta diff shows every differing pixel. The RGBA counts distinguish changes of 1–3 units from larger changes. The command fails if a paired capture differs or expected evidence is missing. `--report-only` keeps a working report while investigating differences. It still surfaces capture process failures. Use `--case 'settings-*'` or `--viewport 1000x654` to repeat a smaller run in a new folder.

Pass `--baseline target/ui-pixels/previous-run` to add separate pointer-controlled before-and-after comparisons for the game and the guide. The report records when the game pixels or capture settings change. The exact game-versus-guide result uses the new captures.

The [case inventory](../../scripts/ui_pixels_cases.json) declares the entry route, action sequence and available counterparts. Keep intentionally platform-specific screens and guide-only examples in the inventory with a reason. Run with `--require-counterparts` when every selected case must have an exact pair. The capture indexes list registered routes, actual state, physical geometry, and font measurements. The generated usability scores cover observable checks such as control names, rendered text size, panel bounds and exercised keyboard states. Record visual hierarchy, readability and task feedback observations separately in a review file. The pixel report accepts those observations with `--review`.

Set `native.isolate_profile` when a case saves a lasting change to the sample island. That case gets its own disposable game process and keeps its original capture index. For example, the Table copy case exercises Save a copy without adding a file to the attachment picker or archive in later cases.

For a preview that needs an optional plugin, set `web.enable_plugin` to its settings route, such as `printer_settings`. The runner opens that page, turns on the plugin if necessary and checks the switch before opening the requested route. The choice lasts only for that case. Leave the field out when checking the initial installation state.

Godot comparisons also measure the text and hints in visible fields. Repeated labels can be compared when their control type and physical bounds identify one counterpart on each side. Password values are redacted.

The live comparison converts the manifest’s native wheel units to the browser’s pixel units. Both drivers send real wheel input with the same scroll factor.

Edit HUD width samples right-click the Browser shortcut. Both Godot and the offline guide hold their own width animation at the time specified by `native.hud_width_phase`. The independent panel entrance finishes before capture. Compare the recorded elapsed time and physical bounds at 0 ms and 65 ms with the settled case, which lets both animations finish normally. Opening Widgets through Settings search also waits for the width to settle. The hover generator includes these completed states and skips the partial frames.

Use [the hover case generator](../../scripts/ui_hover_cases.py) to extend a completed native capture. It replays the original case and its assertions before moving the pointer to each eligible button. Inspect `coverage.json` for unavailable cases, clipped or disabled buttons, repeated names and unstable control IDs. Fresh indexes also record when a focused modal shields controls on a lower layer or a preview disables input for its descendants. Ordinary overlaps still get a pointer test.

For a broad first pass, use `--one-per-target` without a case filter or limit. Each size and appearance keeps the shortest eligible setup for each node name. The report counts other occurrences as `already_sampled`. A name can identify different actions on different pages. Repeat with a case filter and omit this flag to exercise every eligible occurrence on the pages you changed.

Run the generated `cases.json` through the live Web audit for that configuration. The native and Web capture profiles both enable the bundled printer and Tailscale widgets when available, so the same controls appear in Edit HUD. Use `--hover-ms` when the interaction needs time to show a tooltip.

```sh
python3 scripts/ui_hover_cases.py --manifest target/ui-pixels/run/cases.json \
  --index target/ui-pixels/run/1000x654/dark/native/results.json \
  --case 'settings-*' --limit 50 --hover-ms 900 --out target/ui-pixels/settings-hover
```

## Run the game's UI in the offline guide

The [Web export workflow](../../scripts/ui-runtime-export/README.md) packages the Godot game scene and the interactive guide in one HTML file. Open **Game UI** to use the game's live controls. The exported scene uses the same Paint, Ink, font resources and game UI scripts as the native build. It starts with a disposable sample island, and its WebGL renderer and host capabilities are recorded separately in the comparison.

Add `--live-web --preview /path/to/bundled/ui-preview.html` to the combined audit command above to compare native and Web captures. The [Web capture tool](../../scripts/ui_runtime_capture.py) can also record only the browser side using the same game routes and input cases. It hides the scenery for the screenshot, checks the physical viewport and recorded interaction state, and writes screenshots and capture indexes into the report's `guide` folders. Both inputs keep their original pixels, including renderer and sample-data differences.
