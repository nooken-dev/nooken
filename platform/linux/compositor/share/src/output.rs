//! `PipeWire` exposes allocation callbacks and writable metadata as raw pointers.
//! Keep those pointers here. The main loop owns every file and mapping until buffer removal.

use std::{
    os::fd::{AsRawFd, OwnedFd},
    ptr::NonNull,
};

use memmap2::MmapRaw;
use pipewire::{spa::sys as spa, stream::Stream, sys::pw_buffer};
use rustix::{
    fs::{MemfdFlags, SealFlags, fcntl_add_seals, ftruncate, memfd_create},
    time::{ClockId, clock_gettime},
};

use crate::{Dimensions, Error, format::MEMORY_FILE};

/// A WebRTC consumer needs its own mappable descriptor for each image.
struct Image {
    /// Only compared with a pointer returned by this same stream.
    owner: NonNull<pw_buffer>,
    /// Retained while `PipeWire` may access the plane.
    memory: MmapRaw,
    /// A sealed size keeps the mapping valid even after sharing its descriptor.
    file: OwnedFd,
}

impl Image {
    /// Create one packed image, accepting only a transport the browser can import.
    fn allocate(owner: NonNull<pw_buffer>, plane: &mut spa::spa_data, bytes: u32) -> Result<Self, Error> {
        if plane.type_ & MEMORY_FILE == 0 {
            return Err(Error::UnsupportedMemory);
        }
        let file = memfd_create(c"puffin-share", MemfdFlags::CLOEXEC | MemfdFlags::ALLOW_SEALING)?;
        ftruncate(&file, u64::from(bytes))?;
        fcntl_add_seals(&file, SealFlags::GROW | SealFlags::SHRINK | SealFlags::SEAL)?;
        let memory = MmapRaw::map_raw(&file)?;
        plane.type_ = spa::SPA_DATA_MemFd;
        plane.flags = spa::SPA_DATA_FLAG_READWRITE;
        plane.fd = i64::from(file.as_raw_fd());
        plane.mapoffset = 0;
        plane.maxsize = bytes;
        plane.data = memory.as_mut_ptr().cast();
        Ok(Self { owner, memory, file })
    }

    /// Copy only into the mapping we created, after validating the dequeued plane.
    fn fill(&mut self, plane: &spa::spa_data, pixels: &[u8]) -> Result<(), Error> {
        if plane.type_ != spa::SPA_DATA_MemFd
            || plane.fd != i64::from(self.file.as_raw_fd())
            || plane.data != self.memory.as_mut_ptr().cast()
            || plane.mapoffset != 0
            || plane.maxsize as usize != pixels.len()
            || self.memory.len() != pixels.len()
        {
            return Err(Error::InvalidBuffer);
        }
        // SAFETY: The sealed mapping has exactly this length and cannot overlap the private
        // stdin buffer. The producer owns this dequeued plane until the call to queue_buffer.
        unsafe { self.memory.as_mut_ptr().copy_from_nonoverlapping(pixels.as_ptr(), pixels.len()) };
        Ok(())
    }
}

/// Shared memory storage retained at least as long as the stream itself.
pub(super) struct Outputs {
    /// All slots use the same validated geometry.
    dimensions: Dimensions,
    /// Usually three slots, looked up only by `PipeWire`'s own buffer identity.
    images: Vec<Image>,
    /// Monotonic frame sequence for the metadata header.
    sequence: u64,
}

impl Outputs {
    /// Allocate on demand as the graph negotiates its output pool.
    pub(super) fn new(dimensions: Dimensions) -> Self {
        Self {
            dimensions,
            images: Vec::new(),
            sequence: 0,
        }
    }

    /// Register a producer-allocated image with a single writable video plane.
    ///
    /// # Safety
    /// The pointer and its nested SPA descriptors must come from this stream's add-buffer
    /// callback and remain valid until the corresponding remove-buffer event.
    pub(super) unsafe fn add(&mut self, buffer: *mut pw_buffer) -> Result<(), Error> {
        let mut owner = NonNull::new(buffer).ok_or(Error::InvalidBuffer)?;
        if self.images.iter().any(|image| image.owner == owner) {
            return Err(Error::InvalidBuffer);
        }
        // SAFETY: PipeWire grants the add-buffer callback exclusive access to these descriptors.
        let plane = unsafe { video_plane(owner.as_mut())? };
        self.images.push(Image::allocate(owner, plane, self.dimensions.bytes())?);
        Ok(())
    }

    /// Dropping the matching owner closes its file and unmaps its pages exactly once.
    pub(super) fn remove(&mut self, buffer: *mut pw_buffer) {
        if let Some(index) = self.images.iter().position(|image| image.owner.as_ptr() == buffer) {
            self.images.swap_remove(index);
        }
    }

    /// Queue the latest complete image. A missing output slot is ordinary backpressure.
    pub(super) fn send(&mut self, stream: &Stream, pixels: &[u8]) -> Result<(), Error> {
        // SAFETY: This runs in the stream's local process callback. A non-null buffer
        // is returned to the same stream, or retired by disconnect on validation failure.
        let Some(mut owner) = NonNull::new(unsafe { stream.dequeue_raw_buffer() }) else {
            return Ok(());
        };
        let image = self
            .images
            .iter_mut()
            .find(|image| image.owner == owner)
            .ok_or(Error::InvalidBuffer)?;
        // SAFETY: The current process callback exclusively owns the dequeued buffer.
        let output = unsafe { owner.as_mut() };
        // SAFETY: Its native plane descriptors live until remove-buffer.
        let plane = unsafe { video_plane(output)? };
        image.fill(plane, pixels)?;
        // SAFETY: The negotiated plane owns its writable chunk while dequeued.
        let chunk = unsafe { plane.chunk.as_mut() }.ok_or(Error::InvalidBuffer)?;
        *chunk = spa::spa_chunk {
            offset: 0,
            size: self.dimensions.bytes(),
            stride: self.dimensions.stride(),
            flags: 0,
        };
        // SAFETY: The native lookup checks the metadata type and size. Missing headers are allowed.
        let header = unsafe {
            spa::spa_buffer_find_meta_data(output.buffer, spa::SPA_META_Header, size_of::<spa::spa_meta_header>())
                .cast::<spa::spa_meta_header>()
                .as_mut()
        };
        if let Some(header) = header {
            let now = clock_gettime(ClockId::Monotonic);
            let presentation_time = now.tv_sec.saturating_mul(1_000_000_000).saturating_add(now.tv_nsec);
            *header = spa::spa_meta_header {
                flags: 0,
                offset: 0,
                pts: presentation_time,
                dts_offset: 0,
                seq: self.sequence,
            };
            self.sequence = self.sequence.wrapping_add(1);
        }
        // SAFETY: Return this stream's own dequeued buffer exactly once, retaining the error code.
        let result = unsafe { pipewire::sys::pw_stream_queue_buffer(stream.as_raw_ptr(), owner.as_ptr()) };
        pipewire::spa::utils::result::SpaResult::from_c(result)
            .into_result()
            .map_err(pipewire::Error::from)?;
        Ok(())
    }
}

/// Extract the single-plane layout requested by this producer.
///
/// # Safety
/// All non-null nested pointers must refer to `PipeWire`'s live, exclusively borrowed descriptors.
unsafe fn video_plane(output: &mut pw_buffer) -> Result<&mut spa::spa_data, Error> {
    // SAFETY: Native buffer lifetime is guaranteed by the caller.
    let buffer = unsafe { output.buffer.as_mut() }.ok_or(Error::InvalidBuffer)?;
    if buffer.n_datas != 1 {
        return Err(Error::InvalidBuffer);
    }
    // SAFETY: The caller owns the sole plane until it finishes this callback.
    unsafe { buffer.datas.as_mut() }.ok_or(Error::InvalidBuffer)
}

#[cfg(test)]
mod tests {
    use std::ptr::null_mut;

    use rustix::{fs::fcntl_get_seals, io::pread};

    use super::*;

    /// Only the transport bit mask is available before the producer allocates an image.
    fn plane(types: u32) -> spa::spa_data {
        spa::spa_data {
            type_: types,
            flags: 0,
            fd: -1,
            mapoffset: 0,
            maxsize: 0,
            data: null_mut(),
            chunk: null_mut(),
        }
    }

    #[test]
    fn allocation_requires_exportable_memory_and_seals_its_size() {
        let owner = NonNull::dangling();
        let mut plane = plane(1 << spa::SPA_DATA_MemPtr);
        assert!(matches!(Image::allocate(owner, &mut plane, 8), Err(Error::UnsupportedMemory)));
        plane.type_ |= MEMORY_FILE;
        let mut image = Image::allocate(owner, &mut plane, 8).unwrap();
        assert_eq!(plane.type_, spa::SPA_DATA_MemFd);
        assert_eq!(plane.flags, spa::SPA_DATA_FLAG_READWRITE);
        assert!(
            fcntl_get_seals(&image.file)
                .unwrap()
                .contains(SealFlags::SHRINK | SealFlags::GROW | SealFlags::SEAL)
        );
        assert!(ftruncate(&image.file, 2).is_err());
        let pixels = [0, 1, 2, 3, 4, 5, 6, 7];
        image.fill(&plane, &pixels).unwrap();
        let mut received = [0; 8];
        assert_eq!(pread(&image.file, &mut received[..], 0).unwrap(), 8);
        assert_eq!(received, pixels);

        let mut outputs = Outputs::new(Dimensions::new(2, 1).unwrap());
        outputs.images.push(image);
        outputs.remove(null_mut());
        assert_eq!(outputs.images.len(), 1);
        outputs.remove(owner.as_ptr());
        outputs.remove(owner.as_ptr());
        assert!(outputs.images.is_empty());
    }

    #[test]
    fn do_not_write_to_changed_descriptors_or_accept_incomplete_images() {
        let mut plane = plane(MEMORY_FILE);
        let mut image = Image::allocate(NonNull::dangling(), &mut plane, 8).unwrap();
        let pixels = [0x5a; 8];
        assert!(image.fill(&plane, &pixels[..7]).is_err());
        for changed in [
            spa::spa_data {
                type_: spa::SPA_DATA_MemPtr,
                ..plane
            },
            spa::spa_data { fd: -1, ..plane },
            spa::spa_data { data: null_mut(), ..plane },
            spa::spa_data { mapoffset: 1, ..plane },
            spa::spa_data { maxsize: 7, ..plane },
        ] {
            assert!(matches!(image.fill(&changed, &pixels), Err(Error::InvalidBuffer)));
        }
        let mut received = [0xff; 8];
        assert_eq!(pread(&image.file, &mut received[..], 0).unwrap(), 8);
        assert_eq!(received, [0; 8]);
    }
}
