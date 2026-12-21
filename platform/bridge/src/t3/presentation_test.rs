//! Only invoked by scripts/test-presentation.mjs. No input or desktop read.
//! Measure the output of WGC, including a resize, without starting Godot.
use super::*;
use std::thread::sleep;
use windows::core::w;

struct Window(HWND);
impl Drop for Window {
    fn drop(&mut self) {
        // SAFETY: This test's own unused static window.
        unsafe {
            let _ = DestroyWindow(self.0);
        }
    }
}
fn pump() {
    let mut msg = MSG::default();
    // SAFETY: Only dispatch messages for this test's UI thread.
    unsafe {
        while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
}

#[test]
#[ignore = "requires an isolated desktop fixture"]
fn paint() {
    assert!(std::env::var_os("PUFFIN_QA_T3_PID").is_some());
    assert!(test_session());
    let kind = App::parse(&std::env::var("PUFFIN_QA_APP").unwrap_or_default()).unwrap();
    let mut apps = enumerate(kind).unwrap();
    assert_eq!(apps.len(), 1);
    let target = Rc::new(apps.remove(0));
    assert!(target.live());
    let inside = kind == App::WeChat && std::env::var_os("PUFFIN_QA_OFFSCREEN").is_none();
    let end = if inside {
        999
    } else if std::env::var_os("PUFFIN_QA_OFFSCREEN").is_some() {
        -300
    } else {
        24
    };
    let sizes = [(1180, 820), (978, 681), (1452, 910)];
    let (w, h) = sizes[0];
    // SAFETY: independent, non-activating test window using a built-in class.
    let host = unsafe {
        let window = Window(
            CreateWindowExW(
                WS_EX_NOACTIVATE,
                w!("STATIC"),
                w!("Puffin QA"),
                WS_POPUP,
                end - w,
                end - h,
                w,
                h,
                None,
                None,
                None,
                None,
            )
            .unwrap(),
        );
        SetWindowPos(
            window.0,
            Some(if inside { HWND_BOTTOM } else { HWND_TOP }),
            end - w,
            end - h,
            w,
            h,
            SWP_NOACTIVATE | SWP_SHOWWINDOW,
        )
        .unwrap();
        window
    };
    let mut session = Session::begin(host.0, target.clone(), [0, 0, w, h]).unwrap();

    let mut valid = 0;
    for (w, h) in sizes {
        // SAFETY: resize only the test host without changing focus.
        unsafe {
            SetWindowPos(
                host.0,
                None,
                end - w,
                end - h,
                w,
                h,
                SWP_NOACTIVATE | SWP_NOZORDER,
            )
            .unwrap()
        };
        let start = Instant::now();
        let mut frames = 0;
        let mut seen = (0, 0);
        let mut last = [0u8; 3];
        let mut rendered = false;
        let mut first = None;
        while start.elapsed() < Duration::from_millis(2300) {
            pump();
            let state = session.sync([0, 0, w, h]).unwrap();
            if state == "docked"
                && let Some(frame) = session.frame()
            {
                frames += 1;
                seen = (frame.width, frame.height);
                let center = ((frame.height / 2 * frame.width + frame.width / 2) * 4) as usize;
                last.copy_from_slice(&frame.bgra[center..center + 3]);
                if frame.width == w && frame.height == h && last.iter().all(|v| *v > 230) {
                    rendered = true;
                    if first.is_none() {
                        first = Some(start.elapsed().as_millis())
                    }
                }
            }
            if rendered && start.elapsed() > Duration::from_millis(600) {
                break;
            }
            sleep(Duration::from_millis(12));
        }
        let view = session.peer.window.expect("No active viewport");
        // SAFETY: compare only our own test windows with the selected app.
        let paired = unsafe {
            assert_eq!(GetAncestor(target.hwnd, GA_PARENT), view);
            assert_ne!(
                GetWindowLongW(view, GWL_EXSTYLE) as u32 & WS_EX_TRANSPARENT.0,
                0
            );
            let mut alpha = 255;
            GetLayeredWindowAttributes(view, None, Some(&mut alpha), None).unwrap();
            assert_eq!(alpha, 0, "The native host must never show through");
            assert_ne!(
                (GetWindowLongW(target.hwnd, GWL_STYLE) as u32) & WS_CHILD.0,
                0
            );
            GetWindow(view, GW_HWNDPREV).ok() == Some(host.0)
        };
        println!(
            "Capture paired {paired}. {kind:?} request {w} x {h}, frames {frames} output {seen:?} center {last:?} first valid {first:?}"
        );
        valid += rendered as u32;
    }
    if std::env::var_os("PUFFIN_QA_PARENT_EXIT").is_some() {
        assert_eq!(valid, 3);
        use std::io::Write;
        println!("Verified viewport before simulated exit");
        std::io::stdout().flush().unwrap();
        // Bypass the game's normal shutdown. The standalone helper now
        // has sole responsibility for preserving the user's application.
        std::process::exit(0);
    }
    session.restore(false).unwrap();
    assert_eq!(
        valid, 3,
        "All three sizes should show the fixture's white editor"
    );
}

#[test]
#[ignore = "only on a disposable, non-interactive Windows desktop"]
fn keyboard() {
    let desk = std::env::var("CHILD_LAB_NAME").unwrap();
    assert!(desk.starts_with("PuffinLab") && desk.len() == 41);
    assert!(std::env::var_os("PUFFIN_QA_T3_PID").is_some());
    let kind = App::parse(&std::env::var("PUFFIN_QA_APP").unwrap_or_default()).unwrap();
    let mut apps = enumerate(kind).unwrap();
    assert_eq!(apps.len(), 1);
    let target = Rc::new(apps.remove(0));
    let area = [0, 0, 1180, 800];
    let host = Window(unsafe {
        CreateWindowExW(
            WINDOW_EX_STYLE(0),
            w!("STATIC"),
            w!("Puffin Lab"),
            WS_POPUP | WS_VISIBLE,
            64,
            90,
            area[2],
            area[3],
            None,
            None,
            None,
            None,
        )
        .unwrap()
    });
    use windows::Win32::UI::Input::KeyboardAndMouse::{GetFocus, SetActiveWindow, SetFocus};
    // A non-interactive desktop has no foreground window or WGC. Use
    // this thread's active window and query the actual app's input queue.
    let mut stage =
        viewport::Viewport::new(host.0, target.hwnd, kind, rect(host.0).unwrap()).unwrap();
    let pause = || {
        for _ in 0..25 {
            pump();
            sleep(Duration::from_millis(6));
        }
    };
    for _ in 0..2 {
        // SAFETY: activate only local test windows on this desktop.
        unsafe {
            let _ = SetActiveWindow(host.0);
            let _ = SetFocus(Some(host.0));
            pause();
            assert_eq!(GetFocus(), host.0);
            let _ = SetActiveWindow(stage.window);
            host::focus_control(target.hwnd);
            pause();
            let mut info = GUITHREADINFO {
                cbSize: size_of::<GUITHREADINFO>() as u32,
                ..Default::default()
            };
            GetGUIThreadInfo(target.thread, &mut info).unwrap();
            let input =
                info.hwndFocus == target.hwnd || IsChild(target.hwnd, info.hwndFocus).as_bool();
            let active = info.hwndActive == stage.window;
            println!("Focused app stage={active} child={input}");
            assert!(input && active);
        }
    }
    stage.release().unwrap();
}
