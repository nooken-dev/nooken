//! Wire commands for the Wayland desktop and its hosted screens.

#[cfg(feature = "godot")]
use super::audio;
#[cfg(any(feature = "opencode-qa", feature = "typing-qa"))]
use super::draft_probe;

use super::{
    Api, Client, Desktop, GONE, LEGACY_COVERAGE_BITS, Launch,
    files::{self, PickerCommand},
    telemetry,
};

use serde_json::{Value, json};
use std::{collections::BTreeSet, rc::Rc};

/// A normal hosted screen number, excluding reserved negative slots.
#[derive(Clone, Copy)]
struct ScreenSlot(i64);

impl ScreenSlot {
    /// Validates a screen number before it enters normal screen dispatch.
    ///
    /// # Errors
    ///
    /// A reserved or otherwise negative slot cannot identify a hosted screen.
    fn from_wire(slot: i64) -> Result<Self, &'static str> {
        if slot < 0 {
            return Err("Choose a screen.");
        }

        Ok(Self(slot))
    }
}

/// Selects the object that owns an incoming desktop operation.
enum DesktopCommand<'argument> {
    /// A desktop operation whose slot is unrestricted or validated by the wire parser.
    Session(SessionCommand<'argument>),
    /// An operation scoped to a normal hosted screen.
    Screen(ScreenSlot, ScreenCommand<'argument>),
    /// An operation on the standalone file picker.
    Picker(PickerCommand<'argument>),
}

impl<'argument> DesktopCommand<'argument> {
    /// Decodes a wire action while retaining the precedence of its reserved slots.
    ///
    /// # Errors
    ///
    /// An unknown action, invalid selection or approval payload, or invalid screen slot is rejected.
    fn from_wire(action: &str, slot: i64, argument: &'argument str) -> Result<Self, String> {
        let command = match action {
            #[cfg(feature = "godot")]
            "agent_select" if slot == -1 => {

                let (token, worker) = serde_json::from_str(argument).map_err(|_| GONE)?;

                SessionCommand::SelectWorker { token, worker }

            }

            #[cfg(feature = "godot")]
            "agent_permission" if slot == -1 => {

                let (token, worker, request, approve) = serde_json::from_str(argument).map_err(|_| GONE)?;

                SessionCommand::AnswerPermission {
                    token,
                    worker,
                    request,
                    approve,
                }

            }

            #[cfg(feature = "godot")]
            "audio" if slot == -1 && argument.is_empty() => SessionCommand::AudioSources,
            #[cfg(feature = "godot")]
            "audio_action" if slot == -1 => SessionCommand::AudioAction(argument),
            #[cfg(feature = "typing-qa")]
            "qa_letters" if std::env::var_os("NOOKEN_WORKSPACE_QA").is_some() => SessionCommand::ProbeLetters(slot),
            #[cfg(feature = "opencode-qa")]
            "qa_draft" if std::env::var_os("NOOKEN_QA_OPENCODE_EXE").is_some() => SessionCommand::ProbeDraft(slot),
            "picker_start" if slot == -1 => return Ok(Self::Picker(PickerCommand::Start(argument))),
            "picker_cancel" if slot == -1 => return Ok(Self::Picker(PickerCommand::Cancel)),
            "picker_dismiss" if slot == -1 => return Ok(Self::Picker(PickerCommand::Dismiss)),
            "picker_result" if slot == -1 => return Ok(Self::Picker(PickerCommand::PollResult)),
            "picker_focus" if slot == -1 => return Ok(Self::Picker(PickerCommand::SetFocus(true))),
            "picker_blur" if slot == -1 => return Ok(Self::Picker(PickerCommand::SetFocus(false))),
            "resize" if slot == files::PICKER_SLOT => return Ok(Self::Picker(PickerCommand::Resize(argument))),
            "shutdown" => SessionCommand::Shutdown,
            "blur" => SessionCommand::Blur,

            "catalog" => SessionCommand::Catalog {
                refresh: true,
                known_revision: argument,
            },

            "catalog_poll" => SessionCommand::Catalog {
                refresh: false,
                known_revision: argument,
            },

            "launch" => SessionCommand::Launch(argument),
            "sandbox_browser_resume" if slot == -1 && matches!(argument, "" | "qa") => {
                SessionCommand::SandboxBrowserResume { qa: argument == "qa" }
            }
            "close_computers" if slot == -1 => SessionCommand::CloseComputers(argument),
            "copy_computer" if slot == -1 => SessionCommand::CopyComputer(argument),
            "copy_computer_status" if slot == -1 => SessionCommand::CopyComputerStatus,
            "pump" => SessionCommand::Pump(PumpRequest::from_wire(slot, argument)),
            "list" => SessionCommand::List,
            "info" => SessionCommand::Info,
            "metrics" => SessionCommand::Metrics(argument),
            "end_metrics" => SessionCommand::EndMetrics,

            _ => {
                return Ok(Self::Screen(
                    ScreenSlot::from_wire(slot)?,
                    ScreenCommand::from_wire(action, argument)?,
                ));
            }
        };

        Ok(Self::Session(command))
    }
}

/// Operations dispatched before normal hosted screen validation.
enum SessionCommand<'argument> {
    /// Stop the hosted session and release every client.
    Shutdown,
    /// Release keyboard and pointer focus.
    Blur,
    /// Refresh or poll installed applications using the caller's known revision.
    Catalog {
        /// Whether to initiate a scan.
        refresh: bool,
        /// Catalog revision from the frontend.
        known_revision: &'argument str,
    },
    /// Launch or reopen an application described by this request.
    Launch(&'argument str),
    /// Check whether Firefox was open when the sandbox last exited.
    SandboxBrowserResume { qa: bool },
    CloseComputers(&'argument str),
    CopyComputer(&'argument str),
    CopyComputerStatus,
    /// Process pending Wayland events with the supplied screen coverage.
    Pump(PumpRequest),
    /// List all live clients.
    List,
    /// Read attached screen state and detached agents.
    Info,
    /// Start or read desktop counters for the supplied options.
    Metrics(&'argument str),
    /// Release desktop counters.
    EndMetrics,
    /// Read system audio sources.
    #[cfg(feature = "godot")]
    AudioSources,
    /// Apply an audio source action.
    #[cfg(feature = "godot")]
    AudioAction(&'argument str),
    /// Select an agent worker attached to a live client.
    #[cfg(feature = "godot")]
    SelectWorker {
        /// Live client token.
        token: String,
        /// Worker identifier supplied by that client.
        worker: String,
    },
    /// Deliver a decision to the running worker's permission request.
    #[cfg(feature = "godot")]
    AnswerPermission {
        /// Live client token.
        token: String,
        /// Worker identifier supplied by that client.
        worker: String,
        /// Pending request identifier.
        request: String,
        /// Approval selected by the player.
        approve: bool,
    },
    /// Read focused I/O probe letters during typing QA.
    #[cfg(feature = "typing-qa")]
    ProbeLetters(i64),
    /// Read the `OpenCode` QA draft size from the focused app.
    #[cfg(feature = "opencode-qa")]
    ProbeDraft(i64),
}

/// Operations that require a normal hosted screen number.
#[derive(Clone, Copy)]
enum ScreenCommand<'argument> {
    /// Reply to a portal prompt with the existing JSON payload.
    ReplyToPortal(&'argument str),
    /// Stop the share identified by the existing payload.
    StopSharing(&'argument str),
    /// Attach a live client token to the screen.
    Bind(&'argument str),
    /// Suspend the attached app.
    Suspend,
    /// Resume the attached app.
    Resume,
    /// Direct input to the attached app.
    Focus,
    /// Consume the focused app's interactive move request.
    TakeMove,
    /// Read the sandbox browser site classification for this window.
    BrowserSite,
    /// Copy text to the desktop clipboard through the focused app's seat.
    #[cfg(feature = "godot")]
    ClipboardText(&'argument str),
    /// Offer a PNG file to the focused app's seat for one paste, as a screenshot drop does.
    #[cfg(feature = "godot")]
    ClipboardImage(&'argument str),
    /// Ask the attached app to resize with the supplied dimensions.
    Resize(&'argument str),
    /// Ask the attached app to close.
    Close,
    /// Disconnect the screen from its app.
    Release,
}

impl<'argument> ScreenCommand<'argument> {
    /// Classifies the actions that can target an ordinary hosted screen.
    ///
    /// # Errors
    ///
    /// The action must be supported by the Wayland screen protocol.
    fn from_wire(action: &str, argument: &'argument str) -> Result<Self, &'static str> {
        Ok(match action {
            "portal_reply" => Self::ReplyToPortal(argument),
            "share_stop" => Self::StopSharing(argument),
            "bind" => Self::Bind(argument),
            "suspend" => Self::Suspend,
            "resume" => Self::Resume,
            "focus" => Self::Focus,
            "take_move" => Self::TakeMove,
            "browser_site" if argument.is_empty() => Self::BrowserSite,
            #[cfg(feature = "godot")]
            "clipboard_text" => Self::ClipboardText(argument),
            #[cfg(feature = "godot")]
            "clipboard_image" => Self::ClipboardImage(argument),
            "resize" => Self::Resize(argument),
            "close" => Self::Close,
            "release" => Self::Release,
            _ => return Err("This action isn't available on Wayland."),
        })
    }
}

/// Coverage representation that the frontend expects in the pump reply.
enum CoverageReply {
    /// A bitmask for the original launcher.
    Mask,
    /// A list of screen numbers for current callers.
    ScreenIds,
}

/// Hidden screens and event delivery mode for one pump.
struct PumpRequest {
    /// Screens covered by other windows in this frame.
    hidden: BTreeSet<i64>,
    /// The response format paired with the incoming coverage representation.
    coverage_reply: CoverageReply,
    /// Whether the caller is ready to consume window, portal, and link events.
    take_events: bool,
}

impl PumpRequest {
    /// Decodes legacy masks and modern screen lists, treating malformed coverage as empty.
    fn from_wire(slot: i64, argument: &str) -> Self {
        let (hidden, coverage_reply) = if argument.is_empty() {

            let hidden = if (0..1 << LEGACY_COVERAGE_BITS).contains(&slot) {
                (0..i64::BITS)
                    .take(LEGACY_COVERAGE_BITS)
                    .map(i64::from)
                    .filter(|screen| slot & (1 << screen) != 0)
                    .collect()
            } else {
                BTreeSet::new()
            };

            (hidden, CoverageReply::Mask)

        } else {
            (serde_json::from_str(argument).unwrap_or_default(), CoverageReply::ScreenIds)
        };

        Self {
            hidden,
            coverage_reply,
            take_events: slot >= 0,
        }
    }

    /// Encodes the covered IDs returned by `pump_hidden` in the frontend's requested format.
    fn covered(&self, covered: Vec<i64>) -> Value {
        match self.coverage_reply {
            CoverageReply::Mask => json!(covered.into_iter().fold(0i64, |mask, screen| mask | (1 << screen))),
            CoverageReply::ScreenIds => json!(covered),
        }
    }
}

impl Api {
    /// Reuses the currently loaded compositor library or loads it for its first client.
    ///
    /// # Errors
    ///
    /// The local compositor library may be unavailable or incompatible.
    pub(super) fn load_shared(current: &mut Option<Rc<Self>>) -> Result<Rc<Self>, String> {
        if let Some(api) = current {
            return Ok(Rc::clone(api));
        }

        Ok(Rc::clone(current.insert(Rc::new(Self::load()?))))
    }
}

impl Desktop {
    /// Executes a wire command from the game and returns its JSON reply.
    ///
    /// # Errors
    ///
    /// Rejects invalid arguments or stale targets and propagates errors from the compositor and desktop integrations.
    pub(crate) fn command(&mut self, _host_window: i64, action: &str, slot: i64, argument: &str) -> Result<Value, String> {
        match DesktopCommand::from_wire(action, slot, argument)? {
            DesktopCommand::Session(command) => self.run_session_command(command),
            DesktopCommand::Screen(slot, command) => self.run_screen_command(slot, command),

            DesktopCommand::Picker(command) => {

                let reply = self.file_picker(command);

                // A standalone picker can close without another desktop pump.
                #[cfg(feature = "godot")]
                if self.picker.is_none() {
                    self.uploads.retain(|slot| slot != files::PICKER_SLOT);
                }

                reply

            }
        }
    }

    /// Runs a session-wide or agent command.
    ///
    /// # Errors
    ///
    /// The command may need a live client, a valid app or resize payload, or working desktop services.
    fn run_session_command(&mut self, command: SessionCommand<'_>) -> Result<Value, String> {
        match command {
            SessionCommand::Shutdown => {

                self.picker = None;
                self.prompt = None;
                self.share = None;
                self.handoff = None;
                self.blur();
                self.telemetry = None;
                self.shutdown_sandbox_browser();
                self.sandbox_browser_open = None;
                self.slots.clear();
                self.clients.clear();
                self.profile_copy = None;

                #[cfg(feature = "godot")]
                {
                    self.audio = audio::Monitor::default();
                    self.uploads = Default::default();
                }

            }

            SessionCommand::Blur => self.blur(),
            SessionCommand::Catalog { refresh, known_revision } => return Ok(self.registry.query(refresh, known_revision)),
            SessionCommand::Launch(argument) => return self.launch_client(argument),
            SessionCommand::SandboxBrowserResume { qa } => return self.sandbox_browser_resume(qa),
            SessionCommand::CloseComputers(argument) => return self.close_computers(argument),
            SessionCommand::CopyComputer(argument) => return self.copy_computer(argument),
            SessionCommand::CopyComputerStatus => return self.copy_computer_status(),
            SessionCommand::Pump(request) => return Ok(self.pump_desktop(&request)),

            SessionCommand::List => {

                self.pump_hidden(None);

                let windows: Vec<_> = self
                    .clients
                    .iter()
                    .filter(|(_, client)| !client.closed)
                    .map(|(token, client)| client.info(token))
                    .collect();

                return Ok(json!({"windows":windows}));

            }

            SessionCommand::Info => return Ok(self.desktop_info()),

            SessionCommand::Metrics(argument) => {
                return Ok(self.telemetry.get_or_insert_with(|| telemetry::Counters::start(argument)).read());
            }

            SessionCommand::EndMetrics => self.telemetry = None,
            #[cfg(feature = "godot")]
            SessionCommand::AudioSources => return Ok(self.audio_sources()),
            #[cfg(feature = "godot")]
            SessionCommand::AudioAction(argument) => return self.audio_action(argument),
            #[cfg(feature = "godot")]
            SessionCommand::SelectWorker { token, worker } => return self.select_agent_worker(&token, &worker),

            #[cfg(feature = "godot")]
            SessionCommand::AnswerPermission {
                token,
                worker,
                request,
                approve,
            } => {

                let client = self.clients.get_mut(&token).filter(|client| !client.closed).ok_or(GONE)?;

                let sent = client.observer.as_mut().is_some_and(|observer| {

                    observer.poll();
                    observer.answer_permission(&worker, &request, approve)

                });

                return Ok(json!({"requested": sent}));

            }

            #[cfg(feature = "typing-qa")]
            SessionCommand::ProbeLetters(slot) => {

                let client = self.input(slot).ok_or(GONE)?;

                return Ok(json!({"letters":draft_probe::letters(client).ok_or(GONE)?}));

            }

            #[cfg(feature = "opencode-qa")]
            SessionCommand::ProbeDraft(slot) => {

                let client = self.input(slot).ok_or(GONE)?;

                return Ok(json!({"cells":draft_probe::count(client).ok_or(GONE)?, "terminal":client.exe}));

            }
        }

        Ok(json!({"active":self.active.unwrap_or(-1)}))
    }

    /// Runs a command after validating that the slot is a normal hosted screen.
    ///
    /// # Errors
    ///
    /// A client can close, move, or lose its request before the operation is handled. Argument parsing and native calls can also fail.
    fn run_screen_command(&mut self, screen: ScreenSlot, command: ScreenCommand<'_>) -> Result<Value, String> {
        let ScreenSlot(slot) = screen;

        match command {
            ScreenCommand::ReplyToPortal(argument) => return self.portal_reply(slot, argument),
            ScreenCommand::StopSharing(argument) => return self.share_stop(slot, argument),
            ScreenCommand::Bind(token) => return self.bind_screen(screen, token),
            ScreenCommand::BrowserSite => return Ok(self.browser_site(slot)),

            ScreenCommand::TakeMove => {

                let client = self.input(slot).ok_or(GONE)?;
                // SAFETY: the focused client owns this live compositor view.
                let requested = client.api.take_move.is_some_and(|take| unsafe { take(client.server) != 0 });

                return Ok(json!({"requested": requested}));

            }

            ScreenCommand::Suspend => {

                self.revoke_portal(slot);

                if self.active == Some(slot) {
                    self.blur();
                }

                self.client(slot).filter(|client| !client.closed).ok_or(GONE)?.suspended = true;

            }

            ScreenCommand::Resume => self.client(slot).filter(|client| !client.closed).ok_or(GONE)?.resume(),

            ScreenCommand::Focus => {

                if self.picker.is_some() {
                    return Err("Finish choosing a file first.".into());
                }

                self.blur();

                let client = self
                    .client(slot)
                    .filter(|client| client.mapped && !client.closed && !client.suspended)
                    .ok_or(GONE)?;

                client.focus(true);
                self.active = Some(slot);

            }

            #[cfg(feature = "godot")]
            ScreenCommand::ClipboardText(text) => {

                let client = self.input(slot).ok_or(GONE)?;
                let copied = !text.is_empty()
                    && client
                        .api
                        .clipboard
                        .as_ref()
                        .is_some_and(|clipboard| clipboard.offer(client.server, false, text.as_bytes()));

                if copied {
                    self.host_clipboard.local_offer();
                }

                return Ok(json!({"copied": copied}));

            }

            #[cfg(feature = "godot")]
            ScreenCommand::ClipboardImage(path) => {

                let png = read_png(path)?;
                let client = self.input(slot).ok_or(GONE)?;
                let copied = client
                    .api
                    .clipboard
                    .as_ref()
                    .is_some_and(|clipboard| clipboard.offer(client.server, true, &png));

                if copied {
                    self.host_clipboard.local_offer();
                }

                return Ok(json!({"copied": copied}));

            }

            ScreenCommand::Resize(argument) => return self.client(slot).ok_or(GONE)?.resize(argument),

            ScreenCommand::Close => {

                self.revoke_portal(slot);
                self.client(slot).filter(|client| !client.closed).ok_or(GONE)?.request_close();

            }

            ScreenCommand::Release => {

                self.revoke_portal(slot);

                if self.active == Some(slot) {
                    self.blur();
                }

                self.slots.remove(&slot);
                self.pump_hidden(None);

            }
        }

        Ok(json!({"active":self.active.unwrap_or(-1)}))
    }

    /// Selects a client worker using the activity integration available for that client.
    ///
    /// # Errors
    ///
    /// The token must refer to a live client.
    #[cfg(feature = "godot")]
    fn select_agent_worker(&self, token: &str, worker: &str) -> Result<Value, String> {
        let client = self.clients.get(token).filter(|client| !client.closed).ok_or(GONE)?;

        let selected = if let Some(observer) = &client.observer {
            observer.select_worker(worker)
        } else if let Some(codex) = &client.codex {
            codex.select_worker(worker)
        } else if let (Some(events), Some(preview)) = (&client.t3, &client.preview) {
            events.thread_for_worker(worker).is_some_and(|thread| preview.select(&thread))
        } else {
            false
        };

        Ok(json!({"requested": selected}))
    }

    /// Launches a client or reuses a running client with a compatible app profile.
    ///
    /// # Errors
    ///
    /// The launch payload, installed app, link recipient, or local Wayland compositor may be unavailable.
    fn launch_client(&mut self, argument: &str) -> Result<Value, String> {
        self.pump_hidden(None);

        let mut launch = Launch::parse(argument)?;
        let entry = launch.installed().then(|| self.registry.lookup(&launch.kind)).transpose()?;

        if let Some(app) = entry {

            if launch.has_web_target() && !app.browser {
                return Err("Choose an installed browser for web links.".into());
            }

            launch.desktop_browser = app.browser;

        }

        let terminal = launch.uses_terminal().then(|| self.registry.terminal(&launch)).flatten();
        let live = self
            .clients
            .iter()
            .filter(|(_, client)| !client.closed)
            .map(|(token, client)| (token.as_str(), &client.launch));

        if let Some(token) = launch.select(live) {

            if let Some(request) = launch.app_request() {

                let app = self.clients.get(token).ok_or(GONE)?.app();

                if app.portal.borrow().is_none() {
                    return Err("The running app cannot accept links.".into());
                }

                app.requests.borrow_mut().push_back(request);

            }

            return Ok(json!({"token":token, "started":false,
                "computer":launch.computer, "instance":launch.instance}));

        }

        let api = Api::load_shared(&mut self.api)?;
        let token = uuid::Uuid::new_v4().simple().to_string();
        let client = Client::launch(api, launch, entry, terminal, &self.root, &token, self.app_theme)?;

        // A new browser has its page or file on the command line already.
        if client.launch.link.is_some()
            && let Some(request) = client.launch.app_request()
        {
            client.app().requests.borrow_mut().push_back(request);
        }

        let reply = json!({"started":true, "token":token,
            "computer":client.launch.computer, "instance":client.launch.instance});

        self.clients.insert(token, client);
        Ok(reply)
    }

    /// Processes Wayland events and returns coverage and pending frontend notifications.
    fn pump_desktop(&mut self, request: &PumpRequest) -> Value {
        let covered = self.pump_hidden(Some(&request.hidden));
        let coverage = request.covered(covered);

        #[cfg(feature = "godot")]
        self.pump_host_clipboard();

        let opened = if request.take_events { self.take_windows() } else { Vec::new() };
        self.track_sandbox_browser();

        let mut reply = json!({"count":self.clients.values().filter(|client| !client.closed).count(),
            "covered":coverage});

        // Legacy pump(-1) checks liveness without consuming frontend events.
        if request.take_events {

            if self.clients.values_mut().any(|client| std::mem::take(&mut client.report_close)) {
                reply["refresh"] = json!(true);
            }

            if !opened.is_empty() {
                reply["opened"] = Value::Array(opened);
            }

            if let Some(event) = self.portal_event() {
                reply["portal"] = event;
            }

            #[cfg(feature = "godot")]
            if let Some(event) = self.app_open_event() {
                reply["app_open"] = event;
            }

        }

        reply
    }

    /// Returns the current monitors, focused screen, and agent clients with no attached screen.
    fn desktop_info(&mut self) -> Value {
        if let Some(slot) = self.active
            && self.client(slot).is_none_or(|client| client.closed)
        {
            self.active = None;
        }

        let monitors: Vec<_> = self
            .slots
            .iter()
            .filter_map(|(slot, token)| {

                let mut info = self.clients.get(token)?.info(token);

                info["id"] = json!(slot);
                Some(info)

            })
            .collect();

        // The HUD already collects this snapshot at a low rate. Include
        // detached workers so it need not ask for every window again.
        let detached: Vec<_> = self
            .clients
            .iter()
            .filter(|(token, client)| {
                matches!(client.launch.kind.as_str(), "opencode" | "codex" | "t3" | "claude")
                    && !self.slots.values().any(|bound_token| bound_token == *token)
            })
            .map(|(token, client)| client.info(token))
            .collect();

        json!({"monitors":monitors, "detached_agents":detached,
            "active":self.active.unwrap_or(-1)})
    }

    /// Attaches a live client to a single screen and revokes the previous binding's portal prompt.
    ///
    /// # Errors
    ///
    /// The client can be gone or already attached to another screen.
    fn bind_screen(&mut self, ScreenSlot(slot): ScreenSlot, token: &str) -> Result<Value, String> {
        if self.clients.get(token).is_none_or(|client| client.closed) {
            return Err(GONE.into());
        }

        if self
            .slots
            .iter()
            .any(|(&other_slot, bound_token)| other_slot != slot && bound_token == token)
        {
            return Err("That app is already on another screen.".into());
        }

        if self.active == Some(slot) {
            self.blur();
        }

        self.revoke_portal(slot);

        let client = self.clients.get_mut(token).ok_or(GONE)?;

        client.resume();
        self.slots.insert(slot, token.to_owned());

        let mut info = client.info(token);

        info["id"] = json!(slot);
        Ok(info)
    }
}

/// Read a screenshot for one paste into the focused client.
///
/// # Errors
/// Reject unavailable files, a non-PNG signature and images above the
/// compositor's 64 MiB PNG offer limit, including files that grow during the read.
#[cfg(feature = "godot")]
fn read_png(path: &str) -> Result<Vec<u8>, String> {
    use std::io::Read;

    const LIMIT: u64 = 64 * 1024 * 1024;
    const TOO_LARGE: &str = "The screenshot is too large to paste.";

    let file = std::fs::File::open(path).map_err(|_| "The screenshot is no longer there.")?;

    if file.metadata().map_err(|error| error.to_string())?.len() > LIMIT {
        return Err(TOO_LARGE.into());
    }

    let mut bytes = Vec::new();

    file.take(LIMIT + 1).read_to_end(&mut bytes).map_err(|error| error.to_string())?;

    if bytes.len() as u64 > LIMIT {
        return Err(TOO_LARGE.into());
    }

    if !bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        return Err("Only PNG screenshots can be pasted.".into());
    }

    Ok(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(feature = "godot")]
    #[test]
    fn screenshot_offers_require_a_present_png_within_the_clipboard_limit() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("Screenshot.png");
        let path = path.to_str().unwrap();

        assert!(read_png(path).is_err());

        std::fs::write(path, b"plain text").unwrap();

        assert!(read_png(path).is_err());

        let png = b"\x89PNG\r\n\x1a\npayload";

        std::fs::write(path, png).unwrap();

        assert_eq!(read_png(path).unwrap(), png);

        std::fs::File::options()
            .write(true)
            .open(path)
            .unwrap()
            .set_len(64 * 1024 * 1024 + 1)
            .unwrap();

        assert!(read_png(path).is_err());
    }

    #[test]
    fn invalid_screen_takes_precedence_over_unrecognized_action() {
        let mut desktop = Desktop::default();

        assert_eq!(desktop.command(0, "unknown", -1, ""), Err("Choose a screen.".into()));
        assert_eq!(
            desktop.command(0, "unknown", 0, ""),
            Err("This action isn't available on Wayland.".into())
        );
    }

    #[test]
    fn picker_commands_use_the_reserved_control_slot() {
        let mut desktop = Desktop::default();

        assert_eq!(desktop.command(0, "picker_focus", -1, ""), Ok(json!({"status":"cancelled"})));
        assert_eq!(
            desktop.command(0, "picker_focus", 0, ""),
            Err("This action isn't available on Wayland.".into())
        );
        assert_eq!(
            desktop.command(0, "picker_focus", files::PICKER_SLOT, ""),
            Err("Choose a screen.".into())
        );
    }

    #[test]
    fn picker_resize_uses_the_picker_client() {
        let mut desktop = Desktop::default();

        assert_eq!(desktop.command(0, "resize", files::PICKER_SLOT, ""), Err(GONE.into()));
    }

    #[test]
    fn screen_releases_allow_any_nonnegative_number() {
        let mut desktop = Desktop::default();

        assert_eq!(desktop.command(0, "release", 73, ""), Ok(json!({"active":-1})));
    }

    #[test]
    fn pump_replies_in_the_callers_coverage_format() {
        let mut desktop = Desktop::default();

        assert_eq!(desktop.command(0, "pump", 5, ""), Ok(json!({"count":0,"covered":0})));
        assert_eq!(desktop.command(0, "pump", 0, "[73]"), Ok(json!({"count":0,"covered":[]})));
        assert_eq!(desktop.command(0, "pump", 0, "not JSON"), Ok(json!({"count":0,"covered":[]})));
    }

    #[test]
    fn legacy_pump_maps_mask_bits_to_hidden_screens() {
        let request = PumpRequest::from_wire(5, "");

        assert_eq!(request.hidden, BTreeSet::from([0, 2]));
        assert_eq!(request.covered(vec![0, 2]), json!(5));
    }

    #[test]
    fn negative_pump_only_checks_liveness() {
        let request = PumpRequest::from_wire(-1, "");

        assert!(!request.take_events);
        assert!(request.hidden.is_empty());
    }

    #[cfg(feature = "godot")]
    #[test]
    fn worker_commands_only_decode_payloads_in_the_reserved_control_slot() {
        let mut desktop = Desktop::default();

        for action in ["agent_select", "agent_permission"] {

            assert_eq!(desktop.command(0, action, -1, "malformed"), Err(GONE.into()));
            assert_eq!(desktop.command(0, action, -2, "malformed"), Err("Choose a screen.".into()));
            assert_eq!(
                desktop.command(0, action, 0, "malformed"),
                Err("This action isn't available on Wayland.".into())
            );

        }
    }
}
