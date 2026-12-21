use super::*;
#[test]
#[ignore = "Requires the pinned per-user runtime and FFmpeg. Uses a silent local test pattern."]
fn movie() {
    let d = tempfile::tempdir().unwrap();
    let sample = d.path().join("sunset.mp4");
    assert!(
        crate::jobs::hidden(&mut std::process::Command::new("ffmpeg"))
            .args([
                "-hide_banner",
                "-loglevel",
                "error",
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
    let meta = files::execute(
        &crate::jobs::Context::isolated(),
        d.path(),
        "import",
        &json!({"path":sample}),
    )
    .unwrap();
    let mut media = Media::default();
    media
        .command(d.path(), "play", meta["asset"].as_str().unwrap())
        .unwrap();
    let mut first = 0;
    let start = Instant::now();
    loop {
        thread::sleep(Duration::from_millis(30));
        let s = media.shared.snapshot(true);
        assert!(
            s["state"] != "error" && start.elapsed().as_secs() < 6,
            "{s}"
        );
        let checksum = media.take_frame(|buf| {
            assert_eq!(buf.len(), 1280 * 720 * 4);
            buf.iter().step_by(200).map(|&n| n as u64).sum::<u64>()
        });
        if checksum != 0 {
            if first == 0 {
                first = checksum
            } else if checksum != first {
                break;
            }
        }
    }
    media.command(d.path(), "pause", "yes").unwrap();
    media.command(d.path(), "seek", "4.25").unwrap();
    media.command(d.path(), "quality", "high").unwrap();
    thread::sleep(Duration::from_millis(480));
    let s = media.shared.snapshot(true);
    println!("After seek: {s}");
    assert_eq!(s["paused"], true);
    assert!((s["position"].as_f64().unwrap_or(0.) - 4.25).abs() < 0.11);
    assert_eq!(media.take_frame(|buf| buf.len()), 1920 * 1080 * 4);
    media.command(d.path(), "stop", "").unwrap();
    media.shutdown();
}

use crate::jobs::Context;
use std::fs;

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
    assert_eq!(
        media.command(dir, "check", &accepted).unwrap()["available"],
        true
    );
    for (cmd, arg) in [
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
        assert!(
            media.command(dir, cmd, arg).is_err(),
            "{cmd} must reject {arg}"
        )
    }
    assert!(media.handle.is_none());
    assert_eq!(
        clean_label("Slow \n  day\u{202e}\t at sea"),
        "Slow day at sea"
    );
    assert_eq!(clean_label(&"水".repeat(145)).chars().count(), 96);
    let wrong = local(dir, "list.txt", b"no");
    assert!(media.command(dir, "sidecar", &wrong).is_err());
    assert!(media.command(dir, "play", &wrong).is_err());
    let bad = local(dir, "not_subtitles.srt", b"1\ncue\nbut no times\n");
    assert!(Captions::open(dir, &bad).unwrap().validate().is_err());
    let good = local(
        dir,
        "Swell.vtt",
        b"WEBVTT\n\n00:01.000 --> 00:05.000\nHello\n",
    );
    assert!(Captions::open(dir, &good).unwrap().validate().is_ok());
}

#[test]
fn stale_generation_cannot_publish() {
    let shared = Shared::default();
    let a = shared.begin("loading");
    shared.update(a, |s| s.pixels = Some(vec![7; 4]));
    let b = shared.begin("loading");
    shared.update(a, |s| {
        s.message = json!({"state":"error"});
        s.pixels = Some(vec![3; 8])
    });
    assert!(shared.0.lock().unwrap().pixels.is_none());
    assert_eq!(shared.snapshot(true)["state"], "loading");
    shared.update(b, |s| s.warning = Some("No captions".into()));
    assert_eq!(shared.snapshot(false)["warning"], Value::Null);
    assert_eq!(shared.snapshot(true)["warning"], "No captions");
    assert_eq!(shared.snapshot(true)["warning"], Value::Null);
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

#[test]
#[ignore = "Requires the pinned per-user runtime and FFmpeg. Silent test pattern and silent synthetic audio tracks."]
fn tracks_and_resume() {
    let scratch = tempfile::tempdir().unwrap();
    let dir = scratch.path();
    let file = dir.join("Low tide.mkv");
    let cue = dir.join("text.srt");
    fs::write(
        &cue,
        "1\n00:00:00,100 --> 00:00:06,500\nLow tide at noon.\n",
    )
    .unwrap();
    let labels = dir.join("notes.ffmeta");
    fs::write(&labels,";FFMETADATA1\ntitle=Low tide\nartist=The Gulls\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=0\nEND=4000\ntitle=Dawn\n[CHAPTER]\nTIMEBASE=1/1000\nSTART=4000\nEND=8000\ntitle=Pier\n").unwrap();
    let mut cmd = std::process::Command::new("ffmpeg");
    crate::jobs::hidden(&mut cmd)
        .args([
            "-hide_banner",
            "-loglevel",
            "error",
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
        .arg(&file);
    assert!(cmd.status().unwrap().success());
    let film = local(dir, "Low tide.mkv", &fs::read(&file).unwrap());
    let extra = local(
        dir,
        "花.srt",
        "1\n00:00:00,100 --> 00:00:06,800\nAnother caption.\n".as_bytes(),
    );
    let mut media = Media::default();
    let load=json!({"asset":film,"volume":23,"paused":true,"resume":2.55,"quality":"low","speed":1.25,"audio":2}).to_string();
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
    assert_ne!(
        plain, embedded,
        "Selecting captions should change pixels on paused video"
    );
    media.command(dir, "audio", "1").unwrap();
    media.command(dir, "delay", "-0.5").unwrap();
    wait(&mut media, dir, "change audio", |s| {
        s["audio"] == 1 && s["delay"] == -0.5
    });
    media.command(dir, "sidecar", &extra).unwrap();
    let external = wait(&mut media, dir, "select external captions", |s| {
        s["sidecar"] == extra
    });
    assert_eq!(external["subtitle"], 2);
    assert!(
        media.command(dir, "tracks", "").unwrap()["tracks"]
            .as_array()
            .unwrap()
            .iter()
            .any(|row| row["id"] == 2 && row["kind"] == "sub" && row["asset"] == extra)
    );
    assert_ne!(
        embedded,
        still(&media, Some(embedded)),
        "Visible subtitles must change"
    );
    media.command(dir, "subtitle", "0").unwrap();
    wait(&mut media, dir, "hide captions", |s| s["subtitle"] == 0);
    media.command(dir, "sidecar", &extra).unwrap();
    wait(&mut media, dir, "reuse external captions", |s| {
        s["sidecar"] == extra
    });
    assert_eq!(
        media.command(dir, "tracks", "").unwrap()["tracks"]
            .as_array()
            .unwrap()
            .len(),
        4
    );
    let alternate = local(
        dir,
        "花.srt",
        "1\n00:00:00,100 --> 00:00:06,800\nAnother island.\n".as_bytes(),
    );
    media.command(dir, "sidecar", &alternate).unwrap();
    wait(
        &mut media,
        dir,
        "new caption file with duplicate name",
        |s| s["sidecar"] == alternate,
    );
    let choices = media.command(dir, "tracks", "").unwrap();
    assert_eq!(
        choices["tracks"]
            .as_array()
            .unwrap()
            .iter()
            .filter(|row| {
                row["title"] == "花.srt" && (row["asset"] == extra || row["asset"] == alternate)
            })
            .count(),
        2
    );
    media.command(dir, "subtitle", "993").unwrap();
    wait(&mut media, dir, "reject unknown track", |s| {
        s["warning"].is_string() && s["state"] == "ready"
    });
    media.command(dir, "loop", "yes").unwrap();
    media.command(dir, "seek", "7.6").unwrap();
    wait(&mut media, dir, "approach repeat", |s| {
        s["position"].as_f64().unwrap_or(0.) > 7.
    });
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
    let restored = wait(
        &mut media,
        dir,
        "restore selection after quick switches",
        |s| s["paused"] == true && s["sidecar"] == extra,
    );
    assert_eq!(restored["delay"], 0.25);
    assert_eq!(restored["audio"], 1);
    media.command(dir, "stop", "").unwrap();
    thread::sleep(Duration::from_millis(100));
    assert_eq!(media.command(dir, "status", "").unwrap()["state"], "idle");
    assert!(media.take_frame(|_| Some(())).is_none());
    media.shutdown();
}
