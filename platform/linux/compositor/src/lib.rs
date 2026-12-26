//! Private Smithay displays for applications running inside Landside.
//!
//! The game calls the stable `pb_*` interface only on its main thread. Each
//! launch has its own socket and seat. Top-level windows share that connection
//! and have independent frame clocks, render targets and focus.

#![deny(unsafe_op_in_unsafe_fn)]

mod clipboard;
mod clock;
mod cursor;
mod drag;
mod ffi;
mod frame;
#[cfg(feature = "gpu")]
mod gpu;
mod input;
mod presenter;
mod runtime;
mod shell;
mod windows;
#[cfg(feature = "xwayland")]
mod x11;

pub use frame::Dimensions;
