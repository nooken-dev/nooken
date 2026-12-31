//! The profile owns the process for a reviewed native companion.
#[path = "managed_companion/package.rs"]
mod package;

use crate::jobs::{Context, Jobs};
use package::{Install, Release};
use serde_json::{Value, json};

use std::{
    fs::{self, File},
    io,
    net::{Ipv4Addr, TcpListener},
    os::fd::AsRawFd,
    path::Path,
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex, MutexGuard},
    thread,
    time::{Duration, Instant},
};

const PORT: u16 = 37462;
const ORIGIN: &str = "http://127.0.0.1:37462";
const HEALTH_URL: &str = "http://127.0.0.1:37462/status";
const CANCELLED: &str = "The companion start was canceled.";
const STOPPED: &str = "The Snapmaker U1 companion stopped before it was ready.";
const OCCUPIED: &str = "Port 37462 is already in use. Close the other service and try again.";
const REPAIR: &str = "Repair the Snapmaker U1 companion before starting it.";

/// Owns the one companion session for a locked profile.
#[derive(Default)]
pub(crate) struct Companion {
    session: Arc<Mutex<Option<Session>>>,
}

#[cfg(test)]
#[path = "managed_companion/tests.rs"]
mod tests;

struct Session {
    // The token prevents a canceled worker from claiming a later start of the same release.
    token: Arc<()>,
    release: Release,
    phase: Phase,
}

enum Phase {
    Preparing,
    Checking(OwnedChild),
    Running(OwnedChild),
    Failed(String),
}

struct Start {
    session: Arc<Mutex<Option<Session>>>,
    token: Arc<()>,
}

struct OwnedChild(Child);

impl Companion {
    /// Describes only a curated companion on a supported target.
    ///
    /// # Errors
    /// Rejects unsupported companion and plugin identities.
    pub(crate) fn describe(companion_id: &str, plugin_id: &str) -> Result<Value, String> {
        let release = Release::for_plugin(companion_id, plugin_id).ok_or("This plugin has no supported managed companion.")?;

        Ok(json!({"name":release.display_name(),"platform":"Linux x86-64","origin":ORIGIN}))
    }

    /// Accepts only a compiled-in companion and plugin identity pair.
    pub(crate) fn supported(companion_id: &str, plugin_id: &str) -> bool {
        Release::for_plugin(companion_id, plugin_id).is_some()
    }

    /// Stages the release authorized for this exact plugin package without starting a process.
    ///
    /// # Errors
    /// Rejects unapproved identities, digests, and requests when the native worker queue is full.
    pub(crate) fn provision(
        &self,
        jobs: &mut Jobs,
        root: &Path,
        companion_id: &str,
        plugin_id: &str,
        package_sha256: &str,
    ) -> Result<Value, String> {
        let release = Release::authorized(companion_id, plugin_id, package_sha256)?;
        let session = self.session.clone();

        jobs.submit(root, "companion_provision".into(), move |context, root| {

            Install::provision(context, root, release)?;

            let mut session = lock(&session);

            if session
                .as_ref()
                .is_some_and(|active| active.release == release && matches!(active.phase, Phase::Failed(_)))
            {
                *session = None;
            }

            Ok(json!({"status":"installed"}))

        })
    }

    /// Revalidates the staged executable and starts it on a worker.
    ///
    /// # Errors
    /// Rejects unsupported packages, competing launches, and requests when the worker queue is full.
    pub(crate) fn start(
        &self,
        jobs: &mut Jobs,
        root: &Path,
        companion_id: &str,
        plugin_id: &str,
        package_sha256: &str,
    ) -> Result<Value, String> {
        let release = Release::authorized(companion_id, plugin_id, package_sha256)?;
        let mut session = lock(&self.session);

        reap_exited(&mut session);

        if let Some(active) = session.as_ref().filter(|active| !matches!(active.phase, Phase::Failed(_))) {

            if active.release == release && matches!(active.phase, Phase::Running(_)) {

                let start = Start {
                    session: self.session.clone(),
                    token: active.token.clone(),
                };

                drop(session);

                return jobs.submit(root, "companion_start".into(), move |context, _| {

                    let mut session = lock(&start.session);

                    reap_exited(&mut session);

                    let active = start.active(context, &mut session)?;

                    if let Phase::Failed(error) = &active.phase {
                        return Err(error.clone());
                    }

                    Ok(json!({"status":"running"}))

                });

            }

            return Err("A Snapmaker U1 companion session is already active.".into());

        }

        let token = Arc::new(());

        *session = Some(Session {
            token: token.clone(),
            release,
            phase: Phase::Preparing,
        });

        drop(session);

        let start = Start {
            session: self.session.clone(),
            token,
        };

        jobs.submit(root, "companion_start".into(), move |context, root| {

            if let Err(error) = start.run(context, root, release) {

                start.failed(context, &error);
                return Err(error);

            }

            Ok(json!({"status":"running"}))

        })
    }

    /// Reports state for the exact approved plugin package. Start independently verifies cached bytes.
    ///
    /// # Errors
    /// Rejects unapproved digests and unsafe storage.
    pub(crate) fn status(&self, root: &Path, companion_id: &str, plugin_id: &str, package_sha256: &str) -> Result<Value, String> {
        if !Self::supported(companion_id, plugin_id) {
            return Ok(json!({"status":"unsupported"}));
        }

        let release = Release::authorized(companion_id, plugin_id, package_sha256)?;
        let mut session = lock(&self.session);

        reap_exited(&mut session);

        if let Some(active) = session.as_ref().filter(|active| active.release == release) {

            let status = match active.phase {
                Phase::Preparing | Phase::Checking(_) => "starting",
                Phase::Running(_) => "running",
                Phase::Failed(ref error) => return Ok(json!({"status":"error","error":error})),
            };

            return Ok(json!({"status":status}));

        }

        drop(session);

        let status = if Install::staged(root, release)? { "installed" } else { "missing" };

        Ok(json!({"status":status}))
    }

    /// Cancels a start and terminates only a child created by this bridge.
    ///
    /// # Errors
    /// Rejects an unsupported plugin identity.
    pub(crate) fn stop(&self, plugin_id: &str) -> Result<Value, String> {
        if Release::for_plugin_id(plugin_id).is_none() {
            return Err("This plugin has no supported managed companion.".into());
        }

        self.stop_owned();
        Ok(json!({"status":"stopped"}))
    }

    /// Clears the session and reaps its child before another start can take the slot.
    fn stop_owned(&self) {
        let mut session = lock(&self.session);

        *session = None;
    }
}

impl Drop for Companion {
    fn drop(&mut self) {
        self.stop_owned();
    }
}

impl Start {
    /// Opens staged bytes, verifies them, and runs exactly that immutable executable.
    ///
    /// # Errors
    /// Returns an error for invalid cache contents, cancellation, port conflicts, or failed readiness.
    fn run(&self, context: &Context, root: &Path, release: Release) -> Result<(), String> {
        let Some(install) = Install::open(root, release, false)? else {
            return Err(REPAIR.into());
        };

        let Some(bytes) = install.cached(release)? else {
            return Err(REPAIR.into());
        };

        let executable = bytes.seal()?;
        let data = install.data_dir()?;

        {
            let mut session = lock(&self.session);
            let active = self.active(context, &mut session)?;

            // Test the actual IPv4 listener before spawn. Readiness checks socket ownership
            // separately because another process could bind after this probe.
            check_port(PORT)?;

            let child = command(&executable, &data)
                .spawn()
                .map_err(|_| "Could not start the Snapmaker U1 companion.")?;

            active.phase = Phase::Checking(OwnedChild(child));
        }

        self.wait_until_ready(context, release)
    }

    /// Confirms the same start request still owns the slot and has not been canceled.
    ///
    /// # Errors
    /// Returns cancellation if the job was stopped or the slot was replaced.
    fn active<'session>(&self, context: &Context, session: &'session mut Option<Session>) -> Result<&'session mut Session, String> {
        session
            .as_mut()
            .filter(|active| !context.cancelled() && Arc::ptr_eq(&active.token, &self.token))
            .ok_or_else(|| CANCELLED.into())
    }

    /// Retains the startup failure and stops any child associated with that request.
    fn failed(&self, context: &Context, error: &str) {
        if let Ok(active) = self.active(context, &mut lock(&self.session)) {
            active.phase = Phase::Failed(error.into());
        }
    }

    /// Waits briefly for the owned process to serve the expected version.
    ///
    /// # Errors
    /// The process must stay alive and answer the fixed loopback readiness endpoint before the timeout.
    fn wait_until_ready(&self, context: &Context, release: Release) -> Result<(), String> {
        let agent = readiness_agent();
        let deadline = Instant::now() + Duration::from_secs(5);

        while Instant::now() < deadline {

            {
                let mut session = lock(&self.session);
                let active = self.active(context, &mut session)?;

                let Phase::Checking(child) = &mut active.phase else {
                    return Err(STOPPED.into());
                };

                if !child.alive() {
                    return Err(STOPPED.into());
                }
            }

            if ready(&agent, HEALTH_URL, release) {

                let mut session = lock(&self.session);
                let active = self.active(context, &mut session)?;

                let Phase::Checking(mut child) = std::mem::replace(&mut active.phase, Phase::Preparing) else {
                    return Err(STOPPED.into());
                };

                if !child.alive() {
                    return Err(STOPPED.into());
                }

                if !owns_listener(child.0.id(), PORT) {
                    return Err(OCCUPIED.into());
                }

                active.phase = Phase::Running(child);
                return Ok(());

            }

            thread::sleep(Duration::from_millis(60));

        }

        Err("The Snapmaker U1 companion did not become ready. Try again.".into())
    }
}

impl Drop for Start {
    fn drop(&mut self) {
        let mut session = lock(&self.session);

        if session
            .as_ref()
            .is_some_and(|active| Arc::ptr_eq(&active.token, &self.token) && matches!(active.phase, Phase::Preparing | Phase::Checking(_)))
        {
            *session = None;
        }
    }
}

impl OwnedChild {
    /// Checks liveness only through the child handle owned by this bridge.
    fn alive(&mut self) -> bool {
        matches!(self.0.try_wait(), Ok(None))
    }
}

impl Drop for OwnedChild {
    fn drop(&mut self) {
        if self.alive() {

            let _ = self.0.kill();
            let _ = self.0.wait();

        }
    }
}

/// Releases a finished child's session without touching other processes.
fn reap_exited(session: &mut Option<Session>) {
    if let Some(Session {
        phase: phase @ Phase::Running(_),
        ..
    }) = session
        && let Phase::Running(child) = phase
        && !child.alive()
    {
        *phase = Phase::Failed("The Snapmaker U1 companion stopped. Try again.".into());
    }
}

/// Keeps cleanup available after a worker panic.
fn lock(session: &Mutex<Option<Session>>) -> MutexGuard<'_, Option<Session>> {
    session.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// Ensures the loopback port is free before starting the owned child.
///
/// # Errors
/// Reports a collision without attempting to stop or contact the port owner.
fn check_port(port: u16) -> Result<(), String> {
    TcpListener::bind((Ipv4Addr::LOCALHOST, port)).map(drop).map_err(|error| {
        if error.kind() == io::ErrorKind::AddrInUse {
            OCCUPIED.to_owned()
        } else {
            "Could not check the Snapmaker U1 local port.".into()
        }
    })
}

/// Confirms the ready loopback listener belongs to the child even if another process raced the port probe.
fn owns_listener(process_id: u32, port: u16) -> bool {
    let process = format!("/proc/{process_id}");

    let Ok(sockets) = fs::read_to_string(format!("{process}/net/tcp")) else {
        return false;
    };

    let address = format!("0100007F:{port:04X}");

    let Some(inode) = sockets.lines().skip(1).find_map(|line| {

        let mut columns = line.split_ascii_whitespace();
        let local_address = columns.nth(1)?;
        let state = columns.nth(1)?;

        if local_address == address && state == "0A" {
            columns.nth(5)
        } else {
            None
        }

    }) else {
        return false;
    };

    let socket = format!("socket:[{inode}]");

    let Ok(descriptors) = fs::read_dir(format!("{process}/fd")) else {
        return false;
    };

    descriptors
        .flatten()
        .any(|descriptor| fs::read_link(descriptor.path()).is_ok_and(|link| link == Path::new(&socket)))
}

/// Builds the only supported launch command from the sealed asset and the private data directory.
fn command(executable: &File, data: &Path) -> Command {
    let mut command = Command::new(format!("/proc/self/fd/{}", executable.as_raw_fd()));

    command
        .arg("--port")
        .arg(PORT.to_string())
        .arg("--data-dir")
        .arg(data)
        .current_dir(data)
        .env_clear()
        .env("HOME", data)
        .env("XDG_CONFIG_HOME", data)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    command
}

/// Creates a bounded, direct HTTP client for the fixed loopback readiness endpoint.
fn readiness_agent() -> ureq::Agent {
    ureq::Agent::config_builder()
        .proxy(None)
        .max_redirects(0)
        .timeout_global(Some(Duration::from_millis(300)))
        .build()
        .into()
}

/// Checks the fixed endpoint without following redirects or treating a printer as a readiness prerequisite.
fn ready(agent: &ureq::Agent, health_url: &str, release: Release) -> bool {
    let Ok(mut response) = agent.get(health_url).call() else {
        return false;
    };

    if response.status() != 200 {
        return false;
    }

    let Ok(status) = response.body_mut().with_config().limit(64 * 1024).read_json::<Value>() else {
        return false;
    };

    status["companion"] == release.companion_id()
        && status["companion_version"] == release.version()
        && matches!(status["state"].as_str(), Some("unpaired" | "connecting" | "offline" | "ready"))
}
