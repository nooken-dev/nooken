//! Windows builds of the optional WSL development renderer. The renderer
//! owns the scene and input. The real IslandBridge and applications live
//! inside the distro. No network listener or global desktop capture.
#[path = "../../../bridge/src/game_config.rs"]
mod game_config;
#[allow(dead_code)] // both halves share their packet types
mod wire;
use godot::global::{bytes_to_var, var_to_bytes};
use godot::prelude::*;
// The host process owns the Godot workspace and registers its window classes.
use landside_window_manager as _;
use std::{
    collections::HashMap,
    env, io,
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex, mpsc},
    thread,
    time::{Duration, Instant},
};
use wire::{Frame, Surfaces, frame_request, read_message, write_message};

struct Extension;
// SAFETY: only the main thread touches Godot values. Both pipe readers
// and the stdin writer exchange owned byte arrays with that thread.
#[gdextension]
unsafe impl ExtensionLibrary for Extension {}

struct Connection {
    child: Child,
    tx: Option<mpsc::Sender<Vec<u8>>>,
    workers: Vec<thread::JoinHandle<()>>,
    rx: mpsc::Receiver<Vec<u8>>,
    surfaces: Arc<Mutex<Surfaces>>,
    bindings: HashMap<i64, Binding>,
}

#[derive(Default)]
struct Binding {
    epoch: u64,
    pending: bool,
}
fn setting(key: &str) -> io::Result<String> {
    env::var(key)
        .ok()
        .filter(|s| !s.is_empty())
        .ok_or_else(|| io::Error::other("Launch via scripts/launch/linux.sh --high-refresh"))
}

impl Connection {
    fn start() -> io::Result<Self> {
        let wsl = std::path::PathBuf::from(setting("SystemRoot")?)
            .join("System32")
            .join("wsl.exe");
        let mut command = Command::new(wsl);
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x08000000); // CREATE_NO_WINDOW
        }
        let mut child = command
            .args([
                "-d",
                &setting("PUFFIN_DISTRO")?,
                "-u",
                &setting("PUFFIN_USER")?,
                "--cd",
                "/",
                "--exec",
                "/bin/bash",
                &setting("PUFFIN_BACKEND")?,
                &setting("PUFFIN_SESSION")?,
                &setting("PUFFIN_APP_HZ")?,
            ])
            .env("WSL_UTF8", "1")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()?;
        let mut input = child.stdin.take().unwrap();
        let mut replies = child.stdout.take().unwrap();
        let mut pixels = child.stderr.take().unwrap();
        let (tx, outgoing) = mpsc::channel::<Vec<u8>>();
        let (incoming, rx) = mpsc::sync_channel(1);
        let surfaces = Arc::new(Mutex::new(Surfaces::default()));
        let mut session = Self {
            child,
            tx: Some(tx),
            rx,
            workers: Vec::with_capacity(3),
            surfaces: Arc::clone(&surfaces),
            bindings: HashMap::new(),
        };
        session.workers.push(
            thread::Builder::new()
                .name("Puffin commands".into())
                .spawn(move || {
                    while let Ok(data) = outgoing.recv() {
                        if write_message(&mut input, &data).is_err() {
                            break;
                        }
                    }
                })?,
        );
        session
            .workers
            .push(
                thread::Builder::new()
                    .name("Puffin replies".into())
                    .spawn(move || {
                        while let Ok(message) = read_message(&mut replies) {
                            if incoming.try_send(message).is_err() {
                                break;
                            }
                        }
                    })?,
            );
        let latest = surfaces;
        session.workers.push(
            thread::Builder::new()
                .name("Puffin surfaces".into())
                .spawn(move || {
                    while let Ok(frame) = Frame::read(&mut pixels) {
                        latest.lock().unwrap().push(frame);
                    }
                })?,
        );
        Ok(session)
    }

    fn call(&mut self, name: &str, args: VarArray) -> Option<Variant> {
        let packet = varray![name, &args];
        self.tx
            .as_ref()?
            .send(var_to_bytes(&packet.to_variant()).as_slice().to_vec())
            .ok()?;
        let limit = if name == "configure" { 20 } else { 5 };
        let bytes = self.rx.recv_timeout(Duration::from_secs(limit)).ok()?;
        Some(bytes_to_var(&PackedByteArray::from(bytes.as_slice())))
    }

    fn reset(&mut self, slot: i64) {
        let binding = self.bindings.entry(slot).or_default();
        binding.epoch = binding.epoch.wrapping_add(1);
        binding.pending = false;
        self.surfaces.lock().unwrap().bind(slot, binding.epoch);
    }

    fn frame(&mut self, slot: i64) -> Option<Frame> {
        let mut surfaces = self.surfaces.lock().unwrap();
        let binding = self.bindings.entry(slot).or_insert_with(|| {
            surfaces.bind(slot, 0);
            Binding::default()
        });
        let data = surfaces.take(slot);
        drop(surfaces);
        // One pull outstanding per binding. A busy pipe cannot build up a
        // queue of old app frames, even if a client repaints continuously.
        if !binding.pending || data.is_some() {
            binding.pending = self
                .tx
                .as_ref()?
                .send(frame_request(slot, binding.epoch))
                .is_ok();
        }
        data
    }
}

impl Drop for Connection {
    fn drop(&mut self) {
        // The engine can unload this DLL immediately after the last reference
        // is released. No worker may return into it after that point. End the
        // command stream first so Linux can close its clients and save lock.
        drop(self.tx.take());
        let until = Instant::now() + Duration::from_secs(3);
        while matches!(self.child.try_wait(), Ok(None)) {
            if Instant::now() >= until {
                // Only our private wsl.exe relay. Never target a desktop app.
                let _ = self.child.kill();
                break;
            }
            thread::sleep(Duration::from_millis(5));
        }
        let _ = self.child.wait();
        for worker in self.workers.drain(..) {
            let _ = worker.join();
        }
    }
}

#[derive(GodotClass)]
#[class(base=RefCounted,init)]
struct PuffinLink {
    base: Base<RefCounted>,
    channel: Option<Connection>,
    lost: bool,
}

#[godot_api]
impl PuffinLink {
    #[func]
    fn exchange(&mut self, name: GString, args: VarArray) -> Variant {
        let method = name.to_string();
        if self.lost || !wire::allowed(&method, self.channel.is_some()) {
            return Variant::nil();
        }
        if self.channel.is_none() {
            match Connection::start() {
                Ok(connection) => self.channel = Some(connection),
                Err(err) => {
                    godot_error!("Could not start the Landside Linux backend: {err}");
                    self.lost = true;
                    return Variant::nil();
                }
            }
        }
        if let Some(value) = self.channel.as_mut().unwrap().call(&method, args) {
            return value;
        }
        self.channel = None;
        self.lost = true;
        godot_error!("The Landside Linux backend stopped responding during {method}.");
        Variant::nil()
    }

    #[func]
    fn reset_slot(&mut self, slot: i64) {
        if let Some(channel) = &mut self.channel {
            channel.reset(slot);
        }
    }

    #[func]
    fn surface(&mut self, slot: i64) -> VarArray {
        let Some(frame) = self.channel.as_mut().and_then(|c| c.frame(slot)) else {
            return VarArray::default();
        };
        let started = Instant::now();
        let payload = PackedByteArray::from(frame.pixels.as_slice());
        varray![
            Vector2i::new(frame.width as i32, frame.height as i32),
            &payload,
            frame.sequence as i64,
            -2_000_000i64,
            frame.micros as i64 + started.elapsed().as_micros() as i64
        ]
    }
}
