-- Geometry for one floating island: a slab of sand with a dark, craggy
-- underside that tapers down to hanging points, and something growing or
-- standing on top (a bonsai tree, a few shrubs, or a jagged rock).
--
-- Everything is built as one 3D mesh, centred on the island's top (z = 0 at
-- the rim, z up, x right, y down, all in garden pixels). Each vertex carries:
--   VertexPosition  where it is
--   VertexNormal    which way the surface faces, for lighting
--   VertexKind      what it is made of: 0 sand, 1 rock, 2 bark, 3 leaves;
--                   float.frag picks colour and texture from this
--   VertexColor     baked shading ("ambient occlusion"): darker where little
--                   sky reaches, such as under a canopy or inside foliage
--
-- Most surfaces are built as grids: rows of points running around the shape,
-- like lines of latitude. A grid's normals come from its neighbours (cross
-- the direction around the row with the direction to the next row), the same
-- trick FloatingRocks used for the old boulders.
local Island = {}

Island.FORMAT = {
    {"VertexPosition", "float", 3},
    {"VertexNormal", "float", 3},
    {"VertexKind", "float", 1},
    {"VertexColor", "byte", 4},
}
Island.SAND, Island.ROCK, Island.BARK, Island.LEAF = 0, 1, 2, 3

local SEGMENTS = 48  -- points around the island's outline

local function lerp(a, b, t) return a + (b - a) * t end
local function clamp01(x) return math.max(0, math.min(1, x)) end
local function smoothstep(a, b, x)
    local t = clamp01((x - a) / (b - a))
    return t * t * (3 - 2 * t)
end

local function sub(a, b) return {a[1] - b[1], a[2] - b[2], a[3] - b[3]} end
local function cross(a, b)
    return {a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1]}
end
local function normalize(v)
    local l = math.sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
    if l < 1e-9 then return nil end
    return {v[1] / l, v[2] / l, v[3] / l}
end

---------------------------------------------------------------------------
-- Builder: collects vertices and triangles, then makes the mesh.
---------------------------------------------------------------------------
local Builder = {}
Builder.__index = Builder

function Builder.new()
    return setmetatable({vertices = {}, map = {}}, Builder)
end

function Builder:vertex(p, n, kind, ao)
    local v = self.vertices
    v[#v + 1] = {p[1], p[2], p[3], n[1], n[2], n[3], kind, ao, ao, ao, 1}
    return #v
end

function Builder:triangle(a, b, c)
    local m = self.map
    m[#m + 1] = a; m[#m + 1] = b; m[#m + 1] = c
end

-- A closed band of quads from rows of points. P[i][j]: row i = 0..rows,
-- column j = 0..cols-1, wrapping around. hint(p, i, j) gives a direction the
-- normal should roughly face (outward), used to orient it and as a fallback
-- where a row collapses to a point. ao(p, i, j) is optional.
function Builder:grid(P, rows, cols, kind, hint, ao)
    local base = #self.vertices
    for i = 0, rows do
        for j = 0, cols - 1 do
            local p = P[i][j]
            local along = sub(P[i][(j + 1) % cols], P[i][(j - 1) % cols])
            local across = sub(P[math.min(i + 1, rows)][j], P[math.max(i - 1, 0)][j])
            local h = hint(p, i, j)
            local n = normalize(cross(along, across))
            if not n then
                n = normalize(h) or {0, 0, 1}
            elseif n[1] * h[1] + n[2] * h[2] + n[3] * h[3] < 0 then
                n = {-n[1], -n[2], -n[3]}
            end
            self:vertex(p, n, kind, ao and ao(p, i, j) or 1)
        end
    end
    local function index(i, j) return base + i * cols + (j % cols) + 1 end
    for i = 0, rows - 1 do
        for j = 0, cols - 1 do
            local a, b, c, d = index(i, j), index(i, j + 1), index(i + 1, j), index(i + 1, j + 1)
            self:triangle(a, b, c)
            self:triangle(b, d, c)
        end
    end
end

function Builder:mesh()
    local mesh = love.graphics.newMesh(Island.FORMAT, self.vertices, "triangles", "static")
    mesh:setVertexMap(self.map)
    return mesh
end

---------------------------------------------------------------------------
-- A unit sphere for foliage blobs: an icosahedron with each triangle split
-- in four once (42 points). Built once and reused.
---------------------------------------------------------------------------
local sphere
local function unitSphere()
    if sphere then return sphere end
    local t = (1 + math.sqrt(5)) / 2
    local pts = {
        {-1, t, 0}, {1, t, 0}, {-1, -t, 0}, {1, -t, 0},
        {0, -1, t}, {0, 1, t}, {0, -1, -t}, {0, 1, -t},
        {t, 0, -1}, {t, 0, 1}, {-t, 0, -1}, {-t, 0, 1},
    }
    for k, p in ipairs(pts) do pts[k] = normalize(p) end
    local faces = {
        {1, 12, 6}, {1, 6, 2}, {1, 2, 8}, {1, 8, 11}, {1, 11, 12},
        {2, 6, 10}, {6, 12, 5}, {12, 11, 3}, {11, 8, 7}, {8, 2, 9},
        {4, 10, 5}, {4, 5, 3}, {4, 3, 7}, {4, 7, 9}, {4, 9, 10},
        {5, 10, 6}, {3, 5, 12}, {7, 3, 11}, {9, 7, 8}, {10, 9, 2},
    }
    local cache = {}
    local function midpoint(a, b)
        local key = a < b and (a .. ":" .. b) or (b .. ":" .. a)
        if not cache[key] then
            local p, q = pts[a], pts[b]
            pts[#pts + 1] = normalize({p[1] + q[1], p[2] + q[2], p[3] + q[3]})
            cache[key] = #pts
        end
        return cache[key]
    end
    local split = {}
    for _, f in ipairs(faces) do
        local a, b, c = f[1], f[2], f[3]
        local ab, bc, ca = midpoint(a, b), midpoint(b, c), midpoint(c, a)
        split[#split + 1] = {a, ab, ca}
        split[#split + 1] = {b, bc, ab}
        split[#split + 1] = {c, ca, bc}
        split[#split + 1] = {ab, bc, ca}
    end
    sphere = {points = pts, faces = split}
    return sphere
end

-- A lumpy, slightly flattened ball of leaves. `bottom` and `height` describe
-- the whole pad it belongs to, so blobs low in the pad come out darker.
function Builder:blob(c, radius, seed, bottom, height)
    local s = unitSphere()
    local base = #self.vertices
    for _, d in ipairs(s.points) do
        local bump = love.math.noise(d[1] * 1.7 + seed, d[2] * 1.7 - seed, d[3] * 1.7 + seed * 0.5)
        local r = radius * (0.82 + 0.36 * bump)
        local p = {c[1] + d[1] * r, c[2] + d[2] * r, c[3] + d[3] * r * 0.78}
        local n = normalize({d[1], d[2], d[3] / 0.78})
        -- Shade by height within the pad and by facing: undersides and the
        -- pad's lower blobs sit in their own shadow.
        local up = clamp01((p[3] - bottom) / height)
        local ao = lerp(0.42, 1.0, up) * lerp(0.75, 1.0, clamp01(d[3] * 0.5 + 0.5))
        self:vertex(p, n, Island.LEAF, ao)
    end
    for _, f in ipairs(s.faces) do
        self:triangle(base + f[1], base + f[2], base + f[3])
    end
end

-- A cloud of leaf blobs around c: one bonsai foliage pad, wider than tall.
function Builder:pad(rng, c, radius)
    local count = rng:random(5, 8)
    local bottom, height = c[3] - radius * 0.5, radius * 1.1
    self:blob(c, radius * 0.6, rng:random() * 100, bottom, height)
    for k = 1, count do
        local a = k / count * math.pi * 2 + rng:random() * 0.6
        local d = radius * lerp(0.35, 0.72, rng:random())
        local p = {c[1] + math.cos(a) * d, c[2] + math.sin(a) * d,
                   c[3] + radius * lerp(-0.28, 0.3, rng:random())}
        self:blob(p, radius * lerp(0.38, 0.58, rng:random()), rng:random() * 100, bottom, height)
    end
end

-- A tapering tube along a list of spine points: trunks and branches.
function Builder:tube(spine, radii, kind, segments)
    local P = {}
    local rows = #spine - 1
    for i = 0, rows do
        local p = spine[i + 1]
        local prev, nxt = spine[math.max(i, 1)], spine[math.min(i + 2, #spine)]
        local T = normalize(sub(nxt, prev)) or {0, 0, 1}
        local ref = math.abs(T[3]) < 0.9 and {0, 0, 1} or {1, 0, 0}
        local U = normalize(cross(T, ref))
        local V = cross(T, U)
        P[i] = {}
        for j = 0, segments - 1 do
            local a = j / segments * math.pi * 2
            local r = radii[i + 1]
            P[i][j] = {p[1] + (U[1] * math.cos(a) + V[1] * math.sin(a)) * r,
                       p[2] + (U[2] * math.cos(a) + V[2] * math.sin(a)) * r,
                       p[3] + (U[3] * math.cos(a) + V[3] * math.sin(a)) * r}
        end
    end
    self:grid(P, rows, segments, kind, function(q, i)
        return sub(q, spine[i + 1])
    end)
end

---------------------------------------------------------------------------
-- The island itself.
---------------------------------------------------------------------------

-- The outline: a rounded square (a "superellipse"), turned and stretched a
-- little, with a slow wobble so edges aren't perfectly straight.
local function outline(R, seed)
    local rng = love.math.newRandomGenerator(math.floor(seed * 1000) + 1)
    local turn = rng:random() * math.pi
    local aspect = lerp(0.72, 0.95, rng:random())
    local pts = {}
    for j = 0, SEGMENTS - 1 do
        local a = j / SEGMENTS * math.pi * 2
        local c, s = math.cos(a), math.sin(a)
        local r = (math.abs(c) ^ 4 + math.abs(s) ^ 4) ^ (-0.25) / 1.1
        local wobble = 1 + 0.22 * (love.math.noise(c * 1.4 + seed, s * 1.4 + seed * 0.3) - 0.5)
        local x, y = c * r * R * wobble, s * r * R * aspect * wobble
        pts[j] = {x * math.cos(turn) - y * math.sin(turn), x * math.sin(turn) + y * math.cos(turn)}
    end
    return pts
end

-- Build the mesh for one floating island.
--   size     diameter in garden pixels
--   seed     shapes everything
--   feature  "tree", "shrubs" or "peak": what stands on top
-- Returns the mesh and the height of its tallest point above the rim.
function Island.build(size, seed, feature)
    local R = size / 2
    local rng = love.math.newRandomGenerator(math.floor(seed * 1000) + 7)
    local b = Builder.new()
    local edge = outline(R, seed)

    -- Things on top, decided first so the sand can be shaded under them
    -- and heaped up around the trunk.
    local pads = {}       -- {x, y, z, radius}
    local trunkBase = nil
    if feature == "tree" then
        local a, d = rng:random() * math.pi * 2, R * 0.3 * rng:random()
        trunkBase = {math.cos(a) * d, math.sin(a) * d}
    end

    -- Sand on top: gentle dunes, a mound where the tree roots, flat at the
    -- rim so it meets the side cleanly.
    local function topZ(x, y, t)
        local dunes = (love.math.noise(x / R * 1.6 + seed, y / R * 1.6 - seed) - 0.5) * R * 0.1
        local mound = 0
        if trunkBase then
            local dd = (x - trunkBase[1]) ^ 2 + (y - trunkBase[2]) ^ 2
            mound = R * 0.09 * math.exp(-dd / (R * R * 0.12))
        end
        return (dunes + mound) * (1 - t ^ 3)
    end

    -- Trunk and branches.
    local topHeight = 0
    if feature == "tree" then
        local H = size * lerp(0.65, 0.88, rng:random())
        local r0 = size * lerp(0.04, 0.055, rng:random())
        local leanA = rng:random() * math.pi * 2
        local lean = lerp(0.12, 0.3, rng:random())
        local sway = lerp(0.08, 0.16, rng:random())
        local phase = rng:random() * math.pi * 2
        local bx, by = trunkBase[1], trunkBase[2]
        local bz = topZ(bx, by, 0)
        local spine, radii = {}, {}
        local function trunkAt(s)
            local along = lean * H * s ^ 1.3
            local side = sway * H * math.sin(s * math.pi * 1.6 + phase) * (1 - 0.3 * s)
            return {bx + math.cos(leanA) * along - math.sin(leanA) * side,
                    by + math.sin(leanA) * along + math.cos(leanA) * side,
                    bz - 2 + s * H}
        end
        local function trunkRadius(s)
            local flare = 1 + 0.45 * math.max(0, 0.15 - s) / 0.15  -- roots spread at the base
            return r0 * (1 - 0.68 * s) * flare
        end
        for k = 0, 10 do
            local s = k / 10
            spine[#spine + 1] = trunkAt(s)
            radii[#radii + 1] = trunkRadius(s)
        end
        b:tube(spine, radii, Island.BARK, 7)

        local branches = rng:random(3, 5)
        for k = 1, branches do
            local s = lerp(0.42, 0.88, (k - 0.5) / branches)
            local start = trunkAt(s)
            local az = leanA + k * 2.4 + (rng:random() - 0.5) * 0.8
            local L = H * lerp(0.3, 0.5, rng:random()) * (1 - 0.35 * s)
            local dx, dy = math.cos(az), math.sin(az)
            local bs, br = {}, {}
            for u = 0, 4 do
                local f = u / 4
                bs[#bs + 1] = {start[1] + dx * L * f, start[2] + dy * L * f,
                               start[3] + L * (0.15 * f + 0.3 * f * f)}
                br[#br + 1] = trunkRadius(s) * 0.62 * (1 - 0.65 * f)
            end
            b:tube(bs, br, Island.BARK, 5)
            local tip = bs[#bs]
            pads[#pads + 1] = {tip[1], tip[2], tip[3] + H * 0.05, H * lerp(0.2, 0.27, rng:random())}
        end
        local top = spine[#spine]
        pads[#pads + 1] = {top[1], top[2], top[3] + H * 0.04, H * lerp(0.25, 0.32, rng:random())}
    end

    -- Shrubs: low leaf pads near the edge (also around trees).
    local shrubs = feature == "shrubs" and rng:random(2, 3) or rng:random(0, 2)
    for _ = 1, shrubs do
        local j = rng:random(0, SEGMENTS - 1)
        local t = lerp(0.45, 0.75, rng:random())
        local x, y = edge[j][1] * t, edge[j][2] * t
        local pr = R * lerp(0.13, 0.2, rng:random())
        pads[#pads + 1] = {x, y, topZ(x, y, t) + pr * 0.35, pr}
    end
    for _, p in ipairs(pads) do
        b:pad(rng, {p[1], p[2], p[3]}, p[4])
        topHeight = math.max(topHeight, p[3] + p[4] * 0.8)
    end

    -- Shading on the sand: darker under each pad and right around the trunk.
    local function sandAO(p)
        local ao = 1
        for _, pad in ipairs(pads) do
            local d = math.sqrt((p[1] - pad[1]) ^ 2 + (p[2] - pad[2]) ^ 2)
            local reach = pad[4] * 1.3
            -- Higher pads cast a softer, fainter patch.
            local strength = 0.4 * clamp01(1.2 - (pad[3] - p[3]) / (size * 0.9))
            ao = ao * (1 - strength * (1 - smoothstep(0, reach, d)))
        end
        if trunkBase then
            local d = math.sqrt((p[1] - trunkBase[1]) ^ 2 + (p[2] - trunkBase[2]) ^ 2)
            ao = ao * lerp(0.8, 1, smoothstep(0, R * 0.15, d))
        end
        return ao
    end

    -- A jagged peak of stone standing on the sand.
    if feature == "peak" then
        local px, py = (rng:random() - 0.5) * R * 0.5, (rng:random() - 0.5) * R * 0.5
        local hp = size * lerp(0.35, 0.5, rng:random())
        local rp = R * lerp(0.22, 0.3, rng:random())
        local P, rows, cols = {}, 8, 12
        local pz = topZ(px, py, 0) - 2
        for i = 0, rows do
            P[i] = {}
            local t = i / rows
            for j = 0, cols - 1 do
                local a = j / cols * math.pi * 2
                local jag = love.math.noise(math.cos(a) * 2 + seed, math.sin(a) * 2, t * 3 + seed)
                local r = rp * (1 - t) ^ 1.1 * (0.65 + 0.7 * jag)
                -- The tip leans a little, like a weathered spire.
                P[i][j] = {px + math.cos(a) * r + t * t * rp * 0.4, py + math.sin(a) * r,
                           pz + hp * t * (0.85 + 0.3 * jag)}
            end
        end
        b:grid(P, rows, cols, Island.ROCK, function(q) return {q[1] - px, q[2] - py, rp * 0.5} end,
               function(_, i) return lerp(0.7, 1, i / rows) end)
        topHeight = math.max(topHeight, hp * 1.1)
    end

    -- Sand top: rings from the centre out to the rim.
    local K = 8
    local P = {}
    for i = 0, K do
        P[i] = {}
        local t = i / K
        for j = 0, SEGMENTS - 1 do
            local x, y = edge[j][1] * t, edge[j][2] * t
            P[i][j] = {x, y, topZ(x, y, t)}
        end
    end
    b:grid(P, K, SEGMENTS, Island.SAND, function() return {0, 0, 1} end, sandAO)

    -- The side: a short band straight down from the rim.
    local rim = R * 0.13
    P = {}
    for i = 0, 2 do
        P[i] = {}
        local out = ({1.0, 1.015, 0.99})[i + 1]
        for j = 0, SEGMENTS - 1 do
            P[i][j] = {edge[j][1] * out, edge[j][2] * out, -rim * i / 2}
        end
    end
    b:grid(P, 2, SEGMENTS, Island.ROCK, function(q) return {q[1], q[2], 0} end,
           function(_, i) return lerp(0.95, 0.8, i / 2) end)

    -- The underside: from the rim inward and down to hanging points. Ridged
    -- noise around the outline (1 - |2n - 1| peaks sharply) picks where the
    -- rock drips furthest down, giving stalactite-like teeth.
    local U = 12
    local depth = R * lerp(0.62, 0.8, rng:random())
    P = {}
    for i = 0, U do
        P[i] = {}
        local t = 1 - i / U  -- 1 at the rim, 0 under the centre
        for j = 0, SEGMENTS - 1 do
            local a = j / SEGMENTS * math.pi * 2
            local n = love.math.noise(math.cos(a) * 2.2 + seed * 3, math.sin(a) * 2.2, t * 2.5 + seed)
            local ridge = 1 - math.abs(2 * n - 1)
            local drip = ridge ^ 3
            local shrink = 1 - 0.1 * love.math.noise(math.cos(a) * 5 + seed, math.sin(a) * 5, t * 6)
            local z = -rim - depth * (1 - t * t) ^ 0.75 * (0.4 + 1.1 * drip)
            P[i][j] = {edge[j][1] * t * shrink, edge[j][2] * t * shrink, z}
        end
    end
    b:grid(P, U, SEGMENTS, Island.ROCK,
           function(q) return {q[1], q[2], -R * 0.4} end,
           function(_, i) return lerp(0.8, 0.55, i / U) end)

    return b:mesh(), topHeight
end

return Island
