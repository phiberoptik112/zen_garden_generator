-- Light through a day, for ambient mode.
--
-- `time` is the time of day from 0 to 1: 0 is midnight, 0.25 sunrise, 0.5
-- noon, 0.75 sunset. DayCycle.at(time) returns everything the renderer needs:
--   sunAngle, sunHeight  where the light comes from (degrees, as the sliders)
--   lightColor           colour and strength of the sun, or the moon at night
--   ambient              how much light reaches shadows
--   tint                 multiplies the whole garden: sky colour and exposure
--   skyTop, skyBottom    the backdrop gradient behind the garden
--
-- The sun rises on the left of the iso view, passes behind the garden at noon
-- (long shadows toward you) and sets on the right. The moon takes the same
-- path at night, lower and fainter. Near the horizon the light fades out, so
-- the switch from sun to moon happens while neither is lighting anything.
local DayCycle = {}

local NIGHT = {
    light = {0.55, 0.65, 0.95}, tint = {0.40, 0.46, 0.64}, ambient = 0.45,
    skyTop = {0.02, 0.03, 0.07}, skyBottom = {0.07, 0.09, 0.18},
}

-- Colour keyframes; values in between are blended.
local KEYS = {
    {t = 0.00, k = NIGHT},
    {t = 0.20, k = NIGHT},
    {t = 0.25, k = {  -- sunrise
        light = {1.00, 0.55, 0.35}, tint = {0.80, 0.70, 0.72}, ambient = 0.40,
        skyTop = {0.22, 0.24, 0.42}, skyBottom = {0.92, 0.60, 0.45}}},
    {t = 0.32, k = {
        light = {1.00, 0.86, 0.68}, tint = {0.97, 0.93, 0.88}, ambient = 0.35,
        skyTop = {0.36, 0.50, 0.74}, skyBottom = {0.86, 0.82, 0.78}}},
    {t = 0.50, k = {  -- noon
        light = {1.00, 0.97, 0.90}, tint = {1.00, 1.00, 1.00}, ambient = 0.35,
        skyTop = {0.40, 0.58, 0.82}, skyBottom = {0.80, 0.86, 0.92}}},
    {t = 0.68, k = {
        light = {1.00, 0.84, 0.62}, tint = {0.98, 0.92, 0.85}, ambient = 0.35,
        skyTop = {0.38, 0.48, 0.72}, skyBottom = {0.90, 0.80, 0.68}}},
    {t = 0.75, k = {  -- sunset
        light = {1.00, 0.48, 0.25}, tint = {0.82, 0.66, 0.66}, ambient = 0.40,
        skyTop = {0.26, 0.20, 0.40}, skyBottom = {0.96, 0.52, 0.32}}},
    {t = 0.80, k = NIGHT},
    {t = 1.00, k = NIGHT},
}

local function mix(a, b, f)
    if type(a) == "number" then
        return a + (b - a) * f
    end
    local out = {}
    for i = 1, #a do out[i] = a[i] + (b[i] - a[i]) * f end
    return out
end

local function smoothstep(x)
    x = math.max(0, math.min(1, x))
    return x * x * (3 - 2 * x)
end

-- Position along an arc across the sky. f runs 0..1 from rising to setting.
local function arc(f, peak)
    local s = math.sin(math.pi * f)
    -- Never quite on the horizon, so shadows stay a sensible length.
    return 135 + 180 * f, 4 + (peak - 4) * s, smoothstep(s / 0.12)
end

function DayCycle.at(time)
    time = time % 1
    local a, b = KEYS[1], KEYS[#KEYS]
    for i = 1, #KEYS - 1 do
        if time >= KEYS[i].t and time <= KEYS[i + 1].t then
            a, b = KEYS[i], KEYS[i + 1]
            break
        end
    end
    local f = (b.t > a.t) and (time - a.t) / (b.t - a.t) or 0
    local light = {}
    for key, value in pairs(a.k) do
        light[key] = mix(value, b.k[key], f)
    end

    local angle, height, strength
    local isDay = time >= 0.25 and time <= 0.75
    if isDay then
        angle, height, strength = arc((time - 0.25) / 0.5, 55)
    else
        angle, height, strength = arc(((time + 0.5) % 1 - 0.25) / 0.5, 38)
    end
    light.sunAngle, light.sunHeight = angle, height
    light.lightColor = {light.light[1] * strength, light.light[2] * strength, light.light[3] * strength}
    light.isNight = not isDay
    return light
end

-- "07:30" for a time of day.
function DayCycle.clock(time)
    local minutes = math.floor((time % 1) * 24 * 60)
    return string.format("%02d:%02d", math.floor(minutes / 60), minutes % 60)
end

return DayCycle
