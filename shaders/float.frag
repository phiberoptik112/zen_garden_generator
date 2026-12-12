// Pixel shader for floating rocks: per-pixel lighting from the same sun as the
// sand. With no height map to read, the normal comes straight from the mesh.

uniform vec3 sunDirection;      // toward the sun; x right, y down, z up
uniform vec3 sunColor;
uniform float ambientStrength;
uniform vec3 rockColor;
uniform float rockSpecular;
uniform float rockRoughness;
uniform vec3 sandColor;         // for light bounced up off the sand
uniform vec3 viewDir;           // toward the viewer
uniform float seed;             // shifts the mottling so each rock differs

varying vec3 vNormal;
varying vec3 vWorld;
varying vec3 vLocal;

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

    // Mottled stone with faint layers, like the rocks in the sand.
    vec2 p = vec2(vLocal.x + vLocal.y, vLocal.z * 2.5) / 7.0 + seed;
    float mottle = fbm(p);
    float grit = noise(vLocal.xy / 2.0 + seed * 3.1);
    vec3 albedo = rockColor * (0.7 + 0.5 * mottle + 0.1 * grit);

    float diffuse = max(dot(n, sunDirection), 0.0);
    vec3 halfDir = normalize(sunDirection + viewDir);
    float shininess = mix(48.0, 6.0, rockRoughness);
    float spec = pow(max(dot(n, halfDir), 0.0), shininess) * rockSpecular * diffuse;

    // Sky light from above, and warm light bounced up from the sunlit sand
    // onto the rock's underside.
    float sky = ambientStrength * (0.65 + 0.35 * n.z);
    vec3 bounce = sandColor * sunColor * 0.45 * max(-n.z, 0.0) * max(sunDirection.z, 0.0);
    vec3 direct = (1.0 - ambientStrength) * sunColor * diffuse;

    vec3 lit = albedo * (vec3(sky) + bounce + direct) + sunColor * spec * 0.6;
    return vec4(lit, 1.0) * color;
}
