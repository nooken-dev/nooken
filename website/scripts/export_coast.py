"""Build the home page's north-shore scene with the Web trial's Godot runtime."""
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
GAME = SITE.parent / "game"
IMPORTS = re.compile(r'(?:preload\(|#include |extends )"res://([^"]+)"')

# Bay, Archipelago, Pieces and the desk kit look these up at runtime.
SCENERY = (
    "pier", "headland", "waterline", "ridge", "islet", "shoal", "dinghy",
    "sloop", "verge", "shingle", "starfish", "cloud", "gull", "butterfly",
    "pear_tree", "fir", "flowers", "bush", "rock",
)
FURNITURE = ("computer", "desk", "keyboard", "lamp_desk", "rug", "chair")
PIGMENT_SHADERS = {
    "world/people/courier.gdshader", "world/people/fabric.gdshader",
    *(f"world/scenery/{name}.gdshader" for name in (
        "cloud", "form", "form_static", "meadow", "shorewash", "water", "foam", "fall", "spray",
    )),
}


def web_material(name: str, code: str) -> str:
    """Convert linear pigments for Godot's sRGB-only WebGL renderer."""
    if name == "assets/shaders/sky.gdshader":
        # Keep the sun aligned with the same daylight used to light the bay.
        return (code.replace("normalize(vec3(-.48,.41,-.76))", "key_direction")
                .replace("vec3(.038,.329,.894)", "vec3(.185,.552,.945)")
                .replace("COLOR=weather_sky(outcol,EYEDIR,evening,interior);",
                         "COLOR=pow(weather_sky(outcol,EYEDIR,evening,interior),vec3(1./2.2));"))
    if name not in PIGMENT_SHADERS:
        return code
    if name.startswith("world/people/"):
        # Portrait textures and fabric swatches are already sRGB. Decode before tinting.
        code = re.sub(r"(texture(?:Lod)?\([^;]+?\)\.rgb)", r"pow(\1, vec3(2.2))", code)
    end = code.rindex("}")
    return code[:end] + "    ALBEDO = pow(max(ALBEDO, vec3(0.)), vec3(1./2.2));\n" + code[end:]


def stage(project: Path) -> None:
    """Stage game sources in isolation. No desktop integration, saves or add-ons."""
    shutil.copytree(SITE / "coast", project, ignore=shutil.ignore_patterns("*.js", ".godot", "*.uid"))
    needed = IMPORTS.findall((project / "coast.gd").read_text(encoding="utf-8"))
    needed.append("localization/l10n.gd")
    needed.extend(f"world/scenery/{name}.glb" for name in SCENERY)
    needed.extend(f"features/objects/meshes/{name}.glb" for name in FURNITURE)
    while needed:
        relative = needed.pop()
        target = project / relative
        if target.is_file():
            continue
        source = GAME / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.suffix in {".gd", ".gdshader", ".gdshaderinc"}:
            code = source.read_text(encoding="utf-8")
            if relative == "world/people/actor.gd":
                # Keep both rigs and the otter's shared notebook.
                code = re.sub(r'(?m)^\s*"(?!(player|red_panda|otter)")\w+": preload\("res://world/people/\w+\.glb"\),?$', '', code)
            elif relative == "world/light.gd":
                # Match the trial's web-compatibility patch. WebGL omits
                # RenderingDevice, even for code guarded by a Linux check.
                code = re.sub(r'RenderingDevice\.(DEVICE_TYPE_\w+)',
                              r'ClassDB.class_get_integer_constant("RenderingDevice", "\1")', code)
            elif relative == "localization/l10n.gd":
                # The page owns all visible text. Skip the multi-megabyte font
                # and translation catalogues picked up by the game scripts.
                code = re.sub(r'const CATALOGS := \[[\s\S]*?\n\]', 'const CATALOGS := []', code)
                code = re.sub(r'const CJK_FONT := .*', 'const CJK_FONT: Font = null', code)
            elif target.suffix == ".gdshader":
                code = web_material(relative, code)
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
    for task in (["--import"], ["--export-release", "Web", str(temp / "coast.html")]):
        result = subprocess.run(args + task, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        output = result.stdout.decode(errors="replace")
        if result.returncode or "ERROR:" in output:
            raise RuntimeError(output)
    out.mkdir(parents=True, exist_ok=True)
    # Share the full trial's browser cache only for byte-identical engines.
    runtime = "coast"
    trial = out.parent / "trial/web"
    if all((trial / f"island.{ext}").is_file()
           and cmp(temp / f"coast.{ext}", trial / f"island.{ext}", shallow=False)
           for ext in ("js", "wasm")):
        runtime = "../trial/web/island"
    for asset in temp.glob("coast.*"):
        target = out / asset.name
        if asset.suffix == ".pck" or (runtime == "coast" and asset.suffix in {".js", ".wasm"}):
            shutil.copyfile(asset, target)
        elif asset.suffix in {".js", ".wasm"} and target.is_file() and cmp(asset, target, shallow=False):
            target.unlink()
    worker = (SITE / "coast/worker.js").read_text(encoding="utf-8")
    (out / "worker.js").write_text(worker.replace("$RUNTIME", runtime), encoding="utf-8")
    print(f"Coast exported to {out} ({(out / 'coast.pck').stat().st_size:,} bytes)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--templates", required=True, type=Path, help="4.8 .tpz or web_nothreads_release.zip")
    parser.add_argument("--out", type=Path, default=SITE / "public/coast")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="landside-coast-") as directory:
        export(args.godot, args.templates, args.out, Path(directory))


if __name__ == "__main__":
    main()
