//! One playback source per launched app, including hidden and detached windows.
//! The private portal watches MPRIS. Pulse peaks cover apps without media controls.
#[path = "audio_levels.rs"]
mod levels;

use super::{Client, Desktop};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    cell::RefCell,
    collections::{BTreeMap, BTreeSet},
    process::Command,
    sync::{Arc, Weak, mpsc},
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};
use uuid::Uuid;

const PACTL: &str = "/usr/bin/pactl";
const CHANGED: &str = "This playback source is no longer available.";
const INVALID: &str = "Choose an available playback control.";
const BUSY: &str = "Audio controls are busy. Try again.";

#[derive(Deserialize)]
struct Player {
    owner: String,
    playing: bool,
    can_pause: bool,
    can_raise: bool,
    title: String,
}

pub(super) struct Playback {
    // Distinct from every public window token. Children such as Chromium's
    // audio service inherit the tag even when the original window is gone.
    tag: Arc<Uuid>,
    player: RefCell<Option<Player>>,
}

impl Default for Playback {
    fn default() -> Self {
        Self {
            tag: Arc::new(Uuid::new_v4()),
            player: RefCell::default(),
        }
    }
}

impl Playback {
    pub(super) fn configure(&self, command: &mut Command) {
        let mut props = std::env::var_os("PULSE_PROP").unwrap_or_default();
        if !props.is_empty() {
            props.push(" ");
        }
        props.push(format!("puffin.launch={}", self.tag.simple()));
        command.env("PULSE_PROP", props);
    }

    pub(super) fn update(&self, value: &Value) {
        *self.player.borrow_mut() = Player::deserialize(value).ok();
    }

    fn streams<'a>(&self, all: &'a [Stream]) -> impl Iterator<Item = &'a Stream> {
        let tag = *self.tag;
        all.iter().filter(move |s| s.input.tag == tag)
    }

    fn source(&self, token: &str, snapshot: &Snapshot) -> Option<Value> {
        let player = self.player.borrow();
        if player.is_none() && !snapshot.audible.contains(self.tag.as_ref()) {
            return None;
        }
        let mut streams = self.streams(&snapshot.streams).peekable();
        let can_mute = streams.peek().is_some();
        let player = player.as_ref();
        Some(json!({
            "token": token,
            "playing": player.is_none_or(|p| p.playing),
            "muted": can_mute && streams.all(|s| s.muted),
            "can_mute": can_mute,
            "can_pause": player.is_some_and(|p| p.can_pause),
            "can_raise": player.is_some_and(|p| p.can_raise),
            "title": player.map_or("", |p| p.title.as_str()),
        }))
    }
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Debug)]
struct Input {
    tag: Uuid,
    index: u32,
    pid: Option<u32>,
    sink: u32,
}

#[derive(Clone, PartialEq, Eq, Debug)]
struct Stream {
    input: Input,
    muted: bool,
    notification: bool,
}

fn stream(row: &Value) -> Option<Stream> {
    if row["corked"] != false {
        return None;
    }
    let props = &row["properties"];
    Some(Stream {
        input: Input {
            tag: Uuid::parse_str(props["puffin.launch"].as_str()?).ok()?,
            index: row["index"].as_u64()?.try_into().ok()?,
            pid: props["application.process.id"]
                .as_str()
                .and_then(|id| id.parse().ok()),
            sink: row["sink"].as_u64()?.try_into().ok()?,
        },
        muted: row["mute"].as_bool()?,
        notification: matches!(props["media.role"].as_str(), Some("event" | "notification")),
    })
}

fn pactl(args: &[&str]) -> Result<String, String> {
    crate::system::command(PACTL, args, None, Duration::from_millis(450))
}

fn pulse_rows(kind: &str) -> Vec<Value> {
    pactl(&["-f", "json", "list", kind])
        .ok()
        .and_then(|s| serde_json::from_str::<Vec<Value>>(&s).ok())
        .unwrap_or_default()
}

fn list() -> Vec<Stream> {
    pulse_rows("sink-inputs")
        .iter()
        .filter_map(stream)
        .collect()
}

struct Change {
    launch: Weak<Uuid>,
    streams: Vec<Stream>,
    mute: bool,
}

impl Change {
    fn apply(&self, current: &[Stream], mut set: impl FnMut(u32, bool)) {
        // Re-read the server immediately before muting. Numeric indices can
        // be reused and the user may already have closed the app.
        for stream in &self.streams {
            if !self
                .launch
                .upgrade()
                .is_some_and(|tag| *tag == stream.input.tag)
            {
                break;
            }
            if current.contains(stream) && stream.muted != self.mute {
                set(stream.input.index, self.mute);
            }
        }
    }
}

enum Job {
    // The value is true when the launch needs Pulse activity detection.
    Poll(BTreeMap<Uuid, bool>),
    Mute(Change),
}

#[derive(Default)]
struct Snapshot {
    streams: Vec<Stream>,
    audible: BTreeSet<Uuid>,
}

struct Worker {
    jobs: Option<mpsc::SyncSender<Job>>,
    updates: mpsc::Receiver<Snapshot>,
    thread: Option<JoinHandle<()>>,
}

impl Worker {
    fn start() -> Option<Self> {
        let (jobs, requests) = mpsc::sync_channel(8);
        let (results, updates) = mpsc::channel();
        let thread = thread::Builder::new()
            .name("App playback".into())
            .spawn(move || {
                let api = levels::Api::load();
                let mut levels = None;
                let mut launches = BTreeMap::new();
                while let Ok(job) = requests.recv() {
                    match job {
                        Job::Poll(current) => launches = current,
                        Job::Mute(change) => {
                            if change.launch.strong_count() == 0 {
                                continue;
                            }
                            change.apply(&list(), |index, mute| {
                                let _ = pactl(&[
                                    "set-sink-input-mute",
                                    &index.to_string(),
                                    if mute { "1" } else { "0" },
                                ]);
                            });
                        }
                    }
                    let mut snapshot = Snapshot::default();
                    if !launches.is_empty() {
                        snapshot.streams = list();
                        snapshot
                            .streams
                            .retain(|s| launches.contains_key(&s.input.tag));
                    }
                    let inputs = snapshot
                        .streams
                        .iter()
                        .filter(|s| !s.notification && launches[&s.input.tag])
                        .map(|s| (s.input, s.muted))
                        .collect::<BTreeMap<_, _>>();
                    if inputs.is_empty() {
                        levels = None;
                    } else if let Some(api) = &api {
                        if levels.is_none() {
                            levels = levels::Levels::connect(api);
                        }
                        if let Some(meter) = &mut levels {
                            match meter.poll(&inputs) {
                                Some(audible) => snapshot.audible = audible,
                                None => levels = None,
                            }
                        }
                    }
                    if results.send(snapshot).is_err() {
                        break;
                    }
                }
            })
            .ok()?;
        Some(Self {
            jobs: Some(jobs),
            updates,
            thread: Some(thread),
        })
    }
}

impl Drop for Worker {
    fn drop(&mut self) {
        self.jobs.take();
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

#[derive(Default)]
pub(super) struct Monitor {
    worker: Option<Worker>,
    last: Option<Instant>,
    snapshot: Snapshot,
}

impl Monitor {
    fn refresh(&mut self, launches: impl ExactSizeIterator<Item = (Uuid, bool)>) {
        if let Some(worker) = &self.worker {
            for snapshot in worker.updates.try_iter() {
                self.snapshot = snapshot;
            }
        } else if launches.len() == 0 {
            return;
        }
        if self
            .last
            .is_some_and(|t| t.elapsed() < Duration::from_millis(650))
        {
            return;
        }
        self.last = Some(Instant::now());
        if self.worker.is_none() {
            self.worker = Worker::start();
        }
        if let Some(jobs) = self.worker.as_ref().and_then(|w| w.jobs.as_ref()) {
            let _ = jobs.try_send(Job::Poll(launches.collect()));
        }
    }

    fn mute(&self, playback: &Playback, mute: bool) -> Result<(), String> {
        let streams: Vec<_> = playback
            .streams(&self.snapshot.streams)
            .filter(|s| s.muted != mute)
            .cloned()
            .collect();
        if streams.is_empty() {
            return Err(CHANGED.into());
        }
        self.worker
            .as_ref()
            .and_then(|w| w.jobs.as_ref())
            .ok_or(CHANGED)?
            .try_send(Job::Mute(Change {
                launch: Arc::downgrade(&playback.tag),
                streams,
                mute,
            }))
            .map_err(|_| BUSY.into())
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Request<'a> {
    token: &'a str,
    action: &'a str,
}

impl Desktop {
    pub(super) fn audio_sources(&mut self) -> Value {
        let mut apps = BTreeMap::new();
        for (token, client) in &self.clients {
            if !client.has_window() {
                continue;
            }
            let playback = &client.app().audio;
            // A browser may have several top-levels. Prefer a tab title
            // matching the media, then the oldest independent window.
            let matches_title = playback.player.borrow().as_ref().is_some_and(|p| {
                !p.title.is_empty()
                    && String::from_utf8_lossy(Client::label(&client.server, client.api.title))
                        .contains(&p.title)
            });
            let rank = (!matches_title, client.parent.is_some(), client.window_id);
            let entry = apps.entry(*playback.tag).or_insert((rank, token, playback));
            if rank < entry.0 {
                *entry = (rank, token, playback);
            }
        }
        self.audio.refresh(
            apps.iter()
                .map(|(tag, (_, _, playback))| (*tag, playback.player.borrow().is_none())),
        );
        let sources: Vec<_> = apps
            .into_values()
            .filter_map(|(_, token, playback)| playback.source(token, &self.audio.snapshot))
            .collect();
        json!({"sources": sources})
    }

    pub(super) fn audio_action(&mut self, argument: &str) -> Result<Value, String> {
        let Request { token, action } = serde_json::from_str(argument).map_err(|_| INVALID)?;
        let app = self
            .clients
            .get(token)
            .filter(|c| c.has_window())
            .ok_or(CHANGED)?
            .app();
        if matches!(action, "mute" | "unmute") {
            self.audio.mute(&app.audio, action == "mute")?;
        } else {
            let player = app.audio.player.borrow();
            let player = player.as_ref().ok_or(CHANGED)?;
            match action {
                "pause" if player.can_pause && player.playing => (),
                "play" if player.can_pause && !player.playing => (),
                "raise" if player.can_raise => (),
                _ => return Err(INVALID.into()),
            }
            app.portal
                .borrow_mut()
                .as_mut()
                .ok_or(CHANGED)?
                .queue(&json!({"player":player.owner,"action":action}))?;
        }
        Ok(json!({"ok":true}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(launch: &Playback, index: u32, muted: bool) -> Value {
        json!({
            "index": index, "sink": 1, "corked": false, "mute": muted,
            "properties": {
                "puffin.launch": launch.tag.simple().to_string(),
                "application.process.id": "45",
                "application.name": "Chrome",
                "media.name": "/private/path",
            }
        })
    }

    #[test]
    fn silent_desktops_and_stale_tokens_do_not_start_a_worker() {
        let mut desktop = Desktop::default();
        assert_eq!(
            desktop.command(0, "audio", -1, "").unwrap(),
            json!({"sources":[]})
        );
        for bad in [
            json!({"token":"closed","action":"mute"}),
            json!({"token":"closed","action":"raise","owner":":1.99"}),
            json!({"index":42,"action":"unmute"}),
        ] {
            assert!(
                desktop
                    .command(0, "audio_action", -1, &bad.to_string())
                    .is_err()
            );
        }
        assert!(desktop.audio.worker.is_none());
    }

    #[test]
    fn pulse_only_matches_tagged_uncorked_playback_and_hides_metadata() {
        let launch = Playback::default();
        let other = Playback::default();
        let mut command = Command::new("test");
        launch.configure(&mut command);
        let tag = format!("puffin.launch={}", launch.tag.simple());
        assert!(
            command
                .get_envs()
                .any(|(k, v)| k == "PULSE_PROP" && v.unwrap().to_string_lossy().ends_with(&tag))
        );
        let mut row = fixture(&launch, 1, false);
        row["corked"] = json!(true);
        assert!(stream(&row).is_none());
        row["corked"] = json!(false);
        row["properties"]["puffin.launch"] = Value::Null;
        assert!(stream(&row).is_none());
        let mut snapshot = Snapshot {
            streams: vec![stream(&fixture(&launch, 2, true)).unwrap()],
            ..Snapshot::default()
        };
        assert!(launch.source("app", &snapshot).is_none());
        snapshot.audible.insert(*launch.tag);
        assert!(other.source("other", &snapshot).is_none());
        assert_eq!(launch.source("app", &snapshot).unwrap()["muted"], true);
        snapshot
            .streams
            .push(stream(&fixture(&launch, 3, false)).unwrap());
        assert_eq!(
            launch.source("app", &snapshot).unwrap(),
            json!({
                "token":"app","playing":true,"muted":false,"can_mute":true,
                "can_pause":false,"can_raise":false,"title":""
            })
        );
    }

    #[test]
    fn paused_player_survives_a_released_stream_and_clears_on_disconnect() {
        let launch = Playback::default();
        launch.update(&json!({"owner":":1.3","playing":false,"can_pause":true,
            "can_raise":false,"title":"Radio"}));
        assert_eq!(
            launch.source("app", &Snapshot::default()).unwrap(),
            json!({
                "token":"app","playing":false,"muted":false,"can_mute":false,
                "can_pause":true,"can_raise":false,"title":"Radio"
            })
        );
        launch.update(&Value::Null);
        assert!(launch.source("app", &Snapshot::default()).is_none());
    }

    #[test]
    fn queued_controls_recheck_stream_identity_and_launch_lifetime() {
        let launch = Playback::default();
        let original = stream(&fixture(&launch, 5, false)).unwrap();
        let change = Change {
            launch: Arc::downgrade(&launch.tag),
            streams: vec![original.clone()],
            mute: true,
        };
        let reused = stream(&fixture(&Playback::default(), 5, false)).unwrap();
        let changed = Stream {
            input: Input {
                pid: Some(12),
                ..original.input
            },
            ..original.clone()
        };
        let mut calls = vec![];
        change.apply(&[reused, changed], |id, mute| calls.push((id, mute)));
        assert!(calls.is_empty());
        change.apply(std::slice::from_ref(&original), |id, mute| {
            calls.push((id, mute))
        });
        drop(launch);
        change.apply(&[original], |id, mute| calls.push((id, mute)));
        assert_eq!(calls, [(5, true)]);
    }
}
