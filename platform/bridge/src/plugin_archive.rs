use godot::prelude::*;
use std::collections::HashSet;
use std::io::{Cursor, Read};
use zip::ZipArchive;

const MIB: usize = 1024 * 1024;
const MAX_ARCHIVE: usize = 16 * MIB;
// A place, its characters and its Builder collections fit in one package.
const MAX_EXPANDED: usize = 48 * MIB;
const MAX_ENTRIES: usize = 128;

#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct NookenPluginArchive;

#[godot_api]
impl NookenPluginArchive {
    #[func]
    fn read_package(&self, data: PackedByteArray, manifest_only: bool) -> VarDictionary {
        let mut result = VarDictionary::new();

        match read_package(data.as_slice(), manifest_only) {
            Ok(files) => result.set("files", &files.to_variant()),
            Err(error) => result.set("error", &GString::from(&error).to_variant()),
        }

        result
    }
}

fn read_package(data: &[u8], manifest_only: bool) -> Result<VarDictionary, String> {
    let mut files = VarDictionary::new();

    for (name, bytes) in read_entries(data, manifest_only)? {
        files.set(
            &GString::from(&name).to_variant(),
            &PackedByteArray::from(bytes.as_slice()).to_variant(),
        );
    }

    Ok(files)
}

fn read_entries(data: &[u8], manifest_only: bool) -> Result<Vec<(String, Vec<u8>)>, String> {
    if data.len() > MAX_ARCHIVE {
        return Err("A plugin package can be at most 16 MiB.".into());
    }

    let mut archive = ZipArchive::new(Cursor::new(data)).map_err(|_| "This is not a readable ZIP package.")?;

    if archive.len() > MAX_ENTRIES {
        return Err("A plugin package can contain at most 128 entries.".into());
    }

    let mut seen = HashSet::new();
    let mut files = Vec::new();
    let mut expanded = 0usize;

    for index in 0..archive.len() {

        let mut entry = archive.by_index(index).map_err(|_| "A plugin package entry could not be opened.")?;
        let name = entry.name().trim_end_matches('/').to_owned();

        if !safe_path(&name) || entry.is_symlink() || !seen.insert(name.to_ascii_lowercase()) {
            return Err("The package has an invalid or repeated file path.".into());
        }

        if entry.is_dir() {
            continue;
        }

        let Some(limit) = file_limit(&name) else {
            return Err(format!("Unsupported plugin file: {name}."));
        };

        let size = usize::try_from(entry.size()).unwrap_or(usize::MAX);

        expanded = expanded.saturating_add(size);

        if size > limit || expanded > MAX_EXPANDED {
            return Err("The package contains too much uncompressed data.".into());
        }

        if manifest_only && name != "plugin.json" {
            continue;
        }

        let mut bytes = Vec::with_capacity(size);

        (&mut entry)
            .take(size as u64 + 1)
            .read_to_end(&mut bytes)
            .map_err(|_| format!("Could not unpack {name}."))?;

        if bytes.len() != size {
            return Err(format!("The size of {name} does not match the archive."));
        }

        files.push((name, bytes));

    }

    if !files.iter().any(|(name, _)| name == "plugin.json") {
        return Err("Put plugin.json at the top level of the package.".into());
    }

    Ok(files)
}

/// The largest unpacked size allowed for one package file, or None for a file type packages can't hold.
fn file_limit(name: &str) -> Option<usize> {
    Some(match name {
        "plugin.json" => 64 * 1024,
        "LICENSE" | "LICENSE.txt" | "README.txt" => 64 * 1024,
        // A place panorama is a full-width painting; other images stay far smaller.
        path if path.ends_with(".png") => 4 * MIB,
        path if path.ends_with(".wasm") => MIB,
        path if path.starts_with("fonts/") && (path.ends_with(".ttf") || path.ends_with(".otf")) => MIB,
        path if path.ends_with(".glb") => 20 * MIB,
        path if path.starts_with("locations/") && path.ends_with(".json") => 128 * 1024,
        _ => return None,
    })
}

fn safe_path(path: &str) -> bool {
    !path.is_empty()
        && path.len() <= 180
        && path.split('/').all(|segment| {
            !segment.is_empty()
                && !segment.starts_with('.')
                && segment
                    .bytes()
                    .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.'))
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn package(entries: usize, each: usize) -> Vec<u8> {
        use std::io::Write;

        let mut zip = zip::ZipWriter::new(Cursor::new(Vec::new()));
        let options = zip::write::SimpleFileOptions::default();

        zip.start_file("plugin.json", options).unwrap();
        zip.write_all(b"{}").unwrap();

        for index in 1..entries {

            zip.start_file(format!("models/{index}.glb"), options).unwrap();
            zip.write_all(&vec![0; each]).unwrap();

        }

        zip.finish().unwrap().into_inner()
    }

    #[test]
    fn a_town_with_its_people_and_builder_pieces_fits_one_package() {
        // Gideon Bay: 96 files and 40 MiB unpacked.
        assert!(read_entries(&package(96, 420 * 1024), false).is_ok());
        assert!(read_entries(&package(128, 1024), false).is_ok());
        assert!(read_entries(&package(129, 1024), false).unwrap_err().contains("128 entries"));
        assert!(read_entries(&package(4, 17 * MIB), false).unwrap_err().contains("too much"));
    }

    #[test]
    fn a_panorama_png_may_be_larger_than_other_files() {
        assert_eq!(file_limit("island/bay.png"), Some(4 * MIB));
        assert_eq!(file_limit("guest.wasm"), Some(MIB));
        assert_eq!(file_limit("fonts/body.ttf"), Some(MIB));
        assert_eq!(file_limit("island/town.glb"), Some(20 * MIB));
        assert_eq!(file_limit("plugin.json"), Some(64 * 1024));
        assert_eq!(file_limit("script.gd"), None);
    }
}
