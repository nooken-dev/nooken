use std::{error::Error, fs::File, thread};

use smithay_client_toolkit::{
    compositor::{CompositorHandler, CompositorState},
    output::{OutputHandler, OutputState},
    reexports::{
        calloop::{
            EventLoop,
            channel::{self, Sender},
        },
        calloop_wayland_source::WaylandSource,
    },
    registry::{ProvidesRegistryState, RegistryState},
    registry_handlers,
    seat::{
        Capability, SeatHandler, SeatState,
        keyboard::{KeyEvent, KeyboardHandler, Keysym, Modifiers, RawModifiers},
    },
    session_lock::{
        SessionLock, SessionLockHandler, SessionLockState, SessionLockSurface,
        SessionLockSurfaceConfigure,
    },
    shm::{Shm, ShmHandler, slot::SlotPool},
};
use wayland_client::{
    Connection, QueueHandle,
    globals::registry_queue_init,
    protocol::{wl_keyboard, wl_output, wl_seat, wl_shm, wl_surface},
};
use zeroize::{Zeroize, Zeroizing};

use crate::{
    art::{Art, Prompt},
    auth, route,
};

const PASSWORD_BYTES: usize = 1024;

pub fn supported() -> bool {
    let Ok(connection) = Connection::connect_to_env() else {
        return false;
    };
    let Ok((globals, _)) = registry_queue_init::<App>(&connection) else {
        return false;
    };
    globals.contents().with_list(|items| {
        items
            .iter()
            .any(|item| item.interface == "ext_session_lock_manager_v1")
    })
}

pub fn run() -> Result<(), Box<dyn Error>> {
    let user = auth::user().ok_or("The locker requires an unprivileged login account.")?;
    let policy = auth::policy().ok_or("Install the Puffin Bay PAM policy before locking.")?;
    // This process handles the password. Keep it out of core dumps and ptrace.
    // SAFETY: PR_SET_DUMPABLE takes an integer value and no pointers.
    if unsafe { libc::prctl(libc::PR_SET_DUMPABLE, 0, 0, 0, 0) } != 0 {
        return Err(std::io::Error::last_os_error().into());
    }
    let art = Art::new()?;
    let connection = Connection::connect_to_env()?;
    let (globals, mut queue) = registry_queue_init(&connection)?;
    let qh = queue.handle();
    let mut events = EventLoop::try_new()?;
    let handle = events.handle();
    let (auth_tx, auth_rx) = channel::channel();
    let shm = Shm::bind(&globals, &qh)?;
    let pool = SlotPool::new(256 * 1024, &shm)?;
    let mut app = App {
        registry: RegistryState::new(&globals),
        compositor: CompositorState::bind(&globals, &qh)?,
        outputs: OutputState::new(&globals, &qh),
        seats: SeatState::new(&globals, &qh),
        shm,
        pool,
        art,
        surfaces: Vec::new(),
        keyboards: Vec::new(),
        lock: None,
        ready_file: route::session_file("ready")?,
        password: empty_password(),
        user,
        policy,
        auth_tx,
        prompt: Prompt::Password,
        caps: false,
        secured: false,
        done: false,
    };
    // Collect the initial outputs and seat capabilities before requesting a lock.
    queue.roundtrip(&mut app)?;
    if app.keyboards.is_empty() {
        return Err("The Wayland session has no keyboard seat.".into());
    }
    app.lock = Some(SessionLockState::new(&globals, &qh).lock(&qh)?);
    for output in app.outputs.outputs().collect::<Vec<_>>() {
        app.add_output(output, &qh);
    }
    handle.insert_source(auth_rx, |event, _, app: &mut App| match event {
        channel::Event::Msg(true) if app.secured => {
            if let Some(lock) = app.lock.take() {
                lock.unlock();
            }
            app.done = true;
        }
        channel::Event::Msg(_) => {
            app.prompt = Prompt::Rejected;
            app.redraw(&qh);
        }
        channel::Event::Closed => {}
    })?;
    WaylandSource::new(connection.clone(), queue).insert(handle)?;
    while !app.done {
        events.dispatch(None, &mut app)?;
    }
    if !app.secured {
        return Err("The compositor did not grant a session lock.".into());
    }
    // Ensure the compositor processes unlock_and_destroy before we disconnect.
    connection.roundtrip()?;
    Ok(())
}

struct Surface {
    output: wl_output::WlOutput,
    surface: SessionLockSurface,
    size: (u32, u32),
    scale: i32,
    backdrop: Option<tiny_skia::Pixmap>,
    pending_frame: bool,
    dirty: bool,
}

struct App {
    registry: RegistryState,
    compositor: CompositorState,
    outputs: OutputState,
    seats: SeatState,
    shm: Shm,
    pool: SlotPool,
    art: Art,
    surfaces: Vec<Surface>,
    keyboards: Vec<(wl_seat::WlSeat, wl_keyboard::WlKeyboard)>,
    lock: Option<SessionLock>,
    ready_file: File,
    password: Zeroizing<Vec<u8>>,
    user: String,
    policy: &'static str,
    auth_tx: Sender<bool>,
    prompt: Prompt,
    caps: bool,
    secured: bool,
    done: bool,
}

fn empty_password() -> Zeroizing<Vec<u8>> {
    Zeroizing::new(Vec::with_capacity(PASSWORD_BYTES))
}

impl App {
    fn add_output(&mut self, output: wl_output::WlOutput, qh: &QueueHandle<Self>) {
        let Some(lock) = &self.lock else { return };
        if self.surfaces.iter().any(|entry| entry.output == output) {
            return;
        }
        let scale = self
            .outputs
            .info(&output)
            .map_or(1, |info| info.scale_factor.max(1));
        let surface = self.compositor.create_surface(qh);
        let surface = lock.create_lock_surface(surface, &output, qh);
        self.surfaces.push(Surface {
            output,
            surface,
            scale,
            size: (0, 0),
            backdrop: None,
            pending_frame: false,
            dirty: true,
        });
    }

    fn redraw(&mut self, qh: &QueueHandle<Self>) {
        for entry in &mut self.surfaces {
            entry.dirty = true;
        }
        for index in 0..self.surfaces.len() {
            self.draw(index, qh);
        }
    }

    fn draw(&mut self, index: usize, qh: &QueueHandle<Self>) {
        let entry = &mut self.surfaces[index];
        let (width, height) = entry.size;
        if width == 0 || height == 0 || !entry.dirty || entry.pending_frame {
            return;
        }
        // Bound the backing buffer while still supporting high-density displays.
        let mut scale = entry.scale.clamp(1, 4) as u32;
        while scale > 1
            && u64::from(width) * u64::from(height) * u64::from(scale * scale) > 32_000_000
        {
            scale -= 1;
        }
        let Some(w) = width.checked_mul(scale).filter(|w| *w <= 32_768) else {
            return;
        };
        let Some(h) = height
            .checked_mul(scale)
            .filter(|h| u64::from(*h) * u64::from(w) <= 64_000_000)
        else {
            return;
        };
        let artwork = entry
            .backdrop
            .take()
            .or_else(|| self.art.backdrop(w, h, scale as f32));
        let Some(artwork) = artwork else { return };
        let mut canvas = artwork.clone();
        entry.backdrop = Some(artwork);
        let count = self
            .password
            .iter()
            .filter(|byte| **byte & 0xc0 != 0x80)
            .count();
        self.art
            .prompt(&mut canvas, scale as f32, self.prompt, count, self.caps);
        let Ok((buffer, pixels)) =
            self.pool
                .create_buffer(w as i32, h as i32, (4 * w) as i32, wl_shm::Format::Xrgb8888)
        else {
            return;
        };
        for (bgrx, rgba) in pixels
            .chunks_exact_mut(4)
            .zip(canvas.data().chunks_exact(4))
        {
            bgrx.copy_from_slice(&[rgba[2], rgba[1], rgba[0], 255]);
        }
        let surface = entry.surface.wl_surface();
        surface.set_buffer_scale(scale as i32);
        if buffer.attach_to(surface).is_err() {
            return;
        }
        surface.damage_buffer(0, 0, w as i32, h as i32);
        surface.frame(qh, surface.clone());
        surface.commit();
        entry.pending_frame = true;
        entry.dirty = false;
    }

    fn clear_password(&mut self) {
        self.password.zeroize();
    }

    fn submit(&mut self, qh: &QueueHandle<Self>) {
        if self.password.is_empty() {
            return;
        }
        let password = std::mem::replace(&mut self.password, empty_password());
        let (user, policy, send) = (self.user.clone(), self.policy, self.auth_tx.clone());
        self.prompt = Prompt::Checking;
        if thread::Builder::new()
            .spawn(move || {
                let _ = send.send(auth::authenticate(policy, &user, password));
            })
            .is_err()
        {
            self.prompt = Prompt::Rejected;
        }
        self.redraw(qh);
    }
}

impl SessionLockHandler for App {
    fn locked(&mut self, _: &Connection, _: &QueueHandle<Self>, _: SessionLock) {
        self.secured = true;
        // The protocol confirms every output is covered before notifying us.
        // Keep the readiness lock held until the process finishes unlocking.
        let _ = self.ready_file.try_lock();
    }

    fn finished(&mut self, _: &Connection, _: &QueueHandle<Self>, lock: SessionLock) {
        if self.secured {
            lock.unlock();
        }
        self.lock = None;
        self.done = true;
    }

    fn configure(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        surface: SessionLockSurface,
        configure: SessionLockSurfaceConfigure,
        _: u32,
    ) {
        if let Some(index) = self
            .surfaces
            .iter()
            .position(|entry| entry.surface.wl_surface() == surface.wl_surface())
        {
            let entry = &mut self.surfaces[index];
            entry.size = configure.new_size;
            entry.backdrop = None;
            entry.pending_frame = false;
            entry.dirty = true;
            self.draw(index, qh);
        }
    }
}

impl OutputHandler for App {
    fn output_state(&mut self) -> &mut OutputState {
        &mut self.outputs
    }
    fn new_output(&mut self, _: &Connection, qh: &QueueHandle<Self>, output: wl_output::WlOutput) {
        self.add_output(output, qh);
    }
    fn update_output(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_output::WlOutput) {}
    fn output_destroyed(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        output: wl_output::WlOutput,
    ) {
        self.surfaces.retain(|entry| entry.output != output);
    }
}

impl CompositorHandler for App {
    fn scale_factor_changed(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        surface: &wl_surface::WlSurface,
        scale: i32,
    ) {
        if let Some(index) = self
            .surfaces
            .iter()
            .position(|entry| entry.surface.wl_surface() == surface)
        {
            let entry = &mut self.surfaces[index];
            entry.scale = scale;
            entry.backdrop = None;
            entry.dirty = true;
            self.draw(index, qh);
        }
    }
    fn transform_changed(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: wl_output::Transform,
    ) {
    }
    fn frame(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        surface: &wl_surface::WlSurface,
        _: u32,
    ) {
        if let Some(index) = self
            .surfaces
            .iter()
            .position(|entry| entry.surface.wl_surface() == surface)
        {
            self.surfaces[index].pending_frame = false;
            self.draw(index, qh);
        }
    }
    fn surface_enter(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: &wl_output::WlOutput,
    ) {
    }
    fn surface_leave(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_surface::WlSurface,
        _: &wl_output::WlOutput,
    ) {
    }
}

impl SeatHandler for App {
    fn seat_state(&mut self) -> &mut SeatState {
        &mut self.seats
    }
    fn new_seat(&mut self, _: &Connection, _: &QueueHandle<Self>, _: wl_seat::WlSeat) {}
    fn new_capability(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        seat: wl_seat::WlSeat,
        capability: Capability,
    ) {
        if capability == Capability::Keyboard
            && let Ok(keyboard) = self.seats.get_keyboard(qh, &seat, None)
        {
            self.keyboards.push((seat, keyboard));
        }
    }
    fn remove_capability(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        seat: wl_seat::WlSeat,
        capability: Capability,
    ) {
        if capability == Capability::Keyboard {
            self.remove_seat_from_input(qh, &seat);
        }
    }
    fn remove_seat(&mut self, _: &Connection, qh: &QueueHandle<Self>, seat: wl_seat::WlSeat) {
        self.remove_seat_from_input(qh, &seat);
    }
}

impl App {
    fn remove_seat_from_input(&mut self, qh: &QueueHandle<Self>, seat: &wl_seat::WlSeat) {
        self.keyboards.retain(|(owner, keyboard)| {
            if owner != seat {
                return true;
            }
            if keyboard.version() >= 3 {
                keyboard.release();
            }
            false
        });
        self.clear_password();
        self.redraw(qh);
    }
}

use wayland_client::Proxy;

impl KeyboardHandler for App {
    fn enter(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: &wl_surface::WlSurface,
        _: u32,
        _: &[u32],
        _: &[Keysym],
    ) {
    }
    fn leave(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: &wl_surface::WlSurface,
        _: u32,
    ) {
        self.clear_password();
        self.redraw(qh);
    }
    fn press_key(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: u32,
        mut event: KeyEvent,
    ) {
        if !self.secured || self.prompt == Prompt::Checking {
            event.utf8.zeroize();
            return;
        }
        match event.keysym {
            Keysym::Return | Keysym::KP_Enter => self.submit(qh),
            Keysym::Escape => {
                self.clear_password();
                self.prompt = Prompt::Password;
            }
            Keysym::BackSpace => {
                if let Some(index) = self.password.iter().rposition(|byte| byte & 0xc0 != 0x80) {
                    self.password[index..].zeroize();
                    self.password.truncate(index);
                }
            }
            _ => {
                if let Some(text) = &event.utf8
                    && self.password.len() + text.len() <= PASSWORD_BYTES
                    && !text.chars().any(char::is_control)
                {
                    self.password.extend_from_slice(text.as_bytes());
                    self.prompt = Prompt::Password;
                }
            }
        }
        event.utf8.zeroize();
        self.redraw(qh);
    }
    fn repeat_key(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: u32,
        _: KeyEvent,
    ) {
    }
    fn release_key(
        &mut self,
        _: &Connection,
        _: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: u32,
        _: KeyEvent,
    ) {
    }
    fn update_modifiers(
        &mut self,
        _: &Connection,
        qh: &QueueHandle<Self>,
        _: &wl_keyboard::WlKeyboard,
        _: u32,
        mods: Modifiers,
        _: RawModifiers,
        _: u32,
    ) {
        self.caps = mods.caps_lock;
        self.redraw(qh);
    }
}

impl ProvidesRegistryState for App {
    fn registry(&mut self) -> &mut RegistryState {
        &mut self.registry
    }
    registry_handlers![OutputState, SeatState];
}

impl ShmHandler for App {
    fn shm_state(&mut self) -> &mut Shm {
        &mut self.shm
    }
}

smithay_client_toolkit::delegate_compositor!(App);
smithay_client_toolkit::delegate_keyboard!(App);
smithay_client_toolkit::delegate_output!(App);
smithay_client_toolkit::delegate_registry!(App);
smithay_client_toolkit::delegate_seat!(App);
smithay_client_toolkit::delegate_session_lock!(App);
smithay_client_toolkit::delegate_shm!(App);
