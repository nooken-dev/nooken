//! Filename classifications and their island metadata representation.

use serde::Serialize;

/// Classification assigned to a newly selected file from its name.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub(crate) enum FileKind {
    /// Image eligible for island previews.
    Photo,
    /// Video recording.
    Tape,
    /// Audio recording.
    Disc,
    /// Source or configuration file.
    Code,
    /// Portable document or presentation.
    Pdf,
    /// Table or spreadsheet.
    Sheet,
    /// Model or toolpath.
    Model,
    /// Email message or mailbox.
    Mail,
    /// Text or word-processing document.
    Paper,
    /// Generic stored file without a more specific classification.
    Archive,
}

impl FileKind {
    /// Classifies an already normalized suffix, including the legacy fallback to a generic file.
    fn from_suffix(suffix: &str) -> Self {
        match suffix {
            "jpg" | "jpeg" | "png" | "webp" | "gif" | "bmp" | "tiff" | "tif" => Self::Photo,
            "mp4" | "m4v" | "mov" | "avi" | "webm" | "ogv" | "mkv" | "mpg" | "mpeg" | "wmv" | "flv" | "3gp" | "m2ts" | "mxf" => Self::Tape,
            "mp3" | "flac" | "wav" | "ogg" | "oga" | "aiff" | "m4a" | "opus" | "aac" | "wma" => Self::Disc,
            "js" | "jsx" | "cjs" | "mjs" | "ts" | "tsx" | "json" | "html" | "htm" | "css" | "sass" | "scss" | "svelte" | "vue" | "py"
            | "lua" | "gd" | "rs" | "cpp" | "hpp" | "h" | "c" | "cs" | "kt" | "java" | "go" | "r" | "ps1" | "sh" | "gitignore"
            | "swift" | "sql" | "php" | "rb" | "xml" | "svg" | "yaml" | "yml" | "toml" | "zig" | "dart" | "gdshader" | "tscn" | "ini"
            | "dockerfile" => Self::Code,
            "pdf" | "ppt" | "pptx" | "epub" | "odp" => Self::Pdf,
            "xls" | "xlsx" | "xlsm" | "csv" | "tsv" | "ods" | "numbers" => Self::Sheet,
            "obj" | "stl" | "3mf" | "step" | "stp" | "glb" | "gltf" | "blend" | "fbx" | "gcode" | "gco" => Self::Model,
            "eml" | "msg" | "mbox" => Self::Mail,
            "txt" | "md" | "rst" | "rtf" | "doc" | "docx" | "odt" | "tex" | "log" | "pages" | "org" => Self::Paper,
            _ => Self::Archive,
        }
    }
}

/// Returns the case-insensitive suffix. Dotless names such as `Dockerfile` act as their own suffix.
fn normalized_suffix(name: &str) -> String {
    name.rsplit_once('.').map_or(name, |(_, suffix)| suffix).to_ascii_lowercase()
}

/// Chooses the island classification by filename. Import separately validates image contents.
pub(crate) fn classify(name: &str) -> FileKind {
    FileKind::from_suffix(&normalized_suffix(name))
}

/// Identifies filenames whose contents can be checked for use in the built-in text editor.
pub fn text_file(name: &str) -> bool {
    let suffix = normalized_suffix(name);

    FileKind::from_suffix(&suffix) == FileKind::Code
        || matches!(
            suffix.as_str(),
            "txt"
                | "md"
                | "rst"
                | "csv"
                | "tsv"
                | "tex"
                | "log"
                | "org"
                | "readme"
                | "lock"
                | "license"
                | "makefile"
                | "bat"
                | "cmd"
                | "cfg"
                | "glsl"
                | "wgsl"
                | "gitattributes"
                | "editorconfig"
                | "properties"
                | "jsonl"
                | "eml"
                | "cxx"
                | "cc"
                | "hxx"
        )
}
