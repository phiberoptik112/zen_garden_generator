-- The route a rake takes through a generated garden, for the self-raking
-- animation in ambient mode.
--
-- A garden is raked in passes: one trip of the rake along a line or around a
-- ring. Each pass holds:
--   chunks   the grooves it leaves, cut into short pieces (at most CHUNK px),
--            each tagged with `p`: how far along the pass the rake is when it
--            draws that piece. Sorted by p.
--   length   the pass's full length, in the same units as p
--   head(p)  where the rake's centre is at p: x, y and the unit direction of
--            travel
--   contact  stretches {from, to} of p where the rake touches the sand.
--            Between them (over another group's rings, or a rock) it's lifted.
--   profile  the rake profile (tine spacing and width)
local Toolpath = {}

local CHUNK = 8

local function copy(t)
    local c = {}
    for k, v in pairs(t) do c[k] = v end
    return c
end

-- Cut segments into pieces no longer than CHUNK, so a groove appears a little
-- at a time behind the rake rather than a whole line at once.
function Toolpath.chunk(segments)
    local out = {}
    for _, s in ipairs(segments) do
        local dx, dy = s.x2 - s.x1, s.y2 - s.y1
        local n = math.max(1, math.ceil(math.sqrt(dx * dx + dy * dy) / CHUNK))
        for i = 0, n - 1 do
            local c = copy(s)
            c.x1, c.y1 = s.x1 + dx * i / n, s.y1 + dy * i / n
            c.x2, c.y2 = s.x1 + dx * (i + 1) / n, s.y1 + dy * (i + 1) / n
            out[#out + 1] = c
        end
    end
    return out
end

-- Build a pass. pOf(chunk) says how far along the pass a chunk lies.
function Toolpath.pass(segments, length, head, pOf, profile)
    local chunks = Toolpath.chunk(segments)
    for _, c in ipairs(chunks) do
        c.p = pOf(c)
    end
    table.sort(chunks, function(a, b) return a.p < b.p end)

    -- The rake is down wherever chunks lie close together; a gap of more than
    -- a couple of chunks means it has to lift over something.
    local contact = {}
    for _, c in ipairs(chunks) do
        local last = contact[#contact]
        if last and c.p - last[2] <= 2 * CHUNK then
            last[2] = c.p
        else
            contact[#contact + 1] = {c.p, c.p}
        end
    end
    for _, span in ipairs(contact) do
        span[1] = math.max(0, span[1] - CHUNK)
        span[2] = math.min(length, span[2] + CHUNK)
    end

    return {chunks = chunks, length = length, head = head, contact = contact, profile = profile}
end

-- Head position and heading from a function that places the rake at p.
local function headFrom(place, fallbackDx, fallbackDy)
    return function(p)
        local ax, ay = place(p)
        local bx, by = place(p + 2)
        local dx, dy = bx - ax, by - ay
        local d = math.sqrt(dx * dx + dy * dy)
        if d < 1e-6 then
            return ax, ay, fallbackDx, fallbackDy
        end
        return ax, ay, dx / d, dy / d
    end
end

-- A pass across the garden along height y. dir = 1 runs left to right, -1
-- right to left. warp(x, y), if given, bends the path the way the generator
-- bent the flowing lines; their segments carry `u`, the unbent x they came
-- from, so they can be placed along the pass.
function Toolpath.line(segments, y, width, dir, warp, profile)
    local x0, x1 = -10, width + 10
    local function place(p)
        local x = dir > 0 and x0 + p or x1 - p
        if warp then
            return warp(x, y)
        end
        return x, y
    end
    local function pOf(c)
        local u = c.u or (c.x1 + c.x2) / 2
        return dir > 0 and u - x0 or x1 - u
    end
    return Toolpath.pass(segments, x1 - x0, headFrom(place, dir, 0), pOf, profile)
end

-- A pass once around a ring of radius r, starting at startAngle.
function Toolpath.ring(segments, cx, cy, r, startAngle, profile)
    local function place(p)
        local a = startAngle + p / r
        return cx + math.cos(a) * r, cy + math.sin(a) * r
    end
    local function pOf(c)
        local mx, my = (c.x1 + c.x2) / 2, (c.y1 + c.y2) / 2
        local a = (math.atan2(my - cy, mx - cx) - startAngle) % (2 * math.pi)
        return a * r
    end
    return Toolpath.pass(segments, 2 * math.pi * r, headFrom(place, 1, 0), pOf, profile)
end

-- Passes that smooth the whole garden flat with the back of the rake, in
-- rows `band` px tall, alternating direction.
function Toolpath.smoothing(width, height, band)
    local passes = {}
    local profile = {length = band, spacing = band, thickness = band}
    local row = 0
    for y = band / 2, height + band / 2, band do
        local dir = (row % 2 == 0) and 1 or -1
        local segment = {x1 = -10, y1 = y, x2 = width + 10, y2 = y, flat = true, thickness = band + 2}
        local pass = Toolpath.line({segment}, y, width, dir, nil, profile)
        pass.flat = true
        table.insert(passes, pass)
        row = row + 1
    end
    return passes
end

return Toolpath
