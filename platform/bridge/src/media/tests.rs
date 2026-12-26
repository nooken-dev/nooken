use super::{
    Media, Request,
    asset::{Captions, clean_label},
    command::{Adjustment, Quality},
    metadata::{TrackKind, TrackSelection},
    publication::{PlaybackStatus, Shared},
};

use crate::{files, jobs::Context};
use serde_json::{Value, json};

use std::{
    fs,
    path::Path,
    process::Command,
    thread,
    time::{Duration, Instant},
};

/// Keep the encoder from interpreting the test runner's stdin as keyboard input.
fn encoder() -> Command {
    let mut command = Command::new("ffmpeg");

    crate::jobs::hidden(&mut command).args(["-nostdin", "-hide_banner", "-loglevel", "error"]);

    command
}

#[test]
#[ignore = "Requires the pinned per-user runtime and FFmpeg. Uses a silent local test pattern."]
fn movie() {
    let scratch = tempfile::tempdir().unwrap();
    let root = scratch.path();
    let sample = root.join("sunset.mp4");

    assert!(
        encoder()
            .args([
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=320x180:rate=20",
                "-t",
                "8",
                "-pix_fmt",
                "yuv420p",
                "-vcodec",
                "libx264"
            ])
            .arg(&sample)
            .status()
            .unwrap()
            .success()
    );

    let metadata = files::execute(&Context::isolated(), root, "import", &json!({"path": sample})).unwrap();
    let mut media = Media::default();

    media.command(root, "play", metadata["asset"].as_str().unwrap()).unwrap();

    let mut first_checksum = 0;
    let start = Instant::now();

    loop {

        thread::sleep(Duration::from_millis(30));

        let status = media.shared.snapshot(true);

        assert!(status["state"] != "error" && start.elapsed().as_secs() < 6, "{status}");

        let checksum = media.take_frame(|pixels| {

            assert_eq!(pixels.len(), 1280 * 720 * 4);

            pixels.iter().step_by(200).copied().map(u64::from).sum::<u64>()

        });

        if checksum != 0 {
            if first_checksum == 0 {
                first_checksum = checksum;
            } else if checksum != first_checksum {
                break;
            }
        }

    }

    media.command(root, "pause", "yes").unwrap();
    media.command(root, "seek", "4.25").unwrap();
    media.command(root, "quality", "high").unwrap();
    thread::sleep(Duration::from_millis(480));

    let status = media.shared.snapshot(true);

    println!("After seek: {status}");

    assert_eq!(status["paused"], true);

    assert!((status["position"].as_f64().unwrap_or(0.) - 4.25).abs() < 0.11);

    assert_eq!(media.take_frame(<[u8]>::len), 1920 * 1080 * 4);

    media.command(root, "stop", "").unwrap();
    media.shutdown();
}

fn local(dir: &Path, name: &str, data: &[u8]) -> String {
    files::bring(&Context::isolated(), dir, name, data, data.len() as u64).unwrap()["asset"]
        .as_str()
        .unwrap()
        .to_owned()
}

#[test]
fn input_and_metadata_limits() {
    let scratch = tempfile::tempdir().unwrap();
    let dir = scratch.path();
    let mut media = Media::default();
    let accepted = local(dir, "Good.mp4", b"preflight checks the asset type");

    assert_eq!(media.command(dir, "check", &accepted).unwrap()["available"], true);

    for (command, parameter) in [
        ("check", "../movie.mp4"),
        ("play", "https://example.invalid/test.mp4"),
        ("play", "../movie.mp4"),
        ("open", r#"{"asset":"../a.ogg"}"#),
        ("sidecar", "C:/untitled.srt"),
        ("speed", "inf"),
        ("volume", "naN"),
        ("seek", "-inf"),
        ("delay", "ten"),
        ("subtitle", "1.2"),
        ("audio", "-2"),
        ("run", "abc"),
    ] {
        assert!(media.command(dir, command, parameter).is_err(), "{command} must reject {parameter}");
    }

    assert!(media.worker.is_none());

    assert_eq!(clean_label("Slow \n  day\u{202e}\t at sea"), "Slow day at sea");
    assert_eq!(clean_label(&"水".repeat(145)).chars().count(), 96);

    let wrong = local(dir, "list.txt", b"no");

    assert!(media.command(dir, "sidecar", &wrong).is_err());
    assert!(media.command(dir, "play", &wrong).is_err());

    let bad = local(dir, "not_subtitles.srt", b"1\ncue\nbut no times\n");

    assert!(Captions::open(dir, &bad).unwrap().validate().is_err());

    let good = local(dir, "Swell.vtt", b"WEBVTT\n\n00:01.000 --> 00:05.000\nHello\n");

    assert!(Captions::open(dir, &good).unwrap().validate().is_ok());
}

#[test]
fn command_rejects_unknown_operations_and_invalid_parameters() {
    let directory = tempfile::tempdir().unwrap();
    let mut media = Media::default();

    for (command, parameter, error) in [
        ("PLAY", "movie", "Unknown playback command."),
        ("open", "{broken", "Check the playback settings."),
        ("open", r#"{"quality":42}"#, "Check the playback settings."),
        ("speed", "NaN", "Invalid playback value."),
        ("audio", "-1", "Choose a track in this recording."),
    ] {
        assert_eq!(
            media.command(directory.path(), command, parameter),
            Err(error.into()),
            "{command} {parameter}"
        );
    }
}

#[test]
fn request_preserves_legacy_quality_and_boolean_fallbacks() {
    for (parameter, expected) in [
        ("low", Quality::Low),
        ("high", Quality::High),
        ("normal", Quality::Normal),
        ("legacy", Quality::Normal),
    ] {

        assert!(matches!(Request::parse("quality", parameter), Ok(Request::Adjust(Adjustment::Quality(quality))) if quality == expected));

        let settings = json!({"quality": parameter}).to_string();

        assert!(matches!(Request::parse("open", &settings), Ok(Request::Open(options)) if options.quality == expected));

    }

    for (parameter, expected) in [("yes", true), ("no", false), ("true", false), ("", false)] {
        assert!(matches!(Request::parse("pause", parameter), Ok(Request::Adjust(Adjustment::Pause(enabled))) if enabled == expected));
    }
}

#[test]
fn request_distinguishes_default_and_explicit_track_selection() {
    assert!(matches!(
        Request::parse("subtitle", "0"),
        Ok(Request::Adjust(Adjustment::SelectTrack {
            kind: TrackKind::Subtitle,
            selection: TrackSelection::SourceDefault
        }))
    ));

    assert!(matches!(
        Request::parse("audio", "42"),
        Ok(Request::Adjust(Adjustment::SelectTrack { kind: TrackKind::Audio, selection: TrackSelection::Explicit(identifier) }))
            if identifier.get() == 42
    ));
}

#[test]
fn commands_retain_the_idle_wire_responses() {
    let mut media = Media::default();
    let root = Path::new("unused-without-a-recording");

    assert_eq!(media.command(root, "tracks", "").unwrap(), Value::Null);

    for command in ["status", "stop", "shutdown"] {
        assert_eq!(media.command(root, command, "").unwrap(), json!({"state":"idle"}));
    }

    assert_eq!(media.command(root, "volume", "150").unwrap(), json!({"state":"idle"}));
}

#[test]
fn stale_generation_cannot_publish() {
    let shared = Shared::default();
    let previous = shared.begin(PlaybackStatus::Loading);

    shared.update(previous, |publication| publication.pixels = Some(vec![7; 4]));

    let current = shared.begin(PlaybackStatus::Loading);

    shared.update(previous, |publication| {

        publication.status = PlaybackStatus::Error {
            error: "Playback error".into(),
        };

        publication.pixels = Some(vec![3; 8]);

    });

    assert!(shared.lock().pixels.is_none());

    assert_eq!(shared.snapshot(true)["state"], "loading");

    shared.update(current, |publication| publication.warning = Some("No captions".into()));

    assert_eq!(shared.snapshot(false)["warning"], Value::Null);
    assert_eq!(shared.snapshot(true)["warning"], "No captions");
    assert_eq!(shared.snapshot(true)["warning"], Value::Null);
}

#[test]
fn worker_failure_keeps_a_stopped_generation_idle() {
    let shared = Shared::default();

    shared.begin(PlaybackStatus::Loading);
    shared.begin(PlaybackStatus::Idle);
    shared.fail_worker("The decoder closed".into());

    assert_eq!(shared.snapshot(true), json!({"state":"idle"}));
}

fn wait(media: &mut Media, dir: &Path, label: &str, ready: impl Fn(&Value) -> bool) -> Value {
    let until = Instant::now() + Duration::from_secs(6);

    loop {

        let status = media.command(dir, "status", "").unwrap();

        if ready(&status) {
            return status;
        }

        assert!(
            status.get("warning").is_none() && status["state"] != "error" && Instant::now() < until,
            "{label} failed: {status}"
        );

        thread::sleep(Duration::from_millis(17));

    }
}

fn still(media: &Media, different_from: Option<blake3::Hash>) -> blake3::Hash {
    let until = Instant::now() + Duration::from_secs(4);
    let mut last = None;

    loop {

        if let Some(frame) = media.take_frame(|pixels| Some(blake3::hash(pixels))) {
            last = Some((Instant::now(), frame));
        }

        // A fresh process may need to initialize its font cache on selection.
        if let Some((stamp, hash)) = last
            && Some(hash) != different_from
            && stamp.elapsed() > Duration::from_millis(130)
        {
            return hash;
        }

        assert!(
            Instant::now() < until,
            "No updated still frame available for {:?}",
            media.shared.snapshot(false)
        );

        thread::sleep(Duration::from_millis(20));

    }
}

/// Create and import a synthetic recording with two audio tracks, subtitles and two chapters.
fn recording_with_tracks(dir: &Path) -> String {
    let recording_path = dir.join("Low tide.mkv");
    let cue = dir.join("text.srt");

    fs::write(&cue, "1\n00:00:00,100 --> 00:00:06,500\nLow tide at noon.\n").unwrap();

    let labels = dir.join("notes.ffmeta");

    fs::write(&labels,";FFMETADATA1\ntitle=Low tide\nartist=The Gulls\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=4000\ntitle=Dawn\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=4000\nEND=8000\ntitle=Pier\n").unwrap();

    let mut ffmpeg_command = encoder();

    ffmpeg_command
        .args([
            "-f",
            "lavfi",
            "-i",
            "color=c=navy:s=480x270:r=20",
            "-f",
            "lavfi",
            "-i",
            "anullsrc=channel_layout=stereo:sample_rate=44100",
            "-i",
        ])
        .arg(&cue)
        .args(["-f", "ffmetadata", "-i"])
        .arg(&labels)
        .args([
            "-map",
            "0:v",
            "-map",
            "1:a",
            "-map",
            "1:a",
            "-map",
            "2:s",
            "-map_metadata",
            "3",
            "-map_chapters",
            "3",
            "-metadata:s:a:0",
            "title=Original",
            "-metadata:s:a:0",
            "language=eng",
            "-metadata:s:a:1",
            "title=Description",
            "-metadata:s:a:1",
            "language=jpn",
            "-metadata:s:s:0",
            "language=eng",
            "-t",
            "8",
            "-c:v",
            "libx264",
            "-c:a",
            "aac",
            "-c:s",
            "srt",
            "-pix_fmt",
            "yuv420p",
        ])
        .arg(&recording_path);

    assert!(ffmpeg_command.status().unwrap().success());

    local(dir, "Low tide.mkv", &fs::read(recording_path).unwrap())
}

#[test]
#[ignore = "Requires the pinned per-user runtime and FFmpeg. Silent test pattern and silent synthetic audio tracks."]
fn tracks_and_resume() {
    let scratch = tempfile::tempdir().unwrap();
    let dir = scratch.path();
    let film = recording_with_tracks(dir);
    let extra = local(dir, "花.srt", "1\n00:00:00,100 --> 00:00:06,800\nAnother caption.\n".as_bytes());
    let mut media = Media::default();
    let load = json!({"asset":film,"volume":23,"paused":true,"resume":2.55,"quality":"low","speed":1.25,"audio":2}).to_string();

    media.command(dir, "open", &load).unwrap();

    let result = wait(&mut media, dir, "resume", |s| {
        s["paused"] == true && s["seeking"] == false && s["position"].as_f64().unwrap_or(0.) > 2.49
    });

    assert_eq!(result["volume"], 23.);
    assert_eq!(result["speed"], 1.25);
    assert_eq!(result["audio"], 2);
    assert_eq!(result["subtitle"], 0);

    let details = media.command(dir, "tracks", "").unwrap();

    println!("track info {details}");

    assert_eq!(details["tracks"].as_array().unwrap().len(), 3);
    assert_eq!(details["artist"], "The Gulls");
    assert_eq!(details["chapters"][1]["title"], "Pier");
    assert_eq!(details["chapters"][1]["time"], 4.);

    let plain = still(&media, None);

    media.command(dir, "subtitle", "1").unwrap();
    wait(&mut media, dir, "embedded captions", |s| s["subtitle"] == 1);

    let embedded = still(&media, Some(plain));

    assert_ne!(plain, embedded, "Selecting captions should change pixels on paused video");

    media.command(dir, "audio", "1").unwrap();
    media.command(dir, "delay", "-0.5").unwrap();
    wait(&mut media, dir, "change audio", |s| s["audio"] == 1 && s["delay"] == -0.5);
    media.command(dir, "sidecar", &extra).unwrap();

    let external = wait(&mut media, dir, "select external captions", |s| s["sidecar"] == extra);

    assert_eq!(external["subtitle"], 2);

    assert!(
        media.command(dir, "tracks", "").unwrap()["tracks"]
            .as_array()
            .unwrap()
            .iter()
            .any(|row| row["id"] == 2 && row["kind"] == "sub" && row["asset"] == extra)
    );

    assert_ne!(embedded, still(&media, Some(embedded)), "Visible subtitles must change");

    media.command(dir, "subtitle", "0").unwrap();
    wait(&mut media, dir, "hide captions", |s| s["subtitle"] == 0);
    media.command(dir, "sidecar", &extra).unwrap();
    wait(&mut media, dir, "reuse external captions", |s| s["sidecar"] == extra);

    assert_eq!(media.command(dir, "tracks", "").unwrap()["tracks"].as_array().unwrap().len(), 4);

    let alternate = local(dir, "花.srt", "1\n00:00:00,100 --> 00:00:06,800\nAnother island.\n".as_bytes());

    media.command(dir, "sidecar", &alternate).unwrap();

    wait(&mut media, dir, "new caption file with duplicate name", |s| {
        s["sidecar"] == alternate
    });

    let choices = media.command(dir, "tracks", "").unwrap();

    assert_eq!(
        choices["tracks"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|row| { row["title"] == "花.srt" && (row["asset"] == extra || row["asset"] == alternate) })
            .count(),
        2
    );

    media.command(dir, "subtitle", "993").unwrap();

    wait(&mut media, dir, "reject unknown track", |s| {
        s["warning"].is_string() && s["state"] == "ready"
    });

    media.command(dir, "loop", "yes").unwrap();
    media.command(dir, "seek", "7.6").unwrap();
    wait(&mut media, dir, "approach repeat", |s| s["position"].as_f64().unwrap_or(0.) > 7.);
    media.command(dir, "pause", "no").unwrap();

    wait(&mut media, dir, "repeat", |s| {
        s["paused"] == false && s["position"].as_f64().unwrap_or(8.) < 1.
    });

    media.command(dir, "loop", "no").unwrap();
    media.command(dir, "seek", "7.65").unwrap();
    wait(&mut media, dir, "EOF", |s| s["ended"] == true);

    let broken = local(dir, "broken.mp4", b"broken movie");

    media.command(dir, "play", &broken).unwrap();
    wait(&mut media, dir, "broken video", |s| s["state"] == "error");

    for _ in 0..12 {

        media.command(dir, "open", &load).unwrap();
        media.command(dir, "stop", "").unwrap();
        media.command(dir, "play", &broken).unwrap();

        assert!(media.take_frame(|_| Some(())).is_none());

    }

    media
        .command(
            dir,
            "open",
            &json!({"asset":film,"paused":true,"sidecar":extra,"delay":0.25}).to_string(),
        )
        .unwrap();

    let restored = wait(&mut media, dir, "restore selection after quick switches", |s| {
        s["paused"] == true && s["sidecar"] == extra
    });

    assert_eq!(restored["delay"], 0.25);
    assert_eq!(restored["audio"], 1);

    media.command(dir, "stop", "").unwrap();
    thread::sleep(Duration::from_millis(100));

    assert_eq!(media.command(dir, "status", "").unwrap()["state"], "idle");

    assert!(media.take_frame(|_| Some(())).is_none());

    media.shutdown();
}
