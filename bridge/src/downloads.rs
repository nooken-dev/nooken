//! WebView2 owns transfers, including the resumable network connection.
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
use webview2_com::{DownloadStartingEventHandler, Microsoft::Web::WebView2::Win32::*, take_pwstr};
use windows::core::{BOOL, HSTRING, Interface, PWSTR};
use wry::{WebView, WebViewExtWindows};

pub struct Delivery {
    id: String,
    pub(crate) from: String,
    file: PathBuf,
    host: String,
    op: ICoreWebView2DownloadOperation,
    cancelled: bool,
    pub(crate) tab: u32,
}

pub fn attach(
    view: &WebView,
    root: &Path,
    from: String,
    tab: u32,
    tx: Sender<Notice>,
) -> windows::core::Result<()> {
    let core: ICoreWebView2_4 = view.webview().cast()?;
    let folder = root.join("Downloads");
    // SAFETY: WebView2 calls this handler on the UI thread. The notice queue
    // also lives on that thread and can hold a reference to the operation.
    unsafe {
        core.add_DownloadStarting(
            &DownloadStartingEventHandler::create(Box::new(move |_, args| {
                let Some(args) = args else { return Ok(()) };
                args.SetHandled(true)?;
                args.SetCancel(true)?;
                let op = args.DownloadOperation()?;
                let mut ptr = PWSTR::null();
                op.Uri(&mut ptr)?;
                let uri = take_pwstr(ptr);
                let url = uri.strip_prefix("blob:").unwrap_or(&uri);
                if !is_http(url) {
                    return Ok(());
                }
                let mut ptr = PWSTR::null();
                args.ResultFilePath(&mut ptr)?;
                let path = PathBuf::from(take_pwstr(ptr));
                let Some(name) = path
                    .file_name()
                    .and_then(|s| s.to_str())
                    .filter(|n| safe_leaf(n))
                else {
                    let _ = tx.send(Notice::DownloadError(
                        "Choose a download with a valid Windows filename.".into(),
                    ));
                    return Ok(());
                };
                let id = uuid::Uuid::new_v4().simple().to_string();
                let dir = folder.join(&id);
                if fs::create_dir_all(&folder).is_err() || fs::create_dir(&dir).is_err() {
                    let _ = tx.send(Notice::DownloadError(
                        "Can't create the local download folder.".into(),
                    ));
                    return Ok(());
                }
                let file = dir.join(name);
                args.SetResultFilePath(&HSTRING::from(file.as_os_str()))?;
                let host = url::Url::parse(url)
                    .ok()
                    .and_then(|u| u.host_str().map(str::to_owned))
                    .unwrap_or_default();
                let record = Delivery {
                    id,
                    from: from.clone(),
                    file,
                    host,
                    op,
                    cancelled: false,
                    tab,
                };
                if tx.send(Notice::Started(record)).is_ok() {
                    args.SetCancel(false)?;
                }
                Ok(())
            })),
            &mut 0,
        )
    }
}

#[derive(Default)]
pub struct Transfers {
    active: BTreeMap<String, Delivery>,
    finishing: BTreeMap<u32, WebView>,
}

impl Transfers {
    pub fn start(&mut self, job: Delivery) {
        self.active.insert(job.id.clone(), job);
    }
    /// Releasing a WebView can cancel its operation. Keep just the controller
    /// until the last transfer finishes, including when a user closes a tab.
    pub fn retire(&mut self, id: u32, view: Option<WebView>) {
        if let Some(view) = view
            && self.active.values().any(|d| d.tab == id)
        {
            let _ = view.set_visible(false);
            let _ = crate::web_native::set_muted(&view, true);
            self.finishing.insert(id, view);
        }
    }
    pub fn act(&mut self, command: &str, id: &str) -> Result<(), String> {
        let job = self
            .active
            .get_mut(id)
            .ok_or("That download has finished.")?;
        // SAFETY: this is the UI thread which received the operation.
        unsafe {
            match command {
                "pause_download" => job.op.Pause(),
                "resume_download" => job.op.Resume(),
                "cancel_download" => {
                    let result = job.op.Cancel();
                    if result.is_ok() {
                        job.cancelled = true;
                    }
                    result
                }
                _ => return Err("Unknown download command.".into()),
            }
            .map_err(|e| e.to_string())
        }
    }
    pub fn close(&mut self) {
        for job in self.active.values() {
            // SAFETY: release paused transfers before dropping the environment.
            unsafe {
                let _ = job.op.Cancel();
            }
        }
        self.active.clear();
        self.finishing.clear();
    }
    pub fn poll(&mut self, events: &mut Vec<Value>) -> Vec<Value> {
        let mut active = vec![];
        self.active.retain(|_,job|{
            let mut state=COREWEBVIEW2_DOWNLOAD_STATE_IN_PROGRESS;
            let mut received=0;
            let mut total=-1;
            let mut reason=COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NONE;
            let mut resumable=BOOL::default();
            // SAFETY: the result pointers refer to local stack variables for
            // the entire synchronous call. No callback keeps those pointers.
            unsafe{
                if job.op.State(&mut state).is_err(){
                    events.push(json!({"cmd":"download","ok":false,"title":job.leaf(),"error":"The connection closed."}));
                    return false
                }
                let _=job.op.BytesReceived(&mut received);
                let _=job.op.TotalBytesToReceive(&mut total);
                if state==COREWEBVIEW2_DOWNLOAD_STATE_INTERRUPTED{
                    let _=job.op.InterruptReason(&mut reason);
                    let _=job.op.CanResume(&mut resumable);
                }
            }
            let cancelled=job.cancelled||reason==COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_USER_CANCELED;
            let mut data=json!({"id":job.id,"host":job.host,"title":job.leaf(),"workspace":job.from,"bytes":received,"total":total,
                "paused":state==COREWEBVIEW2_DOWNLOAD_STATE_INTERRUPTED,"interrupted":state==COREWEBVIEW2_DOWNLOAD_STATE_INTERRUPTED&&reason!=COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_USER_PAUSED});
            if !cancelled && (state==COREWEBVIEW2_DOWNLOAD_STATE_IN_PROGRESS || resumable.as_bool()){
                active.push(data);
                true
            }else{
                data["cmd"]=json!("download");
                if !cancelled && state==COREWEBVIEW2_DOWNLOAD_STATE_COMPLETED && job.file.is_file(){
                    data["ok"]=json!(true);
                    data["path"]=json!(job.file);
                }else{
                    data["ok"]=json!(false);
                    data["cancelled"]=json!(cancelled);
                    data["error"]=json!(if cancelled{"Download cancelled."}else{problem(reason)});
                }
                events.push(data);
                false
            }
        });
        self.finishing
            .retain(|id, _| self.active.values().any(|d| d.tab == *id));
        active
    }
}
impl Delivery {
    fn leaf(&self) -> &str {
        self.file
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("File")
    }
}

fn problem(reason: COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON) -> &'static str {
    match reason {
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_ACCESS_DENIED => {
            "The download folder is not writable."
        }
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_NO_SPACE => {
            "There is no space left on this drive."
        }
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_TOO_LARGE => {
            "The file is too large for this drive."
        }
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_BLOCKED_BY_POLICY
        | COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_MALICIOUS
        | COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_FILE_SECURITY_CHECK_FAILED => {
            "Windows or the browser blocked this download."
        }
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_SERVER_UNAUTHORIZED
        | COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_SERVER_FORBIDDEN => {
            "Check your sign-in on this site."
        }
        COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NETWORK_DISCONNECTED
        | COREWEBVIEW2_DOWNLOAD_INTERRUPT_REASON_NETWORK_TIMEOUT => {
            "The network connection was interrupted."
        }
        _ => "The download couldn’t finish.",
    }
}
