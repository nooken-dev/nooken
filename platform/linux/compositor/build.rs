//! The compositor is dynamically loaded once per engine session.

/// Smithay installs a process-wide SIGBUS handler and a pool retirement worker.
/// Their code must remain mapped even if the engine closes its last library handle.
fn main() {
    println!("cargo:rustc-link-arg-cdylib=-Wl,-z,nodelete");
}
