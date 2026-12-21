//! A virtual monitor's window capture, frame delivery, and host-visible status.

use super::{Output, Window, isolation, placement, windows_app};
#[cfg(feature = "godot")]
use super::{gpu, telemetry};
use crate::window_capture::{Captured, Device, Surface};
#[cfg(feature = "godot")]
use godot::prelude::{PackedByteArray, ToGodot, Vector2i, varray};
use serde_json::{Value, json};

use std::{
    rc::Rc,
    time::{Duration, Instant},
};

use windows::Win32::UI::WindowsAndMessaging::{IsIconic, IsWindowVisible};

/// The state of a monitor's capture and its last frame.
enum FeedState {
    /// Capture is waiting for a fresh frame.
    Starting,
    /// A frame has arrived for the current size.
    Live,
    /// A hidden, cloaked, or zero-sized source cannot deliver a usable frame.
    Paused,
    /// A minimized source needs to be restored before delivering frames.
    Minimized,
    /// The capture has ended and released its resources.
    Finished(FinishReason),
}

impl FeedState {
    /// Tells frame delivery to wait for a visible source with a usable size.
    fn is_suspended(&self) -> bool {
        matches!(self, Self::Paused | Self::Minimized)
    }

    /// Writes the state and any capture failure to the host's monitor information.
    fn write_status(&self, description: &mut Value) {
        let state = match self {
            Self::Starting => "starting",
            Self::Live => "live",
            Self::Paused => "paused",
            Self::Minimized => "minimized",
            Self::Finished(FinishReason::Closed) => "closed",

            Self::Finished(FinishReason::Error(error)) => {

                description["error"] = json!(error);
                "error"

            }
        };

        description["state"] = json!(state);
    }
}

/// A reason to stop capture and restore the source window.
enum FinishReason {
    /// The source window no longer exists.
    Closed,
    /// Capture failed and the host needs the error message.
    Error(String),
}

/// A captured window and its presentation resources for one monitor.
pub(super) struct Feed {
    /// The window authorized by the desktop catalog.
    pub(super) window: Rc<Window>,
    /// Placement to restore when the window is released.
    pub(super) placement: placement::Placement,
    /// Whether Chromium visibility handling applies to this source.
    pub(super) chrome: bool,
    /// The last frame pending submission to the native texture.
    pending: Option<Captured>,
    /// Native texture shared with the Godot renderer.
    #[cfg(feature = "godot")]
    gpu: Option<gpu::Surface>,
    /// Active Windows capture surface.
    surface: Option<Surface>,
    /// Device shared by desktop captures.
    device: Rc<Device>,
    /// Reason that the compatibility path is in use.
    compatible: Option<String>,
    /// Frames delivered to the frontend.
    frames: u64,
    /// Current capture progress or why capture stopped.
    state: FeedState,
    /// Horizontal pixel count of the current frame.
    width: i32,
    /// Vertical pixel count of the current frame.
    height: i32,
    /// When to check the source's native visibility and size again.
    next_check: Instant,
    /// When waiting for a fresh frame began.
    waiting_since: Option<Instant>,
    /// Frames superseded before rendering.
    missed: u64,
    /// Bytes delivered to the frontend.
    bytes: u64,
    /// Frames received while capture was suspended.
    paused_frames: u64,
    /// Whether the current wait has already refreshed the capture surface.
    recovered: bool,
    /// When the last frame was successfully delivered.
    last_frame: Option<Instant>,
}

impl Feed {
    /// Error returned when a command requires a usable monitor binding.
    pub(super) const UNBOUND: &str = "Choose a window for this monitor first.";

    /// Initializes capture for the authorized window and checks its initial visibility.
    ///
    /// # Errors
    ///
    /// Returns a failure if Windows cannot create or refresh the capture surface.
    pub(super) fn new(placement: placement::Placement, device: Rc<Device>, compatible: Option<String>) -> Result<Self, String> {
        let now = Instant::now();
        let window = Rc::clone(&placement.window);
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
            width,
            height,
            state: FeedState::Starting,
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

    /// Checks whether the visible source has a frame matching its current size and can receive input.
    pub(super) fn ready(&self) -> bool {
        matches!(self.state, FeedState::Live) && self.window.client_size() == (self.width, self.height)
            // SAFETY: Visibility queries apply only to this validated window handle.
            && unsafe { !IsIconic(self.window.hwnd).as_bool() && IsWindowVisible(self.window.hwnd).as_bool() }
    }

    /// Reports whether the capture ended or failed and can no longer supply frames.
    pub(super) fn is_terminal(&self) -> bool {
        matches!(self.state, FeedState::Finished(_))
    }

    /// Resizes a usable source and requests a fresh frame.
    ///
    /// # Errors
    ///
    /// Returns an error if capture has ended or native placement rejects the resize.
    pub(super) fn resize(&mut self, geometry: &str) -> Result<Value, String> {
        if self.is_terminal() {
            return Err(Self::UNBOUND.into());
        }

        let response = self.placement.resize(geometry)?;

        self.pending = None;
        self.next_check = Instant::now();
        Ok(response)
    }

    /// Collects current source metadata and capture counters for the host.
    pub(super) fn describe(&self, index: i64) -> Value {
        let mut description = self.window.info();

        if description.is_null() {
            description = json!({"title": "Closed window", "exe": self.window.exe});
        }

        #[cfg(feature = "godot")]
        let backpressure = self.gpu.as_ref().map_or(0, gpu::Surface::dropped);
        #[cfg(not(feature = "godot"))]
        let backpressure = 0;

        description["id"] = json!(index);
        description["width"] = json!(self.width);
        description["height"] = json!(self.height);
        description["frames"] = json!(self.frames);
        self.state.write_status(&mut description);
        description["age_ms"] = json!(self.last_frame.map(|instant| instant.elapsed().as_millis()));
        description["received"] = json!(self.surface.as_ref().map_or(0, |surface| surface.received));
        description["dropped"] = json!(self.missed + self.surface.as_ref().map_or(0, |surface| surface.dropped));
        description["busy"] = json!(backpressure);
        description["paused_frames"] = json!(self.paused_frames);
        description["bytes"] = json!(self.bytes);
        description["offscreen"] = json!(isolation::offscreen(&self.window));
        description["path"] = json!(if self.compatible.is_none() { "GPU" } else { "CPU" });

        if let Some(reason) = &self.compatible {
            description["fallback"] = json!(reason);
        }

        description
    }

    /// Polls capture for a frame and exposes native failures in the monitor description.
    pub(super) fn frame(&mut self) -> Output {
        if self.is_terminal() {
            return Output::default();
        }

        self.placement.tick();

        match self.advance() {
            Ok(frame) => frame,

            Err(reason) => {

                self.finish(FinishReason::Error(reason));
                Output::default()

            }
        }
    }

    /// Restores source placement and releases the capture resources.
    fn finish(&mut self, reason: FinishReason) {
        self.placement.restore();
        self.state = FeedState::Finished(reason);
        self.pending = None;

        #[cfg(feature = "godot")]
        {
            self.gpu = None;
        }

        self.surface = None;
    }

    /// Regenerates or suspends capture based on the source window's current state.
    ///
    /// # Errors
    ///
    /// Returns an error if Windows cannot create or refresh the capture surface or a frame fails to arrive before the timeout.
    fn check(&mut self, now: Instant) -> Result<(), String> {
        self.next_check = now + Duration::from_millis(155);

        if !self.window.live() {

            self.finish(FinishReason::Closed);
            return Ok(());

        }

        let window_handle = self.window.hwnd;
        // SAFETY: These are only state queries on the selected window.
        let (minimized, visible) = unsafe { (IsIconic(window_handle).as_bool(), IsWindowVisible(window_handle).as_bool()) };

        if minimized || !visible || windows_app::cloaked(window_handle) {

            self.state = if minimized { FeedState::Minimized } else { FeedState::Paused };
            self.pending = None;
            self.waiting_since = None;
            return Ok(());

        }

        let (width, height) = self.window.client_size();

        if width <= 0 || height <= 0 {

            self.state = FeedState::Paused;
            return Ok(());

        }

        let resuming = self.state.is_suspended();

        if self.surface.is_none() {
            self.surface = Some(Surface::with_device(window_handle, Rc::clone(&self.device))?);
        } else if resuming && let Some(surface) = &mut self.surface {
            surface.refresh()?;
        }

        if self.frames == 0 || resuming || (width, height) != (self.width, self.height) {

            self.state = FeedState::Starting;

            let started_waiting = *self.waiting_since.get_or_insert(now);

            if now.duration_since(started_waiting) > Duration::from_secs(2) && !self.recovered {

                self.recovered = true;

                if let Some(surface) = &mut self.surface {
                    surface.refresh()?;
                }

            }

            if now.duration_since(started_waiting) > Duration::from_secs(9) {
                return Err("No live picture from this window. Restore it in Windows or choose a different one.".into());
            }

        }

        Ok(())
    }

    /// Delivers the next frame through the frontend's native or compatibility path.
    ///
    /// # Errors
    ///
    /// Returns an error if native capture or the compatibility readback fails.
    fn advance(&mut self) -> Result<Output, String> {
        let started = Instant::now();

        if started >= self.next_check {
            self.check(started)?;
        }

        let Some(source) = &mut self.surface else {
            return Ok(Output::default());
        };

        if self.state.is_suspended() {

            // Observe actual capture delivery while suspended. Restoration requests a fresh surface.
            if started + Duration::from_millis(150) >= self.next_check {

                let received = source.received;
                let _ = source.receive();

                self.paused_frames += source.received - received;

            }

            return Ok(Output::default());

        }

        #[cfg(not(feature = "godot"))]
        let (width, height, frame) = {

            let Some(frame) = source.poll()? else {
                return Ok(Output::default());
            };

            (frame.width, frame.height, frame)

        };

        #[cfg(feature = "godot")]
        let (width, height, stamp, payload) = if let Some(native_texture) = &mut self.gpu {

            if let Some(frame) = source.receive()?
                && self.pending.replace(frame).is_some()
            {
                self.missed += 1;
            }

            let Some(frame) = self.pending.as_ref() else {
                return Ok(Output::default());
            };

            let region = frame.region;

            match native_texture.present(&self.device.gpu, &self.device.context, &frame.texture, region) {
                Ok(true) => {

                    let stamp = frame.qpc;

                    self.pending = None;
                    (
                        (region.right - region.left).cast_signed(),
                        (region.bottom - region.top).cast_signed(),
                        stamp,
                        native_texture.texture(),
                    )

                }

                Ok(false) => return Ok(Output::default()),

                Err(reason) => {

                    // Keep the authorized frame if importing its native texture fails.
                    self.compatible = Some(reason);
                    source.stage(frame)?;
                    self.gpu = None;
                    self.pending = None;
                    return Ok(Output::default());

                }
            }

        } else {

            let Some(frame) = source.poll()? else {
                return Ok(Output::default());
            };

            let mut pixels = PackedByteArray::from(frame.bgra.as_slice());

            rgba(pixels.as_mut_slice());
            (frame.width, frame.height, frame.qpc, pixels.to_variant())

        };

        self.frames += 1;
        self.width = width;
        self.height = height;
        self.bytes += i64::from(width).cast_unsigned() * i64::from(height).cast_unsigned() * 4;
        self.state = FeedState::Live;
        self.last_frame = Some(Instant::now());
        self.waiting_since = None;
        self.recovered = false;
        #[cfg(not(feature = "godot"))]
        return Ok(Some(frame));

        #[cfg(feature = "godot")]
        let age = telemetry::age_us(stamp);
        #[cfg(feature = "godot")]
        #[expect(
            clippy::cast_possible_truncation,
            reason = "The duration of a single capture poll fits in signed microseconds."
        )]
        let capture_time = started.elapsed().as_micros() as i64;

        #[cfg(feature = "godot")]
        Ok(varray![
            Vector2i::new(width, height),
            &payload,
            self.frames.cast_signed(),
            age,
            capture_time
        ])
    }
}

/// Converts captured BGRA pixels into the opaque RGBA byte order Godot expects.
#[cfg(any(feature = "godot", test))]
fn rgba(pixels: &mut [u8]) {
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
    fn feed_status_preserves_the_host_field_names() {
        for (state, expected) in [
            (FeedState::Starting, json!({"state": "starting"})),
            (FeedState::Live, json!({"state": "live"})),
            (FeedState::Paused, json!({"state": "paused"})),
            (FeedState::Minimized, json!({"state": "minimized"})),
            (FeedState::Finished(FinishReason::Closed), json!({"state": "closed"})),
            (
                FeedState::Finished(FinishReason::Error("Capture failed.".into())),
                json!({"state": "error", "error": "Capture failed."}),
            ),
        ] {

            let mut description = json!({});

            state.write_status(&mut description);

            assert_eq!(description, expected);

        }
    }
}
