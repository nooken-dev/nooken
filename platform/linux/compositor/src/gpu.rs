//! Optional hardware compositor. Advertise DMA-BUF only after an actual import-capable
//! EGL renderer and the readback path have both been validated.

use std::{
    fs::{self, OpenOptions},
    io,
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
};

use smithay::{
    backend::{
        allocator::{dmabuf::Dmabuf, gbm::GbmDevice},
        egl::{
            EGLContext, EGLDisplay,
            ffi::{egl, make_sure_egl_is_loaded},
        },
        renderer::{ImportDma, gles::GlesRenderer},
    },
    reexports::wayland_server::DisplayHandle,
    wayland::dmabuf::{DmabufFeedbackBuilder, DmabufGlobal, DmabufHandler, DmabufState, ImportNotifier},
};

use crate::shell::Shell;

/// Prefer integrated graphics. Leave virtual and software nodes on the Pixman path.
fn rank(driver: &str) -> Option<u8> {
    match driver {
        "i915" | "xe" => Some(0),
        "amdgpu" | "radeon" => Some(1),
        "nouveau" | "nvidia" => Some(2),
        _ => None,
    }
}

/// An explicit node must still point directly to a render-device basename.
fn forced_node(value: &str) -> Option<PathBuf> {
    let number = value.strip_prefix("/dev/dri/renderD")?;
    (!number.is_empty() && number.bytes().all(|byte| byte.is_ascii_digit())).then(|| PathBuf::from(value))
}

/// Probe in preference order, so a driver that cannot initialize does not mask another usable node.
fn candidates() -> Vec<PathBuf> {
    if let Ok(value) = std::env::var("NOOKEN_RENDER_NODE")
        && !value.is_empty()
    {
        return forced_node(&value).into_iter().collect();
    }
    let mut nodes = (128..192)
        .filter_map(|minor| {
            let name = format!("renderD{minor}");
            let driver = fs::read_link(Path::new("/sys/class/drm").join(&name).join("device/driver")).ok()?;
            Some((rank(driver.file_name()?.to_str()?)?, Path::new("/dev/dri").join(name)))
        })
        .collect::<Vec<_>>();
    nodes.sort_unstable();
    nodes.into_iter().map(|(_, path)| path).collect()
}

/// Preserve the engine's current EGL client API, draw surface, read surface and context.
/// Godot may render through a different context on this same main thread.
pub(super) struct Binding {
    /// Handle of the previously current display, if any.
    display: egl::types::EGLDisplay,
    /// Previously bound OpenGL, GLES or `OpenVG` client API.
    api: egl::types::EGLenum,
    /// Draw target borrowed from the host.
    draw: egl::types::EGLSurface,
    /// Read target borrowed from the host.
    read: egl::types::EGLSurface,
    /// Thread-local host context, never owned or deleted here.
    context: egl::types::EGLContext,
}

impl Binding {
    /// Load the EGL entry points before taking a snapshot on this thread.
    pub(super) fn save() -> io::Result<Self> {
        make_sure_egl_is_loaded().map_err(driver_error)?;
        // SAFETY: Only the current thread's EGL bindings are queried. No ownership changes.
        unsafe {
            Ok(Self {
                display: egl::GetCurrentDisplay(),
                api: egl::QueryAPI(),
                draw: egl::GetCurrentSurface(egl::DRAW.cast_signed()),
                read: egl::GetCurrentSurface(egl::READ.cast_signed()),
                context: egl::GetCurrentContext(),
            })
        }
    }
}

impl Drop for Binding {
    fn drop(&mut self) {
        // SAFETY: Both displays remain live throughout the call. Release the
        // private context before restoring the caller's API and optional context.
        unsafe {
            let current = egl::GetCurrentDisplay();
            if current != egl::NO_DISPLAY {
                egl::MakeCurrent(current, egl::NO_SURFACE, egl::NO_SURFACE, egl::NO_CONTEXT);
            }
            let bound = egl::BindAPI(self.api);
            if bound == egl::FALSE
                || (self.context != egl::NO_CONTEXT && egl::MakeCurrent(self.display, self.draw, self.read, self.context) == egl::FALSE)
            {
                eprintln!("Failed to restore the host EGL context");
            }
        }
    }
}

/// Keep the renderer's diagnostic text when propagating a driver error.
pub(super) fn driver_error(error: impl std::fmt::Display) -> io::Error {
    io::Error::other(error.to_string())
}

/// EGL is owned by the private, single-threaded display. No context moves to a worker.
pub(super) fn renderer_for(display: &EGLDisplay) -> io::Result<GlesRenderer> {
    let context = EGLContext::new(display).map_err(driver_error)?;
    // SAFETY: The newly allocated context has never been bound on another thread.
    unsafe { GlesRenderer::new(context) }.map_err(driver_error)
}

/// Optional acceleration and protocol state are confined to a single launch.
pub(super) struct Graphics {
    /// No global is added on a display without the corresponding renderer.
    buffers: DmabufState,
    /// The renderer owns its EGL display, which in turn keeps the GBM node open.
    pub(super) renderer: Option<GlesRenderer>,
}

impl Graphics {
    /// Keep software-only deployments fully functional when no usable GPU is present.
    pub(super) fn new(display: &DisplayHandle) -> Self {
        let mut buffers = DmabufState::new();
        for candidate in candidates() {
            match open(&candidate, &mut buffers, display) {
                Ok(renderer) => {
                    return Self {
                        buffers,
                        renderer: Some(renderer),
                    };
                }
                Err(error) => eprintln!("Cannot use {} for private windows: {error}", candidate.display()),
            }
        }
        Self { buffers, renderer: None }
    }
}

impl Drop for Graphics {
    fn drop(&mut self) {
        if self.renderer.is_some() {
            let host_binding = Binding::save().ok();
            drop(self.renderer.take());
            drop(host_binding);
        }
    }
}

/// Probe a particular device before exposing its supported formats to untrusted clients.
fn open(path: &Path, buffers: &mut DmabufState, display: &DisplayHandle) -> io::Result<GlesRenderer> {
    let host_binding = Binding::save()?;
    let _ = &host_binding;
    let node = OpenOptions::new().read(true).write(true).open(path)?;
    let device = node.metadata()?.rdev();
    let native = GbmDevice::new(node)?;
    // SAFETY: This private GBM device is moved to Smithay, which exclusively
    // initializes and terminates its EGL display. Godot owns a different native display.
    let connection = unsafe { EGLDisplay::new(native) }.map_err(driver_error)?;
    let mut renderer = renderer_for(&connection)?;
    let formats = renderer.dmabuf_formats();
    if renderer.is_software() || formats.iter().next().is_none() {
        return Err(io::Error::other("hardware DMA-BUF import is unavailable"));
    }
    crate::frame::accelerated::probe(&mut renderer)?;
    let feedback = DmabufFeedbackBuilder::new(device, formats).build()?;
    buffers.create_global_with_default_feedback::<Shell>(display, &feedback);
    Ok(renderer)
}

impl DmabufHandler for Shell {
    fn dmabuf_state(&mut self) -> &mut DmabufState {
        &mut self.graphics.buffers
    }

    fn dmabuf_imported(&mut self, _: &DmabufGlobal, buffer: Dmabuf, notifier: ImportNotifier) {
        if let Some(renderer) = &mut self.graphics.renderer
            && let Ok(host_binding) = Binding::save()
            && renderer.import_dmabuf(&buffer, None).is_ok()
        {
            let _ = notifier.successful::<Self>();
            drop(host_binding);
        } else {
            notifier.failed();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn render_node_policy_does_not_probe_virtual_or_arbitrary_files() {
        assert!(rank("i915") < rank("nvidia"));
        assert_eq!(rank("vgem"), None);
        assert!(forced_node("/dev/dri/renderD128").is_some());
        for disabled in ["none", "/dev/dri/card0", "/dev/dri/renderD128/../other", "/dev/dri/renderD"] {
            assert!(forced_node(disabled).is_none());
        }
    }
}
