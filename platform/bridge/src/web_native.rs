//! WebView2 features used by the game browser. No IPC handler is installed
//! on an internet view. The code workbench runs in a separate WebContext.
use super::web::{Notice, is_http};
use std::{path::PathBuf, sync::mpsc::Sender};
use webview2_com::{
    FindStartCompletedHandler, Microsoft::Web::WebView2::Win32::*, NewWindowRequestedEventHandler,
    WindowCloseRequestedEventHandler, take_pwstr,
};
use windows::core::{BOOL, HSTRING, Interface, PWSTR, Result};
use wry::{WebView, WebViewExtWindows};

// WebView creation must happen outside WebView2 callbacks. Keep the opener
// alive and complete the deferral even when a tab closes before the next poll.
pub(crate) struct Popup {
    pub(crate) id: u32,
    pub(crate) parent: i64,
    pub(crate) root: PathBuf,
    pub(crate) uri: String,
    args: ICoreWebView2NewWindowRequestedEventArgs,
    completion: ICoreWebView2Deferral,
}
impl Drop for Popup {
    fn drop(&mut self) {
        // SAFETY: held by the browser queue on the same Windows UI thread.
        unsafe {
            let _ = self.completion.Complete();
        }
    }
}
impl Popup {
    pub(crate) fn connect(&self, view: &WebView) -> Result<()> {
        // SAFETY: the new blank view is created on the opener's environment.
        unsafe { self.args.SetNewWindow(&view.webview()) }
    }
}
pub(crate) fn attach(
    view: &WebView,
    id: u32,
    parent: i64,
    root: PathBuf,
    sender: Sender<Notice>,
) -> Result<()> {
    let core = view.webview();
    favicon(&core, id, sender.clone());
    let tx = sender.clone();
    let document = sender.clone();
    // SAFETY: WebView2 owns these callbacks while the controller lives.
    unsafe {
        core.add_ContentLoading(
            &webview2_com::ContentLoadingEventHandler::create(Box::new(move |source, _| {
                let Some(source) = source else { return Ok(()) };
                let mut uri = PWSTR::null();
                source.Source(&mut uri)?;
                if is_http(&take_pwstr(uri)) {
                    let _ = document.send(Notice::Document(id));
                }
                Ok(())
            })),
            &mut 0,
        )?;
        core.add_NewWindowRequested(
            &NewWindowRequestedEventHandler::create(Box::new(move |_, v| {
                let Some(args) = v else { return Ok(()) };
                args.SetHandled(true)?;
                let mut p = PWSTR::null();
                let mut user = BOOL::default();
                args.Uri(&mut p)?;
                let uri = take_pwstr(p);
                args.IsUserInitiated(&mut user)?;
                if !user.as_bool() || !(uri.is_empty() || uri == "about:blank" || is_http(&uri)) {
                    return Ok(());
                }
                let completion = args.GetDeferral()?;
                let _ = tx.send(Notice::Popup(Popup {
                    id,
                    parent,
                    root: root.clone(),
                    uri,
                    args,
                    completion,
                }));
                Ok(())
            })),
            &mut 0,
        )?;
        core.add_WindowCloseRequested(
            &WindowCloseRequestedEventHandler::create(Box::new(move |_, _| {
                let _ = sender.send(Notice::Closed(id));
                Ok(())
            })),
            &mut 0,
        )?;
    }
    Ok(())
}

pub fn full(view: &WebView) -> bool {
    let mut active = BOOL::default();
    // SAFETY: WebView2 fills this local BOOL synchronously.
    unsafe {
        let _ = view.webview().ContainsFullScreenElement(&mut active);
    }
    active.as_bool()
}

#[derive(Default)]
pub struct Search {
    find: Option<ICoreWebView2Find>,
}
impl Search {
    pub fn begin(&mut self, view: &WebView, query: &str, case_sensitive: bool) -> Result<()> {
        self.end();
        if query.is_empty() {
            return Ok(());
        }
        let env = view.environment().cast::<ICoreWebView2Environment15>()?;
        let core = view.webview().cast::<ICoreWebView2_28>()?;
        // SAFETY: passed objects belong to the current UI thread, options are
        // copied by WebView2 and the UI reads results through match counts.
        unsafe {
            let options = env.CreateFindOptions()?;
            options.SetFindTerm(&HSTRING::from(query))?;
            options.SetShouldHighlightAllMatches(true)?;
            options.SetIsCaseSensitive(case_sensitive)?;
            options.SetSuppressDefaultFindDialog(true)?;
            let find = core.Find()?;
            find.Start(
                &options,
                &FindStartCompletedHandler::create(Box::new(|_| Ok(()))),
            )?;
            self.find = Some(find)
        }
        Ok(())
    }
    pub fn next(&self, forward: bool) -> Result<()> {
        if let Some(f) = self.find.as_ref() {
            // SAFETY: the associated view is alive and owned by this thread.
            unsafe {
                if forward {
                    f.FindNext()?
                } else {
                    f.FindPrevious()?
                }
            }
        }
        Ok(())
    }
    pub fn end(&mut self) {
        if let Some(f) = self.find.take() {
            // SAFETY: the browser owns this interface and the view.
            unsafe {
                let _ = f.Stop();
            }
        }
    }
    pub fn status(&self) -> [i32; 2] {
        let mut n = -1;
        let mut count = 0;
        if let Some(f) = self.find.as_ref() {
            // SAFETY: method out-parameters are local to this thread.
            unsafe {
                let _ = f.MatchCount(&mut count);
                let _ = f.ActiveMatchIndex(&mut n);
            }
        }
        [n + 1, count]
    }
}

#[cfg(debug_assertions)]
pub fn click_fixture(view: &WebView) -> std::result::Result<(), String> {
    use webview2_com::CallDevToolsProtocolMethodCompletedHandler;
    let url =
        url::Url::parse(&view.url().map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    if url.host_str() != Some("127.0.0.1") {
        return Err("Requires loopback test fixture.".into());
    }
    for kind in ["mousePressed", "mouseReleased"] {
        let params = serde_json::json!({"type":kind,"button":"left","x":32,"y":30,"clickCount":1});
        // SAFETY: QA-only synthetic click sent directly to the test renderer.
        unsafe {
            view.webview().CallDevToolsProtocolMethod(
                &HSTRING::from("Input.dispatchMouseEvent"),
                &HSTRING::from(params.to_string()),
                &CallDevToolsProtocolMethodCompletedHandler::create(Box::new(|_, _| Ok(()))),
            )
        }
        .map_err(|e| e.to_string())?;
    }
    Ok(())
}

/// Exercise Chromium's drag handler with exactly the two shipped sample
/// photos. Never accept a page-provided path or unrelated profile data.
#[cfg(debug_assertions)]
pub fn drop_samples(
    view: &WebView,
    root: &std::path::Path,
    files: &str,
) -> std::result::Result<(), String> {
    use webview2_com::CallDevToolsProtocolMethodCompletedHandler;
    let url =
        url::Url::parse(&view.url().map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    if url.scheme() != "http"
        || url.host_str() != Some("127.0.0.1")
        || url.path() != "/drop"
        || !root.parent().is_some_and(|p| {
            p.ends_with("target/godot/web")
                || (std::env::var_os("PUFFIN_QA_PROFILES")
                    .is_some_and(|dir| p == std::path::Path::new(&dir))
                    && p.file_name()
                        .is_some_and(|name| name.to_string_lossy().starts_with("profiles-"))
                    && p.ancestors()
                        .nth(2)
                        .is_some_and(|base| base.ends_with("target/godot/checks")))
        })
    {
        return Err("Requires isolated upload fixture.".into());
    }
    let data = crate::handoff::send(root, "probe", files)?;
    let paths: Vec<std::path::PathBuf> =
        serde_json::from_value(data["files"].clone()).map_err(|e| e.to_string())?;
    if paths.len() != 2
        || std::fs::read(&paths[0]).as_deref().ok()
            != Some(include_bytes!("../../../game/assets/art/samples/Pier.bin").as_slice())
        || std::fs::read(&paths[1]).as_deref().ok()
            != Some(include_bytes!("../../../game/assets/art/samples/Spring.bin").as_slice())
    {
        return Err("This test can only drop the two stock photos.".into());
    }
    for kind in ["dragEnter", "dragOver", "drop"] {
        let params = serde_json::json!({"type":kind,"x":206,"y":218,"data":{"items":[],"files":paths,"dragOperationsMask":1}});
        // SAFETY: arguments are copied by the QA renderer on the UI thread.
        unsafe {
            view.webview().CallDevToolsProtocolMethod(
                &HSTRING::from("Input.dispatchDragEvent"),
                &HSTRING::from(params.to_string()),
                &CallDevToolsProtocolMethodCompletedHandler::create(Box::new(|hr, msg| {
                    if hr.is_err() {
                        eprintln!("Fixture drag: {hr:?} {msg}");
                    }
                    Ok(())
                })),
            )
        }
        .map_err(|e| e.to_string())?;
    }
    Ok(())
}

/// Retain the originating project even when the user works elsewhere.
pub(crate) fn print_pdf(
    view: &WebView,
    root: &std::path::Path,
    title: &str,
    workspace: String,
    tx: Sender<Notice>,
) -> std::result::Result<(), String> {
    use webview2_com::PrintToPdfCompletedHandler;
    let base: String = title
        .chars()
        .filter(|c| !c.is_control() && !r#"<>:"/\|?*"#.contains(*c))
        .take(50)
        .collect();
    let label = base.trim_matches([' ', '.']);
    let name = if label.is_empty() {
        "Page".to_string()
    } else {
        format!("Web · {label}")
    };
    let dir = root
        .join("Downloads")
        .join(uuid::Uuid::new_v4().to_string());
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let path = dir.join(format!("{name}.pdf"));
    let to = HSTRING::from(path.as_os_str());
    let done = PrintToPdfCompletedHandler::create(Box::new(move |status, completed| {
        let ok = status.is_ok() && completed && path.is_file();
        let _ = tx.send(Notice::Printed(path, ok, workspace));
        Ok(())
    }));
    let core: ICoreWebView2_7 = view.webview().cast().map_err(|e| e.to_string())?;
    // SAFETY: Main thread. The WebView retains the handler pending completion.
    unsafe { core.PrintToPdf(&to, None, &done) }.map_err(|e| e.to_string())
}

pub(crate) fn clear(view: &WebView, tx: Sender<Notice>) -> Result<()> {
    use webview2_com::ClearBrowsingDataCompletedHandler;
    let done = ClearBrowsingDataCompletedHandler::create(Box::new(move |result| {
        let _ = tx.send(Notice::Cleared(result.is_ok()));
        Ok(())
    }));
    // SAFETY: Called only on the thread that created this profile.
    unsafe {
        let profile: ICoreWebView2Profile2 = view
            .webview()
            .cast::<ICoreWebView2_13>()?
            .Profile()?
            .cast()?;
        profile.ClearBrowsingDataAll(&done)
    }
}

/// Read a bounded in-memory capture or an icon supplied by this WebView.
/// Never request the site's icon through a second network connection.
pub(crate) fn stream_bytes(
    stream: &windows::Win32::System::Com::IStream,
    max: usize,
) -> Option<Vec<u8>> {
    use windows::Win32::System::Com::{STREAM_SEEK_END, STREAM_SEEK_SET};
    let mut len = 0;
    let mut read = 0;
    // SAFETY: The callback owns the seekable stream. Read is given the exact
    // number of bytes of initialized storage available in this local buffer.
    unsafe {
        stream.Seek(0, STREAM_SEEK_END, Some(&mut len)).ok()?;
        if len == 0 || len > max as u64 || len > u32::MAX as u64 {
            return None;
        }
        stream.Seek(0, STREAM_SEEK_SET, None).ok()?;
        let mut bytes = vec![0; len as usize];
        stream
            .Read(bytes.as_mut_ptr().cast(), len as u32, Some(&mut read))
            .ok()
            .ok()?;
        if read as u64 == len {
            Some(bytes)
        } else {
            None
        }
    }
}
fn favicon(view: &ICoreWebView2, id: u32, tx: Sender<Notice>) {
    use webview2_com::{FaviconChangedEventHandler, GetFaviconCompletedHandler};
    let Ok(core) = view.cast::<ICoreWebView2_15>() else {
        return;
    };
    let icon = FaviconChangedEventHandler::create(Box::new(move |source, _| {
        let Some(source) = source else { return Ok(()) };
        let tx = tx.clone();
        let done = GetFaviconCompletedHandler::create(Box::new(move |success, icon| {
            if success.is_ok()
                && let Some(stream) = icon
                && let Some(png) = stream_bytes(&stream, 192 * 1024)
                && png.len() >= 24
                && png.starts_with(b"\x89PNG\r\n\x1a\n")
                && u32::from_be_bytes(png[16..20].try_into().unwrap()) <= 512
                && u32::from_be_bytes(png[20..24].try_into().unwrap()) <= 512
            {
                let _ = tx.send(Notice::Icon(id, png));
            }
            Ok(())
        }));
        // SAFETY: The WebView supplied its event source on this same thread.
        unsafe {
            let _ = source
                .cast::<ICoreWebView2_15>()?
                .GetFavicon(COREWEBVIEW2_FAVICON_IMAGE_FORMAT_PNG, &done);
        }
        Ok(())
    }));
    // SAFETY: No view is kept alive by the callback.
    unsafe {
        let _ = core.add_FaviconChanged(&icon, &mut 0);
    }
}

pub(crate) fn set_muted(view: &WebView, muted: bool) -> Result<()> {
    // SAFETY: like navigation, the operation stays on this controller's thread.
    unsafe { view.webview().cast::<ICoreWebView2_8>()?.SetIsMuted(muted) }
}

pub(crate) fn monitor_sound(view: &WebView, id: u32, sender: Sender<Notice>) -> Result<()> {
    use webview2_com::IsDocumentPlayingAudioChangedEventHandler;
    let media = view.webview().cast::<ICoreWebView2_8>()?;
    // SAFETY: WebView2 owns this callback and provides the current sender.
    // Never hold a WebView inside a callback attached to that same view.
    unsafe {
        media.add_IsDocumentPlayingAudioChanged(
            &IsDocumentPlayingAudioChangedEventHandler::create(Box::new(move |source, _| {
                if let Some(source) = source {
                    let mut audible = BOOL::default();
                    source
                        .cast::<ICoreWebView2_8>()?
                        .IsDocumentPlayingAudio(&mut audible)?;
                    let _ = sender.send(Notice::Sound(id, audible.as_bool()));
                }
                Ok(())
            })),
            &mut 0,
        )
    }
}
