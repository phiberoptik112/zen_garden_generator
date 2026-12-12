// Pixel shader for floating islands: per-pixel lighting from the same sun as
// the sand. With no height map to read, the normal comes from the mesh.
//
// Each vertex says what it's made of (vKind, set in Island.lua), and this
// shader gives each material its own colour and texture:
//   0 sand    the palette's sand, with grain and raked rings around the
//             island's centre (the rings bend the normal, not the mesh)
//   1 rock    dark, mottled, pitted stone
//   2 bark    streaky along the trunk
//   3 leaves  speckled clumps; light "wraps" round them a little, as it
//             does through real foliage
// `color` arrives multiplied by the vertex colour, which holds baked shading
// (darker under canopies and inside foliage), and by the time-of-day tint.

uniform vec3 sunDirection;      // toward the sun; x right, y down, z up
uniform vec3 sunColor;
uniform float ambientStrength;
uniform vec3 shadowTint;        // colour of sky light in shadow, from the palette
uniform vec3 rockColor;
uniform float rockSpecular;
uniform float rockRoughness;
uniform vec3 sandColor;         // also used for light bounced up off the sand
uniform vec3 barkColor;
uniform vec3 leafColor;
uniform vec3 viewDir;           // toward the viewer
uniform float seed;             // shifts the textures so each island differs
uniform float islandRadius;     // for fading the raked rings out at the rim

varying vec3 vNormal;
varying vec3 vWorld;
varying vec3 vLocal;
varying float vKind;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    float a = hash(i);
    float b = hash(i + vec2(1.0, 0.0));
    float c = hash(i + vec2(0.0, 1.0));
    float d = hash(i + vec2(1.0, 1.0));
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(a, b, u.x) + (c - a) * u.y * (1.0 - u.x) + (d - b) * u.x * u.y;
}

float fbm(vec2 p) {
    float value = 0.0;
    float amplitude = 0.5;
    for (int i = 0; i < 4; i++) {
        value += amplitude * noise(p);
        p *= 2.0;
        amplitude *= 0.5;
    }
    return value;
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords) {
    vec3 n = normalize(vNormal);
    vec3 albedo;
    float specular = 0.0;
    float wrap = 0.0;   // how far light wraps past the terminator

    if (vKind < 0.5) {
        // Sand. Raked rings: the surface goes up and down as a sine of the
        // distance from the centre; its slope tilts the normal toward or
        // away from the centre, which is what makes grooves visible.
        float r = length(vLocal.xy);
        float period = 6.5;
        float fade = 1.0 - smoothstep(islandRadius * 0.7, islandRadius * 0.95, r);
        float slope = cos(r / period * 6.2832) * 0.55 * fade;
        vec2 radial = vLocal.xy / max(r, 0.001);
        n = normalize(n + vec3(radial * slope, 0.0));
        float grain = fbm(vLocal.xy / 2.0 + seed) * 0.6 + noise(vLocal.xy * 1.3) * 0.4;
        albedo = sandColor * (0.9 + 0.2 * grain);
    } else if (vKind < 1.5) {
        // Rock: mottled, with small dark pits.
        vec2 p = vec2(vLocal.x + vLocal.y, vLocal.z * 2.5) / 7.0 + seed;
        float mottle = fbm(p);
        float pits = smoothstep(0.72, 0.85, noise(vec2(vLocal.x - vLocal.y, vLocal.z) / 1.6 + seed * 2.0));
        // A floor on the colour keeps dark stone from going flat black, so
        // the crags still read on shaded undersides.
        vec3 stone = max(rockColor, vec3(0.17, 0.15, 0.13));
        albedo = stone * (0.7 + 0.8 * mottle) * (1.0 - 0.5 * pits);
        specular = rockSpecular;
    } else if (vKind < 2.5) {
        // Bark: streaks running up the trunk.
        float streak = fbm(vec2((vLocal.x + vLocal.y) * 0.9, vLocal.z * 0.12) + seed);
        albedo = barkColor * (0.6 + 0.8 * streak);
    } else {
        // Leaves: a speckle of light and dark leaves, slightly yellower
        // where they catch the sun.
        float speckle = noise(vLocal.xy * 0.9 + vLocal.z * 0.7 + seed);
        float fine = hash(floor(vLocal.xy * 1.5 + vLocal.z));
        albedo = leafColor * (0.6 + 0.55 * speckle + 0.2 * fine);
        wrap = 0.4;
    }

    float diffuse = max((dot(n, sunDirection) + wrap) / (1.0 + wrap), 0.0);
    vec3 halfDir = normalize(sunDirection + viewDir);
    float shininess = mix(48.0, 6.0, rockRoughness);
    float spec = pow(max(dot(n, halfDir), 0.0), shininess) * specular * diffuse;

    // Sky light from above, and warm light bounced up from the sunlit sand
    // onto undersides.
    float sky = ambientStrength * (0.65 + 0.35 * n.z);
    vec3 bounce = sandColor * sunColor * 0.6 * max(-n.z, 0.0) * max(sunDirection.z, 0.0);
    vec3 direct = (1.0 - ambientStrength) * sunColor * diffuse;

    vec3 lit = albedo * (sky * shadowTint + bounce + direct) + sunColor * spec * 0.6;
    return vec4(lit, 1.0) * color;
}
