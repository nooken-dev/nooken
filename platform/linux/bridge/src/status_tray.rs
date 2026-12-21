//! The watcher needs to keep its D-Bus connection even while the tray is
//! closed. Like the desktop catalog, keep GLib and GTK out of Godot.
use serde::Deserialize;
use serde_json::Value;
use std::{
    env,
    io::{self, BufRead, BufReader, Read, Write},
    os::{
        fd::OwnedFd,
        unix::net::{UnixDatagram, UnixStream},
    },
    process::{Child, Command, Stdio},
    sync::Mutex,
    time::Duration,
};

const INVALID: &str = "Invalid tray request.";
const GONE: &str = "This tray item has closed. Refresh the tray.";
const OFFLINE: &str = "Could not reach the desktop tray. Check the session bus and Python GObject.";
static TRAY: Mutex<Option<Tray>> = Mutex::new(None);
static APPS: Mutex<Option<(UnixDatagram, UnixDatagram)>> = Mutex::new(None);

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum Request<'a> {
    Status {},
    Activate {
        id: &'a str,
        x: Option<i32>,
        y: Option<i32>,
    },
    Secondary {
        id: &'a str,
        x: Option<i32>,
        y: Option<i32>,
    },
    Context {
        id: &'a str,
        x: Option<i32>,
        y: Option<i32>,
    },
    Menu {
        id: &'a str,
        entry: &'a str,
    },
}

fn valid_id(id: &str) -> bool {
    id.len() == 32 && id.bytes().all(|byte| byte.is_ascii_hexdigit())
}

fn enabled() -> bool {
    env::var("PUFFIN_SYSTEM_TRAY").as_deref() == Ok("1")
        || (env::var("XDG_CURRENT_DESKTOP").as_deref() == Ok("PuffinBay")
            && env::var_os("PUFFIN_WSLG").is_none())
}

fn app_channel<T>(
    use_pair: impl FnOnce(&UnixDatagram, &UnixDatagram) -> io::Result<T>,
) -> io::Result<T> {
    let mut sockets = APPS.lock().map_err(|_| io::ErrorKind::NotConnected)?;
    let (sender, receiver) = match sockets.as_ref() {
        Some(pair) => pair,
        None => {
            let pair = UnixDatagram::pair()?;
            pair.0.set_nonblocking(true)?;
            pair.1.set_nonblocking(true)?;
            sockets.insert(pair)
        }
    };
    use_pair(sender, receiver)
}

/// Only the existing private launcher pipe supplies addresses. Never give an
/// app the host's bus, expose an address to Godot or block a compositor tick
/// on the watcher. The socket can queue registrations before the first status.
pub(crate) fn app_bus(token: &str, address: &str) {
    if enabled()
        && valid_id(token)
        && address.len() <= 1024
        && address.starts_with("unix:")
        && !address.contains([';', '\0', '\n'])
    {
        let _ = app_channel(|sender, _| sender.send(format!("{token}\n{address}").as_bytes()));
    }
}

// Only a status request can start the helper. A stale action cannot restart
// a watcher, address an arbitrary D-Bus destination or retry a click.
fn request(args: &Value) -> Result<bool, String> {
    use Request::*;
    let valid = match Request::deserialize(args).map_err(|_| INVALID)? {
        Status {} => return Ok(true),
        Activate { id, x, y } | Secondary { id, x, y } | Context { id, x, y } => {
            valid_id(id) && x.is_some() == y.is_some()
        }
        Menu { id, entry } => valid_id(id) && valid_id(entry),
    };
    valid.then_some(false).ok_or_else(|| INVALID.into())
}

pub(crate) fn run(args: &Value) -> Result<Value, String> {
    let status = request(args)?;
    if !enabled() {
        return Err("Open the tray in a Puffin Bay desktop session.".into());
    }
    if !env::var("DBUS_SESSION_BUS_ADDRESS").is_ok_and(|s| s.starts_with("unix:")) {
        return Err("The desktop session bus is unavailable.".into());
    }
    let mut tray = TRAY.lock().map_err(|_| OFFLINE)?;
    if tray.is_none() && status {
        *tray = Some(Tray::start().map_err(|_| OFFLINE)?);
    }
    let result = tray.as_mut().ok_or(GONE)?.exchange(args);
    match result {
        Ok(reply) => match reply["error"].as_str() {
            Some(error) => Err(error.into()),
            None => Ok(reply),
        },
        Err(_) => {
            *tray = None;
            Err(OFFLINE.into())
        }
    }
}

pub(crate) fn shutdown() {
    if let Ok(mut tray) = TRAY.lock() {
        *tray = None;
    }
    if let Ok(mut apps) = APPS.lock() {
        *apps = None;
    }
}

struct Tray {
    child: Child,
    socket: UnixStream,
}

impl Tray {
    fn start() -> io::Result<Self> {
        let (socket, peer) = UnixStream::pair()?;
        let timeout = Some(Duration::from_secs(3));
        socket.set_read_timeout(timeout)?;
        socket.set_write_timeout(timeout)?;
        let receiver = app_channel(|_, receiver| receiver.try_clone())?;
        let child = Command::new("/usr/bin/python3")
            .args([
                "-I",
                "-B",
                "-c",
                include_str!("../scripts/desktop/status_tray.py"),
                "--apps",
            ])
            .env_remove("DISPLAY")
            .env_remove("WAYLAND_DISPLAY")
            .env_remove("WAYLAND_SOCKET")
            .env_remove("G_DBUS_DEBUG")
            .env("GDK_BACKEND", "none")
            .env("GIO_USE_VFS", "local")
            .env("NO_AT_BRIDGE", "1")
            // fd 0 is a full-duplex socket. The private datagram channel on
            // fd 1 accepts only one-way notifications from the compositor.
            .stdin(OwnedFd::from(peer))
            .stdout(OwnedFd::from(receiver))
            .stderr(Stdio::null())
            .spawn()?;
        Ok(Self { child, socket })
    }

    fn exchange(&mut self, args: &Value) -> io::Result<Value> {
        let mut line = serde_json::to_vec(args)?;
        line.push(b'\n');
        self.socket.write_all(&line)?;
        line.clear();
        BufReader::new(&self.socket)
            .take(1024 * 1024)
            .read_until(b'\n', &mut line)?;
        if !line.ends_with(b"\n") {
            return Err(io::ErrorKind::InvalidData.into());
        }
        Ok(serde_json::from_slice(&line)?)
    }
}

impl Drop for Tray {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn only_status_starts_the_tray_and_only_opaque_actions_cross_the_socket() {
        let id = "1234567890abcdef1234567890abcdef";
        assert_eq!(request(&json!({"action":"status"})), Ok(true));
        for action in ["activate", "secondary", "context"] {
            let args = json!({"action":action, "id":id, "x":-32, "y":1024});
            assert_eq!(request(&args), Ok(false));
        }
        assert_eq!(
            request(&json!({"action":"menu","id":id,"entry":id})),
            Ok(false)
        );
        for invalid in [
            json!({"action":"status","bus":"other"}),
            json!({"action":"activate","id":":1.2/StatusNotifierItem"}),
            json!({"action":"secondary","id":id,"method":"Close"}),
            json!({"action":"context","id":id,"x":4294967296_u64,"y":0}),
            json!({"action":"menu","id":id,"entry":2}),
            json!({"action":"start"}),
        ] {
            assert!(request(&invalid).is_err());
        }
    }

    #[test]
    #[ignore = "Requires dbus-run-session, python3-gi and GdkPixbuf"]
    fn private_bus_registers_activates_and_retires_items() {
        // A private bus is essential even when this test runs on a workstation.
        const CLIENT: &str = r#"
import json, signal, subprocess, sys, threading
from gi.repository import Gio, GLib

signal.alarm(8)
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
watcher = 'org.kde.StatusNotifierWatcher'
info = Gio.DBusNodeInfo.new_for_xml('''<node><interface name="org.kde.StatusNotifierItem">
  <property name="Id" type="s" access="read"/>
  <property name="IconPixmap" type="a(iiay)" access="read"/>
  <method name="Activate"><arg type="i"/><arg type="i"/></method>
</interface></node>''')
events = []
def click(_bus, _sender, _path, _iface, method, params, invocation):
    events.append((method, params.unpack()))
    invocation.return_value(None)

props = dict(Id=GLib.Variant('s', 'Example'),
             IconPixmap=GLib.Variant('a(iiay)', [(1, 1, bytes([255, 0, 0, 255]))]))
bus.register_object('/Example', info.interfaces[0], click, lambda *args: props[args[-1]])
loop = GLib.MainLoop()
threading.Thread(target=loop.run, daemon=True).start()

def ask(helper, **args):
    print(json.dumps(args or dict(action='status')), file=helper.stdin, flush=True)
    return json.loads(helper.stdout.readline())

def start():
    return subprocess.Popen([sys.executable, '-IB', '-c', sys.argv[1]], text=True,
                            stdin=subprocess.PIPE, stdout=subprocess.PIPE)

with start() as tray:
    assert ask(tray) == dict(items=[], watcher=True)
    for _ in range(2):
        bus.call_sync(watcher, '/StatusNotifierWatcher', watcher,
                      'RegisterStatusNotifierItem', GLib.Variant('(s)', ('/Example',)),
                      GLib.VariantType.new('()'), Gio.DBusCallFlags.NO_AUTO_START, 1000, None)
    item, = ask(tray)['items']
    assert item['title'] == 'Example' and item['icon'].startswith('iVBORw0KGgo')
    assert ask(tray, action='activate', id=item['id'], x=-20, y=4)['ok']
    assert events == [('Activate', (-20, 4))]
    with start() as second:
        result = ask(second)
        assert not result['watcher'] and len(result['items']) == 1
        second.stdin.close()
    bus.close_sync()
    assert ask(tray)['items'] == []
    assert 'error' in ask(tray, action='activate', id=item['id'])
    tray.stdin.close()
"#;
        let result = Command::new("/usr/bin/dbus-run-session")
            .env_clear()
            .env("PATH", "/usr/bin:/bin")
            .args([
                "--",
                "/usr/bin/python3",
                "-IB",
                "-c",
                CLIENT,
                include_str!("../scripts/desktop/status_tray.py"),
            ])
            .status()
            .unwrap();
        assert!(result.success());
    }
}
