//! Companion output commands. No native borrow survives a scene or host callback.

use godot::builtin::{AnyArray, Array, GString, RealConv, Rect2, VarDictionary, Vector2, Vector2i, real, vdict};
use godot::global::MouseButton;
use godot::obj::EngineEnum;
use godot::prelude::{GodotClass, godot_api};

use super::displays::{Display, Drag};
use super::input::{KeyRoute, PointerRoute};
use super::{Companion, Page, Slot, WorkArea, Zoom};

/// Decode a rectangle reported by the outer compositor, including negative display origins.
fn rectangle(frame: &VarDictionary) -> Option<Rect2> {
    let component = |name| frame.get(name)?.try_to_relaxed::<f64>().ok().map(real::from_f64);
    Some(Rect2::from_components(
        component("x")?,
        component("y")?,
        component("width")?,
        component("height")?,
    ))
}

/// Merge the current host monitor placement with the visible scene canvases for this drag sample.
fn topology(state: &VarDictionary, canvases: &VarDictionary) -> Option<Vec<Display<GString>>> {
    let outputs = state.get("outputs")?.try_to::<AnyArray>().ok()?;
    let primary = state.get("game").and_then(|value| value.try_to::<GString>().ok());
    let game = state
        .get("game_rect")
        .and_then(|value| value.try_to::<VarDictionary>().ok())
        .filter(|frame| !frame.is_empty());
    let displays = outputs.iter_shared().filter_map(|value| {
        let output = value.try_to::<VarDictionary>().ok()?;
        let connector = output.get("name")?.try_to::<GString>().ok()?;
        let monitor = rectangle(&output.get("rect")?.try_to::<VarDictionary>().ok()?)?;
        let window = match &game {
            Some(frame) if primary.as_ref() == Some(&connector) => rectangle(frame)?,
            _ => monitor,
        };
        let viewport = canvases.get(&connector).and_then(|value| value.try_to::<Rect2>().ok());
        Some(Display {
            connector,
            monitor,
            window,
            viewport,
        })
    });
    Some(displays.collect())
}

/// The local window manager for one secondary Godot viewport.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct LandsideCompanionWindows {
    /// Authoritative presentation and capture for the attached clients.
    output: Companion,
}

#[godot_api]
impl LandsideCompanionWindows {
    /// The selected workspace, including an empty one.
    #[func]
    fn page(&self) -> i64 {
        self.output.page.number()
    }

    /// The client covering other views, or the no-window sentinel.
    #[func]
    fn zoomed(&self) -> i64 {
        self.output.zoom.map_or(-1, |mode| mode.slot().number())
    }

    /// Only a fullscreen client permits the camera to stop drawing.
    #[func]
    fn fullscreen_id(&self) -> i64 {
        match self.output.zoom {
            Some(Zoom::Fullscreen(slot)) => slot.number(),
            _ => -1,
        }
    }

    /// The frame position shown to the player determines whether the camera can stop.
    #[func]
    fn covers_camera(&self, moving: bool) -> bool {
        self.output.covers_camera(moving)
    }

    /// Keep a visible sibling's texture without granting it input during the handoff.
    #[func]
    fn behind_zoom(&self, number: i64, hidden: bool) -> bool {
        Slot::new(number).is_some_and(|slot| self.output.behind_zoom(slot, hidden))
    }

    /// Adopt a window whose connection remains with the existing feed.
    #[func]
    fn attach(&mut self, number: i64) {
        if let Some(slot) = Slot::new(number) {
            self.output.attach(slot);
        }
    }

    /// Remove the old presentation before the scene reuses or transfers a slot.
    #[func]
    fn detach(&mut self, number: i64) {
        if let Some(slot) = Slot::new(number) {
            self.output.detach(slot);
        }
    }

    /// Query the current page's visibility using the live suspend flag.
    #[func]
    fn shows(&self, number: i64, hidden: bool) -> bool {
        Slot::new(number).is_some_and(|slot| self.output.shows(slot, hidden))
    }

    /// Returning false permits a static client to skip both its refresh and a viewport draw.
    #[func]
    fn needs_frame(&mut self, number: i64, sequence: i64, replaced: bool) -> bool {
        Slot::new(number).is_some_and(|slot| self.output.needs_frame(slot, sequence, replaced))
    }

    /// Dock task identities in attachment order.
    #[func]
    fn members(&self) -> Array<i64> {
        self.output.members().map(Slot::number).collect()
    }

    /// Numbered destinations in shortcut order.
    #[func]
    fn pages(&self) -> Array<i64> {
        self.output.pages().into_iter().map(Page::number).collect()
    }

    /// Step through the current display's dock, including minimized tasks.
    #[func]
    fn cycle_window(&self, selected: i64, step: i64) -> i64 {
        self.output.cycle_window(Slot::new(selected), step).map_or(-1, Slot::number)
    }

    /// Resolve a workspace step without leaving an output with a single occupied workspace.
    #[func]
    fn cycle_page(&self, step: i64) -> i64 {
        self.output
            .page
            .cycle(&self.output.pages(), step)
            .unwrap_or(self.output.page)
            .number()
    }

    /// Return false when no page refresh is required.
    #[func]
    fn choose_page(&mut self, index: i64, moving: i64) -> bool {
        Page::new(index).is_some_and(|page| self.output.choose_page(page, Slot::new(moving)))
    }

    /// Select the first available task after a page switch without reviving a minimized client.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned Array handle")]
    fn first_visible(&self, hidden: AnyArray) -> i64 {
        let hidden = Slot::read(&hidden);
        self.output
            .members()
            .find(|slot| self.output.shows(*slot, hidden.contains(slot)))
            .map_or(-1, Slot::number)
    }

    /// Commit a focus change after any required host resume has succeeded.
    #[func]
    fn focus(&mut self, number: i64) -> bool {
        Slot::new(number).is_some_and(|slot| self.output.focus(slot))
    }

    /// Reject stale and modal-redirected zoom requests.
    #[func]
    fn zoom(&mut self, number: i64, focused: i64, fullscreen: bool) -> bool {
        Slot::new(number).is_some_and(|slot| self.output.toggle(slot, Slot::new(focused), fullscreen))
    }

    /// Hide the window without losing the snap position it should return to.
    #[func]
    fn minimize(&mut self, number: i64, focused: i64) -> bool {
        let Some(slot) = Slot::new(number) else {
            return false;
        };
        self.output.unzoom(slot);
        number == focused && self.output.window(slot).is_some()
    }

    /// A move must restore a maximized or snapped client first.
    #[func]
    fn can_restore(&self, number: i64) -> bool {
        Slot::new(number).is_some_and(|slot| self.output.can_restore(slot))
    }

    /// Return to ordinary floating geometry for a direct manipulation.
    #[func]
    fn unsnap(&mut self, number: i64) {
        if let Some(slot) = Slot::new(number) {
            self.output.unsnap(slot);
        }
    }

    /// Use the same physical margins and dock reservation as the primary desktop.
    #[func]
    fn room(viewport: Vector2, margin: real, dock: real, top: bool) -> Rect2 {
        crate::desktop::room(viewport, margin, dock, top)
    }

    /// Compute the common preview and drop frame using current monitor density.
    #[func]
    fn snap(room: Rect2, point: Vector2, distance: f64, density: f64, gap: f64, minimum: Vector2) -> Rect2 {
        WorkArea::new(room, gap, minimum)
            .and_then(|area| super::snap(&area, point, distance, density))
            .unwrap_or_default()
    }

    /// Commit the selected edge or maximize mode.
    #[func]
    fn pin(&mut self, number: i64, room: Rect2, selected: Rect2) -> bool {
        Slot::new(number).is_some_and(|slot| self.output.pin(slot, room, selected))
    }

    /// Reproject a window's snap when the host display changes size.
    #[func]
    fn frame(&self, number: i64, room: Rect2, viewport: Vector2, gap: f64, minimum: Vector2) -> Rect2 {
        WorkArea::new(room, gap, minimum)
            .and_then(|area| self.output.frame(Slot::new(number)?, &area, viewport))
            .unwrap_or_default()
    }

    /// Return the current grab owner for the scene's node lookup.
    #[func]
    fn grabbed(&self) -> i64 {
        self.output.seat.grabbed().map_or(-1, Slot::number)
    }

    /// Route shortcuts after the configured key map has resolved the event.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] receives an owned String handle")]
    fn key(&mut self, focused: i64, active: i64, code: i64, pressed: bool, echo: bool, action: String) -> KeyRoute {
        let Some(slot) = Slot::new(focused).filter(|slot| self.output.window(*slot).is_some()) else {
            return KeyRoute::Ignore;
        };
        self.output.seat.key(slot, Slot::new(active), code, pressed, echo, &action)
    }

    /// Decide whether a pointer event needs focus, a frame hit test or direct client routing.
    #[func]
    fn pointer(&self, number: i64, pressed: bool) -> PointerRoute {
        Slot::new(number)
            .filter(|slot| self.output.window(*slot).is_some())
            .map_or(PointerRoute::Ignore, |slot| self.output.seat.route(slot, pressed))
    }

    /// Frame handlers can synchronously transfer the client to another monitor.
    #[func]
    fn frame_handled(&mut self, number: i64, dragging: bool) {
        if let Some(slot) = Slot::new(number).filter(|slot| self.output.window(*slot).is_some()) {
            self.output.seat.frame(slot, dragging);
        }
    }

    /// A captured client keeps its last valid point outside the displayed buffer.
    #[func]
    fn last_pixel(&self) -> Vector2i {
        self.output.seat.client().map_or(Vector2i::new(-1, -1), |capture| capture.pixel)
    }

    /// Only an unchorded left-button grab may transfer to a native move.
    #[func]
    fn can_take_move(&self) -> bool {
        self.output.seat.can_take_move()
    }

    /// Supply the old client release and the new frame drag origin together.
    #[func]
    fn take_move(&mut self, number: i64) -> VarDictionary {
        let Some(capture) = Slot::new(number).and_then(|slot| self.output.seat.take_move(slot)) else {
            return VarDictionary::new();
        };
        vdict! { "pixel" => capture.pixel, "press" => capture.press }
    }

    /// Apply the result after the active client has processed a mouse event.
    #[func]
    fn delivered(&mut self, number: i64, button: MouseButton, pressed: bool, sent: bool, point: Vector2, pixel: Vector2i) {
        if let Some(slot) = Slot::new(number).filter(|slot| self.output.window(*slot).is_some()) {
            self.output.seat.delivered(slot, button, pressed, sent, point, pixel);
        }
    }

    /// Cancel both keyboard and pointer ownership before returning to the host.
    #[func]
    fn release_pointer(&mut self) -> VarDictionary {
        let Some(capture) = self.output.seat.release() else {
            return VarDictionary::new();
        };
        let buttons: Array<i64> = capture.outstanding().map(|button| i64::from(button.ord())).collect();
        vdict! { "slot" => capture.slot.number(), "pixel" => capture.pixel, "buttons" => &buttons }
    }

    /// Translate a title drag between monitors without moving the real client until release.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] receives owned Dictionary and String handles"
    )]
    fn drop_target(
        state: VarDictionary,
        canvases: VarDictionary,
        source: GString,
        viewport: Rect2,
        point: Vector2,
        anchor: Vector2,
        size: Vector2,
    ) -> VarDictionary {
        let drag = Drag {
            viewport,
            point,
            anchor,
            size,
        };
        let Some(outputs) = topology(&state, &canvases) else {
            return VarDictionary::new();
        };
        let Some((connector, frame)) = drag.project(&source, &outputs) else {
            return VarDictionary::new();
        };
        vdict! { "output" => connector, "at" => frame.position, "size" => frame.size }
    }
}
