use bevy_egui::egui::{self, *};


pub const INK: Color32 = Color32::from_rgb(25,30,31);
pub const TEAL: Color32 = Color32::from_rgb(50,84,81);
pub const MIST: Color32 = Color32::from_rgb(222,238,229);
pub const GOLD: Color32 = Color32::from_rgb(223,188,135);
pub const PAPER: Color32 = Color32::from_rgb(255,252,243);
pub const SAND: Color32 = Color32::from_rgb(244,240,226);
pub const MUTED: Color32 = Color32::from_rgb(84,105,101);
pub const LINE: Color32 = Color32::from_rgb(219,221,207);
pub const RUST: Color32 = Color32::from_rgb(160,63,29);

pub const WEB:&str = "\u{e774}";
pub const BACK:&str = "\u{e72b}";
pub const FORWARD:&str = "\u{e72a}";
pub const REFRESH:&str = "\u{e72c}";
pub const PIN:&str = "\u{e718}";
pub const CLOSE:&str = "\u{e711}";
pub const COPY:&str = "\u{e8c8}";
pub const OPEN:&str = "\u{e8a7}";
pub const HELP:&str = "\u{e897}";

pub fn configure(ctx:&Context) {
    let mut fonts = FontDefinitions::default();
    let root = std::path::PathBuf::from(std::env::var_os("WINDIR").unwrap_or_else(||"C:\\Windows".into())).join("Fonts");
    for (name,file) in [("regular","segoeui.ttf"),("strong","seguisb.ttf"),("book","georgia.ttf"),("symbol","segmdl2.ttf"),("han","msyh.ttc")] {
        if let Ok(bytes) = std::fs::read(root.join(file)) {
            fonts.font_data.insert(name.into(),std::sync::Arc::new(FontData::from_owned(bytes)));
        }
    }
    let mut fallback = fonts.families[&FontFamily::Proportional].clone();
    if fonts.font_data.contains_key("regular") {fallback.insert(0,"regular".into());}
    if fonts.font_data.contains_key("han") {fallback.push("han".into());}
    fonts.families.insert(FontFamily::Proportional,fallback.clone());
    for name in ["strong","book","symbol"] {
        let mut family = fallback.clone();
        if fonts.font_data.contains_key(name) { family.insert(0,name.into()); }
        fonts.families.insert(FontFamily::Name(name.into()),family);
    }
    ctx.set_fonts(fonts);
    ctx.set_visuals(Visuals::light());
    ctx.global_style_mut(|s| {
        s.visuals.override_text_color=Some(INK);
        s.visuals.selection.bg_fill=Color32::from_rgb(173,220,205);
        s.visuals.selection.stroke=Stroke::new(1.,INK);
        s.spacing.item_spacing=vec2(0.,0.);
    });
}

pub fn font(size:f32) -> FontId {FontId::proportional(size)}
pub fn strong(size:f32) -> FontId {FontId::new(size,FontFamily::Name("strong".into()))}
pub fn book(size:f32) -> FontId {FontId::new(size,FontFamily::Name("book".into()))}
pub fn rect(x:f32,y:f32,w:f32,h:f32) -> Rect {Rect::from_min_size(pos2(x,y),vec2(w,h))}
pub fn middle(p:&Painter,at:Pos2,s:&str,f:FontId,c:Color32) {
    p.text(at,Align2::CENTER_CENTER,s,f,c);
}
pub fn label(p:&Painter,at:Pos2,s:&str,f:FontId,c:Color32) {
    p.text(at,Align2::LEFT_CENTER,s,f,c);
}
pub fn icon(p:&Painter,at:Pos2,s:&str,sz:f32,c:Color32) {
    middle(p,at,s,FontId::new(sz,FontFamily::Name("symbol".into())),c);
}
pub fn line(p:&Painter,a:Pos2,b:Pos2,c:Color32) { p.line_segment([a,b],Stroke::new(1.,c)); }
pub fn card(p:&Painter,r:Rect,corner:u8,color:Color32) {
    for (size,alpha) in [(7.,10),(3.,21),(1.,30)] {
        p.rect_filled(r.expand(size).translate(vec2(0.,size*0.64+1.)),corner+size as u8,Color32::from_black_alpha(alpha));
    }
    p.rect_filled(r,corner,color);
}
pub fn hit(ui:&Ui,id:impl std::hash::Hash + std::fmt::Debug,r:Rect)->Response {
    ui.interact(r,ui.make_persistent_id(id),Sense::click()).on_hover_cursor(CursorIcon::PointingHand)
}

pub fn tool(ui:&Ui,r:Rect,glyph:&str,hint:&str)->bool {
    let res = hit(ui,hint,r);
    if res.hovered() {ui.painter().rect_filled(r,8,MIST);}
    icon(ui.painter(),r.center(),glyph,17.,INK);
    res.on_hover_text(hint).clicked()
}

pub fn action(ui:&Ui,r:Rect,glyph:&str,title:&str,main:bool)->bool {
    let res = hit(ui,title,r);
    let p = ui.painter();
    let color = if main { PAPER } else { INK };
    let bg = match (main,res.hovered()) {
        (true,true)=>INK, (true,false)=>TEAL, (false,true)=>MIST, (false,false)=>SAND,
    };
    p.rect_filled(r,9,bg);
    if !glyph.is_empty() { icon(p,r.left_center()+vec2(18.,0.),glyph,15.,color); }
    middle(p,r.center()+vec2(if glyph.is_empty(){0.}else{10.},0.),title,strong(14.),color);
    res.clicked()
}

pub fn field(ui:&mut Ui, r:Rect, id:&'static str, value:&mut String, hint:&'static str, focus:&mut bool)->bool {
    let id = Id::new(id);
    let active = ui.memory(|m|m.has_focus(id)) || *focus;
    ui.painter().rect_filled(r,9,Color32::WHITE);
    ui.painter().rect_stroke(r,9,Stroke::new(if active{1.5}else{1.},if active{TEAL}else{LINE}),StrokeKind::Inside);
    let res = ui.place(r.shrink2(vec2(12.,2.)),TextEdit::singleline(value)
        .font(font(15.)).id(id).hint_text(hint).frame(Frame::NONE).desired_width(r.width()-24.)
        .vertical_align(Align::Center).text_color(INK));
    if *focus {
        res.request_focus();
        *focus = false;
        let mut state = TextEdit::load_state(ui.ctx(),id).unwrap_or_default();
        state.cursor.set_char_range(Some(egui::text::CCursorRange::two(
            egui::text::CCursor::new(0),egui::text::CCursor::new(value.chars().count()))));
        state.store(ui.ctx(),id);
    }
    res.lost_focus() && ui.input(|i|i.key_pressed(Key::Enter))
}

pub fn compass(p:&Painter,at:Pos2,s:f32) {
    let c = GOLD;
    p.circle_stroke(at, s*0.79, Stroke::new(1.25,c));
    for i in 0..8 {
        let axis=Vec2::angled(i as f32*std::f32::consts::FRAC_PI_4);
        let tip=at+axis*s*if i%2==0 {1.06}else{0.59};
        let side = axis.rot90()*s*0.14;
        p.add(Shape::convex_polygon(vec![at-side,tip,at+side],if i%2==0 {c}else{PAPER},Stroke::NONE));
    }
    p.circle_filled(at,s*0.12,INK);
}

