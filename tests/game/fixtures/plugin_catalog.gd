extends RefCounted
## Stable, offline pages for the Settings tests, pixel audit and Web preview.
const SLUG := "nooken-snapmaker-u1-plugin"
const COMMUNITY_PATH := "milewski/" + SLUG
const SNAPMAKER := {
    "slug": SLUG, "name": "Snapmaker U1", "manifest_id": "milewski.nooken-snapmaker-u1-plugin",
    "community_path": COMMUNITY_PATH,
    "publisher": "milewski", "version": "1.0.2", "type": "external", "minimum_game_version": "1.1.0",
    "description": "See print progress, temperatures, and camera previews from a paired Snapmaker U1 in Nooken.",
    "source_url": "https://github.com/milewski/nooken-snapmaker-u1-plugin", "permissions": ["printer_status", "hud"],
    "download_url": null,
}
const OFFICE := {
    "slug": "office", "name": "Office", "manifest_id": "nooken.office", "publisher": "Nooken",
    "version": "2.0.1", "type": "zip", "minimum_game_version": "0.1.0-beta", "permissions": [],
    "source_url": "https://github.com/nooken-dev/nooken-plugins/tree/main/plugins/office",
    "description": "Visit two floors of studios, desks and meeting rooms.",
}


static func get_page(url: String) -> Dictionary:
    if url.ends_with("/" + SLUG): return {"data": SNAPMAKER}
    if url.ends_with("/office"): return {"data": OFFICE}
    return {"data": [OFFICE, SNAPMAKER]}
