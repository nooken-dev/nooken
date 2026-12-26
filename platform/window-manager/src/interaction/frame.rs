//! Physical frame, decorations and letterboxed client geometry for one window.

use godot::builtin::{RealConv, Rect2, Vector2, Vector2i, real};

use super::super::motion::LandsideWindowMotion;
use super::resize::Client;

/// Live appearance settings expressed in physical pixels.
#[derive(Default)]
pub(super) struct Style {
    /// Thickness of the invisible resize gutter.
    pub(super) grip: real,
    /// Base title height and cap at elevated pixel density.
    pub(super) title: Vector2,
    /// Whether the managed desktop displays title controls.
    pub(super) show_title: bool,
    /// Configured stroke width, zero when hidden.
    pub(super) border: real,
    /// Managed desktop corner radius.
    pub(super) radius: real,
    /// The standalone capture radius is relative to the scaled title row.
    pub(super) fraction: real,
}

/// A fullscreen window suppresses decorations even in a decorated workspace.
#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub(super) enum Chrome {
    /// Standalone native desktop capture.
    #[default]
    Capture,
    /// Managed app or settings preview.
    Managed,
    /// Exclusive workspace client.
    Fullscreen,
}

/// Variables sampled once per refit, independent of texture presentation.
#[derive(Default)]
pub(super) struct Output {
    /// Fixed destination, or an empty rectangle for a floating client.
    pub(super) allocated: Rect2,
    /// Physical display pixels per canvas coordinate.
    pub(super) density: Vector2,
    /// Decoration policy for this host.
    pub(super) chrome: Chrome,
    /// Width that fits the host's current title controls without scaling.
    pub(super) design_width: real,
    /// A click on the island can temporarily center a standalone capture.
    pub(super) centered: bool,
}

/// How a live gesture influences an intervening client or monitor update.
#[derive(Default)]
pub(super) enum Retain {
    /// Normal placement from allocation or floating preferences.
    #[default]
    None,
    /// Retain the most recent translated position.
    Position,
    /// A remote desktop already has a predicted local size.
    Resize(Rect2),
    /// The current Wayland preview owns both size and position.
    Live(Rect2),
}

/// Geometry inputs for one layout pass.
pub(super) struct Fit {
    /// Work area after dock reservations and margins.
    pub(super) room: Rect2,
    /// Per-client physical placement, when previously moved.
    pub(super) saved: Option<Vector2>,
    /// Active gesture to preserve across a late client frame.
    pub(super) retain: Retain,
    /// Crop the top-left of the preview to show unscaled pixels.
    pub(super) actual: bool,
    /// Hidden views do not predict a pending request.
    pub(super) visible: bool,
}

/// Final frame geometry before applying the display-time transition.
#[derive(Default)]
pub(super) struct Frame {
    /// Last appearance settings received from the host.
    pub(super) style: Style,
    /// Most recently fitted output.
    pub(super) output: Output,
    /// Work area for the current projection. Display, dock and margin changes all trigger a refit.
    pub(super) room: Rect2,
    /// Outer frame excluding its resize gutter.
    pub(super) bounds: Rect2,
    /// Visible letterboxed client in physical display pixels.
    pub(super) display: Rect2,
    /// Actual title height after fitting the work area.
    pub(super) header: real,
    /// Stroke fitted around the client and title.
    pub(super) border: real,
    /// Radius of the shader's outer cubic curve.
    pub(super) radius: real,
}

impl Frame {
    /// Combined height and width taken by exterior decoration.
    pub(super) fn decoration(&self) -> Vector2 {
        Vector2::new(2.0 * self.border, 2.0 * self.border + self.header)
    }

    /// The available content rectangle can exceed the visible letterboxed texture.
    pub(super) fn content(&self, bounds: Rect2) -> Rect2 {
        Rect2::new(
            bounds.position + Vector2::new(self.border, self.border + self.header),
            bounds.size - self.decoration(),
        )
    }

    /// Lay out the stroke and title while reserving a client pixel on both axes.
    fn decorate(&mut self, available: Vector2) -> real {
        let title = self.style.title;
        let scaled = real::from_f64((f64::from(title.x) * f64::from(self.output.density.y)).round());
        let height = scaled.max(title.x).min(title.x.max(title.y));
        let show = match self.output.chrome {
            Chrome::Capture => true,
            Chrome::Managed => self.style.show_title,
            Chrome::Fullscreen => false,
        };
        self.header = if show { height.min((available.y - 1.0).max(0.0)) } else { 0.0 };
        self.border = if self.output.chrome == Chrome::Managed {
            let limit = ((available.x.min(available.y - self.header) - 1.0) * 0.5).floor();
            self.style.border.round().clamp(0.0, limit.max(0.0))
        } else {
            0.0
        };
        height
    }

    /// Never upscale a fixed-size client. Round both axes once, after applying the same ratio.
    fn extent(&self, native: Vector2, actual: bool) -> Vector2 {
        let room = self.content(self.bounds).size.coord_max(Vector2::ONE);
        if actual {
            return native.coord_min(room.floor());
        }
        let scale = (f64::from(room.x) / f64::from(native.x))
            .min(f64::from(room.y) / f64::from(native.y))
            .min(1.0);
        (native * real::from_f64(scale)).round().coord_max(Vector2::ONE)
    }

    /// Recompute the final frame and return a new fixed-size configure only when required.
    pub(super) fn fit(&mut self, request: &Fit, client: &mut Client) -> Option<Vector2i> {
        self.room = request.room;
        let tile = self.output.allocated;
        let fixed = tile.has_area() && !matches!(request.retain, Retain::Live(_));
        self.bounds.size = if fixed { tile.size } else { request.room.size };
        let height = self.decorate(self.bounds.size);
        let native = match request.retain {
            Retain::Live(preview) => self.content(preview).size.coord_max(Vector2::ONE),
            _ => client.extent(!fixed && request.visible),
        };
        self.display.size = self.extent(native, request.actual);
        if request.actual {
            client.source.size = self.display.size.to_vector2i();
        }
        if !fixed {
            let mut content = self.display.size;
            if self.output.chrome == Chrome::Capture {
                content.x = content.x.max(144.0);
            }
            self.bounds.size = content + self.decoration();
        }

        let center = (request.room.center() - self.bounds.size * 0.5).round();
        let at = match request.retain {
            Retain::Position => self.bounds.position,
            Retain::Resize(preview) | Retain::Live(preview) => preview.position,
            Retain::None if self.output.centered && self.output.chrome != Chrome::Fullscreen => center,
            Retain::None if fixed => tile.position,
            Retain::None => request.saved.unwrap_or(center),
        };
        self.place(at);

        let size = self.bounds.size;
        let radius = match self.output.chrome {
            Chrome::Capture => height * self.style.fraction * (size.x / self.output.design_width.max(1.0)).min(1.0),
            Chrome::Managed => self.style.radius,
            Chrome::Fullscreen => 0.0,
        };
        self.radius = radius.min(size.x.min(size.y) * 0.5);
        if fixed {
            client.fixed_target(self.content(tile).size)
        } else {
            None
        }
    }

    /// Animate toward the agreed content area instead of animating toward an old,
    /// letterboxed buffer and then restarting the animation on its first new commit.
    /// Keep native fitting for clients with size constraints and clamped requests.
    pub(super) fn display_for(&self, client: &Client) -> Rect2 {
        if self.output.allocated.has_area() && client.projects_tile() {
            let area = self.content(self.bounds);
            if Some(area.size.to_vector2i() + client.inset()) == client.requested() {
                return area;
            }
        }
        self.display
    }

    /// Scrolling translates fitted clients without reconfiguring or recomputing their size.
    pub(super) fn place(&mut self, at: Vector2) {
        self.bounds.position = if self.output.allocated.has_area() {
            at.round()
        } else if self.output.chrome == Chrome::Fullscreen {
            Vector2::ZERO
        } else {
            LandsideWindowMotion::clamp_position(at, self.bounds.size, self.room)
        };
        let content = self.content(self.bounds);
        self.display.position = content.position + ((content.size - self.display.size) * 0.5).floor();
    }

    /// Account for the title and capture fringe removed from the full native image.
    pub(super) fn client_size(&self, bounds: Rect2, inset: Vector2i) -> Vector2i {
        self.content(bounds).size.to_vector2i() + inset
    }

    /// Match the shader's cubic corner at the top of the clickable button row.
    pub(super) fn title_margin(&self, inset: f64, button_inset: f64) -> f64 {
        let radius = f64::from((self.radius - self.border).max(0.0));
        let rise = (radius - inset).max(0.0);
        let gap = radius - (radius.powi(3) - rise.powi(3)).cbrt();
        f64::from(self.border) + button_inset.max(gap.ceil())
    }
}
