//! Opt-in WGC test. Only handles explicitly returned by our own test
//! processes are ever considered. No desktop enumeration or activation.
use super::*;
use crate::desktop::Desktop;
use windows::{
    Win32::{
        Foundation::{LRESULT, WPARAM},
        UI::HiDpi::{DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2, SetThreadDpiAwarenessContext},
    },
    core::w,
};

struct OwnedWindow(HWND);
impl Drop for OwnedWindow {
    fn drop(&mut self) {
        // SAFETY: the window was created by this test thread.
        unsafe {
            let _ = DestroyWindow(self.0);
        }
    }
}
unsafe extern "system" fn procedure(hwnd: HWND, message: u32, w: WPARAM, l: LPARAM) -> LRESULT {
    // SAFETY: only our registered fixture window receives this callback.
    unsafe {
        if message == WM_LBUTTONUP {
            let _ = SetWindowTextW(hwnd, w!("Puffin fixture clicked"));
        }
        DefWindowProcW(hwnd, message, w, l)
    }
}

fn create(host: bool) -> OwnedWindow {
    // SAFETY: disposable test-only class and HWND. Both the host and the
    // clients stay behind the user's windows and never receive system focus.
    unsafe {
        let _ = SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        let class = WNDCLASSW {
            lpfnWndProc: Some(procedure),
            lpszClassName: w!("PuffinLauncherFixture"),
            hbrBackground: GetSysColorBrush(COLOR_WINDOW),
            ..Default::default()
        };
        assert_ne!(RegisterClassW(&class), 0);
        let hwnd = CreateWindowExW(
            if host {
                WS_EX_NOACTIVATE
            } else {
                WINDOW_EX_STYLE(0)
            },
            class.lpszClassName,
            w!("Puffin fixture"),
            WS_OVERLAPPEDWINDOW,
            32,
            32,
            if host { 830 } else { 392 },
            if host { 600 } else { 265 },
            None,
            None,
            None,
            None,
        )
        .unwrap();
        SetWindowPos(
            hwnd,
            Some(HWND_BOTTOM),
            0,
            0,
            0,
            0,
            SWP_NOACTIVATE | SWP_SHOWWINDOW | SWP_NOMOVE | SWP_NOSIZE,
        )
        .unwrap();
        OwnedWindow(hwnd)
    }
}

fn pump() {
    let mut msg = MSG::default();
    // SAFETY: this thread's local UI queue only.
    unsafe {
        while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    thread::sleep(Duration::from_millis(12));
}

fn wait_for(description: &str, mut check: impl FnMut() -> bool) {
    let start = Instant::now();
    while !check() {
        assert!(
            start.elapsed() < Duration::from_secs(8),
            "Timed out waiting for {description}"
        );
        pump();
    }
}

#[test]
#[ignore = "private child for the two-window launcher test"]
fn client() {
    let Some(path) = std::env::var_os("PUFFIN_LAUNCHER_CHILD") else {
        return;
    };
    let client = create(false);
    fs::write(path, (client.0.0 as usize).to_string()).unwrap();
    let start = Instant::now();
    while start.elapsed() < Duration::from_secs(45) && unsafe { IsWindow(Some(client.0)).as_bool() }
    {
        pump();
    }
}

struct Source {
    opening: Opening,
    window: Rc<Window>,
    initial: RECT,
}
impl Drop for Source {
    fn drop(&mut self) {
        // Only stop the process we directly spawned, even after a failure.
        let _ = self.opening.child.kill();
        let _ = self.opening.child.wait();
    }
}

fn bounds(hwnd: HWND) -> RECT {
    let mut result = RECT::default();
    // SAFETY: only called on this test's client HWNDs.
    unsafe { GetWindowRect(hwnd, &mut result).unwrap() };
    result
}

fn open(game: HWND, desk: &mut Desktop, slot: i64) -> Source {
    let temp = tempfile::tempdir().unwrap();
    let path = temp.path().join("client.txt");
    let exe = std::env::current_exe().unwrap();
    let mut command = Command::new(&exe);
    command
        .args([
            "--ignored",
            "--exact",
            "desktop::windows_app::library::live::client",
        ])
        .env("PUFFIN_LAUNCHER_CHILD", &path);
    let mut opening =
        Opening::spawn(game, "self-test", &exe, command, HashSet::new(), None).unwrap();
    let mut handle = None;
    wait_for("the self-owned test application", || {
        handle = fs::read_to_string(&path)
            .ok()
            .and_then(|s| s.parse::<usize>().ok());
        handle.is_some()
    });
    let hwnd = HWND(handle.unwrap() as *mut _);
    assert_eq!(owner(hwnd).0, opening.child.id());
    let mut choice = None;
    wait_for("a stable, matching window", || {
        choice = opening
            .select_window(
                game,
                &mut desk.catalog,
                game,
                vec![(hwnd, Some(opening.child.id()))],
            )
            .unwrap();
        choice.is_some()
    });
    let window = choice.unwrap();
    assert_eq!(window.pid, opening.child.id());
    assert!(window.fixture && window.live());
    assert!(desk.catalog.select("unknown").is_err());
    let selected = desk.catalog.select(&window.token).unwrap();
    assert!(Rc::ptr_eq(&selected, &window));
    let source = Source {
        opening,
        window,
        initial: bounds(hwnd),
    };
    let info = desk
        .command(game.0 as i64, "bind", slot, &source.window.token)
        .unwrap();
    assert_eq!(info["pid"], source.window.pid);
    source
}

fn picture(desk: &mut Desktop, slot: i64, window: &Window) {
    wait_for("a WGC frame at the client size", || {
        desk.frame(slot).is_some_and(|frame| {
            (frame.width, frame.height) == window.client_size()
                && frame.bgra.len() == (frame.width * frame.height * 4) as usize
                && frame
                    .bgra
                    .as_chunks::<4>()
                    .0
                    .iter()
                    .any(|pixel| pixel[3] != 0)
        })
    });
}

#[test]
#[ignore = "requires an interactive Windows session with graphics capture"]
fn two_window_launch() {
    let host = create(true);
    let hwnd = host.0.0 as i64;
    let mut desk = Desktop::default();
    let sources = [open(host.0, &mut desk, 0), open(host.0, &mut desk, 1)];
    assert_ne!(sources[0].window.token, sources[1].window.token);
    assert!(
        desk.command(hwnd, "bind", 2, &sources[0].window.token)
            .is_err()
    );
    for (i, source) in sources.iter().enumerate() {
        let slot = i as i64;
        picture(&mut desk, slot, &source.window);
        let focus = desk.command(hwnd, "focus", slot, "").unwrap();
        assert_eq!(focus["active"], slot);
        assert!(!desk.pointer(1 - slot, 1, 68, 52, 1));
        assert!(desk.pointer(slot, 1, 68, 52, 1));
        assert!(desk.pointer(slot, -1, 68, 52, 0));
        wait_for("the clicked client's acknowledgement", || {
            source.window.info()["title"] == "Puffin fixture clicked"
        });
        if i == 0 {
            assert_eq!(sources[1].window.info()["title"], "Puffin fixture");
        }
    }
    desk.command(hwnd, "blur", 0, "").unwrap();
    let sizes = [(445, 308), (520, 344)];
    for (i, source) in sources.iter().enumerate() {
        let slot = i as i64;
        let (w, h) = sizes[i];
        let reply = desk
            .command(hwnd, "resize", slot, &format!("{w}x{h}"))
            .unwrap();
        assert_eq!(reply["requested"], true);
        wait_for("independent client resize", || {
            source.window.client_size() == (w, h)
        });
        picture(&mut desk, slot, &source.window);
    }
    for (i, source) in sources.iter().enumerate() {
        desk.command(hwnd, "release", i as i64, "").unwrap();
        wait_for("restoration after disconnect", || {
            bounds(source.window.hwnd) == source.initial
        });
        if i == 0 {
            assert_eq!(sources[1].window.client_size(), sizes[1]);
        }
    }
}
