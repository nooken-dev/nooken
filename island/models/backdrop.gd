extends RefCounted

const U := preload("res://ui/paint.gd")
const SHADER := preload("res://models/backdrop.gdshader")


static func material() -> ShaderMaterial:
    var result := ShaderMaterial.new()
    result.shader = SHADER
    U.bind_color(result,^"shader_parameter/top_color",&"model_view.backdrop_top")
    U.bind_color(result,^"shader_parameter/bottom_color",&"model_view.backdrop_bottom")
    U.bind_color(result,^"shader_parameter/light_color",&"model_view.backdrop_glow")
    U.bind_color(result,^"shader_parameter/shadow_color",&"model_view.backdrop_shadow")
    return result
