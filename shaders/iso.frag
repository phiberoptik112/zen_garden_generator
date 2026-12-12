// Pixel shader for the isometric view, paired with iso.vert.
//
// Sand: the top-down scene image already has its shading and shadows, so
// sand pixels just show it.
//
// Rocks: their sides barely exist in the top-down image (they're a thin rim
// seen from above), so stretching that image up the sides looks dark and
// smeared. Instead, any pixel raised more than a few pixels above the sand is
// treated as rock and lit here: the slope of the height map gives a surface
// normal, and the normal is lit by the same sun as the sand.

uniform Image heightMap;
uniform float sandDepth;
uniform float rockHeight;
uniform float heightScale;
uniform vec2 gardenSize;

uniform vec3 sunDirection;      // toward the sun; x right, y down, z up
uniform vec3 sunColor;
uniform float ambientStrength;
uniform vec3 shadowTint;        // colour of sky light in shadow, from the palette
uniform vec3 rockColor;
uniform float rockSpecular;
uniform float rockRoughness;

varying float vHeight;          // height of this point in pixels, from iso.vert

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

// Height in pixels at a point, scaled the same way iso.vert raises the mesh,
// so the lighting matches the shape on screen.
float heightAt(vec2 uv) {
    vec4 h = Texel(heightMap, uv);
    return ((h.r - 0.5) * sandDepth + h.g * rockHeight) * heightScale;
}

vec4 effect(vec4 color, Image scene, vec2 uv, vec2 screen_coords) {
    vec4 sand = Texel(scene, uv) * color;

    // How much of this pixel is rock: none at sand level, all of it once the
    // surface is 3 px up. The soft ramp avoids a jagged rock outline.
    float rockAmount = Texel(heightMap, uv).g * rockHeight * heightScale;
    float mask = smoothstep(1.0, 3.0, rockAmount);
    if (mask <= 0.0) {
        return sand;
    }

    // Surface normal from the slope, sampled 1.5 px either side for smoothness.
    vec2 e = 1.5 / gardenSize;
    float dx = (heightAt(uv + vec2(e.x, 0.0)) - heightAt(uv - vec2(e.x, 0.0))) / 3.0;
    float dy = (heightAt(uv + vec2(0.0, e.y)) - heightAt(uv - vec2(0.0, e.y))) / 3.0;
    vec3 normal = normalize(vec3(-dx, -dy, 1.0));

    // Rock colour with mottling. Adding height to the noise position gives
    // the sides faint horizontal bands, like layers in stone.
    vec2 p = uv * gardenSize / 14.0;
    float mottle = fbm(p + vec2(vHeight * 0.15, -vHeight * 0.1));
    float grit = noise(uv * gardenSize / 2.5);
    vec3 albedo = rockColor * (0.7 + 0.5 * mottle + 0.1 * grit);

    // Diffuse light from the sun, plus a soft highlight toward the viewer.
    // The iso camera looks down from the +x, +y side, 30 degrees above level.
    float diffuse = max(dot(normal, sunDirection), 0.0);
    vec3 viewDir = normalize(vec3(0.612, 0.612, 0.5));
    vec3 halfDir = normalize(sunDirection + viewDir);
    float shininess = mix(48.0, 6.0, rockRoughness);
    float spec = pow(max(dot(normal, halfDir), 0.0), shininess) * rockSpecular * diffuse;

    // Indirect light so sides facing away from the sun aren't black: sky light
    // from above (strongest on upward faces) and light bounced off the bright
    // sand (strongest on sides, which face the sand).
    float sky = ambientStrength * (0.7 + 0.3 * normal.z);
    vec3 bounce = sand.rgb * 0.35 * (1.0 - normal.z);
    vec3 direct = (1.0 - ambientStrength) * sunColor * diffuse;

    vec3 lit = albedo * (sky * shadowTint + bounce + direct) + sunColor * spec * 0.6;
    // `color` carries the time-of-day tint; the sand already has it.
    return vec4(mix(sand.rgb, lit * color.rgb, mask), sand.a);
}
