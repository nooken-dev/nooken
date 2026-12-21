//! Debug integration tests capture only our own embedded child views.
//! GPU viewport captures do not include native WebView2 child windows.
use std::path::Path;
use webview2_com::{
    CapturePreviewCompletedHandler,
    Microsoft::Web::WebView2::Win32::COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG,
};
use windows::{
    Win32::{
        System::Com::{STGM_CREATE, STGM_SHARE_EXCLUSIVE, STGM_WRITE},
        UI::Shell::SHCreateStreamOnFileEx,
    },
    core::HSTRING,
};
use wry::WebViewExtWindows;
pub fn take(view: &wry::WebView, path: &Path) -> Result<(), String> {
    let name = HSTRING::from(path.as_os_str());
    // SAFETY: called from the same main thread as the child view. WebView2
    // retains the stream and the completion handler until it finishes.
    unsafe {
        let flags = STGM_CREATE.0 | STGM_WRITE.0 | STGM_SHARE_EXCLUSIVE.0;
        let out = SHCreateStreamOnFileEx(&name, flags, 0, true, None).map_err(|e| e.to_string())?;
        let handler = CapturePreviewCompletedHandler::create(Box::new(|res| res));
        view.webview().CapturePreview(
            COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG,
            &out,
            &handler,
        )
    }
    .map_err(|e| e.to_string())
}
