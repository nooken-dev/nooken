//! One local player feeds the TV, cinema and floating window. The worker owns
//! libmpv. A generation number ties every status and pixel buffer to exactly
//! one recording, including quick changes made while a file is still loading.
mod mpv;
#[cfg(test)]
mod tests;

use crate::files;
use mpv::{Decoder, Notice};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    ffi::CString,
    fs::File,
    io::Read,
    path::Path,
    sync::{
        Arc, Mutex,
        mpsc::{self, Receiver, Sender},
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

const SIDE_LIMIT: u64 = 4 * 1024 * 1024;
const UNREADABLE: &str = "Can't play this recording. Check its format or try another copy.";

fn clean_label(s: &str) -> String {
    s.chars()
        .map(|c| match c {
            '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}' => ' ',
            _ if c.is_control() => ' ',
            _ => c,
        })
        .take(96)
        .collect::<String>()
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn valid_number(s: &str) -> Result<f64, String> {
    s.parse::<f64>()
        .ok()
        .filter(|n| n.is_finite())
        .ok_or_else(|| "Invalid playback value.".into())
}
fn track(s: &str) -> Result<u32, String> {
    s.parse()
        .map_err(|_| "Choose a track in this recording.".into())
}
fn target_width(s: &str) -> usize {
    match s {
        "high" => 1920,
        "low" => 640,
        _ => 1280,
    }
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct Options {
    asset: String,
    silent: bool,
    paused: bool,
    repeat: bool,
    speed: Option<f64>,
    volume: Option<f64>,
    resume: f64,
    quality: String,
    audio: u32,
    subtitle: u32,
    delay: f64,
    sidecar: String,
    large_text: bool,
    raise_text: bool,
}

struct Captions {
    asset: String,
    path: String,
    title: String,
}
impl Captions {
    fn open(root: &Path, asset: &str) -> Result<Self, String> {
        let meta = files::info(root, asset)?;
        let title = meta["filename"].as_str().ok_or("Choose a caption file.")?;
        let ext = title.rsplit('.').next().unwrap_or("").to_ascii_lowercase();
        if !matches!(ext.as_str(), "srt" | "vtt")
            || meta["bytes"].as_u64().unwrap_or_default() > SIDE_LIMIT
        {
            return Err("Choose a UTF-8 SRT or WebVTT file up to 4 MB.".into());
        }
        Ok(Self {
            asset: asset.into(),
            title: clean_label(title),
            path: meta["path"].as_str().ok_or("Missing caption file.")?.into(),
        })
    }
    fn validate(&self) -> Result<(), String> {
        let mut text = String::new();
        File::open(&self.path)
            .and_then(|f| f.take(SIDE_LIMIT + 1).read_to_string(&mut text))
            .map_err(|_| "Could not read captions. Use UTF-8 SRT or WebVTT.")?;
        let first = text.trim_start_matches('\u{feff}').trim_start();
        if text.len() > SIDE_LIMIT as usize
            || text.contains('\0')
            || !(first.starts_with("WEBVTT") || first.starts_with(|c: char| c.is_ascii_digit()))
            || !first
                .lines()
                .take(128)
                .any(|l| l.contains("-->") && l.contains(':'))
        {
            return Err("No timed captions found. Choose SRT or WebVTT.".into());
        }
        Ok(())
    }
}

struct Recording {
    path: String,
    video: bool,
    options: Options,
    captions: Option<Captions>,
}
impl Recording {
    fn open(root: &Path, options: Options) -> Result<Self, String> {
        let meta = files::info(root, &options.asset)?;
        let video = match meta["kind"].as_str() {
            Some("disc") => false,
            Some("tape") => true,
            _ => return Err("Use a record or tape.".into()),
        };
        let path = meta["path"]
            .as_str()
            .ok_or("Missing recording.")?
            .to_owned();
        let captions = if video && !options.sidecar.is_empty() {
            Captions::open(root, &options.sidecar).ok()
        } else {
            None
        };
        Ok(Self {
            path,
            video,
            options,
            captions,
        })
    }
}

enum Control {
    Open(Recording),
    Stop,
    Quit,
    Quality(usize),
    Pause(bool),
    Seek(f64),
    Volume(f64),
    Speed(f64),
    Repeat(bool),
    Audio(u32),
    Subtitle(u32),
    Delay(f64),
    Sidecar(Captions),
    Large(bool),
    Raise(bool),
}
type Action = (u64, Control);

#[derive(Default)]
struct Published {
    generation: u64,
    message: Value,
    metadata: Value,
    pixels: Option<Vec<u32>>,
    spare: Vec<u32>,
    warning: Option<String>,
}
#[derive(Default)]
struct Shared(Mutex<Published>);
impl Shared {
    fn begin(&self, state: &str) -> u64 {
        let mut slot = self.0.lock().unwrap();
        slot.generation = slot.generation.wrapping_add(1);
        slot.message = json!({"state":state});
        slot.metadata = Value::Null;
        slot.warning = None;
        if let Some(frame) = slot.pixels.take() {
            slot.spare = frame
        }
        slot.generation
    }
    fn update(&self, generation: u64, f: impl FnOnce(&mut Published)) {
        let mut slot = self.0.lock().unwrap();
        if slot.generation == generation {
            f(&mut slot)
        }
    }
    fn snapshot(&self, consume_warning: bool) -> Value {
        let mut slot = self.0.lock().unwrap();
        let mut reply = if slot.message.is_null() {
            json!({"state":"idle"})
        } else {
            slot.message.clone()
        };
        if consume_warning && let Some(warning) = slot.warning.take() {
            reply["warning"] = json!(warning)
        }
        reply
    }
}

fn key(path: &str, index: i64, field: &str) -> CString {
    // Only constant property names and bounded numeric indices.
    CString::new(format!("{path}/{index}/{field}")).unwrap()
}

/// Metadata is queried once per load or track change. A long list of chapters
/// should not have to cross the Godot/Rust boundary on every progress update.
fn metadata(p: &Decoder) -> Value {
    let mut tracks = Vec::new();
    for i in 0..p.integer(c"track-list/count").unwrap_or(0).clamp(0, 128) {
        let kind = p.text(&key("track-list", i, "type"));
        if !matches!(kind.as_str(), "audio" | "sub") {
            continue;
        }
        let Some(id) = p.integer(&key("track-list", i, "id")) else {
            continue;
        };
        tracks.push(json!({
            "kind":kind,"id":id,
            "language":p.text(&key("track-list",i,"lang")),
            "title":p.text(&key("track-list",i,"title")),
            "codec":p.text(&key("track-list",i,"codec")),
            "external":p.flag(&key("track-list",i,"external")),
            "channels":p.text(&key("track-list",i,"demux-channels"))
        }));
    }
    let mut chapters = Vec::new();
    for i in 0..p.integer(c"chapter-list/count").unwrap_or(0).clamp(0, 256) {
        chapters.push(json!({
            "time":p.number(&key("chapter-list",i,"time")),
            "title":p.text(&key("chapter-list",i,"title"))
        }));
    }
    json!({"tracks":tracks,"chapters":chapters,"title":p.text(c"metadata/title"),
        "artist":p.text(c"metadata/artist"),"album":p.text(c"metadata/album")})
}

#[derive(Default)]
struct Session {
    generation: u64,
    expected: Option<i64>,
    started: Option<i64>,
    options: Options,
    sidecar: Option<Captions>,
    attached: Vec<(String, u32)>,
    video: bool,
    ready: bool,
    dirty: bool,
    width: usize,
    send_status: bool,
    metadata: Value,
    revision: u64,
    redraw: Option<Instant>,
}

impl Session {
    fn load(&mut self, p: &Decoder, generation: u64, recording: Recording) -> Result<(), String> {
        let Recording {
            path,
            options,
            captions,
            video,
        } = recording;
        *self = Self {
            generation,
            video,
            width: target_width(&options.quality),
            options,
            sidecar: captions,
            ..Self::default()
        };
        // Pause before changing sources. The first sample only plays once the
        // new volume, speed, track selection and resume point are all applied.
        p.property(c"pause", "yes")?;
        p.execute(&["loadfile", &path, "replace"])?;
        self.expected = p.integer(c"playlist/0/id");
        if self.expected.is_none() {
            return Err(UNREADABLE.into());
        }
        Ok(())
    }
    fn refresh(&mut self, p: &Decoder, shared: &Shared) {
        self.metadata = metadata(p);
        // Distinct caption files may have the same display name. Use their
        // island asset identifiers to decide which files are already attached.
        if let Some(items) = self.metadata["tracks"].as_array_mut() {
            for item in items {
                if item["kind"] == "sub"
                    && let Some((asset, _)) = self.attached.iter().find(|(_, id)| item["id"] == *id)
                {
                    item["asset"] = json!(asset);
                }
            }
        }
        self.revision += 1;
        shared.update(self.generation, |s| s.metadata = self.metadata.clone());
        self.send_status = true;
    }
    fn select(&self, p: &Decoder, id: u32, audio: bool) -> Result<(), String> {
        let kind = if audio { "audio" } else { "sub" };
        let available = self.metadata["tracks"].as_array().is_some_and(|items| {
            items
                .iter()
                .any(|item| item["kind"] == kind && item["id"] == id)
        });
        if id != 0 && !available {
            return Err("That track is not in this recording.".into());
        }
        let value = match (audio, id) {
            (true, 0) => "auto".to_string(),
            (false, 0) => "no".to_string(),
            _ => id.to_string(),
        };
        p.property(if audio { c"aid" } else { c"sid" }, &value)
    }
    fn redraw_captions(&self, p: &Decoder) -> Result<(), String> {
        // Selecting an embedded track in the middle of a cue can leave a
        // paused image without text. Re-read that sample at its exact PTS.
        if self.video
            && p.flag(c"pause")
            && p.flag(c"seekable")
            && !p.flag(c"eof-reached")
            && !p.flag(c"seeking")
        {
            let at = p.number(c"time-pos").max(0.);
            p.execute(&["seek", &at.to_string(), "absolute+exact"])?;
        }
        Ok(())
    }
    fn attach(&mut self, p: &Decoder, shared: &Shared, side: Captions) -> Result<(), String> {
        if !self.video {
            return Err("Load a video before choosing captions.".into());
        }
        if let Some((_, id)) = self.attached.iter().find(|(asset, _)| *asset == side.asset) {
            return self.select(p, *id, false);
        }
        if self.attached.len() >= 16 {
            return Err("Reopen this tape before adding more caption files.".into());
        }
        side.validate()?;
        p.execute(&["sub-add", &side.path, "select", &side.title])?;
        let id = p.integer(c"current-tracks/sub/id").unwrap_or_default();
        if id <= 0 || !p.flag(c"current-tracks/sub/external") {
            return Err("Unable to display these captions.".into());
        }
        self.attached.push((side.asset, id as u32));
        self.refresh(p, shared);
        Ok(())
    }
    fn loaded(&mut self, p: &Decoder, shared: &Shared) -> Result<(), String> {
        self.refresh(p, shared);
        self.video = self.video && p.integer(c"current-tracks/video/id").is_some();
        p.property(
            c"volume",
            &self
                .options
                .volume
                .unwrap_or(54.)
                .clamp(0., 100.)
                .to_string(),
        )?;
        p.property(
            c"speed",
            &self.options.speed.unwrap_or(1.).clamp(0.25, 3.).to_string(),
        )?;
        p.property(c"loop-file", if self.options.repeat { "inf" } else { "no" })?;
        self.select(p, self.options.audio, true)
            .or_else(|_| self.select(p, 0, true))?;
        self.select(p, self.options.subtitle, false)
            .or_else(|_| self.select(p, 0, false))?;
        p.property(
            c"sub-delay",
            &self.options.delay.clamp(-10., 10.).to_string(),
        )?;
        p.property(
            c"sub-scale",
            if self.options.large_text { "1.32" } else { "1" },
        )?;
        p.property(
            c"sub-pos",
            if self.options.raise_text { "82" } else { "100" },
        )?;
        if let Some(side) = self.sidecar.take() {
            if let Err(warning) = self.attach(p, shared, side) {
                shared.update(self.generation, |s| s.warning = Some(warning))
            }
        } else if !self.options.sidecar.is_empty() {
            shared.update(self.generation, |s| {
                s.warning = Some("Saved captions are unavailable.".into())
            })
        }
        let offset = self.options.resume;
        if offset > 0. && offset < p.number(c"duration") - 0.05 && p.flag(c"seekable") {
            p.execute(&["seek", &offset.to_string(), "absolute+exact"])?;
        }
        p.property(c"pause", if self.options.paused { "yes" } else { "no" })?;
        self.ready = true;
        self.dirty = true;
        Ok(())
    }
    fn status(&self, p: &Decoder) -> Value {
        let subtitle = p.integer(c"current-tracks/sub/id").unwrap_or_default() as u32;
        let sidecar = self
            .attached
            .iter()
            .find(|(_, id)| *id == subtitle)
            .map(|(asset, _)| asset.as_str())
            .unwrap_or_default();
        json!({
            "state":"ready","position":p.number(c"time-pos"),"duration":p.number(c"duration"),
            "volume":p.number(c"volume"),"paused":p.flag(c"pause"),"ended":p.flag(c"eof-reached"),
            "speed":p.number(c"speed"),"width":p.number(c"width"),"height":p.number(c"height"),
            "seekable":p.flag(c"seekable"),"seeking":p.flag(c"seeking"),
            "video":self.video,"revision":self.revision,
            "audio":p.integer(c"current-tracks/audio/id").unwrap_or_default(),"subtitle":subtitle,
            "delay":p.number(c"sub-delay"),"sidecar":sidecar
        })
    }

    fn apply(&mut self, p: &Decoder, shared: &Shared, command: Control) -> Result<(), String> {
        self.send_status = true;
        // Edits made while loading also affect the first samples of playback.
        match command {
            Control::Pause(yes) => {
                self.options.paused = yes;
                if self.ready {
                    p.property(c"pause", if yes { "yes" } else { "no" })?
                }
            }
            Control::Seek(time) => {
                // A user seek already re-renders text at the new position.
                self.redraw = None;
                self.options.resume = time;
                if self.ready {
                    p.execute(&["seek", &time.to_string(), "absolute+exact"])?
                }
            }
            Control::Volume(value) => {
                self.options.volume = Some(value);
                if self.ready {
                    p.property(c"volume", &value.to_string())?
                }
            }
            Control::Speed(speed) => {
                self.options.speed = Some(speed);
                if self.ready {
                    p.property(c"speed", &speed.to_string())?
                }
            }
            Control::Repeat(yes) => {
                self.options.repeat = yes;
                if self.ready {
                    p.property(c"loop-file", if yes { "inf" } else { "no" })?
                }
            }
            Control::Large(value) => {
                self.options.large_text = value;
                if self.ready {
                    p.property(c"sub-scale", if value { "1.32" } else { "1" })?
                }
            }
            Control::Raise(value) => {
                self.options.raise_text = value;
                if self.ready {
                    p.property(c"sub-pos", if value { "82" } else { "100" })?
                }
            }
            Control::Delay(delay) => {
                self.options.delay = delay;
                if self.ready {
                    p.property(c"sub-delay", &delay.to_string())?;
                    self.redraw = Some(Instant::now() + Duration::from_millis(105));
                }
            }
            Control::Subtitle(id) => {
                self.options.subtitle = id;
                self.sidecar = None;
                self.options.sidecar.clear();
                if self.ready {
                    self.select(p, id, false)?;
                    self.redraw = Some(Instant::now() + Duration::from_millis(105));
                }
            }
            Control::Audio(id) => {
                self.options.audio = id;
                if self.ready {
                    self.select(p, id, true)?
                }
            }
            Control::Sidecar(side) => {
                if self.ready {
                    self.attach(p, shared, side)?;
                    self.redraw = Some(Instant::now() + Duration::from_millis(105));
                } else {
                    self.sidecar = Some(side)
                }
            }
            Control::Quality(width) => {
                if self.width != width {
                    self.width = width;
                    self.dirty = true;
                }
            }
            Control::Open(_) | Control::Stop | Control::Quit => unreachable!(),
        }
        Ok(())
    }
    fn event(&mut self, p: &Decoder, shared: &Shared, event: Notice) -> Result<(), String> {
        match event {
            Notice::Start(id) => self.started = Some(id),
            // Ignore stale completions and reject implicit playlists.
            Notice::End { id, reason } if self.expected == Some(id) && matches!(reason, 4 | 5) => {
                return Err(UNREADABLE.into());
            }
            Notice::Loaded
                if self.expected.is_some() && self.started == self.expected && !self.ready =>
            {
                self.loaded(p, shared)?;
            }
            Notice::Restart if self.ready => self.send_status = true,
            _ => {}
        }
        Ok(())
    }
    fn failed(&mut self, p: &Decoder, shared: &Shared, message: String) {
        self.ready = false;
        self.expected = None;
        let _ = p.execute(&["stop"]);
        shared.update(self.generation, |s| {
            s.pixels = None;
            s.message = json!({"state":"error","error":message});
        })
    }
}

fn decode(shared: &Shared, rx: Receiver<Action>, silent: bool) -> Result<(), String> {
    let player = Decoder::new(silent)?;
    let mut session = Session::default();
    let mut last_status = Instant::now();
    loop {
        // After ejection the decoder can stay warm without polling libmpv.
        let first = if session.expected.is_none() {
            match rx.recv() {
                Ok(action) => Some(action),
                Err(_) => return Ok(()),
            }
        } else {
            None
        };
        for (generation, control) in first.into_iter().chain(rx.try_iter()) {
            if matches!(control, Control::Quit) {
                return Ok(());
            }
            if generation != shared.0.lock().unwrap().generation {
                continue;
            }
            match control {
                Control::Stop => {
                    session = Session::default();
                    let _ = player.execute(&["stop"]);
                }
                Control::Open(request) => {
                    if let Err(e) = session.load(&player, generation, request) {
                        session.failed(&player, shared, e)
                    }
                }
                other if generation == session.generation => {
                    if let Err(e) = session.apply(&player, shared, other) {
                        shared.update(generation, |s| s.warning = Some(e))
                    }
                }
                _ => {}
            }
        }
        if session.expected.is_none() {
            continue;
        }
        let event = player.poll(
            if session.ready && session.video && !session.options.paused {
                0.003
            } else {
                0.013
            },
        );
        if matches!(event, Notice::Quit) {
            return Ok(());
        }
        if let Err(e) = session.event(&player, shared, event) {
            session.failed(&player, shared, e);
            continue;
        }
        if session.redraw.is_some_and(|at| Instant::now() >= at) {
            session.redraw = None;
            if let Err(warning) = session.redraw_captions(&player) {
                shared.update(session.generation, |s| s.warning = Some(warning))
            }
        }
        let repaint = player.changed() || session.dirty;
        if !session.ready {
            continue;
        }
        if session.video && repaint {
            session.dirty = false;
            let mut buf = std::mem::take(&mut shared.0.lock().unwrap().spare);
            player.frame(&mut buf, session.width)?;
            shared.update(session.generation, |s| {
                if let Some(old) = s.pixels.replace(buf) {
                    s.spare = old
                }
            });
        }
        if session.send_status || last_status.elapsed() >= Duration::from_millis(62) {
            let message = session.status(&player);
            shared.update(session.generation, |s| s.message = message);
            last_status = Instant::now();
            session.send_status = false;
        }
    }
}

#[derive(Default)]
pub struct Media {
    shared: Arc<Shared>,
    handle: Option<(Sender<Action>, JoinHandle<()>)>,
    silent: bool,
    generation: u64,
}
impl Media {
    fn shutdown(&mut self) {
        if let Some((tx, t)) = self.handle.take() {
            let _ = tx.send((0, Control::Quit));
            let _ = t.join();
        }
        self.generation = self.shared.begin("idle");
    }
    fn start(&mut self, recording: Recording) -> Result<(), String> {
        let silent = recording.options.silent || cfg!(test);
        if self
            .handle
            .as_ref()
            .is_some_and(|(_, h)| h.is_finished() || self.silent != silent)
        {
            self.shutdown()
        }
        self.silent = silent;
        self.generation = self.shared.begin("loading");
        if self.handle.is_none() {
            let (tx, rx) = mpsc::channel();
            let shared = self.shared.clone();
            self.handle = Some((
                tx,
                thread::spawn(move || {
                    if let Err(error) = decode(&shared, rx, silent) {
                        shared.0.lock().unwrap().message = json!({"state":"error","error":error})
                    }
                }),
            ));
        }
        self.send(Control::Open(recording))
    }
    fn send(&self, control: Control) -> Result<(), String> {
        if let Some((tx, _)) = &self.handle {
            tx.send((self.generation, control))
                .map_err(|_| "The media player closed. Try opening the recording again.")?;
        }
        Ok(())
    }
    pub fn command(&mut self, root: &Path, cmd: &str, s: &str) -> Result<Value, String> {
        let action = match cmd {
            "open" | "play" => {
                let options = if cmd == "open" {
                    serde_json::from_str(s).map_err(|_| "Check the playback settings.")?
                } else {
                    Options {
                        asset: s.into(),
                        ..Options::default()
                    }
                };
                self.start(Recording::open(root, options)?)?;
                return Ok(self.shared.snapshot(false));
            }
            "check" => {
                Recording::open(
                    root,
                    Options {
                        asset: s.into(),
                        ..Options::default()
                    },
                )?;
                return Ok(json!({"available":true}));
            }
            "status" => return Ok(self.shared.snapshot(true)),
            "tracks" => return Ok(self.shared.0.lock().unwrap().metadata.clone()),
            "shutdown" => {
                self.shutdown();
                return Ok(json!({"state":"idle"}));
            }
            "stop" => {
                self.generation = self.shared.begin("idle");
                Control::Stop
            }
            "quality" => Control::Quality(target_width(s)),
            "pause" => Control::Pause(s == "yes"),
            "loop" => Control::Repeat(s == "yes"),
            "seek" => Control::Seek(valid_number(s)?.max(0.)),
            "speed" => Control::Speed(valid_number(s)?.clamp(0.25, 3.)),
            "volume" => Control::Volume(valid_number(s)?.clamp(0., 100.)),
            "delay" => Control::Delay(valid_number(s)?.clamp(-10., 10.)),
            "audio" => Control::Audio(track(s)?),
            "subtitle" => Control::Subtitle(track(s)?),
            "large" => Control::Large(s == "yes"),
            "raise" => Control::Raise(s == "yes"),
            "sidecar" => Control::Sidecar(Captions::open(root, s)?),
            _ => return Err("Unknown playback command.".into()),
        };
        self.send(action)?;
        Ok(self.shared.snapshot(false))
    }
    pub fn take_frame<R: Default>(&self, convert: impl FnOnce(&[u8]) -> R) -> R {
        let Some(frame) = self.shared.0.lock().unwrap().pixels.take() else {
            return R::default();
        };
        // SAFETY: initialized contiguous u32s, viewed as bytes for the duration
        // of the conversion only. PackedByteArray copies them into Godot.
        let result =
            convert(unsafe { std::slice::from_raw_parts(frame.as_ptr().cast(), frame.len() * 4) });
        self.shared.0.lock().unwrap().spare = frame;
        result
    }
}
impl Drop for Media {
    fn drop(&mut self) {
        self.shutdown()
    }
}
