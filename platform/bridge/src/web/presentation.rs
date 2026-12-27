//! Presenting a browser tab in its own picture-in-picture window.

use wry::WebViewExtWindows;

use super::{Browser, Popout, errmsg, game_window, rect};

/// Operation targeting the main and floating browser windows.
#[derive(Clone, Copy)]
pub(super) enum PictureInPictureCommand {
    /// Move the selected tab into the floating window.
    Float,
    /// Resize the floating `WebView` if a tab is there.
    Resize,
    /// Put the floating tab back in the deck that owns it.
    Return,
}

impl PictureInPictureCommand {
    /// Only returning a tab receives the main window handle.
    pub(super) const fn may_bind_main_window(&self) -> bool {
        matches!(self, Self::Return)
    }
}

/// Tab queried by a debug-only video fixture.
#[cfg(debug_assertions)]
#[derive(Clone, Copy)]
pub(super) enum VideoProbe {
    /// Inspect the selected tab in the browser.
    Selected,
    /// Inspect the floating picture-in-picture tab.
    Floating,
}

impl Browser {
    /// Applies a floating window operation without changing the main pane bounds.
    ///
    /// # Errors
    ///
    /// The operation can fail if the parent window or tab is unavailable, or the `WebView` rejects the move or resize.
    pub(super) fn picture_in_picture(
        &mut self,
        command: PictureInPictureCommand,
        window_handle: i64,
        bounds: [i32; 4],
    ) -> Result<(), String> {
        match command {
            PictureInPictureCommand::Float => self.float_tab(window_handle, bounds),

            PictureInPictureCommand::Resize => {

                if let Some(floating) = &self.floating {
                    floating.tab.live()?.set_bounds(rect(bounds)).map_err(errmsg)?;
                }

                Ok(())

            }

            PictureInPictureCommand::Return => self.return_floating_tab(window_handle),
        }
    }

    /// Detaches the selected tab and reparents it to the floating window.
    ///
    /// # Errors
    ///
    /// Requires a valid floating window and a live selected tab. `WebView` reparenting or
    /// selecting the next tab can also fail.
    fn float_tab(&mut self, window_handle: i64, bounds: [i32; 4]) -> Result<(), String> {
        if self.floating.is_some() {
            return Err("Return the floating tab first.".into());
        }

        self.detach_reference();

        let parent = game_window(window_handle)?;
        let tab = self.tabs.get(self.current).ok_or("Open a tab first.")?;
        let view = tab.live()?;

        view.reparent(parent.0.get()).map_err(errmsg)?;

        let _ = view.set_bounds(rect(bounds));
        let _ = view.set_visible(true);
        let _ = view.evaluate_script(include_str!("../../scripts/web/float.js"));

        self.floating = Some(Popout {
            tab: self.tabs.remove(self.current),
            origin: self.workspace.clone(),
            index: self.current,
        });

        if self.tabs.is_empty() {

            self.current = 0;
            self.visible = false;

        } else {

            self.current = self.current.min(self.tabs.len() - 1);

            if self.visible {
                self.select(self.current)?;
            }

        }

        Ok(())
    }

    /// Reparents the floating tab and restores its index within the appropriate pinned or unpinned group.
    ///
    /// # Errors
    ///
    /// The main window handle must be valid. `WebView` reparenting or restoring the page selection can fail.
    fn return_floating_tab(&mut self, window_handle: i64) -> Result<(), String> {
        let parent = game_window(window_handle)?;

        if let Some(floating) = &self.floating {

            let view = floating.tab.live()?;

            view.reparent(parent.0.get()).map_err(errmsg)?;

            let _ = view.set_visible(false);
            let _ = view.evaluate_script(include_str!("../../scripts/web/unfloat.js"));

        }

        if let Some(floating) = self.floating.take() {
            if floating.origin == self.workspace {

                let pinned_tabs = self.tabs.iter().take_while(|tab| tab.pinned).count();

                let index = if floating.tab.pinned {
                    floating.index.min(pinned_tabs)
                } else {
                    floating.index.clamp(pinned_tabs, self.tabs.len())
                };

                self.tabs.insert(index, floating.tab);

                if self.visible {

                    // Inserting before the current view moved its index. Hide that view when selecting the returned tab.
                    self.current += usize::from(index <= self.current);
                    self.select(index)?;

                } else {
                    self.current = index;
                }

            } else {

                let deck = self.dormant.entry(floating.origin).or_default();
                let pinned_tabs = deck.tabs.iter().take_while(|tab| tab.pinned).count();

                deck.current = if floating.tab.pinned {
                    floating.index.min(pinned_tabs)
                } else {
                    floating.index.clamp(pinned_tabs, deck.tabs.len())
                };

                deck.tabs.insert(deck.current, floating.tab);

            }
        }

        Ok(())
    }

    /// Requests video status from a disposable fixture and queues the response for polling.
    ///
    /// # Errors
    ///
    /// Requires a live tab in the requested window and a `WebView` that accepts the probe script.
    #[cfg(debug_assertions)]
    pub(super) fn probe_video(&self, target: VideoProbe) -> Result<(), String> {
        let tab = match target {
            VideoProbe::Selected => self.tabs.get(self.current),
            VideoProbe::Floating => self.floating.as_ref().map(|floating| &floating.tab),
        };

        let view = tab.ok_or("No video test tab.")?.live()?;
        let sender = self.probe.0.clone();

        view.evaluate_script_with_callback(
            r"(() => {
               const v = document.querySelector('video[data-nooked-video]') || document.querySelector('video');
               if(!v) return null;
               const r = v.getBoundingClientRect();
               return {progress:v.currentTime,ready:v.readyState,paused:v.paused,allowed:!v.disablePictureInPicture,
                 pip:v.hasAttribute('data-nooked-video'),sized:r.width>=innerWidth-3 && r.height>=innerHeight-3,
                 controls:v.controls,width:v.videoWidth,height:v.videoHeight};
            })()",
            move |result| {
                if result.len() < 512 {
                    let _ = sender.send(serde_json::from_str(&result).unwrap_or_default());
                }
            },
        )
        .map_err(errmsg)
    }
}
