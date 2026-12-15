//! Single explicit snapshot of an embedded window. No filesystem write,
//! desktop capture, frame polling of hidden tabs or external IPC.
use serde_json::{Value, json};
use std::{
    io::Cursor,
    sync::mpsc::{self, Receiver, TryRecvError},
};
use webview2_com::{
    CapturePreviewCompletedHandler,
    Microsoft::Web::WebView2::Win32::{
        COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_JPEG,
        COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG,
    },
};
use windows::Win32::UI::Shell::SHCreateMemStream;
use wry::{WebView, WebViewExtWindows};

#[derive(Default)]
pub struct Display {
    pending: Option<Receiver<Vec<u8>>>,
}

fn scale(data: &[u8]) -> Option<Vec<u8>> {
    let mut reader = image::ImageReader::with_format(Cursor::new(data), image::ImageFormat::Jpeg);
    let mut limits = image::Limits::default();
    limits.max_alloc = Some(224 * 1024 * 1024);
    limits.max_image_width = Some(10000);
    limits.max_image_height = Some(5760);
    reader.limits(limits);
    let snapshot = reader.decode().ok()?;
    let sample = snapshot.thumbnail(820, 512).to_rgb8();
    let mut jpeg = Vec::new();
    image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg, 91)
        .encode_image(&sample)
        .ok()?;
    Some(jpeg)
}

impl Display {
    pub fn submit(&mut self, view: Option<&WebView>) -> Result<Value, String> {
        self.capture(view, false)
    }

    pub fn photograph(&mut self, view: Option<&WebView>) -> Result<Value, String> {
        self.capture(view, true)
    }

    pub fn cancel(&mut self) {
        // A later COM callback then loses its only recipient. A fresh request
        // always owns a new channel, even if the previous callback arrives late.
        self.pending = None;
    }

    fn capture(&mut self, view: Option<&WebView>, lossless: bool) -> Result<Value, String> {
        let view = view.ok_or("Show a page or a code file first.")?;
        let (tx, rx) = mpsc::channel();
        // SAFETY: The stream lives through the asynchronous completion on the
        // browser thread. Only a private byte buffer crosses to the worker.
        let stream =
            unsafe { SHCreateMemStream(None) }.ok_or("Could not allocate a small screen.")?;
        let copy = stream.clone();
        let (format, limit) = if lossless {
            (
                COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG,
                48 * 1024 * 1024,
            )
        } else {
            (
                COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_JPEG,
                24 * 1024 * 1024,
            )
        };
        let done = CapturePreviewCompletedHandler::create(Box::new(move |status| {
            if status.is_ok()
                && let Some(bytes) = crate::web_native::stream_bytes(&copy, limit)
            {
                if lossless {
                    let _ = tx.send(bytes);
                    return Ok(());
                }
                let _ = std::thread::Builder::new()
                    .name("desk display".into())
                    .spawn(move || {
                        if let Some(jpeg) = scale(&bytes) {
                            let _ = tx.send(jpeg);
                        }
                    });
            }
            Ok(())
        }));
        // SAFETY: Controller and handler are used only on the Windows UI thread.
        unsafe { view.webview().CapturePreview(format, &stream, &done) }
            .map_err(|e| e.to_string())?;
        self.pending = Some(rx);
        Ok(json!({"queued":true}))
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
