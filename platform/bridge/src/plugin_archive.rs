use godot::prelude::*;
use std::collections::HashSet;
use std::io::{Cursor, Read};
use zip::ZipArchive;

const MIB: usize = 1024 * 1024;
const MAX_ARCHIVE: usize = 16 * MIB;
const MAX_EXPANDED: usize = 24 * MIB;
const MAX_ENTRIES: usize = 64;

#[derive(GodotClass)]
#[class(init, base = RefCounted)]
struct NookenPluginArchive;

#[godot_api]
impl NookenPluginArchive {
    #[func]
    fn read_package(&self, data: PackedByteArray, manifest_only: bool) -> VarDictionary {
        let mut result = VarDictionary::new();

        // Only the exact outer bytes reviewed with the player may carry
        // executable resources. Never trust the ID, download URL or manifest.
        let native = crate::plugins::trusted_archive(data.as_slice());

        result.set("native", &native.to_variant());

        match read_package(data.as_slice(), manifest_only, native) {
            Ok(files) => result.set("files", &files.to_variant()),
            Err(error) => result.set("error", &GString::from(&error).to_variant()),
        }

        result
    }
}

fn read_package(data: &[u8], manifest_only: bool, native: bool) -> Result<VarDictionary, String> {
    if data.len() > MAX_ARCHIVE {
        return Err("A plugin package can be at most 16 MiB.".into());
    }

    let mut archive = ZipArchive::new(Cursor::new(data)).map_err(|_| "This is not a readable ZIP package.")?;

    if archive.len() > MAX_ENTRIES {
        return Err("A plugin package can contain at most 64 entries.".into());
    }

    let mut seen = HashSet::new();
    let mut files = VarDictionary::new();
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

        let limit = match name.as_str() {
            "plugin.json" => 64 * 1024,
            "native.zip" if native => MAX_ARCHIVE,
            "layout.json" if native => 128 * 1024,
            "native.zip" | "layout.json" => return Err("This player does not trust this native package. Check for a game update.".into()),
            "LICENSE" | "LICENSE.txt" | "README.txt" => 64 * 1024,
            path if path.ends_with(".png") || path.ends_with(".wasm") => MIB,
            path if path.starts_with("fonts/") && (path.ends_with(".ttf") || path.ends_with(".otf")) => MIB,
            path if path.ends_with(".glb") => 8 * MIB,
            path if path.starts_with("locations/") && path.ends_with(".json") => 128 * 1024,
            _ => return Err(format!("Unsupported plugin file: {name}.")),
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

        files.set(
            &GString::from(&name).to_variant(),
            &PackedByteArray::from(bytes.as_slice()).to_variant(),
        );

    }

    if !files.contains_key("plugin.json") {
        return Err("Put plugin.json at the top level of the package.".into());
    }

    Ok(files)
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
