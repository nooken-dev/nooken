# Runs in a temporary 192x128 Godot project with no WGC or app bindings.
extends SceneTree

const COLORS := [Color.RED, Color.GREEN, Color.BLUE, Color(0.5, 0.25, 0.75)]
var probe
var material := ShaderMaterial.new()
var checks := 0

func _init() -> void:
    run.call_deferred()

func stage() -> void:
    var camera := Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.size = 2
    camera.position.z = 1
    root.add_child(camera)
    var rect := MeshInstance3D.new()
    var quad := QuadMesh.new()
    quad.size = Vector2(3, 2)
    rect.mesh = quad
    material.shader = Shader.new()
    material.shader.code = """
shader_type spatial;
render_mode unshaded;
uniform sampler2D screen : source_color, filter_nearest;
void fragment() {
    ALBEDO = texture(screen, UV).rgb;
}
"""
    rect.material_override = material
    root.add_child(rect)

func verify(offset: int) -> bool:
    # Only the test reads back pixels, from its own rendered 3D viewport.
    var sample := root.get_texture().get_image()
    for y in [1, 64, 126]:
        for x in [1, 24, 46, 49, 72, 94, 97, 120, 142, 145, 168, 190]:
            var actual := sample.get_pixel(x, y)
            var expected: Color = COLORS[(int(x / 48.0) + offset) % 4]
            var diff := actual - expected
            if maxf(absf(diff.r), maxf(absf(diff.g), absf(diff.b))) > 0.012:
                push_error("At (%d, %d) expected %s, got %s" % [x, y, expected, actual])
                return false
            checks += 1
    return true

func measure(size: Vector2i, frames: int, copy_only: bool) -> bool:
    var costs: Array[int] = []
    var errors: int = probe.skipped()
    var allocation := 0
    var offset := 0
    for i in frames:
        var ns: int = probe.produce(size, i % 4, copy_only)
        if ns == -2 or (ns < 0 and i == 0):
            push_error("Submission failed")
            return false
        if ns >= 0:
            var tex: Texture2D = probe.texture()
            if tex == null or tex.get_size() != Vector2(size):
                push_error("Invalid native texture")
                return false
            if i == 0:
                allocation = ns
                material.set_shader_parameter("screen", tex)
                if probe.produce(size, 3, copy_only) != -1:
                    push_error("Accepted a second copy in one draw")
                    return false
            else:
                costs.append(ns)
            offset = i % 4
        await RenderingServer.frame_post_draw
        if i < 4 or i % 31 == 0 or i == frames - 1:
            if not verify(offset):
                return false
        await process_frame
    if costs.is_empty():
        push_error("No frames advanced after allocation")
        return false
    costs.sort()
    var misses: int = probe.skipped() - errors - 1
    print("GPU ", size, " copy_only=", copy_only, " frames=", frames - misses, "/", frames,
        " allocation_ms=", allocation / 1e6, " submit_us_p50=", costs[int(costs.size() * 0.5)] / 1e3,
        " submit_us_p95=", costs[int(costs.size() * 0.95)] / 1e3)
    return true

# Ten independent destinations share one capture device. Repaint the same
# source between submissions to detect accidental cross-window sampling.
func simultaneous() -> bool:
    var offsets := PackedInt32Array()
    offsets.resize(10)
    var count := 0
    for frame in 60:
        for monitor in 10:
            probe.select(monitor)
            var phase := (frame + monitor) % 4
            var ns: int = probe.produce(Vector2i(640 + monitor, 360), phase, false)
            if ns == -2 or (ns < 0 and frame == 0):
                return false
            if ns >= 0:
                offsets[monitor] = phase
                count += 1
        var selected := frame % 10
        probe.select(selected)
        material.set_shader_parameter("screen", probe.texture())
        await RenderingServer.frame_post_draw
        if not verify(offsets[selected]):
            return false
        await process_frame
    material.set_shader_parameter("screen", null)
    probe.close()
    print("GPU simultaneous monitors=10 frames=", count, "/600")
    return true

func run() -> void:
    probe = ClassDB.instantiate("GpuProbe")
    if "--reject" in OS.get_cmdline_user_args():
        if probe.produce(Vector2i(64, 64), 0, false) == -2 and probe.texture() == null:
            print("GPU_PROBE_REJECTED")
            quit()
        else:
            quit(1)
        return
    stage()
    for mode in [false, true]:
        for size in [Vector2i(193, 131), Vector2i(1920, 1080), Vector2i(3840, 2160)]:
            if not await measure(size, 96 if mode else 160, mode):
                quit(1)
                return
        # Drop before a deferred GPU copy has been submitted, retain the
        # high-level wrapper for one draw and ensure detachment is clean.
        for i in 20:
            var odd_size := Vector2i(369 + i, 255 + i)
            if probe.produce(odd_size, i % 4, mode) < 0:
                quit(1)
                return
            var wrapper: Texture2DRD = probe.texture()
            material.set_shader_parameter("screen", null)
            probe.close()
            # Godot 4.8 leaves the old numeric RID in the wrapper. Check its owner.
            var rd := RenderingServer.get_rendering_device()
            if rd.texture_is_valid(wrapper.texture_rd_rid) or wrapper.get_width() != 0 or probe.texture() != null:
                push_error("Texture still attached after close")
                quit(1)
                return
            await process_frame
    if not await simultaneous():
        quit(1)
        return
    for i in 4:
        await process_frame
    print("GPU_PROBE_PASS checks=", checks)
    quit()
