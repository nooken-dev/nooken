# Nooked interface audit

Open **Settings** on the island and press **Ctrl + F** or **⌘ + F**. Find **widgets** and press Enter. In **Edit HUD**, search for a shortcut under **Top right**, visit **Bottom right**, then go back to **Top right**. The first search should still be there. Try **Clear both corners** and cancel. Back returns you to **Island HUD**. Press Escape to return to the island.

[Review scores](#review-scores) · [Screen rules](#how-to-compose-the-next-screen) · [Evidence](#evidence-and-limits) · [Kitt](#kitts-ears-and-walk)

## What changed for players

| Task | Friction in the earlier build | Current path |
| --- | --- | --- |
| Enter the island | Scrolling through plugin choices could lose the selected row. Replayed lessons could leave their actions outside the card. | The plugin count follows the switches. Tab keeps the active row in view. Tutorial actions fit the current lesson and focus returns when a temporary menu closes. |
| Find a setting by name | The player had to know which category or secondary editor contained it. | Open Settings and press Ctrl + F or ⌘ + F. Type **widgets** and press Enter. The Widgets tab opens directly. Search for **quit game** to focus the action in System without activating it. |
| Move a desktop or island control | Desktop controls and island shortcuts competed for the same category. | **Desktop** owns window layout, dock and app shortcuts. Direct links to the hosted defaults return there too. **Island HUD** owns the island shortcuts, widgets, HUD movement and Pockets position. |
| Edit shortcuts in both corners | Switching tabs discarded a search. When the pager disappeared, the field could move. | Each corner remembers its search, catalog page and scroll offsets during the edit. Selecting the active tab preserves the results. Only the changing contents fade. |
| Make room on the island | Pausing over the clock could put its hint on top of the newly revealed Collapse button. | Hover over the clock or focus a widget. Use **Collapse widgets** above the column. **Expand widgets** restores the previous width and order. |
| Hear a setting while adjusting it | Footsteps required a second page. | In **Audio**, mute a channel or change its level, then try Grass, Boards or Snow beside the Footsteps controls. |
| Change a shortcut safely | A conflict could record Tab as a new shortcut. Long labels competed with the controls and pager. | **Controls → Keyboard shortcuts** keeps the filter and pager reachable. **Replace** names the action that would lose its shortcut. Replacement and reset both start on Cancel. |
| Remove an installed plugin | The question appeared below live plugin controls. Back could take the player out of the editor. | Under **Integrations → Plugins**, search by the displayed name, original package name or ID and press Enter. **Remove plugin** replaces its controls with an explanation and a choice. Cancel, Escape and Back keep the plugin installed and restore focus to the same action. |
| Take a file from a drive | A detail page stood between the item and its contents. | Press **I** and choose the drive to open it. The separate details action, right-click and Shift + F10 still expose item operations. Back returns to Pockets. |
| Change the number of pocket slots | The preview looked like another row of buttons. Slot numbers could cover the items. | In **Pockets → Pocket slots**, choose the count above the preview, check what stays on the bar, then select Apply. Cancelling keeps the original slots. **Item details → Move to slot** has one button per destination with its number below the artwork. |
| Preview a finish | Selecting a swatch rebuilt the screen. A check could disappear against the chosen color. | In **Item details → Customize**, change the finish with the pointer or keyboard. The label, check mark and picture update together. The target stays in place and Done stays outside the scroll area. |
| Find an app or file in Launcher | An abbreviation could match stray letters across unrelated words. The action could move when the selection changed. | Try **vsc** for Visual Studio Code or **ff** for Firefox. The action stays aligned as the selection moves. |
| Choose a file on Linux | Hiding app title bars could also hide the title and Close button in a file picker. | File pickers keep their title and Close action regardless of the setting for app windows. |
| Work with project files or references | Layered forms and inconsistent actions made the active surface hard to identify. | In **Project drawer** and **Research board**, one dialog owns input. Transfer stages replace the body in place. Closing the dialog returns focus to its caller. |
| Recover from an unavailable project | Clearing the filters left the same read error on screen. | In **Project drawer**, Retry reads the folder again with the search and selection intact. Empty folders and searches with no matches offer different next steps. |

Available destinations follow the current platform, installed plugins and managed settings. On supported desktops, Launcher uses the same [destination list](../game/ui/settings/destinations.gd) as Settings. A managed field explains why it is locked.

## Review scores

The original audit rated the game at `99c53a57` on a ten-point scale. A second review caught two keyboard problems and an ambiguous Close action. The first revision at `053e36d3` includes those fixes. We then reviewed the menu in the island again. The final changes remove the extra frame and edge stripe, distinguish navigation from saved choices, and keep the HUD editor stable while switching tabs.

| Dimension | Original review | First revision | Final game checks |
| --- | ---: | ---: | ---: |
| UX | 7.0 | 9.1 | 2/2 |
| Usability | 6.5 | 9.1 | 2/2 |
| Clarity | 6.0 | 9.0 | 2/2 |
| Appearance | 8.5 | 9.0 | 2/2 |
| Consistency | 7.0 | 9.0 | 2/2 |
| **Result** | **7.0/10** | **9.0/10** | **10/10 checks** |

The two review columns are judgments, equally weighted and rounded to one decimal place. The last column counts the ten checks below on `8c52bf8b`, the game build used for the captures. Each must pass in full. A follow-up at `b0396a51` updates the category color description in all three languages. No player study or timed usability study was run.

### What passed in the game

| Dimension | Check | Evidence |
| --- | --- | --- |
| UX | Find Widgets through search or through Island HUD. Window layout belongs to Desktop. | [Settings search](../tests/game/settings_search_test.gd) exercises direct entry and the owning category. |
| UX | Return from HUD animation with both corner searches intact. Back from a local decision never skips the editor. | [Navigation](../tests/game/ui_reference_test.gd) and [HUD shortcuts](../tests/game/hud_shortcuts_test.gd) check the return path and menu depth. |
| Usability | Keep the active control reachable when resizing, filtering or reversing a transition. A clock hint must leave Collapse reachable. | [Settings](../tests/game/settings_test.gd) and [widgets](../tests/game/hud_widgets_test.gd) exercise focus, pointer travel and resizing. |
| Usability | Cancel plugin removal, a shortcut conflict or an edit to the HUD without changing data. Restore focus to a visible control. | [Installed plugins](../tests/game/plugins_test.gd), [keybindings](../tests/game/keybindings_test.gd) and the HUD checks cover keyboard and pointer paths. |
| Clarity | Distinguish the current category from a saved value and a keyboard focus target. Name icon-only actions. | The selected entry carries a bookmark. Saved choices use a check. A focus outline remains independent of both. |
| Clarity | Show the consequence before a destructive action. Keep a slot preview visually distinct from the Move to slot buttons. | [Pocket slots](../tests/game/pocket_slots_test.gd) and the removal, reset and Quit captures show the action and the safe exit. |
| Appearance | Preserve the island book, nooked, lettering, palette and illustrations. Keep the index on the paper without a separate panel or vertical accent. | Reviewed the actual game in light and dark, including active, hover and keyboard states. |
| Appearance | Keep controls on a common centerline. Adjustments, tab switches and filtering must leave stable targets in place. | In the 1600 × 960 recording, the Widgets slider and Reset both center at y = 434. The search field keeps its rectangle when switching corners. |
| Consistency | Keep action hierarchy, spacing, themes and icon roles shared across settings, inventory and work dialogs. | [Paint](../game/ui/paint.gd), [palette checks](../tests/game/ui_palette_test.gd) and the game captures cover button states and live appearance changes. |
| Consistency | Respect Reduce motion and Instant. Interrupt a page change or a hover without flashing, jumping or delaying the next input. | [HUD motion](../game/ui/hud_motion.gd), the HUD tests and frame measurements below cover normal, interrupted and reduced motion. |

**Limits.** Edit HUD has the most information to scan. Installed packages can supply different commands. Large text and long translations may require scrolling or a full-name tooltip. Managed settings explain where to change a value. The checks cover the tested actions, fixtures and input methods.

## How to compose the next screen

### 1. Give the task one home

Keep choices that change how Nooked behaves in Settings. Keep playable objects, destinations and game actions in Pockets, the HUD or the tool that acts on them. Give the same destination the same name, icon and owner everywhere. Add search terms for concepts players already know. Keep the sidebar, compact picker and search in agreement about which destinations are available.

| What the player needs | Use | Example |
| --- | --- | --- |
| One immediate change | A row with its value and feedback | Mute or adjust Footsteps |
| A small set of alternatives | A visible choice group or a labeled dropdown | Weather or Pockets position |
| Several related changes | A section with a short heading and a shared inset | Volume levels |
| A separate task, a list to search, or a preview | A named link to a page in the same flow | Edit HUD, Plugins, Window layout |
| A decision before continuing | One focused confirmation with a safe exit | Clear this corner or Quit trial |

[MenuBook](../game/ui/menu_book.gd) holds the frame, navigation, title and footer. [MenuLayout](../game/ui/menu_layout.gd) supplies sections, hints, links, wrapping rows and decisions. Keep the categories on the same sheet as the editor. Use the selected accent and the small bookmark at the end of the current row. Settings → Appearance offers nine accents from the stock palette, with Yellow selected by default. Reserve check marks for saved choices. Avoid vertical accent bars and extra frames around the index. Give a page one main scroll area. Keep global actions in the footer and local actions by their target. Reserve a second pane for a genuine second task such as choosing where to send files.

Shade ordinary HUD buttons slightly darker in Light and slightly lighter in Dark on hover. Strengthen the same shade change on press and keep the keyboard focus outline separate. Check the label against each button fill at 4.5:1 or higher, and the focus outline against its adjacent fill at 3:1 or higher. [Button states](https://www.nngroup.com/articles/button-states-communicate-interaction/) · [IBM Carbon](https://www.carbondesignsystem.com/building-blocks/foundations/color/overview#interaction-states) · [WCAG text contrast](https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum.html) · [WCAG non-text contrast](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html)

A chevron opens a page. A launch arrow leaves the current surface. Back restores the previous list, selection, filter, scroll and focus where applicable. Following a search link into a settings editor makes Back return to its owning category and focus the link. In Customize dock, Done returns to the page that opened it, either Desktop or Window layout. Close exits Settings. When a desktop window opens its own editor, Close returns to that window. Use `MenuLayout.confirmation` inside a Settings editor. Keep the frame still, replace the body with the question and the consequence, and let Cancel, Back and Escape restore the control that opened it. While Back cancels a decision inside the current editor, keep Back in place and hide the outer destination until the editor returns. A modal in a work tool handles Escape before the underlying page does.

While a list loads, say what is being read. A genuinely empty folder can offer another source. An empty result can clear the filters. A read error needs Retry and the reason for the failure. Keep the query and any still valid selection when retrying.

### 2. Space by relationship

The parent supplies the gap once. Pair labels with their hints, group related rows, then separate those groups into sections. Start with these [stock metrics](../game/config.d/ui-metrics.toml). They are logical canvas pixels. Pass the token to Paint so user scale and live theme overrides apply.

| Relationship | Token | Default |
| --- | --- | ---: |
| Label to hint | `XXS` | 2 |
| Closely related marks or compact controls | `XS`, `SNUG` | 4, 6 |
| Icon to label, adjacent actions | `SM` | 8 |
| Stacked rows, row gutter | `GAP`, `MD` | 10, 12 |
| Card inset or separation between related sections | `LG` | 16 |
| Group inset or outer page padding | `XL`, `XXL` | 20, 24 |
| Major break | `SECTION` | 32 |

Align related labels, value columns and action edges. Reserve the space for either toggle label and the scrollbar. Allow action rows and descriptions to wrap. Collapse the sidebar to the equivalent picker when the body needs the space. At stock scale the Settings body requests 710 × 748. The 240-wide sidebar and 16-pixel gap appear when there is room. Edit HUD can expand the body to 990.

### 3. Choose the button by intent, then by size

Use [Paint](../game/ui/paint.gd) to choose the face, lettering, corners and state colors together. Use `primary` for the next step, `secondary` for alternatives, `cancel` for a safe exit and `danger` for a destructive decision. Name the consequence. Put the safe action first and focus it. A selection gets a visible mark as well as a change in color.

| Role | Stock height | Label | Icon |
| --- | ---: | ---: | ---: |
| `ACTION` for a default action | 44 | 18 | 24 |
| `LARGE` for an emphasized action | 48 | 18 | 24 |
| `HERO` for a prominent single-line action | 56 | 20 | 28 |
| `TOOL` for a toolbar | 40 | 16 | 20 |
| `COMPACT` for a tight action row | 36 | 16 | 20 |
| `DENSE` for dense tools | 32 | 16 | 16 |
| `MINI` for a small nested tool | 28 | 14 | 16 |

Use `shortcut_tile` for a grid of items, apps or catalog entries. Build the tile in its final selection state, add the artwork and caption, then give the whole target a meaningful name. Leave space for a shortcut or a separate details button. Keep the caption aligned when neighboring tiles have different badges. A passive preview gets a label and a quiet surface. Reserve the raised face, hover response and keyboard stop for something the player can activate.

Use `toggle` and `set_toggle` for binary settings, `set_choice` for a single choice, `finish_swatch` for artwork colors and `dropdown` for longer lists. Give icon-only actions a named [Ink symbol](../game/ui/ink.gd), an accessible name and a tooltip. Preserve keyboard focus and distinguish selected, focused, pressed, disabled and hovered controls in both palettes.

Before shipping a new button, try its longest translated label in every state. For a text action such as **Place nearby** and **Remove**, pass both translated labels to `U.reserve_labels` so it can measure them again when a theme changes. Keep the hit area and icon column fixed when a label, counter or check mark changes. If two actions compete for emphasis, ask which one advances the current task. Give that action priority and put alternatives beside their targets.

### 4. Keep the target still

| Change | Stock behavior |
| --- | --- |
| Hover or release | Tint over 120 ms without resizing |
| Press | Respond over 70 ms, cancel cleanly on drag-out |
| Page change | Reveal the new body over at most 160 ms, keeping the frame stable |
| Edit HUD needs more room | Move the far edge over 240 ms and restore it on return |
| Change a value | Update the value, mark and preview in place |

Respect Reduce motion, the configured UI speed and the HUD's Instant transition. Interrupt the previous tween when the player reverses direction. Never wait for an animation before accepting the next input. Check [HUD motion](../game/ui/hud_motion.gd) and [Paint](../game/ui/paint.gd) before adding another timing.

Test a slow pointer as well as a quick one. A hint should leave its control, its neighbors and the route between them clear. The [widget column](../game/ui/hud_widgets.gd) puts the clock hint above Collapse, or alongside a tall stack with space for the resize handle.

## How to review a change

Review one journey at a time. Start with no prior knowledge of the destination. Find it by browsing, repeat with search and use Back all the way to the starting screen. Repeat with a pointer and with Tab, arrow keys, Enter and Escape.

1. **Find the control.** The name and icon should predict what happens. Search must respect availability and managed settings. Test one unavailable plugin and one read-only setting.
2. **Make the change.** Watch the edges of the frame and the target under the pointer. Try reversing a transition halfway through, dragging off a pressed button, toggling twice quickly and changing the theme while the page is open.
3. **Get back safely.** Open the confirmation, cancel it with Escape, then activate its caller again. The player should never have to dismiss two copies of one editor. A confirmation must prevent clicks and keyboard input from reaching its background.
4. **Stress the layout.** Check 1920 × 1080 and 1000 × 654 in light and dark, a short window, enlarged controls, the longest translated label and a shortcut with every modifier. Inspect focus, cropped icons and the scrollbar. The player should be able to read long labels from the full tooltip or accessible name when space runs out.
5. **Check motion preferences.** Repeat at normal speed, with Reduce motion and with Instant. The result and keyboard focus should be the same in each case.

For regression coverage, run [the game suites](../tests/README.md), [the offline preview](ui-preview/README.md) and [the paired capture audit](ui-preview/README.md#capture-game-and-guide-pixels-together). Use a temporary profile and the same input fixtures for comparisons.

## Evidence and limits

The scores above describe the journeys. The following measurements check specific failure modes. They do not measure how long a new player takes to learn Nooked.

| Check | What we found |
| --- | --- |
| Small control labels | At 1000 × 654, 27 of 197 matched light cases and 26 of 196 matched dark cases previously had a labeled control below the audit's 10 px review threshold. None did in the new build. The smallest recorded size rose from 8.75 to 10 physical pixels. This check covers the controls exposed by the capture tools. It excludes static text and the component guide's demonstrations of the smallest presets. |
| Names for controls | Four compact cases in each appearance previously had a fully visible control without a label or accessible name. The new native captures had none. This check does not test the experience with a screen reader. |
| Pointer targets | During the first revision, 2,628 native hovers across 112 starting states kept their original hit areas. On the final menu we repeated 183 hovers across 22 states for each size and appearance. All 732 targets had names, received the pointer and kept their position and size after 160 ms. |
| Layout stability | In a 1600 × 960 recording at 60 fps, the Settings frame kept both edges fixed across 91 frames around changing Footsteps. The Customize frame kept both edges fixed across 77 frames around finish changes. Opening Edit HUD moved the right edge by 280 px and kept the left edge fixed. Each direction showed 12 distinct edge changes without overshoot. |
| Interrupted changes | Switching corners during a fade keeps the current opacity. Paging affects only the result grid. Typing during the fade shows fully opaque results immediately. Switching to Widgets with Reduce motion enabled skips the transition. |
| Delayed hints | After hovering the clock for 150 ms, 900 ms or 1.5 s, a pointer could move directly to Collapse in both desktop and compact layouts. The earlier build missed that target at the two longer delays. The [widget test](../tests/game/hud_widgets_test.gd) also checks that the hint clears a stack with the printer and system monitor. |
| Control layout | We compared 39 paths across Settings, plugins, key bindings, Pockets and the HUD in both appearances and both sizes. All 3,572 named control rectangles across the 156 pairs matched exactly between native Godot and the Web export. Pixel rendering still varies. |
| Safe cancellation | The plugin test opens removal with a live package and exercises Cancel, Escape and Back. Each path restores focus to the original button and retains the scroll position and enabled state. A separate step confirms removal and checks that the installed package is gone. |
| Translations | All 5,066 source messages passed the catalog checks in English, Brazilian Portuguese and Simplified Chinese. We also exercised Settings, HUD decisions and plugin search with enlarged text and controls at 1000 × 654. These checks cover missing entries, placeholder consistency and accidental untranslated strings. A fluent speaker should still review voice and nuance. |

The [case manifest](../scripts/ui_pixels_cases.json) records actions, expected states and any reason a case has only one side. We captured the game and the HTML guide in light and dark at 1920 × 1080 and 1000 × 654. On WSL, the private Sway output used Pixman. Godot used Forward+ with Vulkan. We used report mode to inspect differences. Browser text rendering, sample apps, available files, plugin content and some control geometry differ. The HTML guide is a working example. For exact control bounds, compare the native game with the exported Godot Web build using [the hover sweep](ui-preview/README.md#capture-game-and-guide-pixels-together).

## Kitt's ears and walk

The [courier source and export checks](../scripts/people/README.md#kitt) cover the head, ears and neck together. The old source had intersecting surfaces. The reduction for the game also created edges where the surface joined incorrectly. The repaired source forms a closed mesh with 22,993 quads. All 1,520 ear vertices follow the Head bone and stay fixed during facial expressions.

| Geometry at rest | Earlier | Revised |
| --- | ---: | ---: |
| Intersecting triangle pairs in the source | 239 | 0 |
| Intersecting triangle pairs after reduction | 156 | 0 |
| Non-manifold edges after reduction | 21 | 0 |

The [exporter](../scripts/people/courier.py) protects the ear folds and visible facial loops during reduction. We also sampled each of the 12 expression keys at four strengths and checked 280 blended expressions on the reduced mesh. None of those samples showed an intersection. An independent check of the exported skin found 29 joints and 5,244 skinned vertices. Every vertex had a unit weight sum. All 87 tracks in the portal animation had 73 ordered samples. The [character test](../tests/game/people_test.gd) checks that the imported skin uses valid joints and normalized weights.

At heel strike the old leg solver approached full extension, causing the knee to snap. The [updated gait](../game/world/people/gait.gd) keeps a little bend, eases into the reach limit, and reduces side-to-side motion for Kitt. Residents share the leg solver. We checked seating, typing, gestures, visitors and transitions as well as straight travel.

| Flat-ground sample | Walk at 2.94 m/s | Run at 5.45 m/s |
| --- | ---: | ---: |
| Peak knee rotation speed | 4,583 → 751 °/s | 7,023 → 1,110 °/s |
| Vertical head travel | 50.62 → 24.28 mm | 78.41 → 33.85 mm |
| Largest gap under the lower shoe | 43.82 → 9.74 mm | 74.29 → 22.02 mm |

Each speed was sampled 480 times at 240 Hz after warm-up. The last row takes the smaller shoe-to-ground distance at each sample, then reports its maximum. A short airborne phase is expected at speed. These figures describe the sampled strides, with terrain and turns covered separately in game tests.
