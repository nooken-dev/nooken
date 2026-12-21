use super::style::*;
use crate::{archive::{Preview,ReadJob,read_preview},browser::Browser,island::{Island,Mode},vault::{Id,Kind}};
use bevy_egui::egui::*;

pub fn browser(ui:&mut Ui,s:&mut Island,b:&mut Browser)->Option<Rect> {
    let screen=ui.max_rect();
    let r=if s.expanded {screen}else{screen.shrink2(screen.size()*0.046)};
    let p=ui.painter();
    p.rect_filled(screen,0,Color32::from_black_alpha(118));
    card(p,r,if s.expanded{0}else{13},PAPER);
    let at=r.left_top();
    let right=r.right();
    let y=r.top()+12.;
    if action(ui,rect(at.x+13.,y,146.,35.),BACK,"Back to gallery",false) {
        s.switch(Mode::Plaza);return None;
    }
    middle(p,r.center_top()+vec2(0.,29.),"Observatory",book(21.),INK);
    if !b.current.is_empty() && action(ui,rect(right-231.,y,169.,35.),PIN,"Place as a lantern",true) {
        s.build(Kind::Site(b.current.clone()));return None;
    }
    if tool(ui,rect(right-50.,y,35.,35.),if s.expanded{"\u{e73f}"}else{"\u{e740}"},"Toggle focus view"){s.expanded= !s.expanded;}
    line(p,at+vec2(0.,58.),r.right_top()+vec2(0.,58.),LINE);
    browser_ui(ui,Rect::from_min_max(at+vec2(14.,67.),r.max-vec2(14.,14.)),b)
}

fn browser_ui(ui:&mut Ui,r:Rect,b:&mut Browser)->Option<Rect> {
    let x=r.left();
    let y=r.top();
    let mut submit = false;
    if let Some(view) = b.page() {
        if tool(ui,rect(x,y,37.,37.),BACK,"Go back") { let _ = view.go_back(); }
        if tool(ui,rect(x+38.,y,37.,37.),FORWARD,"Go forward") { let _ = view.go_forward(); }
        if tool(ui,rect(x+76.,y,37.,37.),REFRESH,"Reload page") { let _ = view.reload(); }
    } else {
        icon(ui.painter(),pos2(x+20.,y+19.),WEB,23.,TEAL);
        label(ui.painter(),pos2(x+39.,y+18.),"Explore",strong(15.),INK);
    }
    if field(ui,rect(x+120.,y,r.width()-183.,38.),"url",&mut b.address,"Search or enter a web address",&mut b.edit) {
        submit = true;
    }
    if action(ui,rect(r.right()-55.,y,55.,38.),"","Go",true) || submit { b.visit(&b.address.clone()); }
    let p=ui.painter();
    let mut body=Rect::from_min_max(pos2(x,y+49.),r.max);
    if let Some(err)=&b.error {
        label(p,pos2(x+12.,y+56.),err,font(14.),RUST);
        body.min.y+=22.;
    }
    if b.loading {p.rect_filled(rect(x,body.top()-5.,r.width(),2.),0,TEAL);}
    if b.page().is_none() {
        p.rect_filled(body,12,SAND);
        let c = body.center();
        p.circle_filled(c-vec2(0.,71.),44.,INK);
        compass(p,c-vec2(0.,71.),32.);
        middle(p,c+vec2(0.,13.),"The observatory",book(34.),INK);
        middle(p,c+vec2(0.,53.),"Enter a URL above, search with DuckDuckGo, or start here.",font(16.),MUTED);
        for (idx,(name,url)) in [("Bevy","https://bevy.org/"),("Rust","https://www.rust-lang.org/"),
                ("Wikipedia","https://www.wikipedia.org/"),("MDN Web Docs","https://developer.mozilla.org/")].into_iter().enumerate() {
            let dest = Rect::from_center_size(c+vec2((idx as f32-1.5)*146.,108.),vec2(134.,41.));
            let res = hit(ui,name,dest);
            p.rect_filled(dest,10,if res.hovered(){MIST}else{PAPER});
            middle(p,dest.center(),name,strong(15.),TEAL);
            if res.clicked(){b.visit(url);}
        }
    }
    Some(body)
}


#[derive(Default)]
pub struct Reading {
    id:Option<Id>,pending:Option<ReadJob<Preview>>,text:Option<String>,image:Option<TextureHandle>,
    title:String,draft:String,
}

pub fn book_view(ui:&mut Ui,s:&mut Island,read:&mut Reading) {
    let screen=ui.max_rect();
    let r=Rect::from_center_size(screen.center(),(screen.size()*vec2(0.76,0.83)).min(vec2(1040.,900.)));
    let p=ui.painter();
    p.rect_filled(screen,0,Color32::from_black_alpha(117));
    card(p,r,12,PAPER);
    let y=r.top()+16.;
    let right=r.right();
    let inner=r.shrink(24.);
    let content=Rect::from_min_max(inner.min+vec2(0.,47.),inner.max);
    if tool(ui,rect(right-57.,y,36.,36.),CLOSE,"Return to gallery") {
        s.switch(Mode::Plaza);return;
    }
    line(p,inner.left_top()+vec2(0.,37.),inner.right_top()+vec2(0.,37.),LINE);
    if s.mode==Mode::Note {
        field(ui,rect(inner.left(),y-3.,inner.width()-207.,38.),"title",&mut read.title,"Note title",&mut false);
        if action(ui,rect(right-207.,y,139.,35.),PIN,"Write & place",true) && s.create(&read.title,&read.draft) {
            read.title.clear();read.draft.clear();
        }
        let mut body=ui.new_child(UiBuilder::new().max_rect(content));
        ScrollArea::vertical().id_salt("note").show(&mut body,|ui| {
            ui.add(TextEdit::multiline(&mut read.draft).desired_width(content.width()).desired_rows(20)
                .frame(Frame::NONE).font(font(18.)).hint_text("Write a note to keep in this space…"));
        });
        return;
    }
    let Some(id)=s.inspect else {return;};
    let Some(path)=s.vault.path(id) else {return;};
    if read.id!=Some(id) {
        read.id=Some(id);read.image=None;read.text=None;
        let file=path.clone();
        read.pending=Some(ReadJob::new(move||read_preview(&file)));
    }
    if let Some(result)=read.pending.as_ref().and_then(ReadJob::poll) {
        read.pending=None;
        match result {
            Ok(Preview::Image(img))=>read.image=Some(ui.ctx().load_texture("print",img,TextureOptions::LINEAR)),
            Ok(Preview::Text(text))=>read.text=Some(text),
            Ok(Preview::Other)=>read.text=Some("This format has no in-game reader. Use the reveal button to locate the file.".into()),
            Err(e)=>read.text=Some(format!("This file could not be read. {e}")),
        }
    }
    let title=path.file_name().unwrap().to_string_lossy();
    label(&p.with_clip_rect(rect(inner.left(),y-4.,inner.width()-246.,43.)),inner.min+vec2(0.,9.),&title,book(22.),INK);
    if tool(ui,rect(right-248.,y,36.,36.),COPY,"Copy full file path"){
        ui.ctx().copy_text(path.display().to_string());s.tell("Path copied");
    }
    if tool(ui,rect(right-207.,y,36.,36.),OPEN,"Reveal this file on disk") &&
        let Err(err)=std::process::Command::new("explorer.exe").arg("/select,").arg(path).spawn(){s.tell(err.to_string());}
    if action(ui,rect(right-158.,y,90.,36.),"","Carry",true){
        s.switch(Mode::Plaza);s.carry_items(id,false);s.close_case();return;
    }
    if let Some(texture)=&read.image {
        let size=texture.size_vec2();
        let wh=size*(content.size()/size).min_elem();
        p.image(texture.id(),Rect::from_center_size(content.center(),wh),Rect::from_min_max(Pos2::ZERO,pos2(1.,1.)),Color32::WHITE);
    } else if let Some(text)=&read.text {
        let mut body=ui.new_child(UiBuilder::new().max_rect(content));
        ScrollArea::vertical().id_salt(("read",id)).show(&mut body,|ui|{
            ui.add(Label::new(RichText::new(text).font(font(17.)).color(INK)).wrap().selectable(true));
        });
    } else {middle(p,content.center(),"Opening…",font(17.),MUTED);}
}

pub fn guide(ui:&Ui,s:&mut Island) {
    let p=ui.painter();
    p.rect_filled(ui.max_rect(),0,Color32::from_black_alpha(110));
    let r=Rect::from_center_size(ui.max_rect().center(),vec2(665.,501.));
    card(p,r,13,PAPER);
    label(p,r.min+vec2(29.,38.),"Working in the gallery",book(27.),INK);
    if tool(ui,rect(r.right()-53.,r.top()+20.,35.,35.),CLOSE,"Close guide"){s.switch(Mode::Plaza);}
    for (i,(key,text)) in [
        ("WASD  /  Shift","Walk or run. Right-drag to orbit. Scroll to zoom."),
        ("Click  /  E","Read a file or open a case. E uses the nearest item."),
        ("F  /  0","Survey the objects around you or reset the camera."),
        ("Drag  /  G","Drag a prop, or aim at it and press G to carry it."),
        ("Shift + click","Select several items. G carries them together."),
        ("R  /  Q  /  Z","Turn, raise or lower what you are carrying."),
        ("C  /  Tab","Build a case. Tab cycles other storage objects."),
        ("N  /  B","Write a new note or open the browser."),
        ("H  /  Esc","Hide labels or step back. F1 opens this guide."),
    ].into_iter().enumerate(){
        let at=r.min+vec2(30.,89.+i as f32*35.);
        label(p,at,key,strong(15.),TEAL);
        label(p,at+vec2(160.,0.),text,font(15.),INK);
    }
    line(p,r.left_bottom()+vec2(29.,-93.),r.right_bottom()-vec2(29.,93.),LINE);
    label(p,r.left_bottom()+vec2(29.,-62.),"Drop files from Windows here to import working copies. Originals stay where they are.",strong(14.),INK);
    label(p,r.left_bottom()+vec2(29.,-33.),"Moving a file to another area or inside a prop changes where the copy lives on disk.",font(14.),MUTED);
}
