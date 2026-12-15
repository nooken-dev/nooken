//! Recover a game-owned action only from the exact Calculator that handled
//! it. No keyboard simulation, attached thread input or desktop-wide lookup.
use super::{Window, windows_app::owner};
use std::{
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
    thread::{Builder, JoinHandle},
    time::{Duration, Instant},
};
use windows::Win32::{
    Foundation::HWND,
    System::Com::{
        CLSCTX_INPROC_SERVER, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx,
        CoUninitialize,
    },
    UI::{
        Accessibility::{CUIAutomation8, IUIAutomation2},
        Input::KeyboardAndMouse::{GetLastInputInfo, LASTINPUTINFO},
        WindowsAndMessaging::{
            GetForegroundWindow, IsIconic, IsWindowVisible, SetForegroundWindow,
        },
    },
};

pub(super) fn input_time() -> Option<u32> {
    let mut info = LASTINPUTINFO {
        cbSize: size_of::<LASTINPUTINFO>() as u32,
        ..Default::default()
    };
    // SAFETY: a time only, no key or pointer state. Used to respect Alt+Tab.
    unsafe { GetLastInputInfo(&mut info) }
        .as_bool()
        .then_some(info.dwTime)
}

pub(super) struct Handoff {
    pub(super) started: Instant,
    cancelled: Arc<AtomicBool>,
    worker: Option<JoinHandle<()>>,
}

impl Handoff {
    pub(super) fn start(game: HWND, source: &Window, stamp: Option<u32>) -> Self {
        let started = Instant::now();
        let cancelled = Arc::new(AtomicBool::new(false));
        let mut handoff = Self {
            started,
            cancelled: cancelled.clone(),
            worker: None,
        };
        let game_id = game.0 as usize;
        let hwnd = source.hwnd.0 as usize;
        let identity = (source.pid, source.thread);
        let authorized = move || {
            let app = HWND(hwnd as *mut _);
            let host = HWND(game_id as *mut _);
            // SAFETY: validate both HWND owners and the actual foreground again
            // immediately before each request, including on the worker thread.
            !cancelled.load(Ordering::Acquire)
                && started.elapsed() < Duration::from_millis(700)
                && stamp.is_none_or(|t| input_time() == Some(t))
                && owner(host).0 == std::process::id()
                && owner(app) == identity
                && unsafe {
                    IsWindowVisible(host).as_bool()
                        && !IsIconic(host).as_bool()
                        && GetForegroundWindow() == app
                }
        };
        if source.fixture || !source.live() || !authorized() {
            return handoff;
        }
        // SAFETY: ask for our own foreground once. Windows may decline.
        unsafe {
            let _ = SetForegroundWindow(game);
        }
        if !authorized() {
            return handoff;
        }
        // UIA on our own HWND must run in another MTA, leaving Godot free to
        // service accessibility messages. The worker never queries the app.
        handoff.worker = Builder::new()
            .name("Puffin focus".into())
            .spawn(move || {
                if !authorized() {
                    return;
                }
                // SAFETY: this worker owns its apartment and every COM reference.
                // Release the interfaces here before balancing CoInitializeEx.
                unsafe {
                    if CoInitializeEx(None, COINIT_MULTITHREADED).is_err() {
                        return;
                    }
                    let _ = (|| -> windows::core::Result<()> {
                        let automation: IUIAutomation2 =
                            CoCreateInstance(&CUIAutomation8, None, CLSCTX_INPROC_SERVER)?;
                        automation.SetConnectionTimeout(250)?;
                        automation.SetTransactionTimeout(250)?;
                        if authorized() {
                            let root = automation.ElementFromHandle(HWND(game_id as *mut _))?;
                            if authorized() {
                                root.SetFocus()?;
                            }
                        }
                        Ok(())
                    })();
                    CoUninitialize();
                }
            })
            .ok();
        handoff
    }

    pub(super) fn finished(&self) -> bool {
        self.worker.as_ref().is_none_or(JoinHandle::is_finished)
    }
}

impl Drop for Handoff {
    fn drop(&mut self) {
        self.cancelled.store(true, Ordering::Release);
        // No worker can outlive the GDExtension on cancellation or shutdown.
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}
