"""Stage the landing page's Moon sequence using the same Godot build as the trial."""
import argparse
from filecmp import cmp
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from zipfile import ZipFile

SITE = Path(__file__).resolve().parents[1]
ROOT = SITE.parent
MOON = "plugins/external/moon/"
IMPORTS = re.compile(r'(?:preload\(|#include |extends )"res://([^"]+)"')
OBJECTS = ("computer", "desk", "keyboard", "lamp_desk")


def lunar_material(relative: str, code: str) -> str:
    """Adapt only the staged copy. The original game uses Forward+."""
    if relative in {MOON + name + ".gdshader" for name in ("space", "dust", "visor")}:
        # The original shaders write linear values. Compatibility's ALBEDO
        # interface takes sRGB, even for unshaded materials.
        code = re.sub(r"(?m)^    ALBEDO = (.+);$",
                      r"    ALBEDO = max(vec3(0.), 1.055 * pow(max(\1, vec3(0.)), vec3(1./2.4)) - .055);", code)
        return code
    if relative not in {"world/people/courier.gdshader", "world/people/fabric.gdshader",
                        "features/objects/glaze.gdshader", MOON + "regolith.gdshader"}:
        return code
    # Retain the game's texture painting, fabric detail, baked contact and
    # material response. Decode source_color maps before multiplying linear
    # vertex colours. The stock glaze shader already converts its output.
    code = re.sub(r"render_mode [^;]+;", 'render_mode ambient_light_disabled, fog_disabled;\n'
                  '#include "res://lunar_light.gdshaderinc"', code, count=1)
    if relative.startswith("world/people/"):
        code = re.sub(r"(texture(?:Lod)?\([^;]+?\)\.rgb)", r"lunar_linear(\1)", code)
    code = code.replace("EMISSION =", "lunar_glow =")
    code = code.replace("void fragment() {", "void fragment() {\n    lunar_glow = vec3(0.);")
    end = code.rindex("}")
    # Capture the final per-material specular coefficient for the light pass.
    tail = "    lunar_specular = SPECULAR;\n" if "SPECULAR =" in code else "    lunar_specular = 0.;\n"
    if not relative.endswith("/glaze.gdshader"):
        tail += "    ALBEDO = lunar_srgb(ALBEDO);\n"
    return code[:end] + tail + code[end:]


def stage(project: Path) -> None:
    """Collect the scene's static dependencies and dynamically loaded meshes."""
    shutil.copytree(SITE / "moon", project, ignore=shutil.ignore_patterns("*.js", ".godot", "*.uid"))
    needed = IMPORTS.findall((project / "tour.gd").read_text(encoding="utf-8"))
    needed.append("localization/l10n.gd")  # A global class used by Paint and the rigs
    # The Moon's models.gd selects a mesh library by name at runtime.
    needed.extend((MOON + "horizon.glb", MOON + "lunar.glb"))
    needed.extend(f"features/objects/meshes/{name}.glb" for name in OBJECTS)
    # The Moon kit selects a mesh library at runtime in models.gd.
    needed.extend((MOON + "horizon.glb", MOON + "lunar.glb"))
    while needed:
        relative = needed.pop()
        target = project / relative
        if target.is_file():
            continue
        if relative.startswith(MOON):
            source = ROOT / "plugins/moon/godot" / relative.removeprefix(MOON)
        else:
            source = ROOT / "game" / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.suffix in {".gd", ".gdshader", ".gdshaderinc"}:
            code = source.read_text(encoding="utf-8")
            if relative == "world/people/actor.gd":
                # Keep the rigs and the otter's shared notebook. Other residents and their
                # meshes would otherwise ship even though they never enter the scene.
                code = re.sub(r'(?m)^\s*"(?!(player|fox|otter)")\w+": preload\("res://world/people/\w+\.glb"\),?$', '', code)
            elif relative == "localization/l10n.gd":
                # The web page draws all type. Avoid importing the game's 8 MB
                # CJK font and translation catalogues just to compile the rigs.
                code = re.sub(r'const CATALOGS := \[[\s\S]*?\n\]', 'const CATALOGS := []', code)
                code = re.sub(r'const CJK_FONT := .*', 'const CJK_FONT: Font = null', code)
            elif relative.endswith(".gdshader"):
                code = lunar_material(relative, code)
            needed.extend(IMPORTS.findall(code))
            target.write_text(code, encoding="utf-8")
        else:
            shutil.copyfile(source, target)
            settings = Path(str(source) + ".import")
            if settings.exists():
                shutil.copyfile(settings, Path(str(target) + ".import"))


def export(godot: Path, templates: Path, out: Path, temp: Path) -> None:
    project = temp / "scene"
    stage(project)
    template = templates
    if templates.suffix == ".tpz":
        with ZipFile(templates) as bundle:
            if bundle.read("templates/version.txt").decode().strip() != "4.8.stable":
                raise ValueError("The site uses Godot 4.8 stable.")
            template = Path(bundle.extract("templates/web_nothreads_release.zip", temp))
    (project / "export_presets.cfg").write_text(f'''[preset.0]
name="Web"
platform="Web"
runnable=true
export_filter="all_resources"
script_export_mode=2
include_filter=""
exclude_filter=""

[preset.0.options]
custom_template/release={json.dumps(template.resolve().as_posix())}
variant/thread_support=false
variant/extensions_support=false
html/focus_canvas_on_start=false
html/canvas_resize_policy=2
''', encoding="utf-8")
    args = [str(godot), "--headless", "--path", str(project)]
    for task in (["--import"], ["--export-release", "Web", str(temp / "moon.html")]):
        result = subprocess.run(args + task, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        output = result.stdout.decode(errors="replace")
        if result.returncode or "ERROR:" in output:
            raise RuntimeError(output)
    out.mkdir(parents=True, exist_ok=True)
    # A normal release already includes the same threadless runtime. Keep a
    # single copy in the site and share its HTTP cache with the full trial.
    runtime = "moon"
    trial = out.parent / "trial/web"
    if all((trial / f"island.{ext}").is_file()
           and cmp(temp / f"moon.{ext}", trial / f"island.{ext}", shallow=False)
           for ext in ("js", "wasm")):
        runtime = "../trial/web/island"
    for asset in temp.glob("moon.*"):
        target = out / asset.name
        if asset.suffix == ".pck" or (runtime == "moon" and asset.suffix in {".js", ".wasm"}):
            shutil.copyfile(asset, target)
        elif asset.suffix in {".js", ".wasm"} and target.is_file() and cmp(asset, target, shallow=False):
            # Drop only matching copies left by a previous standalone export.
            target.unlink()
    worker = (SITE / "moon/worker.js").read_text(encoding="utf-8")
    (out / "worker.js").write_text(worker.replace("$RUNTIME", runtime), encoding="utf-8")
    print(f"Moon scene exported to {out} ({(out / 'moon.pck').stat().st_size:,} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--templates", required=True, type=Path, help="4.8 .tpz or web_nothreads_release.zip")
    parser.add_argument("--out", type=Path, default=SITE / "public/moon")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="landside-moon-") as directory:
        export(args.godot, args.templates, args.out, Path(directory))


if __name__ == "__main__":
    main()
