//! Session-local window bindings for virtual monitors. Nothing in a save,
//! a script argument from an app, or a URL can select a raw HWND.
mod foreground;
#[cfg(feature = "godot")]
mod gpu;
mod input;
mod isolation;
mod placement;
mod telemetry;
mod windows_app;

use crate::window_capture::{Captured, Device, Surface};
#[cfg(feature = "godot")]
use godot::prelude::*;
#[cfg(feature = "godot")]
type Output = VarArray;
#[cfg(not(feature = "godot"))]
type Output = Option<crate::window_capture::Frame>;
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    rc::Rc,
    time::{Duration, Instant},
};
use windows::Win32::{
    Foundation::HWND,
    System::Threading::GetCurrentProcessId,
    UI::WindowsAndMessaging::{IsIconic, IsWindowVisible},
};
use windows_app::Window;

const LIMIT: i64 = 10;
const UNBOUND: &str = "Choose a window for this monitor first.";
const SLOT: &str = "Choose a monitor between 1 and 10.";

#[derive(Default)]
pub(crate) struct Desktop {
    catalog: windows_app::Catalog,
    #[cfg(not(feature = "godot"))]
    library: windows_app::Library,
    launching: Option<windows_app::CalculatorLaunch>,
    staged: Option<placement::Placement>,
    input: input::Router,
    active: Option<i64>,
    feeds: BTreeMap<i64, Feed>,
    device: Option<Rc<Device>>,
    compatible: Option<String>,
    counters: Option<telemetry::Telemetry>,
    visibility: isolation::Visibility,
}

impl Desktop {
    pub(crate) fn command(
        &mut self,
        game: i64,
        cmd: &str,
        index: i64,
        argument: &str,
    ) -> Result<Value, String> {
        let game = HWND(game as *mut _);
        match cmd {
            "shutdown" => {
                self.blur();
                self.feeds.clear();
                *self = Self::default();
                return Ok(json!({}));
            }
            "blur" => {
                self.blur();
                return Ok(json!({}));
            }
            "metrics" => {
                let monitor = self
                    .counters
                    .get_or_insert_with(telemetry::Telemetry::start);
                return Ok(monitor.snapshot(self.device.as_deref()));
            }
            "end_metrics" => {
                self.counters = None;
                return Ok(json!({}));
            }
            "list" => return Ok(json!({"windows":self.catalog.list()?})),
            #[cfg(not(feature = "godot"))]
            "catalog" | "catalog_poll" => return self.library.catalog(cmd == "catalog"),
            #[cfg(not(feature = "godot"))]
            "catalog_icon" => return self.library.icon(argument),
            "launch" => {
                self.launching = None;
                self.staged = None;
                #[cfg(not(feature = "godot"))]
                self.library.cancel();
                if argument == "calculator" {
                    self.launching = Some(windows_app::CalculatorLaunch::start(game)?);
                    return Ok(json!({"started":true, "pending":true}));
                }
                #[cfg(not(feature = "godot"))]
                return self.library.launch(game, argument);
                #[cfg(feature = "godot")]
                return windows_app::launch(argument);
            }
            "launch_status" => {
                #[cfg(not(feature = "godot"))]
                if self.launching.is_none() {
                    return self.library.poll(game, &mut self.catalog);
                }
                let Some(mut launch) = self.launching.take() else {
                    return Ok(json!({"pending":false}));
                };
                match launch.poll(game, &mut self.catalog) {
                    Ok(Some((token, mut placement))) => {
                        placement.begin_action();
                        self.staged = Some(placement);
                        return Ok(json!({"pending":false, "token":token}));
                    }
                    Ok(None) => {
                        self.launching = Some(launch);
                        return Ok(json!({"pending":true}));
                    }
                    Err(error) => return Ok(json!({"pending":false, "error":error})),
                }
            }
            "cancel_launch" => {
                #[cfg(not(feature = "godot"))]
                self.library.cancel();
                self.launching = None;
                self.staged = None;
                return Ok(json!({"pending":false}));
            }
            "info" => {
                self.check_focus();
                self.visibility.update(&self.feeds, self.active, false);
                let windows: Vec<Value> = self
                    .feeds
                    .iter()
                    .map(|(id, feed)| feed.describe(*id))
                    .collect();
                return Ok(json!({"monitors":windows,"active":self.active.unwrap_or(-1)}));
            }
            _ => {}
        }
        if !(0..LIMIT).contains(&index) {
            return Err(SLOT.into());
        }
        if cmd == "release" {
            if self.active == Some(index) {
                self.blur()
            }
            self.feeds.remove(&index);
            self.visibility.update(&self.feeds, self.active, false);
            if self.feeds.is_empty() {
                self.device = None;
                self.compatible = None
            }
            return Ok(json!({}));
        }
        // SAFETY: never direct a focus transaction or placement at a game
        // handle unless it currently belongs to this process.
        if game.is_invalid() || windows_app::owner(game).0 != unsafe { GetCurrentProcessId() } {
            return Err("Couldn’t locate the game window.".into());
        }
        match cmd {
            "bind" => {
                #[cfg(not(feature = "godot"))]
                self.library.cancel();
                self.launching = None;
                let staged = self.staged.take();
                let window = self.catalog.select(argument)?;
                if self
                    .feeds
                    .iter()
                    .any(|(&id, f)| id != index && f.window.hwnd == window.hwnd && f.window.live())
                {
                    return Err(
                        "This window is already on a monitor. Choose a different window.".into(),
                    );
                }
                if self.device.is_none() {
                    #[cfg(feature = "godot")]
                    let adapter = gpu::adapter_luid();
                    #[cfg(not(feature = "godot"))]
                    let adapter = Err("Native BGRA readback".to_string());
                    self.compatible = adapter.as_ref().err().cloned();
                    self.device = Some(match Device::new(adapter.ok()) {
                        Ok(device) => device,
                        Err(reason) if self.compatible.is_none() => {
                            self.compatible = Some(reason);
                            Device::new(None)?
                        }
                        Err(reason) => return Err(reason),
                    })
                }
                // Construct the new capture before releasing the old one so
                // a refused permission or stale selection is non-destructive.
                let device = self.device.as_ref().ok_or(UNBOUND)?.clone();
                let placement = staged
                    .filter(|p| Rc::ptr_eq(&p.window, &window))
                    .unwrap_or_else(|| placement::Placement::new(game, window));
                let mut feed = Feed::new(placement, device, self.compatible.clone())?;
                let result = feed.describe(index);
                if self.active == Some(index) {
                    self.blur()
                }
                if let Some(existing) = self.feeds.get_mut(&index)
                    && Rc::ptr_eq(&existing.window, &feed.window)
                {
                    std::mem::swap(&mut existing.placement, &mut feed.placement);
                }
                feed.placement.attach();
                self.feeds.insert(index, feed);
                self.visibility.game = game;
                self.visibility.update(&self.feeds, Some(index), true);
                Ok(result)
            }
            "focus" => {
                let feed = self.feeds.get(&index).ok_or(UNBOUND)?;
                if !feed.ready() {
                    return Err("Wait for a live image before using the window.".into());
                }
                let target = feed.window.clone();
                self.blur();
                self.input.focus(game, target)?;
                self.active = Some(index);
                if let Some(feed) = self.feeds.get_mut(&index) {
                    feed.placement.attach();
                }
                self.visibility.update(&self.feeds, Some(index), true);
                Ok(json!({"active":index}))
            }
            "resize" => {
                let feed = self.feeds.get_mut(&index).ok_or(UNBOUND)?;
                if matches!(feed.state, "closed" | "error") {
                    return Err(UNBOUND.into());
                }
                let result = feed.placement.resize(argument)?;
                feed.pending = None;
                feed.next_check = Instant::now();
                Ok(result)
            }
            "desktop" => {
                self.blur();
                let feed = self.feeds.get_mut(&index).ok_or(UNBOUND)?;
                feed.window.show_on_desktop(game)?;
                feed.placement.restore();
                Ok(json!({}))
            }
            _ => Err("Unknown monitor action.".into()),
        }
    }
    fn blur(&mut self) {
        self.input.blur();
        self.active = None
    }
    fn check_focus(&mut self) {
        if let Some(id) = self.active
            && (!self.input.active() || !self.feeds.get(&id).is_some_and(|f| f.ready()))
        {
            self.blur();
        }
    }
    fn dispatch(
        &mut self,
        id: i64,
        action: bool,
        send: impl FnOnce(&mut input::Router) -> bool,
    ) -> bool {
        self.check_focus();
        if self.active != Some(id) {
            return false;
        }
        let Some(feed) = self.feeds.get_mut(&id) else {
            return false;
        };
        if action {
            feed.placement.begin_action();
        }
        let sent = send(&mut self.input);
        if action {
            feed.placement.tick();
        }
        sent
    }
    pub(crate) fn pointer(&mut self, id: i64, action: i32, x: i32, y: i32, buttons: i32) -> bool {
        self.dispatch(id, action != 0, |input| {
            input.pointer(action, x, y, buttons)
        })
    }
    pub(crate) fn key(
        &mut self,
        id: i64,
        virtual_key: i32,
        unicode: i32,
        down: bool,
        modifiers: i32,
        echo: bool,
    ) -> bool {
        self.dispatch(id, down, |input| {
            input.key(virtual_key, unicode, down, modifiers, echo)
        })
    }
    pub(crate) fn text(&mut self, id: i64, text: &str) -> bool {
        self.dispatch(id, true, |input| input.text(text))
    }

    pub(crate) fn frame(&mut self, index: i64) -> Output {
        let Some(feed) = self.feeds.get_mut(&index) else {
            return Output::default();
        };
        if feed.error.is_some() || feed.state == "closed" {
            return Output::default();
        }
        feed.placement.tick();
        match feed.advance() {
            Ok(Some(result)) => result,
            Ok(None) => Output::default(),
            Err(reason) => {
                feed.error = Some(reason);
                feed.finish("error");
                Output::default()
            }
        }
    }
}
impl Drop for Desktop {
    fn drop(&mut self) {
        self.blur();
    }
}

struct Feed {
    window: Rc<Window>,
    placement: placement::Placement,
    pending: Option<Captured>,
    #[cfg(feature = "godot")]
    gpu: Option<gpu::Surface>,
    surface: Option<Surface>,
    device: Rc<Device>,
    chrome: bool,
    compatible: Option<String>,
    frames: u64,
    error: Option<String>,
    state: &'static str,
    width: i32,
    height: i32,
    next_check: Instant,
    waiting_since: Option<Instant>,
    missed: u64,
    bytes: u64,
    paused_frames: u64,
    recovered: bool,
    last_frame: Option<Instant>,
}

impl Feed {
    fn new(
        placement: placement::Placement,
        device: Rc<Device>,
        compatible: Option<String>,
    ) -> Result<Self, String> {
        let now = Instant::now();
        let window = placement.window.clone();
        let (width, height) = window.client_size();
        let mut feed = Self {
            chrome: windows_app::class_name(window.hwnd).starts_with("Chrome_WidgetWin_"),
            window,
            placement,
            device,
            surface: None,
            frames: 0,
            pending: None,
            #[cfg(feature = "godot")]
            gpu: compatible.is_none().then(gpu::Surface::default),
            compatible,
            error: None,
            width,
            height,
            state: "starting",
            next_check: now,
            waiting_since: Some(now),
            missed: 0,
            bytes: 0,
            paused_frames: 0,
            recovered: false,
            last_frame: None,
        };
        feed.check(now)?;
        Ok(feed)
    }

    fn ready(&self) -> bool {
        self.state=="live" && self.window.client_size()==(self.width,self.height)
            // SAFETY: visibility queries apply only to this validated HWND.
            && unsafe{!IsIconic(self.window.hwnd).as_bool()&&IsWindowVisible(self.window.hwnd).as_bool()}
    }

    fn describe(&self, id: i64) -> Value {
        let mut value = self.window.info();
        if value.is_null() {
            value = json!({"title":"Closed window","exe":self.window.exe})
        }
        #[cfg(feature = "godot")]
        let backpressure = self.gpu.as_ref().map_or(0, gpu::Surface::dropped);
        #[cfg(not(feature = "godot"))]
        let backpressure = 0;
        value["id"] = json!(id);
        value["width"] = json!(self.width);
        value["height"] = json!(self.height);
        value["frames"] = json!(self.frames);
        value["state"] = json!(self.state);
        value["age_ms"] = json!(self.last_frame.map(|t| t.elapsed().as_millis()));
        value["received"] = json!(self.surface.as_ref().map_or(0, |s| s.received));
        value["dropped"] = json!(self.missed + self.surface.as_ref().map_or(0, |s| s.dropped));
        value["busy"] = json!(backpressure);
        value["paused_frames"] = json!(self.paused_frames);
        value["bytes"] = json!(self.bytes);
        value["offscreen"] = json!(isolation::offscreen(&self.window));
        value["path"] = json!(if self.compatible.is_none() {
            "GPU"
        } else {
            "CPU"
        });
        if let Some(note) = &self.compatible {
            value["fallback"] = json!(note)
        }
        if let Some(note) = &self.error {
            value["error"] = json!(note)
        }
        value
    }

    fn finish(&mut self, state: &'static str) {
        self.placement.restore();
        self.state = state;
        self.pending = None;
        #[cfg(feature = "godot")]
        {
            self.gpu = None;
        }
        self.surface = None;
    }
    fn check(&mut self, now: Instant) -> Result<(), String> {
        self.next_check = now + Duration::from_millis(155);
        if !self.window.live() {
            self.finish("closed");
            return Ok(());
        }
        let hwnd = self.window.hwnd;
        // SAFETY: these are only state queries on the selected window.
        let (minimized, visible) =
            unsafe { (IsIconic(hwnd).as_bool(), IsWindowVisible(hwnd).as_bool()) };
        if minimized || !visible || windows_app::cloaked(hwnd) {
            self.state = if minimized { "minimized" } else { "paused" };
            self.pending = None;
            self.waiting_since = None;
            return Ok(());
        }
        let (w, h) = self.window.client_size();
        if w <= 0 || h <= 0 {
            self.state = "paused";
            return Ok(());
        }
        let resume = matches!(self.state, "paused" | "minimized");
        if self.surface.is_none() {
            self.surface = Some(Surface::with_device(hwnd, self.device.clone())?);
        } else if resume && let Some(surface) = &mut self.surface {
            surface.refresh()?;
        }
        if self.frames == 0 || resume || (w, h) != (self.width, self.height) {
            self.state = "starting";
            let start = *self.waiting_since.get_or_insert(now);
            if now.duration_since(start) > Duration::from_secs(2) && !self.recovered {
                self.recovered = true;
                if let Some(surface) = &mut self.surface {
                    surface.refresh()?;
                }
            }
            if now.duration_since(start) > Duration::from_secs(9) {
                return Err("No live picture from this window. Restore it in Windows or choose a different one.".into());
            }
        }
        Ok(())
    }

    fn advance(&mut self) -> Result<Option<Output>, String> {
        let start = Instant::now();
        if start >= self.next_check {
            self.check(start)?;
        }
        let Some(source) = &mut self.surface else {
            return Ok(None);
        };
        if matches!(self.state, "paused" | "minimized") {
            // Observe actual WGC delivery but never treat a stale minimized
            // frame as live. A restore explicitly requests a fresh surface.
            if start + Duration::from_millis(150) >= self.next_check {
                let before = source.received;
                let _ = source.receive();
                self.paused_frames += source.received - before;
            }
            return Ok(None);
        }
        #[cfg(not(feature = "godot"))]
        let (w, h, frame) = {
            let Some(frame) = source.poll()? else {
                return Ok(None);
            };
            (frame.width, frame.height, frame)
        };
        #[cfg(feature = "godot")]
        let (w, h, stamp, payload) = if let Some(gpu) = &mut self.gpu {
            if let Some(frame) = source.receive()?
                && self.pending.replace(frame).is_some()
            {
                self.missed += 1;
            }
            let Some(frame) = self.pending.as_ref() else {
                return Ok(None);
            };
            let region = frame.region;
            let result = gpu.present(
                &self.device.gpu,
                &self.device.context,
                &frame.texture,
                region,
            );
            match result {
                Ok(true) => {
                    let stamp = frame.qpc;
                    self.pending = None;
                    (
                        (region.right - region.left) as i32,
                        (region.bottom - region.top) as i32,
                        stamp,
                        gpu.texture(),
                    )
                }
                Ok(false) => return Ok(None),
                Err(reason) => {
                    // Keep the authorized frame even if the native import
                    // failed on an idle window. Stage *that* frame once.
                    self.compatible = Some(reason);
                    source.stage(frame)?;
                    self.gpu = None;
                    self.pending = None;
                    return Ok(None);
                }
            }
        } else {
            let Some(frame) = source.poll()? else {
                return Ok(None);
            };
            let mut pixels = PackedByteArray::from(frame.bgra.as_slice());
            rgba(pixels.as_mut_slice());
            (frame.width, frame.height, frame.qpc, pixels.to_variant())
        };
        self.frames += 1;
        self.width = w;
        self.height = h;
        self.bytes += w as u64 * h as u64 * 4;
        self.state = "live";
        self.last_frame = Some(Instant::now());
        self.waiting_since = None;
        self.recovered = false;
        #[cfg(not(feature = "godot"))]
        return Ok(Some(Some(frame)));
        #[cfg(feature = "godot")]
        let age = telemetry::age_us(stamp);
        #[cfg(feature = "godot")]
        Ok(Some(varray![
            Vector2i::new(w, h),
            &payload,
            self.frames as i64,
            age,
            start.elapsed().as_micros() as i64
        ]))
    }
}

#[cfg(any(feature = "godot", test))]
fn rgba(pixels: &mut [u8]) {
    // The compatibility path only. Copy straight to Godot's PackedByteArray.
    for pixel in pixels.as_chunks_mut::<4>().0 {
        pixel.swap(0, 2);
        pixel[3] = 255;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn color_order_is_consistent_with_spatial_material() {
        let mut values = [0, 20, 240, 0, 99, 100, 101, 255];
        rgba(&mut values);
        assert_eq!(values, [240, 20, 0, 255, 101, 100, 99, 255]);
    }
    #[test]
    fn stale_bindings_are_never_input_destinations() {
        let mut desk = Desktop::default();
        assert!(desk.command(0, "bind", 0, "12345").is_err());
        assert!(desk.command(0, "release", LIMIT, "").is_err());
        assert!(desk.command(0, "release", -1, "").is_err());
        assert!(desk.command(0, "resize", 0, "960x640").is_err());
        for command in ["launch_status", "cancel_launch", "launch_status"] {
            assert_eq!(
                desk.command(0, command, -1, "").unwrap(),
                json!({"pending":false})
            );
        }
        assert!(!desk.pointer(0, 1, 1, 1, 1));
        assert!(!desk.key(0, 65, 65, true, 0, false));
        assert!(desk.command(0, "shutdown", 0, "").is_ok());
    }
}
