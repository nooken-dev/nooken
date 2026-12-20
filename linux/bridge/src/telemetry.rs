//! Desktop statistics and the Watch share one device sampler. CPU is this
//! process's share of the VM or host's available CPU time.
//! NVIDIA's counters describe the entire device, including other applications.
//! Keep one optional sampler in the background, never run a command per frame.
use serde_json::{Value, json};
use std::{
    fs,
    io::{BufRead, BufReader},
    path::Path,
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex},
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

fn cpu_ticks() -> Option<(u64, u64)> {
    let global = fs::read_to_string("/proc/stat").ok()?;
    // Through steal. Guest time is already included in user and nice.
    let total = global
        .lines()
        .next()?
        .split_whitespace()
        .skip(1)
        .take(8)
        .try_fold(0u64, |sum, s| sum.checked_add(s.parse().ok()?))?;
    let process = fs::read_to_string("/proc/self/stat").ok()?;
    // Skip the parenthesized name, which can contain spaces. Field 3 is state.
    let mut fields = process.rsplit_once(')')?.1.split_whitespace();
    let user: u64 = fields.nth(11)?.parse().ok()?;
    Some((user + fields.next()?.parse::<u64>().ok()?, total))
}

#[derive(Clone, Copy, Debug, PartialEq)]
struct GpuReading {
    utilization: Option<f64>,
    temperature: Option<f64>,
    used: Option<u64>,
    total: Option<u64>,
}

fn bounded(field: &str, maximum: f64) -> Option<f64> {
    let value = field.trim().parse().ok()?;
    (0.0..=maximum).contains(&value).then_some(value)
}

fn memory_bytes(field: &str) -> Option<u64> {
    field.trim().parse::<u64>().ok()?.checked_mul(1048576)
}

fn nvidia_row(adapter: &str, row: &str) -> Option<GpuReading> {
    let mut fields = row.rsplitn(5, ',');
    let total = memory_bytes(fields.next()?);
    let used = memory_bytes(fields.next()?);
    let temperature = bounded(fields.next()?, 150.);
    let utilization = bounded(fields.next()?, 100.);
    let name = fields.next()?.trim();
    (!name.is_empty() && adapter.contains(name)).then_some(GpuReading {
        utilization,
        temperature,
        used,
        total,
    })
}

type Readout = Arc<Mutex<Option<(Instant, GpuReading)>>>;

#[derive(Default)]
pub(super) struct Counters {
    previous: Option<(u64, u64)>,
    serial: u64,
    gpu: Readout,
    child: Option<Child>,
    worker: Option<JoinHandle<()>>,
}

impl Counters {
    pub(super) fn start(adapter: &str) -> Self {
        let mut counters = Self::default();
        if !adapter.contains("NVIDIA") {
            return counters;
        }
        let Some(path) = ["/usr/lib/wsl/lib/nvidia-smi", "/usr/bin/nvidia-smi"]
            .into_iter()
            .find(|s| Path::new(s).is_file())
        else {
            return counters;
        };
        let Ok(mut process) = Command::new(path)
            .args([
                "--query-gpu=name,utilization.gpu,temperature.gpu,memory.used,memory.total",
                "--format=csv,noheader,nounits",
                "--loop-ms=500",
            ])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        else {
            return counters;
        };
        let channel = counters.gpu.clone();
        let adapter = adapter.to_owned();
        let stdout = process.stdout.take().expect("piped stdout");
        counters.child = Some(process);
        counters.worker = thread::Builder::new()
            .name("Puffin GPU".into())
            .spawn(move || {
                for row in BufReader::new(stdout).lines().map_while(Result::ok) {
                    if let Some(reading) = nvidia_row(&adapter, &row)
                        && let Ok(mut readout) = channel.lock()
                    {
                        *readout = Some((Instant::now(), reading));
                    }
                }
            })
            .ok();
        counters
    }

    pub(super) fn read(&mut self) -> Value {
        self.serial += 1;
        let now = cpu_ticks();
        let cpu = now.zip(self.previous).and_then(|((p, t), (p0, t0))| {
            (t > t0).then(|| 100. * p.saturating_sub(p0) as f64 / (t - t0) as f64)
        });
        self.previous = now;
        let card = self
            .gpu
            .try_lock()
            .ok()
            .and_then(|guard| *guard)
            .filter(|(at, _)| at.elapsed() < Duration::from_secs(2))
            .map(|(_, reading)| reading);
        json!({
            "serial": self.serial,
            "cpu_percent": cpu,
            "gpu_percent": card.and_then(|v| v.utilization),
            "gpu_temperature_c": card.and_then(|v| v.temperature),
            "vram_bytes": card.and_then(|v| v.used),
            "vram_total_bytes": card.and_then(|v| v.total),
        })
    }
}

impl Drop for Counters {
    fn drop(&mut self) {
        if let Some(mut child) = self.child.take() {
            let _ = child.kill();
            let _ = child.wait();
        }
        if let Some(thread) = self.worker.take() {
            let _ = thread.join();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn optional_gpu_requires_the_rendering_adapter() {
        assert_eq!(
            nvidia_row(
                "Microsoft Direct3D12 (NVIDIA A)",
                "NVIDIA A, 17, 35.60, 820, 8192"
            ),
            Some(GpuReading {
                utilization: Some(17.),
                temperature: Some(35.6),
                used: Some(820 * 1048576),
                total: Some(8192 * 1048576),
            })
        );
        assert_eq!(nvidia_row("NVIDIA B", "NVIDIA A, 20, 60, 23, 8192"), None);
        assert_eq!(
            nvidia_row("NVIDIA A", "NVIDIA A, [N/A], 69.44, 23, [N/A]"),
            Some(GpuReading {
                utilization: None,
                temperature: Some(69.44),
                used: Some(23 * 1048576),
                total: None,
            })
        );
        assert_eq!(
            nvidia_row("NVIDIA A", "NVIDIA A, 0, nan, 0, 8192")
                .unwrap()
                .temperature,
            None
        );
        let mut counters = Counters::start("Other");
        assert_eq!(counters.read()["gpu_percent"], Value::Null);
        assert!(cpu_ticks().is_some());
    }
}
