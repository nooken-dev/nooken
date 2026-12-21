//! `WebView2` owns transfers, including the resumable network connection.
//! All COM methods here run on the same UI thread as the browser, even if the
//! corresponding game app is closed or the originating project is not active.
use crate::{
    files::safe_leaf,
    web::{Notice, is_http},
};

use serde_json::{Value, json};

use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
    sync::mpsc::Sender,
};

use webview2_com::{
    DownloadStartingEventHandler,
    Microsoft::Web::WebView2::Win32::{
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON, COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_ACCESS_DENIED,
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_BLOCKED_BY_POLICY, COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_MALICIOUS,
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_NO_SPACE, COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_SECURITY_CHECK_FAILED,
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_TOO_LARGE, COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NETWORK_DISCONNECTED,
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NETWORK_TIMEOUT, COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NONE,
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_SERVER_FORBIDDEN, COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_SERVER_UNAUTHORIZED,
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_USER_CANCELED, COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_USER_PAUSED,
        COREWEBVIEW2_DOWNLOAD_STATE_COMPLETED, COREWEBVIEW2_DOWNLOAD_STATE_IN_PROGRESS, COREWEBVIEW2_DOWNLOAD_STATE_INTERRUPTED,
        ICoreWebView2_4, ICoreWebView2DownloadOperation,
    },
    take_pwstr,
};

use windows::core::{BOOL, HSTRING, Interface, PWSTR};
use wry::{WebView, WebViewExtWindows};

/// A browser transfer running on the main thread.
pub struct Delivery {
    /// Unique identifier for the notification and download directory.
    identifier: String,
    /// Work corner that initiated the download.
    pub(crate) from: String,
    /// Destination in the island's managed downloads folder.
    file: PathBuf,
    /// Source hostname shown in the transfer status.
    host: String,
    /// Native transfer object retained until completion.
    operation: ICoreWebView2DownloadOperation,
    /// Whether the native cancellation request succeeded.
    cancelled: bool,
    /// Native tab identifier used to retain the originating view.
    pub(crate) tab: u32,
}

/// Registers download handling on the view and queues each accepted transfer for polling.
///
/// # Errors
///
/// Returns an error if the runtime lacks the required interface or refuses the event registration.
pub fn attach(view: &WebView, root: &Path, workspace: String, tab_id: u32, sender: Sender<Notice>) -> windows::core::Result<()> {
    let core: ICoreWebView2_4 = view.webview().cast()?;
    let folder = root.join("Downloads");
    let mut registration = 0;

    // SAFETY: WebView2 calls this handler on the UI thread. The notice queue
    // also lives on that thread and can hold a reference to the operation.
    unsafe {
        core.add_DownloadStarting(
            &DownloadStartingEventHandler::create(Box::new(move |_, arguments| {

                let Some(arguments) = arguments else { return Ok(()) };

                arguments.SetHandled(true)?;
                arguments.SetCancel(true)?;

                let operation = arguments.DownloadOperation()?;
                let mut address = PWSTR::null();

                operation.Uri(&raw mut address)?;

                let address = take_pwstr(address);
                let url = address.strip_prefix("blob:").unwrap_or(&address);

                if !is_http(url) {
                    return Ok(());
                }

                let mut proposed_path = PWSTR::null();

                arguments.ResultFilePath(&raw mut proposed_path)?;

                let proposed_path = PathBuf::from(take_pwstr(proposed_path));

                let Some(name) = proposed_path
                    .file_name()
                    .and_then(|name| name.to_str())
                    .filter(|name| safe_leaf(name))
                else {

                    let _ = sender.send(Notice::DownloadError("Choose a download with a valid Windows filename.".into()));

                    return Ok(());

                };

                let identifier = uuid::Uuid::new_v4().simple().to_string();
                let destination = folder.join(&identifier);

                if fs::create_dir_all(&folder).is_err() || fs::create_dir(&destination).is_err() {

                    let _ = sender.send(Notice::DownloadError("Can't create the local download folder.".into()));

                    return Ok(());

                }

                let file = destination.join(name);

                arguments.SetResultFilePath(&HSTRING::from(file.as_os_str()))?;

                let host = url::Url::parse(url)
                    .ok()
                    .and_then(|url| url.host_str().map(str::to_owned))
                    .unwrap_or_default();

                let record = Delivery {
                    identifier,
                    from: workspace.clone(),
                    file,
                    host,
                    operation,
                    cancelled: false,
                    tab: tab_id,
                };

                if sender.send(Notice::Started(record)).is_ok() {
                    arguments.SetCancel(false)?;
                }

                Ok(())

            })),
            &raw mut registration,
        )
    }
}

/// Ongoing downloads for the browser and the views they need to finish.
#[derive(Default)]
pub struct Transfers {
    /// Active transfers indexed by their unique notification identifier.
    active: BTreeMap<String, Delivery>,
    /// Controllers retained after a tab closes while a download is still active.
    finishing: BTreeMap<u32, WebView>,
}

/// User-requested action on an existing `WebView2` download.
#[derive(Clone, Copy)]
pub(crate) enum DownloadAction {
    /// Pause the transfer and retain the data already received.
    Pause,
    /// Continue the paused transfer.
    Resume,
    /// Cancel the transfer permanently.
    Cancel,
}

impl Transfers {
    /// Begins tracking a transfer after the native browser has created it.
    pub fn start(&mut self, transfer: Delivery) {
        self.active.insert(transfer.identifier.clone(), transfer);
    }

    /// Releasing a `WebView` can cancel its operation. Keep just the controller
    /// until the last transfer finishes, including when a user closes a tab.
    pub fn retire(&mut self, tab_id: u32, view: Option<WebView>) {
        if let Some(view) = view
            && self.active.values().any(|transfer| transfer.tab == tab_id)
        {

            let _ = view.set_visible(false);
            let _ = crate::web_native::set_muted(&view, true);

            self.finishing.insert(tab_id, view);

        }
    }

    /// Forwards the requested action to the transfer owned by this UI thread.
    ///
    /// # Errors
    ///
    /// Returns an error if the identifier no longer refers to an active transfer or `WebView2` rejects the action.
    pub fn act(&mut self, action: DownloadAction, transfer_id: &str) -> Result<(), String> {
        let transfer = self.active.get_mut(transfer_id).ok_or("That download has finished.")?;

        // SAFETY: this is the UI thread which received the operation.
        unsafe {
            match action {
                DownloadAction::Pause => transfer.operation.Pause(),
                DownloadAction::Resume => transfer.operation.Resume(),

                DownloadAction::Cancel => {

                    let result = transfer.operation.Cancel();

                    if result.is_ok() {
                        transfer.cancelled = true;
                    }

                    result

                }
            }
            .map_err(|error| error.to_string())
        }
    }

    /// Cancels active operations and releases any remaining closed-tab controllers.
    pub fn close(&mut self) {
        for transfer in self.active.values() {
            // SAFETY: release paused transfers before dropping the environment.
            unsafe {
                let _ = transfer.operation.Cancel();
            }
        }

        self.active.clear();
        self.finishing.clear();
    }

    /// Returns progress for active downloads and moves completed or failed transfers into the browser event queue.
    pub fn poll(&mut self, events: &mut Vec<Value>) -> Vec<Value> {
        let mut progress = Vec::new();

        self.active.retain(|_, transfer| {

            let mut state = COREWEBVIEW2_DOWNLOAD_STATE_IN_PROGRESS;
            let mut received = 0;
            let mut total = -1;
            let mut reason = COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NONE;
            let mut resumable = BOOL::default();

            // SAFETY: the result pointers refer to local stack variables for
            // the entire synchronous call. No callback keeps those pointers.
            unsafe {

                if transfer.operation.State(&raw mut state).is_err() {

                    events.push(json!({"cmd":"download","ok":false,"title":transfer.leaf(),"error":"The connection closed."}));
                    return false;

                }

                let _ = transfer.operation.BytesReceived(&raw mut received);
                let _ = transfer.operation.TotalBytesToReceive(&raw mut total);

                if state == COREWEBVIEW2_DOWNLOAD_STATE_INTERRUPTED {

                    let _ = transfer.operation.InterruptReason(&raw mut reason);
                    let _ = transfer.operation.CanResume(&raw mut resumable);

                }

            }

            let cancelled = transfer.cancelled || reason == COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_USER_CANCELED;
            let interrupted = state == COREWEBVIEW2_DOWNLOAD_STATE_INTERRUPTED;

            let mut status = json!({
                "id": transfer.identifier,
                "host": transfer.host,
                "title": transfer.leaf(),
                "workspace": transfer.from,
                "bytes": received,
                "total": total,
                "paused": interrupted,
                "interrupted": interrupted && reason != COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_USER_PAUSED,
            });

            if !cancelled && (state == COREWEBVIEW2_DOWNLOAD_STATE_IN_PROGRESS || resumable.as_bool()) {

                progress.push(status);
                return true;

            }

            status["cmd"] = json!("download");

            if !cancelled && state == COREWEBVIEW2_DOWNLOAD_STATE_COMPLETED && transfer.file.is_file() {

                status["ok"] = json!(true);
                status["path"] = json!(transfer.file);

            } else {

                status["ok"] = json!(false);
                status["cancelled"] = json!(cancelled);
                status["error"] = json!(if cancelled { "Download cancelled." } else { problem(reason) });

            }

            events.push(status);
            false

        });

        self.finishing
            .retain(|tab_id, _| self.active.values().any(|transfer| transfer.tab == *tab_id));
        progress
    }
}

impl Delivery {
    /// Returns the filename shown in the transfer list and notifications.
    fn leaf(&self) -> &str {
        self.file.file_name().and_then(|name| name.to_str()).unwrap_or("File")
    }
}

/// Describes a native download interruption in terms of actions the player can take.
fn problem(reason: COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON) -> &'static str {
    match reason {
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_ACCESS_DENIED => "The download folder is not writable.",
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_NO_SPACE => "There is no space left on this drive.",
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_TOO_LARGE => "The file is too large for this drive.",
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_BLOCKED_BY_POLICY
        | COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_MALICIOUS
        | COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_SECURITY_CHECK_FAILED => "Windows or the browser blocked this download.",

        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_SERVER_UNAUTHORIZED | COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_SERVER_FORBIDDEN => {
            "Check your sign-in on this site."
        }

        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NETWORK_DISCONNECTED | COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NETWORK_TIMEOUT => {
            "The network connection was interrupted."
        }

        _ => "The download couldn’t finish.",
    }
}
