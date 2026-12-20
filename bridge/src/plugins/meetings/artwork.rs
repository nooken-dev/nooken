//! Rasterize once on the jobs queue. The island only stores a content hash.
//! Agent payloads are bytes, never paths. SVG references cannot read local files.
use base64::{Engine, engine::general_purpose::STANDARD};
use image::{DynamicImage, ImageDecoder, ImageFormat, ImageReader};
use resvg::{tiny_skia, usvg};
use serde_json::{Value, json};
use std::{
    io::Cursor,
    path::Path,
    sync::{Arc, LazyLock},
};

const EDGE: u32 = 2048;
const BAD: &str = "Choose a valid SVG, PNG, JPEG or WebP image.";
const LARGE: &str = "Use a picture up to 4 MiB and 24 megapixels, or an SVG up to 512 KiB.";

fn vector(text: &str) -> Result<(Vec<u8>, u32, u32), String> {
    if text.len() > 512 * 1024 {
        return Err(LARGE.into());
    }
    if text.contains("<!DOCTYPE") || text.contains("<!ENTITY") || text.contains("<script") {
        return Err("Use a static SVG without scripts or external resources.".into());
    }
    static FONTS: LazyLock<Arc<usvg::fontdb::Database>> = LazyLock::new(|| {
        let mut db = usvg::fontdb::Database::new();
        db.load_system_fonts();
        db.set_sans_serif_family(if cfg!(target_os = "linux") {
            "DejaVu Sans"
        } else {
            "Arial"
        });
        Arc::new(db)
    });
    let options = usvg::Options {
        fontdb: Arc::clone(&FONTS),
        font_family: "sans-serif".into(),
        image_href_resolver: usvg::ImageHrefResolver {
            resolve_data: Box::new(|_, _, _| None),
            resolve_string: Box::new(|_, _| None),
        },
        ..Default::default()
    };
    let tree = usvg::Tree::from_str(text, &options).map_err(|_| BAD)?;
    let size = tree.size();
    let scale = EDGE as f32 / size.width().max(size.height());
    let width = (size.width() * scale).round() as u32;
    let height = (size.height() * scale).round() as u32;
    let mut canvas = tiny_skia::Pixmap::new(width, height).ok_or(BAD)?;
    resvg::render(
        &tree,
        tiny_skia::Transform::from_scale(scale, scale),
        &mut canvas.as_mut(),
    );
    if !canvas.pixels().iter().any(|p| p.alpha() != 0) {
        return Err("The SVG is empty. Embed shapes and text or upload a rendered PNG.".into());
    }
    Ok((canvas.encode_png().map_err(|_| BAD)?, width, height))
}

fn raster(encoded: &str) -> Result<(Vec<u8>, u32, u32), String> {
    if encoded.len() > 5_592_408 {
        return Err(LARGE.into());
    }
    let bytes = STANDARD.decode(encoded).map_err(|_| BAD)?;
    if bytes.len() > 4 * 1024 * 1024 {
        return Err(LARGE.into());
    }
    let format = image::guess_format(&bytes).map_err(|_| BAD)?;
    if !matches!(
        format,
        ImageFormat::Png | ImageFormat::Jpeg | ImageFormat::WebP
    ) {
        return Err(BAD.into());
    }
    let mut reader = ImageReader::with_format(Cursor::new(bytes), format);
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(10000);
    limits.max_image_height = Some(10000);
    limits.max_alloc = Some(128 * 1024 * 1024);
    reader.limits(limits);
    let mut decoder = reader.into_decoder().map_err(|_| BAD)?;
    let (w, h) = decoder.dimensions();
    if u64::from(w) * u64::from(h) > 24_000_000 {
        return Err(LARGE.into());
    }
    let rotation = decoder.orientation().ok();
    let mut img = DynamicImage::from_decoder(decoder).map_err(|_| BAD)?;
    if let Some(r) = rotation {
        img.apply_orientation(r);
    }
    if w.max(h) > EDGE {
        img = img.thumbnail(EDGE, EDGE);
    }
    let mut out = Cursor::new(Vec::new());
    img.write_to(&mut out, ImageFormat::Png).map_err(|_| BAD)?;
    Ok((out.into_inner(), img.width(), img.height()))
}

pub fn store(root: &Path, args: &Value) -> Result<Value, String> {
    let (png, width, height) = match (args.get("svg"), args.get("data")) {
        (Some(Value::String(text)), None) => vector(text)?,
        (None, Some(Value::String(data))) => raster(data)?,
        _ => return Err(BAD.into()),
    };
    let digest = blake3::hash(&png).to_hex().to_string();
    let dir = root.join("MeetingArt");
    std::fs::create_dir_all(&dir).map_err(|_| "Cannot create the meeting artwork folder.")?;
    let file = dir.join(format!("{digest}.png"));
    if !file.is_file() {
        crate::save::atomic(&file, &png)?;
    }
    Ok(json!({"asset":digest, "width":width, "height":height}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn artwork_is_standalone_and_reusable() {
        let tmp = tempfile::tempdir().unwrap();
        let data = json!({"svg":r#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 4"><rect width="8" height="4" fill="navy"/></svg>"#});
        let info = store(tmp.path(), &data).unwrap();
        assert_eq!(info["width"], 2048);
        assert_eq!(info["height"], 1024);
        assert_eq!(info, store(tmp.path(), &data).unwrap());
        let path = tmp
            .path()
            .join("MeetingArt")
            .join(format!("{}.png", info["asset"].as_str().unwrap()));
        let image = std::fs::read(path).unwrap();
        let copy = store(tmp.path(), &json!({"data":STANDARD.encode(&image)})).unwrap();
        assert_eq!(copy["width"], info["width"]);
        for invalid in [
            json!({"path":"/etc/passwd"}),
            json!({"svg":"<!DOCTYPE svg>"}),
            json!({"data":"invalid"}),
            json!({"svg":"<svg/>"}),
        ] {
            assert!(store(tmp.path(), &invalid).is_err());
        }
    }
}
