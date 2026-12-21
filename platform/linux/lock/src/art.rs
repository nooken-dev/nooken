use std::error::Error;

use fontdue::{Font, FontSettings};
use tiny_skia as sk;

const BACKGROUND: [u8; 3] = [15, 39, 43];
const INK: [u8; 3] = [255, 247, 221];
const SOFT: [u8; 3] = [199, 222, 213];
const GOLD: [u8; 3] = [255, 211, 128];

pub struct Art {
    illustration: sk::Pixmap,
    heading: Font,
    body: Font,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Prompt {
    Password,
    Checking,
    Rejected,
}

impl Art {
    pub fn new() -> Result<Self, Box<dyn Error>> {
        Ok(Self {
            illustration: sk::Pixmap::decode_png(include_bytes!("../art/south-pier.png"))?,
            heading: Font::from_bytes(
                include_bytes!("../../../../game/assets/art/fonts/LilitaOne-Regular.ttf")
                    .as_slice(),
                FontSettings::default(),
            )?,
            body: Font::from_bytes(
                include_bytes!("../../../../game/assets/art/fonts/Nunito.ttf").as_slice(),
                FontSettings::default(),
            )?,
        })
    }

    pub fn backdrop(&self, width: u32, height: u32, density: f32) -> Option<sk::Pixmap> {
        let mut canvas = sk::Pixmap::new(width, height)?;
        canvas.fill(sk::Color::from_rgba8(
            BACKGROUND[0],
            BACKGROUND[1],
            BACKGROUND[2],
            255,
        ));
        let scale = layout_scale(width, height, density);
        let iw = self.illustration.width() as f32;
        let ih = self.illustration.height() as f32;
        let fit = (474. / iw).min(262. / ih) * scale;
        let x = (width as f32 - iw * fit) / 2.;
        let y = height as f32 / 2. - 57. * scale - ih * fit / 2.;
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
        let cy = canvas.height() as f32 / 2.;
        let text = |canvas: &mut sk::Pixmap, font, value, size, y, color| {
            centered_text(
                canvas,
                font,
                value,
                (cx, cy + y * scale),
                size * scale,
                color,
            );
        };
        text(canvas, &self.heading, "Puffin Bay", 39., 99., INK);
        let (label, color) = match state {
            Prompt::Password => ("Enter your Linux password", SOFT),
            Prompt::Checking => ("Checking password…", SOFT),
            Prompt::Rejected => ("Couldn’t unlock. Try again.", GOLD),
        };
        text(canvas, &self.body, label, 17., 126., color);
        let field = sk::Rect::from_xywh(
            cx - 137. * scale,
            cy + 142. * scale,
            274. * scale,
            42. * scale,
        )
        .unwrap();
        let field = rounded_rect(field, 13. * scale);
        let mut fill = sk::Paint::default();
        fill.set_color_rgba8(15, 39, 43, 255);
        canvas.fill_path(
            &field,
            &fill,
            sk::FillRule::Winding,
            sk::Transform::identity(),
            None,
        );
        let [r, g, b] = if state == Prompt::Rejected {
            GOLD
        } else {
            SOFT
        };
        fill.set_color_rgba8(r, g, b, 255);
        let line = sk::Stroke {
            width: 1.5 * scale,
            ..sk::Stroke::default()
        };
        canvas.stroke_path(&field, &fill, &line, sk::Transform::identity(), None);
        // A capped mask keeps long passwords within the field.
        let mask = "•".repeat(count.min(20));
        let entry = if mask.is_empty() { "Password" } else { &mask };
        text(
            canvas,
            &self.body,
            entry,
            17.,
            169.,
            if mask.is_empty() { SOFT } else { INK },
        );
        let help = if caps {
            "Caps Lock is on · Enter to unlock"
        } else {
            "Enter to unlock"
        };
        text(canvas, &self.body, help, 14., 207., SOFT);
    }
}

fn layout_scale(width: u32, height: u32, density: f32) -> f32 {
    density.min(width as f32 / 510.).min(height as f32 / 465.)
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

fn centered_text(
    canvas: &mut sk::Pixmap,
    font: &Font,
    value: &str,
    at: (f32, f32),
    size: f32,
    color: [u8; 3],
) {
    let width: f32 = value
        .chars()
        .map(|ch| font.metrics(ch, size).advance_width)
        .sum();
    let mut x = at.0 - width / 2.;
    for ch in value.chars() {
        let (glyph, bitmap) = font.rasterize(ch, size);
        let left = x.round() as i32 + glyph.xmin;
        let top = at.1.round() as i32 - glyph.height as i32 - glyph.ymin;
        for (i, alpha) in bitmap.into_iter().enumerate() {
            let px = left + (i % glyph.width) as i32;
            let py = top + (i / glyph.width) as i32;
            if px >= 0 && py >= 0 && px < canvas.width() as i32 && py < canvas.height() as i32 {
                blend(canvas, px, py, color, f32::from(alpha) / 255.);
            }
        }
        x += glyph.advance_width;
    }
}

fn blend(canvas: &mut sk::Pixmap, x: i32, y: i32, color: [u8; 3], alpha: f32) {
    let start = ((y as usize * canvas.width() as usize) + x as usize) * 4;
    for (byte, sample) in canvas.data_mut()[start..start + 3].iter_mut().zip(color) {
        *byte = (f32::from(*byte) * (1. - alpha) + f32::from(sample) * alpha).round() as u8;
    }
}
