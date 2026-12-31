//! The control pipe never carries app pixels. Both types of packet can be
//! split across arbitrary pipe reads, even in the middle of a length field.
use std::{
    collections::HashMap,
    io::{self, Read, Write},
    sync::{Arc, Mutex, mpsc},
};
const CONTROL_LIMIT: usize = 64 << 20;

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "Invalid Nooken pipe message")
}

pub fn write_message(mut output: impl Write, data: &[u8]) -> io::Result<()> {
    if !(1..=CONTROL_LIMIT).contains(&data.len()) {
        return Err(invalid());
    }
    let mut header = *b"PBC1....";
    header[4..].copy_from_slice(&(data.len() as u32).to_le_bytes());
    output.write_all(&header)?;
    output.write_all(data)?;
    output.flush()
}

pub fn read_message(mut input: impl Read) -> io::Result<Vec<u8>> {
    let mut header = [0; 8];
    input.read_exact(&mut header)?;
    let len = u32::from_le_bytes(header[4..].try_into().unwrap()) as usize;
    if &header[..4] != b"PBC1" || !(1..=CONTROL_LIMIT).contains(&len) {
        return Err(invalid());
    }
    let mut data = vec![0; len];
    input.read_exact(&mut data)?;
    Ok(data)
}

pub fn frame_request(slot: i64, epoch: u64) -> Vec<u8> {
    let mut packet = Vec::with_capacity(17);
    packet.push(0);
    packet.extend(slot.to_le_bytes());
    packet.extend(epoch.to_le_bytes());
    packet
}

pub fn read_frame_request(packet: &[u8]) -> Option<(i64, u64)> {
    if packet.len() != 17 || packet[0] != 0 {
        return None;
    }
    Some((
        i64::from_le_bytes(packet[1..9].try_into().unwrap()),
        u64::from_le_bytes(packet[9..17].try_into().unwrap()),
    ))
}

#[derive(Debug, PartialEq)]
pub struct Frame {
    pub slot: i64,
    pub epoch: u64,
    pub width: u32,
    pub height: u32,
    pub sequence: u64,
    pub micros: u64,
    pub pixels: Vec<u8>,
}

impl Frame {
    fn length(&self) -> io::Result<usize> {
        if !(1..=8192).contains(&self.width)
            || !(1..=8192).contains(&self.height)
            || self.width * self.height > 8192 * 4320
        {
            return Err(invalid());
        }
        Ok((self.width * self.height * 4) as usize)
    }
    pub fn write(&self, mut writer: impl Write) -> io::Result<()> {
        if self.pixels.len() != self.length()? {
            return Err(invalid());
        }
        let mut header = [0; 44];
        header[..4].copy_from_slice(b"PBF2");
        header[4..12].copy_from_slice(&self.slot.to_le_bytes());
        header[12..20].copy_from_slice(&self.epoch.to_le_bytes());
        header[20..24].copy_from_slice(&self.width.to_le_bytes());
        header[24..28].copy_from_slice(&self.height.to_le_bytes());
        header[28..36].copy_from_slice(&self.sequence.to_le_bytes());
        header[36..44].copy_from_slice(&self.micros.to_le_bytes());
        writer.write_all(&header)?;
        writer.write_all(&self.pixels)?;
        writer.flush()
    }
    pub fn read(mut reader: impl Read) -> io::Result<Self> {
        let mut header = [0; 44];
        reader.read_exact(&mut header)?;
        if &header[..4] != b"PBF2" {
            return Err(invalid());
        }
        let mut f = Self {
            slot: i64::from_le_bytes(header[4..12].try_into().unwrap()),
            epoch: u64::from_le_bytes(header[12..20].try_into().unwrap()),
            width: u32::from_le_bytes(header[20..24].try_into().unwrap()),
            height: u32::from_le_bytes(header[24..28].try_into().unwrap()),
            sequence: u64::from_le_bytes(header[28..36].try_into().unwrap()),
            micros: u64::from_le_bytes(header[36..44].try_into().unwrap()),
            pixels: Vec::new(),
        };
        f.pixels.resize(f.length()?, 0);
        reader.read_exact(&mut f.pixels)?;
        Ok(f)
    }
}

// Backpressure while a previous binding is still being written should only
// replace that slot's pending image. Keep at most one queue entry per slot.
type Pending = Arc<Mutex<HashMap<i64, Frame>>>;
pub struct FrameSender {
    order: mpsc::Sender<i64>,
    pending: Pending,
}

pub fn frame_queue() -> (FrameSender, impl Iterator<Item = Frame>) {
    let pending: Pending = Default::default();
    let (order, slots) = mpsc::channel();
    let output = FrameSender {
        order,
        pending: pending.clone(),
    };
    (
        output,
        slots
            .into_iter()
            .filter_map(move |slot| pending.lock().unwrap().remove(&slot)),
    )
}

impl FrameSender {
    pub fn submit(&self, frame: Frame) -> io::Result<()> {
        let slot = frame.slot;
        let replaced = self.pending.lock().unwrap().insert(slot, frame);
        if replaced.is_none() {
            self.order
                .send(slot)
                .map_err(|_| io::Error::other("Lost WSL output pipe"))?;
        }
        Ok(())
    }
}

#[derive(Default)]
pub struct Surfaces(HashMap<i64, (u64, Option<Frame>)>);
impl Surfaces {
    pub fn bind(&mut self, slot: i64, epoch: u64) {
        self.0.insert(slot, (epoch, None));
    }
    pub fn push(&mut self, frame: Frame) {
        if let Some((epoch, pixels)) = self.0.get_mut(&frame.slot)
            && *epoch == frame.epoch
        {
            *pixels = Some(frame);
        }
    }
    pub fn take(&mut self, slot: i64) -> Option<Frame> {
        self.0.get_mut(&slot)?.1.take()
    }
}
// Do not expose Object methods or allow a second configuration call to
// change the directory of a running game.
pub fn inbox_method(method: &str) -> bool {
    matches!(
        method,
        "open_inbox" | "close_inbox" | "take_request" | "send_result" | "publish_plugins"
    )
}

pub fn allowed(method: &str, configured: bool) -> bool {
    if !configured {
        return method == "configure";
    }
    inbox_method(method)
        || matches!(
            method,
            "catalog"
                | "uid"
                | "load_island"
                | "install_location_layout"
                | "change"
                | "home_plots"
                | "can_stand"
                | "walk"
                | "request_path"
                | "poll_path"
                | "cancel_path"
                | "worker_path"
                | "poll_worker_path"
                | "prefs"
                | "setup_info"
                | "start"
                | "cancel"
                | "poll"
                | "launch"
                | "desktop_command"
                | "desktop_pointer"
                | "desktop_scroll"
                | "desktop_key"
                | "desktop_text"
                | "app_frame"
                | "app_pointer"
                | "t3_window"
                | "media"
                | "frame"
                | "send_screen"
                | "read_screen"
                | "web_photo"
                | "read_photo"
                | "cancel_photo"
                | "print_photo"
                | "reader"
                | "handoff"
                | "web"
        )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{self, Read};

    struct Slow<R>(R);
    impl<R: Read> Read for Slow<R> {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            let len = buf.len().min(3);
            self.0.read(&mut buf[..len])
        }
    }

    #[test]
    fn only_allow_known_bridge_calls_after_configuration() {
        assert!(!allowed("free", true));
        assert!(!allowed("serve_presenter", true));
        assert!(!allowed("change", false));
        assert!(!allowed("configure", true));
        assert!(allowed("configure", false));
        assert!(allowed("desktop_command", true));
    }

    #[test]
    fn commands_survive_split_pipe_reads_and_binary_data() {
        let mut pipe = Vec::new();
        write_message(&mut pipe, &[5, 0, 10, 13, 26, 255]).unwrap();
        write_message(&mut pipe, &[6, 2]).unwrap();
        let mut fragmented = Slow(pipe.as_slice());
        assert_eq!(
            read_message(&mut fragmented).unwrap(),
            [5, 0, 10, 13, 26, 255]
        );
        assert_eq!(read_message(&mut fragmented).unwrap(), [6, 2]);
        assert!(read_message(&mut fragmented).is_err());
    }

    #[test]
    fn malformed_lengths_fail_before_allocating() {
        for len in [0u32, u32::MAX] {
            let mut pipe = Vec::from(*b"PBC1");
            pipe.extend(len.to_le_bytes());
            assert_eq!(
                read_message(&mut pipe.as_slice()).unwrap_err().kind(),
                io::ErrorKind::InvalidData
            );
        }
    }

    fn frame(epoch: u64, value: u8) -> Frame {
        Frame {
            slot: 2,
            epoch,
            width: 3,
            height: 2,
            sequence: 12,
            micros: 54,
            pixels: vec![value; 24],
        }
    }

    #[test]
    fn transports_surface_ids_beyond_a_byte() {
        let slot = 513;
        assert_eq!(
            read_frame_request(&frame_request(slot, 42)),
            Some((slot, 42))
        );
        let mut expected = frame(42, 3);
        expected.slot = slot;
        let mut pipe = Vec::new();
        expected.write(&mut pipe).unwrap();
        assert_eq!(Frame::read(pipe.as_slice()).unwrap(), expected);
    }

    #[test]
    fn handles_binary_pixels_and_rejects_invalid_surface_sizes() {
        let mut pipe = vec![];
        frame(22, 134).write(&mut pipe).unwrap();
        assert_eq!(
            Frame::read(&mut Slow(pipe.as_slice())).unwrap(),
            frame(22, 134)
        );
        assert!(Frame::read(&mut &pipe[..pipe.len() - 1]).is_err());
        for (w, h) in [(0, 2), (3, 1), (u32::MAX, 2), (1, 0), (8192, 8192)] {
            let mut bad = frame(3, 5);
            bad.width = w;
            bad.height = h;
            assert!(bad.write(&mut vec![]).is_err());
        }
    }

    #[test]
    fn rapid_rebinding_coalesces_without_disconnecting_other_apps() {
        let (out, input) = frame_queue();
        for slot in 0..70 {
            let mut f = frame(1, 1);
            f.slot = slot;
            out.submit(f).unwrap();
        }
        for i in 2..=100 {
            out.submit(frame(i, i as u8)).unwrap();
        }
        drop(out);
        let values: Vec<_> = input.collect();
        assert_eq!(values.len(), 70);
        assert_eq!(values[2], frame(100, 100));
        assert_eq!(values[3].epoch, 1);
    }

    #[test]
    fn late_pixels_from_a_previous_binding_never_replace_the_new_app() {
        let mut slots = Surfaces::default();
        slots.bind(2, 4);
        slots.push(frame(4, 100));
        slots.bind(2, 6);
        assert!(slots.take(2).is_none());
        slots.push(frame(6, 101));
        slots.push(frame(4, 102));
        slots.push(frame(6, 103));
        assert_eq!(slots.take(2), Some(frame(6, 103)));
        assert!(slots.take(2).is_none());
        assert!(slots.take(10).is_none());
    }
}
