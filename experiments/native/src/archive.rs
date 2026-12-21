//! Read just the chosen object. There is no directory browser in GameOS.
use bevy_egui::egui;
use std::{fs, io::{self,Read},path::Path,sync::mpsc::{self,Receiver},thread};

pub const LIMIT: usize = 128 * 1024;

pub enum Preview {
    Text(String),
    Image(egui::ColorImage),
    Other,
}
pub fn read_preview(path: &Path) -> io::Result<Preview> {
    if !path.is_file() { return Ok(Preview::Other); }
    let ext = path.extension().unwrap_or_default().to_string_lossy().to_ascii_lowercase();
    if matches!(ext.as_str(),"png"|"jpg"|"jpeg") {
        let mut reader = image::ImageReader::open(path)?;
        let mut limits = image::Limits::default();
        limits.max_image_width = Some(12_000);
        limits.max_image_height = Some(12_000);
        limits.max_alloc = Some(320 * 1024 * 1024);
        reader.limits(limits);
        let data = reader.decode().map_err(io::Error::other)?.thumbnail(1600,1200).to_rgba8();
        return Ok(Preview::Image(egui::ColorImage::from_rgba_unmultiplied(
            [data.width() as usize,data.height() as usize], data.as_raw()
        )));
    }
    let mut bytes = Vec::new();
    fs::File::open(path)?.take((LIMIT+1) as u64).read_to_end(&mut bytes)?;
    if bytes.contains(&0) {return Ok(Preview::Other);}
    let truncated = bytes.len()>LIMIT;
    bytes.truncate(LIMIT);
    if truncated && let Err(e) = std::str::from_utf8(&bytes) && e.error_len().is_none() {
        bytes.truncate(e.valid_up_to());
    }
    let Ok(mut s) = String::from_utf8(bytes) else { return Ok(Preview::Other); };
    if truncated { s.push_str("\n\n… Showing the first 128 KB."); }
    Ok(Preview::Text(s))
}

// Each request owns a one-shot receiver. Navigating away drops it so a slow
// previous read can never replace the newly selected folder or document.
pub struct ReadJob<T>(Receiver<io::Result<T>>);
impl<T: Send+'static> ReadJob<T> {
    pub fn new(f: impl FnOnce()->io::Result<T> + Send + 'static) -> Self {
        let (tx,rx) = mpsc::channel();
        thread::spawn(move || { let _ = tx.send(f()); });
        Self(rx)
    }
    pub fn poll(&self) -> Option<io::Result<T>> {
        match self.0.try_recv() {
            Ok(value) => Some(value),
            Err(mpsc::TryRecvError::Empty) => None,
            Err(_) => Some(Err(io::Error::other("File operation stopped"))),
        }
    }
}


#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn preview_bounds_and_unicode() {
        let root = tempfile::tempdir().unwrap();
        let p = root.path().join("test.txt");
        fs::write(&p, "海".repeat(LIMIT)).unwrap();
        let Preview::Text(text) = read_preview(&p).unwrap() else {panic!()};
        assert!(text.len()<LIMIT+60 && text.contains("128 KB"));
        fs::write(&p,[1,0,1]).unwrap();
        assert!(matches!(read_preview(&p).unwrap(),Preview::Other));
    }
    #[test]
    fn image_preview_reads_real_pixels() {
        let root = tempfile::tempdir().unwrap();
        let p = root.path().join("test.png");
        image::RgbImage::new(4,2).save(&p).unwrap();
        let Preview::Image(image) = read_preview(&p).unwrap() else {panic!()};
        assert_eq!(image.width(),image.height()*2);
    }
}

