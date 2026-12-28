#!/usr/bin/env python3
"""Export the Godot island for the offline guide or the website trials."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SUPPORT = ROOT / "scripts/ui-runtime-export"
ENGINE = "4.8.stable.official.6b1d9928d"
WEB_TEMPLATE = "templates/web_nothreads_release.zip"
PREVIEW_TEMPLATE = "templates/web_dlink_nothreads_release.zip"
WEB_LIBRARY = "nooken_window_preview.wasm"
TRIAL_TEMPLATES = {
    "Windows Trial": "templates/windows_release_x86_64.exe",
    "Mac Trial": "templates/macos.zip",
}
TRIAL_DOWNLOADS = {
    # Keep the website's download URLs stable while rebranding the player inside.
    "Windows Trial": Path("windows/Nooken-Trial.exe"),
    "Mac Trial": Path("mac/Nooken-Trial.zip"),
}
SEED = "offline_seed_capture.gd"
SYSTEM_SAMPLE = Path("qa/ui_pixel_system_fixture.gd")
HUD_WIDTH_SAMPLE = Path("qa/ui_pixel_hud_width.gd")
EXTERNAL_PLUGINS = ("christmas", "office", "moon", "snapmaker", "tailscale")
AUDIT_FIXTURES = ("sample_addons.gd", "plugin_catalog.gd", "printer_capture_sample.gd", "tailscale_preview_service.gd",
                  "conference_tv_sample.gd", "window_capture_sample.gd")
ADDON_SAMPLES = tuple(Path("assets/art/samples/addons") / name for name in (
    "harbor-notes.zip", "harbor-colors.zip", "harbor-paint.zip", "neutral-theme.zip",
))
RUNTIME_SCRIPTS = ("offline_audit.gd", "offline_sample.gd", "offline_window_texture.gd")
INCLUDE = ("assets/art/samples/*.bin,assets/art/samples/addons/*.zip,offline_sample.dat,"
           "offline_objects.pack,game.toml,config.d/*.toml,plugins/external/*/manifest.json,plugins/external/*/builder.wasm,plugins/external/*/package.zip,plugins/external/*/areas.json,plugins/external/*/catalog.json,"
           "plugins/*.toml,plugins/**/*.toml")
EXCLUDE = "qa/*,bin/*,desktop/window_texture.gd"


def sha256(path: Path) -> str:
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


class Godot:
    def __init__(self, executable: Path, out: Path):
        self.executable = executable
        self.windows_guest = os.name != "nt" and executable.suffix.lower() == ".exe"
        self.platform = (
            "windows" if self.windows_guest or os.name == "nt" else
            "macos" if os.uname().sysname == "Darwin" else "linux"
        )
        self.env = {key:value for key, value in os.environ.items() if not key.upper().startswith("NOOKEN_")}
        for address in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "DBUS_SESSION_BUS_ADDRESS"):
            self.env.pop(address, None)
        isolation = {
            "APPDATA": out / "engine-user/appdata",
            "XDG_CONFIG_HOME": out / "engine-user/config",
            "XDG_DATA_HOME": out / "engine-user/data",
            "XDG_CACHE_HOME": out / "engine-user/cache",
            "XDG_STATE_HOME": out / "engine-user/state",
            "XDG_RUNTIME_DIR": out / "engine-user/runtime",
        }
        for name, folder in isolation.items():
            folder.mkdir(parents=True, exist_ok=True, mode=0o700)
            self.env[name] = str(folder)
        if self.windows_guest:
            entries = [
                item for item in self.env.get("WSLENV", "").split(":")
                if item and item.split("/", 1)[0].upper() != "APPDATA"
                and not item.split("/", 1)[0].upper().startswith("NOOKEN_")
            ]
            self.env["WSLENV"] = ":".join(entries + ["APPDATA/p", "NOOKEN_GAME_CONFIG/p", "NOOKEN_GAME_CONFIG_SOURCE/p"])
        self.version = subprocess.check_output(
            [str(executable), "--version"], env=self.env, timeout=20, text=True
        ).strip()
        if self.version != ENGINE:
            raise ValueError(f"Use Godot {ENGINE}. This executable reported {self.version!r}.")

    def argument(self, value: str | Path) -> str:
        if isinstance(value, Path) and self.windows_guest:
            return subprocess.check_output(
                ["wslpath", "-w", str(value)], timeout=10, text=True
            ).strip()
        return str(value)

    def run(self, log: Path, *arguments: str | Path) -> None:
        command = [str(self.executable), *(self.argument(value) for value in arguments)]
        with log.open("w", encoding="utf-8") as stream:
            result = subprocess.run(command, env=self.env, stdout=stream, stderr=subprocess.STDOUT, timeout=240)
        diagnostics = log.read_text(encoding="utf-8", errors="replace")
        errors = [line for line in diagnostics.splitlines() if "SCRIPT ERROR" in line or line.startswith("ERROR:")]
        if result.returncode or errors:
            details = "\n".join(errors[:8] or diagnostics.splitlines()[-8:])
            raise RuntimeError(f"Godot failed. See {log}\n{details}")


def resolve_commit(source: str) -> str:
    return subprocess.check_output(
        ["git", "rev-parse", "--verify", "--end-of-options", f"{source}^{{commit}}"],
        cwd=ROOT, timeout=15, text=True,
    ).strip()


def archive_project(project: Path, commit: str) -> None:
    manifests = [f"plugins/{name}/manifest.json" for name in EXTERNAL_PLUGINS]
    manifests.append("extensions/snapmaker/manifest.json")
    gitlink = subprocess.check_output(
        ["git", "ls-tree", commit, "--", "plugins"], cwd=ROOT, timeout=15, text=True,
    ).startswith("160000 commit ")
    present = subprocess.check_output(
        ["git", "ls-tree", "--name-only", commit, "--", *manifests], cwd=ROOT, timeout=15, text=True,
    ).splitlines()
    plugin_roots = [Path(path).parent for path in present]
    paths = ["game", "tests/game", *present, *(f"{path.as_posix()}/godot" for path in plugin_roots)]
    with tempfile.TemporaryDirectory(dir=project.parent) as folder, tempfile.TemporaryFile() as packed:
        staging = Path(folder)
        subprocess.run(["git", "archive", commit, "--", *paths], cwd=ROOT, stdout=packed, check=True)
        packed.seek(0)
        with tarfile.open(fileobj=packed) as archive:
            archive.extractall(staging, filter="data")
        if gitlink:
            subprocess.run(
                [sys.executable, ROOT / "scripts/launch/archive_plugins.py", commit, staging],
                check=True,
            )
            plugin_roots.extend(
                path.parent.relative_to(staging) for path in sorted((staging / "plugins").glob("*/manifest.json"))
            )
        (staging / "game").rename(project)
        (staging / "tests/game").rename(project / "qa")
        for path in plugin_roots:
            source = staging / path
            destination = project / "plugins/external" / source.name
            destination.parent.mkdir(parents=True, exist_ok=True)
            (source / "godot").rename(destination)
            (source / "manifest.json").rename(destination / "manifest.json")


def seed_island(godot: Godot, out: Path, project: Path, bridge: Path) -> dict:
    destination = project / "bin" / ("seed_bridge" + bridge.suffix)
    destination.parent.mkdir()
    shutil.copyfile(bridge, destination)
    platform = godot.platform
    architecture = "" if platform == "macos" else ".x86_64"
    extension = project / "gameos.gdextension"
    extension.write_text(
        '[configuration]\nentry_symbol="gdext_rust_init"\ncompatibility_minimum="4.7"\n'
        '[libraries]\n'
        + "\n".join(f'{platform}.{feature}{architecture}="res://bin/{destination.name}"'
                    for feature in ("debug", "release")) + "\n",
        encoding="utf-8",
    )
    shutil.copyfile(SUPPORT / SEED, project / SEED)
    user_config = out / "seed-config.toml"
    user_config.write_text("[game.session]\nagent_tools_enabled = false\ntutorial_enabled = false\n", encoding="utf-8")
    godot.env["NOOKEN_GAME_CONFIG_SOURCE"] = str(project / "game.toml")
    godot.env["NOOKEN_GAME_CONFIG"] = str(user_config)
    godot.run(out / "seed-import.log", "--headless", "--path", project, "--editor", "--import")
    seed_log = out / "seed.log"
    godot.run(seed_log, "--headless", "--path", project, "--audio-driver", "Dummy",
              "--script", f"res://{SEED}", "--", out)
    prefix = "OFFLINE SAMPLE "
    evidence = next(
        (json.loads(line[len(prefix):]) for line in seed_log.read_text(encoding="utf-8").splitlines()
         if line.startswith(prefix)), None
    )
    if not evidence or not (project / "offline_sample.dat").is_file():
        raise RuntimeError(f"Expected the original island to seed its starting items. See {seed_log}.")

    profile = out / "native-seed-profile"
    sample_objects = sorted((profile / "Objects").rglob("*"))
    with zipfile.ZipFile(project / "offline_objects.pack", "w", zipfile.ZIP_DEFLATED, compresslevel=3) as archive:
        for path in sample_objects:
            if path.is_file():
                archive.write(path, path.relative_to(profile).as_posix())
    extension.unlink()
    destination.unlink()
    (project / SEED).unlink()
    (project / ".godot/extension_list.cfg").unlink(missing_ok=True)
    return evidence


def add_compatibility(project: Path) -> None:
    # Apply the reviewed patch as an ordinary directory patch. Git must
    # discover no parent checkout when the scratch output is under target/.
    env = os.environ.copy()
    env.pop("GIT_DIR", None)
    env.pop("GIT_WORK_TREE", None)
    env["GIT_CEILING_DIRECTORIES"] = str(project.parent)
    subprocess.run(
        ["git", "apply", "--no-index", "--whitespace=nowarn", str(SUPPORT / "web-compatibility.patch")],
        cwd=project, env=env, check=True,
    )
    for name in RUNTIME_SCRIPTS:
        shutil.copyfile(SUPPORT / name, project / name)
    shutil.copyfile(project / SYSTEM_SAMPLE, project / "offline_system_fixture.gd")
    shutil.copyfile(project / HUD_WIDTH_SAMPLE, project / "offline_hud_width.gd")
    fixtures = project / "offline_fixtures"
    fixtures.mkdir()
    for name in AUDIT_FIXTURES:
        shutil.copyfile(project / "qa/fixtures" / name, fixtures / name)


def build_preview_extension(out: Path, commit: str) -> Path:
    """Compile the same Rust sources as the selected native game, with no desktop services."""
    source = out / "source"
    source.mkdir()
    with tempfile.TemporaryFile() as packed:
        subprocess.run(["git", "archive", commit, "--", "platform/window-manager"], cwd=ROOT, stdout=packed, check=True)
        packed.seek(0)
        with tarfile.open(fileobj=packed) as archive:
            archive.extractall(source, filter="data")
    env = os.environ.copy()
    env["CARGO_TARGET_WASM32_UNKNOWN_EMSCRIPTEN_RUSTFLAGS"] = (
        "-C link-args=-sSIDE_MODULE=2 -C llvm-args=-enable-emscripten-cxx-exceptions=0 "
        "-Z default-visibility=hidden -Z link-native-libraries=no -Z emscripten-wasm-eh=false"
    )
    target = out / "web-rust"
    subprocess.run([
        "cargo", "+nightly-2026-04-10", "build", "--locked", "--release", "-Zbuild-std",
        "--target", "wasm32-unknown-emscripten", "--target-dir", str(target),
    ], cwd=source / "platform/window-manager/web", env=env, check=True)
    return target / "wasm32-unknown-emscripten/release" / WEB_LIBRARY


def stage_preview_extension(godot: Godot, project: Path, bridge: Path, library: Path) -> None:
    """Keep host imports native and ship only the window manager in the offline Web guide."""
    native = project / "bin" / ("editor_bridge" + bridge.suffix)
    shutil.copyfile(bridge, native)
    shutil.copyfile(library, project / WEB_LIBRARY)
    architecture = "" if godot.platform == "macos" else ".x86_64"
    (project / "gameos.gdextension").write_text(
        '[configuration]\nentry_symbol="gdext_rust_init"\ncompatibility_minimum="4.7"\n'
        '[libraries]\n'
        f'{godot.platform}.editor{architecture}="res://bin/{native.name}"\n'
        f'web.wasm32="res://{WEB_LIBRARY}"\n',
        encoding="utf-8",
    )


def read_templates(out: Path, templates: Path, trial: bool) -> dict[str, Path]:
    names = {"Web": WEB_TEMPLATE if trial else PREVIEW_TEMPLATE}
    if trial:
        names.update(TRIAL_TEMPLATES)
    paths = {}
    with zipfile.ZipFile(templates) as bundle:
        version = bundle.read("templates/version.txt").decode("utf-8").strip()
        if version != "4.8.stable":
            raise ValueError(f"Use the Godot 4.8.stable export templates. This archive reported {version!r}.")
        for name, member in names.items():
            path = out / Path(member).name
            with bundle.open(member) as source, path.open("wb") as dest:
                shutil.copyfileobj(source, dest)
            paths[name] = path
    return paths


def export_preset(godot: Godot, index: int, name: str, platform: str, template: Path, options: str,
                  *, window_manager: bool = False) -> str:
    path = godot.argument(template).replace("\\", "/")
    return f'''[preset.{index}]
name={json.dumps(name)}
platform={json.dumps(platform)}
runnable={"true" if index == 0 else "false"}
export_filter="all_resources"
include_filter="{INCLUDE}"
exclude_filter="{EXCLUDE if window_manager else EXCLUDE + ',*.gdextension'}"
script_export_mode=2

[preset.{index}.options]
custom_template/release={json.dumps(path, ensure_ascii=False)}
{options}
'''


def prepare_trial(project: Path) -> None:
    path = project / "project.godot"
    text = path.read_text(encoding="utf-8")
    text = text.replace('config/name="Nooken"', 'config/name="Nooken Trial"\nconfig/nooken_trial=true')
    text = text.replace('config/custom_user_dir_name="GameOS/Nooken"',
                        'config/custom_user_dir_name="GameOS/Nooken Trial"')
    path.write_text(text, encoding="utf-8")


def export_games(godot: Godot, out: Path, project: Path, templates: dict[str, Path], trial: bool) -> Path:
    presets = export_preset(godot, 0, "Web", "Web", templates["Web"], f'''
variant/extensions_support={"false" if trial else "true"}
variant/thread_support=false
html/canvas_resize_policy={2 if trial else 0}
html/focus_canvas_on_start=true
progressive_web_app/enabled=false
''', window_manager=not trial)
    if trial:
        prepare_trial(project)
        presets += export_preset(godot, 1, "Windows Trial", "Windows Desktop", templates["Windows Trial"], '''
binary_format/embed_pck=true
binary_format/architecture="x86_64"
debug/export_console_wrapper=0
texture_format/s3tc_bptc=true
application/modify_resources=true
application/icon="res://assets/art/nooken-mark.png"
application/product_name="Nooken Trial"
application/file_description="Nooken Trial"
application/export_angle=2
application/export_d3d12=2
codesign/enable=false
''')
        # The Linux exporter's ad hoc signer can truncate the universal binary.
        # The website signs the bundle on macOS before making the release DMG.
        presets += export_preset(godot, 2, "Mac Trial", "macOS", templates["Mac Trial"], '''
export/distribution_type=0
binary_format/architecture="universal"
application/icon="res://assets/art/nooken-mark.png"
application/bundle_identifier="local.nooken.trial"
application/app_category="public.app-category.games"
application/min_macos_version_arm64="13.0"
application/min_macos_version_x86_64="12.0"
application/high_res=true
codesign/codesign=0
notarization/notarization=0
texture_format/s3tc_bptc=true
texture_format/etc2_astc=true
''')
    (project / "export_presets.cfg").write_text(presets, encoding="utf-8")
    web = out / "web"
    web.mkdir()
    godot.run(out / "web-import.log", "--headless", "--path", project, "--editor", "--import")
    if trial:
        godot.run(out / "trial-test.log", "--headless", "--path", project, "--audio-driver", "Dummy",
                  "--script", "res://qa/public_trial_test.gd")
    godot.run(out / "web-export.log", "--headless", "--path", project,
              "--export-release", "Web", web / "island.html")
    if trial:
        for name, relative in TRIAL_DOWNLOADS.items():
            destination = out / relative
            destination.parent.mkdir()
            log = out / f"{relative.parent.name}-export.log"
            if name == "Mac Trial":
                # Godot stages direct ZIP exports in shared system temporary
                # storage. Export the app into the build directory instead.
                with tempfile.TemporaryDirectory(dir=destination.parent) as staging:
                    app = Path(staging) / "Nooken Trial.app"
                    godot.run(log, "--headless", "--path", project, "--export-release", name, app)
                    shutil.make_archive(str(destination.with_suffix("")), "zip", root_dir=staging, base_dir=app.name)
            else:
                godot.run(log, "--headless", "--path", project, "--export-release", name, destination)
        with zipfile.ZipFile(out / TRIAL_DOWNLOADS["Mac Trial"]) as bundle:
            launchers = [file for file in bundle.infolist() if "/Contents/MacOS/" in file.filename and not file.is_dir()]
            if len(launchers) != 1 or not launchers[0].file_size or not (launchers[0].external_attr >> 16) & 0o111:
                raise RuntimeError("The Mac ZIP must contain one nonempty executable in its app bundle.")
            # Boot the actual pack without the staging tree. Excluded QA resources
            # can otherwise hide missing dependencies until the player opens the app.
            pack = out / "trial.pck"
            with bundle.open("Nooken Trial.app/Contents/Resources/Nooken Trial.pck") as source, pack.open("wb") as output:
                shutil.copyfileobj(source, output)
        try:
            for target, packaged in (("mac", pack), ("windows", out / TRIAL_DOWNLOADS["Windows Trial"])):
                godot.run(out / f"{target}-trial-test.log", "--headless", "--audio-driver", "Dummy",
                          "--main-pack", packaged, "--script", project / "qa/public_trial_test.gd")
        finally:
            pack.unlink()
    return web


def export(out: Path, executable: Path, templates: Path, bridge: Path, source: str,
           trial_site: Path | None = None, web_library: Path | None = None) -> dict:
    commit = resolve_commit(source)
    if subprocess.run(["git", "cat-file", "-e", f"{commit}:game/project.godot"],
                      cwd=ROOT, timeout=15, capture_output=True).returncode:
        raise ValueError(f"Revision {commit} does not contain game/project.godot. Use the pre-migration exporter for older revisions.")
    tree = subprocess.check_output(
        ["git", "rev-parse", "--verify", f"{commit}:game"], cwd=ROOT, timeout=15, text=True,
    ).strip()
    project = out / "game"
    out.mkdir(parents=True)
    godot = Godot(executable, out)
    expected_extension = {"windows":".dll", "linux":".so", "macos":".dylib"}[godot.platform]
    if bridge.suffix != expected_extension:
        raise ValueError(f"The native fixture requires a {expected_extension} bridge for this Godot executable.")
    archive_project(project, commit)
    seed = seed_island(godot, out, project, bridge)
    add_compatibility(project)
    if trial_site is None:
        stage_preview_extension(godot, project, bridge, web_library or build_preview_extension(out, commit))
    archive_templates = read_templates(out, templates, trial_site is not None)
    web = export_games(godot, out, project, archive_templates, trial_site is not None)
    names = ("island.html", "island.js", "island.wasm", "island.pck")
    if trial_site is None:
        names += ("island.side.wasm", WEB_LIBRARY)
        if WEB_LIBRARY not in (web / "island.html").read_text(encoding="utf-8"):
            raise RuntimeError("The offline export omitted the Rust window manager")
    result = {
        "source": commit,
        "island_tree": tree,
        "engine": godot.version,
        "engine_sha256":sha256(executable),
        "native_bridge_sha256":sha256(bridge),
        "web_template_sha256":sha256(archive_templates["Web"]),
        "export_sources":{path.name:sha256(path) for path in (
            Path(__file__), SUPPORT / SEED, SUPPORT / "web-compatibility.patch",
            *(SUPPORT / name for name in RUNTIME_SCRIPTS),
        )},
        "snapshot_sha256":sha256(project / "offline_sample.dat"),
        "system_sample_sha256":sha256(project / SYSTEM_SAMPLE),
        "hud_width_sample_sha256":sha256(project / HUD_WIDTH_SAMPLE),
        "addon_sample_sha256":{path.name:sha256(project / path) for path in ADDON_SAMPLES},
        "starter_payload_sha256":sha256(project / "offline_objects.pack"),
        "seed":seed,
        "files":{name: {"bytes":(web / name).stat().st_size, "sha256":sha256(web / name)} for name in names},
    }
    if trial_site is not None:
        packages = [path.relative_to(out) for path in web.iterdir() if path.is_file()]
        packages += list(TRIAL_DOWNLOADS.values())
        result["trial_files"] = {
            path.as_posix(): {"bytes":(out / path).stat().st_size, "sha256":sha256(out / path)}
            for path in sorted(packages)
        }
        trial_site.mkdir(parents=True)
        for path in sorted(packages):
            destination = trial_site / path
            destination.parent.mkdir(exist_ok=True)
            shutil.copyfile(out / path, destination)
        (trial_site / "build.json").write_text(json.dumps({
            "revision":commit,"engine":godot.version,"files":result["trial_files"],
        }, indent=2) + "\n", encoding="utf-8")
    (out / "provenance.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path, help=f"Console executable for Godot {ENGINE}")
    parser.add_argument("--templates", required=True, type=Path, help="Official Godot 4.8-stable export_templates.tpz")
    parser.add_argument("--native-bridge", required=True, type=Path, help="Built Nooken Rust library for the host Godot")
    parser.add_argument("--web-window-manager", type=Path, help="Prebuilt Rust preview .wasm for the selected commit")
    parser.add_argument("--source", default="HEAD", help="Git commit or ref to export (default HEAD)")
    parser.add_argument("--out", required=True, type=Path, help="New isolated output directory")
    parser.add_argument("--trial-site", type=Path, help="New site staging directory for all three trial builds")
    args = parser.parse_args()
    if args.out.exists():
        parser.error("--out must be a new folder")
    site = args.trial_site.resolve() if args.trial_site else None
    if site and (site.exists() or site.is_relative_to(args.out.resolve())):
        parser.error("--trial-site must be a new directory outside --out")
    library = args.web_window_manager.resolve() if args.web_window_manager else None
    if library and (site or not library.is_file() or library.suffix != ".wasm"):
        parser.error("--web-window-manager requires a readable .wasm and applies only to the offline guide")
    source_files = (args.godot.resolve(), args.templates.resolve(), args.native_bridge.resolve())
    for path in source_files:
        if not path.is_file():
            parser.error(f"Can't read {path}")
    try:
        result = export(args.out.resolve(), *source_files, args.source, site, library)
    except (OSError, RuntimeError, ValueError, KeyError, subprocess.SubprocessError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Exported source {result['source']} to {(args.out / 'web').resolve()}")
    print(f"{result['files']['island.pck']['bytes']:,} PCK bytes. See {args.out / 'provenance.json'}.")


if __name__ == "__main__":
    main()
