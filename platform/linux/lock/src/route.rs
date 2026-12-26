use std::{
    env,
    error::Error,
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    os::unix::fs::{MetadataExt, OpenOptionsExt, PermissionsExt},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

use serde::{Deserialize, Serialize};

use crate::{auth, marker, session};

const SWAYLOCK: &str = "/usr/bin/swaylock";
const OMARCHY_LOCK: &str = "/usr/bin/omarchy-system-lock";
const OMARCHY_SHELL: &str = "/usr/bin/omarchy-shell";
const LOCK_TIMEOUT: Duration = Duration::from_secs(4);
const RENDER_PREPARE_LIMIT: Duration = Duration::from_millis(350);

#[derive(Clone, Copy, Debug, Default, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "kebab-case")]
enum Provider {
    #[default]
    System,
    PuffinBay,
    Omarchy,
    Swaylock,
    Custom,
}

#[derive(Serialize)]
pub struct Status {
    provider: Provider,
    providers: Vec<Provider>,
    can_prepare_sleep: bool,
}

fn config_dir() -> Result<PathBuf, Box<dyn Error>> {
    use uzers::os::unix::UserExt;
    // Desktop hooks and the game can run with different XDG profile directories.
    let user =
        uzers::get_user_by_uid(uzers::get_current_uid()).ok_or("No desktop login account.")?;
    Ok(user.home_dir().join(".config/puffin-bay"))
}

fn config_path() -> Result<PathBuf, Box<dyn Error>> {
    Ok(config_dir()?.join("lock-provider.json"))
}

fn custom_command() -> Option<PathBuf> {
    let path = config_dir().ok()?.join("lock-command");
    fs::metadata(&path)
        .ok()
        .filter(|file| {
            file.is_file()
                && file.uid() == uzers::get_current_uid()
                && file.permissions().mode() & 0o100 != 0
                && file.mode() & 0o022 == 0
        })
        .map(|_| path)
}

fn default_provider() -> Provider {
    let dedicated = env::var("NOOKEN_DEDICATED_DESKTOP")
        .map(|setting| setting == "1")
        .unwrap_or_else(|_| matches!(env::var("XDG_CURRENT_DESKTOP").as_deref(), Ok("Nooken" | "PuffinBay")));
    if dedicated {
        Provider::PuffinBay
    } else {
        Provider::System
    }
}

fn configured() -> Result<Provider, Box<dyn Error>> {
    match fs::read(config_path()?) {
        Ok(contents) => Ok(serde_json::from_slice(&contents)?),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(default_provider()),
        Err(error) => Err(error.into()),
    }
}

fn stock_provider() -> Option<Provider> {
    if env::var_os("SWAYSOCK").is_some() && Path::new(SWAYLOCK).is_file() {
        Some(Provider::Swaylock)
    } else if omarchy_available() {
        Some(Provider::Omarchy)
    } else {
        None
    }
}

fn omarchy_available() -> bool {
    env::var_os("HYPRLAND_INSTANCE_SIGNATURE").is_some()
        && Path::new(OMARCHY_LOCK).is_file()
        && Path::new(OMARCHY_SHELL).is_file()
}

pub fn status() -> Result<Status, Box<dyn Error>> {
    let provider = configured()?;
    let mut providers = vec![Provider::System];
    let supports_session_lock = session::supported();
    if supports_session_lock && auth::policy().is_some() && auth::user().is_some() {
        providers.push(Provider::PuffinBay);
    }
    if omarchy_available() {
        providers.push(Provider::Omarchy);
    }
    if supports_session_lock && Path::new(SWAYLOCK).is_file() {
        providers.push(Provider::Swaylock);
    }
    if custom_command().is_some() {
        providers.push(Provider::Custom);
    }
    let can_prepare_sleep = if provider == Provider::System {
        stock_provider().is_some()
    } else {
        providers.contains(&provider)
    };
    Ok(Status {
        provider,
        providers,
        can_prepare_sleep,
    })
}

pub fn set(id: &str) -> Result<(), Box<dyn Error>> {
    let provider: Provider = serde_json::from_value(serde_json::Value::String(id.into()))?;
    if !status()?.providers.contains(&provider) {
        return Err("That lock screen is unavailable in this Wayland session.".into());
    }
    let path = config_path()?;
    let dir = path.parent().ok_or("No desktop configuration directory.")?;
    fs::create_dir_all(dir)?;
    // Use an exclusive temporary file so simultaneous changes never leave a partial setting.
    let temporary = path.with_extension(format!("{}.tmp", std::process::id()));
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&temporary)?;
    let result = (|| -> Result<(), Box<dyn Error>> {
        serde_json::to_writer(&mut file, &provider)?;
        file.write_all(b"\n")?;
        file.sync_all()?;
        fs::rename(&temporary, path)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(temporary);
    }
    result
}

pub fn session_file(kind: &str) -> Result<File, Box<dyn Error>> {
    let runtime =
        PathBuf::from(env::var_os("XDG_RUNTIME_DIR").ok_or("No Wayland runtime directory.")?);
    let display = env::var_os("WAYLAND_DISPLAY").ok_or("No Wayland display.")?;
    let meta = fs::metadata(&runtime)?;
    if !runtime.is_absolute()
        || !meta.is_dir()
        || meta.uid() != uzers::get_current_uid()
        || meta.mode() & 0o077 != 0
    {
        return Err(
            "The Wayland runtime directory must be owned by the login user and private.".into(),
        );
    }
    let file = marker::path(&runtime, &display, kind);
    Ok(OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW)
        .open(file)?)
}

pub fn lock(from_game: bool, boot: bool) -> Result<(), Box<dyn Error>> {
    if auth::user().is_none() {
        return Err("The lock screen requires an unprivileged desktop account.".into());
    }
    let chosen = if boot {
        Provider::PuffinBay
    } else {
        configured()?
    };
    let provider = if chosen == Provider::System {
        stock_provider()
    } else {
        Some(chosen)
    };
    if provider.is_none() && from_game {
        return Command::new("/usr/bin/loginctl")
            .args(["lock-session", "self"])
            .status()?
            .success()
            .then_some(())
            .ok_or_else(|| "The desktop did not accept the lock request.".into());
    }
    let provider =
        provider.ok_or("Connect a supported desktop locker before using this lock hook.")?;
    let start = Instant::now();
    let ready = session_file("ready")?;
    let starting = session_file("start")?;
    // Lid, shortcut, idle and PrepareForSleep can all arrive together.
    loop {
        if marker::held(&ready)? {
            return Ok(());
        }
        match starting.try_lock() {
            Ok(()) => break,
            Err(std::fs::TryLockError::WouldBlock) if start.elapsed() < LOCK_TIMEOUT => {
                thread::sleep(Duration::from_millis(25))
            }
            Err(error) => return Err(error.into()),
        }
    }
    if marker::held(&ready)? {
        return Ok(());
    }
    // Native FIFO presentation can stall the game's main loop once its
    // surface is covered. Give running players a bounded chance to stop
    // rendering before the compositor redirects input and hides the game.
    let _rendering = rendering_barrier();
    if provider == Provider::Omarchy {
        return omarchy(start);
    }
    if provider == Provider::Custom {
        let custom =
            custom_command().ok_or("The configured desktop lock command is unavailable.")?;
        return Command::new("/usr/bin/timeout")
            .arg("3s")
            .arg(custom)
            .arg("--ready")
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()?
            .success()
            .then_some(())
            .ok_or_else(|| "The custom locker did not confirm a secured session.".into());
    }
    let child_mode = match provider {
        Provider::PuffinBay => "--native",
        Provider::Swaylock => "--sway",
        _ => return Err("No session locker is available.".into()),
    };
    let mut child = Command::new(env::current_exe()?)
        .arg(child_mode)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()?;
    loop {
        if marker::held(&ready)? {
            return Ok(());
        }
        if child.try_wait()?.is_some() || start.elapsed() >= LOCK_TIMEOUT {
            // Do not kill a client that may already own the compositor lock.
            return Err(
                "The Wayland compositor did not confirm the lock before the deadline.".into(),
            );
        }
        thread::sleep(Duration::from_millis(25));
    }
}

fn rendering_barrier() -> Option<File> {
    let rendering = session_file("rendering").ok()?;
    let start = Instant::now();
    loop {
        match rendering.try_lock() {
            Ok(()) => return Some(rendering),
            Err(std::fs::TryLockError::WouldBlock) if start.elapsed() < RENDER_PREPARE_LIMIT => {
                thread::sleep(Duration::from_millis(10));
            }
            Err(_) => return None,
        }
    }
}

pub fn sway() -> Result<(), Box<dyn Error>> {
    let ready = session_file("ready")?;
    let mut child = Command::new(SWAYLOCK)
        .args(["--ready-fd", "1"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .spawn()?;
    let mut notification = [0];
    child
        .stdout
        .take()
        .ok_or("Swaylock did not open a readiness pipe.")?
        .read_exact(&mut notification)?;
    if notification != [b'\n'] {
        return Err("Swaylock did not report a secured session.".into());
    }
    ready.lock()?;
    child.wait()?;
    Ok(())
}

fn omarchy(start: Instant) -> Result<(), Box<dyn Error>> {
    if !omarchy_available() {
        return Err("The Omarchy shell is unavailable in this session.".into());
    }
    let check = || {
        Command::new("/usr/bin/timeout")
            .args(["0.25s", OMARCHY_SHELL, "lock", "status"])
            .stderr(Stdio::null())
            .output()
            .ok()
            .and_then(|result| serde_json::from_slice::<serde_json::Value>(&result.stdout).ok())
            .is_some_and(|status| status["secure"] == true)
    };
    if check() {
        return Ok(());
    }
    Command::new("/usr/bin/timeout")
        .args(["1s", OMARCHY_LOCK])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()?;
    while start.elapsed() < LOCK_TIMEOUT {
        if check() {
            return Ok(());
        }
        thread::sleep(Duration::from_millis(50));
    }
    Err("The Omarchy shell did not confirm the session lock.".into())
}
