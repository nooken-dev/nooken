use godot::prelude::*;
use serde_json::{Value, json};
use std::path::PathBuf;
struct GameOS;
// SAFETY: all Godot and WebView2 objects stay on the main game thread.
// Worker threads communicate through owned data and channels.
#[gdextension]
unsafe impl ExtensionLibrary for GameOS {}

fn answer(r: Result<Value, String>) -> GString {
    GString::from(
        match r {
            Ok(v) => v.to_string(),
            Err(e) => json!({"error":e}).to_string(),
        }
        .as_str(),
    )
}

#[derive(GodotClass)]
#[class(base=RefCounted,init)]
struct IslandBridge {
    base: Base<RefCounted>,
    t3_dock: t3::Dock,
    spatial_desktop: desktop::Desktop,
    watch: system_watch::Watch,
    #[cfg(target_os = "linux")]
    lock_watch: system::LockWatch,
    root: PathBuf,
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    companion: managed_companion::Companion,
    tasks: jobs::Jobs,
    movie: media::Media,
    land: layout::Layout,
    // Finish preference writes before releasing the profile lock.
    settings_writer: save::PreferenceWriter,
    projects_writer: save::PreferenceWriter,
    lock: Option<std::fs::File>,
}

#[godot_api]
impl IslandBridge {
    #[cfg(target_os = "linux")]
    #[func(gd_self)]
    fn serve_presenter(this: Gd<Self>, inbox: Gd<RefCounted>) -> i32 {
        match presenter::run(this, inbox) {
            Ok(()) => 0,

            Err(error) => {

                godot_error!("WSL presenter failed: {error}");

                1

            }
        }
    }

    #[func]
    fn configure(&mut self, dir: GString) -> GString {
        if self.lock.is_some() {
            return answer(Err("The island is already configured.".into()));
        }

        let root = PathBuf::from(dir.to_string());

        answer(save::lock(&root).map(|file| {

            #[cfg(target_os = "linux")]
            self.spatial_desktop.set_root(&root);
            self.root = root;
            self.lock = Some(file);

            json!({"ready":true})

        }))
    }

    #[func]
    fn system_vitals(&mut self) -> GString {
        answer(Ok(self.watch.poll(&self.root)))
    }

    #[func]
    fn stop_system_vitals(&mut self) {
        self.watch.stop();
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn session_lock_state(&mut self, unfocused: bool) -> i32 {
        self.lock_watch.state(unfocused)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn session_lock_render_idle(&mut self) {
        self.lock_watch.render_idle();
    }

    #[func]
    fn catalog(&self) -> GString {
        match layout::location_catalog::catalog(&self.root) {
            Ok(catalog) => GString::from(catalog.as_str()),
            Err(error) => answer(Err(error)),
        }
    }

    #[func]
    fn install_location_layout(&self, data: GString) -> GString {
        if self.lock.is_none() {
            return answer(Err("Configure an island before installing a location.".into()));
        }

        answer(layout::location_catalog::install(&self.root, data.to_string().as_bytes()))
    }

    #[func]
    fn uid(&self) -> GString {
        GString::from(uuid::Uuid::new_v4().simple().to_string().as_str())
    }

    #[func]
    fn load_island(&mut self) -> GString {
        answer(self.land.read(&self.root))
    }

    #[func]
    fn change(&mut self, patch: GString, commit: bool) -> GString {
        answer(self.land.apply(&self.root, &patch.to_string(), commit))
    }

    #[func]
    fn home_plots(&self, area: GString, at: Vector2, yaw: f32) -> PackedVector2Array {
        self.land
            .home_plots(&area.to_string(), glam::Vec2::new(at.x, at.y), yaw)
            .into_iter()
            .map(|v| Vector2::new(v.x, v.y))
            .collect()
    }

    #[func]
    fn can_stand(&self, area: GString, at: Vector2, radius: f32) -> bool {
        self.land.can_stand(&area.to_string(), glam::Vec2::new(at.x, at.y), radius)
    }

    #[func]
    fn clearance_support(points: PackedVector3Array, axis: Vector3, initial: f64) -> f64 {
        let mut far = initial;

        for vertex in points.as_slice() {

            // Use the engine's Vector3.dot rounding and maxf's right operand on ties or NaN.
            let projection = godot::builtin::inner::InnerVector3::from_outer(vertex).dot(axis);

            far = if far > projection { far } else { projection };

        }

        far
    }

    #[func]
    fn walk(&self, area: GString, from: Vector2, delta: Vector2, radius: f32) -> Vector2 {
        let p = self.land.walk(
            &area.to_string(),
            glam::Vec2::new(from.x, from.y),
            glam::Vec2::new(delta.x, delta.y),
            radius,
        );

        Vector2::new(p.x, p.y)
    }

    #[func]
    fn request_path(&mut self, area: GString, from: Vector2, to: Vector2, radius: f32, coast: PackedVector2Array) {
        let boundary = coast.as_slice().iter().map(|p| glam::Vec2::new(p.x, p.y)).collect();

        self.land.request_path(
            &area.to_string(),
            glam::Vec2::new(from.x, from.y),
            glam::Vec2::new(to.x, to.y),
            radius,
            boundary,
        );
    }

    #[func]
    fn in_reach(&self, area: GString, from: Vector2, id: GString, point: Vector2) -> bool {
        self.land.in_reach(
            &area.to_string(),
            glam::Vec2::new(from.x, from.y),
            &id.to_string(),
            glam::Vec2::new(point.x, point.y),
        )
    }

    #[func]
    fn request_approach(&mut self, area: GString, from: Vector2, id: GString, point: Vector2, radius: f32, coast: PackedVector2Array) {
        self.land.request_approach(
            &area.to_string(),
            glam::Vec2::new(from.x, from.y),
            &id.to_string(),
            glam::Vec2::new(point.x, point.y),
            radius,
            coast.as_slice().iter().map(|p| glam::Vec2::new(p.x, p.y)).collect(),
        );
    }

    #[func]
    fn poll_path(&mut self) -> Variant {
        let Some(path) = self.land.poll_path() else {
            return Variant::nil();
        };

        let points = path.into_iter().map(|p| Vector2::new(p.x, p.y)).collect::<Vec<_>>();

        PackedVector2Array::from(points.as_slice()).to_variant()
    }

    #[func]
    fn worker_path(&mut self, area: GString, from: Vector2, to: Vector2, radius: f32, coast: PackedVector2Array) -> Variant {
        self.land.request_worker_path(
            &area.to_string(),
            glam::Vec2::new(from.x, from.y),
            glam::Vec2::new(to.x, to.y),
            radius,
            coast.as_slice().iter().map(|p| glam::Vec2::new(p.x, p.y)).collect(),
        );
        self.poll_worker_path()
    }

    #[func]
    fn poll_worker_path(&mut self) -> Variant {
        let Some(path) = self.land.poll_worker_path() else {
            return Variant::nil();
        };

        let points: PackedVector2Array = path.into_iter().map(|p| Vector2::new(p.x, p.y)).collect();

        points.to_variant()
    }

    #[func]
    fn cancel_path(&mut self) {
        self.land.cancel_path();
    }

    #[func]
    fn prefs(&mut self, key: GString, body: GString) -> GString {
        let key = key.to_string();

        if let Some((writer, _)) = self.preference_writer(&key)
            && let Err(error) = writer.finish()
        {
            godot_error!("Couldn’t save {key}. {error}");
        }

        answer(save::prefs(&self.root, &key, &body.to_string()))
    }

    #[func]
    fn write_preferences(&mut self, key: GString, body: GString) -> GString {
        if self.lock.is_none() {
            return answer(Err("Open the island before saving preferences.".into()));
        }

        let root = self.root.clone();

        let Some((writer, group)) = self.preference_writer(&key.to_string()) else {
            return answer(Err("This preference group requires a synchronous write.".into()));
        };

        answer(writer.start(root, group, body.to_string()).map(|()| json!({"ok":true})))
    }

    #[func]
    fn poll_preferences(&mut self, key: GString) -> GString {
        self.preference_writer(&key.to_string())
            .and_then(|(writer, _)| writer.poll())
            .map(|result| answer(result.map(|()| json!({"ok":true}))))
            .unwrap_or_default()
    }

    fn preference_writer(&mut self, group: &str) -> Option<(&mut save::PreferenceWriter, &'static str)> {
        match group {
            "settings" => Some((&mut self.settings_writer, "settings")),
            "projects" => Some((&mut self.projects_writer, "projects")),
            _ => None,
        }
    }

    #[func]
    fn setup_info(&self) -> GString {
        answer(Ok(json!({"apps":host_apps::installed(),"studio":self.root.join("Studio")})))
    }

    /// Metadata for a curated native companion on a supported target.
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    #[func]
    fn companion_describe(&self, companion_id: GString, plugin_id: GString) -> GString {
        answer(managed_companion::Companion::describe(
            &companion_id.to_string(),
            &plugin_id.to_string(),
        ))
    }

    /// Checks the compiled-in companion and plugin identities.
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    #[func]
    fn companion_supported(&self, companion_id: GString, plugin_id: GString) -> bool {
        managed_companion::Companion::supported(&companion_id.to_string(), &plugin_id.to_string())
    }

    /// Queues a download and verification for a reviewed plugin ZIP.
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    #[func]
    fn companion_provision(&mut self, companion_id: GString, plugin_id: GString, package_sha256: GString) -> GString {
        if self.lock.is_none() {
            return answer(Err("Open an island profile to install its companion.".into()));
        }

        answer(self.companion.provision(
            &mut self.tasks,
            &self.root,
            &companion_id.to_string(),
            &plugin_id.to_string(),
            &package_sha256.to_string(),
        ))
    }

    /// Queues verification and launch of an already installed companion.
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    #[func]
    fn companion_start(&mut self, companion_id: GString, plugin_id: GString, package_sha256: GString) -> GString {
        if self.lock.is_none() {
            return answer(Err("Open an island profile to start its companion.".into()));
        }

        answer(self.companion.start(
            &mut self.tasks,
            &self.root,
            &companion_id.to_string(),
            &plugin_id.to_string(),
            &package_sha256.to_string(),
        ))
    }

    /// Reads state for the approved ZIP without starting or downloading the companion.
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    #[func]
    fn companion_status(&self, companion_id: GString, plugin_id: GString, package_sha256: GString) -> GString {
        let status = if self.lock.is_none() {
            Err("Open an island profile to check its companion.".into())
        } else {
            self.companion.status(
                &self.root,
                &companion_id.to_string(),
                &plugin_id.to_string(),
                &package_sha256.to_string(),
            )
        };

        answer(Ok(status.unwrap_or_else(|error| json!({"status":"error","error":error}))))
    }

    /// Stops only the companion owned by this bridge and profile.
    #[cfg(all(target_os = "linux", target_arch = "x86_64"))]
    #[func]
    fn companion_stop(&mut self, plugin_id: GString) -> GString {
        answer(self.companion.stop(&plugin_id.to_string()))
    }

    #[func]
    fn start(&mut self, job: GString, params: GString) -> GString {
        let data = serde_json::from_str(&params.to_string()).unwrap_or(Value::Null);
        let job = job.to_string();

        #[cfg(target_os = "linux")]
        if job == "clipboard_host" {
            return answer(
                self.tasks
                    .paste_windows(&self.root, self.spatial_desktop.windows_clipboard(), data["preview"] == true),
            );
        }

        match self.tasks.start(&self.root, job, data) {
            Err(error) if error == jobs::BUSY => answer(Ok(json!({"error":error,"busy":true}))),
            result => answer(result),
        }
    }

    #[func]
    fn cancel(&mut self, id: i64) {
        self.tasks.cancel(id as u64)
    }

    #[func]
    fn poll(&mut self) -> GString {
        answer(Ok(self.tasks.poll()))
    }

    #[func]
    fn launch(&self, app: GString, project: GString) -> GString {
        let args = json!({"project":project.to_string()});

        answer(jobs::folder(&self.root, &args).and_then(|p| host_apps::launch(&app.to_string(), &p)))
    }

    #[func]
    fn desktop_command(&mut self, game: i64, action: GString, slot: i64, argument: GString) -> GString {
        answer(self.spatial_desktop.command(game, &action.to_string(), slot, &argument.to_string()))
    }

    #[func]
    fn desktop_frame(&mut self, slot: i64) -> VarArray {
        self.spatial_desktop.frame(slot)
    }

    #[cfg(any(target_os = "linux", target_os = "macos"))]
    #[func]
    fn desktop_texture_frame(&mut self, slot: i64, previous: i64) -> VarArray {
        self.spatial_desktop.texture_frame(slot, previous)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_agent_preview(&self, token: GString, previous: i64) -> VarArray {
        self.spatial_desktop.agent_preview(&token.to_string(), previous)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_share_ready(&mut self, token: GString, id: i64) -> bool {
        self.spatial_desktop.share_ready(&token.to_string(), id)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_share_frame(&mut self, token: GString, id: i64, width: i32, height: i32, data: PackedByteArray) -> bool {
        self.spatial_desktop
            .share_frame(&token.to_string(), id, width, height, data.as_slice())
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn set_app_theme(&mut self, theme: GString) -> GString {
        answer(self.spatial_desktop.set_app_theme(&theme.to_string()))
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_present(&mut self, slot: i64, size: Vector2i) -> i64 {
        self.spatial_desktop.present(slot, size)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_hover(&mut self, slot: i64, at: Vector2i) -> bool {
        self.spatial_desktop.hover(slot, at)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_drag_image(&mut self, slot: i64, known: i64) -> Variant {
        self.spatial_desktop.drag_image(slot, known)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_drag_to(&mut self, slot: i64, target: i64, at: Vector2i, release: bool) -> i32 {
        self.spatial_desktop.drag_to(slot, target, at, release)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_drag_over_island(&mut self, slot: i64) -> bool {
        self.spatial_desktop.drag_over_island(slot)
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_drop_on_island(&mut self, slot: i64) -> GString {
        match self.spatial_desktop.drop_on_island(slot) {
            Some(source) => answer(self.tasks.import_drop(&self.root, source)),
            None => GString::new(),
        }
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_finish_island_drop(&mut self) {
        self.spatial_desktop.finish_island_drop();
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_clipboard_generation(&self) -> i64 {
        self.spatial_desktop.clipboard_generation() as i64
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_plugin_copy(&mut self) -> GString {
        answer(
            self.spatial_desktop
                .request_plugin_copy()
                .and_then(|source| self.tasks.paste(&self.root, source)),
        )
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_paste(&mut self) -> GString {
        answer(
            self.spatial_desktop
                .request_paste()
                .and_then(|source| self.tasks.paste(&self.root, source)),
        )
    }

    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_cursor(&mut self, slot: i64, known: i64) -> Variant {
        self.spatial_desktop.cursor(slot, known)
    }

    #[func]
    fn desktop_pointer(&mut self, slot: i64, code: i32, at: Vector2i, buttons: i32) -> bool {
        self.spatial_desktop.pointer(slot, code, at.x, at.y, buttons)
    }

    #[cfg(target_os = "macos")]
    #[func]
    fn desktop_scroll(&mut self, slot: i64, at: Vector2i, delta: Vector2i, mods: i32) -> bool {
        self.spatial_desktop.scroll(slot, at, delta, mods)
    }

    // Bit 16 of mods marks touchpad travel; a zero delta then means lift-off.
    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_scroll(&mut self, slot: i64, at: Vector2i, delta: Vector2i, mods: i32) -> bool {
        self.spatial_desktop
            .scroll(slot, at.x, at.y, delta.x as f64, delta.y as f64, mods & 16 != 0)
    }

    #[func]
    fn desktop_key(&mut self, slot: i64, key: i32, unicode: i32, down: bool, modifiers: i32, echo: bool) -> bool {
        self.spatial_desktop.key(slot, key, unicode, down, modifiers, echo)
    }

    #[func]
    fn desktop_text(&mut self, slot: i64, text: GString) -> bool {
        self.spatial_desktop.text(slot, &text.to_string())
    }

    // Godot consumes the packed buffer directly, with no PNG or JSON step.
    #[func]
    fn app_frame(&mut self) -> VarArray {
        let Some((width, height, data)) = self.t3_dock.frame() else {
            return VarArray::default();
        };

        let pixels = PackedByteArray::from(data.as_slice());

        varray![Vector2i::new(width, height), &pixels]
    }

    #[func]
    fn app_pointer(&mut self, event: i32, point: Vector2i, keys: i32) -> bool {
        self.t3_dock.pointer(event, point.x, point.y, keys)
    }

    #[func]
    fn t3_window(&mut self, hwnd: i64, cmd: GString, selection: GString, area: Rect2i) -> GString {
        answer(self.t3_dock.command(
            hwnd,
            &cmd.to_string(),
            &selection.to_string(),
            [area.position.x, area.position.y, area.size.x, area.size.y],
        ))
    }

    #[func]
    fn media(&mut self, cmd: GString, param: GString) -> GString {
        answer(self.movie.command(&self.root, &cmd.to_string(), &param.to_string()))
    }

    #[func]
    fn frame(&self) -> PackedByteArray {
        self.movie.take_frame(|s| PackedByteArray::from(s))
    }

    #[func]
    fn print_photo(&mut self, name: GString, size: Vector2i, rgb: PackedByteArray) -> GString {
        answer(
            self.tasks
                .print_photo(&self.root, name.to_string(), [size.x, size.y], rgb.as_slice()),
        )
    }

    #[func(gd_self)]
    fn handoff(this: Gd<Self>, mode: GString, assets: GString) -> GString {
        // End the instance borrow before the Windows drag loop dispatches messages.
        let root = this.bind().root.clone();

        answer(handoff::send(&root, &mode.to_string(), &assets.to_string()))
    }
}
