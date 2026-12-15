//! Explicitly supported desktop programs. A save file, URL or window title
//! can never supply an executable, command line or HWND.
use super::{Path, PathBuf, codex};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum App {
    T3,
    Chrome,
    Edge,
    WeChat,
}

impl App {
    pub(super) fn parse(s: &str) -> Result<Self, String> {
        match s {
            "t3" | "" => Ok(Self::T3),
            "chrome" => Ok(Self::Chrome),
            "edge" => Ok(Self::Edge),
            "wechat" => Ok(Self::WeChat),
            _ => Err("Choose a desktop app.".into()),
        }
    }
    pub(super) fn key(self) -> &'static str {
        match self {
            Self::T3 => "t3",
            Self::Chrome => "chrome",
            Self::Edge => "edge",
            Self::WeChat => "wechat",
        }
    }
    fn paths(self) -> Vec<PathBuf> {
        let mut roots = ["ProgramFiles", "ProgramFiles(x86)", "ProgramW6432"]
            .into_iter()
            .filter_map(std::env::var_os)
            .map(PathBuf::from)
            .filter(|d| d.is_absolute())
            .collect::<Vec<_>>();
        if let Some(dir) = dirs::data_local_dir().filter(|d| d.is_absolute()) {
            roots.push(dir.join("Programs"));
            roots.push(dir);
        }
        let paths = match self {
            Self::T3 => codex::T3_APPS,
            Self::Chrome => &["Google/Chrome/Application/chrome.exe"],
            Self::Edge => &["Microsoft/Edge/Application/msedge.exe"],
            Self::WeChat => &["Tencent/Weixin/Weixin.exe", "Tencent/WeChat/WeChat.exe"],
        };
        roots
            .into_iter()
            .flat_map(|root| paths.iter().map(move |name| root.join(name)))
            .collect()
    }
    pub(super) fn installed(self) -> Option<PathBuf> {
        self.paths().into_iter().find(|p| p.is_file())
    }
    pub(super) fn identify(self, path: &Path) -> Option<String> {
        let file = self.paths().into_iter().find(|p| {
            p.components().count() == path.components().count()
                && p.components()
                    .zip(path.components())
                    .all(|(a, b)| a.as_os_str().eq_ignore_ascii_case(b.as_os_str()))
        })?;
        let label = match self {
            Self::T3 => file.file_stem()?.to_str()?,
            Self::Chrome => "Google Chrome",
            Self::Edge => "Microsoft Edge",
            Self::WeChat => "WeChat",
        };
        Some(label.into())
    }
    pub(super) fn matches_class(self, class: &str) -> bool {
        match self {
            Self::WeChat => {
                (class.starts_with("Qt") && class.contains("QWindow"))
                    || matches!(class, "WeChatMainWndForPC" | "WeixinMainWndForPC")
            }
            _ => class.starts_with("Chrome_WidgetWin_"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn catalog_rejects_titles_and_near_matches() {
        for bogus in [
            "launch",
            "cmd.exe",
            "D:/other/Weixin.exe",
            "browser",
            "wechat --flag",
        ] {
            assert!(App::parse(bogus).is_err());
        }
        for app in [App::Chrome, App::Edge, App::WeChat, App::T3] {
            assert_eq!(App::parse(app.key()).unwrap(), app);
            for path in app.paths() {
                assert!(app.identify(&path).is_some());
                assert!(app.identify(&path.with_extension("exe.old")).is_none());
                assert!(
                    app.identify(&Path::new("C:/Temp").join(path.file_name().unwrap()))
                        .is_none()
                );
            }
        }
        assert!(App::WeChat.matches_class("Qt51514QWindowIcon"));
        assert!(!App::Edge.matches_class("Qt51514QWindowIcon"));
        assert!(!App::WeChat.matches_class("Chrome_WidgetWin_1"));
    }
}
