//! Low-frequency resource counters. PDH enumeration can take milliseconds,
//! so only the optional overlay/benchmarks start a worker. No window names
//! or user activity are recorded. Unavailable metrics stay null.
use crate::window_capture::Device;
use serde_json::{Value, json};
use std::{
    sync::{
        OnceLock,
        mpsc::{self, Receiver, SyncSender},
    },
    thread,
    time::{Duration, Instant},
};
use windows::{
    Win32::{
        Foundation::FILETIME,
        Graphics::Dxgi::{
            DXGI_MEMORY_SEGMENT_GROUP_LOCAL, DXGI_QUERY_VIDEO_MEMORY_INFO, IDXGIAdapter3,
            IDXGIDevice,
        },
        System::{
            Performance::*,
            Threading::{GetCurrentProcess, GetProcessTimes},
        },
    },
    core::{Interface, PCWSTR, w},
};

/// WGC's SystemRelativeTime and QPC share the same time base. Measure the
/// age at submission. Godot adds the interval to its frame_post_draw signal.
/// This is a software estimate, not physical input-to-photon latency.
pub(super) fn age_us(stamp: i64) -> i64 {
    static FREQUENCY: OnceLock<i64> = OnceLock::new();
    if stamp <= 0 {
        return i64::MIN;
    }
    let hz = *FREQUENCY.get_or_init(|| {
        let mut n = 0;
        // SAFETY: writable counter storage, immutable frequency.
        unsafe {
            let _ = QueryPerformanceFrequency(&mut n);
        }
        n
    });
    let mut now = 0;
    // SAFETY: QPC writes a 64-bit monotonic count.
    if hz <= 0 || unsafe { QueryPerformanceCounter(&mut now) }.is_err() {
        return i64::MIN;
    }
    let elapsed = (i128::from(now) * 10_000_000 / i128::from(hz) - i128::from(stamp)) / 10;
    // A compositor timestamp can be for the upcoming refresh. Retain
    // a small signed offset until the frame_post_draw measurement, so
    // these frames are not silently excluded from the latency sample.
    if (-1_000_000..=i128::from(i64::MAX)).contains(&elapsed) {
        elapsed as i64
    } else {
        i64::MIN
    }
}

fn local_memory(device: &Device) -> Option<u64> {
    // SAFETY: query this process's local segment on the actual capture adapter.
    unsafe {
        let gpu: IDXGIAdapter3 = device
            .gpu
            .cast::<IDXGIDevice>()
            .ok()?
            .GetAdapter()
            .ok()?
            .cast()
            .ok()?;
        let mut memory = DXGI_QUERY_VIDEO_MEMORY_INFO::default();
        gpu.QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &mut memory)
            .ok()?;
        Some(memory.CurrentUsage)
    }
}

fn cpu_time() -> Option<f64> {
    let (mut start, mut end, mut kernel, mut user) = (
        FILETIME::default(),
        FILETIME::default(),
        FILETIME::default(),
        FILETIME::default(),
    );
    // SAFETY: this process's pseudo handle is borrowed and outputs are distinct.
    unsafe {
        GetProcessTimes(
            GetCurrentProcess(),
            &mut start,
            &mut end,
            &mut kernel,
            &mut user,
        )
        .ok()?;
    }
    let ticks = |f: FILETIME| ((f.dwHighDateTime as u64) << 32) | f.dwLowDateTime as u64;
    Some((ticks(kernel) + ticks(user)) as f64 * 1e-7)
}

#[derive(Default)]
struct Engines {
    query: PDH_HQUERY,
    counter: PDH_HCOUNTER,
}
impl Drop for Engines {
    fn drop(&mut self) {
        if !self.query.is_invalid() {
            // SAFETY: PDH owns its counters. Closing the query closes them.
            unsafe {
                PdhCloseQuery(self.query);
            }
        }
    }
}
impl Engines {
    fn open() -> Option<Self> {
        let mut h = Self::default();
        // SAFETY: the query and counter remain on this single worker thread.
        unsafe {
            if PdhOpenQueryW(PCWSTR::null(), 0, &mut h.query) != 0
                || PdhAddEnglishCounterW(
                    h.query,
                    w!(r"\GPU Engine(*)\Utilization Percentage"),
                    0,
                    &mut h.counter,
                ) != 0
                || PdhCollectQueryData(h.query) != 0
            {
                return None;
            }
        }
        Some(h)
    }
    fn sample(&self, game: &[u16]) -> Option<f64> {
        let (mut bytes, mut count) = (0, 0);
        // SAFETY: PDH reports the size in bytes. Round up to an aligned
        // allocation and bound the number of records before reading them.
        unsafe {
            if PdhCollectQueryData(self.query) != 0
                || PdhGetFormattedCounterArrayW(
                    self.counter,
                    PDH_FMT_DOUBLE,
                    &mut bytes,
                    &mut count,
                    None,
                ) != PDH_MORE_DATA
                || !(1..=64 * 1024 * 1024).contains(&bytes)
            {
                return None;
            }
            let mut items = vec![
                PDH_FMT_COUNTERVALUE_ITEM_W::default();
                (bytes as usize).div_ceil(size_of::<PDH_FMT_COUNTERVALUE_ITEM_W>())
            ];
            if PdhGetFormattedCounterArrayW(
                self.counter,
                PDH_FMT_DOUBLE,
                &mut bytes,
                &mut count,
                Some(items.as_mut_ptr()),
            ) != 0
                || count as usize > items.len()
            {
                return None;
            }
            items[..count as usize]
                .iter()
                .filter_map(|v| {
                    if v.szName.is_null()
                        || !matches!(
                            v.FmtValue.CStatus,
                            PDH_CSTATUS_VALID_DATA | PDH_CSTATUS_NEW_DATA
                        )
                    {
                        return None;
                    }
                    if !v.szName.as_wide().starts_with(game) {
                        return None;
                    }
                    let n = v.FmtValue.Anonymous.doubleValue;
                    n.is_finite().then(|| n.clamp(0., 100.))
                })
                .reduce(f64::max)
        }
    }
}

#[derive(Default, Clone, Copy)]
struct Sample {
    cpu: Option<f64>,
    gpu: Option<f64>,
    serial: u64,
}

pub(super) struct Telemetry {
    stop: Option<SyncSender<()>>,
    worker: Option<thread::JoinHandle<()>>,
    samples: Receiver<Sample>,
    last: Sample,
}
impl Drop for Telemetry {
    fn drop(&mut self) {
        self.stop.take();
        // Nothing may still execute in this DLL during GDExtension unload.
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}
impl Telemetry {
    pub(super) fn start() -> Self {
        let (stop, exit) = mpsc::sync_channel::<()>(1);
        let (output, samples) = mpsc::sync_channel::<Sample>(3);
        let worker = thread::Builder::new()
            .name("Puffin counters".into())
            .spawn(move || {
                let game = format!("pid_{}_", std::process::id())
                    .encode_utf16()
                    .collect::<Vec<_>>();
                let cores = thread::available_parallelism().map_or(1., |v| v.get() as f64);
                let mut engine = Engines::open();
                let mut before = cpu_time();
                let mut mark = Instant::now();
                let mut serial = 0;
                while let Err(mpsc::RecvTimeoutError::Timeout) =
                    exit.recv_timeout(Duration::from_millis(850))
                {
                    let current = cpu_time();
                    let now = Instant::now();
                    let cpu = before.zip(current).map(|(a, b)| {
                        ((b - a) * 100. / (now - mark).as_secs_f64() / cores).clamp(0., 100.)
                    });
                    before = current;
                    mark = now;
                    let gpu = engine.as_ref().and_then(|p| p.sample(&game));
                    serial += 1;
                    if engine.is_none() && serial % 12 == 0 {
                        engine = Engines::open();
                    }
                    let _ = output.try_send(Sample { gpu, cpu, serial });
                }
            })
            .ok();
        Self {
            stop: Some(stop),
            worker,
            samples,
            last: Sample::default(),
        }
    }

    pub(super) fn snapshot(&mut self, device: Option<&Device>) -> Value {
        while let Ok(s) = self.samples.try_recv() {
            self.last = s
        }
        json!({"serial":self.last.serial,"cpu_percent":self.last.cpu,
            "gpu_percent":self.last.gpu,"vram_bytes":device.and_then(local_memory)})
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn stamps_follow_qpc() {
        let (mut current, mut hz) = (0, 0);
        unsafe {
            QueryPerformanceCounter(&mut current).unwrap();
            QueryPerformanceFrequency(&mut hz).unwrap();
        }
        let timestamp = (current as i128 * 10_000_000 / hz as i128) as i64;
        assert!((15_000..500_000).contains(&age_us(timestamp - 150_000)));
        assert_eq!(age_us(0), i64::MIN);
        assert!((-200_001..0).contains(&age_us(timestamp + 2_000_000)));
        assert_eq!(age_us(timestamp + 80_000_000), i64::MIN);
    }
}
