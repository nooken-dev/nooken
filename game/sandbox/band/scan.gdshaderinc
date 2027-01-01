// The reveal advances through the original meshes from their common deck.
uniform bool hologram = false;
uniform float projection : hint_range(0., 1.) = 1.;
uniform vec4 height_axis = vec4(0., 1., 0., 0.);
varying float height;

float scan_distance() {
    return mix(-.18, 2.30, projection) - height;
}

// Narrow illuminated slices precede the solid surface as the scan rises.
// Wait for the lift to travel before lighting even the first strip.
bool scan_hidden(float distance) {
    float front = .44 * smoothstep(.08, .27, projection);
    return distance < -front * (1. - fract(height * 21.));
}
