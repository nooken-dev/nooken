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
    browser: web::Browser,
    library: reader::Reader,
    display: display::Display,
    photo: display::Display,
    desk: workbench::Workbench,
    t3_dock: t3::Dock,
    spatial_desktop: desktop::Desktop,
    watch: system_watch::Watch,
    root: PathBuf,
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
    #[func]
    fn catalog(&self) -> GString {
        GString::from(layout::CATALOG.as_str())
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
        self.land
            .can_stand(&area.to_string(), glam::Vec2::new(at.x, at.y), radius)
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
    fn request_path(
        &mut self,
        area: GString,
        from: Vector2,
        to: Vector2,
        radius: f32,
        coast: PackedVector2Array,
    ) {
        let boundary = coast
            .as_slice()
            .iter()
            .map(|p| glam::Vec2::new(p.x, p.y))
            .collect();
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
    fn request_approach(
        &mut self,
        area: GString,
        from: Vector2,
        id: GString,
        point: Vector2,
        radius: f32,
        coast: PackedVector2Array,
    ) {
        self.land.request_approach(
            &area.to_string(),
            glam::Vec2::new(from.x, from.y),
            &id.to_string(),
            glam::Vec2::new(point.x, point.y),
            radius,
            coast
                .as_slice()
                .iter()
                .map(|p| glam::Vec2::new(p.x, p.y))
                .collect(),
        );
    }
    #[func]
    fn poll_path(&mut self) -> Variant {
        let Some(path) = self.land.poll_path() else {
            return Variant::nil();
        };
        let points = path
            .into_iter()
            .map(|p| Vector2::new(p.x, p.y))
            .collect::<Vec<_>>();
        PackedVector2Array::from(points.as_slice()).to_variant()
    }
    #[func]
    fn worker_path(
        &mut self,
        area: GString,
        from: Vector2,
        to: Vector2,
        radius: f32,
        coast: PackedVector2Array,
    ) -> Variant {
        self.land.request_worker_path(
            &area.to_string(),
            glam::Vec2::new(from.x, from.y),
            glam::Vec2::new(to.x, to.y),
            radius,
            coast
                .as_slice()
                .iter()
                .map(|p| glam::Vec2::new(p.x, p.y))
                .collect(),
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
            return answer(Err(
                "This preference group requires a synchronous write.".into()
            ));
        };
        answer(
            writer
                .start(root, group, body.to_string())
                .map(|()| json!({"ok":true})),
        )
    }
    #[func]
    fn poll_preferences(&mut self, key: GString) -> GString {
        self.preference_writer(&key.to_string())
            .and_then(|(writer, _)| writer.poll())
            .map(|result| answer(result.map(|()| json!({"ok":true}))))
            .unwrap_or_default()
    }

    fn preference_writer(
        &mut self,
        group: &str,
    ) -> Option<(&mut save::PreferenceWriter, &'static str)> {
        match group {
            "settings" => Some((&mut self.settings_writer, "settings")),
            "projects" => Some((&mut self.projects_writer, "projects")),
            _ => None,
        }
    }
    #[func]
    fn setup_info(&self) -> GString {
        answer(Ok(
            json!({"apps":codex::installed(),"studio":self.root.join("Studio")}),
        ))
    }
    #[func]
    fn start(&mut self, job: GString, params: GString) -> GString {
        let data = serde_json::from_str(&params.to_string()).unwrap_or(Value::Null);
        let job = job.to_string();
        #[cfg(target_os = "linux")]
        if job == "clipboard_host" {
            return answer(self.tasks.paste_windows(
                &self.root,
                self.spatial_desktop.windows_clipboard(),
                data["preview"] == true,
            ));
        }
        answer(self.tasks.start(&self.root, job, data))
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
        answer(jobs::folder(&self.root, &args).and_then(|p| codex::launch(&app.to_string(), &p)))
    }
    #[func]
    fn desktop_command(
        &mut self,
        game: i64,
        action: GString,
        slot: i64,
        argument: GString,
    ) -> GString {
        answer(
            self.spatial_desktop
                .command(game, &action.to_string(), slot, &argument.to_string()),
        )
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
        self.spatial_desktop
            .agent_preview(&token.to_string(), previous)
    }
    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_share_ready(&mut self, token: GString, id: i64) -> bool {
        self.spatial_desktop.share_ready(&token.to_string(), id)
    }
    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_share_frame(
        &mut self,
        token: GString,
        id: i64,
        width: i32,
        height: i32,
        data: PackedByteArray,
    ) -> bool {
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
    fn desktop_drag_file(&mut self, slot: i64, release: bool) -> bool {
        self.spatial_desktop.drag_file(slot, release)
    }
    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_poll_file_drop(&mut self) -> Variant {
        self.spatial_desktop.poll_file_drop()
    }
    #[cfg(target_os = "linux")]
    #[func]
    fn desktop_clipboard_generation(&self) -> i64 {
        self.spatial_desktop.clipboard_generation() as i64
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
        self.spatial_desktop
            .pointer(slot, code, at.x, at.y, buttons)
    }
    #[cfg(target_os = "macos")]
    #[func]
    fn desktop_scroll(&mut self, slot: i64, at: Vector2i, delta: Vector2i, mods: i32) -> bool {
        self.spatial_desktop.scroll(slot, at, delta, mods)
    }
    #[func]
    fn desktop_key(
        &mut self,
        slot: i64,
        key: i32,
        unicode: i32,
        down: bool,
        modifiers: i32,
        echo: bool,
    ) -> bool {
        self.spatial_desktop
            .key(slot, key, unicode, down, modifiers, echo)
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
        answer(
            self.movie
                .command(&self.root, &cmd.to_string(), &param.to_string()),
        )
    }
    #[func]
    fn frame(&self) -> PackedByteArray {
        self.movie.take_frame(|s| PackedByteArray::from(s))
    }
    #[func]
    fn editor(&mut self, hwnd: i64, cmd: GString, param: GString, area: Rect2i) -> GString {
        answer(self.desk.command(
            &self.root,
            hwnd,
            &cmd.to_string(),
            &param.to_string(),
            [area.position.x, area.position.y, area.size.x, area.size.y],
        ))
    }
    #[func]
    fn send_screen(&mut self, source: GString) -> GString {
        let dest = match source.to_string().as_str() {
            "browser" => self.browser.presented_view(),
            "editor" => self.desk.presented_view(),
            _ => None,
        };
        answer(self.display.submit(dest))
    }
    #[func]
    fn read_screen(&mut self) -> PackedByteArray {
        PackedByteArray::from(self.display.poll().as_slice())
    }
    // Full-size crops use a separate receiver so a desk mirror can never
    // consume the user's photo and a preview can never contain another view.
    #[func]
    fn web_photo(&mut self, corner: GString, id: i64, url: GString) -> GString {
        let view = self
            .browser
            .photo_view(&corner.to_string(), id, &url.to_string());
        answer(self.photo.photograph(view))
    }
    #[func]
    fn read_photo(&mut self) -> PackedByteArray {
        PackedByteArray::from(self.photo.poll().as_slice())
    }
    #[func]
    fn cancel_photo(&mut self) {
        self.photo.cancel();
    }
    #[func]
    fn print_photo(&mut self, name: GString, size: Vector2i, rgb: PackedByteArray) -> GString {
        answer(self.tasks.print_photo(
            &self.root,
            name.to_string(),
            [size.x, size.y],
            rgb.as_slice(),
        ))
    }
    #[func]
    fn reader(&mut self, hwnd: i64, cmd: GString, param: GString, area: Rect2i) -> GString {
        answer(self.library.command(
            &self.root,
            hwnd,
            &cmd.to_string(),
            &param.to_string(),
            [area.position.x, area.position.y, area.size.x, area.size.y],
        ))
    }
    #[func(gd_self)]
    fn handoff(this: Gd<Self>, mode: GString, assets: GString) -> GString {
        // End the instance borrow before the Windows drag loop dispatches messages.
        let root = this.bind().root.clone();
        answer(handoff::send(&root, &mode.to_string(), &assets.to_string()))
    }
    #[func]
    fn web(&mut self, hwnd: i64, cmd: GString, param: GString, area: Rect2i) -> GString {
        answer(self.browser.command(
            &self.root,
            hwnd,
            &cmd.to_string(),
            &param.to_string(),
            [area.position.x, area.position.y, area.size.x, area.size.y],
        ))
    }
}
