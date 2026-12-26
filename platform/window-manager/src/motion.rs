//! Display-time window motion and pointer geometry in physical desktop pixels.
//!
//! Clients configure once at the destination. Only the transform of the texture and
//! its input surface follows the curve. The offset is relative to the destination,
//! so a scroll or pointer grab translates the whole path without starting it over.

use std::array;
use std::time::Duration;

use godot::builtin::RealConv;
use godot::prelude::*;

/// A cubic Hermite curve with a stationary endpoint. Each axis has its own starting
/// velocity, but the clock is shared so edges and corners arrive together.
struct Transition<const AXES: usize> {
    /// Time of the most recent change of destination on the display clock.
    started_at: i64,
    /// Positive length of the transition, independent of game time.
    duration: Duration,
    /// Last presented value minus the destination.
    displacement: [f64; AXES],
    /// Initial velocity multiplied by the length of this transition.
    tangent: [f64; AXES],
}

impl<const AXES: usize> Transition<AXES> {
    /// Start at the last presented value. Preserve velocity on retarget, limited to
    /// the monotone range of the new curve so a reversal never overshoots.
    fn begin(previous: Option<&Self>, displacement: [f64; AXES], now: i64, seconds: f64) -> Option<Self> {
        let duration = Duration::try_from_secs_f64(seconds).ok()?;
        if duration.is_zero() || !displacement.iter().all(|value| value.is_finite()) || displacement.iter().all(|value| *value == 0.0) {
            return None;
        }

        let mut tangent = displacement.map(|offset| -3.0 * offset);
        if let Some(previous) = previous
            && let Some(progress) = previous.progress(now)
        {
            let time_scale = duration.div_duration_f64(previous.duration);
            for (axis, limit) in tangent.iter_mut().enumerate() {
                if previous.displacement[axis] != 0.0 {
                    let velocity = previous.velocity(axis, progress) * time_scale;
                    *limit = velocity.clamp(limit.min(0.0), limit.max(0.0));
                }
            }
        }
        Some(Self {
            started_at: now,
            duration,
            displacement,
            tangent,
        })
    }

    /// Measure time on the display clock, treating earlier samples as the first tick.
    fn elapsed(&self, now: i64) -> Duration {
        Duration::from_micros(now.max(self.started_at).abs_diff(self.started_at))
    }

    /// Return a fraction in [0, 1) while moving. A missed deadline always lands
    /// exactly on the destination, even after a long pause in rendering.
    fn progress(&self, now: i64) -> Option<f64> {
        let elapsed = self.elapsed(now);
        (elapsed < self.duration).then(|| elapsed.div_duration_f64(self.duration))
    }

    /// Differentiate the offset with respect to normalized time for retargeting.
    fn velocity(&self, axis: usize, progress: f64) -> f64 {
        (1.0 - progress) * ((1.0 - 3.0 * progress) * self.tangent[axis] - 6.0 * progress * self.displacement[axis])
    }

    /// Sample without integrating frame deltas. A fresh transition simplifies to
    /// cubic ease-out. A reversal starts from rest and smoothly gathers speed.
    fn sample(&self, now: i64) -> Option<[f64; AXES]> {
        let progress = self.progress(now)?;
        let remaining = (1.0 - progress).powi(2);
        Some(array::from_fn(|axis| {
            remaining * ((1.0 + 2.0 * progress) * self.displacement[axis] + progress * self.tangent[axis])
        }))
    }
}

impl Transition<4> {
    /// Interpolate position and size independently for each rectangle.
    fn rectangle(previous: Option<&Self>, first: Rect2, target: Rect2, now: i64, seconds: f64) -> Option<Self> {
        if !first.has_area() || !target.has_area() {
            return None;
        }
        let displacement = [
            f64::from(first.position.x) - f64::from(target.position.x),
            f64::from(first.position.y) - f64::from(target.position.y),
            f64::from(first.size.x) - f64::from(target.size.x),
            f64::from(first.size.y) - f64::from(target.size.y),
        ];
        Self::begin(previous, displacement, now, seconds)
    }

    /// Keep subpixel precision across interrupts by rounding only after the offset has been applied.
    fn rectangle_at(movement: Option<&Self>, now: i64, target: Rect2) -> Rect2 {
        let Some([horizontal, vertical, width, height]) = movement.and_then(|movement| movement.sample(now)) else {
            return target;
        };
        Rect2::new(
            Vector2::new(
                real::from_f64(f64::from(target.position.x) + horizontal),
                real::from_f64(f64::from(target.position.y) + vertical),
            ),
            Vector2::new(
                real::from_f64(f64::from(target.size.x) + width),
                real::from_f64(f64::from(target.size.y) + height),
            )
            .coord_max(Vector2::ONE),
        )
    }
}

/// Presentation of one client, independent of the renderer and resize protocol.
#[derive(Default, GodotClass)]
#[class(base=RefCounted, init)]
pub(super) struct LandsideWindowMotion {
    /// Outer frame, including title and border.
    movement: Option<Transition<4>>,
    /// Visible client texture, accounting for letterboxing and late buffer changes.
    content: Option<Transition<4>>,
}

#[godot_api]
impl LandsideWindowMotion {
    /// Start or interrupt a frame transition. False means present the destination immediately.
    #[func]
    fn begin_frame(&mut self, first: Rect2, target: Rect2, now: i64, seconds: f64) -> bool {
        self.movement = Transition::rectangle(self.movement.as_ref(), first, target, now, seconds);
        if self.movement.is_none() {
            self.content = None;
        }
        self.movement.is_some()
    }

    /// Read the transform at the supplied microsecond tick with the latest pan applied.
    #[func]
    fn frame_at(&self, now: i64, target: Rect2) -> Rect2 {
        Transition::rectangle_at(self.movement.as_ref(), now, target)
    }

    /// Fit a new client buffer without restarting or extending the outer frame transition.
    #[func]
    fn begin_content(&mut self, first: Rect2, target: Rect2, now: i64) {
        self.content = self.movement.as_ref().and_then(|movement| {
            let remaining = movement.duration.saturating_sub(movement.elapsed(now));
            Transition::rectangle(self.content.as_ref(), first, target, now, remaining.as_secs_f64())
        });
    }

    /// Read the texture rectangle in the same physical coordinates as the outer frame.
    #[func]
    fn content_at(&self, now: i64, target: Rect2) -> Rect2 {
        Transition::rectangle_at(self.content.as_ref(), now, target)
    }

    /// Drop all residual velocity when hidden, captured or placed directly.
    #[func]
    fn stop(&mut self) {
        self.movement = None;
        self.content = None;
    }

    /// Transform input in either direction using the exact frame that was drawn.
    /// A grabbed pointer may travel beyond the content bounds.
    #[func]
    pub(super) fn map_point(source: Rect2, destination: Rect2, point: Vector2) -> Vector2 {
        if !source.has_area() {
            return destination.position;
        }
        destination.position + (point - source.position) * destination.size / source.size
    }

    /// Keep the same relative title-bar grip when a tile restores its floating size.
    #[func]
    pub(super) fn anchor(frame: Rect2, point: Vector2) -> Vector2 {
        Self::map_point(frame, Rect2::new(Vector2::ZERO, Vector2::ONE), point).clamp(Vector2::ZERO, Vector2::ONE)
    }

    /// Align floating windows to physical pixels and pin oversized clients to the work area origin.
    #[func]
    pub(super) fn clamp_position(position: Vector2, size: Vector2, room: Rect2) -> Vector2 {
        if !room.is_finite() || !size.is_finite() {
            return position;
        }
        position.round().clamp(room.position, (room.end() - size).coord_max(room.position))
    }

    /// Move the edges selected by the signed direction vector. Keep the opposite
    /// edges still unless a monitor change has put them outside the available room.
    #[func]
    pub(super) fn resize_frame(original: Rect2, edge: Vector2, delta: Vector2, room: Rect2, minimum: Vector2) -> Rect2 {
        if !room.has_area() || !room.is_finite() || !original.is_finite() || !edge.is_finite() || !delta.is_finite() || !minimum.is_finite()
        {
            return original;
        }
        let minimum = minimum.coord_max(Vector2::ONE).coord_min(room.size);
        let farthest = original.end().coord_min(room.end()) - minimum;
        let start =
            (original.position + edge.coord_min(Vector2::ZERO).abs() * delta).clamp(room.position, farthest.coord_max(room.position));
        let end = (original.end() + edge.coord_max(Vector2::ZERO) * delta).clamp((start + minimum).coord_min(room.end()), room.end());
        Rect2::new(start, end - start)
    }
}

/// One horizontal strip. The layout and saved workspace always own the final offset.
#[derive(Default, GodotClass)]
#[class(base=RefCounted, init)]
struct LandsideScrollMotion {
    /// Resting offset of the focused column.
    destination: f64,
    /// Signed distance from the displayed strip to its resting offset.
    movement: Option<Transition<1>>,
}

#[godot_api]
impl LandsideScrollMotion {
    /// Begin from the current drawing offset, including during a rapid focus change.
    #[func]
    fn begin_scroll(&mut self, current: f64, target: f64, now: i64, seconds: f64) -> bool {
        self.destination = target;
        self.movement = Transition::begin(self.movement.as_ref(), [current - target], now, seconds);
        self.movement.is_some()
    }

    /// Sample the strip on the same display clock used for window motion.
    #[func]
    fn offset_at(&self, now: i64) -> f64 {
        let Some([offset]) = self.movement.as_ref().and_then(|movement| movement.sample(now)) else {
            return self.destination;
        };
        self.destination + offset
    }

    /// End a focus animation when a direct gesture takes control.
    #[func]
    fn stop(&mut self) {
        self.movement = None;
    }
}

#[cfg(test)]
mod tests;
