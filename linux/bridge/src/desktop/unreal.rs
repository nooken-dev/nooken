//! Unreal's native Wayland frame adapter and optional WSL stdio transport.
//! The caller pulls changed commits and controls cadence on one thread.
use super::{Commit, Desktop, LEGACY_COVERAGE_BITS, pixels};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{self, BufRead, BufWriter, Read, Write},
    os::fd::AsFd,
};

#[derive(Deserialize)]
struct Request {
    op: String,
    #[serde(default)]
    command: String,
    #[serde(default)]
    value: String,
    #[serde(default)]
    slot: i64,
    #[serde(default)]
    rect: Vec<i32>,
    #[serde(default)]
    damage: bool,
}

fn command(desktop: &mut Desktop, request: &Request) -> Result<Value, String> {
    let slot = request.slot;
    let coords = || -> Result<[i32; 4], String> {
        request
            .rect
            .as_slice()
            .try_into()
            .map_err(|_| "Invalid Wayland input.".into())
    };
    let sent = match request.op.as_str() {
        "desktop" => return desktop.command(0, &request.command, slot, &request.value),
        "key" => {
            let [a, b, c, d] = coords()?;
            desktop.key(slot, a, b, c != 0, d, false)
        }
        "pointer" => {
            let [a, b, c, d] = coords()?;
            desktop.pointer(slot, a, b, c, d)
        }
        "text" => desktop.text(slot, &request.value),
        _ => return Err("Unknown Wayland operation.".into()),
    };
    Ok(json!({"sent":sent}))
}

impl Commit<'_> {
    // Both consumers borrow full BGRA outputs directly. Only copy when the
    // GPU needs tightly packed damage rows or a legacy library supplies RGBA.
    pub(crate) fn unreal_pixels<'a>(
        &'a self,
        scratch: &'a mut Vec<u8>,
        partial: bool,
    ) -> (&'a [u8], [i32; 4]) {
        if self.bgra {
            if partial && let Some(area) = self.damage {
                scratch.resize(area.len(), 0);
                area.copy(self.pixels, self.width, scratch, false);
                return (scratch, [area.x, area.y, area.width, area.height]);
            }
            return (self.pixels, [0; 4]);
        }
        scratch.resize(self.pixels.len(), 0);
        pixels::swizzle(self.pixels, scratch);
        (scratch, [0; 4])
    }
}

#[derive(Default)]
struct Frames {
    previous: [u64; LEGACY_COVERAGE_BITS],
    scratch: Vec<u8>,
}

impl Frames {
    fn invalidate(&mut self, request: &Request) {
        match request.command.as_str() {
            "shutdown" => self.previous.fill(0),
            "bind" | "release" | "suspend" | "resume" | "resize" => {
                if let Some(seq) = self.previous.get_mut(request.slot as usize) {
                    *seq = 0;
                }
            }
            "pump" if request.slot > 0 => {
                for (slot, seq) in self.previous.iter_mut().enumerate() {
                    if request.slot & (1 << slot) != 0 {
                        *seq = 0;
                    }
                }
            }
            _ => {}
        }
    }

    fn write(
        &mut self,
        request: &Request,
        commit: Commit<'_>,
        out: &mut impl Write,
    ) -> io::Result<()> {
        // Desktop::changed already validates the packed stride, damage bounds,
        // unchanged dimensions and contiguous wlroots serial. Check our own
        // delivery sequence too, since the host can reassign a texture slot.
        let slot = self.previous.get_mut(request.slot as usize);
        let previous = slot.map_or(0, |seq| std::mem::replace(seq, commit.sequence));
        let partial =
            request.damage && previous != 0 && previous.checked_add(1) == Some(commit.sequence);
        let (bytes, [x, y, w, h]) = commit.unreal_pixels(&mut self.scratch, partial);
        if w > 0 {
            out.write_all(&(bytes.len() as u32 + 24).to_le_bytes())?;
            out.write_all(&(commit.width as u32 | (1 << 31)).to_le_bytes())?;
            for n in [commit.height, x, y, w, h] {
                out.write_all(&n.to_le_bytes())?;
            }
        } else {
            out.write_all(&(bytes.len() as u32 + 8).to_le_bytes())?;
            out.write_all(&commit.width.to_le_bytes())?;
            out.write_all(&commit.height.to_le_bytes())?;
        }
        out.write_all(bytes)
    }
}

fn serve(desktop: &mut Desktop, mut input: impl BufRead, mut out: impl Write) -> io::Result<()> {
    let mut line = Vec::new();
    let mut frames = Frames::default();
    loop {
        line.clear();
        let size = input
            .by_ref()
            .take(1024 * 1024)
            .read_until(b'\n', &mut line)?;
        if size == 0 {
            return Ok(());
        }
        if line.last() != Some(&b'\n') {
            return Err(io::Error::other("Incomplete or oversized Wayland request."));
        }
        let result = match serde_json::from_slice::<Request>(&line) {
            Ok(request) if request.op == "frame" => {
                if let Some(commit) = desktop.changed(request.slot) {
                    frames.write(&request, commit, &mut out)?;
                } else {
                    out.write_all(&0u32.to_le_bytes())?;
                }
                out.flush()?;
                continue;
            }
            Ok(request) => {
                frames.invalidate(&request);
                command(desktop, &request)
            }
            Err(_) => Err("Invalid Wayland request.".into()),
        };
        let bytes = serde_json::to_vec(&result.unwrap_or_else(|error| json!({ "error":error })))?;
        out.write_all(&(bytes.len() as u32).to_le_bytes())?;
        out.write_all(&bytes)?;
        out.flush()?;
    }
}

pub fn run() -> io::Result<()> {
    let mut desktop = Desktop::default();
    let data = dirs::data_dir().ok_or_else(|| io::Error::other("Missing Linux data directory."))?;
    desktop.set_root(&data.join("puffin-bay/unreal"));
    // Avoid stdout's newline processing for multi-megabyte binary payloads.
    let out = File::from(io::stdout().as_fd().try_clone_to_owned()?);
    let result = serve(&mut desktop, io::stdin().lock(), BufWriter::new(out));
    // The host can exit between frames. Destroy every private display on
    // both EOF and broken pipe, even if the game never sent shutdown.
    let _ = desktop.command(0, "shutdown", 0, "");
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn damage_follows_only_a_contiguous_texture_and_preserves_bgra() {
        let data = (0..128).collect::<Vec<u8>>();
        let commit = |sequence| Commit {
            width: 8,
            height: 4,
            sequence,
            pixels: &data,
            damage: pixels::Damage::checked((8, 4), [3, 1, 5, 3], 8, 9),
            bgra: true,
        };
        let mut request =
            serde_json::from_str::<Request>(r#"{"op":"frame","damage":true}"#).unwrap();
        let mut frames = Frames::default();
        let mut bytes = Vec::new();
        for (seq, patch) in [(1, false), (2, true), (4, false), (5, true)] {
            bytes.clear();
            frames.write(&request, commit(seq), &mut bytes).unwrap();
            if patch {
                let header = [40, 0x8000_0008u32, 4, 3, 1, 2, 2]
                    .map(u32::to_le_bytes)
                    .concat();
                assert_eq!(&bytes[..28], header);
                assert_eq!(&bytes[28..], [&data[44..52], &data[76..84]].concat());
            } else {
                assert_eq!(&bytes[12..], data);
            }
        }
        for action in [
            "bind", "resize", "release", "suspend", "resume", "shutdown", "pump",
        ] {
            let msg = json!({"op":"desktop","command":action,"slot":i64::from(action=="pump")});
            frames.previous[0] = 5;
            frames.invalidate(&serde_json::from_value(msg).unwrap());
            bytes.clear();
            frames.write(&request, commit(6), &mut bytes).unwrap();
            assert_eq!(&bytes[12..], data);
        }
        request.damage = false;
        bytes.clear();
        frames.write(&request, commit(7), &mut bytes).unwrap();
        assert_eq!(&bytes[12..], data);
    }

    #[test]
    fn ordered_replies_with_empty_frames_and_rejected_input() {
        let input = br#"{"op":"frame","slot":3}
{"op":"desktop","command":"info","rect":[]}
{"op":"key","rect":[]}
{"op":"key","rect":[65,0,1,0]}
{"op":"pointer","rect":[1,20,30,0]}
{"op":"desktop","command":"bind","value":"unknown"}
{"op":"desktop","command":"list"}
"#;
        let mut bytes = Vec::new();
        serve(&mut Desktop::default(), &input[..], &mut bytes).unwrap();
        let mut data = bytes.as_slice();
        assert_eq!(data.split_off(..4).unwrap(), &[0; 4]);
        let mut next = || {
            let len = u32::from_le_bytes(data.split_off(..4).unwrap().try_into().unwrap());
            serde_json::from_slice::<Value>(data.split_off(..len as usize).unwrap()).unwrap()
        };
        assert_eq!(next()["active"], -1);
        assert!(next()["error"].is_string());
        assert_eq!(next(), json!({"sent":false}));
        assert_eq!(next(), json!({"sent":false}));
        assert!(next()["error"].is_string());
        assert_eq!(next(), json!({"windows":[]}));
        assert!(data.is_empty());
    }
}
