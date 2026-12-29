use tiny_skia as sk;

const BACKGROUND: [u8; 3] = [26, 27, 38];
const FOREGROUND: [u8; 3] = [192, 202, 245];
const WAITING: [u8; 3] = [156, 216, 255];
const REJECTED: [u8; 3] = [247, 118, 142];
const FIELD_WIDTH: f32 = 286.;
const FIELD_HEIGHT: f32 = 48.;

pub struct Art {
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
            logo: sk::Pixmap::decode_png(include_bytes!("../art/nooken-lock-banner.png"))?,
        })
    }

    pub fn backdrop(&self, width: u32, height: u32, density: f32) -> Option<sk::Pixmap> {
        let mut canvas = sk::Pixmap::new(width, height)?;
        canvas.fill(color(BACKGROUND));
        let (cx, _, _, logo_height) = prompt_layout(width, height, density);
        let fit = logo_height / self.logo.height() as f32;
        let logo_width = self.logo.width() as f32 * fit;
        canvas.draw_pixmap(
            0,
            0,
            self.logo.as_ref(),
            &sk::PixmapPaint::default(),
            sk::Transform::from_scale(fit, fit)
                .post_translate(cx - logo_width / 2., (height as f32 - logo_height) / 2.),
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
        let (cx, cy, scale, _) = prompt_layout(canvas.width(), canvas.height(), density);
        let field = sk::Rect::from_xywh(
            cx - FIELD_WIDTH * scale / 2.,
            cy - FIELD_HEIGHT * scale / 2.,
            FIELD_WIDTH * scale,
            FIELD_HEIGHT * scale,
        )
        .unwrap();
        let outline = sk::PathBuilder::from_rect(field);
        let mut paint = sk::Paint::default();
        paint.set_color(color(match state {
            Prompt::Password => FOREGROUND,
            Prompt::Checking => WAITING,
            Prompt::Rejected => REJECTED,
        }));
        let stroke = sk::Stroke {
            width: 2. * scale,
            ..sk::Stroke::default()
        };
        canvas.stroke_path(&outline, &paint, &stroke, sk::Transform::identity(), None);
        let mut marks = sk::PathBuilder::new();
        let left = field.left() + 19. * scale;
        if state == Prompt::Checking {
            for offset in [-10., 0., 10.] {
                marks.push_circle(cx + offset * scale, cy, 1.8 * scale);
            }
        } else if count == 0 {
            if let Some(caret) = sk::Rect::from_xywh(
                left - 0.65 * scale,
                cy - 7. * scale,
                1.3 * scale,
                14. * scale,
            ) {
                marks.push_rect(caret);
            }
        } else {
            let count = count.min(20);
            for index in 0..count {
                marks.push_circle(left + index as f32 * 12. * scale, cy, 3.5 * scale);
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
                FOREGROUND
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

fn prompt_layout(width: u32, height: u32, density: f32) -> (f32, f32, f32, f32) {
    let width = width as f32;
    let height = height as f32;
    let scale = density.min(width / 360.).min(height / 420.);
    let logo_height = ((width - 80. * scale).min(810. * scale)) * (19. / 81.);
    let field_center = (height + logo_height + FIELD_HEIGHT * scale) / 2. + 40. * scale;
    (width / 2., field_center, scale, logo_height)
}

fn color(rgb: [u8; 3]) -> sk::Color {
    sk::Color::from_rgba8(rgb[0], rgb[1], rgb[2], 255)
}
