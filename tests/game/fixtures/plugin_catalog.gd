extends RefCounted
## Stable, offline pages for the Settings tests and pixel audit.
const SLUG := "nooken-snapmaker-u1-plugin"
const COMMUNITY_PATH := "milewski/" + SLUG
const REPOSITORY := "https://github.com/" + COMMUNITY_PATH
const MANIFEST_URL := "https://raw.githubusercontent.com/" + COMMUNITY_PATH + "/HEAD/plugin.json"
const GITHUB := {
    "id": "milewski." + SLUG, "name": "Snapmaker U1", "api": 1, "version": "1.1.0",
    "min_game_version": "0.1.0-beta", "permissions": ["loopback_http"], "wasm": "snapmaker.wasm",
    "description": "Follow your Snapmaker U1 print in the HUD and open its camera, temperatures, and spool information.",
    "commands": [{"id": "open-dashboard", "name": "Open printer dashboard"}],
    "local_service": {"port": 37462, "status_path": "/status", "page_path": "/dashboard", "command": "open-dashboard"},
    "package_url": REPOSITORY + "/releases/download/v1.1.0/snapmaker-u1.zip",
}
const SNAPMAKER := {
    "slug": SLUG, "name": "Snapmaker U1", "manifest_id": "milewski.nooken-snapmaker-u1-plugin",
    "community_path": COMMUNITY_PATH,
    "publisher": "milewski", "version": "1.0.8", "type": "external", "minimum_game_version": "0.1.0-beta",
    "description": "See print progress, temperatures, and camera previews from a paired Snapmaker U1 in Nooken.",
    "source_url": "https://github.com/milewski/nooken-snapmaker-u1-plugin", "permissions": ["local_network"],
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
    if url.ends_with("/" + SLUG): return {"data": SNAPMAKER}
    if url.ends_with("/office"): return {"data": OFFICE}
    return {"data": [OFFICE, SNAPMAKER]}
