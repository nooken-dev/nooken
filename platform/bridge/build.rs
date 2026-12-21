fn main() {
    // The include_dir! macro embeds the local editor. New worker filenames
    // must also invalidate cached DLLs even when no Rust source changed.
    if std::env::var_os("CARGO_FEATURE_GODOT").is_none() {
        println!("cargo::rerun-if-changed=../../experiments/workbench/dist");
    }
}
