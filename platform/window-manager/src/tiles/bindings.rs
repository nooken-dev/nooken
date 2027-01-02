//! Godot owns the scene and the per-workspace handles. The native operation finishes
//! before the scene receives any command that could synchronously trigger reflow.

use godot::builtin::{
    AnyArray, AnyDictionary, Array, Dictionary, GString, Rect2, VarDictionary, Variant, Vector2, Vector2Axis as Axis, Vector2i, vdict,
};
use godot::global::MouseButton;
use godot::obj::EngineEnum;
use godot::prelude::{Gd, GodotClass, ToGodot, godot_api};

use super::super::dwindle::bindings::NookenDwindle;
use super::super::dwindle::projection::Divider;
use super::super::scrolling::bindings::NookenScrolling;
use super::commands::ClientSize;
use super::pointer::{Boundary, Button, Input, ResizePreview};
use super::{Action, Frames, Mode, Request, Slot, Tiles, Workspace};

/// Strong references keep both native models alive until the next workspace selection.
struct Models {
    /// Same tree that the desktop shortcuts use to arm a split.
    tree: Gd<NookenDwindle>,
    /// Same strip that the scrolling animation reads for each viewport sample.
    strip: Gd<NookenScrolling>,
}

/// Window policy for a single desktop session.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct NookenTiles {
    /// No layout operation is possible until the scene selects the initial desk.
    models: Option<Models>,
    /// State shared across workspace changes.
    state: Tiles,
}

impl NookenTiles {
    /// Borrow the active models without replacing either Godot object or copying its projection.
    fn active<Output: Default>(&mut self, operation: impl FnOnce(&mut Workspace<'_>) -> Output) -> Output {
        let Some(models) = &mut self.models else {
            return Output::default();
        };
        let mut tree = models.tree.bind_mut();
        let mut strip = models.strip.bind_mut();
        operation(&mut Workspace {
            tiles: &mut self.state,
            tree: &mut tree.tree,
            strip: &mut strip.strip,
        })
    }
}

impl Boundary<'_> {
    /// Existing desktop and QA clients inspect the same physical hit rectangles as input.
    fn snapshot(self) -> VarDictionary {
        match self {
            Self::Split(split) => split.snapshot(),
            Self::Grid(primary, area) => vdict! {
                "id" => 0,
                "axis" => primary.axis.ord(),
                "rect" => primary.handle,
                "area" => area.room,
                "count" => i64::from(primary.count),
            },
        }
    }
}

impl Action {
    /// Apply a grid exchange atomically to the scene's shared desktop order.
    fn in_order(self, order: &mut Array<i64>) -> Self {
        let Self::Reorder { first, second, unzoom } = self else {
            return self;
        };
        let (Some(source), Some(destination)) = (order.find(first.number(), None), order.find(second.number(), None)) else {
            return Self::Ignore;
        };
        order.set(source, second.number());
        order.set(destination, first.number());
        Self::Refresh { unzoom }
    }

    /// Return a short scene command. An empty response leaves input unclaimed.
    fn snapshot(self) -> VarDictionary {
        match self {
            Self::Ignore | Self::Reorder { .. } => VarDictionary::new(),
            Self::Consume => vdict! { "consume" => true },
            Self::Capture => vdict! { "capture" => true },
            Self::Guide(bounds) => vdict! { "guide" => bounds },
            Self::Focus(slot) => vdict! { "focus" => slot.number() },
            Self::Move { delta, release } => vdict! { "move" => delta, "release" => release },
            Self::Size(size) => vdict! { "size" => size },
            Self::SelectDwindle { tidy } => vdict! { "layout" => Mode::Dwindle.name(), "tidy" => tidy },
            Self::Refresh { unzoom } => vdict! { "unzoom" => unzoom, "reflow" => true },
            Self::Unsnap { unzoom_first } => vdict! { "release" => true, "unzoom_first" => unzoom_first },
            Self::Save { ratio, animate } => vdict! { "ratio" => ratio, "reflow" => animate },
            Self::CommitColumn => vdict! { "reflow" => false },
        }
    }
}

/// Convert mouse button details without retaining a Godot event object during capture.
fn input(button: MouseButton, pressed: bool, double_click: bool) -> Input {
    match (button, pressed, double_click) {
        (MouseButton::LEFT, true, true) => Input::Reset,
        (MouseButton::LEFT, true, false) => Input::Press,
        (MouseButton::LEFT, false, _) => Input::Release(Button::Left),
        (MouseButton::RIGHT, false, _) => Input::Release(Button::Right),
        _ => Input::Motion,
    }
}

#[godot_api]
impl NookenTiles {
    /// Decode the current layout key, legacy tiled flag, or the caller's inherited default.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires an owned Dictionary handle")]
    fn saved_mode(data: VarDictionary, fallback: GString) -> GString {
        let named = data
            .get("layout")
            .and_then(|value| value.try_to::<GString>().ok())
            .unwrap_or_default();
        let legacy = data.get("tiled").map(|value| value.booleanize());
        Mode::saved(&named.to_string(), legacy).map_or(fallback, |mode| mode.name().into())
    }

    /// Switch to the existing workspace objects, invalidating any old pointer capture.
    #[func]
    fn select(&mut self, tree: Gd<NookenDwindle>, strip: Gd<NookenScrolling>) {
        self.state.hide_dividers();
        self.models = Some(Models { tree, strip });
    }

    /// Remove session preferences when a window closes.
    #[func]
    fn remove(&mut self, number: i64) {
        if let Some(slot) = Slot::new(number) {
            self.state.preferences.remove(slot);
        }
    }

    /// Mark or clear one exception without changing another workspace.
    #[func]
    fn set_floating(&mut self, number: i64, value: bool) {
        if let Some(slot) = Slot::new(number) {
            let exceptions = &mut self.state.preferences.floating;
            if value {
                exceptions.insert(slot);
            } else {
                exceptions.remove(&slot);
            }
        }
    }

    /// Tidy only members of the selected desk.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires an owned Array handle")]
    fn clear_exceptions(&mut self, members: AnyArray) {
        for slot in Slot::read(&members) {
            self.state.preferences.floating.remove(&slot);
        }
    }

    /// Determine whether the window has an explicit floating exception.
    #[func]
    fn is_floated(&self, number: i64) -> bool {
        Slot::new(number).is_some_and(|slot| self.state.preferences.floating.contains(&slot))
    }

    /// The scene may change the default mode before it requests another projection.
    #[func]
    fn is_tile(&self, number: i64, tiled: bool) -> bool {
        tiled && !self.is_floated(number)
    }

    /// A title drag uses presented rectangles, which can differ from computed destinations.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot passes the shared frame map by value")]
    fn drop_target(&self, moving: i64, point: Vector2, clip: Rect2, frames: Dictionary<i64, Rect2>) -> i64 {
        let Some(moving) = Slot::new(moving) else { return -1 };
        if self.state.mode == Mode::Floating {
            return -1;
        }
        let visible = frames
            .iter_shared()
            .filter_map(|(identifier, frame)| Some((Slot::new(identifier)?, frame)));
        self.state
            .preferences
            .drop_target(moving, point, clip.has_area().then_some(clip), visible)
            .map_or(-1, Slot::number)
    }

    /// Collect identifiers only for a potential hit, never on ordinary pointer motion.
    #[func]
    fn floating_ids(&self) -> Array<i64> {
        self.state.preferences.floating.iter().copied().map(Slot::number).collect()
    }

    /// Snapshot a complete projection in one call, preserving physical units and slot order.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires owned String and Array handles")]
    #[expect(clippy::too_many_arguments, reason = "Pass typed layout inputs directly across the Godot boundary")]
    fn calculate(
        &mut self,
        mode: GString,
        room: Rect2,
        live: AnyArray,
        shown: AnyArray,
        focused: i64,
        gap: f64,
        minimum: Vector2,
        ratio: f64,
    ) -> VarDictionary {
        let request = Request {
            mode: Mode::saved(&mode.to_string(), None).unwrap_or(Mode::Floating),
            room,
            focused: Slot::new(focused),
            gap,
            minimum,
            ratio,
        };
        self.active(|desk| {
            let ratio = desk.calculate(&request, &Slot::read(&live), &Slot::read(&shown));
            let bars: Array<VarDictionary> = desk.boundaries().map(Boundary::snapshot).collect();
            vdict! { "frames" => &desk.frames().snapshot(), "bars" => &bars, "ratio" => ratio }
        })
    }

    /// Keep navigation geometry while zoom suppresses the divider controls.
    #[func]
    fn hide_dividers(&mut self) {
        self.state.hide_dividers();
    }

    /// Abandon an in-progress gesture without committing a size change.
    #[func]
    fn cancel(&mut self) {
        self.state.drag = None;
    }

    /// Start a modifier drag using the displayed, possibly animated rectangle.
    #[func]
    fn begin_size(&mut self, number: i64, point: Vector2, presented: Rect2) -> bool {
        Slot::new(number).is_some_and(|slot| self.active(|desk| desk.begin_size(slot, point, presented)))
    }

    /// Avoid collecting occlusion geometry for misses.
    #[func]
    fn accepts(&mut self, point: Vector2) -> bool {
        self.active(|desk| desk.accepts(point))
    }

    /// A preview has no configuration side effects until the owning button is released.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires an owned Array handle")]
    fn pointer(&mut self, point: Vector2, button: MouseButton, pressed: bool, double_click: bool, floating: Array<Rect2>) -> VarDictionary {
        self.active(|desk| desk.pointer(point, input(button, pressed, double_click), floating.iter_shared()))
            .snapshot()
    }

    /// Export physical frames for Sandbox without changing the shared guide or release behavior.
    #[func]
    fn resize_preview(&mut self, point: Vector2, offset: f64) -> VarDictionary {
        self.active(|desk| match desk.resize_preview(point, offset) {
            Some(ResizePreview::Grid(frames, divider, area)) => {
                let bars: Array<VarDictionary> = [Boundary::Grid(&divider, area).snapshot()].into_iter().collect();
                vdict! { "frames" => &frames.snapshot(), "bars" => &bars }
            }
            Some(ResizePreview::Split(projection)) => {
                let bars: Array<VarDictionary> = projection.dividers.iter().map(Divider::snapshot).collect();
                vdict! { "frames" => &projection.frames.snapshot(), "bars" => &bars }
            }
            Some(ResizePreview::Column(frames, offset)) => {
                vdict! { "frames" => &frames.snapshot(), "bars" => &Array::<VarDictionary>::new(), "offset" => offset }
            }
            None => VarDictionary::new(),
        })
    }

    /// Exchange the two occupants of a drag target.
    #[func]
    fn swap(&mut self, first: i64, second: i64, mut order: Array<i64>) -> VarDictionary {
        let (Some(first), Some(second)) = (Slot::new(first), Slot::new(second)) else {
            return VarDictionary::new();
        };
        self.active(|desk| desk.swap(first, second, false)).in_order(&mut order).snapshot()
    }

    /// Scrolling between columns uses only the strip, even if the viewport is in motion.
    #[func]
    fn needs_bounds(&mut self, number: i64) -> bool {
        self.state.mode != Mode::Niri || self.active(|desk| Slot::new(number).and_then(|slot| desk.frames().bounds(slot)).is_none())
    }

    /// Focus or move in the active projection. Floating clients in scrolling mode only
    /// navigate to views visible inside the viewport, never offscreen columns.
    #[func]
    #[expect(
        clippy::needless_pass_by_value,
        reason = "Godot #[func] requires owned Dictionary and Array handles"
    )]
    #[expect(
        clippy::too_many_arguments,
        reason = "Separate the typed visibility and frame snapshots from mutable desktop order"
    )]
    fn direction(
        &mut self,
        number: i64,
        step: Vector2,
        moving: bool,
        release: bool,
        bounds: AnyDictionary,
        hidden: Array<i64>,
        mut order: Array<i64>,
    ) -> VarDictionary {
        let Some(slot) = Slot::new(number) else {
            return VarDictionary::new();
        };
        self.active(|desk| {
            let mut extras = Frames::default();
            let scrolling = desk.tiles.mode == Mode::Niri;
            if !bounds.is_empty() {
                extras.entries = bounds
                    .iter_shared()
                    .filter_map(|(key, value)| {
                        let number = key.try_to::<i64>().ok()?;
                        if scrolling && hidden.contains(number) {
                            return None;
                        }
                        Some((Slot::new(number)?, value.try_to::<Rect2>().ok()?))
                    })
                    .collect();
            }
            desk.direction(slot, step, moving, release, extras)
        })
        .in_order(&mut order)
        .snapshot()
    }

    /// Toggle one client while preserving the rest of a floating desktop.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires an owned Array handle")]
    fn toggle_float(&mut self, number: i64, tiled: bool, members: AnyArray) -> VarDictionary {
        Slot::new(number)
            .map(|slot| self.state.preferences.toggle(slot, tiled, &Slot::read(&members)))
            .unwrap_or_default()
            .snapshot()
    }

    /// Schedule any layout switch or unzoom needed before flipping a split.
    #[func]
    fn prepare_flip(&mut self, number: i64, zoomed: bool) -> VarDictionary {
        Slot::new(number)
            .map(|slot| self.state.prepare_flip(slot, zoomed))
            .unwrap_or_default()
            .snapshot()
    }

    /// Act on the fresh geometry produced by the preparation phase.
    #[func]
    fn flip(&mut self, number: i64) -> VarDictionary {
        Slot::new(number)
            .map(|slot| self.active(|desk| desk.flip(slot)))
            .unwrap_or_default()
            .snapshot()
    }

    /// Restore a client's underlying layout before requesting its physical size.
    #[func]
    fn prepare_resize(&self, number: i64, zoomed: bool, snapped: bool) -> VarDictionary {
        Slot::new(number)
            .map(|slot| self.state.prepare_resize(slot, zoomed, snapped))
            .unwrap_or_default()
            .snapshot()
    }

    /// Resize the nearest eligible divider, row, column or floating client.
    #[func]
    fn resize_by(&mut self, number: i64, axis: i32, amount: f64, requested: Vector2i, original: Vector2i, room: Vector2) -> VarDictionary {
        let (Some(slot), Some(axis)) = (Slot::new(number), Axis::try_from_ord(axis)) else {
            return VarDictionary::new();
        };
        self.active(|desk| desk.resize(slot, axis, amount, ClientSize { requested, original, room }))
            .snapshot()
    }

    /// Nil skips the resize path. A numeric result always follows the regular shortcut path.
    #[func]
    fn width_delta(&mut self, number: i64, width: f64, remember: bool) -> Variant {
        Slot::new(number)
            .and_then(|slot| self.state.preferences.width_delta(slot, width, remember))
            .map_or_else(Variant::nil, |delta| delta.to_variant())
    }
}
