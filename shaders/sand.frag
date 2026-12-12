// Sand shader: turns the garden's height map into lit, grainy sand.
//
// The image being drawn (`tex`) IS the height map that HeightMap.lua builds:
//   red   = sand surface, 0.5 is flat, higher is a ridge, lower is a groove
//   green = rock height, 0 on open sand, up to 1 at a rock's peak
// Because we draw an image, texture_coords (`uv` below) run 0..1 across it.
//
// Per pixel this shader does four things:
//   1. grain:   noise gives the sand its speckled colour
//   2. shading: the slope of the surface, compared with the sun's direction,
//               makes one side of each groove bright and the other dark
//   3. cavity:  pixels lower than their surroundings (groove troughs) see
//               less of the sky, so they get less light ("ambient occlusion")
//   4. shadow:  step from this pixel toward the sun; if anything along the way
//               is taller than the sun's ray, this pixel is in shadow. A
//               second, longer walk checks the floating rocks: they block the
//               sun if the ray passes between their bottom and top.

uniform float pixelSize;       // 1 = smooth; larger values give a pixel-art look
uniform float grainIntensity;
uniform float colorVariation;
uniform vec3 sandColor;
uniform float noiseScale;
uniform vec2 resolution;       // height map size in pixels

uniform vec3 sunDirection;     // unit vector toward the sun; x right, y down, z up
uniform vec3 sunColor;
uniform float ambientStrength; // light that reaches shadows (sky light)
uniform vec3 shadowTint;       // colour of that sky light, from the palette
uniform float sandDepth;       // how many pixels of height the red range 0..1 spans
uniform float rockHeight;      // how many pixels tall green = 1 is

uniform Image floatMap;        // floating rocks from above; see floatmap.frag
uniform float floatScale;      // pixels of height for 1.0 in the float map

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

// Total height in pixels at a point: sand surface plus any rock.
float surfaceHeight(Image tex, vec2 uv) {
    vec4 h = Texel(tex, uv);
    return h.r * sandDepth + h.g * rockHeight;
}

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords) {
    vec2 texel = 1.0 / resolution;

    // --- 1. Grain -------------------------------------------------------
    // Snap to blocks of pixelSize for the optional pixel-art look.
    vec2 pixel = floor(uv * resolution / pixelSize) * pixelSize;
    vec2 noiseCoord = pixel / resolution * noiseScale;
    float grain = fbm(noiseCoord) * 0.7 + noise(noiseCoord * 8.0) * 0.3;
    vec3 base = sandColor * (1.0 + (grain - 0.5) * (grainIntensity + colorVariation));
    float speckle = hash(pixel);
    if (speckle > 0.97) {
        base = mix(base, vec3(1.0), 0.25);      // a bright grain
    } else if (speckle < 0.03) {
        base = mix(base, vec3(0.0), 0.2);       // a dark grain
    }

    // --- 2. Shading from the slope ----------------------------------------
    // Compare the heights left/right and above/below this pixel. The
    // differences are the slope; a surface normal points "uphill-away".
    float hL = Texel(tex, uv - vec2(texel.x, 0.0)).r;
    float hR = Texel(tex, uv + vec2(texel.x, 0.0)).r;
    float hN = Texel(tex, uv - vec2(0.0, texel.y)).r;
    float hS = Texel(tex, uv + vec2(0.0, texel.y)).r;
    vec3 normal = normalize(vec3((hL - hR) * sandDepth, (hN - hS) * sandDepth, 2.0));
    float diffuse = max(dot(normal, sunDirection), 0.0);

    // --- 3. Cavity ---------------------------------------------------------
    // Average the sand height on a ring 4 px out. If this pixel sits below
    // that average it's down in a groove, where the walls hide part of the
    // sky; if it's above, it's on a crest and sees it all. The difference,
    // in pixels of height, darkens troughs and lifts crests a touch.
    float hC = Texel(tex, uv).r;
    float ring = 0.0;
    for (int i = 0; i < 8; i++) {
        float a = float(i) * 0.7854;  // 45 degrees apart
        ring += Texel(tex, uv + vec2(cos(a), sin(a)) * 4.0 * texel).r;
    }
    float cavity = (ring / 8.0 - hC) * sandDepth;      // > 0 in a trough
    float ao = clamp(1.0 - cavity * 0.16, 0.55, 1.08);

    // --- 4. Shadows --------------------------------------------------------
    // Walk toward the sun. The sun's ray climbs `rise` pixels of height for
    // every pixel walked; if the surface there pokes above the ray, the sun is
    // blocked. Comparing softly (over 1.5 px of height) keeps edges smooth.
    float h0 = surfaceHeight(tex, uv);
    vec2 toSun = normalize(sunDirection.xy);
    float rise = sunDirection.z / max(length(sunDirection.xy), 0.001);
    float shadow = 1.0;
    // 100 steps of 2 px: shadows up to 200 px long, enough for a low sun.
    for (int i = 1; i <= 100; i++) {
        float d = float(i) * 2.0;
        vec2 p = uv + toSun * d * texel;
        if (p.x < 0.0 || p.y < 0.0 || p.x > 1.0 || p.y > 1.0) {
            break;
        }
        float blocker = surfaceHeight(tex, p) - (h0 + rise * d);
        shadow = min(shadow, clamp(1.0 - blocker / 1.5, 0.0, 1.0));
    }

    // Floating rocks are high up, so their shadows land far away: walk up to
    // 600 px in coarser 6 px steps. The ray is blocked where it passes
    // between a rock's bottom and top; the soft edges (6 px of height) keep
    // the coarse steps from showing.
    for (int i = 1; i <= 100; i++) {
        float d = float(i) * 6.0;
        vec2 p = uv + toSun * d * texel;
        if (p.x < 0.0 || p.y < 0.0 || p.x > 1.0 || p.y > 1.0) {
            break;
        }
        vec4 f = Texel(floatMap, p);
        float ray = h0 + rise * d;
        float inside = smoothstep(f.r * floatScale - 6.0, f.r * floatScale + 6.0, ray)
                     * (1.0 - smoothstep(f.g * floatScale - 6.0, f.g * floatScale + 6.0, ray));
        shadow = min(shadow, 1.0 - inside * f.b);
    }

    // Sky light blocked by floating rocks: sand right under one sees less
    // of the sky, so it's a little darker even when the sun's shadow falls
    // elsewhere. Averaging the float map's coverage over two rings around
    // this pixel (18 and 36 px out) gives a soft patch.
    float occlusion = 0.0;
    float spread = 18.0;
    for (int i = 0; i < 12; i++) {
        float a = float(i) * 0.5236;  // 30 degrees apart
        vec2 dir = vec2(cos(a), sin(a));
        occlusion += Texel(floatMap, uv + dir * spread * texel).b;
        occlusion += Texel(floatMap, uv + dir * spread * 2.0 * texel).b;
    }
    occlusion = occlusion / 24.0 * 0.6;

    // Combine. Divide by what flat, sunlit sand would get, so open sand keeps
    // roughly its base colour and only slopes and shadows change it.
    // Sky light carries the palette's shadow tint, so shade and shadow come
    // out warm (or grey) while sunlit sand keeps its own colour.
    vec3 light = shadowTint * ambientStrength * (1.0 - occlusion) * ao
               + (1.0 - ambientStrength) * sunColor * diffuse * shadow * mix(1.0, ao, 0.5);
    vec3 flatLight = shadowTint * ambientStrength + (1.0 - ambientStrength) * sunDirection.z;
    return vec4(base * light / flatLight, 1.0);
}
