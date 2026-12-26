//! Single explicit snapshot of an embedded window. No filesystem write,
//! desktop capture, frame polling of hidden tabs or external IPC.
use serde_json::{Value, json};

use std::sync::mpsc::{self, Receiver, TryRecvError};

use webview2_com::{CapturePreviewCompletedHandler, Microsoft::Web::WebView2::Win32::COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG};

use windows::Win32::UI::Shell::SHCreateMemStream;
use wry::{WebView, WebViewExtWindows};

#[derive(Default)]
pub struct Display {
    pending: Option<Receiver<Vec<u8>>>,
}

impl Display {
    pub fn photograph(&mut self, view: Option<&WebView>) -> Result<Value, String> {
        let view = view.ok_or("Show a page or a code file first.")?;
        let (tx, rx) = mpsc::channel();
        // SAFETY: The stream lives through the asynchronous completion on the
        // browser thread. Only a private byte buffer crosses to the worker.
        let stream = unsafe { SHCreateMemStream(None) }.ok_or("Could not allocate a small screen.")?;
        let copy = stream.clone();

        let done = CapturePreviewCompletedHandler::create(Box::new(move |status| {

            if status.is_ok()
                && let Some(bytes) = crate::web_native::stream_bytes(&copy, 48 * 1024 * 1024)
            {
                let _ = tx.send(bytes);
            }

            Ok(())

        }));

        // SAFETY: Controller and handler are used only on the Windows UI thread.
        unsafe {
            view.webview()
                .CapturePreview(COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG, &stream, &done)
        }
        .map_err(|e| e.to_string())?;

        self.pending = Some(rx);
        Ok(json!({"queued":true}))
    }

    pub fn cancel(&mut self) {
        // A later COM callback then loses its only recipient. A fresh request
        // always owns a new channel, even if the previous callback arrives late.
        self.pending = None;
    }

    pub fn poll(&mut self) -> Vec<u8> {
        let Some(rx) = self.pending.as_ref() else {
            return vec![0];
        };

        let bytes = match rx.try_recv() {
            Ok(data) => data,
            Err(TryRecvError::Disconnected) => vec![0],
            Err(TryRecvError::Empty) => return Vec::new(),
        };

        self.pending = None;
        bytes
    }
}
