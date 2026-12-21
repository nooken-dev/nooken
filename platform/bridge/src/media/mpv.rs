//! Single-owner libmpv v2 interface. All native handles live on the decoder
//! thread, and callbacks never enter Godot or touch scene nodes.

use super::{asset::clean_label, command::Quality};
use libloading::Library;

use std::{
    ffi::{CStr, CString, c_char, c_void},
    ptr::{self, NonNull},
};

/// Opaque pointer passed to libmpv.
type NativePointer = *mut c_void;
/// Pointer to a NUL-terminated string borrowed by libmpv.
type NativeString = *const c_char;

/// Native playlist identifier used to ignore events from previous recordings.
#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) struct PlaylistEntry(i64);

/// Reasons relevant to whether the recording was accepted as a single playable file.
#[derive(Clone, Copy)]
pub(super) enum EndReason {
    /// Decoding failed before reaching the end of the recording.
    DecoderError,
    /// The input redirected the decoder to a playlist.
    Redirected,
    /// A normal end, ejection, shutdown or an event reason outside this bridge's needs.
    Other,
}

impl EndReason {
    /// Map libmpv's ABI reason to the reasons needed by the player.
    fn from_native(reason: i32) -> Self {
        match reason {
            4 => Self::DecoderError,
            5 => Self::Redirected,
            _ => Self::Other,
        }
    }

    /// Indicate whether the decoder failed to play the managed file as a recording.
    pub(super) fn rejected_recording(self) -> bool {
        matches!(self, Self::DecoderError | Self::Redirected)
    }
}

/// The subset of libmpv events used to manage playback.
#[derive(Clone, Copy)]
pub(super) enum Notice {
    /// The native client is shutting down.
    Shutdown,
    /// The decoder started loading the given playlist entry.
    Start(PlaylistEntry),
    /// An entry finished, failed or was replaced.
    End {
        /// Playlist entry whose playback ended.
        entry: PlaylistEntry,
        /// Reason reported for the end event.
        reason: EndReason,
    },
    /// The most recent recording finished loading.
    Loaded,
    /// Playback restarted after a pause or seek.
    Restart,
    /// No event arrived, or an event did not affect the player.
    Other,
}

/// Initial stable fields of the libmpv v2 end-file event payload.
#[repr(C)]
struct EndFile {
    /// libmpv end reason code.
    reason: i32,
    /// Native error code when the reason indicates a playback failure.
    error: i32,
    /// Identifier assigned to the file in the playlist.
    playlist_entry: i64,
}

/// Property value formats accepted by the libmpv v2 getter.
#[repr(i32)]
enum PropertyFormat {
    /// C int interpreted as a boolean.
    Flag = 3,
    /// Signed 64-bit integer.
    Integer = 4,
    /// Double-precision floating-point number.
    Number = 5,
}

/// The render parameters used by the libmpv v2 software renderer.
#[repr(i32)]
enum ParameterKind {
    /// Last entry in a render parameter list.
    End = 0,
    /// Backend selected at render-context creation.
    ApiType = 1,
    /// Whether to wait for a presentation time during rendering.
    BlockForTargetTime = 12,
    /// Requested frame width and height.
    SoftwareSize = 17,
    /// Native pixel format string for the software renderer.
    SoftwareFormat = 18,
    /// Bytes between output rows.
    SoftwareStride = 19,
    /// First byte of the writable output buffer.
    SoftwarePointer = 20,
}

/// Element of a terminated libmpv render parameter list.
#[repr(C)]
struct Parameter {
    /// Native discriminator for the data supplied by this argument.
    kind: ParameterKind,
    /// Value pointer borrowed during the synchronous render call.
    data: NativePointer,
}

impl Parameter {
    /// Terminate a render parameter list.
    fn end() -> Self {
        Self {
            kind: ParameterKind::End,
            data: ptr::null_mut(),
        }
    }

    /// Borrow a stack value for the duration of a single native render call.
    fn data<Value>(kind: ParameterKind, value: &mut Value) -> Self {
        Self {
            kind,
            data: ptr::from_mut(value).cast(),
        }
    }

    /// Borrow a static NUL-terminated option string for a native render call.
    fn text(kind: ParameterKind, text: &'static CStr) -> Self {
        Self {
            kind,
            data: text.as_ptr().cast_mut().cast(),
        }
    }
}

/// Event layout returned by libmpv v2.
#[repr(C)]
struct Event {
    /// Native event discriminator used to inspect the payload.
    identifier: i32,
    /// Native error code carried by asynchronous replies.
    error: i32,
    /// User data included in asynchronous replies.
    reply_user_data: u64,
    /// Optional payload borrowed until the next event poll.
    data: NativePointer,
}

/// Dynamically loaded entry points and the library that keeps them valid.
struct Api {
    /// Loaded library that owns the code for the entry points below.
    _library: Library,
    /// Allocate a client handle.
    create: unsafe extern "C" fn() -> NativePointer,
    /// Initialize the configured client.
    init: unsafe extern "C" fn(NativePointer) -> i32,
    /// Terminate playback and release its client handle.
    destroy: unsafe extern "C" fn(NativePointer),
    /// Set a client option before initialization.
    set_option: unsafe extern "C" fn(NativePointer, NativeString, NativeString) -> i32,
    /// Change a property using its string representation.
    set_property: unsafe extern "C" fn(NativePointer, NativeString, NativeString) -> i32,
    /// Read a property into caller-owned storage for the matching value format.
    get_property: unsafe extern "C" fn(NativePointer, NativeString, PropertyFormat, NativePointer) -> i32,
    /// Read a property into a library-owned string allocation.
    get_string: unsafe extern "C" fn(NativePointer, NativeString) -> *mut c_char,
    /// Release a value allocated by the library.
    free: unsafe extern "C" fn(NativePointer),
    /// Apply a synchronous decoder command.
    command: unsafe extern "C" fn(NativePointer, *const NativeString) -> i32,
    /// Wait for the next decoder event.
    wait: unsafe extern "C" fn(NativePointer, f64) -> *const Event,
    /// Initialize the software rendering backend for the decoder.
    render_create: unsafe extern "C" fn(*mut NativePointer, NativePointer, *mut Parameter) -> i32,
    /// Read pending renderer updates as a bit mask.
    render_update: unsafe extern "C" fn(NativePointer) -> u64,
    /// Paint the current frame into caller-owned pixels.
    render: unsafe extern "C" fn(NativePointer, *mut Parameter) -> i32,
    /// Free the render context before terminating the client.
    render_free: unsafe extern "C" fn(NativePointer),
}

impl Api {
    /// Resolve functions from the installed libmpv v2 library for this platform.
    ///
    /// # Errors
    /// Returns an error if the media runtime is missing, incompatible, or lacks a required function.
    fn load() -> Result<Self, String> {
        #[cfg(windows)]
        let path = dirs::data_local_dir()
            .ok_or("Missing local app directory.")?
            .join("GameOSTools/mpv-20261210/libmpv-2.dll");

        #[cfg(windows)]
        if !path.is_file() {
            return Err("Install the GameOS media runtime with Setup before playing tapes.".into());
        }

        #[cfg(target_os = "linux")]
        let path = "libmpv.so.2";
        #[cfg(target_os = "macos")]
        let path = "/opt/homebrew/lib/libmpv.2.dylib";

        // SAFETY: use the verified bootstrap on Windows or the system's
        // libmpv v2 SONAME on Linux. Verify the ABI before using the symbols.
        // Keep the library alive for at least as long as every function pointer.
        unsafe {

            let library = Library::new(path).map_err(|error| error.to_string())?;
            let version = *library
                .get::<unsafe extern "C" fn() -> u32>(b"mpv_client_api_version")
                .map_err(|error| error.to_string())?;

            if version() >> 16 != 2 {
                return Err("The media runtime is incompatible.".into());
            }

            Ok(Self {
                create: *library.get(b"mpv_create").map_err(|error| error.to_string())?,
                init: *library.get(b"mpv_initialize").map_err(|error| error.to_string())?,
                destroy: *library.get(b"mpv_terminate_destroy").map_err(|error| error.to_string())?,
                set_option: *library.get(b"mpv_set_option_string").map_err(|error| error.to_string())?,
                set_property: *library.get(b"mpv_set_property_string").map_err(|error| error.to_string())?,
                get_property: *library.get(b"mpv_get_property").map_err(|error| error.to_string())?,
                get_string: *library.get(b"mpv_get_property_string").map_err(|error| error.to_string())?,
                free: *library.get(b"mpv_free").map_err(|error| error.to_string())?,
                command: *library.get(b"mpv_command").map_err(|error| error.to_string())?,
                wait: *library.get(b"mpv_wait_event").map_err(|error| error.to_string())?,
                render_create: *library.get(b"mpv_render_context_create").map_err(|error| error.to_string())?,
                render_update: *library.get(b"mpv_render_context_update").map_err(|error| error.to_string())?,
                render: *library.get(b"mpv_render_context_render").map_err(|error| error.to_string())?,
                render_free: *library.get(b"mpv_render_context_free").map_err(|error| error.to_string())?,
                _library: library,
            })

        }
    }
}

/// Owner of the native libmpv client, also used during decoder initialization.
struct Client {
    /// API table kept alive with the native client.
    api: Api,
    /// Client handle released by this structure's destructor.
    handle: NonNull<c_void>,
}

impl Client {
    /// Set an initialization option on the live but unconfigured client.
    ///
    /// # Errors
    /// Returns an error if libmpv does not support the option or rejects its value.
    fn option(&self, option: &CStr, value: &CStr) -> Result<(), String> {
        // SAFETY: the handle and both NUL-terminated strings live through the call.
        let result = unsafe { (self.api.set_option)(self.handle.as_ptr(), option.as_ptr(), value.as_ptr()) };

        if result < 0 {
            return Err(format!("Unsupported media option {} ({result}).", option.to_string_lossy()));
        }

        Ok(())
    }
}

impl Drop for Client {
    /// Shut down the native client before unloading its library.
    fn drop(&mut self) {
        // SAFETY: this thread owns the handle. Any render context has already been released.
        unsafe { (self.api.destroy)(self.handle.as_ptr()) }
    }
}

/// Initialized libmpv decoder with software video output.
pub(super) struct Decoder {
    /// Client that owns the recording and outlives its render context.
    client: Client,
    /// Software render context released before the client.
    render_context: NonNull<c_void>,
}

impl Drop for Decoder {
    /// Release the render context before the client is dropped.
    fn drop(&mut self) {
        // SAFETY: this thread owns the native render context and drops it before the client.
        unsafe { (self.client.api.render_free)(self.render_context.as_ptr()) }
    }
}

impl Decoder {
    /// Initialize a decoder isolated from user configuration, network input and desktop callbacks.
    ///
    /// # Errors
    /// Returns an error if the installed runtime cannot create or initialize the client or its software renderer.
    pub(super) fn new(silent: bool) -> Result<Self, String> {
        let api = Api::load()?;
        // SAFETY: create returns an owned handle or null. Client owns a successful handle.
        let handle = NonNull::new(unsafe { (api.create)() }).ok_or("The tape deck couldn't start.")?;
        let client = Client { api, handle };

        for (option, value) in [
            (c"config", c"no"),
            (c"load-scripts", c"no"),
            (c"ytdl", c"no"),
            (c"input-default-bindings", c"no"),
            (c"sub-auto", c"no"),
            (c"audio-file-auto", c"no"),
            (c"audio-display", c"no"),
            (c"cover-art-auto", c"no"),
            (c"embeddedfonts", c"no"),
            (c"audio-pitch-correction", c"yes"),
            (c"sub-font-size", c"40"),
            (c"access-references", c"no"),
            (c"keep-open", c"yes"),
            (c"vo", c"libmpv"),
            (c"osd-level", c"0"),
            (c"volume", c"0"),
            (c"pause", c"yes"),
            (c"vd-lavc-threads", c"6"),
            (c"demuxer-lavf-o", c"protocol_whitelist=[file,data,crypto]"),
        ] {
            client.option(option, value)?;
        }

        // Older runtimes lack this option. The required access-references setting still applies.
        let _ = client.option(c"load-unsafe-playlists", c"no");

        if silent {
            client.option(c"ao", c"null").map_err(|_| "Cannot initialize silent playback.")?;
        }

        let mut parameters = [Parameter::text(ParameterKind::ApiType, c"sw"), Parameter::end()];
        let mut render_context = ptr::null_mut();

        // SAFETY: initialization uses the live client and stack-owned parameters synchronously.
        unsafe {

            if (client.api.init)(client.handle.as_ptr()) < 0 {
                return Err("Could not initialize playback.".into());
            }

            if (client.api.render_create)(&raw mut render_context, client.handle.as_ptr(), parameters.as_mut_ptr()) < 0 {

                if let Some(context) = NonNull::new(render_context) {
                    (client.api.render_free)(context.as_ptr());
                }

                return Err("Could not initialize the TV screen.".into());

            }

        }

        let render_context = NonNull::new(render_context).ok_or("Could not initialize the TV screen.")?;

        Ok(Self { client, render_context })
    }

    /// Run a native command with an explicit command name and its UTF-8 arguments.
    ///
    /// # Errors
    /// Returns an error if an argument contains a NUL or libmpv rejects the command.
    fn execute(&self, command: &CStr, arguments: &[&str]) -> Result<(), String> {
        let encoded = arguments
            .iter()
            .map(|argument| CString::new(*argument))
            .collect::<Result<Vec<_>, _>>()
            .map_err(|error| error.to_string())?;
        let pointers: Vec<NativeString> = std::iter::once(command.as_ptr())
            .chain(encoded.iter().map(|argument| argument.as_ptr()))
            .chain([ptr::null()])
            .collect();
        // SAFETY: the null-terminated list and the C strings live for this call.
        let result = unsafe { (self.client.api.command)(self.client.handle.as_ptr(), pointers.as_ptr()) };

        if result < 0 {
            return Err(format!("Could not {} ({result}).", command.to_string_lossy()));
        }

        Ok(())
    }

    /// Replace the current playlist with a local file and read its new playlist identifier if available.
    ///
    /// # Errors
    /// Returns an error if libmpv cannot accept the path or load request.
    pub(super) fn load(&self, path: &str) -> Result<Option<PlaylistEntry>, String> {
        self.execute(c"loadfile", &[path, "replace"])?;
        Ok(self.integer(c"playlist/0/id").map(PlaylistEntry))
    }

    /// Stop playback and clear the native playlist.
    ///
    /// # Errors
    /// Returns an error if libmpv rejects or cannot complete the command.
    pub(super) fn stop(&self) -> Result<(), String> {
        self.execute(c"stop", &[])
    }

    /// Seek to an absolute playback position in seconds.
    ///
    /// # Errors
    /// Returns an error if the decoder cannot seek to the given position.
    pub(super) fn seek(&self, position: f64) -> Result<(), String> {
        self.execute(c"seek", &[&position.to_string(), "absolute+exact"])
    }

    /// Load a local subtitle file and select its track using a bounded display title.
    ///
    /// # Errors
    /// Returns an error if the decoder cannot attach or select the file.
    pub(super) fn attach_captions(&self, path: &str, title: &str) -> Result<(), String> {
        self.execute(c"sub-add", &[path, "select", title])
    }

    /// Set a decoder property from its wire string value.
    ///
    /// # Errors
    /// Returns an error for an embedded NUL or when the decoder rejects the property or value.
    pub(super) fn property(&self, key: &CStr, value: &str) -> Result<(), String> {
        let encoded = CString::new(value).map_err(|error| error.to_string())?;

        // SAFETY: synchronous property conversion from a live C string.
        if unsafe { (self.client.api.set_property)(self.client.handle.as_ptr(), key.as_ptr(), encoded.as_ptr()) } < 0 {
            return Err(format!("Unable to change {}.", key.to_string_lossy()));
        }

        Ok(())
    }

    /// Read a finite numeric property, reporting zero for unavailable or nonfinite values.
    pub(super) fn number(&self, key: &CStr) -> f64 {
        let mut value = 0f64;

        // SAFETY: MPV_FORMAT_DOUBLE writes a double to the correctly typed output.
        unsafe {
            (self.client.api.get_property)(
                self.client.handle.as_ptr(),
                key.as_ptr(),
                PropertyFormat::Number,
                ptr::from_mut(&mut value).cast(),
            );
        }

        if value.is_finite() { value } else { 0. }
    }

    /// Read a boolean property, reporting false when the property is unavailable.
    pub(super) fn flag(&self, key: &CStr) -> bool {
        let mut flag = 0i32;

        // SAFETY: MPV_FORMAT_FLAG writes a C int to the correctly typed output.
        unsafe {
            (self.client.api.get_property)(
                self.client.handle.as_ptr(),
                key.as_ptr(),
                PropertyFormat::Flag,
                ptr::from_mut(&mut flag).cast(),
            );
        }

        flag != 0
    }

    /// Read an integer property when the decoder makes it available.
    pub(super) fn integer(&self, key: &CStr) -> Option<i64> {
        let mut number = 0i64;

        // SAFETY: MPV_FORMAT_INT64 writes an int64_t to the correctly typed output.
        let result = unsafe {
            (self.client.api.get_property)(
                self.client.handle.as_ptr(),
                key.as_ptr(),
                PropertyFormat::Integer,
                ptr::from_mut(&mut number).cast(),
            )
        };

        (result >= 0).then_some(number)
    }

    /// Copy a bounded display label from the decoder, using an empty string for unavailable properties.
    pub(super) fn text(&self, key: &CStr) -> String {
        // SAFETY: a successful call gives us a NUL-terminated mpv allocation.
        // Bound retained metadata before copying and free every returned string.
        unsafe {

            let text = (self.client.api.get_string)(self.client.handle.as_ptr(), key.as_ptr());

            if text.is_null() {
                return String::new();
            }

            let bytes = CStr::from_ptr(text).to_bytes();
            let label = clean_label(&String::from_utf8_lossy(&bytes[..bytes.len().min(640)]));

            (self.client.api.free)(text.cast());
            label

        }
    }

    /// Wait up to the given seconds for a playback notice and copy any event data before the next poll.
    pub(super) fn poll(&self, timeout: f64) -> Notice {
        // SAFETY: the mpv v2 event and its data last until the next wait.
        // START_FILE and END_FILE payloads share these documented C prefixes.
        unsafe {

            let Some(event) = (self.client.api.wait)(self.client.handle.as_ptr(), timeout).as_ref() else {
                return Notice::Other;
            };

            match event.identifier {
                1 => Notice::Shutdown,
                6 => event
                    .data
                    .cast::<i64>()
                    .as_ref()
                    .map_or(Notice::Other, |entry| Notice::Start(PlaylistEntry(*entry))),

                7 => event.data.cast::<EndFile>().as_ref().map_or(Notice::Other, |end| Notice::End {
                    entry: PlaylistEntry(end.playlist_entry),
                    reason: EndReason::from_native(end.reason),
                }),

                8 => Notice::Loaded,
                21 => Notice::Restart,
                _ => Notice::Other,
            }

        }
    }

    /// Tell whether the native renderer has a new frame available.
    pub(super) fn changed(&self) -> bool {
        // SAFETY: the render context is live and only runs on this thread.
        unsafe { (self.client.api.render_update)(self.render_context.as_ptr()) & 1 != 0 }
    }

    /// Render a frame at the requested quality. The buffer receives opaque RGBA pixels.
    ///
    /// # Errors
    /// Returns an error if the native renderer cannot supply a frame.
    pub(super) fn frame(&self, buffer: &mut Vec<u32>, quality: Quality) -> Result<(), String> {
        let width = quality.width();
        let height = width * 9 / 16;

        buffer.resize(usize::from(width) * usize::from(height), 0);

        let mut size = [i32::from(width), i32::from(height)];
        let mut stride = usize::from(width) * size_of::<u32>();
        let mut block = 0i32;

        let mut parameters = [
            Parameter::data(ParameterKind::SoftwareSize, &mut size),
            Parameter::text(ParameterKind::SoftwareFormat, c"rgb0"),
            Parameter::data(ParameterKind::SoftwareStride, &mut stride),
            Parameter {
                kind: ParameterKind::SoftwarePointer,
                data: buffer.as_mut_ptr().cast(),
            },
            Parameter::data(ParameterKind::BlockForTargetTime, &mut block),
            Parameter::end(),
        ];

        // SAFETY: the u32 storage is aligned and contains width × height pixels.
        // The size, format, stride and pixel storage all outlive the render call.
        if unsafe { (self.client.api.render)(self.render_context.as_ptr(), parameters.as_mut_ptr()) } < 0 {
            return Err("Video frame unavailable.".into());
        }

        for pixel in buffer {
            *pixel |= 0xff00_0000;
        }

        Ok(())
    }
}
