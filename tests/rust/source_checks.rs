//! Exercise the locked checker against disposable source trees, including failures.

use std::fs;
use std::process::{Command, Output};

use tempfile::TempDir;

/// A minimal checkout with the production formatting configuration.
fn checkout() -> TempDir {
    let root = tempfile::tempdir().unwrap();
    for directory in [
        "platform/window-manager/src/nested",
        "platform/linux/compositor/src",
        "platform/linux/compositor/share/src",
        "platform/linux/desktop/outputs/src",
        "scripts/rust-checks/src",
        "tests/rust",
        "platform/bridge/src",
        "platform/linux/bridge/src",
        "platform/macos",
    ] {
        fs::create_dir_all(root.path().join(directory)).unwrap();
    }
    fs::write(
        root.path().join("platform/bridge/rustfmt.toml"),
        include_str!("../../platform/bridge/rustfmt.toml"),
    )
    .unwrap();
    for file in [
        "platform/macos/claude.rs",
        "platform/macos/desktop.rs",
        "platform/linux/compositor/build.rs",
    ] {
        fs::write(root.path().join(file), "fn valid() {}\n").unwrap();
    }
    root
}

/// Run the actual binary with a private working directory per test.
fn run(root: &TempDir, arguments: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_landside-rust-checks"))
        .current_dir(root.path())
        .args(arguments)
        .output()
        .unwrap()
}

#[test]
fn reports_nested_declarations_without_renaming_them() {
    let root = checkout();
    let paths = [
        "platform/window-manager/src/nested/input.rs",
        "platform/linux/compositor/src/cursor.rs",
        "platform/linux/compositor/share/src/session.rs",
        "platform/linux/desktop/outputs/src/seat.rs",
    ];
    let source = "fn update() {\n    let i = 1;\n}\n";
    for path in paths {
        fs::write(root.path().join(path), source).unwrap();
    }
    let bridge = root.path().join("platform/bridge/src/first.rs");
    let original = "fn launch(){}\n";
    fs::write(&bridge, original).unwrap();
    for mode in ["--check", "--fix"] {
        let output = run(&root, &[mode]);
        assert_eq!(output.status.code(), Some(1));
        let diagnostics = String::from_utf8(output.stderr).unwrap();
        assert_eq!(
            diagnostics.matches("[bclippy::variable_names]").count(),
            paths.len(),
            "{diagnostics}"
        );
        for path in paths {
            let location = format!("{path}:2:9:");
            assert!(diagnostics.replace('\\', "/").contains(&location), "{diagnostics}");
            assert_eq!(fs::read_to_string(root.path().join(path)).unwrap(), source);
        }
        assert_eq!(fs::read_to_string(&bridge).unwrap(), original);
    }
}

#[test]
fn bridge_fix_combines_rustfmt_and_padding_and_is_idempotent() {
    let root = checkout();
    let path = root.path().join("platform/linux/bridge/src/example.rs");
    let original = "fn launch(){prepare();if ready(){open();focus();}finish();}\n";
    fs::write(&path, original).unwrap();
    let check = run(&root, &[]);
    assert_eq!(check.status.code(), Some(1));
    assert!(String::from_utf8(check.stderr).unwrap().contains("example.rs"));
    assert_eq!(fs::read_to_string(&path).unwrap(), original);

    let expected = "fn launch() {
    prepare();

    if ready() {

        open();
        focus();

    }

    finish();
}
";
    for mode in ["--fix", "--check", "--fix"] {
        let output = run(&root, &[mode]);
        assert!(output.status.success(), "{output:?}");
        assert_eq!(fs::read_to_string(&path).unwrap(), expected);
    }
}

#[test]
fn syntax_failure_leaves_earlier_bridge_files_untouched() {
    let root = checkout();
    let path = root.path().join("platform/bridge/src/first.rs");
    let original = "fn launch(){}\n";
    fs::write(&path, original).unwrap();
    fs::write(root.path().join("platform/macos/desktop.rs"), "fn broken(").unwrap();
    let output = run(&root, &["--fix"]);
    assert_eq!(output.status.code(), Some(1));
    assert!(String::from_utf8(output.stderr).unwrap().contains("desktop.rs"));
    assert_eq!(fs::read_to_string(&path).unwrap(), original);
}

#[test]
fn incompatible_modes_are_rejected_before_formatting() {
    let root = checkout();
    let output = run(&root, &["--check", "--fix"]);
    assert_eq!(output.status.code(), Some(1));
    assert!(String::from_utf8(output.stderr).unwrap().contains("Usage:"));
}
