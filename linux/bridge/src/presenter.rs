//! Optional, local WSL development path. The ordinary Linux game never enters
//! this loop. A headless Godot session holds the same IslandBridge, file locks,
//! private Wayland displays and job workers as a native Linux session.
use super::IslandBridge;
use godot::{
    global::{bytes_to_var, var_to_bytes},
    prelude::*,
};
use rustix::event::{PollFd, PollFlags, Timespec, poll};
use std::{fs::File, io, os::fd::FromRawFd, thread, time::Instant};
#[allow(dead_code)]
#[path = "../../presenter/src/wire.rs"]
mod wire;
use wire::{Frame, SLOTS, read_message, write_message};

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "Bad Puffin presenter request")
}

fn dispatch(
    this: &mut Gd<IslandBridge>,
    portal: &mut Gd<RefCounted>,
    packet: &[u8],
    configured: &mut bool,
    waiting: &mut [Option<u64>; SLOTS],
) -> io::Result<PackedByteArray> {
    let values = bytes_to_var(&PackedByteArray::from(packet))
        .try_to::<VarArray>()
        .map_err(|_| invalid())?;
    let method = values
        .get(0)
        .ok_or_else(invalid)?
        .try_to::<GString>()
        .map_err(|_| invalid())?
        .to_string();
    if !wire::allowed(&method, *configured) {
        return Err(invalid());
    }
    let args = values
        .get(1)
        .ok_or_else(invalid)?
        .try_to::<VarArray>()
        .map_err(|_| invalid())?;
    if method == "desktop_command" {
        let action = args
            .get(1)
            .ok_or_else(invalid)?
            .try_to::<GString>()
            .map_err(|_| invalid())?
            .to_string();
        if matches!(action.as_str(), "release" | "bind" | "suspend" | "resume") {
            let slot = args
                .get(2)
                .ok_or_else(invalid)?
                .try_to::<i64>()
                .map_err(|_| invalid())?;
            if let Some(entry) = waiting.get_mut(slot as usize) {
                *entry = None;
            }
        } else if action == "shutdown" {
            waiting.fill(None);
        }
    }
    let result = if wire::inbox_method(&method) {
        portal.callv(method.as_str(), &args)
    } else {
        this.callv(method.as_str(), &args)
    };
    if method == "configure" {
        *configured = this.bind().lock.is_some();
    }
    Ok(var_to_bytes(&result))
}

fn frame(this: &mut Gd<IslandBridge>, slot: usize, epoch: u64) -> Option<Frame> {
    let start = Instant::now();
    let mut bridge = this.bind_mut();
    let commit = bridge.spatial_desktop.changed(slot as i64)?;
    Some(Frame {
        slot,
        epoch,
        width: commit.width as u32,
        height: commit.height as u32,
        sequence: commit.sequence,
        pixels: commit.rgba.to_vec(),
        micros: start.elapsed().as_micros() as u64,
    })
}

pub(super) fn run(mut this: Gd<IslandBridge>, mut portal: Gd<RefCounted>) -> io::Result<()> {
    if std::env::var("PUFFIN_SERVE").as_deref() != Ok("1")
        || ![3, 4, 5]
            .iter()
            .all(|fd| std::fs::metadata(format!("/proc/self/fd/{fd}")).is_ok())
    {
        return Err(io::Error::other("Use the WSL development launcher."));
    }
    // SAFETY: backend.sh reserves these three fds before starting this process.
    // Move the only owned handles here and keep them out of all app processes.
    let mut answers = unsafe { File::from_raw_fd(3) };
    let mut pixels = unsafe { File::from_raw_fd(4) };
    let mut input = unsafe { File::from_raw_fd(5) };
    for fd in [&answers, &pixels, &input] {
        rustix::io::fcntl_setfd(fd, rustix::io::FdFlags::CLOEXEC)?;
    }
    // Poll the command fd directly. A buffered stdin could swallow the
    // next complete packet while the kernel fd no longer reports readable.
    thread::scope(|scope| {
        let (outbox, frames) = wire::frame_queue();
        let writer = thread::Builder::new()
            .name("Presenter pixels".into())
            .spawn_scoped(scope, move || {
                for frame in frames {
                    if frame.write(&mut pixels).is_err() {
                        break;
                    }
                }
            })?;
        let mut configured = false;
        let mut waiting = [None; SLOTS];
        let interval = Timespec {
            tv_sec: 0,
            tv_nsec: 2_000_000,
        };
        loop {
            let timeout = waiting.iter().any(Option::is_some).then_some(&interval);
            let mut fds = [PollFd::new(&input, PollFlags::IN)];
            match poll(&mut fds, timeout) {
                Err(rustix::io::Errno::INTR) => continue,
                Err(error) => return Err(error.into()),
                Ok(0) => {}
                Ok(_) if !fds[0].revents().contains(PollFlags::IN) => break,
                Ok(_) => {
                    let data = read_message(&mut input)?;
                    if data.len() == 10 && data[0] == 0 && configured {
                        let slot = data[1] as usize;
                        *waiting.get_mut(slot).ok_or_else(invalid)? =
                            Some(u64::from_le_bytes(data[2..].try_into().unwrap()));
                    } else {
                        let result =
                            dispatch(&mut this, &mut portal, &data, &mut configured, &mut waiting)?;
                        write_message(&mut answers, result.as_slice())?;
                    }
                }
            }
            for (slot, want) in waiting.iter_mut().enumerate() {
                if let Some(epoch) = *want
                    && let Some(frame) = frame(&mut this, slot, epoch)
                {
                    outbox.submit(frame)?;
                    *want = None;
                }
            }
            if writer.is_finished() {
                return Err(io::Error::other("Lost WSL frame pipe"));
            }
        }
        Ok(())
    })
}
