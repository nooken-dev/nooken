//! Run the local Tailscale CLI without starting a process in the render loop.
use crate::jobs::Context;
use rustix::fs::{OFlags, fcntl_setfl};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    io::{ErrorKind, Read},
    path::Path,
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

const MAX_OUTPUT: usize = 8 * 1024 * 1024;
const START_FAILED: &str = "Couldn’t start the Tailscale CLI.";
const READ_FAILED: &str = "Couldn’t read the Tailscale CLI response.";
const TOO_LARGE: &str = "The Tailscale response was too large.";
const TIMED_OUT: &str = "The Tailscale CLI took too long to respond.";
const CANCELED: &str = "The Tailscale command was canceled.";

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Request<'a> {
    path: &'a str,
    args: Vec<&'a str>,
    timeout_ms: u64,
}

pub(crate) fn run(ctx: &Context, args: &Value) -> Result<Value, String> {
    let request = Request::deserialize(args).map_err(|_| START_FAILED)?;
    let path = Path::new(request.path);
    if !path.is_absolute() || path.file_name().and_then(|part| part.to_str()) != Some("tailscale") {
        return Err(START_FAILED.into());
    }
    if ctx.cancelled() {
        return Err(CANCELED.into());
    }
    let mut child = Command::new(path)
        .args(request.args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|_| START_FAILED)?;
    let result = (|| -> Result<Value, &str> {
        let start = Instant::now();
        let timeout = Duration::from_millis(request.timeout_ms);
        let mut stdout = child.stdout.take().ok_or(READ_FAILED)?;
        let mut stderr = child.stderr.take().ok_or(READ_FAILED)?;
        fcntl_setfl(&stdout, OFlags::NONBLOCK).map_err(|_| READ_FAILED)?;
        fcntl_setfl(&stderr, OFlags::NONBLOCK).map_err(|_| READ_FAILED)?;
        let mut out = Vec::new();
        let mut err = Vec::new();
        loop {
            if ctx.cancelled() {
                return Err(CANCELED);
            }
            // Check before reading so a completed child's final bytes are drained.
            let status = child.try_wait().map_err(|_| READ_FAILED)?;
            let read_out = read_pipe(&mut stdout, &mut out, err.len())?;
            let read_err = read_pipe(&mut stderr, &mut err, out.len())?;
            if !read_out
                && !read_err
                && let Some(status) = status
            {
                return Ok(json!({
                    "code": status.code().unwrap_or(-1),
                    "out": String::from_utf8_lossy(&out),
                    "err": String::from_utf8_lossy(&err),
                }));
            }
            if status.is_none() && !timeout.is_zero() && start.elapsed() >= timeout {
                return Err(TIMED_OUT);
            }
            if !read_out && !read_err {
                thread::sleep(Duration::from_millis(12));
            }
        }
    })();
    if result.is_err() {
        let _ = child.kill();
        let _ = child.wait();
    }
    result.map_err(str::to_owned)
}

fn read_pipe(
    pipe: &mut impl Read,
    output: &mut Vec<u8>,
    other: usize,
) -> Result<bool, &'static str> {
    let mut chunk = [0; 8192];
    match pipe.read(&mut chunk) {
        Ok(0) => Ok(false),
        Ok(n) if output.len() + other + n <= MAX_OUTPUT => {
            output.extend_from_slice(&chunk[..n]);
            Ok(true)
        }
        Ok(_) => Err(TOO_LARGE),
        Err(error) if error.kind() == ErrorKind::WouldBlock => Ok(false),
        Err(error) if error.kind() == ErrorKind::Interrupted => Ok(true),
        Err(_) => Err(READ_FAILED),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::jobs::Jobs;
    use std::{fs, os::unix::fs::PermissionsExt};

    fn fixture(script: &str) -> tempfile::TempDir {
        let temp = tempfile::tempdir().unwrap();
        let path = temp.path().join("tailscale");
        fs::write(&path, format!("#!/bin/sh\n{script}\n")).unwrap();
        fs::set_permissions(path, fs::Permissions::from_mode(0o700)).unwrap();
        temp
    }

    #[test]
    fn preserves_arguments_streams_and_nonzero_exit_status() {
        let temp = fixture("printf '%s' \"$1\"; printf '%s' \"$2\" >&2; exit 7");
        let path = temp.path().join("tailscale");
        let out = "notes & maps '$HOME'.txt";
        let err = "Local operator permission required.";
        let args = json!({"path": path, "args": [out, err], "timeout_ms": 9000});
        assert_eq!(
            run(&Context::isolated(), &args).unwrap(),
            json!({"code": 7, "out": out, "err": err})
        );
    }

    #[test]
    fn enforces_time_limit_and_combined_output_limit() {
        let sleeping = fixture("exec /bin/sleep 5");
        let args = json!({"path": sleeping.path().join("tailscale"), "args": [], "timeout_ms": 40});
        let start = Instant::now();
        assert_eq!(run(&Context::isolated(), &args).unwrap_err(), TIMED_OUT);
        assert!(start.elapsed() < Duration::from_secs(3));

        let noisy = fixture("head -c 4194304 /dev/zero; exec head -c 4194305 /dev/zero >&2");
        let args = json!({"path": noisy.path().join("tailscale"), "args": [], "timeout_ms": 0});
        assert_eq!(run(&Context::isolated(), &args).unwrap_err(), TOO_LARGE);
    }

    #[test]
    fn cancel_reaps_an_unlimited_transfer() {
        let temp = fixture("printf '%s' \"$$\" > \"$1\"; exec /bin/sleep 30");
        let marker = temp.path().join("started");
        let args =
            json!({"path": temp.path().join("tailscale"), "args": [marker], "timeout_ms": 0});
        let mut jobs = Jobs::default();
        let job = jobs
            .start(temp.path(), "tailscale_cli".into(), args)
            .unwrap();
        let start = Instant::now();
        let pid = loop {
            if let Ok(value) = fs::read_to_string(&marker)
                && let Ok(pid) = value.parse::<u32>()
            {
                break pid;
            }
            assert!(start.elapsed() < Duration::from_secs(3));
            thread::sleep(Duration::from_millis(12));
        };
        jobs.cancel(job["id"].as_u64().unwrap());
        let start = Instant::now();
        loop {
            if let Some(event) = jobs.poll().as_array().and_then(|events| events.first()) {
                assert_eq!(event["data"]["error"], CANCELED);
                assert!(!Path::new(&format!("/proc/{pid}")).exists());
                break;
            }
            assert!(start.elapsed() < Duration::from_secs(3));
            thread::sleep(Duration::from_millis(12));
        }
    }
}
