//! Builder recipes supplied by a bundled extension.

use serde::Serialize;

/// Search and layout data that the host uses to populate a Builder collection.
#[derive(Clone, Copy, Debug, Serialize)]
pub struct BuilderCollection {
    /// Space-separated terms that match the whole collection.
    pub terms: &'static str,
    /// Additional space-separated search terms by stable object kind.
    pub search: &'static [(&'static str, &'static str)],
    /// Layouts in Builder display order.
    pub layouts: &'static [BuilderLayout],
}

/// One preset in a Builder collection.
#[derive(Clone, Copy, Debug, Serialize)]
pub struct BuilderLayout {
    /// Stable layout and portrait ID.
    pub id: &'static str,
    /// Pieces in placement order. A support must precede its mounted pieces.
    pub pieces: &'static [BuilderPiece],
}

/// One placement in a Builder layout.
#[derive(Clone, Copy, Debug, Serialize)]
pub struct BuilderPiece {
    /// Stable object kind from the host catalog.
    pub kind: &'static str,
    /// Horizontal offset from the layout origin in thousandths of a world unit.
    pub x: i32,
    /// Depth offset from the layout origin in thousandths of a world unit.
    pub z: i32,
    /// Rotation around the vertical axis in milliradians.
    pub yaw: i32,
    /// Earlier piece index when mounted on another piece.
    pub support: Option<usize>,
}
