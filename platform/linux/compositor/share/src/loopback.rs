//! Run with `cargo test --locked --features loopback` on a host with the `PipeWire` daemon.
//! The consumer connects through the one pre-opened socket, as a browser does after portal consent.

use std::{
    cell::RefCell,
    fs::{self, File},
    io::{BufRead, BufReader, Cursor, Write},
    os::{
        fd::OwnedFd,
        unix::{fs::FileExt, net::UnixStream},
    },
    path::Path,
    process::{Child, Command, Stdio},
    rc::Rc,
    thread,
    time::{Duration, Instant},
};

use pipewire::{
    context::ContextRc,
    main_loop::MainLoopRc,
    properties::properties,
    spa::{
        buffer::{DataType, meta::MetaHeader},
        param::{
            ParamType,
            format::{FormatProperties, MediaSubtype, MediaType},
            video::VideoFormat,
        },
        pod::{Pod, Property, Value, object, property, serialize::PodSerializer},
        sys,
        utils::{Direction, Fraction, Id, Rectangle, SpaTypes},
    },
    stream::{StreamFlags, StreamRc, StreamState},
};
use rustix::process::{Pid, Signal, kill_process};

/// Small odd dimensions catch assumptions about row alignment.
const SIZE: Rectangle = Rectangle { width: 37, height: 19 };
/// Byte length for a complete tightly packed image.
const BYTES: usize = (SIZE.width * SIZE.height * 4) as usize;
/// Bound startup, delivery and shutdown independently.
const DEADLINE: Duration = Duration::from_secs(5);

/// Reap both private child processes even when a protocol assertion fails.
struct Process(Child);

impl Process {
    /// Require a clean shutdown, independently of the test harness's own timeout.
    fn assert_success(mut self) {
        let start = Instant::now();
        while self.0.try_wait().unwrap().is_none() {
            assert!(start.elapsed() < DEADLINE, "producer did not release the grant");
            thread::sleep(Duration::from_millis(5));
        }
        assert!(self.0.wait().unwrap().success());
    }
}

impl Drop for Process {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

/// No desktop socket, session manager, or inherited configuration can participate in this test.
fn private(program: &str, root: &Path) -> Command {
    let mut command = Command::new(program);
    command.env_clear();
    for key in ["HOME", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "PIPEWIRE_RUNTIME_DIR"] {
        command.env(key, root);
    }
    command.env("PIPEWIRE_REMOTE", "pipewire-0");
    command
}

/// Use the portal's actual server configuration and reserve the browser's descriptor first.
fn start_server(root: &Path) -> (Process, OwnedFd) {
    let source = include_str!("../../../bridge/scripts/desktop/portal/screencast.py");
    let (_, configuration) = source.split_once("PIPEWIRE_CONFIG = \"\"\"").unwrap();
    let (configuration, _) = configuration.split_once("\"\"\"").unwrap();
    let path = root.join("private.conf");
    fs::write(&path, configuration).unwrap();
    let mut daemon = Process(private("/usr/bin/pipewire", root).arg("-c").arg(path).spawn().unwrap());
    let start = Instant::now();
    loop {
        if let Ok(remote) = UnixStream::connect(root.join("pipewire-0")) {
            return (daemon, remote.into());
        }
        assert!(
            start.elapsed() < DEADLINE && daemon.0.try_wait().unwrap().is_none(),
            "private server did not start"
        );
        thread::sleep(Duration::from_millis(5));
    }
}

/// The browser requests the exact RGBA mode approved by the user.
fn consumer_format() -> Vec<u8> {
    let format = object!(
        SpaTypes::ObjectParamFormat,
        ParamType::EnumFormat,
        property!(FormatProperties::MediaType, Id, MediaType::Video),
        property!(FormatProperties::MediaSubtype, Id, MediaSubtype::Raw),
        property!(FormatProperties::VideoFormat, Id, VideoFormat::RGBA),
        property!(FormatProperties::VideoSize, Rectangle, SIZE),
        property!(FormatProperties::VideoFramerate, Fraction, Fraction { num: 0, denom: 1 }),
    );
    PodSerializer::serialize(Cursor::new(Vec::new()), &Value::Object(format))
        .unwrap()
        .0
        .into_inner()
}

/// The producer and consumer must agree on shared header metadata.
fn consumer_header() -> Vec<u8> {
    let header = object!(
        SpaTypes::ObjectParamMeta,
        ParamType::Meta,
        Property::new(sys::SPA_PARAM_META_type, Value::Id(Id(sys::SPA_META_Header))),
        Property::new(
            sys::SPA_PARAM_META_size,
            Value::Int(i32::try_from(size_of::<sys::spa_meta_header>()).unwrap())
        ),
    );
    PodSerializer::serialize(Cursor::new(Vec::new()), &Value::Object(header))
        .unwrap()
        .0
        .into_inner()
}

/// Copy the entire image from the exported descriptor, independently of any local pointer.
#[derive(Debug)]
struct Sample {
    /// Sequence transferred through the SPA metadata header.
    sequence: u64,
    /// Presentation timestamp from the producer's monotonic clock.
    time: i64,
    /// Independent read through the imported file descriptor.
    pixels: Vec<u8>,
}

/// Return an error to the test thread instead of panicking through a native callback.
fn sample(stream: &pipewire::stream::Stream) -> Result<Option<Sample>, String> {
    let Some(mut buffer) = stream.dequeue_buffer() else {
        return Ok(None);
    };
    let header = buffer.find_meta::<MetaHeader>().ok_or("missing header")?.clone();
    let [plane] = buffer.datas_mut() else {
        return Err("expected one plane".into());
    };
    if plane.type_() != DataType::MemFd || plane.fd() < 0 {
        return Err("expected mappable shared memory".into());
    }
    let chunk = plane.chunk();
    if chunk.size() as usize != BYTES || chunk.stride() != (SIZE.width * 4).cast_signed() || chunk.offset() != 0 {
        return Err(format!("unexpected chunk {chunk:?}"));
    }
    let mut pixels = vec![0; BYTES];
    File::open(format!("/proc/self/fd/{}", plane.fd()))
        .and_then(|file| file.read_exact_at(&mut pixels, u64::from(plane.as_raw().mapoffset)))
        .map_err(|error| error.to_string())?;
    Ok(Some(Sample {
        sequence: header.seq(),
        time: header.pts(),
        pixels,
    }))
}

/// Receive one frame that arrived before connection and one after the first graph cycle.
fn consume(socket: OwnedFd, node: u32, mut input: UnixStream) -> Vec<Sample> {
    pipewire::init();
    let main_loop = MainLoopRc::new(None).unwrap();
    let context = ContextRc::new(&main_loop, None).unwrap();
    let core = context.connect_fd_rc(socket, None).unwrap();
    let properties = properties! { "media.type" => "Video", "media.category" => "Capture", "media.role" => "Screen" };
    let stream = StreamRc::new(core, "test-consumer", properties).unwrap();
    let samples = Rc::new(RefCell::new(Vec::new()));
    let received = samples.clone();
    let stop = main_loop.clone();
    let abort = main_loop.clone();
    let metadata = consumer_header();
    let rejected = main_loop.clone();
    let listener = stream
        .add_local_listener::<()>()
        .state_changed(move |_, (), _, next| {
            if let StreamState::Error(message) = next {
                eprintln!("consumer failed: {message}");
                abort.quit();
            }
        })
        .param_changed(move |stream, (), parameter_type, parameter| {
            if parameter_type == ParamType::Format.as_raw()
                && parameter.is_some()
                && let Some(header) = Pod::from_bytes(&metadata)
                && stream.update_params(&mut [header]).is_err()
            {
                rejected.quit();
            }
        })
        .process(move |stream, ()| {
            let Some(result) = sample(stream).transpose() else { return };
            let mut received = received.borrow_mut();
            received.push(result);
            if received.len() >= 2 || input.write_all(&[0x82; BYTES]).is_err() {
                stop.quit();
            }
        })
        .register()
        .unwrap();
    let deadline = main_loop.clone();
    let timer = main_loop.loop_().add_timer(move |_| deadline.quit());
    timer.update_timer(Some(DEADLINE), None).into_result().unwrap();
    let format = consumer_format();
    stream
        .connect(
            Direction::Input,
            Some(node),
            StreamFlags::MAP_BUFFERS,
            &mut [Pod::from_bytes(&format).unwrap()],
        )
        .unwrap();
    main_loop.run();
    stream.disconnect().unwrap();
    let frames = samples.take().into_iter().collect::<Result<_, _>>().unwrap();
    drop((timer, listener));
    frames
}

#[test]
fn reject_invalid_requests_before_trying_to_reach_a_server() {
    let root = tempfile::tempdir().unwrap();
    let helper = env!("CARGO_BIN_EXE_nooken-share");
    for arguments in [&["1"][..], &["1", "1", "1"], &["-1", "1"], &["large", "1"], &["8192", "2049"]] {
        let result = private(helper, root.path()).args(arguments).output().unwrap();
        assert_eq!(result.status.code(), Some(2));
        assert!(result.stdout.is_empty());
    }
    let invalid = Command::new(helper).env_clear().args(["1", "1"]).output().unwrap();
    assert_eq!(invalid.status.code(), Some(2));
    assert!(invalid.stdout.is_empty());
    let missing = private(helper, root.path()).args(["1", "1"]).output().unwrap();
    assert_eq!(missing.status.code(), Some(1));
    assert!(missing.stdout.is_empty());
}

/// Wait for a valid node ID with live input, as the portal does before returning a remote.
fn start_producer(root: &Path) -> (Process, UnixStream, u32) {
    let (input, frames) = UnixStream::pair().unwrap();
    input.set_write_timeout(Some(DEADLINE)).unwrap();
    let (reply, output) = UnixStream::pair().unwrap();
    reply.set_read_timeout(Some(DEADLINE)).unwrap();
    let producer = Process(
        private(env!("CARGO_BIN_EXE_nooken-share"), root)
            .args([SIZE.width.to_string(), SIZE.height.to_string()])
            .stdin(Stdio::from(OwnedFd::from(frames)))
            .stdout(Stdio::from(OwnedFd::from(output)))
            .spawn()
            .unwrap(),
    );
    let mut line = String::new();
    BufReader::new(reply).read_line(&mut line).unwrap();
    let node: u32 = line.trim().parse().unwrap();
    assert!(node > 0 && node < u32::MAX);
    (producer, input, node)
}

#[test]
fn termination_and_partial_input_closure_both_release_a_pending_grant() {
    let root = tempfile::Builder::new().prefix("nooked-cast-").tempdir_in("/tmp").unwrap();
    let (daemon, socket) = start_server(root.path());
    let (stopped, pending_input, _) = start_producer(root.path());
    kill_process(Pid::from_child(&stopped.0), Signal::TERM).unwrap();
    stopped.assert_success();
    let (closed, mut input, _) = start_producer(root.path());
    input.write_all(&[1; 11]).unwrap();
    drop(input);
    closed.assert_success();
    drop((pending_input, socket, daemon));
}

#[test]
fn two_complete_images_cross_the_private_remote_and_releasing_the_input_ends_the_grant() {
    let root = tempfile::Builder::new().prefix("nooked-cast-").tempdir_in("/tmp").unwrap();
    let (daemon, socket) = start_server(root.path());
    let (producer, mut input, node) = start_producer(root.path());
    fs::remove_file(root.path().join("pipewire-0")).unwrap();
    input.write_all(&[0x43; 11]).unwrap();
    input.write_all(&[0x43; BYTES - 11]).unwrap();
    let samples = consume(socket, node, input.try_clone().unwrap());
    assert_eq!(samples.len(), 2, "received {samples:?}");
    assert_eq!(samples[0].pixels, [0x43; BYTES]);
    assert_eq!(samples[1].pixels, [0x82; BYTES]);
    assert_eq!(samples[1].sequence, samples[0].sequence + 1);
    assert!(samples[0].time > 0 && samples[1].time >= samples[0].time);

    // Keep stdin open. Only the consumer port disappearing should stop the producer.
    producer.assert_success();
    drop((input, daemon));
}
