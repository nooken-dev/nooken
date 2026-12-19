//! C ABI for the Unreal game thread. No engine-owned pointers are
//! stored. Reentrant window messages cannot take a second mutable borrow.
use crate::{desktop, files, jobs, layout, media, reader, save, system_watch, t3, web, workbench};
use glam::Vec2;
use serde_json::{Value, json};
use std::{
    cell::RefCell,
    ffi::{CStr, CString, c_char},
    panic::{AssertUnwindSafe, catch_unwind},
    path::PathBuf,
};

type Reply = Result<Value, String>;
#[cfg(windows)]
mod wayland;

struct Session {
    root: PathBuf,
    land: layout::Layout,
    coast: Vec<Vec2>,
    tasks: jobs::Jobs,
    browser: web::Browser,
    editor: workbench::Workbench,
    reader: reader::Reader,
    desktop: desktop::Desktop,
    #[cfg(windows)]
    wayland: Option<wayland::Wayland>,
    dock: t3::Dock,
    movie: media::Media,
    photo: crate::display::Display,
    watch: system_watch::Watch,
    frame: Vec<u8>,
    _lock: std::fs::File,
}

thread_local! {
    static GAME: RefCell<Option<Session>> = const { RefCell::new(None) };
}

fn name(v: &Value) -> &str {
    v.as_str().unwrap_or_default()
}

fn point(v: &Value) -> Vec2 {
    Vec2::new(
        v[0].as_f64().unwrap_or_default() as f32,
        v[1].as_f64().unwrap_or_default() as f32,
    )
}

impl Session {
    fn open(args: &Value) -> Result<Self, String> {
        let root = PathBuf::from(name(&args["root"]));
        let lock = save::lock(&root)?;
        let coast = args["outline"]
            .as_array()
            .ok_or("Missing shore.")?
            .iter()
            .map(point)
            .collect();
        Ok(Self {
            root,
            coast,
            land: Default::default(),
            tasks: Default::default(),
            browser: Default::default(),
            editor: Default::default(),
            reader: Default::default(),
            desktop: Default::default(),
            #[cfg(windows)]
            wayland: (args["wayland"] == true)
                .then(|| wayland::Wayland::new(args["wayland_qa"] == true)),
            dock: Default::default(),
            movie: Default::default(),
            photo: Default::default(),
            watch: Default::default(),
            frame: Vec::new(),
            _lock: lock,
        })
    }

    fn command(&mut self, op: &str, v: &Value, hwnd: i64) -> Reply {
        let root = &self.root;
        let cmd = name(&v["command"]);
        let arg = name(&v["value"]);
        let area = name(&v["area"]);
        let slot = v["slot"].as_i64().unwrap_or(0);
        let rect = std::array::from_fn(|i| v["rect"][i].as_i64().unwrap_or(0) as i32);
        match op {
            "printer_address" => {
                let parsed = crate::plugins::snapmaker::printer::base_url(arg)?;
                let host = parsed.host_str().ok_or("Missing host.")?;
                let port = parsed.port_or_known_default().ok_or("Missing port.")?;
                let address = if port == 7125 {
                    host.to_owned()
                } else {
                    format!("{host}:{port}")
                };
                Ok(json!({"host":address}))
            }
            "dashboard_address" => {
                let error =
                    "Use an HTTP or HTTPS address without login details or query parameters.";
                let url = url::Url::parse(arg).map_err(|_| error)?;
                if arg.len() > 1024
                    || arg
                        .chars()
                        .any(|ch| ch.is_control() || ch.is_whitespace() || "@=?#;%\\".contains(ch))
                    || !matches!(url.scheme(), "http" | "https")
                    || !url.has_host()
                    || url.port() == Some(0)
                {
                    return Err(error.into());
                }
                Ok(json!({"url":url.as_str()}))
            }
            "load" => self.land.read(root),
            "change" | "validate" => self.land.apply(root, &v.to_string(), op == "change"),
            "prefs" => save::prefs(root, cmd, arg),
            "watch" => Ok(self.watch.poll(root)),
            "stop_watch" => {
                self.watch.stop();
                Ok(json!({}))
            }
            "path" | "worker_path" => {
                let coast = if area == "bay" || area.starts_with("bay_") {
                    self.coast.clone()
                } else {
                    vec![]
                };
                let from = point(&v["from"]);
                let to = point(&v["to"]);
                if op == "worker_path" {
                    self.land.request_worker_path(area, from, to, 0.315, coast);
                } else {
                    self.land.request_path(area, from, to, 0.366, coast);
                }
                Ok(json!({}))
            }
            "worker_route" => Ok(
                json!({"points":self.land.poll_worker_path().map(|p|p.iter().map(Vec2::to_array).collect::<Vec<_>>())}),
            ),
            "route" => Ok(
                json!({"points":self.land.poll_path().map(|p|p.iter().map(Vec2::to_array).collect::<Vec<_>>())}),
            ),
            "cancel_path" => {
                self.land.cancel_path();
                Ok(json!({}))
            }
            "stand" => Ok(json!({"clear":self.land.can_stand(area,point(&v["at"]),0.366)})),
            "plots" => Ok(
                json!({"points":self.land.home_plots(area, point(&v["at"]), v["yaw"].as_f64().unwrap_or_default() as f32).iter().map(Vec2::to_array).collect::<Vec<_>>()}),
            ),
            "start" => self.tasks.start(root, cmd.into(), v["params"].clone()),
            "poll" => Ok(json!({"events":self.tasks.poll()})),
            "cancel" => {
                self.tasks.cancel(v["id"].as_u64().unwrap_or(0));
                Ok(json!({}))
            }
            "import" => files::execute(&jobs::Context::standalone(), root, "import", v),
            "handoff" => crate::handoff::send(root, cmd, arg),
            "web" => self.browser.command(root, hwnd, cmd, arg, rect),
            "photo" => match cmd {
                "web" => self.photo.photograph(self.browser.presented_view()),
                "editor" => self.photo.photograph(self.editor.presented_view()),
                "cancel" => {
                    self.photo.cancel();
                    Ok(json!({}))
                }
                "save" => {
                    let png = self.photo.poll();
                    if png.is_empty() {
                        return Ok(json!({"pending":true}));
                    }
                    let rgb = image::load_from_memory_with_format(&png, image::ImageFormat::Png)
                        .map_err(|_| "The page photo could not be read.")?
                        .into_rgb8();
                    let size = [rgb.width() as i32, rgb.height() as i32];
                    self.tasks
                        .print_photo(root, "Desk photo.png".into(), size, &rgb)
                }
                _ => Err("Unknown photo action.".into()),
            },
            "editor" => self.editor.command(root, hwnd, cmd, arg, rect),
            "reader" => self.reader.command(root, hwnd, cmd, arg, rect),
            "dock" => self.dock.command(hwnd, cmd, arg, rect),
            #[cfg(windows)]
            "desktop" | "pointer" | "key" | "text" if self.wayland.is_some() => {
                self.wayland.as_mut().unwrap().command(op, v)
            }
            "desktop" => self.desktop.command(hwnd, cmd, slot, arg),
            "pointer" => {
                Ok(json!({"sent":self.desktop.pointer(slot,rect[0],rect[1],rect[2],rect[3])}))
            }
            "key" => {
                Ok(json!({"sent":self.desktop.key(slot,rect[0],rect[1],rect[2]!=0,rect[3],false)}))
            }
            "text" => Ok(json!({"sent":self.desktop.text(slot,arg)})),
            "media" => self.movie.command(root, cmd, arg),
            _ => Err("Unknown island operation.".into()),
        }
    }
}

fn execute(op: &str, v: Value, hwnd: i64) -> Reply {
    GAME.with(|game| {
        let mut current = game.try_borrow_mut().map_err(|_| "Island busy.")?;
        match op {
            "open" => {
                if current.is_some() {
                    return Err("This process already has an open island.".into());
                }
                let mut session = Session::open(&v)?;
                #[cfg(target_os = "linux")]
                session.desktop.set_root(&session.root);
                let data = session.land.read(&session.root)?;
                *current = Some(session);
                Ok(data)
            }
            "close" => {
                *current = None;
                Ok(json!({}))
            }
            _ => current
                .as_mut()
                .ok_or("Island closed.")?
                .command(op, &v, hwnd),
        }
    })
}

// SAFETY: callers supply live NUL-terminated UTF-8 strings for this call.
// The returned pointer is released exactly once with bay_free, on this DLL.
#[unsafe(no_mangle)]
unsafe extern "C" fn bay_call(op: *const c_char, body: *const c_char, hwnd: i64) -> *mut c_char {
    let result = catch_unwind(AssertUnwindSafe(|| {
        if op.is_null() || body.is_null() {
            return Err("Missing request.".into());
        }
        // SAFETY: checked non-null. Byte strings are borrowed for the call.
        let (op, body) = unsafe { (CStr::from_ptr(op), CStr::from_ptr(body)) };
        let v = serde_json::from_slice(body.to_bytes()).map_err(|e| e.to_string())?;
        execute(op.to_str().map_err(|e| e.to_string())?, v, hwnd)
    }))
    .unwrap_or_else(|_| Err("Island service failed.".into()));
    let data = result.unwrap_or_else(|e| json!({"error":e}));
    CString::new(data.to_string())
        .unwrap_or_default()
        .into_raw()
}

#[unsafe(no_mangle)]
unsafe extern "C" fn bay_free(p: *mut c_char) {
    if !p.is_null() {
        // SAFETY: only pointers allocated by bay_call are passed back.
        drop(unsafe { CString::from_raw(p) });
    }
}

#[repr(C)]
#[derive(Clone, Copy)]
struct Pair {
    x: f32,
    y: f32,
}

// The collision hot path performs no JSON conversion or per-tick allocation.
#[unsafe(no_mangle)]
unsafe extern "C" fn bay_walk(area: *const c_char, at: Pair, delta: Pair, radius: f32) -> Pair {
    if area.is_null() {
        return at;
    }
    // SAFETY: borrowed NUL-terminated identifier supplied by the pawn.
    let Ok(area) = unsafe { CStr::from_ptr(area) }.to_str() else {
        return at;
    };
    catch_unwind(|| {
        GAME.with(|game| {
            let Ok(session) = game.try_borrow() else {
                return at;
            };
            let Some(s) = session.as_ref() else {
                return at;
            };
            let p = s.land.walk(
                area,
                Vec2::new(at.x, at.y),
                Vec2::new(delta.x, delta.y),
                radius,
            );
            Pair { x: p.x, y: p.y }
        })
    })
    .unwrap_or(at)
}

#[repr(C)]
#[derive(Default)]
struct Pixels {
    data: *const u8,
    bytes: usize,
    width: i32,
    height: i32,
    damage: [i32; 4],
}

// The caller copies the returned buffer before any other bridge call.
// On Linux a full BGRA frame borrows the compositor's current output.
// Version 2 extends the returned struct with an optional damage rectangle.
// A stale player must fail symbol lookup before it allocates a smaller return.
#[unsafe(no_mangle)]
extern "C" fn bay_frame_v2(slot: i32) -> Pixels {
    catch_unwind(|| {
        GAME.with(|game| {
            let Ok(mut session) = game.try_borrow_mut() else {
                return Pixels::default();
            };
            let Some(s) = session.as_mut() else {
                return Pixels::default();
            };
            let mut damage = [0; 4];
            let (width, height) = match slot {
                -1 => {
                    s.frame = s.movie.take_frame(|bytes| bytes.to_vec());
                    (0, 0)
                }
                -2 => {
                    let Some((w, h, data)) = s.dock.frame() else {
                        return Pixels::default();
                    };
                    s.frame = data;
                    (w, h)
                }
                #[cfg(windows)]
                _ if s.wayland.is_some() => {
                    let Some(size) =
                        s.wayland
                            .as_mut()
                            .unwrap()
                            .frame(slot, &mut s.frame, &mut damage)
                    else {
                        return Pixels::default();
                    };
                    size
                }
                #[cfg(windows)]
                _ => {
                    let Some(frame) = s.desktop.frame(slot as i64) else {
                        return Pixels::default();
                    };
                    s.frame = frame.bgra;
                    (frame.width, frame.height)
                }
                #[cfg(target_os = "linux")]
                _ => {
                    let Some(commit) = s.desktop.changed(slot as i64) else {
                        return Pixels::default();
                    };
                    let (bytes, region) = commit.unreal_pixels(&mut s.frame, true);
                    damage = region;
                    return Pixels {
                        data: bytes.as_ptr(),
                        bytes: bytes.len(),
                        width: commit.width,
                        height: commit.height,
                        damage,
                    };
                }
            };
            Pixels {
                data: s.frame.as_ptr(),
                bytes: s.frame.len(),
                width,
                height,
                damage,
            }
        })
    })
    .unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn request(op: &CStr, body: &CStr) -> Value {
        // SAFETY: the arguments outlive the call. Only the exported allocator
        // releases the response buffer, after it has been deserialized.
        unsafe {
            let result = bay_call(op.as_ptr(), body.as_ptr(), 0);
            assert!(!result.is_null());
            let value = serde_json::from_slice(CStr::from_ptr(result).to_bytes()).unwrap();
            bay_free(result);
            value
        }
    }

    #[test]
    fn session_lock_save_and_reopen() {
        let dir = tempfile::tempdir().unwrap();
        let args = json!({"root":dir.path(),"outline":[[0,0],[0,1],[1,1]]});
        let body = CString::new(args.to_string()).unwrap();
        assert_eq!(request(c"open", &body)["revision"], 0);
        assert!(request(c"open", &body)["error"].is_string());
        assert!(save::lock(dir.path()).is_err());
        let data = json!({"name":"Café 島","view":1.5});
        let prefs = json!({"command":"settings","value":data.to_string()});
        execute("prefs", prefs, 0).unwrap();
        request(c"close", c"{}");
        assert!(save::lock(dir.path()).is_ok());
        assert!(request(c"load", c"{}")["error"].is_string());
        request(c"open", &body);
        assert_eq!(request(c"prefs", cr#"{"command":"settings"}"#), data);
        request(c"close", c"{}");
    }

    #[test]
    fn invalid_calls_and_reentrancy_do_not_destroy_live_session() {
        assert!(request(c"open", c"{")["error"].is_string());
        let dir = tempfile::tempdir().unwrap();
        execute("open", json!({"root":dir.path(),"outline":[]}), 0).unwrap();
        GAME.with(|game| {
            let _borrow = game.borrow_mut();
            assert!(request(c"close", c"{}")["error"].is_string());
            assert_eq!(bay_frame_v2(0).bytes, 0);
            let at = Pair { x: 3., y: -7. };
            // SAFETY: the area identifier is static.
            let moved = unsafe { bay_walk(c"bay".as_ptr(), at, at, 0.366) };
            assert_eq!((moved.x, moved.y), (at.x, at.y));
        });
        for value in [
            "file:///private",
            "https://user:pass@example.test",
            "http://localhost/?key=x",
        ] {
            assert!(execute("dashboard_address", json!({"value":value}), 0).is_err());
        }
        assert_eq!(
            execute(
                "dashboard_address",
                json!({"value":"http://localhost:8123"}),
                0
            )
            .unwrap()["url"],
            "http://localhost:8123/"
        );
        assert_eq!(request(c"load", c"{}")["revision"], 0);
        request(c"close", c"{}");
    }
}
