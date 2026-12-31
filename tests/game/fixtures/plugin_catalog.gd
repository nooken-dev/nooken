extends RefCounted
## Stable, offline pages for the Settings tests and pixel audit.
const SLUG := "harbor-lens"
const COMMUNITY_PATH := "example/" + SLUG
const REPOSITORY := "https://github.com/" + COMMUNITY_PATH
const MANIFEST_URL := "https://raw.githubusercontent.com/" + COMMUNITY_PATH + "/HEAD/plugin.json"
const LENS_ART := "https://raw.githubusercontent.com/example/harbor-lens/main/icon.png"
const OFFICE_ART := "https://dashboard.nooken.dev/plugins/art/office-icon.webp"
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
    "thumbnail_url": LENS_ART,
}
const OFFICE := {
    "slug": "office", "name": "Office", "manifest_id": "nooken.office", "publisher": "Nooken",
    "version": "2.0.1", "type": "zip", "minimum_game_version": "0.1.0-beta", "permissions": [],
    "source_url": "https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/office",
    "description": "Visit two floors of studios, desks and meeting rooms.",
    "thumbnail_url": OFFICE_ART,
}


static func get_page(url: String) -> Variant:
    if url in [LENS_ART, OFFICE_ART]:
        var image := Image.new()
        var badge := "camera" if url == LENS_ART else "dock_office"
        image.load_svg_from_string(FileAccess.get_file_as_string("res://assets/badges/%s.svg" % badge))
        return image.save_png_to_buffer() if url == LENS_ART else image.save_webp_to_buffer(true)
    if url == MANIFEST_URL: return GITHUB
    if url.ends_with("/" + SLUG): return {"data": COMMUNITY}
    if url.ends_with("/office"): return {"data": OFFICE}
    return {"data": [OFFICE, COMMUNITY]}
