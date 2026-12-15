//! Linux boundary for legacy Windows-only views and operating system services.
//! The actual Wayland app picker and frames are handled by desktop.rs. Never
//! launch an application on the parent desktop as a fallback.
use serde_json::{Value, json};
use std::{convert::Infallible, path::Path};

const DESK: &str = "This view requires Windows. Press F8 to open a Linux app on an island screen.";

pub mod web {
    use super::*;

    pub fn is_http(s: &str) -> bool {
        url::Url::parse(s).is_ok_and(|url| {
            matches!(url.scheme(), "http" | "https")
                && url.has_host()
                && url.username().is_empty()
                && url.password().is_none()
        })
    }

    #[derive(Default)]
    pub struct Browser;

    impl Browser {
        pub fn command(
            &mut self,
            _: &Path,
            _: i64,
            action: &str,
            _: &str,
            _: [i32; 4],
        ) -> Result<Value, String> {
            match action {
                // The island sends preferences on boot. Report the empty
                // session so the UI can close without changing saved tabs.
                "provider" | "zooms" | "status" | "hide" | "shutdown" => Ok(json!({
                    "available":false,"events":[],"tabs":[],"visible":false,
                    "current":0,"workspace":"","pip":null,"downloads":[]
                })),
                _ => Err(DESK.into()),
            }
        }

        pub fn presented_view(&self) -> Option<Infallible> {
            None
        }

        pub fn photo_view(&self, _: &str, _: i64, _: &str) -> Option<Infallible> {
            None
        }
    }
}

pub mod workbench {
    use super::*;

    pub fn relative_path(path: &str) -> bool {
        !path.is_empty()
            && path.len() <= 4096
            && path
                .split('/')
                .all(|name| crate::files::safe_leaf(name) && !name.eq_ignore_ascii_case(".git"))
    }

    #[derive(Default)]
    pub struct Workbench;

    impl Workbench {
        pub fn command(
            &mut self,
            _: &Path,
            _: i64,
            action: &str,
            _: &str,
            _: [i32; 4],
        ) -> Result<Value, String> {
            match action {
                "available-drafts" => Ok(json!({"available":[]})),
                "hide" | "shutdown" | "status" => Ok(json!({
                    "available":false,"visible":false,"terminal":false,"events":[]
                })),
                _ => Err(DESK.into()),
            }
        }

        pub fn presented_view(&self) -> Option<Infallible> {
            None
        }
    }
}

pub mod reader {
    // The fixed Windows PDF reader and editor use the same GDScript
    // lifecycle calls and both require a native WebView2 control.
    pub type Reader = super::workbench::Workbench;
}

pub mod t3 {
    use super::*;

    #[derive(Default)]
    pub struct Dock;

    impl Dock {
        pub fn command(
            &mut self,
            _: i64,
            action: &str,
            _: &str,
            _: [i32; 4],
        ) -> Result<Value, String> {
            match action {
                "leave" | "shutdown" => Ok(json!({"available":false})),
                _ => Err(DESK.into()),
            }
        }

        pub fn frame(&mut self) -> Option<(i32, i32, Vec<u8>)> {
            None
        }

        pub fn pointer(&mut self, _: i32, _: i32, _: i32, _: i32) -> bool {
            false
        }
    }
}

pub mod display {
    use super::*;

    #[derive(Default)]
    pub struct Display;

    impl Display {
        pub fn submit(&mut self, _: Option<Infallible>) -> Result<Value, String> {
            Err(DESK.into())
        }

        pub fn photograph(&mut self, _: Option<Infallible>) -> Result<Value, String> {
            Err(DESK.into())
        }

        pub fn poll(&mut self) -> Vec<u8> {
            Vec::new()
        }

        pub fn cancel(&mut self) {}
    }
}

pub mod drawer {
    use super::*;

    pub fn execute(_: &crate::jobs::Context, _: &Path, _: &Value) -> Result<Value, String> {
        Err("The Windows project drawer is unavailable on Linux.".into())
    }
}

pub mod handoff {
    use super::*;

    pub fn send(_: &Path, _: &str, _: &str) -> Result<Value, String> {
        Err("Drag-out to Windows is unavailable. Use Export to save a copy.".into())
    }
}

pub mod smarthome {
    use super::*;

    pub fn execute(_: &Path, _: &Value) -> Result<Value, String> {
        Err("Home Assistant pairing requires the Windows credential store.".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn native_views_do_not_claim_to_open() {
        let mut browser = web::Browser;
        let call = |browser: &mut web::Browser, action| {
            browser.command(Path::new("/"), 0, action, "", [0; 4])
        };
        let initial = call(&mut browser, "zooms").unwrap();
        assert_eq!(initial["visible"], false);
        assert_eq!(initial["tabs"], json!([]));
        assert!(call(&mut browser, "workspace").is_err());
        assert!(call(&mut browser, "new").is_err());
    }

    #[test]
    fn project_documents_use_safe_native_leaf_names() {
        assert!(workbench::relative_path("src/main.rs"));
        for path in [
            "../../main.rs",
            "/etc/passwd",
            ".git/config",
            "dir//name",
            "C:/bad",
        ] {
            assert!(!workbench::relative_path(path));
        }
    }
}
