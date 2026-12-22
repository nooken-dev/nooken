//! Plain-text pagination and PDF, photo, and video decoding.

use std::fs::File;
use std::io::Read;
use std::str;

use base64::Engine as _;
use base64::engine::general_purpose::STANDARD;
use serde_json::{Map, Value, json};

use super::copy::SourceKind;
use super::process::{Decoder, Program};
use super::{PdfView, ReaderError, Reply, Selection};

/// Characters returned in one text page.
const PAGE_CHARACTERS: usize = 12_000;
/// Largest JPEG payload that fits in a meeting-source reply before encoding.
const MAX_IMAGE: usize = 600 * 1024;
/// Single-file demuxers allowed for video footage.
const VIDEO_FORMATS: &str = "mov,mp4,m4a,3gp,3g2,mj2,matroska,webm,avi,ogg,mpeg,mpegts,asf,flv,mxf";
/// Single-file demuxers allowed for photos.
const IMAGE_FORMATS: &str = "png_pipe,jpeg_pipe,webp_pipe,gif,bmp_pipe,tiff_pipe";

/// Reads the selected view from a previously verified island copy.
///
/// # Errors
/// Returns an error if the source cannot be read, decoded, or returned within the format and size limits.
pub(super) fn read(mut file: File, selection: &Selection) -> Result<Reply, ReaderError> {
    let mut decoder = Decoder::new(&mut file);
    match selection {
        Selection::Text(offset) => {
            let mut data = Vec::new();
            let limit = SourceKind::Text.byte_limit();
            file.take(limit + 1).read_to_end(&mut data)?;
            if data.len() as u64 > limit {
                return Err(ReaderError::CopyTooLarge(SourceKind::Text));
            }
            text_chunk(&data, *offset)
        }
        Selection::Pdf { page, view } => read_pdf(&mut decoder, *page, *view),
        Selection::Image => read_media(&mut decoder, None),
        Selection::Video(seconds) => read_media(&mut decoder, Some(*seconds)),
    }
}

/// Returns a chunk from a UTF-8 document after removing its optional BOM.
///
/// # Errors
/// Returns an error for invalid UTF-8, embedded NULs, or a character offset beyond the end.
fn text_chunk(data: &[u8], offset: usize) -> Result<Reply, ReaderError> {
    let text = str::from_utf8(data)?;
    let text = text.strip_prefix('\u{feff}').unwrap_or(text);
    if text.contains('\0') {
        return Err(ReaderError::NotPlainText);
    }
    let length = text.chars().count();
    if offset > length {
        return Err(ReaderError::OffsetOutOfBounds);
    }
    let chunk: String = text.chars().skip(offset).take(PAGE_CHARACTERS).collect();
    let mut reply = Map::from_iter([
        ("text".into(), Value::from(chunk)),
        ("offset".into(), json!(offset)),
        ("characters".into(), json!(length)),
    ]);
    if offset + PAGE_CHARACTERS < length {
        reply.insert("next_offset".into(), json!(offset + PAGE_CHARACTERS));
    }
    Ok(reply)
}

/// Wraps complete, bounded JPEG data in the MCP image shape.
///
/// # Errors
/// Returns an error if the decoder produced an incomplete or oversized frame.
fn jpeg(data: &[u8]) -> Result<Reply, ReaderError> {
    if !data.starts_with(b"\xff\xd8") || !data.ends_with(b"\xff\xd9") {
        return Err(ReaderError::InvalidFrame);
    }
    if data.len() > MAX_IMAGE {
        return Err(ReaderError::FrameTooLarge);
    }
    let image = json!({"type": "image", "mimeType": "image/jpeg", "data": STANDARD.encode(data)});
    Ok(Map::from_iter([("image".into(), image)]))
}

/// Extracts the numeric page count from the C-locale `pdfinfo` report.
fn page_count(data: &[u8]) -> Option<u64> {
    data.split(|&byte| byte == b'\n')
        .filter_map(|line| line.strip_prefix(b"Pages:"))
        .find_map(|value| {
            let value = value.trim_ascii_start();
            let length = value.iter().position(|byte| !byte.is_ascii_digit()).unwrap_or(value.len());
            str::from_utf8(&value[..length]).ok()?.parse().ok()
        })
}

/// Reads a one-based PDF page with Poppler and returns page metadata alongside its content.
///
/// # Errors
/// Returns an error if the page count, page index, selected content, or decoder output is invalid.
fn read_pdf(decoder: &mut Decoder<'_>, page: u64, view: PdfView) -> Result<Reply, ReaderError> {
    let info = decoder.run(Program::PdfInfo, &["-"])?;
    let pages = page_count(&info).ok_or(ReaderError::MissingPageCount)?;
    if !(1..=pages).contains(&page) {
        return Err(ReaderError::PageOutOfBounds(pages));
    }
    let page_number = page.to_string();
    let page_arguments = ["-f", &page_number, "-l", &page_number];
    let mut reply = match view {
        PdfView::Text(offset) => {
            let arguments: Vec<_> = page_arguments.into_iter().chain(["-enc", "UTF-8", "-nopgbrk", "-", "-"]).collect();
            let data = decoder.run(Program::PdfText, &arguments)?;
            let mut reply = text_chunk(&data, offset)?;
            if data.trim_ascii().is_empty() {
                reply.insert(
                    "hint".into(),
                    Value::from("No embedded text on this page. Use view=image to inspect the scan."),
                );
            }
            reply
        }
        PdfView::Image => {
            let arguments: Vec<_> = page_arguments
                .into_iter()
                .chain(["-scale-to", "1440", "-singlefile", "-jpeg", "-jpegopt", "quality=78", "-"])
                .collect();
            jpeg(&decoder.run(Program::PdfImage, &arguments)?)?
        }
    };
    reply.insert("page".into(), json!(page));
    reply.insert("pages".into(), json!(pages));
    Ok(reply)
}

/// Reads one frame from the approved single-file demuxers via standard input.
///
/// When `seconds` is provided, probes video duration and seeks to the requested time. Otherwise reads a photo.
///
/// # Errors
/// Returns an error for an invalid timestamp, unavailable frame, or decoder failure.
fn read_media(decoder: &mut Decoder<'_>, seconds: Option<f64>) -> Result<Reply, ReaderError> {
    let formats = if seconds.is_some() { VIDEO_FORMATS } else { IMAGE_FORMATS };
    let decoder_arguments = [
        "-loglevel",
        "error",
        "-protocol_whitelist",
        "fd",
        "-format_whitelist",
        formats,
        "-fd",
        "0",
    ];
    let mut result = Map::new();
    if let Some(seconds) = seconds {
        let arguments: Vec<_> = decoder_arguments
            .into_iter()
            .chain(["-show_entries", "format=duration", "-of", "csv=p=0", "fd:"])
            .collect();
        let duration = decoder.run(Program::MediaProbe, &arguments)?;
        let duration = duration.trim_ascii();
        if !duration.is_empty() && duration != b"N/A" {
            let duration = str::from_utf8(duration)
                .ok()
                .and_then(|text| text.parse::<f64>().ok())
                .ok_or(ReaderError::InvalidRequest)?;
            if duration.is_finite() {
                if seconds >= duration {
                    return Err(ReaderError::TimestampOutOfBounds(duration));
                }
                result.insert("duration_seconds".into(), json!(duration));
            }
        }
        result.insert("seconds".into(), json!(seconds));
    }
    let mut arguments = vec!["-nostdin", "-threads", "2", "-filter_threads", "1"];
    arguments.extend(decoder_arguments);
    let timestamp = seconds.filter(|seconds| *seconds > 0.0).map(|seconds| seconds.to_string());
    if let Some(timestamp) = &timestamp {
        arguments.extend(["-ss", timestamp.as_str()]);
    }
    arguments.extend([
        "-i",
        "fd:",
        "-map",
        "0:v:0",
        "-frames:v",
        "1",
        "-an",
        "-sn",
        "-dn",
        "-vf",
        r"scale=min(1024\,iw):min(1024\,ih):force_original_aspect_ratio=decrease",
        "-threads",
        "2",
        "-q:v",
        "5",
        "-c:v",
        "mjpeg",
        "-f",
        "image2pipe",
        "pipe:1",
    ]);
    result.extend(jpeg(&decoder.run(Program::MediaFrame, &arguments)?)?);
    Ok(result)
}

/// Checks paging and result boundaries without requiring external programs.
#[cfg(test)]
mod tests {
    use super::*;

    /// The initial BOM consumes no character offset and multibyte characters count once.
    #[test]
    fn text_chunk_indexes_unicode_after_the_bom() {
        let document = format!("\u{feff}{}end", "鳥".repeat(PAGE_CHARACTERS));
        let first = text_chunk(document.as_bytes(), 0).unwrap();
        let tail = text_chunk(document.as_bytes(), PAGE_CHARACTERS).unwrap();
        assert_eq!(first.get("next_offset"), Some(&json!(PAGE_CHARACTERS)));
        assert_eq!(
            tail,
            Map::from_iter([
                ("text".into(), json!("end")),
                ("offset".into(), json!(PAGE_CHARACTERS)),
                ("characters".into(), json!(PAGE_CHARACTERS + 3)),
            ])
        );
    }

    /// A decoder response must fit in the game's image budget even with valid framing.
    #[test]
    fn jpeg_rejects_an_oversized_complete_frame() {
        let mut frame = b"\xff\xd8".to_vec();
        frame.resize(MAX_IMAGE, 0);
        frame.extend(b"\xff\xd9");
        assert!(matches!(jpeg(&frame), Err(ReaderError::FrameTooLarge)));
    }
}
