// Post pass: depth of field and a vignette, applied to the finished frame.
//
// The whole 3D view (backdrop, sand, rocks, floating islands) is first drawn
// into an offscreen image together with its depth buffer. This shader then
// draws that image to the screen.
//
// Depth of field: a camera lens is sharp at one distance and blurs things
// nearer or further away. The depth buffer says how far each pixel is. In
// iso.vert and float.vert, the camera distance was stored straight
// (linearly) between depthNear and depthFar, so it's easy to turn back into
// a distance here. Pixels inside the focus band stay sharp; outside it, the
// blur radius grows until it reaches maxRadius. The backdrop has nothing
// drawn, so it reads as furthest and blurs fully.
//
// The blur itself averages samples spread over a disc (a "gather" blur). The
// samples follow a spiral at the golden angle, which covers a disc evenly
// with few samples. A sample only counts fully if it is itself blurry enough
// to reach this pixel; otherwise a sharp object would smear into the blurry
// background behind it.
//
// Vignette: the frame darkens toward its corners, like an old lens.

uniform Image depthMap;     // depth of the frame, 0..1
uniform vec2 texel;         // 1 / frame size in pixels
uniform float depthNear;    // must match iso.vert and float.vert
uniform float depthFar;
uniform float focus;        // camera distance that is perfectly sharp
uniform float focusRange;   // half-width of the sharp band, in garden pixels
uniform float blurRange;    // distance beyond the band for the blur to reach full
uniform float maxRadius;    // largest blur radius in pixels; 0 turns blur off
uniform float vignette;     // corner darkening, 0..1

const int SAMPLES = 40;
const float GOLDEN = 2.39996;  // the golden angle, in radians

// Blur radius in pixels for the pixel at uv: the "circle of confusion".
float blurAt(vec2 uv) {
    float dist = mix(depthNear, depthFar, Texel(depthMap, uv).r);
    float outside = abs(dist - focus) - focusRange;
    return clamp(outside / blurRange, 0.0, 1.0) * maxRadius;
}

vec4 effect(vec4 color, Image frame, vec2 uv, vec2 screen_coords) {
    vec3 sum = Texel(frame, uv).rgb;
    float total = 1.0;
    float radius = blurAt(uv);
    if (radius > 0.5) {
        for (int i = 0; i < SAMPLES; i++) {
            float f = (float(i) + 0.5) / float(SAMPLES);
            float r = sqrt(f) * radius;      // sqrt spreads samples evenly over the disc
            float a = float(i) * GOLDEN;
            vec2 p = uv + vec2(cos(a), sin(a)) * r * texel;
            float reach = blurAt(p);
            // Full weight if that sample's own blur reaches this far; a
            // little weight otherwise, so edges don't look cut out.
            float w = mix(0.15, 1.0, clamp(reach - r * 0.5 + 0.5, 0.0, 1.0));
            sum += Texel(frame, p).rgb * w;
            total += w;
        }
    }
    vec3 c = sum / total;

    // Vignette: 1 in the middle, falling off toward the corners. Using the
    // frame's aspect keeps the falloff round rather than stretched.
    vec2 d = (uv - 0.5) * vec2(texel.y / texel.x, 1.0);
    float v = 1.0 - smoothstep(0.35, 1.05, length(d) * 1.25);
    c *= mix(1.0, v, vignette);
    return vec4(c, 1.0) * color;
}
