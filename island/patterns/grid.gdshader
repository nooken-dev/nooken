shader_type canvas_item;

uniform vec2 cursor = vec2(-1.);
uniform vec2 mirror = vec2(0.);
uniform bool grid = true;
uniform vec4 dye : source_color;
uniform vec4 tile_joint;
uniform vec4 tile_highlight;
uniform vec4 mirror_axis;
uniform vec4 cursor_outline;
uniform vec4 cursor_highlight;

void fragment() {
    vec2 cell = UV * 24.;
    vec2 unit = fract(cell);
    vec2 denom = max(fwidth(cell),vec2(.001));
    vec2 pixel = floor(cell);
    vec3 color = texture(TEXTURE,(pixel+.5)/24.).rgb;
    vec2 border = min(unit, 1.-unit) / denom;
    float closest = min(border.x,border.y);
    if (grid) {
        // A tiny highlight catches the top and left of each rounded tile.
        vec2 q = max(vec2(0.),vec2(2.)-border);
        float joint = max(1.-smoothstep(.0,.97,closest),smoothstep(1.13,2.28,length(q)));
        vec2 rim = (1.-smoothstep(vec2(.67),vec2(1.9),border))*sign(.5-unit);
        color = mix(color, tile_joint.rgb, tile_joint.a * joint);
        color += tile_highlight.rgb * tile_highlight.a * (rim.x + rim.y);
    }
    vec2 axes = (1.-smoothstep(vec2(.49),vec2(1.41),abs(cell-12.)/denom))*mirror;
    color = mix(color, mirror_axis.rgb, max(axes.x, axes.y) * mirror_axis.a);
    if (cursor.x >= 0.) {
        vec2 paired = mix(cursor,vec2(23.)-cursor,mirror);
        if ((pixel.x == cursor.x || pixel.x == paired.x) &&
            (pixel.y == cursor.y || pixel.y == paired.y)) {
            color = mix(color,dye.rgb,.29);
            color = mix(color, cursor_outline.rgb, cursor_outline.a * (1.-smoothstep(2.,3.,closest)));
            color = mix(color, cursor_highlight.rgb, cursor_highlight.a * (1.-smoothstep(.69,1.65,closest)));
        }
    }
    COLOR = vec4(color,1.);
}
