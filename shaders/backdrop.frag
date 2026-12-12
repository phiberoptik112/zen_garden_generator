// Pixel shader for the scenery behind the garden (src/utils/Backdrop.lua).
//
// Each layer of the painted panorama is drawn with this shader. Texture
// coordinates hold the point's place in the panorama: x = theta, the angle
// across, and y = v, the angle up from the horizon, both in radians. The
// vertex colour isn't a colour but data:
//   r  exposure: how much the surface catches light from the side
//   g  which way it faces: 0 right, 1 left, 0.5 toward the camera
//   b  material: 0 rock, 0.5 pine needles, 1 wood or roof tiles
//
// Lighting is simple, like a painting: sky light, plus sun on the faces
// turned toward it (the canyon's inner walls when the sun is low to one
// side, or the faces toward the camera when it's behind the viewer). Then
// haze: further layers fade into the sky colour, and mist pools low in the
// canyon, drifting slowly.

uniform vec3 skyTop;          // sky colour high up
uniform vec3 horizonColor;    // sky colour at the horizon, also the mist
uniform vec3 floorColor;      // the sandy ground, near the camera
uniform vec3 rockColor;
uniform vec3 foliageColor;
uniform vec3 structureColor;
uniform vec3 sunColor;        // colour and strength of the sun (or moon)
uniform float sunTheta;       // the sun's angle across the panorama
uniform float sunUp;          // 0 with the sun down, 1 once it's up
uniform float ambientLight;   // strength of the sky light
uniform float haze;           // this layer's distance haze, 0..1
uniform float layerBase;      // where this layer meets the ground
uniform float mistTop;        // how far above that the low mist reaches
uniform float time;           // seconds, to drift the mist

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// What's behind a point at height v once haze hides it: the sky above the
// horizon, the ground (fading into mist toward the horizon) below it. The
// same gradient as the sky and ground drawn behind the scenery.
vec3 skyAt(float v) {
    if (v < 0.0) {
        float f = clamp(-v / 0.35, 0.0, 1.0);
        return mix(horizonColor, floorColor, 1.0 - pow(1.0 - f, 3.0));
    }
    return mix(horizonColor, skyTop, smoothstep(0.0, 0.7, v));
}

vec4 effect(vec4 data, Image tex, vec2 tc, vec2 screen_coords) {
    float theta = tc.x;
    float v = tc.y;
    float exposure = data.r;
    float facing = data.g * 2.0 - 1.0;   // -1 faces right, 1 faces left, 0 the camera
    float kind = data.b;

    // The sun's direction relative to this point. A face turned left is lit
    // when the sun is to its left (rel < 0), and the other way round.
    float rel = sunTheta - theta;
    float side = max(0.0, -facing * sin(rel)) * exposure;
    float front = max(0.0, -cos(rel)) * (1.0 - abs(facing)) * 0.7;
    float rim = max(0.0, cos(rel)) * 0.3 * exposure * exposure;
    float sunlit = sunUp * (side + front + rim);

    vec3 base;
    if (kind < 0.25) {
        // Rock: long vertical streaks and some mottling.
        // Rock: long vertical streaks, bent by a slower noise so they don't
        // line up like curtains, some mottling and faint horizontal strata.
        float warp = noise(vec2(theta * 8.0, v * 3.0)) * 3.0;
        float streaks = noise(vec2(theta * 45.0 + warp, v * 4.0)) * 0.55
                      + noise(vec2(theta * 22.0, v * 22.0)) * 0.3
                      + noise(vec2(theta * 6.0, v * 90.0)) * 0.15;
        base = rockColor * (0.7 + 0.6 * streaks);
    } else if (kind < 0.75) {
        base = foliageColor * (0.75 + 0.5 * noise(vec2(theta, v) * 400.0));
    } else {
        base = structureColor;
    }
    vec3 lit = base * (ambientLight * skyAt(max(v, 0.0)) * 1.6 + sunColor * sunlit);

    // Haze with distance, and mist pooling low, drifting.
    // At the layer's foot it vanishes into the ground entirely, so there's
    // no hard edge where it stops.
    float pool = 1.0 - smoothstep(layerBase, layerBase + mistTop, v);
    float drift = noise(vec2(theta * 7.0 + time * 0.012, v * 30.0));
    float foot = 1.0 - smoothstep(layerBase, layerBase + 0.03, v);
    float fog = haze + (1.0 - haze) * mix(pool * (0.45 + 0.4 * drift), 1.0, foot);
    vec3 color = mix(lit, skyAt(v), clamp(fog, 0.0, 1.0));
    return vec4(color, 1.0);
}
