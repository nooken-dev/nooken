//! One pointer grab, including its saved allocation and the resize protocol active at the press.

use godot::builtin::{GString, Rect2, Vector2, Vector2i};
use godot::global::MouseButton;
use godot::prelude::GodotConvert;

use super::super::motion::LandsideWindowMotion;
use super::frame::{Frame, Retain};
use super::resize::{Backend, Client};

/// The same gesture can translate a floating client, swap a tile or first detach a snap.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Route {
    /// Standalone capture or a dialog that does not belong to the desktop.
    Standalone,
    /// A managed window can snap to a display edge or move between displays.
    Floating,
    /// A tile stays in its allocation while the workspace previews an exchange.
    Tile,
    /// The initial press has not yet crossed the threshold to restore a maximized window.
    Restore,
}

/// Fields that must survive the synchronous reflow when restoring a maximized client.
#[derive(Clone, Copy)]
pub(super) struct Press {
    /// Physical pixel under the pointer at press time.
    pub(super) at: Vector2,
    /// Signed resize axes, or zero for a translation.
    pub(super) edge: Vector2,
    /// Only the initiating button may end this grab.
    pub(super) button: MouseButton,
}

/// Protocol state local to one resize gesture.
enum Resize {
    /// Only the outline follows the pointer.
    Outline,
    /// The Mac preview remains interactive while its external app catches up.
    Mac {
        /// Local image to reinstate on cancellation.
        original: Option<Vector2i>,
        /// Earliest time for another configure.
        next: i64,
    },
    /// The live client receives throttled configures while the frame follows every input event.
    Live {
        /// Full size to restore if the player cancels.
        original: Vector2i,
        /// Keep initial cropping even if a late buffer changes the client decorations.
        inset: Vector2i,
        /// Earliest time for another configure.
        next: i64,
    },
}

/// One scene operation for the current input sample. No engine callbacks run inside a grab update.
#[derive(Debug, PartialEq, Eq, GodotConvert)]
#[godot(via = GString)]
pub(super) enum Step {
    /// No presentation work is needed.
    Idle,
    /// Detach the tile, preserve the pointer anchor and reapply this input sample.
    Restore,
    /// Translate the floating frame.
    Move,
    /// Preview a tile exchange without changing its position.
    Swap,
    /// Repaint the outline with the proposed size.
    Outline,
    /// Fit the newest live preview and schedule a configure.
    Live,
    /// Refresh the local Mac image without configuring the remote client.
    Mac,
    /// Refresh and configure the remote Mac client.
    MacSend,
}

/// Request returned when a pointer releases or cancels a resize.
#[derive(Debug, PartialEq, Eq)]
pub(super) struct Request {
    /// Full native image size.
    pub(super) pixels: Vector2i,
    /// The nested backend preserves earlier in-flight sizes until acknowledged.
    pub(super) live: bool,
}

/// Terminal operation for the host after the grab has been released.
#[derive(Debug, PartialEq)]
pub(super) enum Release {
    /// A title press may be a click or a deliberate move.
    Title {
        /// Original position to remember before a snap.
        origin: Vector2,
        /// Normalized pointer grip for cross-display drops.
        anchor: Vector2,
        /// The desktop should commit its snap or tile preview.
        moved: bool,
        /// Only the destination workspace can exchange tiles.
        tile: bool,
        /// An intentional move takes precedence over temporary centering.
        unpin: bool,
    },
    /// No client configure or placement state needs to change.
    Unchanged,
    /// The pointer returned to the initial size after one or more live updates.
    Revert(Option<Vector2i>),
    /// Save the final size even when it falls inside the live throttle interval.
    Resize(Vector2, Request),
}

/// An aborted title or resize gesture restores the pre-gesture placement.
pub(super) struct Cancellation {
    /// Previous tile or empty floating allocation.
    pub(super) allocated: Rect2,
    /// Physical position before the drag began.
    pub(super) at: Vector2,
    /// Some clients need a local refit even if no configure reached the backend.
    pub(super) refit: bool,
    /// Roll back the remote client only if it received a configure.
    pub(super) request: Option<Request>,
}

/// An active pointer operation. Dropping it releases all gesture-specific deadlines.
pub(super) struct Grab {
    /// Initiating event.
    pub(super) press: Press,
    /// Last proposed frame, independent of the currently displayed client.
    pub(super) preview: Rect2,
    /// Initial display-space pointer reference.
    pub(super) from: Rect2,
    /// Layout to restore before cancelling a resize.
    allocation: Rect2,
    /// Behavior selected from the workspace state at press time.
    route: Route,
    /// A title gesture acquires motion only after crossing the threshold once.
    moved: bool,
    /// Title grabs have no resize protocol.
    resize: Option<Resize>,
}

impl Grab {
    /// Snapshot the exact frame and pending client size that the user grabbed.
    pub(super) fn begin(press: Press, route: Route, frame: &Frame, presented: Rect2, client: &mut Client) -> Self {
        if client.backend == Backend::Mac {
            client.sent = None;
        }
        let resize = if press.edge == Vector2::ZERO {
            None
        } else {
            Some(match client.backend {
                Backend::Mac => Resize::Mac {
                    original: client.local,
                    next: 0,
                },
                Backend::Nested if route != Route::Restore => {
                    let requested = client.requested();
                    if requested.is_none() {
                        client.sent = None;
                    }
                    Resize::Live {
                        original: requested.unwrap_or(client.full),
                        inset: client.inset(),
                        next: 0,
                    }
                }
                Backend::Deferred | Backend::Nested => Resize::Outline,
            })
        };
        Self {
            press,
            preview: frame.bounds,
            from: if route == Route::Restore { presented } else { frame.bounds },
            allocation: frame.output.allocated,
            route,
            moved: false,
            resize,
        }
    }

    /// The grab point stays attached to the same relative position when the frame changes size.
    pub(super) fn anchor(&self) -> Vector2 {
        LandsideWindowMotion::anchor(self.from, self.press.at)
    }

    /// Retain the last proposed size during asynchronous buffer and monitor updates.
    pub(super) fn retain(&self) -> Retain {
        match self.resize {
            Some(Resize::Live { .. }) => Retain::Live(self.preview),
            Some(_) => Retain::Resize(self.preview),
            None => Retain::Position,
        }
    }

    /// A nested resize owns a timer, unlike a title gesture or a pending restore.
    pub(super) fn live(&self) -> bool {
        matches!(self.resize, Some(Resize::Live { .. }))
    }

    /// Apply a new sample relative to the original press. Repeated samples never accumulate drift.
    pub(super) fn advance(&mut self, at: Vector2, now: i64, frame: &Frame, client: &mut Client) -> Step {
        let delta = (at - self.press.at).round();
        let crossed = delta.length_squared() >= 9.0;
        if self.route == Route::Restore {
            return if crossed { Step::Restore } else { Step::Idle };
        }
        let Some(resize) = &mut self.resize else {
            if self.route != Route::Standalone {
                if !self.moved && !crossed {
                    return Step::Idle;
                }
                self.moved = true;
            }
            if self.route == Route::Tile {
                return Step::Swap;
            }
            self.preview.position = self.from.position + delta;
            return Step::Move;
        };
        let minimum = Vector2::new(160.0, 90.0) + frame.decoration();
        let proposed = LandsideWindowMotion::resize_frame(self.from, self.press.edge, delta, frame.room, minimum);
        let changed = proposed != self.preview;
        self.preview = proposed;
        match resize {
            Resize::Live { .. } => {
                if changed {
                    Step::Live
                } else {
                    Step::Idle
                }
            }
            Resize::Mac { next, .. } if proposed != self.from || client.sent.is_some() => {
                let size = frame.client_size(proposed, client.inset());
                client.local = Some(size);
                if now >= *next && Some(size) != client.sent {
                    *next = now.saturating_add(50);
                    Step::MacSend
                } else {
                    Step::Mac
                }
            }
            Resize::Mac { .. } | Resize::Outline => Step::Outline,
        }
    }

    /// Return zero to configure now, or the remaining delay when a timer fires early.
    pub(super) fn delay(&mut self, now: i64) -> Option<i64> {
        let Resize::Live { next, .. } = self.resize.as_mut()? else {
            return None;
        };
        let delay = next.saturating_sub(now).max(0);
        if delay == 0 {
            *next = now.saturating_add(33);
        }
        Some(delay)
    }

    /// Use the same crop correction from the first live configure through the final release.
    pub(super) fn pixels(&self, frame: &Frame, client: &Client) -> Vector2i {
        let inset = if let Some(Resize::Live { inset, .. }) = self.resize {
            inset
        } else {
            client.inset()
        };
        frame.client_size(self.preview, inset)
    }

    /// End the gesture before any synchronous host action can cause another reflow.
    pub(super) fn release(self, frame: &Frame, client: &Client) -> Release {
        match self.resize {
            None => {
                let tile = self.route == Route::Tile;
                Release::Title {
                    origin: self.from.position,
                    anchor: self.anchor(),
                    moved: self.moved,
                    tile,
                    unpin: !tile && self.route != Route::Restore && (self.moved || frame.bounds.position != self.from.position),
                }
            }
            // During a zoom transition the displayed and destination frames already differ.
            // That difference alone must never count as crossing the restore threshold.
            Some(_) if self.route == Route::Restore => Release::Unchanged,
            Some(Resize::Live { original, .. }) if self.preview == self.from => {
                Release::Revert(client.sent.filter(|sent| *sent != original).map(|_| original))
            }
            Some(_) if self.preview != self.from || (client.backend == Backend::Mac && client.sent.is_some()) => Release::Resize(
                self.preview.position,
                Request {
                    pixels: self.pixels(frame, client),
                    live: self.live(),
                },
            ),
            Some(_) => Release::Unchanged,
        }
    }

    /// Escape restores only changes actually sent to the remote application.
    pub(super) fn cancel(self, frame: &Frame, client: &mut Client) -> Cancellation {
        let refit = matches!(self.resize, Some(Resize::Mac { .. } | Resize::Live { .. }));
        let request = match self.resize {
            Some(Resize::Mac { original, .. }) => {
                client.local = original;
                client.sent.map(|_| Request {
                    pixels: frame.client_size(self.from, client.inset()),
                    live: false,
                })
            }
            Some(Resize::Live { original, .. }) => client.sent.filter(|sent| *sent != original).map(|_| Request {
                pixels: original,
                live: true,
            }),
            Some(Resize::Outline) | None => None,
        };
        Cancellation {
            allocated: self.allocation,
            at: if self.route == Route::Restore {
                self.allocation.position
            } else {
                self.from.position
            },
            refit,
            request,
        }
    }
}
