//! One private stream per T3 launch. Only the most recent webview frame is
//! retained. The game thread never waits for a socket or a pixel conversion.
use godot::prelude::*;
use rustix::event::{PollFd, PollFlags, poll};

use std::{
    fs,
    io::{self, Read, Write},
    net::Shutdown,
    os::{
        fd::AsFd,
        unix::{
            fs::{DirBuilderExt, OpenOptionsExt},
            net::{UnixListener, UnixStream},
        },
    },
    path::{Path, PathBuf},
    process::Command,
    sync::{Arc, Mutex},
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

struct Frame {
    sequence: i64,
    received: Instant,
    thread: String,
    width: i32,
    height: i32,
    rgba: Vec<u8>,
}

fn number(input: &mut impl Read) -> io::Result<u32> {
    let mut bytes = [0; 4];

    input.read_exact(&mut bytes)?;
    Ok(u32::from_le_bytes(bytes))
}

fn receive(input: &mut impl Read, sequence: i64, scratch: &mut Vec<u8>) -> io::Result<Option<Frame>> {
    let width = number(input)?;
    let height = number(input)?;

    if (width, height) == (0, 0) {
        return Ok(None);
    }

    let len = number(input)?;

    if !(1..=800).contains(&width) || !(1..=512).contains(&height) || !(1..=128).contains(&len) {
        return Err(io::ErrorKind::InvalidData.into());
    }

    let mut id = vec![0; len as usize];

    input.read_exact(&mut id)?;

    let thread = String::from_utf8(id).map_err(|_| io::ErrorKind::InvalidData)?;

    scratch.resize((width * height * 4) as usize, 0);
    input.read_exact(scratch)?;

    let mut rgba = vec![0; scratch.len()];

    super::pixels::swizzle(scratch, &mut rgba);

    Ok(Some(Frame {
        sequence,
        received: Instant::now(),
        thread,
        width: width as i32,
        height: height as i32,
        rgba,
    }))
}

// Wake on shutdown even if Electron never connected, or died mid-packet.
fn wait(source: &impl AsFd, stop: &UnixStream) -> io::Result<()> {
    let mut fds = [PollFd::new(source, PollFlags::IN), PollFd::new(stop, PollFlags::IN)];

    poll(&mut fds, None)?;

    if !fds[1].revents().is_empty() {
        return Err(io::ErrorKind::ConnectionAborted.into());
    }

    Ok(())
}

struct Reader {
    stream: UnixStream,
    stop: UnixStream,
}

impl Read for Reader {
    fn read(&mut self, data: &mut [u8]) -> io::Result<usize> {
        wait(&self.stream, &self.stop)?;
        self.stream.read(data)
    }
}

struct Directory(PathBuf);

impl Drop for Directory {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

pub(super) struct Preview {
    dir: Directory,
    stream: Option<PreviewStream>,
}

struct PreviewStream {
    stop: UnixStream,
    worker: JoinHandle<()>,
    latest: Arc<Mutex<Option<Arc<Frame>>>>,
}

impl Preview {
    // These are local T3 route components, never deep links or user text.
    fn valid_thread(id: &str) -> bool {
        (1..=128).contains(&id.len()) && id.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
    }

    // Selection feedback is independent of the browser guest stream. A
    // request alone is never evidence of the conversation being displayed.
    pub(super) fn selected(&self) -> Option<String> {
        self.stream.as_ref()?;

        let f = fs::OpenOptions::new()
            .read(true)
            .custom_flags((rustix::fs::OFlags::NOFOLLOW | rustix::fs::OFlags::NONBLOCK).bits() as i32)
            .open(self.dir.0.join("selected"))
            .ok()?;
        let meta = f.metadata().ok()?;

        if !meta.is_file() || meta.modified().ok()?.elapsed().ok()? > Duration::from_secs(2) {
            return None;
        }

        let mut id = String::new();

        f.take(129).read_to_string(&mut id).ok()?;
        Self::valid_thread(&id).then_some(id)
    }

    pub(super) fn select(&self, thread: &str) -> bool {
        if self.stream.is_none() || !Self::valid_thread(thread) {
            return false;
        }

        let tmp = self.dir.0.join("select.tmp");

        let Ok(mut file) = fs::File::create_new(&tmp) else {
            return false;
        };

        let sent = file
            .write_all(thread.as_bytes())
            .and_then(|_| fs::rename(&tmp, self.dir.0.join("select")))
            .is_ok();

        if !sent {
            let _ = fs::remove_file(tmp);
        }

        sent
    }

    pub(super) fn prepare(home: &Path, stream_previews: bool) -> io::Result<Self> {
        let base = home.join(".cache/puffin");

        fs::create_dir_all(&base)?;

        let path = base.join(format!("pv-{}", uuid::Uuid::new_v4().simple()));

        fs::DirBuilder::new().mode(0o700).create(&path)?;

        let dir = Directory(path);

        fs::write(
            dir.0.join("t3_preview.sh"),
            include_str!("../../scripts/desktop/t3-preview/t3_preview.sh"),
        )?;
        fs::write(
            dir.0.join("t3_preview.cjs"),
            include_str!("../../scripts/desktop/t3-preview/t3_preview.cjs"),
        )?;

        fs::write(
            dir.0.join("t3_keyring.cjs"),
            include_str!("../../scripts/desktop/t3-preview/t3_keyring.cjs"),
        )?;

        // The credential adapter also runs when the player turns off previews.
        let stream = stream_previews.then(|| Self::start_stream(&dir)).transpose()?;

        Ok(Self { dir, stream })
    }

    fn start_stream(dir: &Directory) -> io::Result<PreviewStream> {
        let listener = UnixListener::bind(dir.0.join("sock"))?;
        let (stop, cancel) = UnixStream::pair()?;
        let latest = Arc::new(Mutex::new(None));
        let output = latest.clone();

        let worker = thread::Builder::new().name("t3-webview".into()).spawn(move || {

            if wait(&listener, &cancel).is_err() {
                return;
            }

            let Ok((stream, _)) = listener.accept() else {
                return;
            };

            drop(listener);

            let mut input = Reader { stream, stop: cancel };
            let mut scratch = Vec::new();

            for serial in 1.. {

                let Ok(frame) = receive(&mut input, serial, &mut scratch) else {
                    break;
                };

                *output.lock().unwrap() = frame.map(Arc::new);

            }

            *output.lock().unwrap() = None;

        })?;

        Ok(PreviewStream { stop, worker, latest })
    }

    pub(super) fn command(&self, binary: &Path) -> Result<Command, String> {
        let mut cmd = super::files::app_command(Path::new("/bin/bash"))?;

        cmd.arg(self.dir.0.join("t3_preview.sh")).arg(binary);
        // T3 registers itself for its links. This launch can use a temporary
        // program that is gone when the window closes, so name the real one.
        cmd.env("T3CODE_DESKTOP_LAUNCHER_PATH", binary);

        if self.stream.is_some() {
            cmd.env("NOOKEN_T3_PREVIEW_SOCKET", self.dir.0.join("sock"));
        } else {
            cmd.env_remove("NOOKEN_T3_PREVIEW_SOCKET");
        }

        Ok(cmd)
    }

    fn current(&self) -> Option<Arc<Frame>> {
        let mut latest = self.stream.as_ref()?.latest.lock().ok()?;

        if latest.as_ref()?.received.elapsed() > Duration::from_millis(900) {
            *latest = None;
        }

        latest.clone()
    }
}

impl Drop for Preview {
    fn drop(&mut self) {
        if let Some(stream) = self.stream.take() {

            let _ = stream.stop.shutdown(Shutdown::Both);
            let _ = stream.worker.join();

        }
    }
}

impl super::Desktop {
    pub(crate) fn agent_preview(&self, token: &str, previous: i64) -> VarArray {
        if let Some(client) = self.clients.get(token)
            && let Some(frame) = client.preview.as_ref().and_then(Preview::current)
            && let Some(events) = &client.t3
            && events.active_thread(&frame.thread)
            && let Some(owner) = events.worker_for_thread(&frame.thread)
        {

            if frame.sequence == previous {
                return varray![frame.sequence];
            }

            let pixels = PackedByteArray::from(frame.rgba.as_slice());

            return varray![frame.sequence, frame.width, frame.height, &pixels, &GString::from(&owner)];

        }

        VarArray::default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn credential_adapter_can_run_without_a_preview_stream() {
        let home = tempfile::tempdir().unwrap();
        let preview = Preview::prepare(home.path(), false).unwrap();
        let command = preview.command(Path::new("/opt/t3/launch")).unwrap();

        assert!(preview.dir.0.join("t3_keyring.cjs").is_file());
        assert!(!preview.dir.0.join("sock").exists());
        assert!(!preview.select("qa"));
        assert!(
            command
                .get_envs()
                .any(|(key, value)| { key == "NOOKEN_T3_PREVIEW_SOCKET" && value.is_none() })
        );
        // Links have to work after this temporary folder is gone.
        assert!(
            command
                .get_envs()
                .any(|(key, value)| { key == "T3CODE_DESKTOP_LAUNCHER_PATH" && value == Some("/opt/t3/launch".as_ref()) })
        );
    }

    #[test]
    fn navigation_is_not_acknowledgement() {
        let home = tempfile::tempdir().unwrap();
        let preview = Preview::prepare(home.path(), true).unwrap();
        let file = preview.dir.0.join("selected");

        assert!(!preview.select("../thread"));
        assert!(preview.select("qa-a"));

        assert_eq!(preview.selected(), None);

        fs::write(&file, "qa-a").unwrap();

        assert!(preview.select("qa-b"));

        assert_eq!(fs::read_to_string(preview.dir.0.join("select")).unwrap(), "qa-b");
        assert_eq!(preview.selected().as_deref(), Some("qa-a"));

        assert!(preview.select("qa-a"));

        assert_eq!(fs::read_to_string(preview.dir.0.join("select")).unwrap(), "qa-a");

        fs::File::open(&file)
            .unwrap()
            .set_modified(std::time::SystemTime::UNIX_EPOCH)
            .unwrap();

        assert_eq!(preview.selected(), None);

        fs::write(&file, "x".repeat(129)).unwrap();

        assert_eq!(preview.selected(), None);

        fs::remove_file(&file).unwrap();
        std::os::unix::fs::symlink(preview.dir.0.join("select"), &file).unwrap();

        assert_eq!(preview.selected(), None);
    }

    fn packet(width: u32, height: u32, len: u32) -> Vec<u8> {
        let mut bytes = [width, height, len].into_iter().flat_map(u32::to_le_bytes).collect::<Vec<_>>();

        bytes.extend_from_slice(b"qa");
        bytes.extend_from_slice(&[1, 2, 3, 255]);
        bytes
    }

    #[test]
    fn webview_protocol() {
        let mut scratch = Vec::new();
        let frame = receive(&mut packet(1, 1, 2).as_slice(), 7, &mut scratch).unwrap().unwrap();

        assert_eq!((frame.sequence, frame.thread.as_str()), (7, "qa"));
        assert_eq!(frame.rgba, [3, 2, 1, 255]);

        assert!(receive(&mut &[0; 8][..], 8, &mut scratch).unwrap().is_none());

        for (w, h, n) in [(0, 1, 2), (801, 1, 2), (1, 513, 2), (1, 1, 129), (1, 1, 0), (2, 1, 2)] {
            assert!(receive(&mut packet(w, h, n).as_slice(), 9, &mut scratch).is_err());
        }
    }

    #[test]
    fn cancellation_and_disconnect() {
        let home = tempfile::tempdir().unwrap();

        drop(Preview::prepare(home.path(), true).unwrap());

        let preview = Preview::prepare(home.path(), true).unwrap();
        let path = preview.dir.0.clone();
        let mut stream = UnixStream::connect(path.join("sock")).unwrap();

        let wait_for = |serial: Option<i64>| {

            let start = Instant::now();

            while preview.current().map(|frame| frame.sequence) != serial {

                assert!(start.elapsed() < Duration::from_millis(800));

                thread::sleep(Duration::from_millis(2));

            }

        };

        stream.write_all(&packet(1, 1, 2)).unwrap();
        wait_for(Some(1));
        stream.write_all(&[0; 8]).unwrap();
        wait_for(None);
        stream.write_all(&packet(1, 1, 2)).unwrap();
        wait_for(Some(3));
        drop(stream);
        wait_for(None);
        drop(preview);

        assert!(!path.exists());

        let preview = Preview::prepare(home.path(), true).unwrap();
        let mut stream = UnixStream::connect(preview.dir.0.join("sock")).unwrap();

        stream.write_all(&[1, 0]).unwrap();
        drop(preview);
    }
}
