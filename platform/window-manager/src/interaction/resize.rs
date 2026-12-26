//! Client configure protocol. The visible frame can keep following the pointer while
//! a remote app is still drawing an older buffer.

use godot::builtin::{Rect2i, Vector2, Vector2i};

/// How the capture backend responds to a size change.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) enum Backend {
    /// Preview a native desktop resize until release.
    #[default]
    Deferred,
    /// Mirror a Mac window locally during its asynchronous resize.
    Mac,
    /// Issue throttled Wayland configures while dragging an edge.
    Nested,
}

/// A resize awaiting a client buffer, with a deadline on the display clock.
#[derive(Clone, Copy)]
struct Pending {
    /// Client dimensions, including cropped-away pixels.
    pixels: Vector2i,
    /// Last millisecond in which the reply is on time.
    deadline: i64,
}

/// Action required when a pending resize ages out.
#[derive(Debug, PartialEq, Eq)]
pub(super) struct Expired {
    /// The old buffer is still active and should be fitted again.
    pub(super) refit: bool,
    /// The client kept its previous size.
    pub(super) warn: bool,
}

/// One app's buffer and outstanding requests, retained across layout and input updates.
#[derive(Default)]
pub(super) struct Client {
    /// Native resize behavior selected once by the host.
    pub(super) backend: Backend,
    /// Full backing image dimensions, before client-side decoration cropping.
    pub(super) full: Vector2i,
    /// Source rectangle actually sampled by the shader.
    pub(super) source: Rect2i,
    /// A paused or fixed-size application must not receive interactive configures.
    pub(super) resizable: bool,
    /// Local prediction of the Mac desktop window size.
    pub(super) local: Option<Vector2i>,
    /// Last successfully dispatched live or Mac configure.
    pub(super) sent: Option<Vector2i>,
    /// Most recent configure that has no matching client buffer yet.
    pending: Option<Pending>,
    /// A fixed projection should only configure once per allocated size.
    fixed: Option<Vector2i>,
}

impl Client {
    /// Begin a fresh grant without carrying commands from the previous app.
    pub(super) fn reset(&mut self) {
        self.pending = None;
        self.sent = None;
        self.local = None;
        self.fixed = None;
    }

    /// A different monitor, chrome preference or fixed allocation may need a fresh configure.
    pub(super) fn invalidate(&mut self) {
        self.fixed = None;
    }

    /// A late reply to a previous live request must not acknowledge a newer target.
    pub(super) fn received(&mut self, full: Vector2i, source: Rect2i, resizable: bool) {
        let changed = self.full != full || self.source != source;
        self.full = full;
        self.source = source;
        self.resizable = resizable;
        if changed && source.has_area() && (self.sent.is_none() || self.requested() == Some(full)) {
            self.pending = None;
        }
    }

    /// The next observed buffer may be smaller than the requested full desktop image.
    pub(super) fn inset(&self) -> Vector2i {
        self.full - self.source.size
    }

    /// Preserve the requested dimension on hide or cancellation before an acknowledgement.
    pub(super) fn requested(&self) -> Option<Vector2i> {
        self.pending.map(|pending| pending.pixels)
    }

    /// Use the cropped, unscaled native extent, or a useful placeholder during launch.
    pub(super) fn extent(&self, predict: bool) -> Vector2 {
        if predict
            && let Some(requested) = self.requested()
            && requested != self.full
        {
            return (requested - self.inset()).to_vector2().coord_max(Vector2::ONE);
        }
        if let Some(local) = self.local {
            return local.to_vector2();
        }
        if self.source.has_area() {
            self.source.size.to_vector2()
        } else {
            Vector2::new(358.0, 240.0)
        }
    }

    /// Keep the client's protocol dimensions within the same limits as persisted placements.
    pub(super) fn fixed_target(&mut self, content: Vector2) -> Option<Vector2i> {
        if !self.resizable || !self.source.has_area() {
            return None;
        }
        let target = (content.to_vector2i() + self.inset()).clamp(Vector2i::new(64, 64), Vector2i::new(8192, 4320));
        (self.fixed.replace(target) != Some(target)).then_some(target)
    }

    /// Suppress duplicate configures while still allowing a pending resize to be undone.
    pub(super) fn needs_request(&mut self, pixels: Vector2i, refresh: bool, live: bool) -> bool {
        if self.backend == Backend::Mac {
            return self.sent != Some(pixels);
        }
        if live && self.sent == Some(pixels) {
            return false;
        }
        if !live {
            self.sent = None;
        }
        refresh || pixels != self.full || self.requested().is_some_and(|waiting| waiting != pixels)
    }

    /// Commit only successful requests, recording any dimensions substituted by the backend.
    pub(super) fn accepted(&mut self, pixels: Vector2i, live: bool, now: i64) {
        if self.backend == Backend::Mac || live {
            self.sent = Some(pixels);
        }
        if self.backend == Backend::Mac {
            return;
        }
        let wait = pixels != self.full || (live && self.pending.is_some());
        self.pending = wait.then_some(Pending {
            pixels,
            deadline: now.saturating_add(1800),
        });
    }

    /// A fixed tile keeps its allocation, even when its client declines the resize.
    pub(super) fn expire(&mut self, now: i64, fixed: bool) -> Option<Expired> {
        let pending = self.pending.filter(|pending| now > pending.deadline)?;
        self.pending = None;
        Some(Expired {
            refit: self.sent.take().is_some() || !fixed,
            warn: pending.pixels != self.full,
        })
    }
}
