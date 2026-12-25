//! Linux boundary for legacy Windows-only views and operating system services.
//! The actual Wayland app picker and frames are handled by desktop.rs. Never
//! launch an application on the parent desktop as a fallback.
use serde_json::{Value, json};

#[cfg(target_os = "linux")]
const DESK: &str = "This view requires Windows. Press F8 to open a Linux app on an island screen.";
#[cfg(target_os = "macos")]
const DESK: &str = "This view requires Windows. Press F8 to open a Mac app on an island screen.";

pub mod t3 {
    use super::*;

    #[derive(Default)]
    pub struct Dock;

    impl Dock {
        pub fn command(&mut self, _: i64, action: &str, _: &str, _: [i32; 4]) -> Result<Value, String> {
            match action {
                "leave" | "shutdown" => Ok(json!({"available":false})),
                _ => Err(DESK.into()),
            }
        }

        pub fn frame(&mut self) -> Option<(i32, i32, Vec<u8>)> {
            None
        }

        #[cfg(feature = "godot")]
        pub fn pointer(&mut self, _: i32, _: i32, _: i32, _: i32) -> bool {
            false
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn project_documents_use_safe_native_leaf_names() {
        assert!(crate::files::relative_path("src/main.rs"));

        for path in ["../../main.rs", "/etc/passwd", ".git/config", "dir//name", "C:/bad"] {
            assert!(!crate::files::relative_path(path));
        }
    }
}
