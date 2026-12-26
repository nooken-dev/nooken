//! Pointer routing against the exact frame and client texture presented on the last display tick.

use godot::builtin::{Rect2, Vector2, Vector2i, real};
use godot::classes::input::CursorShape;

use super::super::motion::LandsideWindowMotion;
use super::frame::Frame;
use super::resize::{Backend, Client};

/// Event coordinates for the application, including its client-side crop.
#[derive(Debug, PartialEq)]
pub(super) struct Hit {
    /// Normalized coordinates can escape the unit square during a captured drag.
    pub(super) normalized: Vector2,
    /// Only visible, unmasked client pixels can begin a new app gesture.
    pub(super) inside: bool,
    /// Unusable coordinates retain the desktop's negative sentinel.
    pub(super) pixel: Vector2i,
}

/// Current display sample, independent of the destination frame.
#[derive(Default)]
pub(super) struct Presentation {
    /// Outer decoration rectangle after interpolation.
    pub(super) bounds: Rect2,
    /// The content has its own interpolation when a late buffer changes letterboxing.
    pub(super) display: Rect2,
}

impl Presentation {
    /// Map physical input back to the destination's decoration coordinates.
    pub(super) fn frame_point(&self, frame: &Frame, point: Vector2) -> Vector2 {
        let physical = point * frame.output.density;
        if self.bounds == frame.bounds {
            physical
        } else {
            LandsideWindowMotion::map_point(self.bounds, frame.bounds, physical)
        }
    }

    /// Route a new press to a client pixel or a captured pointer to the same app outside the frame.
    pub(super) fn hit(&self, frame: &Frame, client: &Client, point: Vector2, drag: bool, locked: bool) -> Option<Hit> {
        if !self.display.has_area() || !point.is_finite() {
            return None;
        }
        let at = self.frame_point(frame, point);
        if !drag && !frame.bounds.grow(if locked { 0.0 } else { frame.style.grip }).contains_point(at) {
            return None;
        }
        let clipped = !drag && frame.cut_corner(at, 0.0);
        if clipped && (!client.resizable || locked) {
            return None;
        }
        let physical = point * frame.output.density;
        let normalized = (physical - self.display.position) / self.display.size;
        let inside = !clipped && self.display.contains_point(physical) && (frame.border <= 0.0 || !frame.cut_corner(at, frame.border));
        let source = client.source;
        let pixel = if source.has_area() && (inside || drag) {
            let mut offset = (normalized * source.size.to_vector2()).floor().to_vector2i();
            if !drag || client.backend != Backend::Nested {
                offset = offset.clamp(Vector2i::ZERO, source.size - Vector2i::ONE);
            }
            Vector2i::new(
                source.position.x.saturating_add(offset.x),
                source.position.y.saturating_add(offset.y),
            )
        } else {
            Vector2i::new(-1, -1)
        };
        Some(Hit { normalized, inside, pixel })
    }

    /// Point at the center of a source pixel through the displayed client, including letterboxing.
    pub(super) fn point_for(&self, frame: &Frame, client: &Client, pixel: Vector2) -> Vector2 {
        if !client.source.has_area() || !self.display.has_area() {
            return Vector2::ZERO;
        }
        let normalized = (pixel + Vector2::ONE * 0.5 - client.source.position.to_vector2()) / client.source.size.to_vector2();
        (self.display.position + self.display.size * normalized) / frame.output.density
    }
}

/// Godot returns zero at the exact center of a narrow frame.
fn sign(offset: real) -> real {
    if offset == 0.0 { 0.0 } else { offset.signum() }
}

impl Frame {
    /// The desktop title hint belongs to the top edge of a titleless client.
    pub(super) fn title_hover(&self, point: Vector2, height: real) -> bool {
        let pixel = point * self.output.density;
        self.header == 0.0 && self.bounds.contains_point(pixel) && pixel.y < self.bounds.position.y + self.border + height
    }

    /// Reveal hidden title controls only at the rim, then keep them open over the panel.
    pub(super) fn show_actions(&self, point: Vector2, panel: Rect2, padding: real, visible: bool) -> bool {
        let density = self.output.density;
        let rim = Rect2::from_components(
            panel.position.x * density.x,
            self.bounds.position.y - self.style.grip,
            panel.size.x * density.x,
            self.style.grip + self.border + 2.0 * padding,
        );
        self.header == 0.0 && (rim.contains_point(point * density) || (visible && panel.contains_point(point)))
    }

    /// Match the rounded shader mask, both at the outline and inside the border.
    pub(super) fn cut_corner(&self, at: Vector2, border: real) -> bool {
        let radius = self.radius - border;
        if radius <= 0.0 {
            return false;
        }
        let inset = (at - self.bounds.position).coord_min(self.bounds.end() - at) - Vector2::ONE * border;
        if inset.x >= radius || inset.y >= radius {
            return false;
        }
        let distance = Vector2::ONE - inset / radius;
        (distance * distance).dot(distance) > 1.0
    }

    /// A titleless app can still use its top border to travel to a companion display.
    pub(super) fn on_bar(&self, at: Vector2, companion: bool) -> bool {
        (self.header > 0.0 || (self.border > 0.0 && companion))
            && at.y < self.bounds.position.y + self.border + self.header
            && self.bounds.contains_point(at)
            && !self.cut_corner(at, 0.0)
    }

    /// Keep the first and last rows of client pixels clickable. Only the title's first
    /// three pixels, the stroke, the outer grip and the masked corners resize a window.
    pub(super) fn edge_at(&self, at: Vector2, enabled: bool, companion: bool) -> Vector2 {
        if !enabled || !self.bounds.grow(self.style.grip).contains_point(at) {
            return Vector2::ZERO;
        }
        let start = self.bounds.position;
        let end = self.bounds.end();
        let center = self.bounds.center();
        if self.cut_corner(at, 0.0) {
            return Vector2::new(sign(at.x - center.x), sign(at.y - center.y));
        }
        let mut edge = Vector2::ZERO;
        if at.x < start.x + self.border {
            edge.x = -1.0;
        } else if at.x >= end.x - self.border {
            edge.x = 1.0;
        }
        if at.y < start.y + self.border + self.header.min(3.0) && !(self.header == 0.0 && self.on_bar(at, companion)) {
            edge.y = -1.0;
        } else if at.y >= end.y - self.border {
            edge.y = 1.0;
        }
        if edge.y != 0.0 && (at.x - start.x).abs().min((at.x - end.x).abs()) < 16.0 {
            edge.x = sign(at.x - center.x);
        }
        if edge.x != 0.0 && (at.y - start.y).abs().min((at.y - end.y).abs()) < 16.0 {
            edge.y = sign(at.y - center.y);
        }
        edge
    }

    /// The local Control transform has already accounted for the animated frame and density.
    pub(super) fn cursor(&self, local: Vector2, grabbed: Option<Vector2>, enabled: bool, companion: bool) -> CursorShape {
        let at = local + self.bounds.position - Vector2::ONE * self.style.grip;
        let edge = grabbed.unwrap_or_else(|| self.edge_at(at, enabled, companion));
        match (edge.x != 0.0, edge.y != 0.0) {
            (true, true) if edge.x.signum() == edge.y.signum() => CursorShape::FDIAGSIZE,
            (true, true) => CursorShape::BDIAGSIZE,
            (true, false) => CursorShape::HSIZE,
            (false, true) => CursorShape::VSIZE,
            (false, false) if grabbed.is_some() || self.on_bar(at, companion) => CursorShape::MOVE,
            (false, false) => CursorShape::ARROW,
        }
    }
}
