//! Godot calls for one persistent scrolling workspace.

use godot::builtin::{AnyArray, Array, Rect2, VarDictionary, Vector2, Vector2Axis as Axis, vdict};
use godot::global::MouseButton;
use godot::obj::EngineEnum;
use godot::prelude::{GodotClass, godot_api};

use super::super::geometry::Slot;
use super::Scrolling;
use super::pan::{Action, Button};

/// A strip retains layout state independently of the viewport's in-progress animation.
#[derive(GodotClass)]
#[class(init, base = RefCounted)]
pub(crate) struct LandsideScrolling {
    /// Workspace-local model and most recent projection.
    pub(crate) strip: Scrolling,
}

impl Action {
    /// Keep hit testing lazy so ordinary app clicks never require an extra scene traversal.
    fn snapshot(self) -> VarDictionary {
        match self {
            Self::Ignore => VarDictionary::new(),
            Self::Consume => vdict! { "consume" => true },
            Self::Capture => vdict! { "capture" => true },
            Self::Focus(slot) => vdict! { "focus" => slot.number() },
            Self::Reflow => vdict! { "reflow" => true },
            Self::Wheel { step, background_only } => {
                let mut action = vdict! { "background_only" => background_only };
                if let Some(direction) = step {
                    action.set("direction", direction);
                }
                action
            }
        }
    }
}

#[godot_api]
impl LandsideScrolling {
    /// Export columns in left-to-right order and stacked windows in top-to-bottom order.
    #[func]
    fn columns(&self) -> Array<VarDictionary> {
        self.strip
            .columns
            .iter()
            .map(|column| {
                let slots: Array<i64> = column.rows.iter().map(|row| row.slot.number()).collect();
                vdict! { "ids" => &slots, "width" => column.width }
            })
            .collect()
    }

    /// Copy the current absolute frames for inspection, including offscreen columns.
    #[func]
    fn frames(&self) -> VarDictionary {
        self.strip.frames.snapshot()
    }

    /// Return the scroll target in physical pixels.
    #[func]
    fn offset(&self) -> f64 {
        self.strip.offset
    }

    /// Apply a panning request without allowing travel beyond the outermost columns.
    #[func]
    fn set_offset(&mut self, value: f64) {
        self.strip.offset = self.clamp_offset(value);
    }

    /// A captured strip receives pointer events even over the dock or outside the clip.
    #[func]
    fn panning(&self) -> bool {
        self.strip.pan.is_some()
    }

    /// Route a button using the configured window modifier and current display sample.
    #[func]
    #[expect(
        clippy::too_many_arguments,
        reason = "Pass typed button and display fields without a dynamic Godot event lookup"
    )]
    fn button(
        &mut self,
        index: MouseButton,
        pressed: bool,
        modified: bool,
        shifted: bool,
        point: Vector2,
        density: Vector2,
        displayed: f64,
        selected: i64,
    ) -> VarDictionary {
        let button = Button {
            index,
            pressed,
            modified,
            shifted,
        };
        self.strip.button(button, point, density, displayed, Slot::new(selected)).snapshot()
    }

    /// Set and return the clamped viewport sample without allocating a command for each motion.
    #[func]
    fn pan_to(&mut self, horizontal: f64, density: f64) -> f64 {
        self.strip.pan_to(horizontal, density)
    }

    /// Release any active gesture and restore the selected window if it is still projected.
    #[func]
    fn cancel_pan(&mut self, selected: i64) -> bool {
        self.strip.cancel_pan(Slot::new(selected))
    }

    /// Project the workspace and return a fresh frame snapshot.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires owned Array handles")]
    fn layout(&mut self, room: Rect2, live: AnyArray, shown: AnyArray, focused: i64, gap: f64, minimum: Vector2) -> VarDictionary {
        self.strip
            .layout(room, &Slot::read(&live), &Slot::read(&shown), Slot::new(focused), gap, minimum);
        self.frames()
    }

    /// Limit per-frame scene updates to windows intersecting the viewport at the current offset.
    #[func]
    fn visible_ids(&self, offset: f64) -> Array<i64> {
        self.strip.visible(offset).map(Slot::number).collect()
    }

    /// Bound a proposed width for an interactive resize preview.
    #[func]
    fn fit_width(&self, width: f64) -> f64 {
        self.strip
            .viewport
            .as_ref()
            .map_or(0.0, |viewport| viewport.workspace.fit_width(width))
    }

    /// Limit the current animation sample without changing the destination.
    #[func]
    fn clamp_offset(&self, value: f64) -> f64 {
        self.strip.viewport.as_ref().map_or(0.0, |viewport| viewport.clamp_offset(value))
    }

    /// Find the smallest scroll needed to reveal a projected client.
    #[func]
    fn reveal(&self, number: i64) -> f64 {
        self.strip.reveal(Slot::new(number)).unwrap_or(self.strip.offset)
    }

    /// Choose the next visible focus after a close or a manual pan.
    #[func]
    #[expect(clippy::needless_pass_by_value, reason = "Godot #[func] requires an owned Array handle")]
    fn nearest_visible(&self, number: i64, candidates: AnyArray) -> i64 {
        let valid = Slot::read(&candidates);
        if !candidates.is_empty() && valid.is_empty() {
            return -1;
        }
        self.strip.nearest_visible(Slot::new(number), &valid).map_or(-1, Slot::number)
    }

    /// Retire a client and its row preferences.
    #[func]
    fn remove(&mut self, number: i64) {
        if let Some(slot) = Slot::new(number) {
            self.strip.remove(slot);
        }
    }

    /// Navigate only among shown rows and columns.
    #[func]
    fn neighbor(&self, number: i64, direction: Vector2) -> i64 {
        Slot::new(number)
            .and_then(|slot| self.strip.neighbor(slot, direction))
            .map_or(-1, Slot::number)
    }

    /// Exchange entire columns containing the two clients.
    #[func]
    fn move_column(&mut self, first: i64, second: i64) {
        if let (Some(first), Some(second)) = (Slot::new(first), Slot::new(second)) {
            self.strip.move_column(first, second);
        }
    }

    /// Exchange individual clients between or within columns.
    #[func]
    fn swap(&mut self, first: i64, second: i64) {
        if let (Some(first), Some(second)) = (Slot::new(first), Slot::new(second)) {
            self.strip.swap(first, second);
        }
    }

    /// Toggle a client between a stacked row and a separate column.
    #[func]
    fn toggle_stack(&mut self, number: i64) -> bool {
        Slot::new(number).is_some_and(|slot| self.strip.toggle_stack(slot))
    }

    /// Resize along one physical axis, rejecting unknown axes and missing clients.
    #[func]
    fn resize(&mut self, number: i64, axis: i32, amount: f64) -> bool {
        let (Some(slot), Some(axis)) = (Slot::new(number), Axis::try_from_ord(axis)) else {
            return false;
        };
        self.strip.resize(slot, axis, amount)
    }
}
