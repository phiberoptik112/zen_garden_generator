// Gaussian blur, one direction at a time.
// Drawn twice: once with direction = (1/width, 0) for a horizontal pass, then
// with (0, 1/height) for a vertical pass. Two 1D passes give the same result as
// one 2D blur at a fraction of the cost.
//
// Used on the height map so rake grooves get soft, rounded profiles instead of
// hard one-pixel steps; smooth slopes are what make lighting look natural.

uniform vec2 direction; // one texel step along the blur axis, times a spread

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen_coords) {
    // Weights of a 9-tap Gaussian; they add up to 1 so overall brightness is kept.
    float w0 = 0.227027;
    float w1 = 0.1945946;
    float w2 = 0.1216216;
    float w3 = 0.054054;
    float w4 = 0.016216;

    vec4 sum = Texel(tex, uv) * w0;
    sum += (Texel(tex, uv + direction * 1.0) + Texel(tex, uv - direction * 1.0)) * w1;
    sum += (Texel(tex, uv + direction * 2.0) + Texel(tex, uv - direction * 2.0)) * w2;
    sum += (Texel(tex, uv + direction * 3.0) + Texel(tex, uv - direction * 3.0)) * w3;
    sum += (Texel(tex, uv + direction * 4.0) + Texel(tex, uv - direction * 4.0)) * w4;
    return vec4(sum.rgb, 1.0);
}
