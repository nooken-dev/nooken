//! Explicitly started Windows terminal for one work corner. The game thread
//! only exchanges owned messages. The ConPTY, pipes and child belong to workers.
use portable_pty::{Child, CommandBuilder, PtySize, native_pty_system};
use std::{
    io::{Read, Write},
    os::windows::io::{FromRawHandle, OwnedHandle},
    path::{Path, PathBuf},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
        mpsc::{self, Receiver, SyncSender, TryRecvError},
    },
    thread::{self, JoinHandle},
    time::Duration,
};
use windows::Win32::{
    Foundation::HANDLE,
    System::JobObjects::{
        AssignProcessToJobObject, CreateJobObjectW, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JobObjectExtendedLimitInformation,
        SetInformationJobObject,
    },
};

fn error(e: impl std::fmt::Display) -> String {
    e.to_string()
}

pub enum Event {
    Started,
    Output(String),
    Failed(String),
    Ended,
}

const POLL: Duration = Duration::from_millis(20);

struct Worker {
    stop: Arc<AtomicBool>,
    input: SyncSender<String>,
    resize: SyncSender<PtySize>,
    events: Receiver<Event>,
    join: JoinHandle<()>,
}

#[derive(Default)]
pub struct Terminal {
    worker: Option<Worker>,
}

fn dimensions(cols: u64, rows: u64) -> Result<PtySize, String> {
    if !(2..=1000).contains(&cols) || !(1..=500).contains(&rows) {
        return Err("Choose a terminal size between 2×1 and 1000×500.".into());
    }
    Ok(PtySize {
        cols: cols as u16,
        rows: rows as u16,
        pixel_width: 0,
        pixel_height: 0,
    })
}

impl Terminal {
    pub fn running(&self) -> bool {
        self.worker.is_some()
    }

    pub fn start(&mut self, folder: &Path, cols: u64, rows: u64) -> Result<(), String> {
        if self.running() {
            return Err("This corner already has a shell.".into());
        }
        let size = dimensions(cols, rows)?;
        let folder = folder.to_owned();
        // The writer owns this single bounded queue. Never acknowledge a key
        // and then silently drop it into a second saturated queue.
        let (input, keys) = mpsc::sync_channel(128);
        let (resize, sizes) = mpsc::sync_channel(32);
        // Limit buffering if the game isn't polling, especially during a build.
        let (send, events) = mpsc::sync_channel(64);
        let stop = Arc::new(AtomicBool::new(false));
        let ending = stop.clone();
        let join = thread::Builder::new()
            .name("Puffin Bay terminal".into())
            .spawn(move || {
                if let Err(reason) = run(folder, size, keys, sizes, &send, ending) {
                    let _ = send.send(Event::Failed(reason));
                }
            })
            .map_err(error)?;
        self.worker = Some(Worker {
            stop,
            input,
            resize,
            events,
            join,
        });
        Ok(())
    }

    fn send<T>(&self, channel: impl Fn(&Worker) -> &SyncSender<T>, value: T) -> Result<(), String> {
        let worker = self.worker.as_ref().ok_or("Open the terminal first.")?;
        if worker.stop.load(Ordering::Acquire) {
            return Err("The shell is closing.".into());
        }
        channel(worker).try_send(value).map_err(|e| match e {
            mpsc::TrySendError::Full(_) => "The shell is busy. Please try again.".into(),
            mpsc::TrySendError::Disconnected(_) => "The shell has closed.".into(),
        })
    }

    pub fn input(&self, text: String) -> Result<(), String> {
        if text.len() > 1024 * 1024 {
            return Err("Paste less than 1 MiB into the terminal at once.".into());
        }
        self.send(|w| &w.input, text)
    }

    pub fn resize(&self, cols: u64, rows: u64) -> Result<(), String> {
        self.send(|w| &w.resize, dimensions(cols, rows)?)
    }

    pub fn terminate(&self) {
        if let Some(w) = &self.worker {
            w.stop.store(true, Ordering::Release);
        }
    }

    pub fn poll(&mut self) -> Vec<Event> {
        let mut messages = vec![];
        let Some(worker) = &self.worker else {
            return messages;
        };
        for _ in 0..16 {
            match worker.events.try_recv() {
                Ok(Event::Output(text)) => match messages.last_mut() {
                    Some(Event::Output(batch)) => batch.push_str(&text),
                    _ => messages.push(Event::Output(text)),
                },
                Ok(other) => messages.push(other),
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => {
                    if self
                        .worker
                        .take()
                        .is_some_and(|worker| worker.join.join().is_err())
                    {
                        messages.push(Event::Failed(
                            "Terminal worker stopped unexpectedly.".into(),
                        ));
                    }
                    messages.push(Event::Ended);
                    break;
                }
            }
        }
        messages
    }

    pub fn shutdown(&mut self) {
        if let Some(worker) = self.worker.take() {
            worker.stop.store(true, Ordering::Release);
            // Release the bounded queues before joining. A full output queue
            // must never hold the reader while ClosePseudoConsole is flushing.
            drop(worker.events);
            drop(worker.input);
            drop(worker.resize);
            let _ = worker.join.join();
        }
    }
}

impl Drop for Terminal {
    fn drop(&mut self) {
        self.shutdown();
    }
}

struct Shell {
    child: Box<dyn Child + Send + Sync>,
    job: Option<OwnedHandle>,
}

impl Shell {
    fn bind(&mut self) -> Result<(), String> {
        let raw = self
            .child
            .as_raw_handle()
            .ok_or("No shell process handle.")?;
        // SAFETY: this thread owns the child's live process handle. The new
        // job is unnamed, not inherited and kept alive through the PTY session.
        unsafe {
            let job = CreateJobObjectW(None, None).map_err(error)?;
            self.job = Some(OwnedHandle::from_raw_handle(job.0));
            let mut limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
            limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            SetInformationJobObject(
                job,
                JobObjectExtendedLimitInformation,
                std::ptr::from_ref(&limits).cast(),
                std::mem::size_of_val(&limits) as u32,
            )
            .map_err(error)?;
            AssignProcessToJobObject(job, HANDLE(raw)).map_err(error)?;
        }
        Ok(())
    }
}

impl Drop for Shell {
    fn drop(&mut self) {
        // Closing our private job also stops tools that outlived the shell.
        drop(self.job.take());
        if !matches!(self.child.try_wait(), Ok(Some(_))) {
            let _ = self.child.kill();
            let _ = self.child.wait();
        }
    }
}

fn shell_command(folder: &Path) -> Result<CommandBuilder, String> {
    let windows = std::env::var_os("SystemRoot")
        .map(PathBuf::from)
        .ok_or("The Windows system folder is missing.")?;
    let program = windows.join(r"System32\WindowsPowerShell\v1.0\powershell.exe");
    if !program.is_absolute() || !program.is_file() {
        return Err("Windows PowerShell is unavailable.".into());
    }
    if !folder.is_absolute() || !folder.is_dir() {
        return Err("Choose a project folder before opening the terminal.".into());
    }
    // Never accept a process, script, working directory or command line from
    // JavaScript. Only the explicitly opened shell receives keyboard input.
    let mut command = CommandBuilder::new(program);
    command.args(["-NoLogo", "-NoProfile"]);
    command.cwd(folder);
    command.env("TERM", "xterm-256color");
    command.env("COLORTERM", "truecolor");
    Ok(command)
}

fn run(
    folder: PathBuf,
    size: PtySize,
    keys: Receiver<String>,
    sizes: Receiver<PtySize>,
    events: &SyncSender<Event>,
    stop: Arc<AtomicBool>,
) -> Result<(), String> {
    if stop.load(Ordering::Acquire) {
        return Ok(());
    }
    let command = shell_command(&folder)?;
    let pair = native_pty_system().openpty(size).map_err(error)?;
    let read = pair.master.try_clone_reader().map_err(error)?;
    let mut write = pair.master.take_writer().map_err(error)?;
    let mut shell = Shell {
        child: pair.slave.spawn_command(command).map_err(error)?,
        job: None,
    };
    drop(pair.slave);
    shell.bind()?;
    // DSR requests can be the shell's very first output. Mark it ready before
    // forwarding bytes so xterm can return its initial cursor position.
    events.send(Event::Started).map_err(error)?;
    let stream = events.clone();
    let reader = thread::Builder::new()
        .name("Corner terminal output".into())
        .spawn(move || read_pipe(read, stream))
        .map_err(error)?;
    let closing = stop.clone();
    let writer = thread::Builder::new()
        .name("Corner terminal input".into())
        .spawn(move || {
            while !closing.load(Ordering::Acquire) {
                let text = match keys.recv_timeout(POLL) {
                    Ok(text) => text,
                    Err(mpsc::RecvTimeoutError::Timeout) => continue,
                    Err(mpsc::RecvTimeoutError::Disconnected) => break,
                };
                if write
                    .write_all(text.as_bytes())
                    .and_then(|_| write.flush())
                    .is_err()
                {
                    break;
                }
            }
        });
    let result = (|| {
        let writer = writer.as_ref().map_err(error)?;
        while !stop.load(Ordering::Acquire) && !reader.is_finished() && !writer.is_finished() {
            if shell.child.try_wait().map_err(error)?.is_some() {
                break;
            }
            match sizes.recv_timeout(POLL) {
                Ok(size) => {
                    // Rapid drag events only need the most recent dimensions.
                    let size = sizes.try_iter().last().unwrap_or(size);
                    pair.master.resize(size).map_err(error)?;
                }
                Err(mpsc::RecvTimeoutError::Timeout) => {}
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
            }
        }
        Ok(())
    })();
    stop.store(true, Ordering::Release);
    drop(shell);
    // Close the console while the output reader is still draining the pipe.
    drop(pair.master);
    if let Ok(writer) = writer {
        let _ = writer.join();
    }
    let _ = reader.join();
    result
}

fn read_pipe(mut source: impl Read, events: SyncSender<Event>) {
    let mut buf = [0u8; 8192];
    let mut pending = Vec::with_capacity(8196);
    loop {
        let n = match source.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => n,
            Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(_) => break,
        };
        pending.extend_from_slice(&buf[..n]);
        // Keep at most three bytes of a split code point for the next read.
        // Invalid bytes earlier in this chunk must not corrupt a valid suffix.
        let tail = pending.len().saturating_sub(3);
        let valid = (tail..pending.len())
            .find_map(|i| {
                let e = std::str::from_utf8(&pending[i..]).err()?;
                e.error_len().is_none().then_some(i + e.valid_up_to())
            })
            .unwrap_or(pending.len());
        if valid > 0 {
            let chunk = String::from_utf8_lossy(&pending[..valid]).into_owned();
            pending.drain(..valid);
            if events.send(Event::Output(chunk)).is_err() {
                let _ = std::io::copy(&mut source, &mut std::io::sink());
                return;
            }
        }
    }
    if !pending.is_empty() {
        let _ = events.send(Event::Output(
            String::from_utf8_lossy(&pending).into_owned(),
        ));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    struct Fragmented(Cursor<Vec<u8>>);
    impl Read for Fragmented {
        fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
            self.0.read(&mut buf[..1])
        }
    }

    #[test]
    fn preserves_split_multibyte_glyphs_and_terminal_controls() {
        let source = "\x1b[6nPuffin · 海岸 🌊\r\n\x1b[0m";
        let (send, receive) = mpsc::sync_channel(64);
        read_pipe(Fragmented(Cursor::new(source.as_bytes().to_vec())), send);
        let mut output = String::new();
        for event in receive {
            if let Event::Output(chunk) = event {
                output.push_str(&chunk);
            }
        }
        assert_eq!(output, source);
    }

    #[test]
    fn malformed_output_does_not_split_the_next_valid_character() {
        let (send, receive) = mpsc::sync_channel(4);
        let first = Cursor::new(vec![0xff, 0xf0, 0x9f]);
        let second = Cursor::new(vec![0x8c, 0x8a]);
        read_pipe(first.chain(second), send);
        let mut output = String::new();
        for event in receive {
            if let Event::Output(chunk) = event {
                output.push_str(&chunk);
            }
        }
        assert_eq!(output, "\u{fffd}🌊");
    }

    #[test]
    fn startup_is_a_fixed_interactive_shell_without_a_command() {
        let root = tempfile::tempdir().unwrap();
        let command = shell_command(root.path()).unwrap();
        assert_eq!(command.get_cwd().unwrap(), root.path().as_os_str());
        let argv = command.get_argv();
        assert_eq!(argv.len(), 3);
        assert!(Path::new(&argv[0]).is_absolute());
        assert!(Path::new(&argv[0]).ends_with("powershell.exe"));
        assert_eq!(argv[1], "-NoLogo");
        assert_eq!(argv[2], "-NoProfile");
        assert!(shell_command(Path::new("relative")).is_err());
    }

    #[test]
    fn input_and_resize_never_start_a_shell() {
        let mut terminal = Terminal::default();
        assert!(terminal.input("text".into()).is_err());
        assert!(terminal.input("x".repeat(1024 * 1024 + 1)).is_err());
        assert!(terminal.resize(100, 40).is_err());
        assert!(dimensions(1, 40).is_err());
        assert!(dimensions(90, u64::MAX).is_err());
        let size = dimensions(100, 40).unwrap();
        assert_eq!((size.cols, size.rows), (100, 40));
        terminal.terminate();
        assert!(!terminal.running());
        assert!(terminal.poll().is_empty());
    }

    // A simulated command loop exercises backpressure without opening a shell.
    #[test]
    fn closing_full_pipes_releases_all_workers() {
        let (input, recv) = mpsc::sync_channel(1);
        let (resize, sizes) = mpsc::sync_channel(1);
        let done = Arc::new(AtomicBool::new(false));
        let finished = done.clone();
        let (send, events) = mpsc::sync_channel(1);
        send.send(Event::Started).unwrap();
        let join = thread::spawn(move || {
            assert!(send.send(Event::Output("waiting".into())).is_err());
            assert!(recv.recv().is_err());
            assert!(sizes.recv().is_err());
            finished.store(true, Ordering::Release);
        });
        let mut terminal = Terminal {
            worker: Some(Worker {
                input,
                resize,
                events,
                stop: Arc::default(),
                join,
            }),
        };
        terminal.terminate();
        assert!(terminal.input("A".into()).is_err());
        terminal.shutdown();
        assert!(done.load(Ordering::Acquire));
        terminal.shutdown();
        assert!(!terminal.running());
    }

    #[test]
    fn preserves_start_output_end_order_and_reaps_disconnected_worker() {
        let (input, recv) = mpsc::sync_channel(1);
        let (resize, sizes) = mpsc::sync_channel(1);
        let (send, events) = mpsc::sync_channel(3);
        send.send(Event::Started).unwrap();
        send.send(Event::Output("abc".into())).unwrap();
        send.send(Event::Output("def".into())).unwrap();
        drop(send);
        let join = thread::spawn(|| {});
        let mut terminal = Terminal {
            worker: Some(Worker {
                input,
                resize,
                events,
                stop: Arc::default(),
                join,
            }),
        };
        terminal.input("a".into()).unwrap();
        assert!(terminal.input("b".into()).is_err());
        assert_eq!(recv.recv().unwrap(), "a");
        terminal.resize(81, 22).unwrap();
        let next = sizes.recv().unwrap();
        assert_eq!((next.cols, next.rows), (81, 22));
        assert!(
            matches!(terminal.poll().as_slice(),[Event::Started,Event::Output(s),Event::Ended] if s=="abcdef")
        );
        assert!(!terminal.running());
        assert!(terminal.poll().is_empty());
    }
}
