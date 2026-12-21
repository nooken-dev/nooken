//! Decode desktop commands and validate the capabilities required by each monitor action.

use super::{Desktop, Feed, placement, telemetry, windows_app};
use crate::window_capture::Device;
use serde_json::{Value, json};
use std::rc::Rc;
use windows::Win32::Foundation::HWND;

/// The number of monitor slots accepted by the bridge.
const MONITOR_LIMIT: i64 = 10;

/// A zero-based monitor index verified against the bridge's supported slots.
#[derive(Clone, Copy)]
struct MonitorSlot(i64);

impl MonitorSlot {
    /// Validates a monitor index from the host.
    ///
    /// # Errors
    ///
    /// Returns a selection error when the index is outside the supported range.
    fn from_wire(index: i64) -> Result<Self, &'static str> {
        if (0..MONITOR_LIMIT).contains(&index) {
            Ok(Self(index))
        } else {
            Err("Choose a monitor between 1 and 10.")
        }
    }
}

/// A game window verified as belonging to the current process for this command.
#[derive(Clone, Copy)]
struct OwnedGameWindow(HWND);

impl OwnedGameWindow {
    /// Verifies the game handle before a focus or placement operation uses it.
    ///
    /// # Errors
    ///
    /// Returns an error when the handle is missing or does not belong to this process.
    fn from_wire(window: HWND) -> Result<Self, &'static str> {
        if window.is_invalid() || windows_app::owner(window).0 != std::process::id() {
            return Err("Couldn’t locate the game window.");
        }

        Ok(Self(window))
    }
}

/// A decoded desktop command and the validation path it requires.
enum Command<'argument> {
    /// Acts on the whole desktop, irrespective of the monitor index.
    Global(GlobalCommand<'argument>),
    /// Releases a monitor without needing a live game window.
    Release,
    /// Acts on a monitor in a live game window. An unknown command reports its error after validation.
    Monitor(Option<MonitorCommand<'argument>>),
}

impl<'argument> Command<'argument> {
    /// Recognizes the command names supported by this build and borrows any payload.
    fn decode(name: &str, argument: &'argument str) -> Self {
        let global = match name {
            "shutdown" => GlobalCommand::Shutdown,
            "blur" => GlobalCommand::Blur,
            "metrics" => GlobalCommand::Metrics,
            "end_metrics" => GlobalCommand::EndMetrics,
            "list" => GlobalCommand::List,
            #[cfg(not(feature = "godot"))]
            "catalog" => GlobalCommand::RefreshCatalog,
            #[cfg(not(feature = "godot"))]
            "catalog_poll" => GlobalCommand::PollCatalog,
            #[cfg(not(feature = "godot"))]
            "catalog_icon" => GlobalCommand::CatalogIcon(argument),
            "launch" => GlobalCommand::Launch(LaunchTarget::decode(argument)),
            "launch_status" => GlobalCommand::LaunchStatus,
            "cancel_launch" => GlobalCommand::CancelLaunch,
            "info" => GlobalCommand::Info,
            "release" => return Self::Release,
            "bind" => return Self::Monitor(Some(MonitorCommand::Bind(argument))),
            "focus" => return Self::Monitor(Some(MonitorCommand::Focus)),
            "resize" => return Self::Monitor(Some(MonitorCommand::Resize(argument))),
            "desktop" => return Self::Monitor(Some(MonitorCommand::ShowOnDesktop)),
            _ => return Self::Monitor(None),
        };

        Self::Global(global)
    }
}

/// Commands that operate on the desktop session as a whole.
#[derive(Clone, Copy)]
enum GlobalCommand<'argument> {
    /// Releases the session's resources and restores its windows.
    Shutdown,
    /// Releases input focus from the selected monitor.
    Blur,
    /// Returns a performance sample, starting collection on demand.
    Metrics,
    /// Stops collecting performance samples.
    EndMetrics,
    /// Lists the windows available for capture.
    List,
    /// Starts refreshing the installed application catalog.
    #[cfg(not(feature = "godot"))]
    RefreshCatalog,
    /// Polls the application catalog without requesting a new refresh.
    #[cfg(not(feature = "godot"))]
    PollCatalog,
    /// Resolves an icon for the supplied catalog key.
    #[cfg(not(feature = "godot"))]
    CatalogIcon(&'argument str),
    /// Launches an application selected by the host.
    Launch(LaunchTarget<'argument>),
    /// Checks whether the launch has produced a window.
    LaunchStatus,
    /// Cancels any launch or staged window.
    CancelLaunch,
    /// Reports the current monitor feeds and focused monitor.
    Info,
}

/// Actions that need a selected monitor and a game window in this process.
#[derive(Clone, Copy)]
enum MonitorCommand<'argument> {
    /// Attaches the authorized catalog token to the monitor.
    Bind(&'argument str),
    /// Enables input for a feed that has a live frame.
    Focus,
    /// Resizes the source window using the host's geometry request.
    Resize(&'argument str),
    /// Releases focus and restores the source to the desktop.
    ShowOnDesktop,
}

/// Calculator uses its own polling workflow. Other launch targets are resolved by the active catalog.
#[derive(Clone, Copy)]
enum LaunchTarget<'argument> {
    /// Windows Calculator, tracked by the dedicated launcher.
    Calculator,
    /// A launch key interpreted by the active frontend's catalog.
    CatalogKey(&'argument str),
}

impl<'argument> LaunchTarget<'argument> {
    /// Identifies the special Calculator target and passes other keys through to the catalog.
    fn decode(argument: &'argument str) -> Self {
        match argument {
            "calculator" => Self::Calculator,
            key => Self::CatalogKey(key),
        }
    }
}

impl Desktop {
    /// Dispatches the Windows desktop wire protocol used by the native game hosts.
    ///
    /// # Errors
    ///
    /// Reports an invalid monitor or game window, an unknown command, or a failure from the selected operation.
    pub(crate) fn command(&mut self, window_handle: i64, name: &str, index: i64, argument: &str) -> Result<Value, String> {
        let game_window = HWND(window_handle as *mut _);

        match Command::decode(name, argument) {
            Command::Global(command) => self.run_global_command(game_window, command),

            Command::Release => {

                self.release_monitor(MonitorSlot::from_wire(index)?);
                Ok(json!({}))

            }

            Command::Monitor(command) => {

                let slot = MonitorSlot::from_wire(index)?;
                let game_window = OwnedGameWindow::from_wire(game_window)?;

                self.run_monitor_command(game_window, slot, command.ok_or("Unknown monitor action.")?)

            }
        }
    }

    /// Executes a desktop-wide command without requiring a monitor index.
    ///
    /// # Errors
    ///
    /// Returns failures from listing windows, accessing the application catalog, or starting an application.
    fn run_global_command(&mut self, game_window: HWND, command: GlobalCommand<'_>) -> Result<Value, String> {
        let response = match command {
            GlobalCommand::Shutdown => {

                self.blur();
                self.feeds.clear();
                *self = Self::default();

                json!({})

            }

            GlobalCommand::Blur => {

                self.blur();

                json!({})

            }

            GlobalCommand::Metrics => self
                .counters
                .get_or_insert_with(telemetry::Telemetry::start)
                .snapshot(self.device.as_deref()),

            GlobalCommand::EndMetrics => {

                self.counters = None;

                json!({})

            }

            GlobalCommand::List => json!({"windows": self.catalog.list()?}),
            #[cfg(not(feature = "godot"))]
            GlobalCommand::RefreshCatalog => return self.library.catalog(true),
            #[cfg(not(feature = "godot"))]
            GlobalCommand::PollCatalog => return self.library.catalog(false),
            #[cfg(not(feature = "godot"))]
            GlobalCommand::CatalogIcon(key) => return self.library.icon(key),
            GlobalCommand::Launch(target) => return self.launch_application(game_window, target),

            GlobalCommand::LaunchStatus => {

                #[cfg(not(feature = "godot"))]
                if self.launching.is_none() {
                    return self.library.poll(game_window, &mut self.catalog);
                }

                self.poll_calculator_launch(game_window)

            }

            GlobalCommand::CancelLaunch => {

                self.cancel_launch();

                json!({"pending": false})

            }

            GlobalCommand::Info => {

                self.check_focus();
                self.visibility.update(&self.feeds, self.active, false);

                let monitors: Vec<Value> = self.feeds.iter().map(|(&index, feed)| feed.describe(index)).collect();

                json!({"monitors": monitors, "active": self.active.unwrap_or(-1)})

            }
        };

        Ok(response)
    }

    /// Executes an action whose slot and game window have already been validated.
    ///
    /// # Errors
    ///
    /// Returns a missing or unavailable feed error or a failure from window selection, focus, or placement.
    fn run_monitor_command(
        &mut self,
        game_window: OwnedGameWindow,
        slot: MonitorSlot,
        command: MonitorCommand<'_>,
    ) -> Result<Value, String> {
        let index = slot.0;

        match command {
            MonitorCommand::Bind(token) => self.bind_monitor(game_window, slot, token),

            MonitorCommand::Focus => {

                let feed = self.feeds.get(&index).ok_or(Feed::UNBOUND)?;

                if !feed.ready() {
                    return Err("Wait for a live image before using the window.".into());
                }

                let target = Rc::clone(&feed.window);

                self.blur();
                self.input.focus(game_window.0, target)?;
                self.active = Some(index);

                if let Some(feed) = self.feeds.get_mut(&index) {
                    feed.placement.attach();
                }

                self.visibility.update(&self.feeds, Some(index), true);
                Ok(json!({"active": index}))

            }

            MonitorCommand::Resize(geometry) => self.feeds.get_mut(&index).ok_or(Feed::UNBOUND)?.resize(geometry),

            MonitorCommand::ShowOnDesktop => {

                self.blur();

                let feed = self.feeds.get_mut(&index).ok_or(Feed::UNBOUND)?;

                feed.window.show_on_desktop(game_window.0)?;
                feed.placement.restore();
                Ok(json!({}))

            }
        }
    }

    /// Cancels launches and abandons staged placement before launching another app.
    ///
    /// # Errors
    ///
    /// Returns a failure if the selected app could not be resolved or started.
    fn launch_application(&mut self, game_window: HWND, target: LaunchTarget<'_>) -> Result<Value, String> {
        self.launching = None;
        self.staged = None;
        #[cfg(not(feature = "godot"))]
        self.library.cancel();

        match target {
            LaunchTarget::Calculator => {

                self.launching = Some(windows_app::CalculatorLaunch::start(game_window)?);
                Ok(json!({"started": true, "pending": true}))

            }

            #[cfg(not(feature = "godot"))]
            LaunchTarget::CatalogKey(key) => self.library.launch(game_window, key),
            #[cfg(feature = "godot")]
            LaunchTarget::CatalogKey(key) => windows_app::launch(key),
        }
    }

    /// Reports Calculator's pending, failed, or completed launch and stages any new window for binding.
    fn poll_calculator_launch(&mut self, game_window: HWND) -> Value {
        let Some(mut launch) = self.launching.take() else {
            return json!({"pending": false});
        };

        match launch.poll(game_window, &mut self.catalog) {
            Ok(Some((token, mut placement))) => {

                placement.begin_action();
                self.staged = Some(placement);

                json!({"pending": false, "token": token})

            }

            Ok(None) => {

                self.launching = Some(launch);

                json!({"pending": true})

            }

            Err(error) => json!({"pending": false, "error": error}),
        }
    }

    /// Cancels outstanding launches and releases any unbound staged placement.
    fn cancel_launch(&mut self) {
        #[cfg(not(feature = "godot"))]
        self.library.cancel();
        self.launching = None;
        self.staged = None;
    }

    /// Unbinds the selected monitor, restoring its window and releasing idle capture resources.
    fn release_monitor(&mut self, slot: MonitorSlot) {
        let index = slot.0;

        if self.active == Some(index) {
            self.blur();
        }

        self.feeds.remove(&index);
        self.visibility.update(&self.feeds, self.active, false);

        if self.feeds.is_empty() {

            self.device = None;
            self.compatible = None;

        }
    }

    /// Attaches the catalog window only after its replacement feed is ready to install.
    ///
    /// # Errors
    ///
    /// Returns an error for an invalid token, a duplicate binding, or failure to initialize capture.
    fn bind_monitor(&mut self, game_window: OwnedGameWindow, slot: MonitorSlot, token: &str) -> Result<Value, String> {
        let index = slot.0;

        #[cfg(not(feature = "godot"))]
        self.library.cancel();
        self.launching = None;

        let staged = self.staged.take();
        let window = self.catalog.select(token)?;

        if self
            .feeds
            .iter()
            .any(|(&bound_index, feed)| bound_index != index && feed.window.hwnd == window.hwnd && feed.window.live())
        {
            return Err("This window is already on a monitor. Choose a different window.".into());
        }

        let device = self.capture_device()?;
        let placement = staged
            .filter(|placement| Rc::ptr_eq(&placement.window, &window))
            .unwrap_or_else(|| placement::Placement::new(game_window.0, window));
        let mut feed = Feed::new(placement, device, self.compatible.clone())?;
        let response = feed.describe(index);

        if self.active == Some(index) {
            self.blur();
        }

        if let Some(existing) = self.feeds.get_mut(&index)
            && Rc::ptr_eq(&existing.window, &feed.window)
        {
            std::mem::swap(&mut existing.placement, &mut feed.placement);
        }

        feed.placement.attach();
        self.feeds.insert(index, feed);
        self.visibility.game = game_window.0;
        self.visibility.update(&self.feeds, Some(index), true);
        Ok(response)
    }

    /// Returns the shared capture device, recording the reason for CPU fallback when required.
    ///
    /// # Errors
    ///
    /// Returns the native error if the available capture device could not be created.
    fn capture_device(&mut self) -> Result<Rc<Device>, String> {
        if let Some(device) = &self.device {
            return Ok(Rc::clone(device));
        }

        #[cfg(feature = "godot")]
        let adapter = super::gpu::adapter_luid();
        #[cfg(not(feature = "godot"))]
        let adapter = Err("Native BGRA readback".to_string());

        self.compatible = adapter.as_ref().err().cloned();

        let device = match Device::new(adapter.ok()) {
            Ok(device) => device,

            Err(reason) if self.compatible.is_none() => {

                self.compatible = Some(reason);
                Device::new(None)?

            }

            Err(reason) => return Err(reason),
        };

        self.device = Some(Rc::clone(&device));
        Ok(device)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn release_validates_the_slot_without_requiring_a_game_window() {
        let mut desktop = Desktop::default();

        for slot in [0, MONITOR_LIMIT - 1] {
            assert_eq!(desktop.command(0, "release", slot, "").unwrap(), json!({}));
        }

        for slot in [-1, MONITOR_LIMIT] {
            assert_eq!(
                desktop.command(0, "release", slot, "").unwrap_err(),
                "Choose a monitor between 1 and 10."
            );
        }
    }

    #[test]
    fn monitor_commands_report_slot_and_window_errors_before_unknown_actions() {
        let mut desktop = Desktop::default();

        for command in ["bind", "focus", "resize", "desktop", "unknown action"] {

            assert_eq!(
                desktop.command(0, command, -1, "").unwrap_err(),
                "Choose a monitor between 1 and 10."
            );
            assert_eq!(desktop.command(0, command, 0, "").unwrap_err(), "Couldn’t locate the game window.");

        }
    }

    #[test]
    fn global_commands_ignore_the_monitor_slot_and_game_window() {
        let mut desktop = Desktop::default();

        assert_eq!(desktop.command(0, "info", -1, "").unwrap(), json!({"monitors": [], "active": -1}));
    }

    #[cfg(feature = "godot")]
    #[test]
    fn godot_catalog_commands_follow_unknown_command_validation() {
        let mut desktop = Desktop::default();

        for command in ["catalog", "catalog_poll", "catalog_icon"] {
            assert_eq!(
                desktop.command(0, command, -1, "").unwrap_err(),
                "Choose a monitor between 1 and 10."
            );
        }
    }
}
