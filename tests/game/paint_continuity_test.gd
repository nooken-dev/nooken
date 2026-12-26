extends SceneTree
## Render the material's real interpolation functions on both sides of each
## lattice line. The two samples are less than 1/2000 of a cell apart.
const CASES := {
    "assets/shaders/paint_noise.gdshaderinc": ["paint_seed", "paint_noise"],
    "world/weather/surface.gdshaderinc": ["wx_seed", "wx_cloud"],
    "world/regions/drift.gdshader": ["hash_cell", "wisps"],
    "world/people/attention_turbulence.gdshaderinc": ["grain", "noise_at"],
    "plugins/external/moon/regolith.gdshader": ["hash", "cloud"],
    "plugins/external/moon/space.gdshader": ["random_cell", "noise"],
    "plugins/external/office/sky.gdshader": ["hash_cell", "value_noise"],
}
const PROBE := """
void fragment() {
    vec2 grid = floor(FRAGCOORD.xy) - vec2(192.);
    vec2 step_x = vec2(.000244140625, 0.);
    vec2 step_y = step_x.yx;
    vec2 row = grid + vec2(.0, .375);
    vec2 col = grid + vec2(.625, .0);
    float x = abs(field(row + step_x) - field(row - step_x));
    float y = abs(field(col + step_y) - field(col - step_y));
    COLOR = vec4(step(.001, x), step(.001, y),field(grid),1.);
}
"""

func _initialize() -> void:
    run.call_deferred()


func run() -> void:
    if DisplayServer.get_name() == "headless":
        printerr("Paint continuity requires a rendered session")
        quit(2)
        return
    var vp := SubViewport.new()
    vp.size = Vector2i(384,384)
    vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    root.add_child(vp)
    var quad := ColorRect.new()
    quad.size = Vector2(vp.size)
    vp.add_child(quad)
    var pass_count := 0
    var checked := 0
    for file: String in CASES:
        var path := "res://" + file
        if not FileAccess.file_exists(path):
            if file.begins_with("plugins/") and not DirAccess.dir_exists_absolute(path.get_base_dir()): continue
            printerr("FAIL Missing ", path)
            quit(1)
            return
        var code := FileAccess.get_file_as_string(path)
        if file.ends_with("office/sky.gdshader"):
            code += "\n" + FileAccess.get_file_as_string(path.get_base_dir().path_join("atmosphere.gdshaderinc"))
        # Extract the two small pure functions so the probe follows shader edits.
        var funcs := "shader_type canvas_item;\nrender_mode unshaded;\n"
        for fname: String in CASES[file]:
            var pattern := RegEx.create_from_string("(?m)^(?:float|vec[23]) " + fname + "\\([^)]*\\)\\s*\\{[^}]+\\}")
            var match_func := pattern.search(code)
            if not match_func:
                printerr("FAIL Cannot find ",fname," in ",file)
                quit(1)
                return
            funcs += match_func.get_string() + "\n"
        var mat := ShaderMaterial.new()
        mat.shader = Shader.new()
        mat.shader.code = funcs + PROBE.replace("field(",CASES[file][1]+"(")
        quad.material = mat
        for i in 3: await RenderingServer.frame_post_draw
        var pixels := vp.get_texture().get_image()
        pixels.convert(Image.FORMAT_RGBA8)
        var data := pixels.get_data()
        var seams := Vector2i.ZERO
        var dark := false
        var light := false
        for i in range(0,data.size(),4):
            seams.x += int(data[i] > 128)
            seams.y += int(data[i+1] > 128)
            dark = dark or data[i+2] < 60
            light = light or data[i+2] > 204
        var ok := dark and light and seams == Vector2i.ZERO
        print("PASS " if ok else "FAIL ", file, " seams ", seams, " range ", dark, " / ", light)
        checked += 1
        if ok: pass_count += 1
    print("QA checks ", checked, " issues ", checked - pass_count)
    quit(0 if pass_count == checked and checked > 0 else 1)
