-- The scenery behind the garden in the 3D view: a misty canyon, generated
-- from the garden's seed.
--
-- It's a painted panorama rather than real 3D: a ring of flat layers all the
-- way round the garden, each further layer paler with haze. Positions are
-- angles as seen from the camera, in radians: theta across (0 = straight
-- ahead from the default camera position) and v up from the horizon. To
-- draw, they're scaled to screen pixels and the panorama is turned with the
-- camera, so walking the camera round (Left/Right) pans the scenery.
--
-- From far to near:
--   a low ridge of distant mountains;
--   canyon walls in several layers on either side of a gap straight ahead,
--     with ledges, pines clinging to them and on top, and sometimes
--     walkways strung across;
--   a pagoda at the far end of the canyon (usually), between the layers.
--
-- Each layer is one mesh. The vertex colour carries data for
-- shaders/backdrop.frag, not a colour: red is how exposed the surface is to
-- side light, green which way it faces (0 right, 1 left, 0.5 the camera) and
-- blue the material (0 rock, 0.5 foliage, 1 wood or roof tiles). The shader
-- colours, lights and hazes each layer for the time of day.
local IsoView = require('src/utils/IsoView')

local Backdrop = {}
Backdrop.__index = Backdrop

local PI = math.pi
local ROCK, FOLIAGE, WOOD = 0, 0.5, 1

local function lerp(a, b, t) return a + (b - a) * t end
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function step(t)  -- 0 below -1, 1 above 1, smooth between
    t = clamp((t + 1) / 2, 0, 1)
    return t * t * (3 - 2 * t)
end

-- Layered noise, 0..1.
local function fbm(x, y)
    return (love.math.noise(x, y) * 0.55 + love.math.noise(x * 2.1, y + 7) * 0.3
            + love.math.noise(x * 4.3, y + 13) * 0.15)
end

-- Collects triangles for one mesh.
local Builder = {}
Builder.__index = Builder

local function builder() return setmetatable({verts = {}}, Builder) end

function Builder:vertex(t, v, exposure, facing, kind)
    local vs = self.verts
    vs[#vs + 1] = {t, v, t, v, exposure, facing, kind, 1}
end

-- p = {theta, v, exposure}
function Builder:triangle(a, b, c, facing, kind)
    self:vertex(a[1], a[2], a[3], facing, kind)
    self:vertex(b[1], b[2], b[3], facing, kind)
    self:vertex(c[1], c[2], c[3], facing, kind)
end

function Builder:quad(a, b, c, d, facing, kind)
    self:triangle(a, b, c, facing, kind)
    self:triangle(a, c, d, facing, kind)
end

function Builder:rect(t1, v1, t2, v2, exposure, kind)
    self:quad({t1, v1, exposure}, {t2, v1, exposure}, {t2, v2, exposure}, {t1, v2, exposure}, 0.5, kind)
end

-- A flat ellipse, lit from above: a clump of pine needles.
function Builder:ellipse(t, v, rt, rv, kind)
    local n = 12
    local centre = {t, v, 0.6}
    for i = 0, n - 1 do
        local a1, a2 = i / n * 2 * PI, (i + 1) / n * 2 * PI
        local p1 = {t + math.cos(a1) * rt, v + math.sin(a1) * rv, 0.3 + 0.7 * math.max(0, math.sin(a1))}
        local p2 = {t + math.cos(a2) * rt, v + math.sin(a2) * rv, 0.3 + 0.7 * math.max(0, math.sin(a2))}
        self:triangle(centre, p1, p2, 0.5, kind)
    end
end

function Builder:mesh()
    if #self.verts == 0 then return nil end
    return love.graphics.newMesh(self.verts, "triangles", "static")
end

-- A pine growing from (t, v), `size` tall, leaning toward `dir` (-1 left,
-- 1 right): a crooked trunk with flat clumps of needles off to the sides.
local function pine(b, rng, t, v, size, dir)
    local n = 6
    local bend = lerp(0.3, 0.9, rng:random()) * dir
    local pts = {}
    for i = 0, n do
        local f = i / n
        pts[i + 1] = {t + bend * size * f * f * 0.7 + (rng:random() - 0.5) * size * 0.03,
                      v + size * 0.75 * f}
    end
    for i = 1, n do
        local p, q = pts[i], pts[i + 1]
        local w1 = size * 0.035 * (1 - 0.6 * (i - 1) / n)
        local w2 = size * 0.035 * (1 - 0.6 * i / n)
        b:quad({p[1] - w1, p[2], 0.3}, {p[1] + w1, p[2], 0.3},
               {q[1] + w2, q[2], 0.3}, {q[1] - w2, q[2], 0.3}, 0.5, WOOD)
    end
    local pads = rng:random(3, 5)
    local side = rng:random() < 0.5 and -1 or 1
    for k = 1, pads do
        local f = lerp(0.45, 1, (k - 1) / math.max(1, pads - 1))
        local i = math.floor(f * n) + 1
        local base = pts[math.min(i, n + 1)]
        local reach = size * lerp(0.08, 0.28, rng:random()) * (k == pads and 0.3 or 1)
        local ct, cv = base[1] + side * reach, base[2] + size * 0.03
        local w = size * lerp(0.2, 0.36, rng:random()) * (1.15 - 0.4 * f)
        -- A branch out to the clump.
        b:quad({base[1], base[2] - size * 0.01, 0.3}, {ct, cv - size * 0.01, 0.3},
               {ct, cv + size * 0.005, 0.3}, {base[1], base[2] + size * 0.012, 0.3}, 0.5, WOOD)
        for c = -1, 1 do
            b:ellipse(ct + c * w * 0.32, cv + (c == 0 and w * 0.06 or 0), w * 0.42, w * 0.15, FOLIAGE)
        end
        side = -side
    end
end

-- A pagoda standing on the ground at (t, v), `h` tall.
local function pagoda(b, rng, t, v, h)
    local tiers = rng:random(3, 6)
    local w0 = h * lerp(0.26, 0.34, rng:random())
    local y = v
    b:rect(t - w0 * 1.1, y - 0.01, t + w0 * 1.1, y + h * 0.04, 0.45, WOOD)
    y = y + h * 0.04
    local tier = h * 0.74 / tiers
    for i = 0, tiers - 1 do
        local w = w0 * (1 - 0.1 * i)
        local body = tier * (i == 0 and 0.75 or 0.55)
        b:rect(t - w / 2, y, t + w / 2, y + body, 0.25, WOOD)
        y = y + body
        -- The roof: wide eaves, sloping in, tips turned up.
        local e, top = w * 0.9, tier * 0.36
        b:quad({t - e, y, 0.35}, {t + e, y, 0.35}, {t + w * 0.42, y + top, 0.95},
               {t - w * 0.42, y + top, 0.95}, 0.5, WOOD)
        for s = -1, 1, 2 do
            b:triangle({t + s * e, y, 0.4}, {t + s * (e + w * 0.14), y + top * 0.7, 0.9},
                       {t + s * (e - w * 0.2), y + top * 0.3, 0.6}, 0.5, WOOD)
        end
        y = y + top
    end
    -- Spire with rings.
    local sw = w0 * 0.035
    b:rect(t - sw, y, t + sw, y + h * 0.2, 0.5, WOOD)
    for r = 1, 4 do
        local ry = y + h * 0.04 * r
        b:rect(t - sw * 3, ry, t + sw * 3, ry + h * 0.008, 0.7, WOOD)
    end
end

-- Canyon layers, far to near. d: how far (1 = the horizon), which sets the
-- haze. gap: half-width of the opening straight ahead at the bottom.
-- top: height of the wall tops. base: where the walls meet the ground (a
-- nearer wall's foot is further below the horizon).
local LAYERS = {
    {d = 0.84, gap = 0.06, top = 0.30, base = -0.012},
    {d = 0.66, gap = 0.14, top = 0.46, base = -0.03},
    {d = 0.46, gap = 0.27, top = 0.78, base = -0.08},
    {d = 0.24, gap = 0.47, top = 1.40, base = -0.40},
}
local RIDGE_HAZE = 0.93
local PAGODA_HAZE = 0.74

-- One canyon wall: `sgn` -1 for the left, 1 for the right. Returns the
-- wall's inner edge, as a function of height, for pines and walkways.
local function wall(b, rng, L, centre, sgn, decor)
    local s = 1 - L.d * 0.7  -- feature size: nearer layers have bigger features
    local g0 = L.gap * lerp(0.85, 1.2, rng:random())
    local lean = lerp(0.05, 0.6, rng:random())
    local vTop = L.top * lerp(0.85, 1.15, rng:random())
    local off = rng:random() * 100
    local ledges = {}
    for i = 1, rng:random(2, 5) do
        ledges[i] = {lerp(L.base + 0.02, vTop * 0.85, rng:random()), lerp(0.008, 0.035, rng:random()) * s}
    end
    local function inner(v)
        local x = g0 + lean * (v - L.base) + 0.06 * s * (fbm(v * 9 / s, off) - 0.5)
        for _, l in ipairs(ledges) do
            x = x + l[2] * step((v - l[1]) / 0.006)
        end
        local sh = 0.1  -- the top rounds over, away from the gap
        if v > vTop - sh then
            x = x + 0.5 * ((v - vTop + sh) / sh) ^ 2
        end
        return centre + sgn * x
    end
    local function limit(t) return clamp(t, -PI, PI) end

    -- The face: rows up the wall, each with columns from the inner edge out
    -- to the far side of the panorama. The inner edge catches side light.
    local band = 0.012 + 0.03 * s
    local facing = sgn > 0 and 1 or 0  -- a right wall's inner face looks left
    local rows = {}
    local v = L.base
    while true do
        local ti = inner(v)
        rows[#rows + 1] = {
            {limit(ti), v, 1.0}, {limit(ti + sgn * band), v, 0.55},
            {limit(ti + sgn * band * 4), v, 0.3}, {sgn * PI, v, 0.3},
        }
        if v >= vTop then break end
        v = math.min(vTop, v + 0.005)
    end
    for j = 1, #rows - 1 do
        local r1, r2 = rows[j], rows[j + 1]
        for c = 1, 3 do
            b:quad(r1[c], r1[c + 1], r2[c + 1], r2[c], c < 3 and facing or 0.5, ROCK)
        end
    end
    -- The top: a bumpy crest from the inner edge outward.
    local t0 = inner(vTop)
    local crest = {}
    local n = math.max(2, math.floor(math.abs(sgn * PI - t0) / 0.008))
    for i = 0, n do
        local t = lerp(t0, sgn * PI, i / n)
        local rise = math.min(1, i / 6) * (0.015 + 0.06 * s * fbm(t * 5, off + 3))
        crest[i + 1] = {t, vTop + rise}
    end
    for i = 1, n do
        local p, q = crest[i], crest[i + 1]
        b:quad({p[1], vTop, 0.3}, {q[1], vTop, 0.3}, {q[1], q[2], 0.5}, {p[1], p[2], 0.5}, 0.5, ROCK)
    end

    -- Pines on ledges, leaning out over the gap, and along the crest.
    for _, l in ipairs(ledges) do
        if rng:random() < 0.6 then
            pine(decor, rng, inner(l[1] - 0.008) - sgn * 0.003, l[1] - 0.004,
                 lerp(0.05, 0.11, rng:random()) * s, -sgn)
        end
    end
    for _ = 1, rng:random(2, 6) do
        local i = rng:random(2, math.min(n, 60))
        pine(decor, rng, crest[i][1], crest[i][2] - 0.004,
             lerp(0.05, 0.1, rng:random()) * s, rng:random() < 0.6 and -sgn or sgn)
    end
    return inner
end

function Backdrop:new()
    return setmetatable({layers = {}, seed = nil}, Backdrop)
end

-- Build the scenery for a garden seed. The same seed always gives the
-- same canyon.
function Backdrop:generate(seed)
    self.seed = seed
    local rng = love.math.newRandomGenerator(seed + 7919)
    self.layers = {}

    -- Distant ridge.
    local ridge = builder()
    local off = rng:random() * 100
    local prev
    for i = 0, 400 do
        local t = lerp(-PI, PI, i / 400)
        local h = 0.015 + 0.1 * fbm(t * 1.7 + off, 1) ^ 2 + 0.02 * fbm(t * 9, off)
        local p = {t, h}
        if prev then
            ridge:quad({prev[1], -0.02, 0.3}, {p[1], -0.02, 0.3}, {p[1], p[2], 0.6}, {prev[1], prev[2], 0.6}, 0.5, ROCK)
        end
        prev = p
    end
    table.insert(self.layers, {mesh = ridge:mesh(), haze = RIDGE_HAZE, base = -0.02, mistTop = 0.05})

    local centre = (rng:random() * 2 - 1) * 0.04
    for li, L in ipairs(LAYERS) do
        local b = builder()
        local decor = builder()
        local c = centre + (rng:random() * 2 - 1) * 0.03 * li
        local left = wall(b, rng, L, c, -1, decor)
        local right = wall(b, rng, L, c, 1, decor)
        -- Walkways strung across the gap in the far layers.
        if li <= 2 and rng:random() < 0.55 then
            for _ = 1, rng:random(1, 2) do
                local v = lerp(0.05, L.top * 0.6, rng:random())
                local t1, t2 = left(v) + 0.004, right(v) - 0.004
                if t2 > t1 then
                    local th = 0.0025
                    decor:rect(t1, v, t2, v + th, 0.6, WOOD)
                    local posts = math.floor((t2 - t1) / 0.03)
                    for k = 1, posts - 1 do
                        local t = lerp(t1, t2, k / posts)
                        decor:rect(t - 0.0007, v - 0.025, t + 0.0007, v, 0.4, WOOD)
                    end
                end
            end
        end
        -- The pagoda stands at the far end of the canyon, seen through the
        -- first layer's gap, so it's drawn just before that layer.
        if li == 1 and rng:random() < 0.8 then
            local p = builder()
            pagoda(p, rng, c + (rng:random() * 2 - 1) * L.gap * 0.5, -0.006, lerp(0.13, 0.2, rng:random()))
            table.insert(self.layers, {mesh = p:mesh(), haze = PAGODA_HAZE ^ 1.6, base = -0.016, mistTop = 0.07})
        end
        table.insert(self.layers, {mesh = b:mesh(), decor = decor:mesh(), haze = L.d ^ 1.6,
                                   base = L.base, mistTop = 0.06 + 0.12 * (1 - L.d)})
    end
end

local function mix(a, b, f)
    return {a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f}
end
local function mul(a, b) return {a[1] * b[1], a[2] * b[2], a[3] * b[3]} end

-- Colours for the scenery at this time of day: the palette's scenery
-- colours, nudged toward the day cycle's sky and tinted by it.
function Backdrop.colours(scenery, light, sky)
    local tint = light.tint or {1, 1, 1}
    local top, horizon = scenery.sky, scenery.mist
    if sky then
        top = mix(top, sky.skyTop, 0.35)
        horizon = mix(horizon, sky.skyBottom, 0.3)
    end
    return {
        skyTop = mul(top, tint),
        horizon = mul(horizon, tint),
        floor = mul(scenery.floor, tint),
        rock = scenery.rock, foliage = scenery.foliage, structure = scenery.structure,
    }
end

-- Draw the scenery over the whole window, for the camera `iso`. `light` is
-- GardenView:lighting(); `sky` the day cycle's colours (or nil).
function Backdrop:draw(iso, shader, scenery, light, sky)
    local W, H = love.graphics.getDimensions()
    local s = iso.k * iso.D  -- screen pixels per radian
    local horizon = iso:horizonY()
    local col = Backdrop.colours(scenery, light, sky)
    local function skyAt(v)
        local f = clamp(v / 0.7, 0, 1)
        f = f * f * (3 - 2 * f)
        return mix(col.horizon, col.skyTop, f)
    end
    local function floorAt(v)  -- v below the horizon (negative)
        local f = clamp(-v / 0.35, 0, 1)
        return mix(col.horizon, col.floor, 1 - (1 - f) ^ 3)
    end

    love.graphics.push("all")
    love.graphics.origin()

    -- Sky and ground, as horizontal bands of a gradient.
    local rows = {}
    local vTop, vBottom = (horizon - 0) / s, (horizon - H) / s
    for _, v in ipairs({vTop, 0.4, 0.2, 0.08, 0.02, 0, -0.01, -0.04, -0.1, -0.2, -0.35, vBottom}) do
        if v <= vTop and v >= vBottom then rows[#rows + 1] = v end
    end
    table.sort(rows, function(a, b) return a > b end)
    local verts = {}
    for _, v in ipairs(rows) do
        local c = v >= 0 and skyAt(v) or floorAt(v)
        local y = horizon - v * s
        verts[#verts + 1] = {0, y, 0, 0, c[1], c[2], c[3], 1}
        verts[#verts + 1] = {W, y, 0, 0, c[1], c[2], c[3], 1}
    end
    if #verts >= 4 then
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(love.graphics.newMesh(verts, "strip", "stream"))
    end

    -- Where the sun is, relative to the view: an angle across and up.
    local sun, fwd = light.sun, iso.forward
    local sunTheta = math.atan2(sun[2], sun[1]) - math.atan2(fwd[2], fwd[1])
    sunTheta = (sunTheta + PI) % (2 * PI) - PI
    local sunV = math.asin(clamp(sun[3], -1, 1))
    local sunUp = clamp(sun[3] / 0.12, 0, 1)
    local sc = light.sunColor
    -- A soft glow round the sun, which shows through the canyon's gap.
    if sunUp > 0 and math.abs(sunTheta) < 1.6 then
        love.graphics.setBlendMode("add")
        local gx, gy = W / 2 + sunTheta * s, horizon - sunV * s
        -- Rings of vertices fading out from the centre; the GPU blends
        -- smoothly between them.
        local rings = {{0, 0.45}, {0.06, 0.3}, {0.16, 0.14}, {0.32, 0.05}, {0.55, 0}}
        local glow = {}
        local n = 48
        for k = 1, #rings - 1 do
            local r1, a1, r2, a2 = rings[k][1] * s, rings[k][2] * sunUp, rings[k + 1][1] * s, rings[k + 1][2] * sunUp
            for i = 0, n - 1 do
                local c1, s1 = math.cos(i / n * 2 * PI), math.sin(i / n * 2 * PI)
                local c2, s2 = math.cos((i + 1) / n * 2 * PI), math.sin((i + 1) / n * 2 * PI)
                local p = {gx + c1 * r1, gy + s1 * r1, 0, 0, 1, 1, 1, a1}
                local q = {gx + c2 * r1, gy + s2 * r1, 0, 0, 1, 1, 1, a1}
                local P = {gx + c1 * r2, gy + s1 * r2, 0, 0, 1, 1, 1, a2}
                local Q = {gx + c2 * r2, gy + s2 * r2, 0, 0, 1, 1, 1, a2}
                for _, v in ipairs({p, P, Q, p, Q, q}) do glow[#glow + 1] = v end
            end
        end
        love.graphics.setColor(sc[1], sc[2] * 0.95, sc[3] * 0.85)
        love.graphics.draw(love.graphics.newMesh(glow, "triangles", "stream"))
        love.graphics.setBlendMode("alpha")
    end

    -- The panorama, turned with the camera.
    local view = math.rad(iso.azimuth - IsoView.AZIMUTH)
    view = (view + PI) % (2 * PI) - PI
    love.graphics.setShader(shader)
    love.graphics.setColor(1, 1, 1)
    local function send(name, ...)
        if shader:hasUniform(name) then shader:send(name, ...) end
    end
    send("skyTop", col.skyTop)
    send("horizonColor", col.horizon)
    send("floorColor", col.floor)
    send("rockColor", col.rock)
    send("foliageColor", col.foliage)
    send("structureColor", col.structure)
    send("sunColor", sc)
    send("sunTheta", sunTheta + view)
    send("sunUp", sunUp)
    send("ambientLight", light.ambient or 0.35)
    send("time", love.timer.getTime())
    for _, layer in ipairs(self.layers) do
        send("haze", layer.haze)
        send("layerBase", layer.base)
        send("mistTop", layer.mistTop)
        for wrap = -1, 1 do
            local x0 = W / 2 + (wrap * 2 * PI - view) * s
            -- Only the copies of the panorama that reach the window.
            if x0 + PI * s > 0 and x0 - PI * s < W then
                love.graphics.push()
                love.graphics.translate(x0, horizon)
                love.graphics.scale(s, -s)
                if layer.mesh then love.graphics.draw(layer.mesh) end
                if layer.decor then love.graphics.draw(layer.decor) end
                love.graphics.pop()
            end
        end
    end
    love.graphics.pop()
end

return Backdrop
