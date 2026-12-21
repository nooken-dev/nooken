extends RefCounted

const U := preload("res://ui/paint.gd")
const SHADER := preload("res://features/models/backdrop.gdshader")


static func material(group := "model_view.") -> ShaderMaterial:
    var result := ShaderMaterial.new()
    result.shader = SHADER
    U.bind_color(result,^"shader_parameter/top_color",group + "backdrop_top")
    U.bind_color(result,^"shader_parameter/bottom_color",group + "backdrop_bottom")
    U.bind_color(result,^"shader_parameter/light_color",group + "backdrop_glow")
    U.bind_color(result,^"shader_parameter/shadow_color",group + "backdrop_shadow")
    return result
