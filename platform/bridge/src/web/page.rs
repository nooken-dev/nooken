//! Commands for an active or side-by-side reference page.

use std::{path::Path, sync::mpsc::Sender};
use wry::{WebView, WebViewExtWindows};

use super::{Browser, Clipping, Notice, Tab, command::Direction, destination, errmsg, is_http, native, origin};

/// Identifies the pane that receives a page command.
#[derive(Clone, Copy)]
pub(super) enum PagePane {
    /// The selected tab in the main browser window.
    Active,
    /// The tab displayed beside the selected tab.
    Reference,
}

impl PagePane {
    /// Returns the fixture output name for this pane.
    #[cfg(debug_assertions)]
    const fn capture_filename(self) -> &'static str {
        match self {
            Self::Active => "browser.png",
            Self::Reference => "reference.png",
        }
    }
}

/// Action to perform once the target pane has a live controller.
pub(super) enum PageCommand<'argument> {
    /// Navigate to an address or search for the given terms.
    Navigate(&'argument str),
    /// Capture the pane for visual tests.
    #[cfg(debug_assertions)]
    Capture,
    /// Click the focused browser fixture.
    #[cfg(debug_assertions)]
    ClickFixture,
    /// Drop test assets into the browser fixture.
    #[cfg(debug_assertions)]
    DropFixture(&'argument str),
    /// Start searching a page for text.
    Find(&'argument str, SearchCase),
    /// Select the next or previous search result.
    FindStep(Direction),
    /// Clear the active text search.
    EndFind,
    /// Leave Chromium's fullscreen media state.
    ExitFullscreen,
    /// Stop page navigation.
    Stop,
    /// Open Chromium's developer tools for this page.
    DeveloperTools,
    /// Apply a current-site management request.
    SiteControl(&'argument str),
    /// Send selected text to the destination chosen in the game.
    Clip(Result<ClippingDestination, &'static str>),
    /// Open the page's print dialog.
    Print,
    /// Export the page as a PDF file.
    SavePdf,
    /// Focus the page's `WebView`.
    Focus,
    /// Return focus to the parent window.
    FocusAddress,
    /// Navigate back in the tab's history.
    Back,
    /// Navigate forward in the tab's history.
    Forward,
    /// Reload the current page.
    Reload,
    /// Change the magnification for the current site.
    Zoom(ZoomChange),
}

impl<'argument> PageCommand<'argument> {
    /// Maps the page operation and argument to a typed command.
    ///
    /// The caller reports an unrecognized operation only after checking that the pane has a live view.
    pub(super) fn parse(operation: &str, argument: &'argument str) -> Option<Self> {
        Some(match operation {
            "go" => Self::Navigate(argument),
            #[cfg(debug_assertions)]
            "capture" => Self::Capture,
            #[cfg(debug_assertions)]
            "qa_click" => Self::ClickFixture,
            #[cfg(debug_assertions)]
            "qa_drop" => Self::DropFixture(argument),
            "find" => Self::Find(argument, SearchCase::Ignore),
            "find_case" => Self::Find(argument, SearchCase::Match),
            "find_next" => Self::FindStep(Direction::Forward),
            "find_prev" => Self::FindStep(Direction::Backward),
            "unfind" => Self::EndFind,
            "exit_full" => Self::ExitFullscreen,
            "stop" => Self::Stop,
            "devtools" => Self::DeveloperTools,
            "site_control" => Self::SiteControl(argument),
            "clip" => Self::Clip(ClippingDestination::parse(argument)),
            "print" => Self::Print,
            "save_pdf" => Self::SavePdf,
            "focus" => Self::Focus,
            "address" => Self::FocusAddress,
            "back" => Self::Back,
            "forward" => Self::Forward,
            "reload" => Self::Reload,
            "larger" => Self::Zoom(ZoomChange::Increase),
            "smaller" => Self::Zoom(ZoomChange::Decrease),
            "normal" => Self::Zoom(ZoomChange::Reset),
            _ => return None,
        })
    }
}

/// Whether a text search respects letter case.
pub(super) enum SearchCase {
    /// Match text with either case.
    Ignore,
    /// Require the capitalization supplied in the search query.
    Match,
}

impl SearchCase {
    /// Supplies `WebView2`'s case-sensitive search option.
    const fn is_sensitive(&self) -> bool {
        matches!(self, Self::Match)
    }
}

/// Relative zoom change requested by browser controls.
pub(super) enum ZoomChange {
    /// Magnify the content one step.
    Increase,
    /// Shrink the content one step.
    Decrease,
    /// Restore the default scale.
    Reset,
}

impl ZoomChange {
    /// Calculates the new zoom factor within the browser's supported range.
    fn factor(&self, current: f64) -> f64 {
        match self {
            Self::Increase => current + 0.1,
            Self::Decrease => current - 0.1,
            Self::Reset => 1.0,
        }
        .clamp(0.5, 2.5)
    }
}

/// Game surface that can receive selected text from a browser page.
#[derive(Clone, Copy, serde::Serialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum ClippingDestination {
    /// The corner's research board.
    Board,
    /// The Codex prompt.
    Codex,
    /// The corner's notes.
    Notes,
    /// The agent chat dock.
    Dock,
}

impl ClippingDestination {
    /// Reads the receiver name sent with the clipping command.
    ///
    /// # Errors
    ///
    /// Rejects destinations the game cannot receive.
    fn parse(receiver: &str) -> Result<Self, &'static str> {
        match receiver {
            "board" => Ok(Self::Board),
            "codex" => Ok(Self::Codex),
            "notes" => Ok(Self::Notes),
            "dock" => Ok(Self::Dock),
            _ => Err("Unknown destination for this clipping."),
        }
    }
}

impl Browser {
    /// Issues a command against the live tab in the requested pane.
    ///
    /// # Errors
    ///
    /// Reports missing or unloaded tabs before unknown commands and invalid payloads. Navigation,
    /// scripts and other `WebView` operations can fail after the tab is found.
    pub(super) fn page_command(&mut self, pane: PagePane, command: Option<PageCommand<'_>>, root: &Path) -> Result<(), String> {
        let tab = match pane {
            PagePane::Active => self.tabs.get_mut(self.current).ok_or("Open a tab first.")?,

            PagePane::Reference => {

                let reference_id = self.reference.ok_or("Choose a reference tab.")?;

                self.tabs
                    .iter_mut()
                    .find(|tab| tab.id == reference_id)
                    .ok_or("That tab has closed.")?

            }
        };

        let view = tab.view.as_ref().ok_or("Select this tab to load it.")?;

        match command.ok_or("Unknown browser command.")? {
            PageCommand::Navigate(address) => {

                let url = destination(address, self.provider)?;

                view.load_url(&url).map_err(errmsg)?;
                tab.url = url;
                tab.site.clear();
                tab.loading = true;

            }

            #[cfg(debug_assertions)]
            PageCommand::Capture => crate::capture::take(view, &root.join(pane.capture_filename()))?,
            #[cfg(debug_assertions)]
            PageCommand::ClickFixture => native::click_fixture(view)?,
            #[cfg(debug_assertions)]
            PageCommand::DropFixture(samples) => native::drop_samples(view, root, samples)?,
            PageCommand::Find(query, case) => tab.search.begin(view, query, case.is_sensitive()).map_err(errmsg)?,
            PageCommand::FindStep(direction) => tab.search.next(direction.is_forward()).map_err(errmsg)?,
            PageCommand::EndFind => tab.search.end(),
            PageCommand::ExitFullscreen => view
                .evaluate_script("if(document.fullscreenElement)document.exitFullscreen()")
                .map_err(errmsg)?,

            PageCommand::Stop => {

                // SAFETY: controller and view share the game's main thread.
                unsafe { view.webview().Stop() }.map_err(errmsg)?;
                tab.loading = false;

            }

            PageCommand::DeveloperTools => {
                // SAFETY: the user selected a live internet tab on this UI thread.
                unsafe { view.webview().OpenDevToolsWindow() }.map_err(errmsg)?;
            }

            PageCommand::SiteControl(request) => {

                if matches!(pane, PagePane::Reference) || !self.visible || self.clearing.is_some() || tab.loading {
                    return Err("Open a page and let it finish loading first.".into());
                }

                crate::site::run(view, tab.id, request, self.tx.clone())?;

            }

            PageCommand::Clip(receiver) => tab.clip(view, receiver, &self.workspace, &self.clips.0)?,
            PageCommand::Print => view.print().map_err(errmsg)?,

            PageCommand::SavePdf => {

                if self.printing > 0 {
                    return Err("Wait for the current page to finish printing.".into());
                }

                if tab.loading {
                    return Err("Wait for this page to finish loading.".into());
                }

                native::print_pdf(view, root, &tab.title, self.workspace.clone(), self.tx.clone())?;
                self.printing += 1;

            }

            PageCommand::Focus => view.focus().map_err(errmsg)?,
            PageCommand::FocusAddress => view.focus_parent().map_err(errmsg)?,
            PageCommand::Back => view.go_back().map_err(errmsg)?,
            PageCommand::Forward => view.go_forward().map_err(errmsg)?,
            PageCommand::Reload => view.reload().map_err(errmsg)?,

            PageCommand::Zoom(change) => {

                tab.zoom = change.factor(tab.zoom);
                view.zoom(tab.zoom).map_err(errmsg)?;
                tab.site = origin(&tab.url);

                if !tab.site.is_empty() {
                    let _ = self.tx.send(Notice::Scale(tab.profile.clone(), tab.site.clone(), tab.zoom));
                }

            }
        }

        Ok(())
    }
}

impl Tab {
    /// Reads the selection from this page and queues it with the tab's identity and chosen destination.
    ///
    /// # Errors
    ///
    /// Requires a loaded HTTP(S) page, a valid clipping destination and a successful native script call.
    fn clip(
        &self,
        view: &WebView,
        receiver: Result<ClippingDestination, &'static str>,
        workspace: &str,
        sender: &Sender<Clipping>,
    ) -> Result<(), String> {
        if self.loading || !is_http(&self.url) {
            return Err("Let this page finish opening.".into());
        }

        let receiver = receiver?;
        let source = self.id;
        let workspace = workspace.to_owned();
        let url = self.url.clone();
        let title = self.title.clone();
        let sender = sender.clone();

        // The page only supplies text. The native tab owns its identity and destination.
        view.evaluate_script_with_callback(
            r#"(() => {try {const a = document.activeElement; if (a && (a.tagName==="INPUT" || a.tagName==="TEXTAREA")) return ""; return String(window.getSelection() || "").trim().slice(0,12000)} catch {return ""}})()"#,
            move |value| {

                let text = serde_json::from_str::<String>(&value)
                    .unwrap_or_default()
                    .chars()
                    .filter(|&character| character != '\0')
                    .take(12_000)
                    .collect();

                let _ = sender.send(Clipping {
                    source,
                    workspace: workspace.clone(),
                    url: url.clone(),
                    title: title.clone(),
                    receiver,
                    text,
                });

            },
        )
        .map_err(errmsg)
    }
}
