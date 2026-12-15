//! Produce a new portable photograph from a managed preview. Photos are
//! oriented on import. The plotter works at up to 3072 px and never rewrites
//! a user's original image or its island copy.
use crate::{files, jobs::Context};
use image::{DynamicImage, ImageFormat};
use serde_json::Value;
use std::{io::Cursor, path::Path};

fn error(e: impl std::fmt::Display) -> String {
    e.to_string()
}

pub fn print(ctx: &Context, root: &Path, args: &Value) -> Result<Value, String> {
    let id = args["asset"].as_str().ok_or("Insert a photograph first.")?;
    let source = files::info(root, id)?;
    let base = Path::new(
        source["preview"]
            .as_str()
            .filter(|_| source["kind"] == "photo")
            .ok_or("Insert a valid photograph.")?,
    );
    let mut image = image::open(base).map_err(error)?;
    if image.width() > 3072 || image.height() > 3072 || image.width() == 0 || image.height() == 0 {
        return Err("Invalid proof dimensions.".into());
    }
    let turn = args["rotation"].as_f64().unwrap_or_default() as i32;
    image = match turn.rem_euclid(4) {
        1 => image.rotate90(),
        2 => image.rotate180(),
        3 => image.rotate270(),
        _ => image,
    };
    let (w, h) = (image.width(), image.height());
    let aspect = match args["shape"].as_str() {
        Some("square") => 1.,
        Some("portrait") => 0.8,
        Some("landscape") => 1.5,
        Some("wide") => 16. / 9.,
        _ => w as f64 / h as f64,
    };
    let crop_w = (w as f64).min(h as f64 * aspect).round().max(1.) as u32;
    let crop_h = (h as f64).min(w as f64 / aspect).round().max(1.) as u32;
    image = image.crop_imm((w - crop_w) / 2, (h - crop_h) / 2, crop_w, crop_h);
    let max = args["edge"].as_f64().unwrap_or(3072.).clamp(64., 3072.) as u32;
    if image.width() > max || image.height() > max {
        image = image.thumbnail(max, max)
    }
    if ctx.cancelled() {
        return Err("Print cancelled.".into());
    }
    let look = args["finish"].as_str().unwrap_or("");
    if !look.is_empty() && look != "natural" {
        let mut pixels = image.into_rgba8();
        for p in pixels.pixels_mut() {
            let channels = p.0;
            let [r, g, b, _] = channels.map(f32::from);
            let y = r * 0.299 + g * 0.587 + b * 0.114;
            let effect = match look {
                "mono" => [y, y, y],
                "honey" => [r * 1.08 + 10., g * 1.01 + 4., b * 0.86 + 4.],
                "blue" => [r * 0.89, g * 1.02 + 4., b * 1.10 + 8.],
                "paper" => [y * 1.02 + 26., y * 0.88 + 17., y * 0.78 + 8.],
                _ => return Err("Unknown print finish.".into()),
            };
            p.0 = [
                effect[0].round() as u8,
                effect[1].round() as u8,
                effect[2].round() as u8,
                channels[3],
            ];
        }
        image = DynamicImage::ImageRgba8(pixels);
    }
    let jpeg = args["jpeg"] == true;
    let mut encoded = Cursor::new(Vec::new());
    let suffix = if jpeg {
        let rgb = image.into_rgb8();
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut encoded, 94)
            .encode_image(&rgb)
            .map_err(error)?;
        "jpg"
    } else {
        image
            .write_to(&mut encoded, ImageFormat::Png)
            .map_err(error)?;
        "png"
    };
    let name = args["name"].as_str().unwrap_or("Print").trim();
    if name.is_empty() {
        return Err("Choose a name for this print.".into());
    }
    let name = format!("{name}.{suffix}");
    let bytes = encoded.into_inner();
    files::bring(ctx, root, &name, bytes.as_slice(), bytes.len() as u64)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn make_a_new_print_without_mutating_source() {
        let folder = tempfile::tempdir().unwrap();
        let root = folder.path();
        let file = root.join("bay.png");
        let original =
            image::RgbaImage::from_fn(400, 160, |x, _| image::Rgba([255, x as u8, 33, 255]));
        original.save(&file).unwrap();
        let before = std::fs::read(&file).unwrap();
        let ctx = Context::isolated();
        let copy = files::execute(&ctx, root, "import", &json!({"path":file})).unwrap();
        let mut args = json!({"asset":copy["asset"],"name":"Postcard","shape":"portrait","rotation":1,"finish":"mono","edge":128});
        let print = print(&ctx, root, &args).unwrap();
        let result = image::open(print["path"].as_str().unwrap())
            .unwrap()
            .to_rgba8();
        assert_eq!(result.dimensions(), (102, 128));
        let c = result.get_pixel(0, 0);
        assert_eq!(c[0], c[1]);
        assert_ne!(copy["asset"], print["asset"]);
        assert_eq!(before, std::fs::read(&file).unwrap());
        assert_eq!(
            before,
            std::fs::read(copy["path"].as_str().unwrap()).unwrap()
        );
        args["name"] = json!("../bad");
        assert!(super::print(&ctx, root, &args).is_err());
    }
}
