//! Resolve installed applications locally. Only the opaque kind, name, search
//! terms and scaled icon belong in a picker response. Keep argv in the bridge.
use super::{files, terminal};
use serde::Deserialize;

use std::{
    collections::BTreeMap,
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

pub(super) const SCRIPT: &str = include_str!("../../scripts/desktop/catalog.py");

#[derive(Default, Deserialize, PartialEq, Eq)]
pub(super) struct Catalog {
    pub apps: Vec<Entry>,
    pub icons: BTreeMap<String, String>,
    #[serde(default)]
    pub default_browser: String,
    pub terminal: Option<terminal::Terminal>,
    #[serde(default)]
    pub terminals: Vec<terminal::Terminal>,
    #[serde(skip)]
    pub stock: Vec<&'static str>,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq)]
pub(super) struct Entry {
    #[serde(rename = "id")]
    pub kind: String,
    pub name: String,
    pub terms: String,
    #[serde(default)]
    pub window_ids: Vec<String>,
    #[serde(default)]
    pub file_manager: bool,
    #[serde(default)]
    pub browser: bool,
    pub icon: String,
    pub source: PathBuf,
    pub source_stamp: Option<(u64, u64, i64, i64)>,
    pub binary: PathBuf,
    pub args: Vec<String>,
    pub cwd: Option<PathBuf>,
    /// The program and its fixed arguments, for comparing entries.
    #[serde(default)]
    pub runs: Vec<String>,
    /// An Electron app, which needs to be told to use the system keyring.
    #[serde(default)]
    pub electron: bool,
}

fn shortcut(id: &str) -> &'static str {
    match id {
        "google-chrome.desktop" => "chrome",
        "org.xfce.mousepad.desktop" => "editor",
        "galculator.desktop" => "calculator",
        "xfce4-terminal.desktop" => "terminal",
        "firefox.desktop" | "org.mozilla.firefox.desktop" => "firefox",
        "com.t3tools.T3Code.desktop" => "t3",
        _ => "",
    }
}

fn installed_kind(id: &str) -> String {
    // The desktop ID survives an override, translation or binary upgrade.
    let digest = blake3::hash(id.as_bytes()).to_hex();

    format!("xdg-{}", &digest[..32])
}

impl Entry {
    pub(super) fn current(&self) -> bool {
        use std::os::unix::fs::MetadataExt;

        match self.source_stamp {
            Some(stamp) => self
                .source
                .metadata()
                .is_ok_and(|meta| meta.is_file() && stamp == (meta.dev(), meta.ino(), meta.ctime(), meta.ctime_nsec())),
            // A private shortcut is a direct link to the selected executable.
            None => self.source.read_link().is_ok_and(|path| path == self.binary),
        }
    }

    fn identifier(&self, home: &Path) -> String {
        // Preserve existing app profiles and launch settings only for the
        // matching default shortcuts. Custom commands get their own identity.
        // This row is synthesized from our verified launcher. Desktop
        // IDs end in .desktop and cannot claim this reserved name.
        if self.kind == "nautilus" {
            return self.kind.clone();
        }

        let alias = shortcut(&self.kind);

        if !alias.is_empty()
            && self.args.is_empty()
            && self.cwd.is_none()
            && super::native_binary(alias, home).is_some_and(|installed| {
                files::runnable(&installed)
                    && (installed == self.binary
                        || (alias == "firefox"
                            && std::env::var_os("PUFFIN_DESKTOP_DATA_HOME").is_some()
                            && ["/usr/bin/firefox", "/usr/lib/firefox/firefox", "/usr/lib64/firefox/firefox"]
                                .iter()
                                .any(|path| self.binary == Path::new(path))))
            })
        {
            return alias.to_owned();
        }

        installed_kind(&self.kind)
    }

    /// Whether a link handler starts this app. The entry an app registers for
    /// links can be hidden and add options to the command in the app picker.
    #[cfg(feature = "godot")]
    fn handles(&self, runs: &[String]) -> bool {
        let (Some((program, fixed)), Some((other, given))) = (self.runs.split_first(), runs.split_first()) else {
            return false;
        };

        program == other
            && fixed.iter().all(|arg| given.contains(arg))
            && given.iter().all(|arg| fixed.contains(arg) || arg.starts_with('-'))
    }
}

impl Catalog {
    /// The kinds for a link's own desktop entry, then those of other entries
    /// for the same program. VS Code and others hide the one for links.
    #[cfg(feature = "godot")]
    pub(super) fn handlers(&self, id: &str, runs: &[String]) -> [Vec<String>; 2] {
        let mut own = vec![installed_kind(id)];
        let alias = shortcut(id);

        if super::Launch::built_in_handler(alias) {
            own.push(alias.to_owned());
        }

        let related = self
            .apps
            .iter()
            .filter(|entry| super::registry::installed_id(&entry.kind) && !own.contains(&entry.kind) && entry.handles(runs))
            .map(|entry| entry.kind.clone())
            .collect();

        [own, related]
    }
}

fn scanner() -> Command {
    // Isolate GTK from Godot, the host display and Python user startup files.
    let mut command = Command::new("/usr/bin/python3");

    command
        .args(["-I", "-B", "-c", SCRIPT])
        .env_remove("DISPLAY")
        .env_remove("WAYLAND_DISPLAY")
        .env_remove("WAYLAND_SOCKET")
        .env("DBUS_SESSION_BUS_ADDRESS", "disabled:")
        .env("GDK_BACKEND", "none")
        .env("GIO_USE_VFS", "local")
        .env("NO_AT_BRIDGE", "1")
        .stdin(Stdio::null())
        .stderr(Stdio::null());
    command
}

fn read_catalog(command: &mut Command) -> Result<Catalog, String> {
    let output = command
        .output()
        .map_err(|_| "Install /usr/bin/python3 to find Linux applications.")?;

    if !output.status.success() {
        return Err("Could not list Linux apps. Check python3-gi and gir1.2-gtk-3.0.".into());
    }

    let mut catalog: Catalog = serde_json::from_slice(&output.stdout).map_err(|_| "Invalid Linux app list.")?;
    let home = dirs::home_dir().unwrap_or_default();

    let mut default_browser = String::new();

    for entry in &mut catalog.apps {

        let kind = entry.identifier(&home);

        if entry.kind == catalog.default_browser {
            default_browser.clone_from(&kind);
        }

        entry.kind = kind;

    }

    catalog.default_browser = default_browser;

    Ok(catalog)
}

pub(super) fn scan() -> Result<Catalog, String> {
    let mut command = scanner();

    if let Some(home) = dirs::home_dir()
        && super::files::available(&home)
        && let Some(binary) = super::files::executable(&home)
    {
        command.arg("--files").arg(binary);
    }

    let mut catalog = read_catalog(&mut command)?;

    if let Some(home) = dirs::home_dir() {

        catalog.stock.extend(
            ["firefox", "chrome", "t3", "calculator", "editor", "animation"]
                .into_iter()
                .filter(|kind| super::native_binary(kind, &home).is_some_and(|path| files::runnable(&path))),
        );

        for kind in ["terminal", "codex", "opencode", "claude"] {
            if super::terminal_program_available(kind, &home)
                && terminal::resolve(&home, kind, kind != "terminal", catalog.terminal.as_ref(), &catalog.terminals).is_some()
            {
                catalog.stock.push(kind);
            }
        }

    }

    Ok(catalog)
}

#[cfg(feature = "godot")]
pub(crate) fn file_uses_chrome(path: &str) -> bool {
    let file = Path::new(path);

    file.is_absolute()
        && file.is_file()
        && scanner()
            .arg("--chrome-handler")
            .arg(file)
            .output()
            .is_ok_and(|output| output.status.success() && output.stdout == b"chrome\n")
}

#[cfg(test)]
mod tests {
    use super::*;
    use base64::{Engine, engine::general_purpose::STANDARD};
    use std::{fs, os::unix::fs::symlink};

    #[test]
    fn personal_shortcuts_only_resolve_executable_file_links() {
        let root = tempfile::tempdir().unwrap();
        let dir = root.path().join("user/puffin-bay/shortcuts");

        fs::create_dir_all(&dir).unwrap();
        symlink("/usr/bin/true", dir.join("Open Example.app")).unwrap();
        symlink("/tmp", dir.join("Not a program.app")).unwrap();
        symlink("/missing/no-app", dir.join("Removed.app")).unwrap();
        symlink("/usr/bin/false", dir.join("Ignored")).unwrap();
        fs::write(dir.join("Text.app"), "/usr/bin/true").unwrap();

        let mut apps = fixture(root.path());

        assert_eq!(apps.len(), 1);

        let item = apps.pop().unwrap();

        assert_eq!(item.name, "Open Example");
        assert_eq!(item.binary, Path::new("/usr/bin/true"));

        assert!(item.args.is_empty());
        assert!(super::super::registry::installed_id(&item.kind));

        assert_eq!(item.source, dir.join("Open Example.app"));

        assert!(item.current());

        fs::remove_file(&item.source).unwrap();
        symlink("/usr/bin/false", &item.source).unwrap();

        assert!(!item.current());
    }

    fn desktop(root: &Path, id: &str, keys: &str) -> PathBuf {
        let file = root.join(format!("applications/{id}.desktop"));

        fs::create_dir_all(file.parent().unwrap()).unwrap();
        fs::write(&file, format!("[Desktop Entry]\nType=Application\nName={id}\n{keys}\n")).unwrap();
        file
    }

    fn fixture(dir: &Path) -> Vec<Entry> {
        fixture_with_files(dir, None)
    }

    fn fixture_with_files(dir: &Path, files: Option<&Path>) -> Vec<Entry> {
        fixture_catalog(dir, files).apps
    }

    fn fixture_catalog(dir: &Path, files: Option<&Path>) -> Catalog {
        let mut command = scanner();

        if let Some(path) = files {
            command.arg("--files").arg(path);
        }

        read_catalog(
            command
                .env("HOME", dir)
                .env("LANG", "C.UTF-8")
                .env("LANGUAGE", "fr")
                .env("LC_ALL", "C.UTF-8")
                .env("PATH", "/usr/bin:/bin")
                .env("XDG_CURRENT_DESKTOP", "Test")
                .env("XDG_DATA_HOME", dir.join("user"))
                .env("XDG_DATA_DIRS", dir.join("system"))
                .env("XDG_CONFIG_HOME", dir.join("config"))
                .env("XDG_CACHE_HOME", dir.join("cache")),
        )
        .unwrap()
    }

    #[test]
    fn desktop_icon_is_available_to_builtin_shortcut_without_changing_its_launch_id() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().join("user");
        let icons = root.join("icons");

        fs::create_dir_all(&icons).unwrap();

        let image = icons.join("packaged.png");

        image::RgbaImage::from_pixel(96, 96, image::Rgba([49, 167, 85, 255]))
            .save(&image)
            .unwrap();
        symlink("/usr/share/mime", root.join("mime")).unwrap();
        desktop(
            &root,
            "com.t3tools.T3Code",
            &format!("Exec=/usr/bin/true --alternate-profile\nIcon={}", image.display()),
        );

        let catalog = fixture_catalog(temp.path(), None);
        let entry = catalog.apps.iter().find(|entry| entry.name == "com.t3tools.T3Code").unwrap();

        assert!(entry.kind.starts_with("xdg-"));
        assert!(!entry.icon.is_empty());

        assert_eq!(catalog.icons.get("t3"), Some(&entry.icon));
    }

    #[test]
    fn skip_windows_interop_but_keep_literal_env_arguments() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let windows = root.join("native.EXE");

        symlink("/usr/bin/true", &windows).unwrap();

        let program = windows.display();

        desktop(&root.join("user"), "direct", &format!("Exec={program}"));
        desktop(&root.join("user"), "wrapped", &format!("Exec=env NAME=yes {program}"));
        desktop(&root.join("user"), "linux", "Exec=env LANG=C true --file=example.exe");

        let apps = fixture(root);

        assert_eq!(apps.len(), 1);
        assert_eq!(apps[0].name, "linux");
        assert_eq!(apps[0].args[0], "LANG=C");
        assert_eq!(apps[0].args[2], "--file=example.exe");

        assert!(apps[0].current());

        fs::rename(&apps[0].source, root.join("previous.desktop")).unwrap();
        desktop(&root.join("user"), "linux", "Exec=false");

        assert!(!apps[0].current());
    }

    #[test]
    fn visibility_and_user_overrides() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let system = dir.join("system");
        let user = dir.join("user");

        desktop(&system, "masked", "Exec=false");
        desktop(&user, "masked", "Hidden=true");
        desktop(&system, "example", "Exec=false");
        desktop(&user, "example", "Exec=true\nOnlyShowIn=Test;");

        for (i, keys) in [
            "Exec=true\nNoDisplay=true",
            "Exec=true\nOnlyShowIn=Other;",
            "Exec=true\nNotShowIn=Test;",
            "Exec=true\nTryExec=missing-test-application",
            "Exec=missing-test-application",
            "Exec=true\nTerminal=true",
            "Exec=true %Z",
            "Exec=true \"unclosed",
            "Exec=true\nPath=relative",
            "Exec=env DISPLAY=:0 true",
            "Exec=env FOO=1 no-such-program",
            "Exec=env --unset=WAYLAND_DISPLAY true",
            "DBusActivatable=true",
        ]
        .iter()
        .enumerate()
        {
            desktop(&system, &format!("unavailable-{i}"), keys);
        }

        let apps = fixture(dir);

        assert_eq!(apps.len(), 1, "{apps:?}");
        assert_eq!(apps[0].binary, Path::new("/usr/bin/true"));
        assert_eq!(apps[0].name, "example");

        assert!(super::super::registry::installed_id(&apps[0].kind));

        fs::remove_dir_all(user.join("applications")).unwrap();

        let fallback = fixture(dir);

        assert_eq!(fallback.len(), 2);
        assert_eq!(fallback[0].kind, apps[0].kind);
        assert_eq!(fallback[0].binary, Path::new("/usr/bin/false"));
    }

    #[test]
    fn files_shortcut_respects_desktop_roles_and_the_registered_handler() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let root = dir.join("user");

        desktop(&root, "Files", "Exec=true\nCategories=Office;");
        desktop(&root, "alpha", "Exec=true\nName[fr]=Dossiers\nCategories=Utility;FileManager;");
        desktop(&root, "zulu", "Exec=true\nMimeType=inode/directory;\nCategories=FileManager;");

        let managers = || {
            fixture(dir)
                .into_iter()
                .filter(|entry| entry.file_manager)
                .map(|entry| entry.name)
                .collect::<Vec<_>>()
        };

        assert_eq!(managers(), ["Dossiers"]);

        fs::create_dir_all(dir.join("config")).unwrap();
        fs::write(
            dir.join("config/mimeapps.list"),
            "[Default Applications]\ninode/directory=zulu.desktop;\n",
        )
        .unwrap();

        assert_eq!(managers(), ["zulu"]);
    }

    #[test]
    fn private_files_is_discoverable_without_a_desktop_entry_and_deduplicates_gnome_only() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let binary = dir.join("puffin-nautilus");

        symlink("/usr/bin/true", &binary).unwrap();

        let files = || fixture_with_files(dir, Some(&binary));
        let row = files().pop().unwrap();

        assert_eq!(row.kind, "nautilus");
        assert_eq!(row.name, "Files");
        assert_eq!(row.binary, binary);

        assert!(row.file_manager && row.current());

        let root = dir.join("user");

        desktop(&root, "org.gnome.Nautilus", "Exec=true\nCategories=FileManager;");
        desktop(&root, "another", "Exec=true\nCategories=FileManager;");

        let installed = files();

        assert_eq!(installed.len(), 2);

        assert!(installed.contains(&row));
        assert!(installed.iter().any(|e| e.name == "another" && !e.file_manager));

        let ordinary = fixture(dir);

        assert_eq!(ordinary.len(), 2);

        assert!(ordinary.iter().any(|e| e.name == "org.gnome.Nautilus"));
        assert!(ordinary.iter().all(|e| e.kind.starts_with("xdg-")));

        fs::remove_file(&binary).unwrap();

        assert!(!row.current());

        assert_eq!(files(), ordinary);
    }

    #[test]
    fn literal_arguments_localization_and_icons() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let exe = dir.join("app with spaces");

        symlink("/usr/bin/true", &exe).unwrap();

        let icon = dir.join("app icon.png");

        image::RgbaImage::from_pixel(128, 128, image::Rgba([10, 20, 30, 255]))
            .save(&icon)
            .unwrap();

        let file = desktop(
            &dir.join("user"),
            "tools/example",
            &format!(
                "Name[fr]=Éditeur %u\nGenericName[fr]=Texte\nKeywords[fr]=papier;lettre;\n\
                 Exec=\"{}\" \"two words\" %c %i %k %% %%u %f %U %F %u %d \"$(echo hello)\" \"\"\n\
                 Path={}\nIcon={}",
                exe.display(),
                dir.display(),
                icon.display()
            ),
        );

        // GdkPixbuf uses the shared MIME database to identify PNGs. Expose
        // only this data, keeping all system launchers out of the fixture.
        symlink("/usr/share/mime", dir.join("user/mime")).unwrap();

        let apps = fixture(dir);

        assert_eq!(apps.len(), 1);

        let app = &apps[0];

        assert_eq!(app.name, "Éditeur %u");

        assert!(app.terms.contains("Texte"));
        assert!(app.terms.contains("papier"));
        assert!(!app.terms.contains(dir.to_str().unwrap()));

        assert_eq!(app.source, file);
        assert_eq!(app.binary, exe);
        assert_eq!(app.cwd.as_deref(), Some(dir));
        assert_eq!(
            app.args,
            [
                "two words",
                "Éditeur %u",
                "--icon",
                icon.to_str().unwrap(),
                file.to_str().unwrap(),
                "%",
                "%u",
                "$(echo hello)",
                ""
            ]
        );

        let png = STANDARD.decode(&app.icon).unwrap();
        let image = image::load_from_memory_with_format(&png, image::ImageFormat::Png).unwrap();

        assert_eq!((image.width(), image.height()), (48, 48));
    }

    #[cfg(feature = "godot")]
    #[test]
    fn a_link_entry_finds_the_app_it_belongs_to() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().join("user");

        for (id, exec) in [
            ("editor", "env LANG=C true --reuse %F"),
            ("sibling", "true /opt/sibling.app --reuse"),
            ("unrelated", "false --reuse"),
        ] {
            desktop(&root, id, &format!("Exec={exec}"));
        }

        desktop(&root, "editor-links", "Exec=true --reuse --open-url %U\nNoDisplay=true");

        let catalog = fixture_catalog(temp.path(), None);
        let editor = catalog.apps.iter().find(|entry| entry.name == "editor").unwrap();
        let program = editor.runs[0].clone();

        assert_eq!(editor.runs, [program.as_str(), "--reuse"]);
        assert_eq!(catalog.apps.len(), 3);

        let runs = |args: &[&str]| {
            std::iter::once(program.as_str())
                .chain(args.iter().copied())
                .map(String::from)
                .collect::<Vec<_>>()
        };

        let [own, related] = catalog.handlers("editor-links.desktop", &runs(&["--reuse", "--open-url"]));

        assert_eq!(own, [installed_kind("editor-links.desktop")]);
        assert_eq!(related, std::slice::from_ref(&editor.kind));

        // Another script or a missing option is a different app.
        for args in [&["--reuse", "/opt/other.app"][..], &["--open-url"]] {
            assert!(catalog.handlers("other.desktop", &runs(args))[1].is_empty());
        }

        assert_eq!(catalog.handlers("com.t3tools.T3Code.desktop", &[])[0][1], "t3");
        assert_eq!(catalog.handlers("galculator.desktop", &[])[0].len(), 1);
    }

    #[test]
    fn electron_apps_are_detected_from_their_runtime() {
        use std::os::unix::fs::PermissionsExt;

        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();

        let program = |path: &Path, body: &[u8]| {

            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, body).unwrap();
            fs::set_permissions(path, fs::Permissions::from_mode(0o755)).unwrap();

        };

        let packaged = root.join("opt/notes/notes");

        // A packaged Electron app ships its code beside the executable.
        program(&packaged, b"\x7fELF\x02\x01\x01");
        fs::create_dir_all(root.join("opt/notes/resources")).unwrap();
        fs::write(root.join("opt/notes/resources/app.asar"), "").unwrap();

        let plain = root.join("opt/plain/plain");

        program(&plain, b"\x7fELF\x02\x01\x01");

        // Distribution launchers start the packaged binary, or hand an
        // app.asar to a shared Electron runtime.
        let wrapper = root.join("bin/notes");
        let shared = root.join("bin/shared");
        let shell = root.join("bin/shell");

        program(&wrapper, format!("#!/bin/bash\nexec {} \"$@\"\n", packaged.display()).as_bytes());
        program(
            &shared,
            format!(
                "#!/bin/sh\nexec /usr/bin/true {}/opt/notes/resources/app.asar \"$@\"\n",
                root.display()
            )
            .as_bytes(),
        );
        program(&shell, format!("#!/bin/sh\nexec {} \"$@\"\n", plain.display()).as_bytes());

        let user = root.join("user");

        for (id, exe) in [
            ("packaged", &packaged),
            ("plain", &plain),
            ("wrapper", &wrapper),
            ("shared", &shared),
            ("shell", &shell),
        ] {
            desktop(&user, id, &format!("Exec={} %U", exe.display()));
        }

        let apps = fixture(root);
        let electron = |id: &str| apps.iter().find(|app| app.name == id).unwrap().electron;

        assert_eq!(apps.len(), 5);

        assert!(electron("packaged"));
        assert!(electron("wrapper"));
        assert!(electron("shared"));
        assert!(!electron("plain"));
        assert!(!electron("shell"));

        // The flag rides beside the desktop arguments and never changes them,
        // so app profiles keep their identity.
        assert!(apps.iter().all(|app| app.args.is_empty()));
    }

    #[test]
    fn native_profile_matches_only_the_default_shortcut() {
        let mut app: Entry = serde_json::from_value(serde_json::json!({
            "id":"google-chrome.desktop", "name":"Google Chrome", "terms":"browser",
            "source":"/apps/google-chrome.desktop", "icon":"",
            "binary":"/usr/bin/google-chrome-stable", "args":[], "cwd":null
        }))
        .unwrap();

        let home = Path::new("/home/example");

        assert_eq!(app.identifier(home), "chrome");

        app.args.push("--custom".into());

        assert!(app.identifier(home).starts_with("xdg-"));

        app.args.clear();
        app.binary = "/opt/other-app".into();

        assert!(app.identifier(home).starts_with("xdg-"));
    }
}
