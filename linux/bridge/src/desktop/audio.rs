//! One playback source per launched app, including hidden and detached windows.
//! The private portal watches MPRIS. Pulse covers apps without media controls.
use super::{Client, Desktop};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    cell::RefCell,
    collections::BTreeMap,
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
        all.iter().filter(move |s| s.tag == tag)
    }

    fn source(&self, token: &str, all: &[Stream]) -> Option<Value> {
        let mut streams = self.streams(all).peekable();
        let can_mute = streams.peek().is_some();
        let player = self.player.borrow();
        if !can_mute && player.is_none() {
            return None;
        }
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

#[derive(Clone, PartialEq, Eq, Debug)]
struct Stream {
    tag: Uuid,
    index: u32,
    pid: Option<u32>,
    muted: bool,
}

fn stream(row: &Value) -> Option<Stream> {
    if row["corked"] != false {
        return None;
    }
    Some(Stream {
        tag: Uuid::parse_str(row["properties"]["puffin.launch"].as_str()?).ok()?,
        index: row["index"].as_u64()?.try_into().ok()?,
        pid: row["properties"]["application.process.id"]
            .as_str()
            .and_then(|id| id.parse().ok()),
        muted: row["mute"].as_bool()?,
    })
}

fn pactl(args: &[&str]) -> Result<String, String> {
    crate::system::command(PACTL, args, None, Duration::from_millis(450))
}

fn list() -> Vec<Stream> {
    pactl(&["-f", "json", "list", "sink-inputs"])
        .ok()
        .and_then(|s| serde_json::from_str::<Vec<Value>>(&s).ok())
        .unwrap_or_default()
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
            if !self.launch.upgrade().is_some_and(|tag| *tag == stream.tag) {
                break;
            }
            if current.contains(stream) && stream.muted != self.mute {
                set(stream.index, self.mute);
            }
        }
    }
}

enum Job {
    Poll,
    Mute(Change),
}

struct Worker {
    jobs: Option<mpsc::SyncSender<Job>>,
    updates: mpsc::Receiver<Vec<Stream>>,
    thread: Option<JoinHandle<()>>,
}

impl Worker {
    fn start() -> Option<Self> {
        let (jobs, requests) = mpsc::sync_channel(8);
        let (results, updates) = mpsc::channel();
        let thread = thread::Builder::new()
            .name("App playback".into())
            .spawn(move || {
                while let Ok(job) = requests.recv() {
                    if let Job::Mute(change) = job {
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
                    if results.send(list()).is_err() {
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
    streams: Vec<Stream>,
}

impl Monitor {
    fn refresh(&mut self) {
        if let Some(worker) = &self.worker {
            for streams in worker.updates.try_iter() {
                self.streams = streams;
            }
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
            let _ = jobs.try_send(Job::Poll);
        }
    }

    fn mute(&self, playback: &Playback, mute: bool) -> Result<(), String> {
        let streams: Vec<_> = playback
            .streams(&self.streams)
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
        // No worker starts and no processes run without a live application.
        if !apps.is_empty() {
            self.audio.refresh();
        }
        let sources: Vec<_> = apps
            .into_values()
            .filter_map(|(_, token, playback)| playback.source(token, &self.audio.streams))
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
            "index": index, "corked": false, "mute": muted,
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
        let mut streams = vec![stream(&fixture(&launch, 2, true)).unwrap()];
        assert!(other.source("other", &streams).is_none());
        assert_eq!(launch.source("app", &streams).unwrap()["muted"], true);
        streams.push(stream(&fixture(&launch, 3, false)).unwrap());
        assert_eq!(
            launch.source("app", &streams).unwrap(),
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
            launch.source("app", &[]).unwrap(),
            json!({
                "token":"app","playing":false,"muted":false,"can_mute":false,
                "can_pause":true,"can_raise":false,"title":"Radio"
            })
        );
        launch.update(&Value::Null);
        assert!(launch.source("app", &[]).is_none());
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
            pid: Some(12),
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
