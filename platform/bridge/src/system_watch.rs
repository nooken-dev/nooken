//! System-wide counters for the wearable. A worn watch requests at most one
//! sample a second. The game thread never waits for procfs or a disk query.
use serde_json::{Value, json};

use std::{
    path::Path,
    sync::mpsc::{self, Receiver, Sender, SyncSender, TryRecvError},
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

#[derive(Clone, Copy)]
struct Ticks {
    total: u64,
    idle: u64,
}

impl Ticks {
    fn busy_since(self, previous: Self) -> Option<f64> {
        let elapsed = self.total.checked_sub(previous.total)?;
        let idle = self.idle.checked_sub(previous.idle)?;
        let busy = elapsed.checked_sub(idle)?;

        (elapsed > 0).then(|| 100.0 * busy as f64 / elapsed as f64)
    }
}

struct Capacity {
    total: u64,
    available: u64,
}

#[cfg(any(windows, target_os = "linux"))]
impl Capacity {
    fn new(total: u64, available: u64) -> Option<Self> {
        (total > 0 && available <= total).then_some(Self { total, available })
    }
}

#[derive(Default)]
struct Sample {
    system: Option<&'static str>,
    logical_cpus: Option<usize>,
    cpu: Option<Ticks>,
    memory: Option<Capacity>,
    disk: Option<Capacity>,
}

#[derive(Default)]
struct Session {
    requested: Option<Instant>,
    pending: Option<Receiver<Sample>>,
    serial: u64,
    percent: Option<f64>,
    latest: Sample,
}

impl Session {
    fn receive(&mut self) {
        let Some(inbox) = &self.pending else { return };

        match inbox.try_recv() {
            Ok(sample) => {

                self.serial += 1;
                self.percent = sample
                    .cpu
                    .zip(self.latest.cpu)
                    .filter(|_| sample.logical_cpus == self.latest.logical_cpus)
                    .and_then(|(now, before)| now.busy_since(before));
                self.latest = sample;

            }

            Err(TryRecvError::Empty) => return,
            Err(TryRecvError::Disconnected) => *self = Self::default(),
        }

        self.pending = None;
    }

    fn status(&self) -> Value {
        let sample = &self.latest;
        let memory = sample.memory.as_ref();
        let disk = sample.disk.as_ref();

        json!({
            "serial": self.serial,
            "system": sample.system,
            "logical_cpus": sample.logical_cpus,
            "cpu_percent": self.percent,
            "memory_total_bytes": memory.map(|m| m.total),
            "memory_available_bytes": memory.map(|m| m.available),
            "disk_total_bytes": disk.map(|d| d.total),
            "disk_available_bytes": disk.map(|d| d.available),
        })
    }
}

struct Sampler {
    requests: SyncSender<Sender<Sample>>,
    thread: JoinHandle<()>,
}

impl Sampler {
    fn start(root: &Path) -> Option<Self> {
        // IslandBridge configures its save root once. Only the worker owns
        // this copy, and no filesystem path crosses the JSON boundary.
        let root = root.to_owned();
        let (requests, queue) = mpsc::sync_channel::<Sender<Sample>>(1);

        let thread = thread::Builder::new()
            .name("Landside Watch".into())
            .spawn(move || {
                while let Ok(reply) = queue.recv() {
                    let _ = reply.send(platform::sample(&root));
                }
            })
            .ok()?;

        Some(Self { requests, thread })
    }
}

#[derive(Default)]
pub(super) struct Watch {
    sampler: Option<Sampler>,
    session: Session,
}

impl Watch {
    pub(super) fn stop(&mut self) {
        // Drop any outstanding reply as well as the CPU baseline. The
        // worker sleeps on recv() until worn again, with no timer or I/O.
        self.session = Session::default();
    }

    pub(super) fn poll(&mut self, root: &Path) -> Value {
        let now = Instant::now();

        if self
            .session
            .requested
            .is_some_and(|then| now.duration_since(then) >= Duration::from_secs(3))
        {
            // Don't show pre-suspend values or compute an average across
            // an inactive session or an unresponsive volume.
            self.stop();
        }

        let s = &mut self.session;

        s.receive();

        if s.pending.is_none()
            && !root.as_os_str().is_empty()
            && s.requested.is_none_or(|then| now.duration_since(then) >= Duration::from_secs(1))
        {

            s.requested = Some(now);

            if self.sampler.is_none() {
                self.sampler = Sampler::start(root);
            }

            if let Some(worker) = &self.sampler {

                let (reply, inbox) = mpsc::channel();

                if worker.requests.try_send(reply).is_ok() {
                    s.pending = Some(inbox);
                }

            }

        }

        s.status()
    }
}

impl Drop for Watch {
    fn drop(&mut self) {
        // Stop native code before the extension can unload. Never join
        // when the player changes devices.
        if let Some(worker) = self.sampler.take() {

            drop(worker.requests);

            let _ = worker.thread.join();

        }
    }
}

#[cfg(target_os = "macos")]
mod platform {
    use super::Sample;

    pub(super) fn sample(_: &std::path::Path) -> Sample {
        Sample {
            system: Some("macOS"),
            logical_cpus: std::thread::available_parallelism().ok().map(|n| n.get()),
            ..Default::default()
        }
    }
}

#[cfg(target_os = "linux")]
mod platform {
    use super::{Capacity, Sample, Ticks};
    use std::{fs, path::Path, sync::OnceLock};

    fn cpu(stat: &str) -> Option<Ticks> {
        let mut fields = stat.lines().next()?.split_whitespace();

        if fields.next()? != "cpu" {
            return None;
        }

        // user, nice, system, idle, iowait, irq, softirq, steal. Guest and
        // guest_nice are already part of user and nice.
        let mut total = 0u64;
        let mut idle = 0u64;

        for i in 0..8 {

            let ticks = fields.next()?.parse::<u64>().ok()?;

            total = total.checked_add(ticks)?;

            if i == 3 || i == 4 {
                idle = idle.checked_add(ticks)?;
            }

        }

        Some(Ticks { total, idle })
    }

    fn memory(info: &str) -> Option<Capacity> {
        let bytes = |name: &str| {

            let mut fields = info.lines().find_map(|line| line.strip_prefix(name))?.split_whitespace();
            let kib = fields.next()?.parse::<u64>().ok()?;

            if fields.next()? != "kB" {
                return None;
            }

            kib.checked_mul(1024)

        };

        // MemFree alone counts recoverable filesystem cache as in use.
        Capacity::new(bytes("MemTotal:")?, bytes("MemAvailable:")?)
    }

    fn disk(root: &Path) -> Option<Capacity> {
        let volume = rustix::fs::statvfs(root).ok()?;

        // f_bavail excludes blocks reserved for the administrator.
        Capacity::new(
            volume.f_blocks.checked_mul(volume.f_frsize)?,
            volume.f_bavail.checked_mul(volume.f_frsize)?,
        )
    }

    pub(super) fn sample(root: &Path) -> Sample {
        static SYSTEM: OnceLock<&str> = OnceLock::new();

        let system = SYSTEM.get_or_init(|| {

            let kernel = fs::read_to_string("/proc/sys/kernel/osrelease")
                .unwrap_or_default()
                .to_ascii_lowercase();

            if kernel.contains("wsl2") {
                "WSL 2"
            } else if kernel.contains("microsoft") {
                "WSL"
            } else {
                "Linux"
            }

        });

        let stat = fs::read_to_string("/proc/stat").ok();

        Sample {
            system: Some(system),
            logical_cpus: stat.as_deref().and_then(|s| {

                // Per-CPU rows immediately follow the aggregate row.
                let count = s.lines().skip(1).take_while(|row| row.starts_with("cpu")).count();

                (count > 0).then_some(count)

            }),
            cpu: stat.as_deref().and_then(cpu),
            memory: fs::read_to_string("/proc/meminfo").ok().as_deref().and_then(memory),
            disk: disk(root),
        }
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        #[test]
        fn aggregate_cpu_excludes_guest_duplicates_and_counts_io_wait_as_idle() {
            let ticks = cpu("cpu  17 3 6 60 5 2 4 3 12 1\ncpu0 1 1 1 1 1 1 1 1").unwrap();

            assert_eq!((ticks.total, ticks.idle), (100, 65));

            assert!(cpu("cpu0 1 2 3 4 5 6 7 8").is_none());
            assert!(cpu("cpu 1 2 3").is_none());
            assert!(cpu("cpu 18446744073709551615 2 3 4 5 6 7 8").is_none());
        }

        #[test]
        fn memory_uses_available_and_only_known_units() {
            let m = memory("MemFree: 23 kB\nMemAvailable:  47 kB\nMemTotal: 64 kB").unwrap();

            assert_eq!((m.total, m.available), (65536, 48128));

            for bad in [
                "MemFree: 42 kB",
                "MemAvailable: 42 B",
                "MemAvailable: 99 kB",
                "MemAvailable: 18446744073709551615 kB",
            ] {
                assert!(memory(&format!("MemTotal: 64 kB\n{bad}")).is_none());
            }
        }
    }
}

#[cfg(windows)]
mod platform {
    use super::{Capacity, Sample, Ticks};
    use std::{os::windows::ffi::OsStrExt, path::Path};

    use windows::{
        Win32::{
            Foundation::FILETIME,
            Storage::FileSystem::GetDiskFreeSpaceExW,
            System::{
                SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX},
                Threading::{ALL_PROCESSOR_GROUPS, GetActiveProcessorCount, GetSystemTimes},
            },
        },
        core::PCWSTR,
    };

    fn cpu() -> Option<Ticks> {
        let (mut idle, mut kernel, mut user) = (FILETIME::default(), FILETIME::default(), FILETIME::default());

        // SAFETY: all three outputs are writable FILETIMEs, live for the call.
        unsafe { GetSystemTimes(Some(&mut idle), Some(&mut kernel), Some(&mut user)) }.ok()?;

        let ticks = |f: FILETIME| (u64::from(f.dwHighDateTime) << 32) | u64::from(f.dwLowDateTime);

        // Unlike Linux counters, the kernel value already includes idle.
        Some(Ticks {
            total: ticks(kernel).checked_add(ticks(user))?,
            idle: ticks(idle),
        })
    }

    fn memory() -> Option<Capacity> {
        let mut m = MEMORYSTATUSEX {
            dwLength: size_of::<MEMORYSTATUSEX>() as u32,
            ..Default::default()
        };

        // SAFETY: the sized output struct lives through the API call.
        unsafe { GlobalMemoryStatusEx(&mut m) }.ok()?;
        Capacity::new(m.ullTotalPhys, m.ullAvailPhys)
    }

    fn disk(root: &Path) -> Option<Capacity> {
        let path: Vec<u16> = root.as_os_str().encode_wide().chain([0]).collect();
        let (mut available, mut total) = (0, 0);

        // SAFETY: path is nul terminated and outputs are writable until return.
        unsafe { GetDiskFreeSpaceExW(PCWSTR(path.as_ptr()), Some(&mut available), Some(&mut total), None) }.ok()?;
        Capacity::new(total, available)
    }

    pub(super) fn sample(root: &Path) -> Sample {
        // SAFETY: this API takes a processor group selector and no pointers.
        let count = unsafe { GetActiveProcessorCount(ALL_PROCESSOR_GROUPS) } as usize;

        Sample {
            system: Some("Windows"),
            logical_cpus: (count > 0).then_some(count),
            // Above 64 threads GetSystemTimes covers only one processor group.
            cpu: if count > 64 { None } else { cpu() },
            memory: memory(),
            disk: disk(root),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cpu_deltas_reject_resets_and_inconsistent_intervals() {
        let start = Ticks { total: 100, idle: 30 };
        let busy = |total, idle| Ticks { total, idle }.busy_since(start);

        assert_eq!(busy(200, 95), Some(35.));
        assert_eq!(busy(200, 130), Some(0.));
        assert_eq!(busy(200, 30), Some(100.));

        for (total, idle) in [(100, 30), (50, 20), (101, 33), (200, 29)] {
            assert!(busy(total, idle).is_none());
        }
    }

    #[test]
    fn unequipping_and_timeout_drop_inflight_replies() {
        let mut watch = Watch::default();

        for stop in [true, false] {

            let (response, waiting) = mpsc::channel();

            watch.session.pending = Some(waiting);
            watch.session.requested = Some(Instant::now());
            watch.session.serial = 5;

            assert_eq!(watch.poll(Path::new(""))["serial"], 5);

            if stop {
                watch.stop();
            } else {
                watch.session.requested = Some(Instant::now() - Duration::from_secs(4));
            }

            assert_eq!(watch.poll(Path::new(""))["serial"], 0);

            assert!(response.send(Sample::default()).is_err());

        }
    }

    #[test]
    fn real_counters_are_rate_limited_and_rewearing_restarts_cpu() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        let mut watch = Watch::default();

        assert_eq!(watch.poll(Path::new(""))["serial"], 0);

        assert!(watch.sampler.is_none());

        let initial = watch.poll(root);

        assert_eq!(initial["serial"], 0);

        assert!(initial["cpu_percent"].is_null());

        let wait = |watch: &mut Watch, serial: u64| {

            let started = Instant::now();

            loop {

                let report = watch.poll(root);

                if report["serial"] == serial {
                    break report;
                }

                assert!(started.elapsed() < Duration::from_secs(4));

                thread::sleep(Duration::from_millis(10));

            }

        };

        let first = wait(&mut watch, 1);

        assert!(first["cpu_percent"].is_null());
        assert!(first["system"].is_string());
        assert!(first["logical_cpus"].as_u64().unwrap() > 0);

        // The Mac sampler reports the system and core count only.
        let reports_capacity = !cfg!(target_os = "macos");

        if !reports_capacity {
            assert_eq!(first["system"], "macOS");
        }

        for name in ["memory", "disk"] {

            let total = &first[format!("{name}_total_bytes")];
            let available = &first[format!("{name}_available_bytes")];

            if reports_capacity {

                let total = total.as_u64().unwrap();

                assert!(total > 0 && available.as_u64().unwrap() <= total);

            } else {
                assert!(total.is_null() && available.is_null());
            }

        }

        for _ in 0..10 {
            assert_eq!(watch.poll(root), first);
        }

        let next = wait(&mut watch, 2);

        if cfg!(target_os = "macos") || (cfg!(windows) && next["logical_cpus"].as_u64().unwrap() > 64) {
            assert!(next["cpu_percent"].is_null());
        } else {
            assert!((0.0..=100.).contains(&next["cpu_percent"].as_f64().unwrap()));
        }

        watch.stop();

        assert_eq!(watch.poll(root), initial);

        assert!(wait(&mut watch, 1)["cpu_percent"].is_null());

        let missing = platform::sample(&root.join("not-an-island"));

        assert!(missing.disk.is_none());

        assert_eq!(missing.memory.is_some(), reports_capacity);
    }
}
