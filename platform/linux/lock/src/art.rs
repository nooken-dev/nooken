use tiny_skia as sk;

const BACKGROUND: [u8; 3] = [7, 18, 44];
const INK: [u8; 3] = [241, 246, 255];
const FOCUS: [u8; 3] = [114, 230, 255];
const WAITING: [u8; 3] = [156, 216, 255];
const REJECTED: [u8; 3] = [255, 158, 133];

pub struct Art {
    illustration: sk::Pixmap,
    logo: sk::Pixmap,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Prompt {
    Password,
    Checking,
    Rejected,
}

impl Art {
    pub fn new() -> Result<Self, Box<dyn std::error::Error>> {
        Ok(Self {
            illustration: sk::Pixmap::decode_png(include_bytes!(
                "../../../../game/assets/art/nooken-coast.png"
            ))?,
            logo: sk::Pixmap::decode_png(include_bytes!("../art/nooken-lock-banner.png"))?,
        })
    }

    pub fn backdrop(&self, width: u32, height: u32, density: f32) -> Option<sk::Pixmap> {
        let mut canvas = sk::Pixmap::new(width, height)?;
        canvas.fill(color(BACKGROUND));
        let sampling = sk::PixmapPaint {
            quality: sk::FilterQuality::Bicubic,
            ..sk::PixmapPaint::default()
        };
        let compact = width <= height;
        if compact {
            let mut top = sk::Pixmap::new(width, (height as f32 * 0.55).round() as u32)?;
            self.draw_coast(&mut top, 0.9, &sampling);
            canvas.draw_pixmap(
                0,
                0,
                top.as_ref(),
                &sampling,
                sk::Transform::identity(),
                None,
            );
        } else {
            self.draw_coast(&mut canvas, 0.5, &sampling);
        }

        let (cx, cy, scale) = prompt_layout(width, height, density);
        let logo_width = (440. * scale).min(width as f32 * if compact { 0.84 } else { 0.39 });
        let fit = logo_width / self.logo.width() as f32;
        let logo_height = self.logo.height() as f32 * fit;
        canvas.draw_pixmap(
            0,
            0,
            self.logo.as_ref(),
            &sampling,
            sk::Transform::from_scale(fit, fit)
                .post_translate(cx - logo_width / 2., cy - logo_height - 48. * scale),
            None,
        );
        Some(canvas)
    }

    fn draw_coast(&self, canvas: &mut sk::Pixmap, alignment: f32, sampling: &sk::PixmapPaint) {
        let width = canvas.width() as f32;
        let height = canvas.height() as f32;
        let iw = self.illustration.width() as f32;
        let ih = self.illustration.height() as f32;
        let fit = (width / iw).max(height / ih);
        let x = (width - iw * fit) * alignment;
        let y = (height - ih * fit) / 2.;
        canvas.draw_pixmap(
            0,
            0,
            self.illustration.as_ref(),
            sampling,
            sk::Transform::from_scale(fit, fit).post_translate(x, y),
            None,
        );
    }

    pub fn prompt(
        &self,
        canvas: &mut sk::Pixmap,
        density: f32,
        state: Prompt,
        count: usize,
        caps: bool,
    ) {
        let (cx, cy, scale) = prompt_layout(canvas.width(), canvas.height(), density);
        let field = sk::Rect::from_xywh(
            cx - 137. * scale,
            cy - 21. * scale,
            274. * scale,
            42. * scale,
        )
        .unwrap();
        let outline = rounded_rect(field, 13. * scale);
        let mut paint = sk::Paint::default();
        paint.set_color(color(match state {
            Prompt::Password => FOCUS,
            Prompt::Checking => WAITING,
            Prompt::Rejected => REJECTED,
        }));
        let stroke = sk::Stroke {
            width: 1.5 * scale,
            ..sk::Stroke::default()
        };
        canvas.stroke_path(&outline, &paint, &stroke, sk::Transform::identity(), None);
        let mut marks = sk::PathBuilder::new();
        if state == Prompt::Checking {
            for offset in [-10., 0., 10.] {
                marks.push_circle(cx + offset * scale, cy, 1.8 * scale);
            }
        } else if count == 0 {
            if let Some(caret) =
                sk::Rect::from_xywh(cx - 0.65 * scale, cy - 7. * scale, 1.3 * scale, 14. * scale)
            {
                marks.push_rect(caret);
            }
        } else {
            let count = count.min(20);
            let left = cx - (count - 1) as f32 * 5. * scale;
            for index in 0..count {
                marks.push_circle(left + index as f32 * 10. * scale, cy, 2.7 * scale);
            }
        }
        if caps {
            let x = field.right() - 17. * scale;
            marks.move_to(x - 5. * scale, cy);
            marks.line_to(x, cy - 6. * scale);
            marks.line_to(x + 5. * scale, cy);
            marks.line_to(x + 2. * scale, cy);
            marks.line_to(x + 2. * scale, cy + 6. * scale);
            marks.line_to(x - 2. * scale, cy + 6. * scale);
            marks.line_to(x - 2. * scale, cy);
            marks.close();
        }
        if let Some(marks) = marks.finish() {
            paint.set_color(color(if state == Prompt::Checking {
                WAITING
            } else {
                INK
            }));
            canvas.fill_path(
                &marks,
                &paint,
                sk::FillRule::Winding,
                sk::Transform::identity(),
                None,
            );
        }
    }
}

fn prompt_layout(width: u32, height: u32, density: f32) -> (f32, f32, f32) {
    let compact = width <= height;
    let width = width as f32;
    let height = height as f32;
    let scale = density
        .min(width / if compact { 320. } else { 720. })
        .min(height / if compact { 800. } else { 360. });
    let cx = width * if compact { 0.5 } else { 0.22 };
    let cy = if compact {
        height * 0.775 + 46. * scale
    } else {
        height * 0.5 + 46. * scale
    };
    (cx, cy, scale)
}

fn color(rgb: [u8; 3]) -> sk::Color {
    sk::Color::from_rgba8(rgb[0], rgb[1], rgb[2], 255)
}

fn rounded_rect(rect: sk::Rect, r: f32) -> sk::Path {
    let (l, t, b, w) = (rect.left(), rect.top(), rect.bottom(), rect.right());
    let mut path = sk::PathBuilder::new();
    path.move_to(l + r, t);
    path.line_to(w - r, t);
    path.quad_to(w, t, w, t + r);
    path.line_to(w, b - r);
    path.quad_to(w, b, w - r, b);
    path.line_to(l + r, b);
    path.quad_to(l, b, l, b - r);
    path.line_to(l, t + r);
    path.quad_to(l, t, l + r, t);
    path.close();
    path.finish().unwrap()
}
