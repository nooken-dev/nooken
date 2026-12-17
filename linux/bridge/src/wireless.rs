//! Linux radio jobs run on the existing native worker queue, never in the frame loop.
use std::io::{Read, Write};
use std::process::{Command, Stdio};
use std::time::{Duration, Instant};

#[path = "bluetooth.rs"]
pub(crate) mod bluetooth;
#[path = "wifi.rs"]
pub(crate) mod wifi;

/// Launch a system utility directly. Keep passwords off the command line
/// and discard output on private requests, even when a tool echoes stdin.
pub(crate) fn command(
    program: &str,
    args: &[&str],
    private_stdin: Option<&[u8]>,
    timeout: Duration,
) -> Result<String, String> {
    use rustix::fs::{OFlags, fcntl_setfl};
    const FAILED: &str = "The wireless service could not complete the request.";
    const LIMIT: usize = 1024 * 1024;
    // One short write always fits an empty Linux pipe.
    if !program.starts_with('/') || private_stdin.is_some_and(|s| s.len() > 4096) {
        return Err("Invalid wireless request.".into());
    }
    let mut child = Command::new(program)
        .args(args)
        .env("LC_ALL", "C.UTF-8")
        .env("NO_COLOR", "1")
        .stdin(if private_stdin.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(if private_stdin.is_some() {
            Stdio::null()
        } else {
            Stdio::piped()
        })
        .stderr(Stdio::null())
        .spawn()
        .map_err(|_| "The wireless utility could not start.")?;
    let result = (|| -> Result<String, String> {
        if let Some(input) = private_stdin {
            child
                .stdin
                .take()
                .ok_or(FAILED)?
                .write_all(input)
                .map_err(|_| FAILED)?;
        }
        let mut pipe = child.stdout.take();
        if let Some(out) = pipe.as_ref() {
            fcntl_setfl(out, OFlags::NONBLOCK).map_err(|_| FAILED)?;
        }
        let start = Instant::now();
        let mut bytes = Vec::new();
        let mut chunk = [0; 8192];
        loop {
            if start.elapsed() >= timeout {
                return Err("The wireless service timed out. Try again.".into());
            }
            if let Some(out) = &mut pipe {
                match out.read(&mut chunk) {
                    Ok(0) => pipe = None,
                    Ok(n) if bytes.len() + n <= LIMIT => {
                        bytes.extend_from_slice(&chunk[..n]);
                        continue;
                    }
                    Ok(_) => return Err("The wireless response was too large.".into()),
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                    Err(_) => return Err(FAILED.into()),
                }
            }
            if pipe.is_none()
                && let Some(status) = child.try_wait().map_err(|_| FAILED)?
            {
                if !status.success() {
                    return Err(FAILED.into());
                }
                return Ok(String::from_utf8_lossy(&bytes).into_owned());
            }
            std::thread::sleep(Duration::from_millis(12));
        }
    })();
    if result.is_err() {
        let _ = child.kill();
        let _ = child.wait();
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    const SECOND: Duration = Duration::from_secs(1);

    #[test]
    fn keeps_arguments_literal_and_withholds_private_output() {
        let label = "Jack's Wi-Fi : $(echo guess)";
        assert_eq!(
            command("/usr/bin/printf", &["%s", label], None, SECOND).unwrap(),
            label
        );
        assert_eq!(
            command("/usr/bin/cat", &[], Some(b"example\n"), SECOND).unwrap(),
            ""
        );
        assert!(command("printf", &["x"], None, SECOND).is_err());
    }

    #[test]
    fn bounds_output_and_process_lifetime() {
        assert!(command("/usr/bin/yes", &[], None, SECOND).is_err());
        let start = Instant::now();
        assert!(command("/usr/bin/sleep", &["5"], None, Duration::from_millis(40)).is_err());
        assert!(start.elapsed() < Duration::from_secs(2));
        assert!(command("/usr/bin/false", &[], None, SECOND).is_err());
    }
}
