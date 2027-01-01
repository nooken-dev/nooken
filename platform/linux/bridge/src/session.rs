//! Linux app identity and launch settings. A Wayland socket isolates display
//! traffic, while the profile determines which documents and cookies reopen.
use super::{application, profiles, registry::installed_id, sandbox_browser};
use rustix::fs::{Access, AtFlags, CWD, accessat};
use serde::Deserialize;

use std::{
    collections::HashSet,
    ffi::OsString,
    fs,
    io::Write,
    os::unix::fs::{DirBuilderExt, MetadataExt},
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

/// A computer is the persistent object identity, never a numbered monitor.
/// An empty computer ID with instance zero keeps the original personal profile.
#[derive(Clone, Default, PartialEq, Eq, Deserialize)]
#[cfg_attr(test, derive(Debug))]
#[serde(deny_unknown_fields)]
pub(super) struct Launch {
    pub(super) kind: String,
    #[cfg(feature = "godot")]
    #[serde(default, deserialize_with = "supplied")]
    pub(super) authorization: Option<serde_json::Value>,
    #[cfg(feature = "godot")]
    #[serde(default, deserialize_with = "supplied")]
    pub(super) agent_lesson: Option<[String; 2]>,
    #[serde(default)]
    pub(super) computer: String,
    #[serde(default)]
    pub(super) instance: u64,
    #[serde(default)]
    pub(super) shared: bool,
    #[serde(default)]
    pub(super) new_window: bool,
    #[serde(default)]
    restore_session: bool,
    #[serde(default)]
    pub(super) sandbox_qa: bool,
    #[serde(default, deserialize_with = "supplied")]
    previous_portable: Option<String>,
    #[serde(default)]
    pub(super) resume: bool,
    #[serde(default, deserialize_with = "supplied")]
    folder: Option<PathBuf>,
    #[serde(default, deserialize_with = "supplied")]
    url: Option<String>,
    #[serde(default)]
    extra_tabs: Vec<String>,
    #[serde(default, deserialize_with = "supplied")]
    relative: Option<String>,
    #[serde(default, deserialize_with = "supplied")]
    target: Option<PathBuf>,
    #[serde(default, deserialize_with = "supplied")]
    pub(super) link: Option<String>,
    #[serde(skip)]
    pub(super) desktop_browser: bool,
}

// An omitted target may use a default. An explicit JSON null must fail.
fn supplied<'de, D: serde::Deserializer<'de>, T: Deserialize<'de>>(input: D) -> Result<Option<T>, D::Error> {
    T::deserialize(input).map(Some)
}

pub(crate) fn web_link(link: &str) -> bool {
    // A literal web URL only. URL parsers can otherwise accept stripped
    // whitespace, an empty userinfo component or a shorthand like "http:a".
    link.len() <= 8192
        && !link.chars().any(|c| c.is_control() || c.is_whitespace() || c == '\\')
        && link.split_once("://").is_some_and(|(scheme, rest)| {

            let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();

            (scheme.eq_ignore_ascii_case("http") || scheme.eq_ignore_ascii_case("https"))
                && !authority.is_empty()
                && !authority.contains('@')

        })
        && crate::web_url::is_http(link)
}

/// A link in an app's own scheme, such as a sign-in returning to that app. Web
/// links and files have their own routes. A scheme can never start an option.
pub(crate) fn app_link(link: &str) -> bool {
    !link.contains(char::is_control)
        && link.split_once(':').is_some_and(|(scheme, _)| {
            scheme.starts_with(|c: char| c.is_ascii_alphabetic())
                && scheme.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'-' | b'.'))
                && !["http", "https", "file"].iter().any(|other| scheme.eq_ignore_ascii_case(other))
        })
}

// A hosted sign-in handoff has to reach Firefox without its credential in argv.
fn owner_browser_page(page: &Path, runtime: &Path) -> bool {
    let folder = runtime.join("nooken-browser");

    if !runtime.is_absolute()
        || page.parent() != Some(folder.as_path())
        || !page
            .file_name()
            .and_then(|name| name.to_str())
            .is_some_and(|name| name.starts_with("open-") && name.ends_with(".html"))
    {
        return false;
    }

    let uid = rustix::process::geteuid().as_raw();
    let private = |info: &fs::Metadata| info.uid() == uid && info.mode() & 0o077 == 0;

    [runtime, folder.as_path()]
        .iter()
        .all(|path| fs::symlink_metadata(path).is_ok_and(|info| info.is_dir() && private(&info)))
        && fs::symlink_metadata(page).is_ok_and(|info| info.is_file() && private(&info))
}

fn firefox_profile(command: &mut Command, folder: &Path) {
    command.env("NOOKEN_FIREFOX_PROFILE", folder);
    // An installed browser wrapper can outlive the game release that created it.
    command.env(format!("{}_FIREFOX_PROFILE", "nooken".to_ascii_uppercase()), folder);
}

impl Launch {
    pub(super) fn with_kind(kind: &str) -> Self {
        Self {
            kind: kind.into(),
            ..Self::default()
        }
    }

    pub(super) fn parse(argument: &str) -> Result<Self, String> {
        let mut request = if argument.trim_start().starts_with('{') {
            serde_json::from_str(argument).map_err(|_| "Invalid Linux app session. Check the app, folder, file and link.")?
        } else {
            Self::with_kind(argument)
        };

        #[cfg(feature = "godot")]
        if request.authorization.is_some() && (request.kind != "terminal" || request.folder.is_some()) {
            return Err("System settings require a fresh Terminal.".into());
        }

        #[cfg(feature = "godot")]
        if let Some([action, provider]) = &request.agent_lesson
            && (request.kind != "terminal"
                || request.authorization.is_some()
                || !matches!(action.as_str(), "signin" | "chat")
                || !matches!(provider.as_str(), "codex" | "claude" | "opencode" | "gemini" | "copilot" | "cursor"))
        {
            return Err("Choose a tutorial agent and a sign-in or chat session.".into());
        }

        // The desktop registry must also resolve an installed ID before
        // launch. A well-formed ID alone never authorizes an executable.
        if !request.installed() {
            application(&request.kind)?;
        }

        if (request.sandbox_qa && !request.persistent_sandbox_browser())
            || ((request.new_window || request.restore_session) && !request.browser())
            || request.previous_portable.as_ref().is_some_and(|owner| {
                !request.shared
                    || request.kind != "chrome"
                    || !owner
                        .strip_prefix("@desk:")
                        .and_then(|id| serde_json::from_str::<[String; 2]>(id).ok())
                        .is_some_and(|[corner, desk]| !corner.is_empty() && desk.is_empty())
            })
        {
            return Err("Choose a valid browser profile.".into());
        }

        if request.resume && request.kind != "claude" {
            return Err("Only Claude Code accepts a session picker request.".into());
        }

        if let Some(link) = &request.link
            && (!(request.opens_links() || request.kind == "default_app")
                || request.target.is_some()
                || request.url.is_some()
                || !app_link(link))
        {
            return Err("Choose a link that this app can open.".into());
        }

        match (request.kind.as_str(), &request.target) {
            ("default_app", Some(path)) if path.is_absolute() && (path.is_file() || path.is_dir()) => {}
            ("chrome", Some(path))
                if cfg!(feature = "godot") && request.url.is_none() && !request.new_window && path.is_absolute() && path.is_file() => {}
            ("firefox", Some(path))
                if cfg!(feature = "godot")
                    && request.url.is_none()
                    && !request.new_window
                    && std::env::var_os("XDG_RUNTIME_DIR").is_some_and(|runtime| owner_browser_page(path, Path::new(&runtime))) => {}
            ("default_app", None) if request.link.is_some() => {}
            ("default_app", _) | (_, Some(_)) => return Err("Choose an available local file or folder.".into()),
            _ => {}
        }

        if (request.url.is_none() && !request.extra_tabs.is_empty())
            || request.extra_tabs.len() > 3
            || request
                .url
                .iter()
                .chain(&request.extra_tabs)
                .any(|link| (!request.browser() && !request.installed()) || !web_link(link))
        {
            return Err("Choose an HTTP or HTTPS link without credentials for a browser.".into());
        }

        if let Some(relative) = &request.relative
            && (request.kind != "editor" || request.folder.is_none() || !crate::files::relative_path(relative))
        {
            return Err("Choose a file inside a Mousepad project folder.".into());
        }

        if let Some(folder) = &request.folder {

            if !request.uses_terminal() && !matches!(request.kind.as_str(), "editor" | "nautilus") {
                return Err("Choose Files, a terminal app or Mousepad to open a project folder.".into());
            }

            if !folder.is_absolute() {
                return Err("Choose an absolute Linux project folder.".into());
            }

            if !folder.is_dir() || accessat(CWD, folder, Access::READ_OK | Access::EXEC_OK, AtFlags::EACCESS).is_err() {
                return Err("The project folder is missing or inaccessible.".into());
            }

        }

        if request.shared && (request.browser() || request.kind == "t3") {

            request.computer.clear();
            request.instance = 0;

        }

        Ok(request)
    }

    pub(super) fn title<'a>(&'a self, title: &'a str, fallback: &'a str) -> &'a str {
        // Mousepad includes the parent directory after the leaf name.
        // Let the user find the actual document without indexing its full path.
        if self.kind == "editor"
            && let Some(name) = self
                .relative
                .as_deref()
                .and_then(|s| Path::new(s).file_name())
                .and_then(|n| n.to_str())
            && (title.is_empty() || title == fallback || title.contains(name))
        {

            if title.starts_with('*') && title[1..].starts_with(name) {
                return &title[..name.len() + 1];
            }

            return name;

        }

        if self.kind == "editor" && title.contains('/') {

            let label = title.split('/').next().unwrap_or_default().trim_end();
            let leaf = label.trim_end_matches([' ', '-', '(', '[', '~']);

            if !leaf.is_empty() && !leaf.contains("://") {
                return leaf;
            }

        }

        // The client may echo its launch argument in the Wayland title.
        if title.is_empty()
            || self.url.iter().chain(&self.extra_tabs).chain(&self.link).any(|url| {
                title.contains("://")
                    || url
                        .split_once("://")
                        .is_some_and(|(_, bare)| title.contains(bare.trim_end_matches('/')))
            })
            || ((self.folder.is_some() || (self.browser() && self.target.is_some())) && title.contains('/'))
        {
            fallback
        } else {
            title
        }
    }

    pub(super) fn installed(&self) -> bool {
        installed_id(&self.kind)
    }

    pub(super) fn uses_terminal(&self) -> bool {
        matches!(self.kind.as_str(), "terminal" | "codex" | "opencode" | "claude")
    }

    pub(super) fn terminal_command(&self) -> bool {
        #[cfg(feature = "godot")]
        if self.authorization.is_some() || self.agent_lesson.is_some() {
            return true;
        }

        matches!(self.kind.as_str(), "codex" | "opencode" | "claude")
    }

    pub(super) fn has_web_target(&self) -> bool {
        self.url.is_some()
    }

    pub(super) fn browser(&self) -> bool {
        matches!(self.kind.as_str(), "firefox" | "chrome")
    }

    fn sandbox_firefox(&self) -> bool {
        self.kind == "firefox" && self.computer == "sandbox" && !self.shared && !self.desktop_browser
    }

    pub(super) fn probes_browser_site(&self) -> bool {
        self.sandbox_firefox()
    }

    pub(super) fn persistent_sandbox_browser(&self) -> bool {
        self.sandbox_firefox() && self.instance == 0
    }

    pub(super) fn scoped(&self) -> bool {
        !self.shared && !self.computer.is_empty()
    }

    /// Built-in apps that can keep the user's regular profile. Each has one
    /// copy per profile and accepts links after it has started.
    pub(super) fn built_in_handler(kind: &str) -> bool {
        matches!(kind, "firefox" | "chrome" | "t3")
    }

    fn opens_links(&self) -> bool {
        self.installed() || Self::built_in_handler(&self.kind)
    }

    /// What to send the app once it has a window in this session.
    pub(super) fn app_request(&self) -> Option<serde_json::Value> {
        // A copy on the host desktop can share this profile and take over the
        // launch. No window opens here in that case, so the link stays here.
        if let Some(link) = &self.link
            && Self::built_in_handler(&self.kind)
        {
            return Some(serde_json::json!({"app_link":link}));
        }

        if self.kind == "chrome"
            && let Some(path) = &self.target
        {
            return Some(serde_json::json!({"chrome_file":path}));
        }

        if self.kind == "firefox"
            && let Some(path) = &self.target
        {
            return Some(serde_json::json!({"firefox_file":path}));
        }

        if !self.browser() || (self.url.is_none() && !self.new_window) {
            return None;
        }

        let urls: Vec<&str> = self.url.iter().chain(&self.extra_tabs).map(String::as_str).collect();

        Some(serde_json::json!({"browse":urls,"new_window":self.new_window}))
    }

    fn reuse(&self, other: &Self) -> bool {
        matches!(self.kind.as_str(), "firefox" | "chrome" | "t3")
            && (cfg!(feature = "godot") || self.url.is_none())
            && self.kind == other.kind
            && self.computer == other.computer
            && self.instance == other.instance
            && self.shared == other.shared
    }

    /// Reopen a matching profile or reserve an independent instance number
    /// when a multi-window client (such as Mousepad) is already in use.
    pub(super) fn select<'a>(&mut self, live: impl Iterator<Item = (&'a str, &'a Self)>) -> Option<&'a str> {
        let mut taken = HashSet::new();

        for (token, other) in live {

            if self.reuse(other) {
                return Some(token);
            }

            if self.kind == other.kind && self.computer == other.computer {
                taken.insert(other.instance);
            }

        }

        if taken.contains(&self.instance) {

            self.instance = 0;

            while taken.contains(&self.instance) {
                self.instance += 1;
            }

        }

        None
    }

    fn profile(&self, data: &Path) -> Option<PathBuf> {
        // Chrome must never hand Personal launches to the desktop browser.
        // Installed apps get their own XDG directories even on Personal.
        if self.shared && self.kind == "chrome" {
            return Some(data.join("nooken/shared/chrome"));
        }

        let (owner, instance) = if self.shared {
            ("", 0)
        } else {
            (self.computer.as_str(), self.instance)
        };

        if owner.is_empty() && instance == 0 && !matches!(self.kind.as_str(), "chrome" | "nautilus") && !self.installed() {
            return None;
        }

        // Object IDs can contain separators, Unicode and arbitrary project names.
        // Only the digest and a fixed app kind or validated desktop ID enter the path.
        Some(Self::profile_dir(data, owner, &self.kind, instance))
    }

    fn profile_dir(data: &Path, owner: &str, kind: &str, instance: u64) -> PathBuf {
        profiles::folder(data, owner).join(format!("{kind}-{instance}"))
    }

    fn adopt_shared_chrome(&self, data: &Path, shared: &Path) -> std::io::Result<()> {
        let old = std::iter::once("")
            .chain(self.previous_portable.as_deref())
            .map(|owner| Self::profile_dir(data, owner, "chrome", 0))
            .find(|path| path.join("chrome/Local State").is_file());

        let Some(old) = old else {
            return Ok(());
        };

        // Preserve the original data and choose its location once. An existing
        // shared profile wins, including one just selected by another launch.
        match std::os::unix::fs::symlink(old, shared) {
            Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => Ok(()),
            result => result,
        }
    }

    pub(super) fn configure(
        &self,
        command: &mut Command,
        args: &[&str],
        home: &Path,
        project: Option<&Path>,
        root: &Path,
    ) -> std::io::Result<()> {
        if self.folder.is_some() || self.url.is_some() || (self.browser() && self.target.is_some()) {
            // A client may repeat its arguments in startup diagnostics.
            command.stderr(Stdio::null());
        }

        if self.uses_terminal() || self.folder.is_some() {

            let cwd = self
                .folder
                .as_deref()
                .or_else(|| project.filter(|p| p.is_absolute() && p.is_dir()))
                .unwrap_or(home);

            command.current_dir(cwd).env("PWD", cwd).env("NOOKEN_PROJECT", cwd);

        } else {
            command.current_dir(home);
        }

        command.args(args);

        if self.kind == "default_app"
            && let Some(target) = &self.target
        {
            command.arg("--open").arg(target);
        }

        if let Some(link) = &self.link {

            command.stderr(Stdio::null());

            if self.kind == "default_app" {
                command.arg("--isolate").arg(link);
            }

        }

        let qa = if self.persistent_sandbox_browser() {
            sandbox_browser::qa_folder(self.sandbox_qa.then_some(root))
        } else {
            profiles::qa_folder()
        };
        let data = profiles::data_home(qa.as_deref())?;

        self.set_profile(command, &data, qa.as_deref())?;

        if self.browser()
            && let Some(path) = &self.target
        {

            let url = url::Url::from_file_path(path).map_err(|()| std::io::Error::other("Choose an absolute local document."))?;

            if self.kind == "firefox" {
                command.arg("-url");
            }

            command.arg(url.as_str());

        }

        if self.kind == "nautilus"
            && let Some(folder) = &self.folder
        {
            command.arg("--").arg(folder);
        }

        // Chrome takes positional URLs after its options. Firefox keeps all
        // pages in one tab strip when each URL has its own -url option.
        for (index, url) in self.url.iter().chain(&self.extra_tabs).enumerate() {

            match self.kind.as_str() {
                "chrome" if index == 0 && self.new_window => {
                    command.arg("--new-window");
                }

                "firefox" if index == 0 && self.new_window && self.extra_tabs.is_empty() => {
                    command.arg("-new-window");
                }

                "firefox" => {
                    command.arg("-url");
                }

                _ => {}
            }

            command.arg(url);

        }

        if let (Some(folder), Some(relative)) = (&self.folder, &self.relative) {

            // Apply the drawer's registered-project, link, file and privacy
            // checks immediately before handing the absolute path to Mousepad.
            let path = crate::drawer::project_text(root, folder, relative).map_err(std::io::Error::other)?;

            command.arg("--").arg(path);

        }

        Ok(())
    }

    fn set_profile(&self, command: &mut Command, data: &Path, qa: Option<&Path>) -> std::io::Result<()> {
        let directory = |path: &Path| fs::DirBuilder::new().mode(0o700).recursive(true).create(path);

        // Only a player profile can opt in to the desktop keyring.
        command.env("NOOKEN_APP_KEYRING", if qa.is_some() { "0" } else { "1" });

        if let Some(base) = qa {

            if !base.is_absolute() {
                return Err(std::io::Error::other("Expected an absolute QA directory."));
            }

            if self.kind == "nautilus" {

                let home = base.join("home");

                directory(&home)?;
                command.env("HOME", &home).env("PWD", &home).current_dir(home);

            }

            if self.kind == "t3" {

                let home = base.join("t3-home");

                directory(&home)?;
                command.env("HOME", &home).env("T3CODE_HOME", home.join(".t3")).current_dir(home);

            }

            if matches!(self.kind.as_str(), "editor" | "calculator") {
                command.env("GSETTINGS_BACKEND", "keyfile");
            }

            if self.kind == "firefox" {
                firefox_profile(command, &base.join("firefox"));
            }

            if matches!(self.kind.as_str(), "editor" | "calculator" | "t3") {
                command
                    .env("XDG_CONFIG_HOME", base.join("config"))
                    .env("XDG_DATA_HOME", base.join("data"))
                    .env("XDG_CACHE_HOME", base.join("cache"));
            }

        }

        let sandbox_browser = self.persistent_sandbox_browser();
        let profile = if sandbox_browser {
            sandbox_browser::profile(qa)?
        } else if let Some(profile) = self.profile(data) {
            profile
        } else {
            return Ok(());
        };

        if self.scoped() {

            let settings = if self.uses_terminal() {
                profiles::folder(data, &self.computer).join("environment")
            } else {
                profile.clone()
            };

            directory(&settings.join("config"))?;
            command
                .env("XDG_CONFIG_HOME", settings.join("config"))
                .env("XDG_DATA_HOME", settings.join("data"))
                .env("XDG_CACHE_HOME", settings.join("cache"))
                .env("XDG_STATE_HOME", settings.join("state"))
                .env("GSETTINGS_BACKEND", "keyfile");

            // Shells and CLI apps on the desk share their dotfiles and login
            // settings. The app's registered folder still sets its working directory.
            if self.uses_terminal() || self.installed() || self.kind == "default_app" {

                let home = settings.join("home");

                directory(&home)?;
                command.env("HOME", &home).env("ZDOTDIR", &home).env_remove("HISTFILE");

            }

            let cli_home = profiles::folder(data, &self.computer).join("environment/home");

            command
                .env("CODEX_HOME", cli_home.join(".codex"))
                .env("CLAUDE_CONFIG_DIR", cli_home.join(".claude"))
                .env_remove("OPENCODE_CONFIG_DIR");

        }

        if qa.is_none() && self.shared && self.kind == "chrome" {

            directory(profile.parent().expect("profile parent"))?;
            self.adopt_shared_chrome(data, &profile)?;

        }

        match self.kind.as_str() {
            "firefox" => {

                let target = profile.join("firefox");

                // The real launcher seeds its own clean profiles. In disposable
                // tests only, load the exact same local homepage fixture.
                if let Some(base) = qa {

                    let fixture = base.join("firefox/user.js");

                    if fixture.is_file() && !target.exists() {

                        directory(&target)?;
                        fs::copy(fixture, target.join("user.js"))?;

                    }

                }

                if sandbox_browser {
                    command.env("NOOKEN_SANDBOX_FIREFOX", if self.restore_session { "restore" } else { "1" });
                } else if self.restore_session && target.join("prefs.js").is_file() {

                    let mut prefs = fs::OpenOptions::new().append(true).open(target.join("prefs.js"))?;

                    writeln!(prefs, "\nuser_pref(\"browser.sessionstore.resume_session_once\", true);")?;

                }

                firefox_profile(command, &target);

            }

            "t3" => {

                directory(&profile)?;
                // Electron's single-instance lock uses the XDG config directory.
                // T3's server and project database instead live in T3CODE_HOME.
                // Leave the real HOME and CLI credential stores in place.
                command
                    .env("XDG_CONFIG_HOME", profile.join("config"))
                    .env("XDG_CACHE_HOME", profile.join("cache"))
                    .env("T3CODE_HOME", profile.join("state"));

            }

            kind if matches!(kind, "editor" | "calculator" | "chrome" | "nautilus") || self.installed() => {

                // A fresh desktop may have no GTK services to create this
                // parent before Galculator calls mkdir on its own subfolder.
                directory(&profile.join("config"))?;
                // Mousepad can restore another window's documents via dconf,
                // even with its D-Bus single-instance mode disabled. Galculator
                // also saves its settings in the user config directory.
                command
                    .env("XDG_CONFIG_HOME", profile.join("config"))
                    .env("XDG_DATA_HOME", profile.join("data"))
                    .env("XDG_CACHE_HOME", profile.join("cache"))
                    .env("GSETTINGS_BACKEND", "keyfile");

                // Preserve discovery of the user's installed Flatpaks even
                // with an isolated XDG_DATA_HOME for the app itself.
                if self.installed() && std::env::var_os("FLATPAK_USER_DIR").is_none() {
                    command.env("FLATPAK_USER_DIR", data.join("flatpak"));
                }

                if matches!(kind, "chrome" | "nautilus") || self.installed() {

                    command.env("XDG_STATE_HOME", profile.join("state"));

                    if self.desktop_browser || (qa.is_some() && kind != "nautilus") {

                        // Some applications also use dotfiles directly in HOME.
                        let home = profile.join("home");

                        directory(&home)?;
                        command.env("HOME", &home).env("PWD", &home).current_dir(home);

                    }

                }

                if kind == "chrome" {

                    let mut option = OsString::from("--user-data-dir=");

                    option.push(profile.canonicalize()?.join("chrome"));
                    command.env_remove("CHROME_USER_DATA_DIR").arg(option);

                    if self.restore_session {
                        command.arg("--restore-last-session");
                    }

                    if let Some(base) = qa {

                        // Disposable profiles must not create a host keyring
                        // or block the fixture on a first-launch prompt.
                        command
                            .stderr(Stdio::null())
                            .args(["--disable-sync", "--disable-background-networking", "--password-store=basic"]);

                        let fixture = base.join("page.html");

                        if !self.restore_session
                            && self.url.is_none()
                            && self.target.is_none()
                            && fixture.is_file()
                            && let Ok(url) = url::Url::from_file_path(fixture)
                        {
                            command.arg(url.as_str());
                        }

                    }

                }

            }

            _ => {}
        }

        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn scoped(kind: &str, computer: &str, instance: u64) -> Launch {
        Launch::parse(&json!({"kind":kind, "computer":computer, "instance":instance}).to_string()).unwrap()
    }

    #[test]
    fn files_uses_private_preferences_and_disposable_qa_home() {
        let tmp = tempfile::tempdir().unwrap();
        let folder = tmp.path().join("A folder #1");

        fs::create_dir(&folder).unwrap();

        let launch = Launch::parse(&json!({"kind":"nautilus","folder":folder}).to_string()).unwrap();

        assert_eq!(launch.folder.as_ref(), Some(&folder));

        let data = tmp.path().join("data");
        let profile = launch.profile(&data).unwrap();
        let mut cmd = Command::new("never-spawned");

        launch.set_profile(&mut cmd, &data, Some(tmp.path())).unwrap();

        assert_eq!(env(&cmd, "HOME"), Some(tmp.path().join("home")));
        assert_eq!(cmd.get_current_dir(), Some(tmp.path().join("home").as_path()));

        for key in ["XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"] {
            assert!(env(&cmd, key).unwrap().starts_with(&profile));
        }

        assert!(Launch::parse(r#"{"kind":"nautilus","folder":"relative"}"#).is_err());
        assert!(Launch::parse(r#"{"kind":"nautilus","url":"https://example.com"}"#).is_err());
    }

    #[test]
    fn sandbox_firefox_keeps_qa_profiles_across_data_roots() {
        let fixture = tempfile::tempdir().unwrap();
        let profile = fixture.path().join("sandbox-browser/firefox");
        let launch = Launch::parse(r#"{"kind":"firefox","computer":"sandbox","sandbox_qa":true}"#).unwrap();

        for data in ["first-build", "second-build"] {
            let mut command = Command::new("nooken-firefox");
            launch
                .set_profile(&mut command, &fixture.path().join(data), Some(fixture.path()))
                .unwrap();
            assert_eq!(env(&command, "NOOKEN_FIREFOX_PROFILE").as_deref(), Some(profile.as_path()));
            assert_eq!(env(&command, "NOOKEN_APP_KEYRING").as_deref(), Some(Path::new("0")));
        }

        assert!(Launch::parse(r#"{"kind":"firefox","computer":"work","sandbox_qa":true}"#).is_err());
    }

    #[test]
    fn personal_launcher_preserves_existing_profiles() {
        let raw = Launch::parse("firefox").unwrap();

        assert_eq!(raw, scoped("firefox", "", 0));

        assert!(raw.profile(Path::new("/example")).is_none());
        assert!(scoped("t3", "", 0).profile(Path::new("/example")).is_none());

        for invalid in [
            r#"{"kind":"firefox","instance":-1}"#,
            r#"{"kind":"firefox","computer":1}"#,
            r#"{"kind":"firefox","profile":"/tmp/redirect"}"#,
            r#"{"kind":"../firefox"}"#,
            "firefox --profile /tmp/redirect",
        ] {
            assert!(Launch::parse(invalid).is_err(), "accepted {invalid}");
        }
    }

    #[test]
    fn stable_computer_profiles_do_not_depend_on_monitor_slots() {
        let base = Path::new("/safe");
        let computer = "../island//柜台/../../work/b";
        let firefox = scoped("firefox", computer, 0);
        let root = firefox.profile(base).unwrap();

        assert_eq!(root, scoped("firefox", computer, 0).profile(base).unwrap());

        assert!(root.starts_with(base.join("nooken/sessions")));
        assert!(!root.to_str().unwrap().contains(".."));
        assert!(!root.to_str().unwrap().contains("work"));

        for other in [
            scoped("firefox", "work/b", 0),
            scoped("firefox", computer, 1),
            scoped("firefox", "", 1),
            scoped("t3", computer, 0),
            scoped("editor", computer, 0),
        ] {
            assert_ne!(root, other.profile(base).unwrap());
        }
    }

    #[test]
    fn reuse_only_matching_single_instance_clients() {
        for kind in ["t3", "firefox", "chrome"] {

            let first = scoped(kind, "a", 0);

            assert!(first.reuse(&first));
            assert!(!first.reuse(&scoped(kind, "a", 1)));
            assert!(!first.reuse(&scoped(kind, "b", 0)));
            assert!(!first.reuse(&scoped("terminal", "a", 0)));

        }

        for kind in ["editor", "terminal", "calculator"] {

            let launch = scoped(kind, "a", 0);

            assert!(!launch.reuse(&launch));

        }
    }

    #[test]
    fn choose_free_instances_and_reuse_a_browser_among_many_windows() {
        let mut edit = scoped("editor", "a", 0);
        let editor0 = scoped("editor", "a", 0);
        let editor2 = scoped("editor", "a", 2);
        let other = scoped("editor", "b", 1);
        let live = [("0", &editor0), ("2", &editor2), ("other", &other)];

        assert_eq!(edit.select(live.into_iter()), None);
        assert_eq!(edit.instance, 1);

        let mut browser = scoped("firefox", "a", 1);
        let existing = scoped("firefox", "a", 1);
        let editors: Vec<_> = (0..70).map(|i| scoped("editor", "a", i)).collect();
        let live = editors.iter().map(|editor| ("editor", editor)).chain([("browser", &existing)]);

        assert_eq!(edit.select(live.clone()), None);
        assert_eq!(edit.instance, 70);
        assert_eq!(browser.select(live), Some("browser"));
    }

    fn env(cmd: &Command, name: &str) -> Option<PathBuf> {
        cmd.get_envs().find(|(key, _)| *key == name)?.1.map(PathBuf::from)
    }

    #[test]
    fn chrome_and_installed_apps_scope_personal_and_computer_data() {
        let qa = tempfile::tempdir().unwrap();
        let data = qa.path().join("data");
        let mut used = std::collections::BTreeSet::new();
        let fixture = qa.path().join("page.html");

        fs::write(&fixture, "test").unwrap();

        for kind in ["chrome", "xdg-0123456789abcdef0123456789abcdef"] {
            for (computer, instance) in [("", 0), ("a", 0), ("b", 0), ("b", 1)] {

                let launch = scoped(kind, computer, instance);
                let profile = launch.profile(&data).unwrap();

                assert!(used.insert(profile.clone()));

                let mut cmd = Command::new("app");

                launch.set_profile(&mut cmd, &data, Some(qa.path())).unwrap();

                for key in ["HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"] {
                    assert!(env(&cmd, key).unwrap().starts_with(&profile));
                }

                if kind == "chrome" {

                    let dir = format!("--user-data-dir={}", profile.join("chrome").display());

                    assert!(cmd.get_args().any(|a| a == dir.as_str()));

                    assert_eq!(cmd.get_args().last().unwrap(), url::Url::from_file_path(&fixture).unwrap().as_str());

                }

            }
        }
    }

    #[cfg(feature = "godot")]
    #[test]
    fn chrome_links_reuse_the_profile_and_skip_the_qa_homepage() {
        let qa = tempfile::tempdir().unwrap();

        fs::write(qa.path().join("page.html"), "test").unwrap();

        let (exe, args, ..) = application("chrome").unwrap();

        assert_eq!(exe, "google-chrome-stable");

        for option in ["--ozone-platform=wayland", "--no-first-run", "--no-default-browser-check"] {
            assert!(args.contains(&option));
        }

        let link = "https://example.org/a?query=$HOME";
        let tab = "http://localhost:8080/second";
        let valid = json!({"kind":"chrome","url":link,"extra_tabs":[tab]});
        let mut launch = Launch::parse(&valid.to_string()).unwrap();
        let previous = Launch::parse("chrome").unwrap();

        assert_eq!(launch.select([("existing", &previous)].into_iter()), Some("existing"));
        assert_eq!(launch.instance, 0);
        assert_eq!(launch.app_request(), Some(json!({"browse":[link,tab],"new_window":false})));
        assert_eq!(launch.title(tab, "Chrome"), "Chrome");

        let mut cmd = Command::new(exe);

        launch.set_profile(&mut cmd, &qa.path().join("data"), Some(qa.path())).unwrap();

        assert!(!cmd.get_args().any(|arg| arg.to_string_lossy().contains("page.html")));

        for invalid in [
            json!({"kind":"chrome","extra_tabs":[tab]}),
            json!({"kind":"chrome","url":link,"extra_tabs":["--user-data-dir=/tmp"]}),
            json!({"kind":"chrome","url":link,"extra_tabs":[tab,tab,tab,tab]}),
        ] {
            assert!(Launch::parse(&invalid.to_string()).is_err());
        }
    }

    #[cfg(feature = "godot")]
    #[test]
    fn chrome_document_reuses_the_selected_numbered_profile() {
        let home = tempfile::tempdir().unwrap();
        let photo = home.path().join("Island photo #1.png");

        fs::write(&photo, b"test").unwrap();

        let browser = scoped("chrome", "desk", 2);
        let other = scoped("chrome", "desk", 1);
        let mut launch = Launch::parse(&json!({"kind":"chrome","computer":"desk","instance":2,"target":photo}).to_string()).unwrap();

        assert_eq!(
            launch.select([("other", &other), ("current", &browser)].into_iter()),
            Some("current")
        );
        assert_eq!(launch.profile(home.path()), browser.profile(home.path()));
        assert_eq!(launch.app_request(), Some(json!({"chrome_file":photo})));

        assert!(Launch::parse(&json!({"kind":"chrome","target":photo,"url":"https://example.org"}).to_string()).is_err());
        assert!(Launch::parse(&json!({"kind":"chrome","target":home.path()}).to_string()).is_err());
    }

    #[test]
    fn an_app_link_waits_for_a_window_unless_the_profile_is_private() {
        let link = "t3code://signed-in?code=secret";
        let id = "xdg-0123456789abcdef0123456789abcdef";
        let request = |kind: &str| Launch::parse(&json!({"kind":kind, "link":link}).to_string()).unwrap();

        for kind in ["t3", "chrome", "firefox"] {
            assert_eq!(request(kind).app_request(), Some(json!({"app_link":link})));
        }

        for kind in [id, "default_app"] {
            assert_eq!(request(kind).app_request(), None);
        }

        let home = tempfile::tempdir().unwrap();

        let args = |launch: &Launch| {

            let mut command = Command::new("app");

            launch.configure(&mut command, &[], home.path(), None, home.path()).unwrap();
            command.get_args().map(|arg| arg.to_str().unwrap().to_owned()).collect::<Vec<_>>()

        };

        assert_eq!(args(&request("default_app")), ["--isolate", link]);

        assert!(args(&request("t3")).is_empty());

        assert_eq!(request(id).title(&format!("Opening {link}"), "Reader"), "Reader");

        for invalid in [
            json!({"kind":"terminal", "link":link}),
            json!({"kind":"t3", "link":null}),
            json!({"kind":"t3", "link":"https://example.org/"}),
            json!({"kind":"t3", "link":"--gpu-launcher=x:y"}),
            json!({"kind":"chrome", "link":link, "url":"https://example.org/"}),
            json!({"kind":"default_app", "link":link, "target":home.path()}),
        ] {

            let error = Launch::parse(&invalid.to_string()).unwrap_err();

            assert!(!error.contains("secret"), "{error}");

        }
    }

    #[test]
    fn a_browser_handoff_requires_an_owner_private_file() {
        use std::os::unix::fs::PermissionsExt;

        let runtime = tempfile::tempdir().unwrap();

        fs::set_permissions(runtime.path(), fs::Permissions::from_mode(0o700)).unwrap();

        let folder = runtime.path().join("nooken-browser");

        fs::DirBuilder::new().mode(0o700).create(&folder).unwrap();

        let page = tempfile::Builder::new()
            .prefix("open-")
            .suffix(".html")
            .tempfile_in(&folder)
            .unwrap();

        assert!(owner_browser_page(page.path(), runtime.path()));

        let symlink = folder.join("open-symlink.html");

        std::os::unix::fs::symlink(page.path(), &symlink).unwrap();

        assert!(!owner_browser_page(&symlink, runtime.path()));

        fs::set_permissions(page.path(), fs::Permissions::from_mode(0o644)).unwrap();

        assert!(!owner_browser_page(page.path(), runtime.path()));
    }

    #[cfg(feature = "godot")]
    #[test]
    fn a_firefox_link_reuses_the_requested_profile() {
        let base = tempfile::tempdir().unwrap();
        let url = "https://example.org/a?x=1&literal=$HOME#now";
        let request = json!({"kind":"firefox", "computer":"desk", "url":url}).to_string();
        let mut launch = Launch::parse(&request).unwrap();
        let open = Launch::parse(&request).unwrap();
        let mut regular = scoped("firefox", "desk", 0);
        let live = [("existing", &open)];

        assert_eq!(regular.select(live.into_iter()), Some("existing"));
        assert_eq!(launch.select(live.into_iter()), Some("existing"));
        assert_eq!(launch.instance, 0);

        let mut cmd = Command::new("nooken-firefox");

        launch.configure(&mut cmd, &[], base.path(), None, base.path()).unwrap();

        assert!(cmd.get_args().eq(["-url", url]));
        assert!(env(&cmd, "NOOKEN_FIREFOX_PROFILE").unwrap().ends_with("firefox-0/firefox"));
    }

    #[test]
    fn shared_chrome_keeps_one_profile_for_links_and_new_windows() {
        let data = tempfile::tempdir().unwrap();
        let first = Launch::parse(r#"{"kind":"chrome","computer":"one","shared":true}"#).unwrap();
        let mut second = Launch::parse(r#"{"kind":"chrome","computer":"two","instance":3,"shared":true,"new_window":true}"#).unwrap();
        let desk = scoped("chrome", "desk", 0);

        assert_eq!(first.profile(data.path()), second.profile(data.path()));

        assert_ne!(first.profile(data.path()), desk.profile(data.path()));

        assert_eq!(second.select([("first", &first), ("desk", &desk)].into_iter()), Some("first"));
        assert_eq!(second.app_request(), Some(json!({"browse":[],"new_window":true})));
    }

    #[test]
    fn shared_chrome_adopts_a_saved_portable_profile_once() {
        let data = tempfile::tempdir().unwrap();
        let legacy = r#"@desk:["corner",""]"#;
        let saved = scoped("chrome", legacy, 0).profile(data.path()).unwrap();

        fs::create_dir_all(saved.join("chrome")).unwrap();
        fs::write(saved.join("chrome/Local State"), "{}").unwrap();

        let launch = Launch::parse(&json!({"kind":"chrome","shared":true,"previous_portable":legacy}).to_string()).unwrap();
        let mut command = Command::new("chrome");

        launch.set_profile(&mut command, data.path(), None).unwrap();

        let shared = launch.profile(data.path()).unwrap();

        assert_eq!(shared.canonicalize().unwrap(), saved.canonicalize().unwrap());

        let personal = scoped("chrome", "", 0).profile(data.path()).unwrap();

        fs::create_dir_all(personal.join("chrome")).unwrap();
        fs::write(personal.join("chrome/Local State"), "{}").unwrap();
        launch.set_profile(&mut command, data.path(), None).unwrap();

        assert_eq!(shared.canonicalize().unwrap(), saved.canonicalize().unwrap());
    }

    #[test]
    fn browser_opens_only_validated_additional_tabs_in_one_profile() {
        let base = tempfile::tempdir().unwrap();
        let link = "https://example.org/a";
        let second = "https://example.org/b?q=$HOME";
        let request = json!({"kind":"firefox", "url":link, "extra_tabs":[second]});
        let launch = Launch::parse(&request.to_string()).unwrap();
        let mut cmd = Command::new("nooken-firefox");

        launch.configure(&mut cmd, &[], base.path(), None, base.path()).unwrap();

        assert!(cmd.get_args().eq(["-url", link, "-url", second]));

        assert_eq!(launch.title("example.org/b?q=$HOME", "Firefox"), "Firefox");

        for invalid in [
            json!({"kind":"firefox", "extra_tabs":[second]}),
            json!({"kind":"firefox", "url":link, "extra_tabs":["--profile"]}),
            json!({"kind":"firefox", "url":link, "extra_tabs":["file:///tmp/a"]}),
            json!({"kind":"firefox", "url":link, "extra_tabs":["https://user:pw@example.org/"]}),
            json!({"kind":"firefox", "url":link, "extra_tabs":[link,link,link,link]}),
            json!({"kind":"terminal", "extra_tabs":[link]}),
        ] {
            assert!(Launch::parse(&invalid.to_string()).is_err());
        }
    }

    #[test]
    fn browsers_only_accept_web_links_without_credentials_or_commands() {
        for url in [
            json!(null),
            json!(42),
            json!(""),
            json!("--profile"),
            json!("file:///etc/passwd"),
            json!("javascript:alert(0)"),
            json!("https://user:pass@example.org/"),
            json!("https://@example.org/"),
            json!("https://example.org/\n--help"),
            json!("http://example.org/ -profile x"),
            json!("http://example.org/\0"),
        ] {
            for kind in ["firefox", "chrome"] {

                let error = Launch::parse(&json!({"kind":kind,"url":url}).to_string()).unwrap_err();

                assert!(!error.contains("example.org") && !error.contains("/etc/"));

            }
        }

        for invalid in [
            json!({"kind":"editor","url":"https://example.org/"}),
            json!({"kind":"editor","relative":"example.md"}),
            json!({"kind":"terminal","relative":"example.md","folder":"/tmp"}),
            json!({"kind":"editor","relative":null,"folder":"/tmp"}),
        ] {
            assert!(Launch::parse(&invalid.to_string()).is_err());
        }

        assert!(Launch::parse(r#"{"kind":"firefox","url":"http://localhost:8080/"}"#).is_ok());
    }

    #[test]
    fn launch_targets_stay_out_of_titles_and_errors() {
        let web = Launch::parse(r#"{"kind":"firefox","url":"https://example.org/item?id=123"}"#).unwrap();

        assert_eq!(web.title("Welcome — Firefox", "Firefox"), "Welcome — Firefox");
        assert_eq!(web.title("https://example.org/item?id=123 — Firefox", "Firefox"), "Firefox");
        assert_eq!(web.title("example.org/item?id=123 — Firefox", "Firefox"), "Firefox");

        let editor = Launch::parse(r#"{"kind":"editor","folder":"/tmp"}"#).unwrap();

        assert_eq!(editor.title("note.md - Mousepad", "Mousepad"), "note.md - Mousepad");
        assert_eq!(editor.title("/tmp/note.md - Mousepad", "Mousepad"), "Mousepad");
        assert_eq!(editor.title("*coast notes.txt - /tmp - Mousepad", "Mousepad"), "*coast notes.txt");

        let named = Launch::parse(r#"{"kind":"editor","folder":"/tmp","relative":"coast notes.txt"}"#).unwrap();

        assert_eq!(named.title("/tmp/coast notes.txt - Mousepad", "Mousepad"), "coast notes.txt");
        assert_eq!(named.title("*coast notes.txt - /tmp - Mousepad", "Mousepad"), "*coast notes.txt");
        assert_eq!(named.title("other.txt - Mousepad", "Mousepad"), "other.txt - Mousepad");

        let missing = tempfile::tempdir().unwrap().path().join("private-name");
        let error = Launch::parse(&json!({"kind":"editor","folder":missing}).to_string()).unwrap_err();

        assert!(!error.contains("private-name"));
    }

    #[test]
    fn blank_mousepad_uses_the_requested_folder_without_terminal_options() {
        let base = tempfile::tempdir().unwrap();
        let folder = base.path().join("desk");

        fs::create_dir(&folder).unwrap();

        let launch = Launch::parse(&json!({"kind":"editor","folder":folder}).to_string()).unwrap();
        let (exe, args, ..) = application("editor").unwrap();
        let mut cmd = Command::new(exe);

        launch.configure(&mut cmd, args, base.path(), None, base.path()).unwrap();

        assert_eq!(cmd.get_current_dir(), Some(folder.as_path()));
        assert_eq!(env(&cmd, "PWD").as_ref(), Some(&folder));
        assert_eq!(env(&cmd, "NOOKEN_PROJECT").as_ref(), Some(&folder));

        assert!(cmd.get_args().eq(["--disable-server"]));
    }

    #[test]
    fn mousepad_rechecks_the_selected_document_before_passing_one_literal_path() {
        use std::os::unix::fs::symlink;

        let root = tempfile::tempdir().unwrap();
        let folder = root.path().join("Studio");
        let relative = "src/-q '$HOME' 笔记.md";
        let file = folder.join(relative);

        fs::create_dir_all(folder.join("src")).unwrap();
        fs::write(&file, "Hello").unwrap();

        let mut launch = Launch::parse(&json!({"kind":"editor","folder":folder,"relative":relative}).to_string()).unwrap();
        let (exe, args, ..) = application("editor").unwrap();

        let prepare = || {

            let mut cmd = Command::new(exe);

            launch.configure(&mut cmd, args, root.path(), None, root.path())?;
            Ok::<_, std::io::Error>(cmd)

        };

        let cmd = prepare().unwrap();

        assert_eq!(cmd.get_current_dir(), Some(folder.as_path()));

        assert!(cmd.get_args().eq(["--disable-server", "--", file.to_str().unwrap()]));

        let outside = root.path().join("outside.md");

        fs::rename(&file, &outside).unwrap();

        assert!(prepare().is_err());

        symlink(&outside, &file).unwrap();

        let error = prepare().unwrap_err().to_string();

        assert!(!error.contains("outside.md") && !error.contains(relative));

        let open = Launch::parse("editor").unwrap();

        assert_eq!(launch.select([("editor", &open)].into_iter()), None);
        assert_eq!(launch.instance, 1);
    }

    #[test]
    fn terminal_launch_uses_the_literal_corner_folder_without_changing_identity() {
        let base = tempfile::tempdir().unwrap();
        let folder = base.path().join("项目 '$HOME' ; --execute ");

        fs::create_dir(&folder).unwrap();

        for kind in ["terminal", "codex", "opencode"] {

            let launch = Launch::parse(&json!({"kind": kind, "computer": "desk", "instance": 2, "folder": folder}).to_string()).unwrap();
            let original = scoped(kind, "desk", 2);

            assert_eq!(launch.profile(base.path()), original.profile(base.path()));

            let mut cmd = Command::new("xfce4-terminal");
            let (_, args, ..) = application(kind).unwrap();

            launch
                .configure(&mut cmd, args, base.path(), Some(base.path()), base.path())
                .unwrap();

            assert_eq!(cmd.get_current_dir(), Some(folder.as_path()));
            assert_eq!(env(&cmd, "PWD").as_ref(), Some(&folder));
            assert_eq!(env(&cmd, "NOOKEN_PROJECT").as_ref(), Some(&folder));

            assert!(env(&cmd, "HOME").unwrap().ends_with("environment/home"));

            assert_eq!(cmd.get_args().len(), 0, "{cmd:?}");

        }
    }

    #[cfg(feature = "godot")]
    #[test]
    fn agent_lesson_only_accepts_a_provider_action_in_terminal() {
        for provider in ["codex", "claude", "opencode", "gemini", "copilot", "cursor"] {
            for action in ["signin", "chat"] {

                let request = serde_json::json!({
                    "kind": "terminal",
                    "agent_lesson": [action, provider],
                });

                assert!(Launch::parse(&request.to_string()).is_ok());

            }
        }

        for (kind, action, provider) in [
            ("firefox", "signin", "codex"),
            ("terminal", "install", "claude"),
            ("terminal", "chat", "/bin/bash"),
        ] {

            let request = serde_json::json!({
                "kind": kind,
                "agent_lesson": [action, provider],
            });

            assert!(Launch::parse(&request.to_string()).is_err());

        }
    }

    #[test]
    fn omitted_folder_keeps_personal_and_legacy_launch_defaults() {
        let home = tempfile::tempdir().unwrap();
        let project = home.path().join("project");

        fs::create_dir(&project).unwrap();

        let missing = home.path().join("missing");

        for (launch, default, expected) in [
            (Launch::parse("terminal").unwrap(), Some(project.as_path()), project.as_path()),
            (scoped("codex", "desk", 0), Some(project.as_path()), project.as_path()),
            (scoped("opencode", "desk", 0), Some(missing.as_path()), home.path()),
            (Launch::parse("terminal").unwrap(), None, home.path()),
            (Launch::parse("demo").unwrap(), Some(project.as_path()), home.path()),
        ] {

            let (exe, args, ..) = application(&launch.kind).unwrap();
            let mut cmd = Command::new(exe);

            launch.configure(&mut cmd, args, home.path(), default, home.path()).unwrap();

            assert_eq!(cmd.get_current_dir(), Some(expected));

            if launch.kind == "demo" {

                assert!(cmd.get_args().next().is_none());

                assert_eq!(env(&cmd, "NOOKEN_PROJECT"), None);

            } else {

                assert_eq!(env(&cmd, "PWD").as_deref(), Some(expected));
                assert_eq!(env(&cmd, "NOOKEN_PROJECT").as_deref(), Some(expected));

            }

        }
    }

    #[test]
    fn only_project_apps_accept_a_folder_and_it_must_be_a_directory() {
        let base = tempfile::tempdir().unwrap();
        let folder = base.path().join("project");

        fs::create_dir(&folder).unwrap();

        let request = |kind: &str, value: serde_json::Value| Launch::parse(&json!({"kind":kind, "folder":value}).to_string());

        for kind in ["firefox", "chrome", "t3", "calculator", "demo", "animation"] {
            assert!(request(kind, json!(folder)).is_err(), "{kind}");
        }

        let file = base.path().join("file");

        fs::write(&file, "").unwrap();
        fs::rename(&folder, base.path().join("moved")).unwrap();

        for value in [
            json!(null),
            json!(1),
            json!(""),
            json!("."),
            json!("~/code"),
            json!("/tmp\0invalid"),
            json!(file),
            json!(folder),
        ] {

            let error = request("terminal", value.clone()).unwrap_err();

            assert!(error.contains("folder"), "{value}: {error}");

        }
    }

    #[test]
    fn workspace_must_be_readable_and_searchable() {
        use std::os::unix::fs::PermissionsExt;

        let base = tempfile::tempdir().unwrap();
        let folder = base.path().join("private");

        fs::create_dir(&folder).unwrap();

        let request = json!({"kind":"codex", "folder":folder}).to_string();

        for mode in [0o100, 0o400] {

            fs::set_permissions(&folder, fs::Permissions::from_mode(mode)).unwrap();

            // Root can still open both directories on Linux.
            let accessible = fs::read_dir(&folder).is_ok() && folder.join(".").metadata().is_ok();

            assert_eq!(Launch::parse(&request).is_ok(), accessible, "mode {mode:o}");

        }
    }

    #[test]
    fn profile_environments_leave_real_home_and_auth_alone() {
        let data = tempfile::tempdir().unwrap();

        for (kind, key) in [
            ("firefox", "NOOKEN_FIREFOX_PROFILE"),
            ("t3", "T3CODE_HOME"),
            ("editor", "XDG_DATA_HOME"),
            ("calculator", "XDG_CONFIG_HOME"),
        ] {

            let mut original = Command::new("dummy");

            scoped(kind, "", 0).set_profile(&mut original, data.path(), None).unwrap();

            assert_eq!(env(&original, key), None);

            let mut cmd = Command::new("dummy");
            let scoped = scoped(kind, "office", 1);

            scoped.set_profile(&mut cmd, data.path(), None).unwrap();

            let profile = scoped.profile(data.path()).unwrap();

            assert!(env(&cmd, key).unwrap().starts_with(&profile));

            assert_eq!(env(&cmd, "HOME"), None);

            if kind == "t3" {

                assert!(env(&cmd, "XDG_CONFIG_HOME").unwrap().starts_with(&profile));

                assert!(env(&cmd, "XDG_DATA_HOME").unwrap().starts_with(&profile));

            }

        }
    }

    #[test]
    fn terminal_preferences_are_shared_only_with_cli_apps_on_the_same_computer() {
        let data = tempfile::tempdir().unwrap();

        let configure = |kind, owner, instance| {

            let mut command = Command::new("dummy");

            scoped(kind, owner, instance).set_profile(&mut command, data.path(), None).unwrap();
            command

        };

        let shell = configure("terminal", "shore", 0);
        let codex = configure("codex", "shore", 2);
        let other = configure("terminal", "cove", 0);

        for key in [
            "HOME",
            "CODEX_HOME",
            "CLAUDE_CONFIG_DIR",
            "XDG_CONFIG_HOME",
            "XDG_DATA_HOME",
            "XDG_STATE_HOME",
        ] {

            assert_eq!(env(&shell, key), env(&codex, key), "{key}");

            assert_ne!(env(&shell, key), env(&other, key), "{key}");

        }
    }

    #[test]
    fn calculator_can_create_settings_on_a_clean_desktop() {
        let data = tempfile::tempdir().unwrap();
        let mut cmd = Command::new("galculator");
        let calc = scoped("calculator", "office", 0);

        calc.set_profile(&mut cmd, data.path(), None).unwrap();

        let config = env(&cmd, "XDG_CONFIG_HOME").unwrap();

        // Galculator creates the final directory with mkdir, without parents.
        fs::create_dir(config.join("galculator")).unwrap();

        let settings = config.join("galculator/galculator.conf");

        fs::write(&settings, "previous settings").unwrap();
        calc.set_profile(&mut cmd, data.path(), None).unwrap();

        assert_eq!(fs::read_to_string(settings).unwrap(), "previous settings");
    }

    #[test]
    fn qa_profiles_only_seed_the_local_browser_fixture() {
        let dir = tempfile::tempdir().unwrap();
        let base = dir.path();
        let data = base.join("data");

        fs::create_dir(base.join("firefox")).unwrap();
        fs::write(base.join("firefox/user.js"), "QA fixture").unwrap();
        fs::write(base.join("firefox/cookies.sqlite"), "private").unwrap();

        let mut cmd = Command::new("dummy");

        scoped("firefox", "test", 0).set_profile(&mut cmd, &data, Some(base)).unwrap();

        let profile = env(&cmd, "NOOKEN_FIREFOX_PROFILE").unwrap();

        assert!(profile.starts_with(&data));

        assert_eq!(fs::read_to_string(profile.join("user.js")).unwrap(), "QA fixture");

        assert!(!profile.join("cookies.sqlite").exists());

        scoped("t3", "test", 0).set_profile(&mut cmd, &data, Some(base)).unwrap();

        assert!(env(&cmd, "HOME").unwrap().starts_with(base));
        assert!(env(&cmd, "T3CODE_HOME").unwrap().starts_with(&data));
    }

    #[test]
    fn only_the_player_profile_reaches_the_keyring() {
        let dir = tempfile::tempdir().unwrap();
        let data = dir.path().join("data");

        for kind in ["t3", "chrome", "terminal"] {

            let mut player = Command::new("dummy");
            let mut qa = Command::new("dummy");

            scoped(kind, "", 0).set_profile(&mut player, &data, None).unwrap();
            scoped(kind, "", 0).set_profile(&mut qa, &data, Some(dir.path())).unwrap();

            assert_eq!(env(&player, "NOOKEN_APP_KEYRING"), Some(PathBuf::from("1")), "{kind}");
            assert_eq!(env(&qa, "NOOKEN_APP_KEYRING"), Some(PathBuf::from("0")), "{kind}");

        }
    }
}
