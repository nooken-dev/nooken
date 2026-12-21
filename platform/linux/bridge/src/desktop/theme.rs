//! Appearance belongs to one running island, never to the parent desktop.
use super::{Desktop, files};
use serde_json::{Value, json};
use std::process::Command;

#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub(super) enum Theme {
    #[default]
    System,
    Dark,
    Light,
}

// Keep terminal, Codex and OpenCode shells on their existing session bus.
// They receive launch hints and retain their own terminal palettes.
pub(super) fn use_portal(kind: &str, installed: bool) -> bool {
    (installed
        || matches!(
            kind,
            "chrome"
                | "firefox"
                | "t3"
                | "nautilus"
                | "editor"
                | "calculator"
                | "demo"
                | "animation"
        ))
        && std::env::var("PUFFIN_SERVE").as_deref() != Ok("1")
        && files::app_portal_available()
}

impl Theme {
    pub(super) fn configure(self, cmd: &mut Command, portal: bool) {
        let (mode, gtk, qt) = match self {
            Self::Dark => ("dark", "Adwaita:dark", "Dark"),
            Self::Light => ("light", "Adwaita:light", "Light"),
            Self::System => ("system", "", ""),
        };
        cmd.env_remove("PUFFIN_APP_THEME");
        if portal {
            cmd.env("PUFFIN_APP_THEME", mode);
        }
        if self != Self::System {
            if portal {
                // GTK_THEME takes precedence over subsequent Settings changes.
                cmd.env_remove("GTK_THEME");
            } else {
                cmd.env("GTK_THEME", gtk);
            }
            cmd.env("QT_QUICK_CONTROLS_MATERIAL_THEME", qt)
                .env("QT_QUICK_CONTROLS_UNIVERSAL_THEME", qt);
        }
    }
}

impl Desktop {
    pub(crate) fn set_app_theme(&mut self, name: &str) -> Result<Value, String> {
        let theme = match name {
            "dark" => Theme::Dark,
            "light" => Theme::Light,
            "system" => Theme::System,
            _ => return Err("Choose dark, light or system.".into()),
        };
        let message = json!({"theme":name});
        let mut notified = 0;
        if self.app_theme != theme {
            self.app_theme = theme;
            let mut sent = std::collections::BTreeSet::new();
            for app in self.clients.values().filter_map(|c| c.application.as_ref()) {
                if sent.insert(std::rc::Rc::as_ptr(app))
                    && let Some(pipe) = &mut *app.portal.borrow_mut()
                    && pipe.queue(&message).is_ok()
                {
                    notified += 1;
                }
            }
        }
        Ok(json!({"theme":name, "notified":notified}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{collections::BTreeMap, ffi::OsStr};

    #[test]
    fn appearance_is_per_desktop_and_validated_before_changes() {
        let mut desktop = Desktop::default();
        let other = Desktop::default();
        assert_eq!(
            desktop.set_app_theme("dark").unwrap(),
            json!({"theme":"dark", "notified":0})
        );
        for invalid in ["", "Dark", "auto", "dark\n", "dark:other"] {
            assert!(desktop.set_app_theme(invalid).is_err());
            assert!(desktop.app_theme == Theme::Dark);
        }
        assert!(other.app_theme == Theme::System);
        desktop.set_app_theme("light").unwrap();
        assert!(desktop.app_theme == Theme::Light);
        desktop.set_app_theme("system").unwrap();
        assert!(desktop.app_theme == Theme::System);
    }

    #[test]
    fn gtk_launch_fallback_does_not_pin_portal_clients() {
        let mut launch = Command::new("test");
        Theme::Dark.configure(&mut launch, false);
        let env = launch.get_envs().collect::<BTreeMap<_, _>>();
        assert_eq!(
            env[OsStr::new("GTK_THEME")],
            Some(OsStr::new("Adwaita:dark"))
        );
        assert_eq!(env[OsStr::new("PUFFIN_APP_THEME")], None);
        Theme::Light.configure(&mut launch, true);
        let env = launch.get_envs().collect::<BTreeMap<_, _>>();
        assert_eq!(env[OsStr::new("GTK_THEME")], None);
        assert_eq!(
            env[OsStr::new("PUFFIN_APP_THEME")],
            Some(OsStr::new("light"))
        );
        assert_eq!(
            env[OsStr::new("QT_QUICK_CONTROLS_MATERIAL_THEME")],
            Some(OsStr::new("Light"))
        );

        let mut defaults = Command::new("test");
        Theme::System.configure(&mut defaults, true);
        let env = defaults.get_envs().collect::<BTreeMap<_, _>>();
        assert!(!env.contains_key(OsStr::new("GTK_THEME")));
        assert!(!env.contains_key(OsStr::new("QT_QUICK_CONTROLS_MATERIAL_THEME")));
        assert_eq!(
            env[OsStr::new("PUFFIN_APP_THEME")],
            Some(OsStr::new("system"))
        );
    }
}
