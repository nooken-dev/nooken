fn main() {
    // The include_dir! macro embeds the local editor. New worker filenames
    // must also invalidate cached DLLs even when no Rust source changed.
    println!("cargo::rerun-if-changed=../workbench/dist");
}
