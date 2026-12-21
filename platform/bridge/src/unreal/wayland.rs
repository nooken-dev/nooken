//! The private Wayland session belongs to the Linux user. Only fixed operations
//! and compositor buffers cross the anonymous pipes. Never enumerate HWNDs or
//! fall back to host apps when the distribution or compositor is unavailable.
use super::Reply;
use serde_json::{Value, json};
use std::{
    array,
    io::{self, Read, Write},
    os::windows::process::CommandExt,
    process::{Command, Stdio},
    sync::mpsc::{self, Receiver, Sender, TryRecvError},
    thread,
    time::Duration,
};

const OFFLINE: &str = "PuffinBay WSL desktop is offline. Run scripts/launch/windows/Unreal.cmd -SetupWayland to prepare it.";
const SLOTS: usize = 10;
const MAX_BYTES: u32 = 8192 * 4320 * 4;
const TIMEOUT: Duration = Duration::from_secs(12);

struct Frame {
    width: i32,
    height: i32,
    damage: [i32; 4],
    bgra: Vec<u8>,
}

enum Request {
    Command(Value, Option<Sender<Reply>>),
    Frame(usize, Vec<u8>, Sender<Option<Frame>>),
}

fn read_size(input: &mut impl Read) -> io::Result<u32> {
    let mut bytes = [0; 4];
    input.read_exact(&mut bytes)?;
    Ok(u32::from_le_bytes(bytes))
}

fn read_frame(input: &mut impl Read, mut bgra: Vec<u8>) -> io::Result<Option<Frame>> {
    let size = read_size(input)?;
    if size == 0 {
        return Ok(None);
    }
    let tag = read_size(input)?;
    let width = tag & 0x7fff_ffff;
    let height = read_size(input)?;
    if !(1..=8192).contains(&width)
        || !(1..=8192).contains(&height)
        || width * height * 4 > MAX_BYTES
    {
        return Err(io::ErrorKind::InvalidData.into());
    }
    let (header, damage, bytes) = if tag != width {
        let [x, y, w, h] = [
            read_size(input)?,
            read_size(input)?,
            read_size(input)?,
            read_size(input)?,
        ];
        if w == 0 || h == 0 || w > width || h > height || x > width - w || y > height - h {
            return Err(io::ErrorKind::InvalidData.into());
        }
        (24, [x as i32, y as i32, w as i32, h as i32], w * h * 4)
    } else {
        (8, [0; 4], width * height * 4)
    };
    if size != header + bytes {
        return Err(io::ErrorKind::InvalidData.into());
    }
    bgra.resize(bytes as usize, 0);
    input.read_exact(&mut bgra)?;
    Ok(Some(Frame {
        width: width as i32,
        height: height as i32,
        damage,
        bgra,
    }))
}

fn process(
    requests: Receiver<Request>,
    mut output: impl Write,
    mut input: impl Read,
) -> io::Result<()> {
    let mut line = Vec::with_capacity(256);
    let mut data = Vec::new();
    for request in requests {
        line.clear();
        match &request {
            Request::Command(value, _) => serde_json::to_writer(&mut line, value)?,
            Request::Frame(slot, _, _) => {
                write!(line, "{{\"op\":\"frame\",\"slot\":{slot},\"damage\":true}}")?
            }
        }
        line.push(b'\n');
        output.write_all(&line)?;
        output.flush()?;
        match request {
            Request::Command(_, reply) => {
                let length = read_size(&mut input)?;
                if length == 0 || length > 32 * 1024 * 1024 {
                    return Err(io::ErrorKind::InvalidData.into());
                }
                data.resize(length as usize, 0);
                input.read_exact(&mut data)?;
                if let Some(reply) = reply {
                    let result: Value = serde_json::from_slice(&data)?;
                    let _ = reply.send(match result["error"].as_str() {
                        Some(error) => Err(error.into()),
                        None => Ok(result),
                    });
                }
            }
            Request::Frame(_, reuse, reply) => {
                let _ = reply.send(read_frame(&mut input, reuse)?);
            }
        }
    }
    Ok(())
}

fn run(qa: bool, requests: Receiver<Request>) -> io::Result<()> {
    let mut command = Command::new("wsl.exe");
    command.args([
        "--distribution",
        "PuffinBay",
        "--user",
        "puffin",
        "--cd",
        "~",
        "--exec",
        "/bin/bash",
        ".cache/puffin/unreal/backend.sh",
    ]);
    if qa {
        command.arg("--qa");
    }
    let mut child = command
        .creation_flags(0x08000000) // CREATE_NO_WINDOW
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()?;
    // Closing stdin is the lifetime signal. The Linux process drops only this
    // session's clients and display servers, including on a broken pipe.
    let result = process(
        requests,
        child.stdin.take().unwrap(),
        child.stdout.take().unwrap(),
    );
    let _ = child.wait();
    result
}

pub(super) struct Wayland {
    requests: Option<Sender<Request>>,
    worker: Option<thread::JoinHandle<()>>,
    pending: [Option<Receiver<Option<Frame>>>; SLOTS],
    info: Option<Receiver<Reply>>,
    pump: Option<Receiver<Reply>>,
}

impl Wayland {
    pub(super) fn new(qa: bool) -> Self {
        let (sender, receiver) = mpsc::channel();
        let worker = thread::Builder::new()
            .name("Puffin Wayland".into())
            .spawn(move || {
                let _ = run(qa, receiver);
            })
            .ok();
        Self {
            requests: Some(sender),
            worker,
            pending: array::from_fn(|_| None),
            info: None,
            pump: None,
        }
    }

    pub(super) fn command(&mut self, op: &str, request: &Value) -> Reply {
        let mut value = request.clone();
        value["op"] = json!(op);
        let cmd = request["command"].as_str().unwrap_or_default();
        let tx = self.requests.as_ref().ok_or(OFFLINE)?;
        if matches!(op, "key" | "pointer") {
            // No frame transfer or cross-VM round trip on the input thread.
            tx.send(Request::Command(value, None))
                .map_err(|_| OFFLINE)?;
            return Ok(json!({"queued":true}));
        }
        // Each snapshot is consumed once. Never overwrite a pending child
        // window notification, nor use a pre-focus snapshot after a rebind.
        if matches!(cmd, "pump" | "info") {
            let pending = if cmd == "pump" {
                &mut self.pump
            } else {
                &mut self.info
            };
            let result = if let Some(receiver) = pending.as_ref() {
                match receiver.try_recv() {
                    Ok(reply) => reply,
                    Err(TryRecvError::Empty) => return Ok(json!({"pending":true})),
                    Err(_) => return Err(OFFLINE.into()),
                }
            } else {
                Ok(json!({"pending":true}))
            };
            let (sender, receiver) = mpsc::channel();
            tx.send(Request::Command(value, Some(sender)))
                .map_err(|_| OFFLINE)?;
            *pending = Some(receiver);
            return result;
        }
        if matches!(
            cmd,
            "bind" | "release" | "focus" | "blur" | "resume" | "suspend" | "resize"
        ) {
            self.info = None;
        }
        if matches!(cmd, "bind" | "release")
            && let Some(slot) = request["slot"].as_u64()
            && let Some(pending) = self.pending.get_mut(slot as usize)
        {
            *pending = None;
        }
        let (sender, receiver) = mpsc::channel();
        tx.send(Request::Command(value, Some(sender)))
            .map_err(|_| OFFLINE)?;
        receiver.recv_timeout(TIMEOUT).map_err(|_| OFFLINE)?
    }

    /// One in-flight request per surface. A slow client cannot accumulate
    /// stale frames. Swapping the two buffers keeps the FFI borrow valid.
    pub(super) fn frame(
        &mut self,
        slot: i32,
        data: &mut Vec<u8>,
        damage: &mut [i32; 4],
    ) -> Option<(i32, i32)> {
        let slot = usize::try_from(slot).ok()?;
        let pending = self.pending.get_mut(slot)?;
        let mut result = None;
        let mut reuse = Vec::new();
        if let Some(receiver) = pending.as_ref() {
            let next = receiver.try_recv().ok()?;
            if let Some(frame) = next {
                result = Some((frame.width, frame.height));
                *damage = frame.damage;
                reuse = std::mem::replace(data, frame.bgra);
            }
        }
        let (sender, receiver) = mpsc::channel();
        self.requests
            .as_ref()?
            .send(Request::Frame(slot, reuse, sender))
            .ok()?;
        *pending = Some(receiver);
        result
    }
}

impl Drop for Wayland {
    fn drop(&mut self) {
        self.requests.take();
        // Normal teardown completes well before this bound. A stalled WSL
        // service must never prevent Unreal from shutting down.
        if let Some(worker) = self.worker.take() {
            for _ in 0..100 {
                if worker.is_finished() {
                    let _ = worker.join();
                    return;
                }
                thread::sleep(Duration::from_millis(10));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_each_frame_before_allocating_or_uploading() {
        let data = [12u32, 1, 1, 0xff010203].map(u32::to_le_bytes).concat();
        let frame = read_frame(&mut &*data, Vec::new()).unwrap().unwrap();
        assert_eq!(frame.bgra, [3, 2, 1, 255]);
        let region = [28u32, 0x8000_0040, 64, 63, 4, 1, 1, 0xff012345]
            .map(u32::to_le_bytes)
            .concat();
        let part = read_frame(&mut &*region, Vec::new()).unwrap().unwrap();
        assert_eq!(part.damage, [63, 4, 1, 1]);
        assert_eq!(part.bgra, [0x45, 0x23, 0x01, 0xff]);
        let mut bad = region;
        bad[12..16].copy_from_slice(&u32::MAX.to_le_bytes());
        assert!(read_frame(&mut &*bad, Vec::new()).is_err());
        for len in 0..data.len() {
            assert!(read_frame(&mut &data[..len], Vec::new()).is_err());
        }
        for header in [
            [12, 1, 0],
            [12, u32::MAX, u32::MAX],
            [11, 1, 1],
            [12, 8192, 8192],
        ] {
            let data = header.map(u32::to_le_bytes).concat();
            assert!(read_frame(&mut &*data, Vec::new()).is_err());
        }
        assert!(read_frame(&mut &[0; 4][..], Vec::new()).unwrap().is_none());
    }
}
