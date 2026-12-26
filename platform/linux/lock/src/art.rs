use tiny_skia as sk;

const BACKGROUND: [u8; 3] = [15, 39, 43];
const INK: [u8; 3] = [255, 247, 221];
const FOCUS: [u8; 3] = [199, 222, 213];
const WAITING: [u8; 3] = [125, 161, 156];
const REJECTED: [u8; 3] = [255, 158, 133];

pub struct Art {
    illustration: sk::Pixmap,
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
                "../../../../game/assets/art/launch-island.png"
            ))?,
        })
    }

    pub fn backdrop(&self, width: u32, height: u32, density: f32) -> Option<sk::Pixmap> {
        let mut canvas = sk::Pixmap::new(width, height)?;
        canvas.fill(color(BACKGROUND));
        let scale = layout_scale(width, height, density);
        let iw = self.illustration.width() as f32;
        let ih = self.illustration.height() as f32;
        let fit = (474. / iw).min(262. / ih) * scale;
        let x = (width as f32 - iw * fit) / 2.;
        let y = height as f32 / 2. - 28. * scale - ih * fit / 2.;
        let sampling = sk::PixmapPaint {
            quality: sk::FilterQuality::Bicubic,
            ..sk::PixmapPaint::default()
        };
        canvas.draw_pixmap(
            0,
            0,
            self.illustration.as_ref(),
            &sampling,
            sk::Transform::from_scale(fit, fit).post_translate(x, y),
            None,
        );
        Some(canvas)
    }

    pub fn prompt(
        &self,
        canvas: &mut sk::Pixmap,
        density: f32,
        state: Prompt,
        count: usize,
        caps: bool,
    ) {
        let scale = layout_scale(canvas.width(), canvas.height(), density);
        let cx = canvas.width() as f32 / 2.;
        let cy = canvas.height() as f32 / 2. + 132. * scale;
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

fn layout_scale(width: u32, height: u32, density: f32) -> f32 {
    density.min(width as f32 / 510.).min(height as f32 / 360.)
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
