//! Frame fitting, pixel routing and the pointer-grab lifecycle for one desktop client.
//! The scene owns drawing and dispatch. Every synchronous action returns to the scene
//! after releasing the native borrow, since a client request can itself trigger a refit.

mod frame;
mod grab;
mod pointer;
mod resize;

#[cfg(test)]
mod tests;

use std::cell::OnceCell;

use godot::builtin::{RealConv, Rect2, Rect2i, VarDictionary, Variant, Vector2, Vector2i, real, vdict};
use godot::classes::input::CursorShape;
use godot::global::MouseButton;
use godot::obj::EngineEnum;
use godot::prelude::{GodotClass, ToGodot, godot_api};

use super::geometry::Slot;
use super::motion::LandsideWindowMotion;
use frame::{Chrome, Fit, Frame, Output, Retain, Style};
use grab::{Cancellation, Grab, Press, Release, Route, Step};
use pointer::Presentation;
use resize::{Backend, Client};

/// Physical window state shared by the frame renderer, resize timer and input adapter.
#[derive(Default, GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideWindowInteraction {
    /// Last buffer and native configure state.
    client: Client,
    /// Final layout, including letterboxing and the fitted frame mask.
    frame: Frame,
    /// Latest interpolated sample actually drawn by the scene.
    shown: Presentation,
    /// Pointer capture exists only between a press and its matching release or cancellation.
    grab: Option<Grab>,
    /// Reuse immutable field names without sharing mutable results between input events.
    hit_keys: OnceCell<[Variant; 4]>,
}

impl Release {
    /// Encode terminal actions only at the scene boundary.
    fn snapshot(self) -> VarDictionary {
        match self {
            Self::Title {
                origin,
                anchor,
                moved,
                tile,
                unpin,
            } => vdict! {
                "title" => true, "origin" => origin, "anchor" => anchor,
                "moved" => moved, "tile" => tile, "unpin" => unpin,
            },
            Self::Unchanged => VarDictionary::new(),
            Self::Revert(pixels) => vdict! { "revert" => pixels.unwrap_or_default(), "live" => true },
            Self::Resize(position, request) => vdict! { "at" => position, "pixels" => request.pixels, "live" => request.live },
        }
    }
}

impl Cancellation {
    /// The scene may synchronously reflow after receiving a rollback request.
    fn snapshot(self) -> VarDictionary {
        vdict! {
            "allocated" => self.allocated, "at" => self.at, "refit" => self.refit,
            "live" => self.request.as_ref().is_some_and(|request| request.live),
            "pixels" => self.request.map_or(Vector2i::ZERO, |request| request.pixels),
        }
    }
}

#[godot_api]
impl LandsideWindowInteraction {
    /// Select the backend once when the scene attaches this view to its controller.
    #[func]
    fn set_backend(&mut self, mac: bool, nested: bool) {
        self.client.backend = if mac {
            Backend::Mac
        } else if nested {
            Backend::Nested
        } else {
            Backend::Deferred
        };
    }

    /// A newly selected capture cannot inherit a previous app's pending configure.
    #[func]
    fn reset_client(&mut self) {
        self.client.reset();
    }

    /// Receive only changes to the buffer geometry, crop or resizability.
    #[func]
    fn set_buffer(&mut self, full: Vector2i, source: Rect2i, resizable: bool) {
        self.client.received(full, source, resizable);
    }

    /// Save validated live appearance preferences for subsequent layout and input.
    #[func]
    fn set_style(&mut self, grip: f64, title: Vector2, show_title: bool, border: f64, radius: f64, fraction: f64) {
        self.frame.style = Style {
            grip: real::from_f64(grip),
            title,
            show_title,
            border: real::from_f64(border),
            radius: real::from_f64(radius),
            fraction: real::from_f64(fraction),
        };
    }

    /// Update the monitor and allocation before fitting a new frame.
    #[func]
    fn set_output(&mut self, allocated: Rect2, density: Vector2, decorated: bool, fullscreen: bool, design_width: f64, centered: bool) {
        let chrome = if fullscreen {
            Chrome::Fullscreen
        } else if decorated {
            Chrome::Managed
        } else {
            Chrome::Capture
        };
        self.frame.output = Output {
            allocated,
            density,
            chrome,
            design_width: real::from_f64(design_width),
            centered,
        };
    }

    /// Fit a standalone desktop capture inside the user-selected workspace margin.
    #[func]
    fn capture_room(size: Vector2i, margin: f64) -> Rect2 {
        let inset = Vector2::ONE * real::from_f64(margin);
        Rect2::new(inset, (size.to_vector2() - inset * 2.0).coord_max(Vector2::new(160.0, 120.0)))
    }

    /// Compute frame and content once. The host passes Vector2.INF for a missing placement.
    /// A zero target means that no backend configure is due.
    #[func]
    fn fit_frame(&mut self, room: Rect2, saved: Vector2, keep_drag: bool, actual: bool, visible: bool) -> VarDictionary {
        let retain = if keep_drag {
            self.grab.as_ref().map_or(Retain::Position, Grab::retain)
        } else {
            Retain::None
        };
        let request = Fit {
            room,
            saved: saved.is_finite().then_some(saved),
            retain,
            actual,
            visible,
        };
        let target = self.frame.fit(&request, &mut self.client).unwrap_or_default();
        vdict! {
            "bounds" => self.frame.bounds, "source" => self.client.source,
            "header" => self.frame.header, "border" => self.frame.border, "radius" => self.frame.radius, "target" => target,
        }
    }

    /// Translate without sending another configure or refitting the client.
    #[func]
    fn place(&mut self, position: Vector2, allocated: Rect2) {
        self.frame.output.allocated = allocated;
        self.frame.place(position);
    }

    /// The constrained position of a frame after a move or explicit placement.
    #[func]
    fn frame_position(&self) -> Vector2 {
        self.frame.bounds.position
    }

    /// Read the displayed client after a configure reply or a frame translation.
    #[func]
    fn client_rect(&self) -> Rect2 {
        self.frame.display_for(&self.client)
    }

    /// Position remembered when a buffer appears after its containing tile.
    #[func]
    fn restore_center(&self, room: Rect2) -> Vector2 {
        ((room.size - self.client.source.size.to_vector2() - self.frame.decoration()) * 0.5).coord_max(Vector2::ZERO) + room.position
    }

    /// Minimum clearance for a title control inside the cubic mask.
    #[func]
    fn title_margin(&self, row_inset: f64, button_inset: f64) -> f64 {
        self.frame.title_margin(row_inset, button_inset)
    }

    /// Remove the title and border from any physical frame.
    #[func]
    fn content_area(&self, frame: Rect2) -> Rect2 {
        self.frame.content(frame)
    }

    /// Include cropped native decorations when asking an app to fit the given frame.
    #[func]
    fn client_size(&self, frame: Rect2) -> Vector2i {
        self.frame.client_size(frame, self.client.inset())
    }

    /// Record one display sample and return the texture rectangle in frame-local coordinates.
    #[func]
    fn present(&mut self, bounds: Rect2, display: Rect2, stretch: Vector2) -> Rect2 {
        self.shown = Presentation { bounds, display };
        Rect2::new((display.position - bounds.position) / stretch, display.size / stretch)
    }

    /// Route app events through the visible sample, including a partially completed transition.
    #[func]
    fn hit(&self, identifier: i64, point: Vector2, drag: bool, locked: bool) -> VarDictionary {
        let Some(slot) = Slot::new(identifier) else {
            return VarDictionary::new();
        };
        let Some(hit) = self.shown.hit(&self.frame, &self.client, point, drag, locked) else {
            return VarDictionary::new();
        };
        let [identifier, coordinates, inside, pixel] = self
            .hit_keys
            .get_or_init(|| ["id", "uv", "inside", "pixel"].map(|name| name.to_variant()));
        vdict! { identifier => slot.number(), coordinates => hit.normalized, inside => hit.inside, pixel => hit.pixel }
    }

    /// Locate a native app pixel in the current canvas.
    #[func]
    fn point_for(&self, pixel: Vector2) -> Vector2 {
        self.shown.point_for(&self.frame, &self.client, pixel)
    }

    /// Resolve a pointer relative to the final controls even while the frame is moving.
    #[func]
    fn frame_point(&self, point: Vector2) -> Vector2 {
        self.shown.frame_point(&self.frame, point)
    }

    /// Query the same cubic cutout used by the visible border shader.
    #[func]
    fn cut_corner(&self, point: Vector2, border: f64) -> bool {
        self.frame.cut_corner(point, real::from_f64(border))
    }

    /// Test the title row or an enabled companion-display grip.
    #[func]
    fn on_bar(&self, point: Vector2, companion: bool) -> bool {
        self.frame.on_bar(point, companion)
    }

    /// Apply the same output density and physical rim as the client controls.
    #[func]
    fn title_hover(&self, point: Vector2, height: f64) -> bool {
        self.frame.title_hover(point, real::from_f64(height))
    }

    /// Hit test the narrow reveal area without stealing ordinary app toolbar clicks.
    #[func]
    fn show_actions(&self, point: Vector2, panel: Rect2, padding: f64, visible: bool) -> bool {
        self.frame.show_actions(point, panel, real::from_f64(padding), visible)
    }

    /// Return the signed axes selected by the visible edge or corner.
    #[func]
    fn edge_at(&self, point: Vector2, permitted: bool, companion: bool) -> Vector2 {
        self.frame.edge_at(point, self.client.resizable && permitted, companion)
    }

    /// Return the Godot cursor for local Control coordinates, preserving a captured grip.
    #[func]
    fn cursor(&self, local: Vector2, permitted: bool, companion: bool) -> CursorShape {
        self.frame.cursor(
            local,
            self.grab.as_ref().map(|grab| grab.press.edge),
            self.client.resizable && permitted,
            companion,
        )
    }

    /// Begin a physical pointer operation after the scene settles any interrupted transition.
    #[func]
    fn begin_drag(&mut self, point: Vector2, edge: Vector2, button: MouseButton, managed: bool, locked: bool, restore: bool) {
        let route = if restore {
            Route::Restore
        } else if locked {
            Route::Tile
        } else if managed {
            Route::Floating
        } else {
            Route::Standalone
        };
        let press = Press { at: point, edge, button };
        self.grab = Some(Grab::begin(press, route, &self.frame, self.shown.bounds, &mut self.client));
    }

    /// Translate an interrupted transition under the original pointer anchor.
    #[func]
    fn anchored_position(&self, point: Vector2, original: Rect2) -> Vector2 {
        point - self.frame.bounds.size * LandsideWindowMotion::anchor(original, point)
    }

    /// Only a matching button release should end a client-initiated grab.
    #[func]
    fn release_matches(&self, button: MouseButton) -> bool {
        self.grab.as_ref().is_some_and(|grab| grab.press.button == button)
    }

    /// A captured gesture keeps pointer forwarding separate from the application.
    #[func]
    fn dragging(&self) -> bool {
        self.grab.is_some()
    }

    /// Stable signed edges used by drawing and diagnostics.
    #[func]
    fn edge(&self) -> Vector2 {
        self.grab.as_ref().map_or(Vector2::ZERO, |grab| grab.press.edge)
    }

    /// Physical frame proposed by the current grab.
    #[func]
    fn preview(&self) -> Rect2 {
        self.grab.as_ref().map_or(self.frame.bounds, |grab| grab.preview)
    }

    /// Relative grip passed to the companion-display drop controller.
    #[func]
    fn anchor(&self) -> Vector2 {
        self.grab.as_ref().map_or(Vector2::ZERO, Grab::anchor)
    }

    /// Advance the gesture without invoking any scene callbacks.
    #[func]
    fn motion(&mut self, point: Vector2, now: i64) -> Step {
        let Some(grab) = &mut self.grab else { return Step::Idle };
        let step = grab.advance(point, now, &self.frame, &mut self.client);
        if step == Step::Move {
            self.frame.place(grab.preview.position);
        }
        step
    }

    /// Release capture before the workspace reflows a detached snap, retaining the press for resumption.
    #[func]
    fn detach(&mut self) -> VarDictionary {
        let Some(grab) = self.grab.take() else {
            return VarDictionary::new();
        };
        vdict! { "point" => grab.press.at, "original" => grab.from, "edge" => grab.press.edge, "button" => grab.press.button.ord() }
    }

    /// Commit a completed gesture and return the host actions in dispatch order.
    #[func]
    fn release(&mut self) -> VarDictionary {
        self.grab
            .take()
            .map_or_else(VarDictionary::new, |grab| grab.release(&self.frame, &self.client).snapshot())
    }

    /// Cancel an active gesture before any synchronous reflow starts.
    #[func]
    fn cancel(&mut self) -> VarDictionary {
        self.grab
            .take()
            .map_or_else(VarDictionary::new, |grab| grab.cancel(&self.frame, &mut self.client).snapshot())
    }

    /// Check whether the timer belongs to an active live resize.
    #[func]
    fn live_drag(&self) -> bool {
        self.grab.as_ref().is_some_and(Grab::live)
    }

    /// Remaining throttle interval in milliseconds, or negative when no timer should run.
    #[func]
    fn resize_delay(&mut self, now: i64) -> i64 {
        if !self.client.resizable {
            return -1;
        }
        self.grab.as_mut().and_then(|grab| grab.delay(now)).unwrap_or(-1)
    }

    /// The timer always sends the newest proposal, using the original crop correction.
    #[func]
    fn drag_pixels(&self) -> Vector2i {
        self.grab
            .as_ref()
            .map_or(Vector2i::ZERO, |grab| grab.pixels(&self.frame, &self.client))
    }

    /// A new allocation can require a configure even after an identical old target.
    #[func]
    fn invalidate(&mut self) {
        self.client.invalidate();
    }

    /// Pending size exposed to persistence and workspace policy.
    #[func]
    fn requested(&self) -> Vector2i {
        self.client.requested().unwrap_or_default()
    }

    /// Mac captures keep a local prediction independent of the last delivered buffer.
    #[func]
    fn local_size(&self) -> Vector2i {
        self.client.local.unwrap_or(self.client.full)
    }

    /// Apply a successful programmatic resize to the local Mac preview.
    #[func]
    fn set_local_size(&mut self, pixels: Vector2i) {
        if self.client.backend == Backend::Mac {
            self.client.local = Some(pixels);
        }
    }

    /// A duplicate or already-applied request can skip the host call.
    #[func]
    fn needs_request(&mut self, pixels: Vector2i, refresh: bool, live: bool) -> bool {
        self.client.needs_request(pixels, refresh, live)
    }

    /// Remember the size acknowledged by a successful backend call.
    #[func]
    fn accepted(&mut self, pixels: Vector2i, live: bool, now: i64) {
        self.client.accepted(pixels, live, now);
    }

    /// The steady-state path performs no allocation when no timeout fired.
    #[func]
    fn expire(&mut self, now: i64, has_buffer: bool) -> Variant {
        let Some(expired) = self.client.expire(now, &self.frame, has_buffer) else {
            return Variant::nil();
        };
        vdict! { "warn" => expired.warn, "refit" => expired.refit }.to_variant()
    }
}
