//! The outer Sway session owns the physical outputs and its window placement.

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;

const IPC_MAGIC: &[u8; 6] = b"i3-ipc";
const COMMAND: u32 = 0;
const GET_OUTPUTS: u32 = 3;
const GET_TREE: u32 = 4;
const UNAVAILABLE: &str = "The desktop compositor is unavailable.";
const DISCONNECTED: &str = "A display changed. Review the connected displays and try again.";
const APP_LAUNCHER: &str = "/usr/bin/fuzzel";
const POSITION_LIMIT: i32 = 32768;
static EDIT: Mutex<()> = Mutex::new(());

#[derive(Clone, Copy, Deserialize, PartialEq, Eq, Serialize)]
struct Rect {
    x: i32,
    y: i32,
    width: i32,
    height: i32,
}

impl Rect {
    fn intersections(self, other: Self) -> (i32, i32) {
        let x = (self.x + self.width).min(other.x + other.width) - self.x.max(other.x);
        let y = (self.y + self.height).min(other.y + other.height) - self.y.max(other.y);
        (x, y)
    }
}

#[derive(Deserialize, Serialize)]
struct Mode {
    width: i32,
    height: i32,
    refresh: i32,
}

#[derive(Deserialize, Serialize)]
struct Output {
    name: String,
    active: bool,
    power: Option<bool>,
    dpms: Option<bool>,
    rect: Rect,
    current_mode: Option<Mode>,
}

type Positions = BTreeMap<String, [i32; 2]>;

#[derive(Deserialize, Serialize)]
struct Background {
    mode: String,
    color: String,
}

impl Default for Background {
    fn default() -> Self {
        Self { mode: "camera".into(), color: "#000000".into() }
    }
}

impl Background {
    fn valid(&self) -> bool {
        matches!(self.mode.as_str(), "wallpaper" | "camera" | "solid")
            && self.color.len() == 7
            && self.color.starts_with('#')
            && self.color.bytes().skip(1).all(|c| c.is_ascii_hexdigit())
    }
}

#[derive(Default, Deserialize, Serialize)]
#[serde(default)]
struct Layout {
    positions: Positions,
    game: String,
    default_background: Background,
    backgrounds: BTreeMap<String, Background>,
}

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "snake_case")]
enum Action {
    Read,
    Restore { background: Option<Background> },
    Move { output: String },
    Apps { output: String },
    Arrange { before: Positions, positions: Positions },
    SetBackground { output: String, background: Background },
    PlaceWindow { output: String, window: String, at: Option<[i32; 2]> },
    FocusWindow { window: String },
    DesktopWindow { output: String, id: u64, command: WindowCommand },
    DesktopWorkspace { output: String, workspace: String },
    MoveFocusedApp { output: String },
}

#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum WindowCommand {
    Focus,
    Close,
    Maximize,
    Minimize,
}

struct Sway {
    socket: PathBuf,
    title: String,
}

impl Sway {
    fn call(&self, kind: u32, payload: &str) -> Result<Value, String> {
        self.exchange(kind, payload).map_err(|_| UNAVAILABLE.into())
    }

    fn exchange(&self, kind: u32, payload: &str) -> std::io::Result<Value> {
        let mut socket = UnixStream::connect(&self.socket)?;
        let timeout = Some(Duration::from_secs(2));
        socket.set_read_timeout(timeout)?;
        socket.set_write_timeout(timeout)?;
        let mut header = [0; 14];
        header[..6].copy_from_slice(IPC_MAGIC);
        header[6..10].copy_from_slice(&(payload.len() as u32).to_le_bytes());
        header[10..14].copy_from_slice(&kind.to_le_bytes());
        socket.write_all(&header)?;
        socket.write_all(payload.as_bytes())?;
        socket.read_exact(&mut header)?;
        let length = u32::from_le_bytes(header[6..10].try_into().unwrap()) as usize;
        if &header[..6] != IPC_MAGIC || header[10..14] != kind.to_le_bytes() || length > 8 * 1024 * 1024 {
            return Err(std::io::Error::other("Invalid Sway reply"));
        }
        let mut message = vec![0; length];
        socket.read_exact(&mut message)?;
        Ok(serde_json::from_slice(&message)?)
    }

    fn outputs(&self) -> Result<Vec<Output>, String> {
        let mut outputs: Vec<Output> = serde_json::from_value(self.call(GET_OUTPUTS, "")?).map_err(|_| UNAVAILABLE.to_string())?;
        outputs.retain(|o| {
            o.active && o.power.or(o.dpms).unwrap_or(true) && o.rect.width > 0 && o.rect.height > 0 && connector(&o.name)
        });
        outputs.sort_by(|a, b| a.name.cmp(&b.name));
        Ok(outputs)
    }

    fn window(&self, title: &str) -> Result<Option<(u64, String)>, String> {
        fn find(node: &Value, title: &str, games: &mut Vec<u64>) {
            let matches_title = node["name"]
                .as_str()
                .is_some_and(|name| name == title || name.strip_suffix(" (DEBUG)") == Some(title));
            if node["app_id"] == "GameOS" && matches_title {
                games.extend(node["id"].as_u64());
            }
            for key in ["nodes", "floating_nodes"] {
                if let Some(children) = node[key].as_array() {
                    for child in children {
                        find(child, title, games);
                    }
                }
            }
        }

        let tree = self.call(GET_TREE, "")?;
        let mut candidates = Vec::new();
        for output in tree["nodes"].as_array().into_iter().flatten() {
            if let Some(name) = output["name"].as_str().filter(|name| connector(name)) {
                let mut windows = Vec::new();
                find(output, title, &mut windows);
                candidates.extend(windows.into_iter().map(|id| (id, name.to_owned())));
            }
        }
        Ok(candidates.pop().filter(|_| candidates.is_empty()))
    }

    fn game(&self) -> Result<Option<(u64, String)>, String> {
        self.window(&self.title)
    }

    fn companion(&self, title: &str) -> Result<Option<(u64, String)>, String> {
        if !["Puffin Bay camera · ", "Puffin Bay app · ", "Puffin Bay workspace · "].iter().any(|prefix| title.starts_with(prefix)) {
            return Err("Invalid display window.".into());
        }
        self.window(title)
    }

    fn place_window(&self, title: &str, target: &str, outputs: &[Output], at: Option<[i32; 2]>) -> Result<Value, String> {
        let output = outputs.iter().find(|o| o.name == target).ok_or(DISCONNECTED)?;
        let Some((id, current)) = self.companion(title)? else {
            return Ok(json!({"placed":false}));
        };
        let mut command = format!("[con_id={id}]");
        if current != target {
            command.push_str(&format!(" move container to output {target},"));
        }
        if title.starts_with("Puffin Bay camera · ") || title.starts_with("Puffin Bay workspace · ") {
            let Rect { width, height, x, y } = output.rect;
            command.push_str(&format!(" floating enable, border none, sticky enable, resize set {width} px {height} px, move absolute position {x} px {y} px"));
        } else {
            if let Some([x, y]) = at {
                let rect = output.rect;
                let x = x.clamp(rect.x, rect.x + rect.width - 1);
                let y = y.clamp(rect.y, rect.y + rect.height - 1);
                command.push_str(&format!(" move absolute position {x} px {y} px,"));
            }
            command.push_str(" focus");
        }
        self.command(&command)?;
        Ok(json!({"placed":true}))
    }

    fn command(&self, command: &str) -> Result<(), String> {
        let result = self.call(COMMAND, command)?;
        if result
            .as_array()
            .is_some_and(|results| !results.is_empty() && results.iter().all(|r| r["success"].as_bool() == Some(true)))
        {
            Ok(())
        } else {
            Err("The compositor could not apply the display change.".into())
        }
    }

    fn desktop_window(&self, output: &str, id: u64, operation: WindowCommand) -> Result<(), String> {
        let tree = self.call(GET_TREE, "")?;
        let mark = format!("puffin-minimized-{output}");
        let hidden = find_node(&tree, &|node| {
            node["id"] == id && node["marks"].as_array().is_some_and(|marks| marks.iter().any(|value| value == &mark))
        }).is_some();
        if !hidden && find_node(&tree, &|node| node["type"] == "output" && node["name"] == output)
            .and_then(|screen| find_node(screen, &|node| node["id"] == id && node["pid"].is_number())).is_none() {
            return Err(DISCONNECTED.into());
        }
        let selector = format!("[con_id={id}]");
        let command = match operation {
            WindowCommand::Focus if hidden => format!("focus output {output}; {selector} scratchpad show; {selector} unmark {mark}"),
            WindowCommand::Focus => format!("{selector} focus"),
            WindowCommand::Close => format!("{selector} kill"),
            WindowCommand::Maximize => format!("{selector} fullscreen toggle"),
            WindowCommand::Minimize => format!("{selector} mark --add {mark}, move scratchpad"),
        };
        self.command(&command)
    }

    fn desktop_workspace(&self, output: &str, workspace: &str) -> Result<(), String> {
        let tree = self.call(GET_TREE, "")?;
        let screen = find_node(&tree, &|node| node["type"] == "output" && node["name"] == output).ok_or(DISCONNECTED)?;
        if workspace.chars().any(char::is_control) || find_node(screen, &|node| node["type"] == "workspace" && node["name"] == workspace).is_none() {
            return Err(DISCONNECTED.into());
        }
        self.command(&format!("workspace --no-auto-back-and-forth {}", json!(workspace)))
    }

    fn move_focused_app(&self, output: &str) -> Result<(), String> {
        let tree = self.call(GET_TREE, "")?;
        let id = find_node(&tree, &|node| node["focused"] == true && node["pid"].is_number())
            .and_then(|node| node["id"].as_u64()).ok_or("Focus an app before moving it to another display.")?;
        if self.game()?.is_some_and(|(game, _)| game == id) {
            return Err("Focus an app before moving it to another display.".into());
        }
        self.command(&format!("[con_id={id}] move container to output {output}, focus"))
    }

    fn move_game(&self, target: &str, outputs: &[Output]) -> Result<(), String> {
        if !outputs.iter().any(|o| o.name == target) {
            return Err(DISCONNECTED.into());
        }
        let (id, current) = self.game()?.ok_or("The game window is still opening. Try again in a moment.")?;
        if current != target {
            self.command(&format!("[con_id={id}] move container to output {target}, focus"))?;
            if self.game()?.as_ref().map(|(_, output)| output.as_str()) != Some(target) {
                return Err(DISCONNECTED.into());
            }
        } else {
            self.command(&format!("[con_id={id}] focus"))?;
        }
        Ok(())
    }

    fn open_apps(&self, target: &str, outputs: &[Output]) -> Result<(), String> {
        if !outputs.iter().any(|output| output.name == target) {
            return Err(DISCONNECTED.into());
        }
        if self.game()?.is_none_or(|(_, output)| output == target) {
            return Err("Select another display to open native apps.".into());
        }
        if !Path::new(APP_LAUNCHER).is_file() {
            return Err("The native app launcher is unavailable.".into());
        }
        self.command(&format!("focus output {target}; exec {APP_LAUNCHER} --output={target}"))
    }

    fn position(&self, positions: &Positions, before: &Positions) -> Result<(), String> {
        let commands = positions
            .iter()
            .filter_map(|(output, [x, y])| (before.get(output) != Some(&[*x, *y])).then(|| format!("output {output} pos {x} {y}")))
            .collect::<Vec<_>>();
        if !commands.is_empty() {
            self.command(&commands.join("; "))?;
        }
        Ok(())
    }
}

fn find_node<'a>(node: &'a Value, matches: &impl Fn(&Value) -> bool) -> Option<&'a Value> {
    if matches(node) {
        return Some(node);
    }
    ["nodes", "floating_nodes"].iter().flat_map(|key| node[*key].as_array().into_iter().flatten())
        .find_map(|child| find_node(child, matches))
}

fn connector(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 80
        && value != "__i3"
        && value.bytes().all(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_' | b'.'))
}

fn positions(outputs: &[Output]) -> Positions {
    outputs.iter().map(|o| (o.name.clone(), [o.rect.x, o.rect.y])).collect()
}

fn validate(outputs: &[Output], positions: &Positions) -> Result<(), String> {
    if positions.len() != outputs.len() || outputs.iter().any(|o| !positions.contains_key(&o.name)) {
        return Err(DISCONNECTED.into());
    }
    if positions
        .values()
        .flatten()
        .any(|n| !(-POSITION_LIMIT..=POSITION_LIMIT).contains(n))
    {
        return Err("Enter display positions between −32768 and 32768.".into());
    }
    let rectangles = outputs
        .iter()
        .map(|o| {
            let [x, y] = positions[&o.name];
            Rect { x, y, ..o.rect }
        })
        .collect::<Vec<_>>();
    let mut neighbors = vec![Vec::new(); rectangles.len()];
    for (i, rect) in rectangles.iter().enumerate() {
        for (j, other) in rectangles.iter().enumerate().skip(i + 1) {
            match rect.intersections(*other) {
                (x, y) if x > 0 && y > 0 => return Err("Display positions overlap.".into()),
                (0, n) | (n, 0) if n > 0 => {
                    neighbors[i].push(j);
                    neighbors[j].push(i);
                }
                _ => {}
            }
        }
    }
    if !neighbors.is_empty() {
        let mut seen = vec![false; neighbors.len()];
        let mut reachable = vec![0];
        while let Some(index) = reachable.pop() {
            if !std::mem::replace(&mut seen[index], true) {
                reachable.extend(&neighbors[index]);
            }
        }
        if seen.contains(&false) {
            return Err("Keep the edges of the displays touching so the pointer can travel between them.".into());
        }
    }
    Ok(())
}

fn remember(path: &Path, layout: &Layout) -> std::io::Result<()> {
    let folder = path.parent().unwrap();
    std::fs::create_dir_all(folder)?;
    let mut staged = tempfile::NamedTempFile::new_in(folder)?;
    serde_json::to_writer(staged.as_file_mut(), layout)?;
    staged.persist(path)?;
    Ok(())
}

/// Run one display request on the native job worker.
pub(super) fn run(arguments: &Value) -> Result<Value, String> {
    let dedicated = std::env::var("PUFFIN_DEDICATED_DESKTOP").as_deref() == Ok("1")
        || std::env::var("XDG_CURRENT_DESKTOP").as_deref() == Ok("PuffinBayPortable");
    if !dedicated {
        return Err(UNAVAILABLE.into());
    }
    let sway = Sway {
        socket: std::env::var_os("SWAYSOCK").map(PathBuf::from).ok_or(UNAVAILABLE)?,
        title: arguments["title"].as_str().ok_or(UNAVAILABLE)?.to_owned(),
    };
    let path = dirs::config_dir().ok_or(UNAVAILABLE)?.join("puffin-bay/displays.json");
    let _guard = EDIT.lock().map_err(|_| UNAVAILABLE)?;
    let mut layout: Layout = std::fs::read(&path)
        .ok()
        .and_then(|data| serde_json::from_slice(&data).ok())
        .unwrap_or_default();
    let outputs = sway.outputs()?;
    match serde_json::from_value(arguments.clone()).map_err(|_| "Invalid display change.")? {
        Action::Read => {}
        Action::Restore { background } => {
            if let Some(background) = background.filter(Background::valid) {
                if layout.default_background.mode != background.mode || layout.default_background.color != background.color {
                    layout.default_background = background;
                    remember(&path, &layout).map_err(|_| "The default display background could not be saved.")?;
                }
            }
            let before = positions(&outputs);
            let mut restored = before.clone();
            for (name, position) in &mut restored {
                if let Some(saved) = layout.positions.get(name) {
                    *position = *saved;
                }
            }
            if validate(&outputs, &restored).is_ok() {
                for (name, position) in &layout.positions {
                    if connector(name) && position.iter().all(|n| (-POSITION_LIMIT..=POSITION_LIMIT).contains(n)) {
                        // Sway stores connector settings even when the cable is out.
                        restored.entry(name.clone()).or_insert(*position);
                    }
                }
                sway.position(&restored, &before)?;
            }
            if outputs.iter().any(|o| o.name == layout.game) {
                sway.move_game(&layout.game, &outputs)?;
            }
        }
        Action::Move { output } => {
            sway.move_game(&output, &outputs)?;
            layout.game = output;
            remember(&path, &layout).map_err(|_| "The game moved, but the display preference could not be saved.")?;
        }
        Action::Apps { output } => sway.open_apps(&output, &outputs)?,
        Action::SetBackground { output, background } => {
            if !outputs.iter().any(|o| o.name == output) {
                return Err(DISCONNECTED.into());
            }
            if !background.valid() {
                return Err("Choose a display background and enter a six-digit hex color.".into());
            }
            layout.backgrounds.insert(output, background);
            remember(&path, &layout).map_err(|_| "The display background could not be saved.")?;
        }
        Action::PlaceWindow { output, window, at } => return sway.place_window(&window, &output, &outputs, at),
        Action::FocusWindow { window } => {
            if let Some((id, _)) = sway.companion(&window)? {
                sway.command(&format!("[con_id={id}] focus"))?;
            }
            return Ok(json!({}));
        }
        Action::DesktopWindow { output, id, command } => {
            if !outputs.iter().any(|screen| screen.name == output) { return Err(DISCONNECTED.into()); }
            sway.desktop_window(&output, id, command)?;
            return Ok(json!({}));
        }
        Action::DesktopWorkspace { output, workspace } => {
            if !outputs.iter().any(|screen| screen.name == output) { return Err(DISCONNECTED.into()); }
            sway.desktop_workspace(&output, &workspace)?;
            return Ok(json!({}));
        }
        Action::MoveFocusedApp { output } => {
            if !outputs.iter().any(|screen| screen.name == output) { return Err(DISCONNECTED.into()); }
            sway.move_focused_app(&output)?;
            return Ok(json!({}));
        }
        Action::Arrange { before, positions: next } => {
            if before != positions(&outputs) {
                return Err(DISCONNECTED.into());
            }
            validate(&outputs, &next)?;
            let applied = sway.position(&next, &before).and_then(|()| {
                if positions(&sway.outputs()?) != next {
                    return Err(DISCONNECTED.into());
                }
                layout.positions.extend(next.clone());
                remember(&path, &layout).map_err(|_| "The display arrangement could not be saved.".into())
            });
            if applied.is_err() {
                let _ = sway.position(&before, &next);
                applied?;
            }
        }
    }
    Ok(json!({"outputs":sway.outputs()?,"game":sway.game()?.map(|(_, output)| output),
        "default_background":layout.default_background,"backgrounds":layout.backgrounds,
        "companion_workspaces":std::env::var_os("PUFFIN_OUTPUTS_STATE").is_some(),
        "native_apps":Path::new(APP_LAUNCHER).is_file()}))
}
