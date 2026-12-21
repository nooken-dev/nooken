//! Wire command parsing and dispatch for the Windows browser.

use std::{
    num::{NonZeroUsize, ParseIntError},
    path::Path,
};

use serde_json::Value;
use wry::WebViewBuilder;

use super::{
    Browser, SearchProvider, SiteZoom, errmsg, game_window, native, origin,
    page::{PageCommand, PagePane},
    presentation::PictureInPictureCommand,
    rect,
};

use crate::downloads::DownloadAction;

#[cfg(debug_assertions)]
use super::presentation::VideoProbe;

#[cfg(test)]
mod tests;

/// Selects the command family and, for a page operation, the target pane.
enum Command<'argument> {
    /// An operation that does not update the main pane's layout.
    Window(WindowCommand<'argument>),
    /// An operation on the browser or its tab collection.
    Browser(BrowserCommand<'argument>),
    /// An operation that needs a live page, including the unknown-operation case.
    Page {
        /// The pane selected by the wire command prefix.
        pane: PagePane,
        /// Unrecognized names are reported after validating the target pane.
        action: Option<PageCommand<'argument>>,
    },
}

impl<'argument> Command<'argument> {
    /// Classifies a wire operation, including the reference pane prefix and debug-only commands.
    fn parse(operation: &str, argument: &'argument str) -> Self {
        if let Some(operation) = operation.strip_prefix("ref_") {
            return Self::Page {
                pane: PagePane::Reference,
                action: PageCommand::parse(operation, argument),
            };
        }

        if let Some(command) = WindowCommand::parse(operation, argument) {
            Self::Window(command)
        } else if let Some(command) = BrowserCommand::parse(operation, argument) {
            Self::Browser(command)
        } else {
            Self::Page {
                pane: PagePane::Active,
                action: PageCommand::parse(operation, argument),
            }
        }
    }

    /// Whether the supplied handle may be used to initialize the main browser window.
    fn may_bind_main_window(&self) -> bool {
        match self {
            Self::Window(WindowCommand::PictureInPicture(command)) => command.may_bind_main_window(),
            _ => true,
        }
    }

    /// Whether the operation supplies new bounds for the main pane.
    fn uses_main_bounds(&self) -> bool {
        matches!(
            self,
            Self::Browser(_)
                | Self::Page {
                    pane: PagePane::Active,
                    ..
                }
        )
    }

    /// Whether the resulting status includes tab summaries for other workspaces.
    fn reports_other_tabs(&self) -> bool {
        matches!(self, Self::Window(WindowCommand::OtherTabs | WindowCommand::ReceiveTab(_)))
    }
}

/// Commands that run without updating the main browser bounds.
enum WindowCommand<'argument> {
    /// List tabs in other workspaces alongside the current state.
    OtherTabs,
    /// Move a parked tab according to the supplied JSON descriptor.
    ReceiveTab(&'argument str),
    /// Toggle mute for the requested native tab ID.
    ToggleMute(Result<u32, ParseIntError>),
    /// Open or detach a comparison tab.
    Reference(&'argument str),
    /// Move or resize a tab between browser windows.
    PictureInPicture(PictureInPictureCommand),
    /// Poll playback details for an isolated video fixture.
    #[cfg(debug_assertions)]
    Probe(VideoProbe),
}

impl<'argument> WindowCommand<'argument> {
    /// Identifies window commands before standard main-pane layout and page lookup.
    fn parse(operation: &str, argument: &'argument str) -> Option<Self> {
        Some(match operation {
            "other_tabs" => Self::OtherTabs,
            "receive_tab" => Self::ReceiveTab(argument),
            "mute" => Self::ToggleMute(argument.parse()),
            "reference" => Self::Reference(argument),
            "pip" => Self::PictureInPicture(PictureInPictureCommand::Float),
            "pip_resize" => Self::PictureInPicture(PictureInPictureCommand::Resize),
            "pip_back" => Self::PictureInPicture(PictureInPictureCommand::Return),
            #[cfg(debug_assertions)]
            "qa_media_probe" => Self::Probe(VideoProbe::Selected),
            #[cfg(debug_assertions)]
            "qa_pip_probe" => Self::Probe(VideoProbe::Floating),
            _ => return None,
        })
    }
}

/// Commands that target browser state after the normal layout update.
enum BrowserCommand<'argument> {
    /// Reopen the selected tab or create the first tab from the address.
    Show(&'argument str),
    /// Open a new tab.
    New(&'argument str),
    /// Restore saved tabs from the workspace JSON.
    Restore(&'argument str),
    /// Hide the desktop browser view.
    Hide,
    /// Poll the current state after applying any new bounds.
    Status,
    /// Load the saved zoom preferences for the active profile.
    Zooms(&'argument str),
    /// Set the provider used for non-address text in the address bar.
    Provider(SearchProvider),
    /// Apply an action to an active transfer by ID.
    Download(DownloadAction, &'argument str),
    /// Release all tabs, downloads and browser profiles.
    Shutdown,
    /// Select a work corner with the requested sign-in scope.
    Workspace(&'argument str, SignInScope),
    /// Clear website data in the active profile.
    Forget,
    /// Select the specified zero-based tab index.
    SelectTab(Result<usize, ParseIntError>),
    /// Toggle whether a tab is kept in the pinned group.
    TogglePin(Result<usize, ParseIntError>),
    /// Move a tab from one index to another.
    MoveTab(Result<(usize, usize), String>),
    /// Close a tab, using the selected one when the supplied index cannot be parsed.
    CloseTab(Option<usize>),
    /// Cycle through the current deck in the requested direction.
    CycleTab(Direction),
}

impl<'argument> BrowserCommand<'argument> {
    /// Maps browser-wide wire operations and preserves a parse error until after layout.
    fn parse(operation: &str, argument: &'argument str) -> Option<Self> {
        Some(match operation {
            "show" => Self::Show(argument),
            "new" => Self::New(argument),
            "restore" => Self::Restore(argument),
            "hide" => Self::Hide,
            "resize" | "status" => Self::Status,
            "zooms" => Self::Zooms(argument),
            "provider" => Self::Provider(SearchProvider::from_label(argument)),
            "pause_download" => Self::Download(DownloadAction::Pause, argument),
            "cancel_download" => Self::Download(DownloadAction::Cancel, argument),
            "resume_download" => Self::Download(DownloadAction::Resume, argument),
            "shutdown" => Self::Shutdown,
            "workspace" => Self::Workspace(argument, SignInScope::Shared),
            "workspace_local" => Self::Workspace(argument, SignInScope::Separate),
            "forget" => Self::Forget,
            "tab" => Self::SelectTab(argument.parse()),
            "pin_tab" => Self::TogglePin(argument.parse()),
            "move_tab" => Self::MoveTab(parse_tab_move(argument)),
            "close" => Self::CloseTab(argument.parse().ok()),
            "next" => Self::CycleTab(Direction::Forward),
            "previous" => Self::CycleTab(Direction::Backward),
            _ => return None,
        })
    }
}

/// Whether a work corner uses the original browser profile or a local one.
enum SignInScope {
    /// Use the shared island sign-ins.
    Shared,
    /// Use sign-ins belonging to the selected corner.
    Separate,
}

impl SignInScope {
    /// Resolves the profile key used to open tabs in the corner.
    ///
    /// # Errors
    ///
    /// Separate sign-ins require a work corner.
    fn profile_key(self, workspace: &str) -> Result<&str, String> {
        match self {
            Self::Shared => Ok(""),
            Self::Separate if !workspace.is_empty() => Ok(workspace),
            Self::Separate => Err("Choose a work corner first.".into()),
        }
    }
}

/// Direction used for cycling tabs or matches in a text search.
pub(super) enum Direction {
    /// Move to the next tab or match.
    Forward,
    /// Move to the preceding tab or match.
    Backward,
}

impl Direction {
    /// Provides `WebView2`'s forward-search flag.
    pub(super) const fn is_forward(&self) -> bool {
        matches!(self, Self::Forward)
    }

    /// Computes the wrapped neighbor of the current tab in a nonempty deck.
    fn neighbor(&self, current: usize, count: NonZeroUsize) -> usize {
        let count = count.get();

        let displacement = match self {
            Self::Forward => 1,
            Self::Backward => count - 1,
        };

        (current + displacement) % count
    }
}

/// Reads the source and destination indices in a tab move payload.
///
/// # Errors
///
/// Both indices must be provided as unsigned integers separated by a comma.
fn parse_tab_move(argument: &str) -> Result<(usize, usize), String> {
    let (source, destination) = argument.split_once(',').ok_or("Select two tabs.")?;

    Ok((source.parse().map_err(errmsg)?, destination.parse().map_err(errmsg)?))
}

impl Browser {
    /// Runs a command from Godot or the desktop host and returns the current browser state.
    ///
    /// # Errors
    ///
    /// The command can fail because its argument or page is unavailable, or because a native browser operation fails.
    pub fn command(&mut self, root: &Path, window_handle: i64, operation: &str, argument: &str, bounds: [i32; 4]) -> Result<Value, String> {
        let command = Command::parse(operation, argument);

        if self.host == 0 && window_handle != 0 && command.may_bind_main_window() {

            self.host = window_handle;
            root.clone_into(&mut self.root);

        }

        if command.uses_main_bounds() {
            self.update_main_bounds(bounds)?;
        }

        let report_other_tabs = command.reports_other_tabs();

        match command {
            Command::Window(command) => match command {
                WindowCommand::OtherTabs => {}
                WindowCommand::ReceiveTab(transfer) => self.receive_tab(transfer)?,
                WindowCommand::ToggleMute(tab_id) => self.toggle_mute(tab_id.map_err(errmsg)?)?,
                WindowCommand::Reference(tab_id) => self.set_reference(tab_id, bounds)?,
                WindowCommand::PictureInPicture(command) => self.picture_in_picture(command, window_handle, bounds)?,
                #[cfg(debug_assertions)]
                WindowCommand::Probe(target) => self.probe_video(target)?,
            },

            Command::Browser(command) => self.browser_command(command, root, window_handle)?,
            Command::Page { pane, action } => self.page_command(pane, action, root)?,
        }

        let mut status = self.poll();

        if report_other_tabs {
            status["others"] = self.sleeping_decks();
        }

        Ok(status)
    }

    /// Updates the main bounds when a positive-size rectangle changes and moves the current `WebView` if open.
    ///
    /// # Errors
    ///
    /// Returns the native error if the active `WebView` cannot move to the new bounds.
    fn update_main_bounds(&mut self, bounds: [i32; 4]) -> Result<(), String> {
        if bounds[2] > 0 && bounds[3] > 0 && bounds != self.bounds {

            self.bounds = bounds;

            if let Some(view) = self.tabs.get(self.current).and_then(|tab| tab.view.as_ref()) {
                view.set_bounds(rect(bounds)).map_err(errmsg)?;
            }

        }

        Ok(())
    }

    /// Executes an operation on the current browser state after applying its bounds.
    ///
    /// # Errors
    ///
    /// Rejects invalid arguments or unavailable tabs and propagates native operation failures.
    fn browser_command(&mut self, command: BrowserCommand<'_>, root: &Path, window_handle: i64) -> Result<(), String> {
        match command {
            BrowserCommand::Show(address) if self.tabs.is_empty() => self.create(window_handle, root, address)?,
            BrowserCommand::Show(_) => self.select(self.current)?,
            BrowserCommand::New(address) => self.create(window_handle, root, address)?,
            BrowserCommand::Restore(session) => self.restore(session)?,
            BrowserCommand::Hide => self.hide(),
            BrowserCommand::Status => {}

            BrowserCommand::Zooms(preferences) => {

                let mut preferences: SiteZoom = serde_json::from_str(preferences).map_err(errmsg)?;

                preferences.retain(|key, factor| origin(key) == *key && (0.5..=2.5).contains(factor));
                self.profiles.entry(self.scope.clone()).or_default().zooms = preferences;

            }

            BrowserCommand::Provider(provider) => self.provider = provider,
            BrowserCommand::Download(action, transfer_id) => self.downloads.act(action, transfer_id)?,
            BrowserCommand::Shutdown => self.shutdown(),
            BrowserCommand::Workspace(workspace, scope) => self.switch_workspace(workspace, scope.profile_key(workspace)?)?,
            BrowserCommand::Forget => self.forget_profile(root, window_handle)?,
            BrowserCommand::SelectTab(index) => self.select(index.map_err(errmsg)?)?,
            BrowserCommand::TogglePin(index) => self.move_tab(index.map_err(errmsg)?, None)?,

            BrowserCommand::MoveTab(indices) => {

                let (source, destination) = indices?;

                self.move_tab(source, Some(destination))?;

            }

            BrowserCommand::CloseTab(index) => self.close_tab(index.unwrap_or(self.current))?,

            BrowserCommand::CycleTab(direction) => {

                let count = NonZeroUsize::new(self.tabs.len()).ok_or("Open a tab first.")?;

                self.select(direction.neighbor(self.current, count))?;

            }
        }

        Ok(())
    }

    /// Releases browser views, pending downloads and cached profiles.
    fn shutdown(&mut self) {
        self.downloads.close();
        self.detach_reference();
        self.hide();
        self.floating = None;
        self.dormant.clear();
        self.tabs.clear();
        self.cleaner = None;
        self.profiles.clear();
        self.clearing = None;
        self.workspace.clear();
        self.scope.clear();
        self.current = 0;
    }

    /// Parks the active deck and restores the next workspace when its sign-in state allows it.
    ///
    /// # Errors
    ///
    /// A workspace with live or parked tabs cannot switch sign-in profile without closing them.
    fn switch_workspace(&mut self, workspace: &str, scope: &str) -> Result<(), String> {
        let target = if self.workspace == workspace {
            self.tabs.first()
        } else {
            self.dormant.get(workspace).and_then(|deck| deck.tabs.first())
        };

        if target.is_some_and(|tab| tab.profile != scope)
            || self
                .floating
                .as_ref()
                .is_some_and(|floating| floating.origin == workspace && floating.tab.profile != scope)
        {
            return Err("Close this corner's browser tabs and picture-in-picture before switching sign-ins.".into());
        }

        scope.clone_into(&mut self.scope);

        if self.workspace != workspace {

            self.detach_reference();
            self.hide();

            // A deck whose only page is floating still owns a session.
            if !self.tabs.is_empty() || self.floating.as_ref().is_some_and(|floating| floating.origin == self.workspace) {
                self.dormant.insert(
                    self.workspace.clone(),
                    super::Deck {
                        tabs: std::mem::take(&mut self.tabs),
                        current: self.current,
                    },
                );
            }

            let incoming = self.dormant.remove(workspace).unwrap_or_default();

            self.tabs = incoming.tabs;
            self.current = incoming.current;
            workspace.clone_into(&mut self.workspace);

        }

        Ok(())
    }

    /// Starts clearing site data for the active browser profile.
    ///
    /// # Errors
    ///
    /// Clearing must not already be in progress. Creating or using the `WebView` controller can fail.
    fn forget_profile(&mut self, root: &Path, window_handle: i64) -> Result<(), String> {
        if self.clearing.is_some() {
            return Err("Already clearing site data.".into());
        }

        let controller = self
            .tabs
            .iter()
            .chain(self.dormant.values().flat_map(|deck| deck.tabs.iter()))
            .chain(self.floating.iter().map(|floating| &floating.tab))
            .filter(|tab| tab.profile == self.scope)
            .find_map(|tab| tab.view.as_ref());

        if let Some(view) = controller {
            native::clear(view, self.tx.clone()).map_err(errmsg)?;
        } else {

            // A fresh session can have persistent cookies without an open tab.
            let parent = game_window(window_handle)?;
            let profile = self.profiles.entry(self.scope.clone()).or_default().context(root, &self.scope);
            let blank = WebViewBuilder::new_with_web_context(profile)
                .with_visible(false)
                .with_focused(false)
                .with_url("about:blank")
                .build_as_child(&parent)
                .map_err(errmsg)?;

            native::clear(&blank, self.tx.clone()).map_err(errmsg)?;
            self.cleaner = Some(blank);

        }

        self.clearing = Some(self.scope.clone());
        Ok(())
    }

    /// Closes a tab and keeps the visible selection consistent with the remaining deck.
    ///
    /// # Errors
    ///
    /// Reports an invalid index in a nonempty deck or a failed selection of the replacement tab.
    fn close_tab(&mut self, index: usize) -> Result<(), String> {
        if self.tabs.is_empty() {
            return Ok(());
        }

        if index >= self.tabs.len() {
            return Err("That tab has closed.".into());
        }

        if self.reference == Some(self.tabs[index].id) {
            self.detach_reference();
        }

        let closed = self.tabs.remove(index);

        self.downloads.retire(closed.id, closed.view);

        if self.tabs.is_empty() {

            self.current = 0;
            self.visible = false;

        } else if self.current == index {

            self.current = index.min(self.tabs.len() - 1);

            if self.visible {
                self.select(self.current)?;
            }

        } else if self.current > index {
            // The active view is still visible. Re-selecting would hide the view at its old index.
            self.current -= 1;
        }

        Ok(())
    }
}
