//! Command compatibility tests using pending tabs so no `WebView2` window is required.

use super::*;

#[test]
fn unknown_name_waits_for_the_selected_pane_and_updates_main_bounds() {
    let mut browser = Browser::default();
    let root = Path::new("browser-test");
    let new_bounds = [6, 10, 800, 400];

    assert_eq!(
        browser.command(root, 123, "unrecognized", "", new_bounds).unwrap_err(),
        "Open a tab first."
    );
    assert_eq!(browser.host, 123);
    assert_eq!(browser.root, root);
    assert_eq!(browser.bounds, new_bounds);

    let reference_bounds = [21, 45, 500, 350];

    assert_eq!(
        browser.command(root, 123, "ref_unrecognized", "", reference_bounds).unwrap_err(),
        "Choose a reference tab."
    );
    assert_eq!(browser.bounds, new_bounds);

    browser.reference = Some(37);

    assert_eq!(
        browser.command(root, 123, "ref_unrecognized", "", reference_bounds).unwrap_err(),
        "That tab has closed."
    );
}

#[test]
fn pending_tabs_are_reported_before_unknown_commands_or_invalid_payloads() {
    let mut browser = Browser::default();
    let root = Path::new("browser-test");

    browser
        .command(root, 0, "restore", r#"{"urls":["https://example.org/"]}"#, [0; 4])
        .unwrap();
    browser.reference = Some(browser.tabs[0].id);

    for operation in ["unrecognized", "ref_unrecognized", "ref_status", "clip", "ref_clip"] {
        assert_eq!(
            browser.command(root, 0, operation, "invalid", [0; 4]).unwrap_err(),
            "Select this tab to load it.",
            "{operation}"
        );
    }
}

#[test]
fn floating_resize_does_not_bind_or_resize_the_main_window() {
    let mut browser = Browser::default();
    let main_bounds = browser.bounds;

    let status = browser
        .command(Path::new("browser-test"), 456, "pip_resize", "", [2, 3, 640, 360])
        .unwrap();

    assert_eq!(status["visible"], false);
    assert_eq!(browser.host, 0);
    assert_eq!(browser.bounds, main_bounds);
}

#[test]
fn empty_deck_tab_cycles_preserve_the_open_tab_error() {
    let mut browser = Browser::default();
    let root = Path::new("browser-test");

    for operation in ["next", "previous"] {
        assert_eq!(browser.command(root, 0, operation, "", [0; 4]).unwrap_err(), "Open a tab first.");
    }
}

#[test]
fn close_with_invalid_index_falls_back_to_the_current_tab() {
    let mut browser = Browser::default();
    let root = Path::new("browser-test");

    browser
        .command(
            root,
            0,
            "restore",
            r#"{"urls":["https://example.org/","https://example.com/"],"current":1}"#,
            [0; 4],
        )
        .unwrap();

    let status = browser.command(root, 0, "close", "invalid", [0; 4]).unwrap();

    assert_eq!(status["tabs"][0]["url"], "https://example.org/");
    assert_eq!(status["tabs"].as_array().unwrap().len(), 1);
    assert_eq!(status["current"], 0);
}

#[test]
fn unknown_provider_label_keeps_the_duckduckgo_fallback() {
    let mut browser = Browser::default();
    let root = Path::new("browser-test");

    browser.command(root, 0, "provider", "Bing", [0; 4]).unwrap();

    assert_eq!(
        super::super::destination("low tide", browser.provider).unwrap(),
        "https://www.bing.com/search?q=low+tide"
    );

    browser.command(root, 0, "provider", "legacy provider", [0; 4]).unwrap();

    assert_eq!(
        super::super::destination("low tide", browser.provider).unwrap(),
        "https://duckduckgo.com/?q=low+tide"
    );
}

#[test]
fn reference_prefix_only_routes_page_commands() {
    assert!(matches!(
        Command::parse("ref_go", "https://example.org/"),
        Command::Page {
            pane: PagePane::Reference,
            action: Some(PageCommand::Navigate("https://example.org/")),
        }
    ));

    assert!(matches!(
        Command::parse("ref_pip_resize", ""),
        Command::Page {
            pane: PagePane::Reference,
            action: None
        }
    ));
}

#[test]
fn download_actions_report_unavailable_transfer_ids() {
    let mut browser = Browser::default();
    let root = Path::new("browser-test");

    for operation in ["pause_download", "resume_download", "cancel_download"] {
        assert_eq!(
            browser.command(root, 0, operation, "expired", [0; 4]).unwrap_err(),
            "That download has finished."
        );
    }
}
