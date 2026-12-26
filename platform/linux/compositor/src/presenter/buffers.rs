//! Each host buffer refers to a sealed-size file created by the private compositor.
//! A strong reference prevents the producer from painting over a loan until release.

use std::{os::fd::AsFd, rc::Rc};

use rustix::fs::fstat;
use smithay::utils::Physical;
use wayland_client::{
    Connection, Dispatch, Proxy, QueueHandle, delegate_noop,
    globals::GlobalListContents,
    protocol::{wl_buffer, wl_registry, wl_shm, wl_shm_pool::WlShmPool},
};

use super::{Pixels, pacing::Pacing};

/// Two host loans plus slots for the front buffer and next local paint.
const CACHE_SIZE: usize = 4;
/// Never queue another image behind a host holding two releases.
const MAX_LOANS: usize = 2;

/// File identity survives descriptor duplication and reuse of a local descriptor number.
#[derive(PartialEq, Eq)]
struct Source {
    /// Device containing the private memory file.
    device: u64,
    /// Unique while the host holds its copy of the file descriptor.
    inode: u64,
}

impl Source {
    /// Check that the complete tightly packed image is accessible before sharing it.
    fn inspect(frame: &Pixels) -> Option<Self> {
        let stat = fstat(&frame.file).ok()?;
        (stat.st_size >= i64::from(frame.dimensions.length())).then_some(Self {
            device: stat.st_dev,
            inode: stat.st_ino,
        })
    }
}

/// A reusable Wayland proxy and, only while attached, the source allocation.
struct Buffer {
    /// Identifies the memory mapped into this proxy's retired pool.
    source: Source,
    /// XRGB matches the usual premultiplied texture over the black display.
    proxy: wl_buffer::WlBuffer,
    /// Prevents exclusive producer access until the compositor releases its copy.
    loan: Option<Rc<Pixels>>,
}

impl Drop for Buffer {
    fn drop(&mut self) {
        self.proxy.destroy();
    }
}

/// Dispatch state for the private queue. All callbacks run on the producer's thread.
pub(super) struct Events {
    /// Bounded proxy cache with no references to inactive frame allocations.
    buffers: Vec<Buffer>,
    /// Optional diagnostics requested by the pacing suite.
    pub(super) pacing: Option<Pacing>,
}

impl Events {
    /// Reserve space once. Steady-state presentation reuses existing proxies.
    pub(super) fn new(pacing: Option<Pacing>) -> Self {
        Self {
            buffers: Vec::with_capacity(CACHE_SIZE),
            pacing,
        }
    }

    /// The host may release loans in any order, including after retirement begins.
    pub(super) fn pending(&self) -> usize {
        self.buffers.iter().filter(|buffer| buffer.loan.is_some()).count()
    }

    /// Return true when both host slots are occupied.
    pub(super) fn busy(&self) -> bool {
        self.pending() >= MAX_LOANS
    }

    /// Discard old geometry after all the previous session's releases.
    pub(super) fn clear(&mut self) {
        self.buffers.clear();
    }

    /// Destroy owned proxies while the guest backend is still connected.
    pub(super) fn finish(&mut self) {
        self.clear();
        self.pacing = None;
    }

    /// Find a reusable proxy or build one directly against the producer's file without a copy.
    pub(super) fn borrow(&mut self, memory: &wl_shm::WlShm, queue: &QueueHandle<Self>, frame: Rc<Pixels>) -> Option<wl_buffer::WlBuffer> {
        let source = Source::inspect(&frame)?;
        if let Some(buffer) = self.buffers.iter_mut().find(|buffer| buffer.source == source) {
            if buffer.loan.is_some() {
                return None;
            }
            buffer.loan = Some(frame);
            return Some(buffer.proxy.clone());
        }
        if self.buffers.len() == CACHE_SIZE {
            let free = self.buffers.iter().position(|buffer| buffer.loan.is_none())?;
            self.buffers.swap_remove(free);
        }
        let size = frame.dimensions.size::<Physical>();
        let pool = memory.create_pool(frame.file.as_fd(), frame.dimensions.length(), queue, ());
        if !pool.is_alive() {
            return None;
        }
        let proxy = pool.create_buffer(0, size.w, size.h, frame.dimensions.stride(), wl_shm::Format::Xrgb8888, queue, ());
        pool.destroy();
        if !proxy.is_alive() {
            return None;
        }
        self.buffers.push(Buffer {
            source,
            proxy: proxy.clone(),
            loan: Some(frame),
        });
        Some(proxy)
    }
}

impl Dispatch<wl_buffer::WlBuffer, ()> for Events {
    fn event(events: &mut Self, proxy: &wl_buffer::WlBuffer, event: wl_buffer::Event, (): &(), _: &Connection, _: &QueueHandle<Self>) {
        if let wl_buffer::Event::Release = event
            && let Some(buffer) = events.buffers.iter_mut().find(|buffer| buffer.proxy == *proxy)
        {
            buffer.loan = None;
        }
    }
}

impl Dispatch<wl_registry::WlRegistry, GlobalListContents> for Events {
    fn event(
        _: &mut Self,
        _: &wl_registry::WlRegistry,
        _: wl_registry::Event,
        _: &GlobalListContents,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        // Binding uses the initial registry snapshot. Later global announcements do not replace our proxies.
    }
}

delegate_noop!(Events: ignore wl_shm::WlShm);
delegate_noop!(Events: ignore WlShmPool);
