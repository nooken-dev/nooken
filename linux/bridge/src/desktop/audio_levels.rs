//! Sample server-side peaks from specific playback streams on the audio worker.
use super::{Input, pulse_rows};
use libloading::Library;
use std::{
    collections::{BTreeMap, BTreeSet},
    ffi::{CStr, CString, c_char, c_int, c_void},
    ptr::{self, NonNull},
    slice,
    time::{Duration, Instant},
};
use uuid::Uuid;

const PEAKS_PER_SECOND: u32 = 25;
// A brief gap is normal in speech or music. Require about 1.5 seconds of
// signal to start, then tolerate a longer quiet passage before clearing it.
const START_PEAKS: u32 = 38;
const START_GAP: u32 = 8;
const STOP_GAP: u32 = 38;
const SILENCE_FLOOR: f32 = 0.0001;

#[derive(Default)]
struct Activity {
    audible: u32,
    quiet: u32,
}

impl Activity {
    fn playing(&self) -> bool {
        self.audible == START_PEAKS
    }

    fn push(&mut self, peak: f32) {
        if peak.is_finite() && peak.abs() > SILENCE_FLOOR {
            self.audible = (self.audible + 1).min(START_PEAKS);
            self.quiet = 0;
        } else {
            self.quiet += 1;
            let gap = if self.playing() { STOP_GAP } else { START_GAP };
            if self.quiet >= gap {
                *self = Self::default();
            }
        }
    }
}

type Handle = *mut c_void;
type HandleDrop = unsafe extern "C" fn(Handle);
type State = unsafe extern "C" fn(Handle) -> c_int;

const CONTEXT_READY: c_int = 4;
const CONTEXT_FAILED: c_int = 5;
const STREAM_READY: c_int = 2;
const STREAM_FAILED: c_int = 3;
const NO_AUTOSPAWN: u32 = 0x0001;
const DONT_MOVE: u32 = 0x0200;
const PEAK_DETECT: u32 = 0x0800;
const DONT_INHIBIT_AUTO_SUSPEND: u32 = 0x8000;
const FLOAT32_NE: c_int = if cfg!(target_endian = "little") { 5 } else { 6 };

#[repr(C)]
struct SampleSpec {
    format: c_int,
    rate: u32,
    channels: u8,
}

#[repr(C)]
struct BufferAttr {
    maxlength: u32,
    tlength: u32,
    prebuf: u32,
    minreq: u32,
    fragsize: u32,
}

pub(super) struct Api {
    _lib: Library,
    mainloop_new: unsafe extern "C" fn() -> Handle,
    mainloop_free: HandleDrop,
    mainloop_get_api: unsafe extern "C" fn(Handle) -> Handle,
    mainloop_iterate: unsafe extern "C" fn(Handle, c_int, *mut c_int) -> c_int,
    context_new: unsafe extern "C" fn(Handle, *const c_char) -> Handle,
    context_connect: unsafe extern "C" fn(Handle, *const c_char, u32, Handle) -> c_int,
    context_state: State,
    context_disconnect: HandleDrop,
    context_unref: HandleDrop,
    stream_new: unsafe extern "C" fn(Handle, *const c_char, *const SampleSpec, Handle) -> Handle,
    stream_monitor: unsafe extern "C" fn(Handle, u32) -> c_int,
    stream_connect: unsafe extern "C" fn(Handle, *const c_char, *const BufferAttr, u32) -> c_int,
    stream_state: State,
    stream_peek: unsafe extern "C" fn(Handle, *mut *const u8, *mut usize) -> c_int,
    stream_drop: unsafe extern "C" fn(Handle) -> c_int,
    stream_disconnect: unsafe extern "C" fn(Handle) -> c_int,
    stream_unref: HandleDrop,
}

impl Api {
    pub(super) fn load() -> Option<Self> {
        // SAFETY: These are the public libpulse.so.0 signatures. All handles
        // are closed before the worker releases this library.
        unsafe {
            let lib = Library::new("libpulse.so.0").ok()?;
            macro_rules! load {
                ($symbol:literal) => {
                    *lib.get(concat!($symbol, "\0").as_bytes()).ok()?
                };
            }
            Some(Self {
                mainloop_new: load!("pa_mainloop_new"),
                mainloop_free: load!("pa_mainloop_free"),
                mainloop_get_api: load!("pa_mainloop_get_api"),
                mainloop_iterate: load!("pa_mainloop_iterate"),
                context_new: load!("pa_context_new"),
                context_connect: load!("pa_context_connect"),
                context_state: load!("pa_context_get_state"),
                context_disconnect: load!("pa_context_disconnect"),
                context_unref: load!("pa_context_unref"),
                stream_new: load!("pa_stream_new"),
                stream_monitor: load!("pa_stream_set_monitor_stream"),
                stream_connect: load!("pa_stream_connect_record"),
                stream_state: load!("pa_stream_get_state"),
                stream_peek: load!("pa_stream_peek"),
                stream_drop: load!("pa_stream_drop"),
                stream_disconnect: load!("pa_stream_disconnect"),
                stream_unref: load!("pa_stream_unref"),
                _lib: lib,
            })
        }
    }
}

pub(super) struct Levels<'a> {
    api: &'a Api,
    mainloop: NonNull<c_void>,
    context: NonNull<c_void>,
    meters: BTreeMap<Input, Meter<'a>>,
}

impl<'a> Levels<'a> {
    pub(super) fn connect(api: &'a Api) -> Option<Self> {
        // SAFETY: Each handle is confined to the monitoring worker.
        unsafe {
            let mainloop = NonNull::new((api.mainloop_new)())?;
            let Some(context) = NonNull::new((api.context_new)(
                (api.mainloop_get_api)(mainloop.as_ptr()),
                c"Puffin Bay sound sources".as_ptr(),
            )) else {
                (api.mainloop_free)(mainloop.as_ptr());
                return None;
            };
            let levels = Self {
                api,
                mainloop,
                context,
                meters: BTreeMap::new(),
            };
            ((api.context_connect)(context.as_ptr(), ptr::null(), NO_AUTOSPAWN, ptr::null_mut())
                == 0)
                .then_some(levels)
        }
    }

    pub(super) fn poll(&mut self, inputs: &BTreeMap<Input, bool>) -> Option<BTreeSet<Uuid>> {
        // SAFETY: The worker owns both handles and dispatches them without blocking.
        let state = unsafe {
            for _ in 0..128 {
                match (self.api.mainloop_iterate)(self.mainloop.as_ptr(), 0, ptr::null_mut()) {
                    i if i < 0 => return None,
                    0 => break,
                    _ => (),
                }
            }
            (self.api.context_state)(self.context.as_ptr())
        };
        if state >= CONTEXT_FAILED {
            return None;
        }
        if state != CONTEXT_READY {
            return Some(BTreeSet::new());
        }

        self.meters
            .retain(|input, meter| inputs.contains_key(input) && meter.state() < STREAM_FAILED);
        if inputs.keys().any(|input| !self.meters.contains_key(input)) {
            let sources: BTreeMap<u32, CString> = pulse_rows("sinks")
                .iter()
                .filter_map(|sink| {
                    let index = sink["index"].as_u64()?.try_into().ok()?;
                    Some((index, CString::new(sink["monitor_source"].as_str()?).ok()?))
                })
                .collect();
            for input in inputs
                .keys()
                .filter(|input| sources.contains_key(&input.sink))
            {
                if let std::collections::btree_map::Entry::Vacant(entry) = self.meters.entry(*input)
                    && let Some(meter) =
                        Meter::new(self.api, self.context, &sources[&input.sink], input.index)
                {
                    entry.insert(meter);
                }
            }
        }

        let now = Instant::now();
        Some(
            self.meters
                .iter_mut()
                .filter_map(|(input, meter)| meter.update(inputs[input], now).then_some(input.tag))
                .collect(),
        )
    }
}

impl Drop for Levels<'_> {
    fn drop(&mut self) {
        self.meters.clear();
        // SAFETY: Release the context before the mainloop that drives it.
        unsafe {
            (self.api.context_disconnect)(self.context.as_ptr());
            (self.api.context_unref)(self.context.as_ptr());
            (self.api.mainloop_free)(self.mainloop.as_ptr());
        }
    }
}

struct Meter<'a> {
    api: &'a Api,
    stream: NonNull<c_void>,
    activity: Activity,
    last_data: Option<Instant>,
}

impl<'a> Meter<'a> {
    fn new(api: &'a Api, context: NonNull<c_void>, source: &CStr, index: u32) -> Option<Self> {
        let spec = SampleSpec {
            format: FLOAT32_NE,
            rate: PEAKS_PER_SECOND,
            channels: 1,
        };
        let attr = BufferAttr {
            maxlength: 2 * PEAKS_PER_SECOND * size_of::<f32>() as u32,
            fragsize: 5 * size_of::<f32>() as u32,
            tlength: u32::MAX,
            prebuf: u32::MAX,
            minreq: u32::MAX,
        };
        // SAFETY: The exact tagged sink input and its sink's monitor source
        // restrict this to the application's playback. The server sends peaks.
        unsafe {
            let stream = NonNull::new((api.stream_new)(
                context.as_ptr(),
                c"Playback level".as_ptr(),
                &spec,
                ptr::null_mut(),
            ))?;
            let meter = Self {
                api,
                stream,
                activity: Activity::default(),
                last_data: None,
            };
            ((api.stream_monitor)(stream.as_ptr(), index) == 0
                && (api.stream_connect)(
                    stream.as_ptr(),
                    source.as_ptr(),
                    &attr,
                    DONT_MOVE | PEAK_DETECT | DONT_INHIBIT_AUTO_SUSPEND,
                ) == 0)
                .then_some(meter)
        }
    }

    fn state(&self) -> c_int {
        // SAFETY: The stream remains live until this meter drops it.
        unsafe { (self.api.stream_state)(self.stream.as_ptr()) }
    }

    fn update(&mut self, muted: bool, now: Instant) -> bool {
        if self.state() != STREAM_READY {
            return false;
        }
        // Muted streams can report zero peaks. Keep an already detected
        // stream available for unmute until it corks or closes.
        if (muted && !self.activity.playing())
            || (!muted
                && self
                    .last_data
                    .is_some_and(|last| now.duration_since(last) > Duration::from_secs(2)))
        {
            self.activity = Activity::default();
        }
        // SAFETY: Pulse lends the peek buffer until stream_drop. Use byte
        // chunks so samples don't depend on the buffer's alignment.
        unsafe {
            for _ in 0..(2 * PEAKS_PER_SECOND) {
                let mut data = ptr::null();
                let mut size = 0;
                if (self.api.stream_peek)(self.stream.as_ptr(), &mut data, &mut size) < 0
                    || size == 0
                {
                    break;
                }
                if !muted {
                    if data.is_null() {
                        for _ in 0..size / size_of::<f32>() {
                            self.activity.push(0.0);
                        }
                    } else {
                        for sample in slice::from_raw_parts(data, size).as_chunks::<4>().0 {
                            self.activity.push(f32::from_ne_bytes(*sample));
                        }
                    }
                }
                (self.api.stream_drop)(self.stream.as_ptr());
                self.last_data = Some(now);
            }
        }
        self.activity.playing()
    }
}

impl Drop for Meter<'_> {
    fn drop(&mut self) {
        // SAFETY: This meter owns its stream. The context remains live.
        unsafe {
            (self.api.stream_disconnect)(self.stream.as_ptr());
            (self.api.stream_unref)(self.stream.as_ptr());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_open_stream_needs_sustained_signal_and_clears_when_silent() {
        let mut activity = Activity::default();
        for _ in 0..5 {
            // Repeated short notifications with quiet between them.
            for _ in 0..15 {
                activity.push(0.2);
                assert!(!activity.playing());
            }
            for _ in 0..25 {
                activity.push(0.0);
                assert!(!activity.playing());
            }
        }
        for _ in 0..START_PEAKS {
            activity.push(0.01);
        }
        assert!(activity.playing());
        for _ in 0..STOP_GAP - 1 {
            activity.push(0.0);
            assert!(activity.playing());
        }
        activity.push(0.0);
        assert!(!activity.playing());
    }
}
