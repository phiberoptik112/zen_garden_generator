// Records floating rocks as seen from straight above, so the sand shader can
// tell when they block the sun. FloatingRocks.lua draws each rock twice into
// the float map with float.vert in top-down mode:
//   red   kept at the lowest value drawn ("darken" blending) = rock bottom
//   green kept at the highest value drawn ("lighten") = rock top
//   blue  coverage, faded with the rock while it comes and goes
// Heights are divided by floatScale to fit the 0..1 range.

uniform float floatScale;

varying vec3 vWorld;

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords) {
    float h = vWorld.z / floatScale;
    return vec4(h, h, color.a, 1.0);
}
