extends RefCounted
## Stable, offline pages for the Settings tests and pixel audit.
const SLUG := "harbor-lens"
const COMMUNITY_PATH := "example/" + SLUG
const REPOSITORY := "https://github.com/" + COMMUNITY_PATH
const MANIFEST_URL := "https://raw.githubusercontent.com/" + COMMUNITY_PATH + "/HEAD/plugin.json"
const GITHUB := {
    "id": "example." + SLUG, "name": "Harbor Lens", "api": 1, "version": "1.1.0",
    "min_game_version": "0.1.0-beta", "permissions": ["loopback_http"], "wasm": "example.wasm",
    "description": "Follow a time-lapse of the harbor.",
    "commands": [{"id": "open-gallery", "name": "Open gallery"}],
    "local_service": {"port": 49152, "status_path": "/progress", "page_path": "/gallery", "command": "open-gallery"},
    "package_url": REPOSITORY + "/releases/download/v1.1.0/harbor-lens.zip",
}
const COMMUNITY := {
    "slug": SLUG, "name": "Harbor Lens", "manifest_id": "example." + SLUG,
    "community_path": COMMUNITY_PATH,
    "publisher": "example", "version": "1.0.0", "type": "external", "minimum_game_version": "0.1.0-beta",
    "description": "Follow a time-lapse of the harbor.",
    "source_url": REPOSITORY, "permissions": ["loopback_http"],
    "download_url": null,
}
const OFFICE := {
    "slug": "office", "name": "Office", "manifest_id": "nooken.office", "publisher": "Nooken",
    "version": "2.0.1", "type": "zip", "minimum_game_version": "0.1.0-beta", "permissions": [],
    "source_url": "https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/office",
    "description": "Visit two floors of studios, desks and meeting rooms.",
}


static func get_page(url: String) -> Dictionary:
    if url == MANIFEST_URL: return GITHUB
    if url.ends_with("/" + SLUG): return {"data": COMMUNITY}
    if url.ends_with("/office"): return {"data": OFFICE}
    return {"data": [OFFICE, COMMUNITY]}
