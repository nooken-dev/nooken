//! Native jobs own their data. Godot polls the queue at 15 Hz on the main thread.
use crate::{codex, printer};
use serde_json::{Value, json};
use std::{
    path::{Path, PathBuf},
    process::Command,
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver, Sender},
    },
    thread::{self, JoinHandle},
};

pub fn hidden(cmd: &mut Command) -> &mut Command {
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        cmd.creation_flags(0x08000000);
    }
    cmd
}

/// A turn owns an independent app-server process. Two work corners can refer
/// to the same checkout, or a parent and a nested checkout. Resolve aliases
/// before comparing *components*, so "bay" and "bay-client" stay independent.
#[derive(Clone, Debug)]
struct Turn {
    project: PathBuf,
    edit: bool,
    thread: Option<String>,
}
impl Turn {
    fn from_args(root: &Path, args: &Value) -> Result<Self, String> {
        let dir = folder(root, args)?
            .canonicalize()
            .map_err(|_| "Cannot open this project folder. Check its location and access.")?;
        #[cfg(windows)]
        let project = PathBuf::from(dir.to_string_lossy().to_lowercase());
        #[cfg(target_os = "linux")]
        let project = dir;
        Ok(Self {
            project,
            edit: args["edit"].as_bool() == Some(true),
            thread: args["thread"]
                .as_str()
                .filter(|s| !s.is_empty())
                .map(str::to_owned),
        })
    }
    fn check(&self, other: &Self) -> Result<(), String> {
        if self.thread.is_some() && self.thread == other.thread {
            return Err("This Codex conversation is already running.".into());
        }
        if (self.edit || other.edit)
            && (self.project.starts_with(&other.project)
                || other.project.starts_with(&self.project))
        {
            return Err(
                "A Codex edit would overlap another task’s folder. Finish that task first.".into(),
            );
        }
        Ok(())
    }
}

#[derive(Clone)]
pub struct Context {
    tx: Sender<Value>,
    stop: Arc<AtomicBool>,
    id: u64,
    name: String,
    turn: Option<Turn>,
}
impl Context {
    #[cfg(test)]
    pub fn isolated() -> Self {
        Self::standalone()
    }
    #[cfg(any(windows, test))]
    pub fn standalone() -> Self {
        Self {
            tx: mpsc::channel().0,
            stop: Arc::default(),
            id: 0,
            name: "test".into(),
            turn: None,
        }
    }
    pub fn cancelled(&self) -> bool {
        self.stop.load(Ordering::Relaxed)
    }
    pub fn progress(&self, data: Value) {
        self.send("progress", data);
    }
    fn send(&self, phase: &str, data: Value) {
        let _ = self
            .tx
            .send(json!({"id":self.id,"job":self.name,"phase":phase,"data":data}));
    }
}
pub struct Jobs {
    tx: Sender<Value>,
    rx: Receiver<Value>,
    work: Vec<(Context, JoinHandle<()>)>,
    next: u64,
}
impl Default for Jobs {
    fn default() -> Self {
        let (tx, rx) = mpsc::channel();
        Self {
            tx,
            rx,
            work: vec![],
            next: 1,
        }
    }
}
impl Drop for Jobs {
    fn drop(&mut self) {
        for (c, _) in &self.work {
            c.stop.store(true, Ordering::Relaxed);
        }
        for (_, handle) in self.work.drain(..) {
            let _ = handle.join();
        }
    }
}
impl Jobs {
    pub fn start(&mut self, root: &Path, name: String, args: Value) -> Result<Value, String> {
        self.work.retain(|(_, h)| !h.is_finished());
        let turn = if name == "codex" {
            let incoming = Turn::from_args(root, &args)?;
            for active in self.work.iter().filter_map(|(ctx, _)| ctx.turn.as_ref()) {
                incoming.check(active)?;
            }
            Some(incoming)
        } else {
            None
        };
        self.submit(root, name, turn, move |ctx, root| execute(ctx, root, args))
    }

    /// Save only the approved selection. Input is plain RGB. No hidden
    /// metadata, page URL, clipboard or temporary desktop copy is involved.
    pub(crate) fn print_photo(
        &mut self,
        root: &Path,
        name: String,
        size: [i32; 2],
        data: &[u8],
    ) -> Result<Value, String> {
        let [w, h] = size;
        if !(1..=10000).contains(&w)
            || !(1..=5760).contains(&h)
            || w * h > 24_000_000
            || data.len() != (w * h * 3) as usize
        {
            return Err("Choose a smaller area of the page.".into());
        }
        if !name.ends_with(".png") || !crate::files::safe_leaf(&name) || name.len() > 200 {
            return Err("Give the picture a short, valid file name.".into());
        }
        let pixels = data.to_owned();
        self.work.retain(|(_, h)| !h.is_finished());
        self.submit(root, "print_photo".to_string(), None, move |ctx, root| {
            use image::ImageEncoder;
            let mut png = Vec::new();
            image::codecs::png::PngEncoder::new(&mut png)
                .write_image(&pixels, w as u32, h as u32, image::ExtendedColorType::Rgb8)
                .map_err(|e| e.to_string())?;
            crate::files::bring(ctx, root, &name, png.as_slice(), png.len() as u64)
        })
    }

    fn submit(
        &mut self,
        root: &Path,
        name: String,
        turn: Option<Turn>,
        work: impl FnOnce(&Context, &Path) -> Result<Value, String>
        + Send
        + std::panic::UnwindSafe
        + 'static,
    ) -> Result<Value, String> {
        if self.work.len() >= 16 {
            return Err("The workbench is busy. Please try again in a moment.".into());
        }
        let ctx = Context {
            tx: self.tx.clone(),
            id: self.next,
            stop: Arc::default(),
            name,
            turn,
        };
        let id = ctx.id;
        self.next += 1;
        let root = root.to_owned();
        let cloned = ctx.clone();
        let worker = thread::spawn(move || {
            let r = std::panic::catch_unwind(|| work(&cloned, &root))
                .unwrap_or_else(|_| Err("The background job stopped.".into()));
            match r {
                Ok(value) => cloned.send("complete", value),
                Err(msg) => cloned.send("failed", json!({"error":msg})),
            }
        });
        self.work.push((ctx, worker));
        Ok(json!({"id":id}))
    }
    pub fn cancel(&mut self, id: u64) {
        if let Some((ctx, _)) = self.work.iter().find(|(j, _)| j.id == id) {
            ctx.stop.store(true, Ordering::Relaxed)
        }
    }
    pub fn poll(&mut self) -> Value {
        self.work.retain(|(_, h)| !h.is_finished());
        Value::Array(self.rx.try_iter().take(256).collect())
    }
}
pub fn folder(root: &Path, args: &Value) -> Result<PathBuf, String> {
    let path = if let Some(s) = args["project"].as_str().filter(|s| !s.is_empty()) {
        PathBuf::from(s)
    } else {
        let dir = root.join("Studio");
        std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
        dir
    };
    if !path.is_absolute() || !path.is_dir() {
        return Err("Choose an existing project directory.".into());
    }
    Ok(path)
}
fn execute(ctx: &Context, root: &Path, args: Value) -> Result<Value, String> {
    match ctx.name.as_str() {
        "model" => crate::model::execute(root, &args),
        "table" => crate::table::execute(ctx, root, &args),
        "drawer" => crate::drawer::execute(ctx, root, &args),
        "bookmarks" => crate::bookmarks::execute(&args),
        "home" => crate::smarthome::execute(root, &args),
        "printer" => printer::query(root, args["host"].as_str().unwrap_or("")),
        "models" => codex::models(ctx, &folder(root, &args)?),
        "codex" => codex::run(ctx, root, &folder(root, &args)?, &args),
        _ => crate::files::execute(ctx, root, &ctx.name, &args),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_page_crop_requires_a_complete_rgb_rectangle_and_a_safe_png_name() {
        let mut queue = Jobs::default();
        for (name, size, len) in [
            ("photo.png", [0, 3], 0),
            ("photo.png", [3, -1], 9),
            ("photo.png", [i32::MAX, i32::MAX], 0),
            ("photo.png", [5, 5], 74),
            ("photo.png", [5, 5], 76),
            ("../photo.png", [2, 1], 6),
            ("photo.html", [2, 1], 6),
            ("C:/photo.png", [2, 1], 6),
        ] {
            assert!(
                queue
                    .print_photo(Path::new(""), name.into(), size, &vec![0; len])
                    .is_err()
            );
        }
        assert!(queue.work.is_empty());
    }

    fn scope(path: &str, write: bool, id: &str) -> Turn {
        Turn {
            project: path.into(),
            edit: write,
            thread: (!id.is_empty()).then(|| id.into()),
        }
    }

    #[test]
    fn parallel_turns_separate_paths_and_resumed_threads() {
        let bay = scope("work/bay", true, "chat-A");
        for dir in ["work/bay-client", "other/work/bay", "study"] {
            let sibling = scope(dir, true, "chat-B");
            assert!(bay.check(&sibling).is_ok());
            assert!(sibling.check(&bay).is_ok());
            assert!(scope(dir, false, "chat-A").check(&bay).is_err());
        }
        for dir in ["work", "work/bay", "work/bay/lib"] {
            let other = scope(dir, false, "");
            assert!(bay.check(&other).is_err());
            assert!(other.check(&bay).is_err());
            assert!(other.check(&scope(r"C:\work\bay", false, "")).is_ok());
        }
    }

    #[test]
    fn project_identity_resolves_dot_components_and_case() {
        let here = std::env::current_dir().unwrap();
        let one = Turn::from_args(&here, &json!({"project":here,"thread":"","edit":true})).unwrap();
        let alias = here.join("src").join("..");
        let two = Turn::from_args(&here, &json!({"project":alias})).unwrap();
        assert_eq!(one.project, two.project);
        assert_eq!(two.thread, None);
        assert!(two.check(&one).is_err());
        assert!(Turn::from_args(&here, &json!({"project":"src","thread":"abc"})).is_err());
    }
}
