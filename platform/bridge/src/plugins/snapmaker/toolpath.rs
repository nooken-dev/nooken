//! Visualize deposited filament from the managed island copy.
use crate::{files, jobs::Context, save};
use glam::{DVec2, DVec3};
use serde_json::{Value, json};
use std::{
    f64::consts::TAU,
    fs::{self, File},
    io::{BufRead, BufReader, Read},
    path::Path,
    sync::Mutex,
};

const MAX_BYTES: u64 = 128 * 1024 * 1024;
const MAX_LINE: u64 = 128 * 1024;
const MAX_SEGMENTS: usize = 150_000;
const MAX_EXPANDED_SEGMENTS: usize = 4_000_000;
const MAX_COORD: f64 = 1_000_000.;
const LIMIT: &str = "G-code previews support text files up to 128 MiB.";
const BAD: &str = "Couldn’t read this G-code.";
static WORKER: Mutex<()> = Mutex::new(());

pub fn execute(ctx: &Context, root: &Path, args: &Value) -> Result<Value, String> {
    let _guard = WORKER
        .try_lock()
        .map_err(|_| "A toolpath is still loading.")?;
    let id = args["asset"]
        .as_str()
        .ok_or("Choose an island print file.")?;
    let path = files::confined_copy(root, id)?;
    let extension = path
        .extension()
        .and_then(|value| value.to_str())
        .unwrap_or("");
    if !matches!(extension.to_ascii_lowercase().as_str(), "gcode" | "gco") {
        return Err("Choose a G-code or GCO file from Pockets.".into());
    }
    let file = File::open(path).map_err(|_| BAD)?;
    if file.metadata().map_err(|_| BAD)?.len() > MAX_BYTES {
        return Err(LIMIT.into());
    }
    let mut input = BufReader::new(file.take(MAX_BYTES + 1));
    let mut machine = Machine::default();
    let mut path = Toolpath::default();
    let mut line = Vec::new();
    let mut total = 0;
    loop {
        if ctx.cancelled() {
            return Err("Toolpath preview cancelled.".into());
        }
        line.clear();
        let bytes = input
            .by_ref()
            .take(MAX_LINE + 1)
            .read_until(b'\n', &mut line)
            .map_err(|_| BAD)?;
        if bytes == 0 {
            break;
        }
        total += bytes as u64;
        if total > MAX_BYTES {
            return Err(LIMIT.into());
        }
        if bytes as u64 > MAX_LINE {
            return Err("A G-code line is too long to preview.".into());
        }
        machine.line(&line, &mut path);
        if path.segments > MAX_EXPANDED_SEGMENTS {
            return Err("This preview exceeds four million extrusion segments.".into());
        }
    }
    if path.lines.is_empty() {
        return Err("No supported extrusion moves were found in this G-code.".into());
    }
    let (dimensions, data) = path.pack();
    let folder = root
        .canonicalize()
        .map_err(|_| BAD)?
        .join("Preview")
        .join("Prints");
    fs::create_dir_all(&folder).map_err(|_| BAD)?;
    if folder.canonicalize().ok().as_deref() != Some(folder.as_path()) {
        return Err("The preview directory is outside this island.".into());
    }
    let output = root
        .join("Preview")
        .join("Prints")
        .join(format!("{id}.lines"));
    if ctx.cancelled() {
        return Err("Toolpath preview cancelled.".into());
    }
    save::atomic(&output, &data).map_err(|_| "Couldn’t store this toolpath preview.")?;
    Ok(
        json!({"format":"G-code", "dimensions":dimensions.to_array(),
        "segments":path.segments, "shown":path.lines.len(), "skipped_arcs":path.skipped_arcs}),
    )
}

struct Toolpath {
    min: DVec3,
    max: DVec3,
    stride: usize,
    segments: usize,
    skipped_arcs: usize,
    lines: Vec<[DVec3; 2]>,
}

impl Default for Toolpath {
    fn default() -> Self {
        Self {
            min: DVec3::splat(f64::INFINITY),
            max: DVec3::splat(f64::NEG_INFINITY),
            stride: 1,
            segments: 0,
            skipped_arcs: 0,
            lines: Vec::new(),
        }
    }
}

impl Toolpath {
    fn push(&mut self, a: DVec3, b: DVec3) {
        self.min = self.min.min(a).min(b);
        self.max = self.max.max(a).max(b);
        let index = self.segments;
        self.segments += 1;
        if self.lines.len() == MAX_SEGMENTS {
            // Keep an even sample throughout the job when the drawing reaches its cap.
            let mut keep = false;
            self.lines.retain(|_| {
                keep = !keep;
                keep
            });
            self.stride *= 2;
        }
        if index.is_multiple_of(self.stride) {
            self.lines.push([a, b]);
        }
    }

    fn pack(&self) -> (DVec3, Vec<u8>) {
        let dimensions = self.max - self.min;
        let center = self.min + dimensions * 0.5;
        let scale = 2. / dimensions.max_element();
        let mut bytes = Vec::with_capacity(self.lines.len() * 24);
        for point in self.lines.iter().flatten() {
            let p = (*point - center) * scale;
            for coordinate in [p.x, p.z, -p.y] {
                bytes.extend_from_slice(&(coordinate as f32).to_le_bytes());
            }
        }
        (dimensions, bytes)
    }

    fn arc(&mut self, start: DVec3, end: DVec3, offset: DVec2, clockwise: bool) -> bool {
        let center = start.truncate() + offset;
        let first = start.truncate() - center;
        let last = end.truncate() - center;
        let radius = first.length();
        if radius <= 1.0e-6 || (last.length() - radius).abs() > (radius * 0.002).max(0.02) {
            return false;
        }
        let theta = first.to_angle();
        let difference = last.to_angle() - theta;
        let mut sweep = if clockwise {
            -(-difference).rem_euclid(TAU)
        } else {
            difference.rem_euclid(TAU)
        };
        if sweep.abs() < 1.0e-9 {
            sweep = if clockwise { -TAU } else { TAU };
        }
        let steps = ((sweep.abs() * radius / 0.5).ceil() as usize).clamp(1, 256);
        let mut previous = start;
        for index in 1..=steps {
            let t = index as f64 / steps as f64;
            let point = if index == steps {
                end
            } else {
                (center + DVec2::from_angle(theta + t * sweep) * radius)
                    .extend(start.z + t * (end.z - start.z))
            };
            self.push(previous, point);
            previous = point;
        }
        true
    }
}

struct Machine {
    position: DVec3,
    origin: DVec3,
    absolute: bool,
    absolute_e: bool,
    xy_arcs: bool,
    extrusion: [f64; 16],
    tool: usize,
    unit: f64,
}

impl Default for Machine {
    fn default() -> Self {
        Self {
            position: DVec3::ZERO,
            origin: DVec3::ZERO,
            absolute: true,
            absolute_e: true,
            xy_arcs: true,
            extrusion: [0.; 16],
            tool: 0,
            unit: 1.,
        }
    }
}

impl Machine {
    fn line(&mut self, line: &[u8], path: &mut Toolpath) {
        let line = line.strip_prefix(&[0xef, 0xbb, 0xbf]).unwrap_or(line);
        let mut input = Words(line);
        let Some((mut family, mut code)) = input.next() else {
            return;
        };
        if family == b'N' {
            let Some(command) = input.next() else { return };
            (family, code) = command;
        }
        let Some(code) = code.filter(|code| code.fract() == 0.) else {
            return;
        };
        match (family, code as i32) {
            (b'G', 20) => self.unit = 25.4,
            (b'G', 21) => self.unit = 1.,
            (b'G', 17..=19) => self.xy_arcs = code == 17.,
            (b'G', 90 | 91) => self.absolute = code == 90.,
            (b'M', 82 | 83) => self.absolute_e = code == 82.,
            (b'T', tool @ 0..=15) => self.tool = tool as usize,
            (b'G', motion @ (0..=3 | 92)) => self.movement(motion, input, path),
            _ => (),
        }
    }

    fn movement(&mut self, code: i32, words: Words<'_>, path: &mut Toolpath) {
        let mut axes = [None; 3];
        let mut extruder = None;
        let mut offset = DVec2::ZERO;
        for (letter, value) in words {
            let Some(value) = value
                .map(|n| n * self.unit)
                .filter(|n| n.abs() <= MAX_COORD)
            else {
                continue;
            };
            match letter {
                b'X'..=b'Z' => axes[(letter - b'X') as usize] = Some(value),
                b'E' => extruder = Some(value),
                b'I' => offset.x = value,
                b'J' => offset.y = value,
                _ => (),
            }
        }
        let e = &mut self.extrusion[self.tool];
        if code == 92 {
            for (axis, value) in axes.into_iter().enumerate() {
                if let Some(value) = value {
                    self.origin[axis] = self.position[axis] - value;
                }
            }
            if let Some(value) = extruder {
                *e = value;
            }
            return;
        }
        let start = self.position;
        let mut end = start;
        for (axis, value) in axes.into_iter().enumerate() {
            if let Some(value) = value {
                end[axis] = value
                    + if self.absolute {
                        self.origin[axis]
                    } else {
                        start[axis]
                    };
            }
        }
        if end.abs().max_element() > MAX_COORD {
            return;
        }
        self.position = end;
        let Some(value) = extruder else { return };
        let next = if self.absolute_e { value } else { *e + value };
        let amount = next - *e;
        *e = next;
        if amount < 1.0e-7 {
            return;
        }
        if code >= 2 {
            if !self.xy_arcs || !path.arc(start, end, offset, code == 2) {
                path.skipped_arcs += 1;
            }
        } else if start.distance_squared(end) > 1.0e-12 {
            path.push(start, end);
        }
    }
}

/// File bytes never leave this parser. Each letter owns the number before the next word.
struct Words<'a>(&'a [u8]);

impl Iterator for Words<'_> {
    type Item = (u8, Option<f64>);

    fn next(&mut self) -> Option<Self::Item> {
        loop {
            let (&first, rest) = self.0.split_first()?;
            self.0 = rest;
            if first == b';' || first == b'*' {
                self.0 = &[];
                return None;
            }
            if first == b'(' {
                self.0 = rest
                    .iter()
                    .position(|&byte| byte == b')')
                    .map_or(&[], |end| &rest[end + 1..]);
                continue;
            }
            if !first.is_ascii_alphabetic() {
                continue;
            }
            let length = rest
                .iter()
                .take_while(|byte| byte.is_ascii_digit() || matches!(byte, b'+' | b'-' | b'.'))
                .count();
            self.0 = &rest[length..];
            let number = std::str::from_utf8(&rest[..length])
                .ok()
                .and_then(|text| text.parse::<f64>().ok())
                .filter(|n| n.is_finite());
            return Some((first.to_ascii_uppercase(), number));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plots_extrusion_and_arcs_in_millimeters_across_modal_changes() {
        let mut machine = Machine::default();
        let mut path = Toolpath::default();
        for line in [
            "G90",
            "M82",
            "N1G0X10Y10Z.25*0",
            "G1 X20 E1; edge",
            "G1 E.2",
            "G0 X30",
            "G0 X20",
            "G92 X0 E0",
            "M83",
            "G91",
            "G1 y5e.6",
            "(comment) G1 Z.25 E.2",
            "G90",
            "G2 X0 Y20 I0 J2.5 E.7",
            "G2 X1 Y22 R1 E1",
            "G0 X150",
        ] {
            machine.line(line.as_bytes(), &mut path);
        }
        assert_eq!(
            path.lines[0],
            [DVec3::new(10., 10., 0.25), DVec3::new(20., 10., 0.25)]
        );
        assert_eq!(path.lines[1][1], DVec3::new(20., 15., 0.25));
        assert!(path.segments > 4);
        assert_eq!(path.skipped_arcs, 1);
        let (bounds, bytes) = path.pack();
        assert!(bounds.x < 15. && bounds.y == 10. && bounds.z == 0.25);
        assert_eq!(bytes.len(), path.lines.len() * 24);
    }

    #[test]
    fn dense_toolpaths_preserve_bounds_with_a_bounded_sample() {
        let mut path = Toolpath::default();
        for i in 0..(MAX_SEGMENTS * 3) {
            path.push(DVec3::new(i as f64, 0., 0.), DVec3::new(i as f64, 1., 0.));
        }
        assert_eq!(path.segments, MAX_SEGMENTS * 3);
        assert!(path.lines.len() <= MAX_SEGMENTS && path.stride >= 4);
        assert_eq!(path.max.x, (MAX_SEGMENTS * 3 - 1) as f64);
    }
}
