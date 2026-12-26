//! Translate a window's drag anchor through the outer desktop's logical display coordinates.

use godot::builtin::{Rect2, Vector2};

/// One output in the host's current topology.
pub(super) struct Display<Connector> {
    /// Stable connector name across output rearrangements.
    pub(super) connector: Connector,
    /// Full logical monitor rectangle, used to choose the destination under the pointer.
    pub(super) monitor: Rect2,
    /// Area occupied by the game on this monitor, which can be smaller than the output.
    pub(super) window: Rect2,
    /// Only visible scene windows can receive a drag.
    pub(super) viewport: Option<Rect2>,
}

/// A pointer sample expressed in the source viewport's coordinate system.
#[derive(Clone, Copy)]
pub(super) struct Drag {
    /// Canvas bounds, including any visible offset.
    pub(super) viewport: Rect2,
    /// Latest position in the source canvas, possibly outside it.
    pub(super) point: Vector2,
    /// Fraction of the dragged window under the original press.
    pub(super) anchor: Vector2,
    /// Current window extent before crossing the display boundary.
    pub(super) size: Vector2,
}

impl Drag {
    /// Resolve the preview and drop using exactly the same transformation on every pointer sample.
    pub(super) fn project<'outputs, Connector: Eq>(
        self,
        source: &Connector,
        outputs: &'outputs [Display<Connector>],
    ) -> Option<(&'outputs Connector, Rect2)> {
        if !usable(self.viewport)
            || !self.point.is_finite()
            || self.viewport.contains_point(self.point)
            || !self.anchor.is_finite()
            || !self.size.is_finite()
            || self.size.x <= 0.0
            || self.size.y <= 0.0
        {
            return None;
        }
        let origin = outputs.iter().find(|display| display.connector == *source)?.window;
        if !usable(origin) {
            return None;
        }
        let pointer = origin.position + (self.point - self.viewport.position) * origin.size / self.viewport.size;
        let destination = outputs
            .iter()
            .find(|display| display.connector != *source && usable(display.monitor) && display.monitor.contains_point(pointer))?;
        let viewport = destination.viewport?;
        let window = destination.window;
        if !usable(window) || !usable(viewport) {
            return None;
        }

        let scale = viewport.size / window.size;
        let extent = (self.size * origin.size / self.viewport.size).coord_min(window.size);
        let anchor = self.anchor.clamp(Vector2::ZERO, Vector2::ONE);
        let last = (window.end() - extent).coord_max(window.position);
        let corner = (pointer - anchor * extent).clamp(window.position, last);
        let frame = Rect2::new(viewport.position + (corner - window.position) * scale, extent * scale);
        usable(frame).then_some((&destination.connector, frame))
    }
}

/// An output being unplugged can report empty bounds for one topology update.
fn usable(rectangle: Rect2) -> bool {
    rectangle.is_finite() && rectangle.has_area() && rectangle.end().is_finite()
}
