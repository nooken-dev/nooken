//! The portal writes an unframed RGBA byte stream. Only whole images become visible to `PipeWire`.

use std::{io, os::fd::AsFd};

use rustix::io::{Errno, read};

/// Validated dimensions keep stride, byte length and the SPA signed integer fields in range.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Dimensions {
    /// Pixels per scanline.
    width: u32,
    /// Number of scanlines.
    height: u32,
}

impl Dimensions {
    /// Match the portal's per-axis and total-pixel limits before multiplying.
    pub(super) fn new(width: u32, height: u32) -> Option<Self> {
        ((1..=8192).contains(&width) && (1..=8192).contains(&height) && width * height <= 16_777_216).then_some(Self { width, height })
    }

    /// The capture size advertised to the browser.
    pub(super) fn rectangle(self) -> pipewire::spa::utils::Rectangle {
        pipewire::spa::utils::Rectangle {
            width: self.width,
            height: self.height,
        }
    }

    /// RGBA rows have no padding.
    pub(super) fn stride(self) -> i32 {
        (self.width * 4).cast_signed()
    }

    /// One complete image's storage and transfer size.
    pub(super) fn bytes(self) -> u32 {
        self.width * self.height * 4
    }
}

/// A main-loop read never waits for the rest of a frame.
#[derive(Debug, PartialEq, Eq)]
pub(super) enum Progress {
    /// The sender closed the grant, possibly partway through an image.
    Closed,
    /// Keep the previous complete image until another read fills this one.
    Partial,
    /// A new complete image is ready for the stream driver.
    Complete,
}

/// Bounded double buffer. A slow consumer always sees the most recent complete frame.
pub(super) struct Frames {
    /// Only this allocation is modified by input.
    incoming: Vec<u8>,
    /// Front image, never exchanged until every pixel has arrived.
    latest: Vec<u8>,
    /// Bytes already received in the unfinished image.
    received: usize,
    /// Initially false so a consumer cannot receive an uninitialized image.
    ready: bool,
}

impl Frames {
    /// Allocate both images before the stream becomes visible on the private server.
    pub(super) fn new(dimensions: Dimensions) -> io::Result<Self> {
        let allocate = || -> io::Result<Vec<u8>> {
            let length = dimensions.bytes() as usize;
            let mut bytes = Vec::new();
            bytes.try_reserve_exact(length).map_err(io::Error::other)?;
            bytes.resize(length, 0);
            Ok(bytes)
        };
        Ok(Self {
            incoming: allocate()?,
            latest: allocate()?,
            received: 0,
            ready: false,
        })
    }

    /// Read directly from the descriptor so buffered stdin cannot hide bytes from the event loop.
    pub(super) fn receive(&mut self, input: &impl AsFd) -> io::Result<Progress> {
        match read(input, &mut self.incoming[self.received..]) {
            Ok(0) | Err(Errno::CONNRESET) => return Ok(Progress::Closed),
            Err(Errno::AGAIN | Errno::INTR) => return Ok(Progress::Partial),
            Err(error) => return Err(error.into()),
            Ok(bytes) => self.received += bytes,
        }
        if self.received < self.incoming.len() {
            return Ok(Progress::Partial);
        }
        std::mem::swap(&mut self.incoming, &mut self.latest);
        self.received = 0;
        self.ready = true;
        Ok(Progress::Complete)
    }

    /// The consumer can connect after several input frames, or before the first one.
    pub(super) fn latest(&self) -> Option<&[u8]> {
        self.ready.then_some(&self.latest)
    }
}

#[cfg(test)]
mod tests {
    use std::{io::Write, os::unix::net::UnixStream};

    use super::*;

    #[test]
    fn the_allocation_budget_is_validated_before_multiplication() {
        for (width, height) in [(0, 1), (1, 0), (8193, 1), (1, 8193), (8192, 2049), (u32::MAX, u32::MAX)] {
            assert_eq!(Dimensions::new(width, height), None);
        }
        assert_eq!(Dimensions::new(8192, 2048).unwrap().bytes(), 67_108_864);
        assert_eq!(Dimensions::new(1, 1).unwrap().stride(), 4);
    }

    #[test]
    fn a_partial_input_never_replaces_the_last_complete_frame() {
        let (mut sender, input) = UnixStream::pair().unwrap();
        input.set_nonblocking(true).unwrap();
        let mut frames = Frames::new(Dimensions::new(2, 1).unwrap()).unwrap();
        assert_eq!(frames.receive(&input).unwrap(), Progress::Partial);
        assert_eq!(frames.latest(), None);
        sender.write_all(&[1; 5]).unwrap();
        assert_eq!(frames.receive(&input).unwrap(), Progress::Partial);
        assert_eq!(frames.latest(), None);
        sender.write_all(&[1; 3]).unwrap();
        assert_eq!(frames.receive(&input).unwrap(), Progress::Complete);
        sender.write_all(&[2; 8]).unwrap();
        sender.write_all(&[3; 8]).unwrap();
        sender.write_all(&[4; 6]).unwrap();
        assert_eq!(frames.receive(&input).unwrap(), Progress::Complete);
        assert_eq!(frames.latest(), Some(&[2; 8][..]));
        assert_eq!(frames.receive(&input).unwrap(), Progress::Complete);
        assert_eq!(frames.receive(&input).unwrap(), Progress::Partial);
        drop(sender);
        assert_eq!(frames.receive(&input).unwrap(), Progress::Closed);
        assert_eq!(frames.latest(), Some(&[3; 8][..]));
    }
}
