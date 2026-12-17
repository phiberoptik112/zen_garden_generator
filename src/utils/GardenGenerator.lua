-- Composes a whole garden from a seed, loosely following karesansui (dry
-- garden) conventions:
--   * rocks come in groups of 1, 3 or 5, each with one large main rock
--   * groups sit near rule-of-thirds points, never dead centre, leaving
--     open sand
--   * rings of raking ripple out around each group
--   * parallel lines fill the rest, either stopping at the outer ring
--     (traditional) or flowing around it
--   * a few islands float above the sand, most with a bonsai on top, grouped
--     by the same rules and placed in the spaces the sand groups leave
--
-- Besides the finished strokes, it records the order a rake would draw them
-- in (see Toolpath.lua), which ambient mode animates.
--
-- The same seed and chaos always give the same garden. Chaos (0..1) loosens
-- the rules: placement drifts, even-sized groups appear, sizes vary more and
-- flowing lines become likelier.
local RakePatterns = require('src/utils/RakePatterns')
local Toolpath = require('src/utils/Toolpath')
local IsoView = require('src/utils/IsoView')

local GardenGenerator = {}

local function lerp(a, b, t)
    return a + (b - a) * t
end

local function copy(t)
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
end

-- Group sizes: odd numbers are traditional; chaos lets any size in.
local function pickGroupSize(rng, chaos)
    if rng:random() < chaos * 0.5 then
        return rng:random(1, 5)
    end
    local r = rng:random()
    if r < 0.3 then return 1 elseif r < 0.8 then return 3 else return 5 end
end

-- Group anchors near rule-of-thirds points (and two side points), shuffled
-- and jittered so the layout is never symmetric. Each anchor keeps at least
-- MIN_GAP from the others so groups read as separate; if no spot allows that,
-- the spot furthest from the rest is used.
local MIN_GAP = 240

local function pickAnchors(rng, count, w, h, chaos)
    local spots = {
        {w / 3, h / 3}, {2 * w / 3, h / 3}, {w / 3, 2 * h / 3}, {2 * w / 3, 2 * h / 3},
        {w / 5, h / 2}, {4 * w / 5, h / 2},
    }
    for i = #spots, 2, -1 do
        local j = rng:random(1, i)
        spots[i], spots[j] = spots[j], spots[i]
    end
    local function candidate(spot)
        local jitter = 40 + 60 * chaos
        local x = spot[1] + (rng:random() * 2 - 1) * jitter
        local y = spot[2] + (rng:random() * 2 - 1) * jitter
        -- With chaos, drift toward a fully random spot.
        return lerp(x, rng:random() * w, chaos * 0.6), lerp(y, rng:random() * h, chaos * 0.6)
    end
    local function nearest(x, y, anchors)
        local best = math.huge
        for _, a in ipairs(anchors) do
            best = math.min(best, math.sqrt((a[1] - x)^2 + (a[2] - y)^2))
        end
        return best
    end

    local anchors = {}
    for _ = 1, count do
        local bestX, bestY, bestGap = nil, nil, -1
        for _, spot in ipairs(spots) do
            local x, y = candidate(spot)
            local gap = nearest(x, y, anchors)
            if gap >= MIN_GAP then
                bestX, bestY = x, y
                break
            elseif gap > bestGap then
                bestX, bestY, bestGap = x, y, gap
            end
        end
        table.insert(anchors, {bestX, bestY})
    end
    return anchors
end

-- Place one group around (ax, ay). `opts.mainSize` is the main rock's
-- diameter before jitter; `opts.place(x, y, size)` adds a rock and returns it,
-- or nil if the spot isn't allowed. Companions sit close to the main rock at
-- uneven angles, so a group of three forms a scalene triangle rather than a row.
local function placeGroup(rng, ax, ay, size, chaos, opts)
    local rocks = {}
    local spread = 0.15 + 0.35 * chaos
    local mainSize = math.floor(opts.mainSize * (1 + (rng:random() * 2 - 1) * spread))

    local function try(x, y, s)
        local rock = opts.place(x, y, s)
        if rock then
            rock.seed = rng:random() * 1000  -- shape and texture follow the garden seed
            table.insert(rocks, rock)
        end
        return rock
    end

    local main = try(ax, ay, mainSize)
    for _ = 1, 12 do
        if main then break end
        main = try(ax + (rng:random() * 2 - 1) * 60, ay + (rng:random() * 2 - 1) * 60, mainSize)
    end
    if not main then
        return rocks
    end

    local angle = rng:random() * math.pi * 2
    for k = 2, size do
        local scale = lerp(0.35, 0.65, rng:random()) * (k <= 3 and 1 or 0.75)
        local s = math.max(opts.minSize, math.floor(mainSize * scale))
        local turn = math.rad(rng:random(70, 150))
        for attempt = 1, 16 do
            -- The first two companions hug the main rock; later ones may hug
            -- any rock already in the group.
            local base = (k <= 3) and main or rocks[rng:random(1, #rocks)]
            local a = angle + (k - 1) * turn + attempt * 0.4
            local d = base.size / 2 + s / 2 + opts.gap + rng:random(2, 10)
            if try(base.x + math.cos(a) * d, base.y + math.sin(a) * d, s) then
                break
            end
        end
    end
    return rocks
end

-- The ring zone around a group: centred on the group (weighted toward big
-- rocks), with the first ring's tines just clearing the outermost rock.
local function makeZone(rocks, profile, band, rings)
    local sx, sy, sw = 0, 0, 0
    for _, r in ipairs(rocks) do
        local weight = r.size * r.size
        sx, sy, sw = sx + r.x * weight, sy + r.y * weight, sw + weight
    end
    local zone = {x = sx / sw, y = sy / sw, rings = rings, band = band, halfWidth = profile.length / 2}
    local extent = 0
    for _, r in ipairs(rocks) do
        extent = math.max(extent, math.sqrt((r.x - zone.x)^2 + (r.y - zone.y)^2) + r.size / 2)
    end
    zone.inner = extent + zone.halfWidth + 6
    return zone
end

local function zoneOuter(zone)
    return zone.inner + (zone.rings - 1) * zone.band + zone.halfWidth
end

-- A circular obstacle for RakePatterns.avoidObstacles, which treats
-- `size / 2 + 5` as the radius to keep clear.
local function obstacle(x, y, radius)
    return {x = x, y = y, size = 2 * (radius - 5)}
end

-- Push a point out of each zone so lines flow around the rings instead of
-- through them. Within `reach` of a zone's centre, distances are squeezed
-- into the band just outside the outer ring: lines bunch up and wrap around
-- it without crossing each other.
local function bend(x, y, zones, margin)
    for _, z in ipairs(zones) do
        local dx, dy = x - z.x, y - z.y
        local d = math.sqrt(dx * dx + dy * dy)
        local edge = zoneOuter(z) + margin
        local reach = edge + 70
        if d < reach then
            if d < 0.001 then dx, dy, d = 0, -1, 1 end
            local nd = edge + d * (reach - edge) / reach
            x, y = z.x + dx / d * nd, z.y + dy / d * nd
        end
    end
    return x, y
end

-- One flowing tine line at height y. Points are sampled every 6 px, and
-- wherever bending stretches two neighbours apart (lines sweeping round a
-- zone) the gap is subdivided so the curve stays smooth and never cuts across
-- the rings.
local function flowingLine(y, w, zones, margin, thickness, out)
    local function point(x) return bend(x, y, zones, margin) end
    local function emit(xa, pa, xb, pb, depth)
        local gap = (pb[1] - pa[1])^2 + (pb[2] - pa[2])^2
        if gap > 64 and depth < 10 then
            local xm = (xa + xb) / 2
            local pm = {point(xm)}
            emit(xa, pa, xm, pm, depth + 1)
            emit(xm, pm, xb, pb, depth + 1)
        else
            -- u: the unbent x this piece came from, so the animation knows
            -- when the rake passes it.
            table.insert(out, {x1 = pa[1], y1 = pa[2], x2 = pb[1], y2 = pb[2],
                               thickness = thickness, u = (xa + xb) / 2})
        end
    end
    local prevX, prev = -10, {point(-10)}
    for x = -4, w + 10, 6 do
        local p = {point(x)}
        emit(prevX, prev, x, p, 0)
        prevX, prev = x, p
    end
end

-- Parallel raking across the whole garden, one rake pass every `band` px.
-- Returns all the segments, and the passes in raking order: top to bottom,
-- alternating direction like a gardener walking back and forth.
local function backgroundLines(model, profile, band, zones, flow)
    local w, h = model.width, model.height
    local margin = 6
    local half = math.floor(profile.length / profile.spacing / 2)
    local stops = {}
    if not flow then
        -- Traditional: straight lines stop just short of each group's rings.
        for _, z in ipairs(zones) do
            table.insert(stops, obstacle(z.x, z.y, zoneOuter(z) + margin))
        end
    end
    local warp = flow and function(x, y) return bend(x, y, zones, margin) end or nil

    local all, passes = {}, {}
    local row = 0
    for y = band / 2, h + band / 2, band do
        local segments = {}
        for i = -half, half do
            local ty = y + i * profile.spacing
            if flow then
                flowingLine(ty, w, zones, margin, profile.thickness, segments)
            else
                table.insert(segments, {x1 = -10, y1 = ty, x2 = w + 10, y2 = ty, thickness = profile.thickness})
            end
        end
        segments = RakePatterns.avoidObstacles(segments, stops)
        segments = RakePatterns.avoidObstacles(segments, model.rocks)
        for _, s in ipairs(segments) do table.insert(all, s) end
        local dir = (row % 2 == 0) and 1 or -1
        table.insert(passes, Toolpath.line(segments, y, w, dir, warp, profile))
        row = row + 1
    end
    return all, passes
end

-- Islands floating above the sand, grouped by the same rules as the sand
-- rocks and placed in the spaces those groups leave. They use their own
-- random stream, so adding them didn't change the sand layout of any seed.
--
-- Spacing has to hold where the islands *appear*, not just on the ground. In
-- the 3D view a point z px up is drawn over the sand point
-- (x - z * PX, y - z * PY): further back from the camera, the more so the
-- lower it is. So an island in front of a sand group would hide it, and each
-- sand group also blocks the spot in front of it.
--
-- Each island gets a feature: the main one always has a tree; the others a
-- tree, a few shrubs or a jagged rock.
local FLOAT_LOW, FLOAT_HIGH = 105, 135  -- height of an island's rim above the sand, px
-- How far past the board's back edges (in sand px) an island may appear.
-- From a low camera islands are seen against the scenery behind the garden.
local BEYOND = 140
-- How far back over the sand (in x and in y) a point appears per px of
-- height, for the camera's usual position: both 1 for true isometric.
local PX, PY
do
    local back = 1 / math.tan(math.rad(IsoView.ELEVATION))
    PX = back * math.cos(math.rad(IsoView.AZIMUTH))
    PY = back * math.sin(math.rad(IsoView.AZIMUTH))
end

local function placeFloating(model, seed, chaos)
    local rng = love.math.newRandomGenerator(seed + 104729)
    local w, h = model.width, model.height
    local pad = model.rockSettings.boundaryPadding
    local floating = {}

    -- Candidate anchors: several jittered tries around each rule-of-thirds
    -- spot. Each is scored by its clearance from every sand rock, both on the
    -- ground (for its shadow) and where it appears in the 3D view; the
    -- clearest wins. A second group also keeps clear of the first.
    local lift = (FLOAT_LOW + FLOAT_HIGH) / 2
    local spots = {
        {w / 3, h / 3}, {2 * w / 3, h / 3}, {w / 3, 2 * h / 3}, {2 * w / 3, 2 * h / 3},
        {w / 5, h / 2}, {4 * w / 5, h / 2}, {w / 2, 2 * h / 3}, {2 * w / 3, h / 2},
    }
    local function clearance(x, y, chosen)
        local best = math.huge
        for _, r in ipairs(model.rocks) do
            local onGround = math.sqrt((r.x - x)^2 + (r.y - y)^2)
            local onScreen = math.sqrt((r.x - (x - lift * PX))^2 + (r.y - (y - lift * PY))^2)
            best = math.min(best, math.min(onGround, onScreen) - r.size / 2)
        end
        for _, c in ipairs(chosen) do
            best = math.min(best, math.sqrt((c[1] - x)^2 + (c[2] - y)^2) - 60)
        end
        return best
    end
    local count = 1 + ((rng:random() < 0.3 + 0.4 * chaos) and 1 or 0)
    local anchors = {}
    for i = 1, count do
        -- Room for a main island of about this size (see `place` below).
        local r = 0.5 * lerp(105, 145, 1 - (i - 1) / count)
        local bestX, bestY, bestScore = nil, nil, -math.huge
        for _, spot in ipairs(spots) do
            for _ = 1, 4 do
                local jitter = 50 + 60 * chaos
                local x = spot[1] + (rng:random() * 2 - 1) * jitter
                local y = spot[2] + (rng:random() * 2 - 1) * jitter
                -- Inside the garden, and seen near or over the board.
                if x > pad + 50 and y > pad + 50 and x < w - pad - 50 and y < h - pad - 50
                   and x - lift * PX - r > -BEYOND and y - lift * PY - r > -BEYOND then
                    local score = clearance(x, y, anchors)
                    if score > bestScore then
                        bestX, bestY, bestScore = x, y, score
                    end
                end
            end
        end
        if bestX then
            table.insert(anchors, {bestX, bestY})
        end
    end
    for i, a in ipairs(anchors) do
        local altitude = lerp(FLOAT_LOW, FLOAT_HIGH, rng:random())
        local function place(x, y, size)
            local r = size / 2
            if x < pad + r or x > w - pad - r or y < pad + r or y > h - pad - r then
                return nil
            end
            -- Rocks in a group hover at slightly different heights.
            local z = altitude + (rng:random() * 2 - 1) * 18 * (1 + chaos)
            -- Keep it near or over the board in the 3D view, where it's drawn
            -- above the sand point (x - z * PX, y - z * PY).
            if x - z * PX - r < -BEYOND or y - z * PY - r < -BEYOND then
                return nil
            end
            local feature = "tree"
            if #floating > 0 then
                local roll = rng:random()
                feature = roll < 0.5 and "tree" or (roll < 0.75 and "peak" or "shrubs")
            end
            for _, o in ipairs(floating) do
                local d = math.sqrt((o.x - x)^2 + (o.y - y)^2)
                if d < (o.size + size) / 2 + 24 then
                    return nil
                end
            end
            local rock = {
                x = x, y = y, z = z, size = size, feature = feature,
                phase = rng:random() * math.pi * 2,  -- for the slow bobbing
                period = lerp(7, 11, rng:random()),
            }
            table.insert(floating, rock)
            return rock
        end
        local importance = 1 - (i - 1) / count
        -- Islands are big, so a group stops at three. If even the main
        -- island won't fit, try again a little smaller.
        local groupSize = math.min(3, pickGroupSize(rng, chaos))
        for attempt = 1, 3 do
            local placed = placeGroup(rng, a[1], a[2], groupSize, chaos, {
                mainSize = lerp(105, 145, importance) * 0.8 ^ (attempt - 1),
                minSize = 60,
                gap = 24,
                place = place,
            })
            if #placed > 0 then break end
        end
    end
    model.floatingRocks = floating
end

-- Clear the model and compose a new garden. Returns a summary for display.
function GardenGenerator.generate(model, seed, chaos)
    local rng = love.math.newRandomGenerator(seed)
    model:clearAllRocks()
    model:clearRakePattern()
    local w, h = model.width, model.height

    local profileIndex = ({2, 3, 3, 4})[rng:random(1, 4)]
    local profile = copy(model.rakeProfiles[profileIndex])
    local band = profile.length + 4  -- one rake width plus a small gap

    -- Rocks, in groups.
    local groupCount = rng:random(2, 3) + ((rng:random() < chaos) and 1 or 0)
    local anchors = pickAnchors(rng, groupCount, w, h, chaos)
    local sizes = {}
    local largest = 0
    for i = 1, groupCount do
        sizes[i] = pickGroupSize(rng, chaos)
        largest = math.max(largest, sizes[i])
    end
    -- A garden of lone rocks feels empty; unless chaos is high, make sure the
    -- main group has at least three.
    if largest < 3 and chaos < 0.5 then
        sizes[1] = 3
    end

    local groups = {}
    for i = 1, groupCount do
        local importance = 1 - (i - 1) / groupCount
        local rocks = placeGroup(rng, anchors[i][1], anchors[i][2], sizes[i], chaos, {
            mainSize = lerp(46, 78, importance),
            minSize = model.rockSettings.minSize,
            gap = model.rockSettings.minDistance,
            place = function(x, y, size) return model:addRock(x, y, size) end,
        })
        if #rocks > 0 then
            table.insert(groups, rocks)
        end
    end

    -- A ring zone per group; bigger groups get more rings.
    local zones = {}
    for _, rocks in ipairs(groups) do
        local rings = math.min(5, 2 + math.floor(#rocks / 2) + rng:random(0, 1))
        table.insert(zones, makeZone(rocks, profile, band, rings))
    end
    -- Where zones crowd each other, drop rings until they fit (down to one).
    for i = 1, #zones do
        for j = i + 1, #zones do
            local a, b = zones[i], zones[j]
            local d = math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2)
            while zoneOuter(a) + zoneOuter(b) + 8 > d and (a.rings > 1 or b.rings > 1) do
                if a.rings >= b.rings then a.rings = a.rings - 1 else b.rings = b.rings - 1 end
            end
        end
    end

    -- Background lines first, so the rings drawn after them sit on top.
    local flow = rng:random() < 0.35 + 0.4 * chaos
    local lineSegments, linePasses = backgroundLines(model, profile, band, zones, flow)
    table.insert(model.rakePattern, {segments = lineSegments, profile = profile, shape = "generated"})

    -- The rake does each group's rings first, inside out, then the lines.
    local passes = {}
    for zi, z in ipairs(zones) do
        -- If zones still overlap, earlier zones win.
        local earlier = {}
        for zj = 1, zi - 1 do
            table.insert(earlier, obstacle(zones[zj].x, zones[zj].y, zoneOuter(zones[zj])))
        end
        -- Every ring starts on the side facing the garden's centre, so the
        -- rake steps straight out from one ring to the next.
        local startAngle = math.atan2(h / 2 - z.y, w / 2 - z.x)
        local segments = {}
        for k = 0, z.rings - 1 do
            local radius = z.inner + k * band
            local ring = RakePatterns.circular(z.x, z.y, radius, profile)
            ring = RakePatterns.avoidObstacles(ring, earlier)
            ring = RakePatterns.avoidObstacles(ring, model.rocks)
            for _, s in ipairs(ring) do table.insert(segments, s) end
            table.insert(passes, Toolpath.ring(ring, z.x, z.y, radius, startAngle, profile))
        end
        table.insert(model.rakePattern, {segments = segments, profile = profile, shape = "generated"})
    end
    for _, pass in ipairs(linePasses) do
        table.insert(passes, pass)
    end
    model.toolpath = passes

    placeFloating(model, seed, chaos)

    return {
        seed = seed,
        chaos = chaos,
        style = flow and "flowing" or "straight",
        rocks = #model.rocks,
        groups = #groups,
        floating = #model.floatingRocks,
    }
end

return GardenGenerator
