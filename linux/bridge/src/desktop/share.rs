//! A single user-authorized game view or compositor window. Only the chosen
//! source can write pixels. Socket I/O and scaling stay off the game thread.
use super::{Client, Desktop, pixels, windows::Application};
use serde_json::{Value, json};
use std::collections::BTreeMap;
use std::io::{self, Read, Write};
use std::os::unix::{fs::DirBuilderExt, net::UnixListener};
use std::path::PathBuf;
use std::rc::{Rc, Weak};
use std::sync::mpsc::{Receiver, SyncSender, TryRecvError, sync_channel};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};
use uuid::Uuid;

const INVALID: &str = "Choose a current window or the game screen.";
const STOPPED: &str = "This share has ended.";
const START_FAILED: &str = "Couldn't start screen sharing.";

struct Socket(PathBuf);
impl Drop for Socket {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(self.0.join("stream"));
        let _ = std::fs::remove_dir(&self.0);
    }
}

#[derive(Default)]
struct Frame {
    width: u32,
    height: u32,
    data: Vec<u8>,
}

impl Frame {
    fn send(&self, out: &mut impl Write, (width, height): (u32, u32)) -> io::Result<()> {
        if (self.width, self.height) == (width, height) {
            return out.write_all(&self.data);
        }
        // A window can be resized mid-call. Keep the negotiated stream size
        // fixed, letterboxing the source rather than stretching or cropping it.
        let scale = (width as f64 / self.width as f64).min(height as f64 / self.height as f64);
        let w = ((self.width as f64 * scale).round() as u32).clamp(1, width);
        let h = ((self.height as f64 * scale).round() as u32).clamp(1, height);
        let image = image::ImageBuffer::<image::Rgba<u8>, _>::from_raw(
            self.width,
            self.height,
            &self.data[..],
        )
        .unwrap();
        let scaled = image::imageops::resize(&image, w, h, image::imageops::FilterType::Nearest);
        if (w, h) == (width, height) {
            return out.write_all(scaled.as_raw());
        }
        let mut padded = image::RgbaImage::from_pixel(width, height, image::Rgba([0, 0, 0, 255]));
        image::imageops::replace(
            &mut padded,
            &scaled,
            ((width - w) / 2).into(),
            ((height - h) / 2).into(),
        );
        out.write_all(padded.as_raw())
    }
}

fn serve(
    dir: Socket,
    listener: UnixListener,
    secret: String,
    size: (u32, u32),
    ready: SyncSender<Frame>,
    frames: Receiver<Frame>,
) -> io::Result<()> {
    let until = Instant::now() + Duration::from_secs(10);
    let mut stream = loop {
        match listener.accept() {
            Ok((client, _)) => break client,
            Err(e) if e.kind() == io::ErrorKind::WouldBlock && Instant::now() < until => {
                if !matches!(frames.try_recv(), Err(TryRecvError::Empty)) {
                    return Ok(());
                }
                thread::sleep(Duration::from_millis(10));
            }
            Err(e) => return Err(e),
        }
    };
    drop(listener);
    drop(dir);
    stream.set_read_timeout(Some(Duration::from_secs(1)))?;
    let mut proof = [0; 32];
    stream.read_exact(&mut proof)?;
    if proof != secret.as_bytes() {
        return Ok(());
    }
    stream.set_write_timeout(Some(Duration::from_secs(2)))?;
    let mut buffer = Frame::default();
    while ready.send(buffer).is_ok() {
        let Ok(frame) = frames.recv() else { break };
        frame.send(&mut stream, size)?;
        buffer = frame;
    }
    Ok(())
}

// Remember which toplevel occupied each slot when the chooser opened. A
// persistent app can replace a window without closing the underlying display.
pub(super) type Mappings = BTreeMap<String, u64>;

impl Client {
    fn generation(&self) -> Option<u64> {
        let generation = self.api.generation?;
        if !self.has_window() {
            return None;
        }
        // SAFETY: the client owns this display until after the query.
        let id = unsafe { generation(self.server) };
        (id != 0).then_some(id)
    }
}

pub(super) struct Share {
    pub(super) application: Weak<Application>,
    pub(super) id: u64,
    pub(super) source: String,
    slot: i64,
    token: String,
    ready: Receiver<Frame>,
    available: Option<Frame>,
    mappings: Mappings,
    frames: SyncSender<Frame>,
    worker: JoinHandle<()>,
    next: Instant,
    serial: Option<u64>,
    size: (u32, u32),
    finished_at: Option<Instant>,
}

// Chrome tears down its preview and starts capture on another portal
// session. Only honor the portal's one-use, sender-verified restore token.
pub(super) struct Handoff {
    pub(super) application: Weak<Application>,
    pub(super) id: u64,
    pub(super) slot: i64,
    pub(super) token: String,
    pub(super) expires: Instant,
    pub(super) selection: Value,
    pub(super) mappings: Mappings,
}

impl Share {
    pub(super) fn handoff(&self) -> Handoff {
        let kind = if self.source.is_empty() { 1 } else { 2 };
        Handoff {
            application: self.application.clone(),
            id: self.id,
            slot: self.slot,
            token: self.token.clone(),
            expires: Instant::now() + Duration::from_secs(2),
            mappings: self.mappings.clone(),
            selection: json!({"source_type":kind,"source":self.source,"width":self.size.0,
                             "height":self.size.1,"status":"ok"}),
        }
    }

    pub(super) fn cancelled(&self) -> Value {
        json!({"mode":"screencast","id":self.id,"token":self.token,"slot":self.slot,"cancelled":true})
    }

    fn stop(self) -> Value {
        if let Some(app) = self.application.upgrade()
            && let Some(pipe) = app.portal.borrow_mut().as_mut()
        {
            let _ = pipe.queue(&json!({"id":self.id,"status":"cancelled"}));
        }
        self.cancelled()
    }

    fn ready(&mut self) -> bool {
        if self.available.is_none() {
            self.available = self.ready.try_recv().ok();
        }
        self.available.is_some()
    }

    fn submit(&mut self, width: i32, height: i32, bytes: &[u8], bgra: bool) -> bool {
        if !valid_size(width, height) || bytes.len() != (width * height * 4) as usize {
            return false;
        }
        // One recyclable buffer. Slow consumers simply skip a frame.
        let Some(mut frame) = self.available.take() else {
            return false;
        };
        frame.width = width as u32;
        frame.height = height as u32;
        frame.data.resize(bytes.len(), 0);
        if bgra {
            pixels::swizzle(bytes, &mut frame.data);
        } else {
            frame.data.copy_from_slice(bytes);
        }
        self.frames.try_send(frame).is_ok()
    }

    fn window(&mut self, client: &Client) {
        if Instant::now() < self.next {
            return;
        }
        self.next = Instant::now() + Duration::from_secs_f64(1.0 / 24.0);
        if !self.ready() {
            return;
        }
        let (mut w, mut h, mut serial) = (0, 0, 0);
        // SAFETY: pb_frame lends the selected window's packed pixels until
        // the next dispatch. Copy synchronously without advancing the game's
        // damage counters or requesting any other window's framebuffer.
        unsafe {
            let p = (client.api.frame)(client.server, &mut w, &mut h, &mut serial);
            if !p.is_null() && valid_size(w, h) && self.serial != Some(serial) {
                let data = std::slice::from_raw_parts(p, (w * h * 4) as usize);
                if self.submit(w, h, data, client.api.bgra) {
                    self.serial = Some(serial);
                }
            }
        }
    }
}

fn valid_size(w: i32, h: i32) -> bool {
    (1..=8192).contains(&w) && (1..=8192).contains(&h) && w * h <= 8192 * 4320
}

fn dimension(value: &Value, limit: u32) -> Result<u32, String> {
    let v = value.as_f64().ok_or(INVALID)?;
    if !(2.0..=limit as f64).contains(&v) || v % 2.0 != 0.0 {
        return Err(INVALID.into());
    }
    Ok(v as u32)
}

impl Desktop {
    pub(super) fn share_mappings(&self) -> Mappings {
        self.clients
            .iter()
            .filter_map(|(k, c)| Some((k.clone(), c.generation()?)))
            .collect()
    }

    fn share_source(&self, token: &str, mappings: &Mappings) -> Option<&Client> {
        let generation = *mappings.get(token)?;
        self.clients.get(token).filter(|c| {
            c.generation() == Some(generation)
                && !c.suspended
                && self.slots.values().any(|key| key == token)
        })
    }

    pub(super) fn start_share(
        &self,
        slot: i64,
        token: &str,
        id: u64,
        types: u64,
        value: &Value,
        mappings: &Mappings,
    ) -> Result<(Share, Value), String> {
        let source = value["source"].as_str().ok_or(INVALID)?;
        let kind = match value["source_type"].as_f64() {
            Some(1.0) if source.is_empty() => 1u64,
            Some(2.0) if source != token && self.share_source(source, mappings).is_some() => 2u64,
            _ => return Err(INVALID.into()),
        };
        if self.share.is_some()
            || value["status"] != "ok"
            || kind & types == 0
            || self.share_source(token, mappings).is_none()
        {
            return Err(INVALID.into());
        }
        let size = (
            dimension(&value["width"], 1920)?,
            dimension(&value["height"], 1080)?,
        );
        let path = PathBuf::from("/tmp").join(format!("puffin-{}", Uuid::new_v4().simple()));
        std::fs::DirBuilder::new()
            .mode(0o700)
            .create(&path)
            .map_err(|_| START_FAILED)?;
        let dir = Socket(path);
        let socket = dir.0.join("stream");
        let listener = UnixListener::bind(&socket).map_err(|_| START_FAILED)?;
        listener.set_nonblocking(true).map_err(|_| START_FAILED)?;
        let secret = Uuid::new_v4().simple().to_string();
        let message = json!({"status":"ok","source_type":kind,"width":size.0,"height":size.1,
                             "socket":socket,"secret":secret});
        let (recycle, ready) = sync_channel(1);
        let (frames, rx) = sync_channel(1);
        let worker = thread::Builder::new()
            .name("puffin-share".into())
            .spawn(move || {
                let _ = serve(dir, listener, secret, size, recycle, rx);
            })
            .map_err(|_| START_FAILED)?;
        Ok((
            Share {
                application: Rc::downgrade(self.clients[token].app()),
                slot,
                token: token.to_owned(),
                id,
                source: source.to_owned(),
                ready,
                available: None,
                mappings: mappings.clone(),
                frames,
                worker,
                next: Instant::now(),
                serial: None,
                size,
                finished_at: None,
            },
            message,
        ))
    }

    pub(super) fn tick_share(&mut self) -> Option<Value> {
        let mut share = self.share.take()?;
        // Session.Close can race the stream's EOF by a frame. Give the
        // private portal a chance to report the close/handoff first.
        if (share.worker.is_finished()
            && share.finished_at.get_or_insert_with(Instant::now).elapsed()
                > Duration::from_millis(500))
            || !self.clients.get(&share.token).is_some_and(|c| {
                c.generation()
                    .is_some_and(|n| share.mappings.get(&share.token) == Some(&n))
                    && c.app().portal.borrow().is_some()
            })
        {
            return Some(share.stop());
        }
        if !share.source.is_empty() {
            let Some(client) = self.share_source(&share.source, &share.mappings) else {
                return Some(share.stop());
            };
            share.window(client);
        }
        self.share = Some(share);
        None
    }

    pub(super) fn share_stop(&mut self, slot: i64, argument: &str) -> Result<Value, String> {
        let value: Value = serde_json::from_str(argument).map_err(|_| STOPPED)?;
        let s = self.share.as_ref().ok_or(STOPPED)?;
        if slot != s.slot || value["token"] != s.token || value["id"].as_f64() != Some(s.id as f64)
        {
            return Err(STOPPED.into());
        }
        self.share.take().unwrap().stop();
        Ok(json!({"sent":true}))
    }

    #[cfg(feature = "godot")]
    pub(crate) fn share_ready(&mut self, token: &str, id: i64) -> bool {
        self.share.as_mut().is_some_and(|s| {
            s.source.is_empty() && token == s.token && id as u64 == s.id && s.ready()
        })
    }

    #[cfg(feature = "godot")]
    pub(crate) fn share_frame(
        &mut self,
        token: &str,
        id: i64,
        w: i32,
        h: i32,
        data: &[u8],
    ) -> bool {
        let Some(s) = self.share.as_mut() else {
            return false;
        };
        if !s.source.is_empty()
            || token != s.token
            || id as u64 != s.id
            || !valid_size(w, h)
            || data.len() != (w * h * 4) as usize
        {
            return false;
        }
        s.submit(w, h, data, false);
        true
    }
}
