//! Interpret canonical shortcuts identically after either native remapping or stock prefix handling.

use godot::builtin::Vector2;
use godot::obj::EngineEnum;

use super::{Chord, Commands, Key, Mask, Page};

/// Keyboard context after the UI has had the opportunity to intercept the event.
#[derive(Clone, Copy, Default)]
pub(super) struct Context {
    /// A desktop is visible, including a desktop with no selected window.
    pub(super) showing: bool,
    /// The user is operating an app, possibly through its screen in the world.
    pub(super) using: bool,
    /// A palette owns regular editing keys.
    pub(super) palette: bool,
}

/// Distinct policies for an app switch when there is no eligible local application.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Empty {
    /// The alternate cycling shortcut opens the desktop when there are no apps.
    Open,
    /// Reserved desktop shortcuts do nothing on an empty page.
    Consume,
    /// An ordinary Alt+Tab can fall through to the host.
    Pass,
}

/// A launch resolves the appropriate computer and browser in the scene.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum App {
    /// Start a shell on the selected computer.
    Terminal,
    /// Use its configured default browser.
    Browser,
    /// Open the file manager or the game's drawer.
    Files,
    /// Open a text editor.
    Editor,
    /// Open a calculator.
    Calculator,
    /// Start T3 Code.
    Agent,
}

/// A selected effect. No client, node, or launcher is called while the seat is borrowed.
#[derive(Debug, PartialEq)]
pub(super) enum Command {
    /// Continue normal game or app routing.
    Ignore,
    /// Reserve the press without repeating a one-shot effect.
    Consume,
    /// Switch to, move to, or send to a numbered workspace.
    Page {
        /// A validated one-based page number.
        page: Page,
        /// Move the selected window along with the command.
        moving: bool,
        /// Follow the moved window to its new page.
        follow: bool,
    },
    /// Return to the previously visited workspace.
    Previous,
    /// Move between occupied pages.
    CyclePage(i64),
    /// Cycle the dock in its current display order.
    CycleApp(i64, Empty),
    /// Focus a screen from the island, using the visor's projection when available.
    FocusWorld(Vector2),
    /// Shift a spatial screen within the visor.
    Nudge(Vector2),
    /// Select a neighboring tile or exchange it with the focused one.
    Tile(Vector2, bool),
    /// Resize one dimension by a signed number of physical pixels.
    Resize {
        /// Shift selects the height axis.
        height: bool,
        /// Signed increment, after applying the chosen granularity.
        amount: i64,
    },
    /// Leave the focused app.
    Back,
    /// Show the desktop overview.
    Screens,
    /// Toggle feed statistics.
    Stats,
    /// Toggle fullscreen for the host itself.
    GameFullscreen,
    /// Open the keyboard shortcuts palette.
    Shortcuts,
    /// Open the shortcut listing from within the launcher.
    LauncherShortcuts,
    /// Make the launcher follow work focus.
    FollowFocus,
    /// Toggle work focus on the current computer.
    WorkFocus,
    /// Advance through layout picker choices.
    Layout(i64),
    /// Launch a program for the current owner.
    Launch(App),
    /// Send a supported editing command to the application.
    Edit(Key),
    /// Suspend the selected client.
    Minimize,
    /// Request an application close.
    Close,
    /// Toggle space-filling presentation, opening the screen first if necessary.
    Fullscreen,
    /// Send the client's own fullscreen command.
    ClientFullscreen,
    /// Maximize within the work area.
    Maximize,
    /// Save or restore a scrolling column's width.
    Width(bool),
    /// Flip the next split or toggle stacking.
    Flip,
    /// Toggle floating placement.
    Float,
}

impl Commands {
    /// Alt+Tab is distinct from Super+Tab and cannot use the right-side text modifier.
    pub(super) fn switcher(&self, chord: Chord) -> bool {
        chord.key == Key::TAB && chord.has(Mask::ALT) && !chord.has(Mask::META) && !chord.has(Mask::CTRL) && !self.right_alt
    }

    /// The physical number row and resize keys retain their positions on international layouts.
    pub(super) fn stock(&self, mut chord: Chord, physical: i64, unicode: i64, context: Context, repeat: bool) -> Command {
        if self.switcher(chord) && !context.palette {
            return Command::CycleApp(chord.step(), Empty::Pass);
        }
        let alias = !chord.has(Mask::META);
        if alias && !self.left_alt && unicode >= 32 && physical != i64::from(Key::SPACE.ord()) {
            return Command::Ignore;
        }
        let position = Chord::decode(physical).key;
        if matches!(position, Key::MINUS | Key::EQUAL) || page_for(position).is_some() {
            chord.key = position;
        }
        if !alias && !context.palette && context.using && chord.plain() && matches!(chord.key, Key::A | Key::C | Key::V | Key::X) {
            return if repeat { Command::Consume } else { Command::Edit(chord.key) };
        }
        chord.without_prefix(alias).action(context, alias, repeat)
    }
}

impl Chord {
    /// Control+F8 enters the app switcher even while the player is in the world.
    pub(super) fn cycle_shortcut(self) -> Command {
        if self.key == Key::F8 && self.has(Mask::CTRL) && !self.has(Mask::META | Mask::ALT) {
            Command::CycleApp(self.step(), Empty::Open)
        } else {
            Command::Ignore
        }
    }

    /// Strip the synthetic Ctrl+Alt prefix without stripping real modifiers from Super chords.
    fn without_prefix(mut self, alias: bool) -> Self {
        if alias {
            self.modifiers = if self.has(Mask::SHIFT) { Mask::SHIFT } else { Mask::default() };
        }
        self
    }

    /// Only Shift, Alt and Control affect the logical command after prefix resolution.
    fn plain(self) -> bool {
        !self.has(Mask::SHIFT | Mask::ALT | Mask::CTRL)
    }

    /// Shift reverses either cycling direction.
    fn step(self) -> i64 {
        if self.has(Mask::SHIFT) { -1 } else { 1 }
    }

    /// Binding IDs retain semantic actions even when the configured physical chord changes.
    pub(super) fn bound(self, binding: &str, context: Context, repeat: bool) -> Command {
        match binding {
            "cycle" | "next" => Command::CycleApp(1, Empty::Consume),
            "reverse" | "prev" => Command::CycleApp(-1, Empty::Consume),
            "select_all" | "copy" | "cut" | "paste" if context.using => Command::Edit(self.key),
            "select_all" | "copy" | "cut" | "paste" => Command::Consume,
            _ => self.action(context, false, repeat),
        }
    }

    /// A launcher with a search query reserves typing while still exposing the shortcut index.
    pub(super) fn launcher(self, alias: bool, empty: bool) -> Command {
        let chord = self.without_prefix(alias);
        if chord.shortcuts(alias) {
            return Command::LauncherShortcuts;
        }
        if !empty {
            return Command::Ignore;
        }
        if chord.key == Key::P && chord.plain() {
            return Command::FollowFocus;
        }
        if !chord.has(Mask::ALT) {
            if let Some(application) = chord.launch() {
                return Command::Launch(application);
            }
            if let Some(command) = chord.workspace(false) {
                return command;
            }
        }
        Command::Ignore
    }

    /// The alias uses slash because Ctrl+Alt+K already opens the launcher.
    fn shortcuts(self, alias: bool) -> bool {
        self.plain() && self.key == if alias { Key::SLASH } else { Key::K }
    }

    /// A launch chord is meaningful even without an active desktop or window.
    fn launch(self) -> Option<App> {
        let shift = self.has(Mask::SHIFT);
        let ctrl = self.has(Mask::CTRL);
        match self.key {
            Key::ENTER | Key::KP_ENTER if ctrl => Some(App::Agent),
            Key::ENTER | Key::KP_ENTER if shift => Some(App::Browser),
            Key::ENTER | Key::KP_ENTER => Some(App::Terminal),
            Key::A if shift => Some(App::Agent),
            Key::F if shift && !ctrl => Some(App::Files),
            Key::B if shift && !ctrl => Some(App::Browser),
            Key::N if shift && !ctrl => Some(App::Editor),
            Key::Q if shift && !ctrl => Some(App::Calculator),
            _ => None,
        }
    }

    /// Workspace shortcuts consume repeats but never step through multiple pages on a held key.
    fn workspace(self, repeat: bool) -> Option<Command> {
        let shift = self.has(Mask::SHIFT);
        let alt = self.has(Mask::ALT);
        let ctrl = self.has(Mask::CTRL);
        let command = if self.key == Key::TAB && !alt {
            if ctrl { Command::Previous } else { Command::CyclePage(self.step()) }
        } else if !ctrl && (!alt || shift) {
            Command::Page {
                page: page_for(self.key)?,
                moving: shift,
                follow: !alt,
            }
        } else {
            return None;
        };
        Some(if repeat { Command::Consume } else { command })
    }

    /// Horizontal focus follows dock order. Vertical movement retains the layout's spatial ranking.
    fn direction(self, context: Context, repeat: bool) -> Option<Command> {
        let step = match self.key {
            Key::LEFT => Vector2::LEFT,
            Key::RIGHT => Vector2::RIGHT,
            Key::UP => Vector2::UP,
            Key::DOWN => Vector2::DOWN,
            _ => return None,
        };
        let shift = self.has(Mask::SHIFT);
        Some(match (context.showing, shift) {
            (_, false) if repeat => Command::Consume,
            (false, false) => Command::FocusWorld(step),
            (false, true) if context.using => Command::Nudge(step),
            (false, true) => Command::Consume,
            (true, false) if self.key == Key::LEFT => Command::CycleApp(-1, Empty::Consume),
            (true, false) if self.key == Key::RIGHT => Command::CycleApp(1, Empty::Consume),
            (true, _) => Command::Tile(step, shift),
        })
    }

    /// Select a canonical shortcut after the active input path resolves its prefix and repeat policy.
    fn action(self, context: Context, alias: bool, repeat: bool) -> Command {
        if let Some(command) = self.workspace(repeat) {
            return command;
        }
        let shift = self.has(Mask::SHIFT);
        let alt = self.has(Mask::ALT);
        let ctrl = self.has(Mask::CTRL);
        if !alt
            && !ctrl
            && let Some(command) = self.direction(context, repeat)
        {
            return command;
        }
        if matches!(self.key, Key::MINUS | Key::EQUAL | Key::PLUS) {
            if !context.showing {
                return Command::Consume;
            }
            let increment = if alt {
                25
            } else if ctrl {
                300
            } else {
                100
            };
            return Command::Resize {
                height: shift,
                amount: if self.key == Key::MINUS { -increment } else { increment },
            };
        }
        if repeat {
            return Command::Ignore;
        }
        if self.key == Key::ESCAPE && shift && !ctrl && !alt && (context.using || context.showing) {
            return Command::Back;
        }
        if self.shortcuts(alias) {
            return Command::Shortcuts;
        }
        if self.plain() {
            match self.key {
                Key::F8 => return Command::Screens,
                Key::F9 => return Command::Stats,
                Key::F11 => return Command::GameFullscreen,
                Key::P => return Command::WorkFocus,
                _ => {}
            }
        }
        if self.key == Key::L && !shift && !ctrl {
            return Command::Layout(if alt { -1 } else { 1 });
        }
        if !alt && let Some(application) = self.launch() {
            return Command::Launch(application);
        }
        if shift || !context.using {
            return Command::Ignore;
        }
        match self.key {
            Key::F if context.showing && ctrl => Command::ClientFullscreen,
            Key::F if context.showing && alt => Command::Maximize,
            Key::HOME if context.showing && !ctrl => Command::Width(alt),
            _ if alt || ctrl => Command::Ignore,
            Key::F => Command::Fullscreen,
            Key::J if context.showing => Command::Flip,
            Key::T if context.showing => Command::Float,
            Key::M => Command::Minimize,
            Key::W | Key::Q => Command::Close,
            _ => Command::Ignore,
        }
    }
}

/// The zero key denotes the tenth page.
fn page_for(key: Key) -> Option<Page> {
    let digit = key.ord() - Key::KEY_0.ord();
    match digit {
        0 => Page::new(10),
        1..=9 => Page::new(i64::from(digit)),
        _ => None,
    }
}
