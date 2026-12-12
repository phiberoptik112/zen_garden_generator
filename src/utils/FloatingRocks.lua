-- Floating rocks: lumpy 3D boulders hovering above the garden.
--
-- The sand and ground rocks are a height map, which can only describe a
-- surface with nothing underneath. A floating rock has an underside, so each
-- one is a real 3D mesh instead: a ball of vertices pushed in and out by
-- noise, with a normal at each vertex for lighting (shaders/float.vert and
-- float.frag).
--
-- For their shadows, the rocks are also drawn from straight above into the
-- "float map" (shaders/floatmap.frag), which records each spot's rock bottom
-- and top. The sand shader reads it to see whether a sun ray is blocked.
local AmbientController = require('src/controllers/AmbientController')

local FloatingRocks = {}
FloatingRocks.__index = FloatingRocks

FloatingRocks.FLOAT_SCALE = 400  -- float map value 1.0 = 400 px above the sand

local FORMAT = {
    {"VertexPosition", "float", 3},
    {"VertexNormal", "float", 3},
}
local LAT, LON = 14, 28  -- rings and segments of the ball

-- Send a uniform only if the shader uses it (LÖVE refuses unknown names, and
-- the GPU compiler drops uniforms a shader never reads).
local function send(shader, name, value)
    if shader:hasUniform(name) then
        shader:send(name, value)
    end
end

function FloatingRocks:new(width, height)
    local fr = setmetatable({}, FloatingRocks)
    local format = love.graphics.getCanvasFormats().rgba16f and "rgba16f" or "rgba8"
    fr.map = love.graphics.newCanvas(width, height, {format = format})
    fr.width, fr.height = width, height
    fr.meshes = {}  -- cache, keyed by size and seed
    fr:clearMap()
    return fr
end

-- A boulder of diameter `size`. The seed picks where the noise bulges, so
-- each rock has its own shape.
function FloatingRocks.buildMesh(size, seed)
    local R = size / 2
    local P = {}
    for i = 0, LAT do
        P[i] = {}
        local lat = -math.pi / 2 + math.pi * i / LAT
        for j = 0, LON do
            local lon = 2 * math.pi * (j % LON) / LON
            local dx = math.cos(lat) * math.cos(lon)
            local dy = math.cos(lat) * math.sin(lon)
            local dz = math.sin(lat)
            local n1 = love.math.noise(dx * 1.1 + seed, dy * 1.1 + seed * 0.7, dz * 1.1)
            local n2 = love.math.noise(dx * 2.7 - seed, dy * 2.7, dz * 2.7 + seed * 0.3)
            local r = R * (0.8 + 0.32 * n1 + 0.1 * n2)
            P[i][j] = {dx * r, dy * r, dz * r * 0.85}  -- a little squat
        end
    end

    local function sub(a, b) return {a[1] - b[1], a[2] - b[2], a[3] - b[3]} end
    local function normalize(v)
        local l = math.sqrt(v[1]^2 + v[2]^2 + v[3]^2)
        if l < 1e-9 then return {0, 0, 1} end
        return {v[1] / l, v[2] / l, v[3] / l}
    end

    local vertices = {}
    for i = 0, LAT do
        for j = 0, LON do
            local p = P[i][j]
            local n
            if i == 0 or i == LAT then
                n = {0, 0, i == 0 and -1 or 1}  -- the poles
            else
                -- Normal from the neighbours: cross the direction along the
                -- ring with the direction toward the next ring.
                local jl, jr = (j - 1) % LON, (j + 1) % LON
                local along = sub(P[i][jr], P[i][jl])
                local across = sub(P[i + 1][j], P[i - 1][j])
                n = normalize({along[2] * across[3] - along[3] * across[2],
                               along[3] * across[1] - along[1] * across[3],
                               along[1] * across[2] - along[2] * across[1]})
                if n[1] * p[1] + n[2] * p[2] + n[3] * p[3] < 0 then
                    n = {-n[1], -n[2], -n[3]}  -- make it point outward
                end
            end
            vertices[#vertices + 1] = {p[1], p[2], p[3], n[1], n[2], n[3]}
        end
    end

    local map = {}
    local function index(i, j) return i * (LON + 1) + j + 1 end
    for i = 0, LAT - 1 do
        for j = 0, LON - 1 do
            local a, b, c, d = index(i, j), index(i, j + 1), index(i + 1, j), index(i + 1, j + 1)
            map[#map + 1] = a; map[#map + 1] = b; map[#map + 1] = c
            map[#map + 1] = b; map[#map + 1] = d; map[#map + 1] = c
        end
    end

    local mesh = love.graphics.newMesh(FORMAT, vertices, "triangles", "static")
    mesh:setVertexMap(map)
    return mesh
end

function FloatingRocks:meshFor(rock)
    local key = string.format("%.1f:%.4f", rock.size, rock.seed)
    if not self.meshes[key] then
        self.meshes[key] = FloatingRocks.buildMesh(rock.size, rock.seed)
    end
    return self.meshes[key]
end

-- Forget meshes of rocks that are gone, so the cache doesn't grow forever.
function FloatingRocks:prune(rocks)
    local keep = {}
    for _, rock in ipairs(rocks) do
        keep[string.format("%.1f:%.4f", rock.size, rock.seed)] = true
    end
    for key in pairs(self.meshes) do
        if not keep[key] then self.meshes[key] = nil end
    end
end

function FloatingRocks:clearMap()
    love.graphics.push("all")
    love.graphics.setCanvas(self.map)
    love.graphics.clear(1, 0, 0, 0)  -- bottom "very high", top 0, no coverage
    love.graphics.pop()
end

-- A short string that changes when the shadows would: rock heights, fade.
function FloatingRocks.signature(model)
    if not model.renderSettings.showFloating then return "off" end
    local a = model.ambient
    local parts = {a and a.active and string.format("%.3f", a.floatAlpha) or "1"}
    for _, rock in ipairs(model.floatingRocks) do
        parts[#parts + 1] = string.format("%.1f,%.1f,%.2f", rock.x, rock.y,
                                          AmbientController.floatHeight(rock, a))
    end
    return table.concat(parts, "|")
end

local function alphaOf(model)
    local a = model.ambient
    return (a and a.active) and a.floatAlpha or 1
end

-- Redraw the float map. `shader` is the floatmap shader (paired with float.vert).
function FloatingRocks:buildMap(model, shader)
    self:clearMap()
    if not shader or not model.renderSettings.showFloating or #model.floatingRocks == 0 then
        return
    end
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setCanvas(self.map)
    love.graphics.setShader(shader)
    send(shader, "isoMode", 0)
    send(shader, "depthRange", 2000)
    send(shader, "floatScale", FloatingRocks.FLOAT_SCALE)
    love.graphics.setColor(1, 1, 1, alphaOf(model))
    -- Pass 1: keep the lowest height at each pixel (red) = rock bottoms.
    -- Pass 2: keep the highest (green) and coverage (blue) = rock tops.
    -- "darken" and "lighten" keep the smaller or larger of old and new.
    for pass = 1, 2 do
        if pass == 1 then
            love.graphics.setBlendMode("darken", "premultiplied")
            love.graphics.setColorMask(true, false, false, false)
        else
            love.graphics.setBlendMode("lighten", "premultiplied")
            love.graphics.setColorMask(false, true, true, false)
        end
        for _, rock in ipairs(model.floatingRocks) do
            send(shader, "rockOrigin", {rock.x, rock.y, AmbientController.floatHeight(rock, model.ambient)})
            love.graphics.draw(self:meshFor(rock))
        end
    end
    love.graphics.pop()
end

-- Draw the rocks. In the iso view pass the IsoView (its transform places
-- them); top-down, pass nil and the garden's screen position.
-- `light`: sun, sunColor, ambient, material, sandColor, tint.
function FloatingRocks:draw(model, shader, iso, gardenX, gardenY, light)
    if not shader or not model.renderSettings.showFloating or #model.floatingRocks == 0 then
        return
    end
    love.graphics.push("all")
    if iso then
        iso:applyTransform()
    else
        love.graphics.translate(gardenX, gardenY)
    end
    love.graphics.setDepthMode("lequal", true)
    love.graphics.setShader(shader)
    send(shader, "isoMode", iso and 1 or 0)
    send(shader, "depthRange", 2000)
    send(shader, "sunDirection", light.sun)
    send(shader, "sunColor", light.sunColor)
    send(shader, "ambientStrength", light.ambient)
    send(shader, "rockColor", light.material.color)
    send(shader, "rockSpecular", light.material.specular)
    send(shader, "rockRoughness", light.material.roughness)
    send(shader, "sandColor", light.sandColor)
    local v = iso and 1 / math.sqrt(3) or 0
    send(shader, "viewDir", iso and {v, v, v} or {0, 0, 1})
    local t = light.tint
    love.graphics.setColor(t[1], t[2], t[3], alphaOf(model))
    for _, rock in ipairs(model.floatingRocks) do
        send(shader, "rockOrigin", {rock.x, rock.y, AmbientController.floatHeight(rock, model.ambient)})
        send(shader, "seed", rock.seed % 97)
        love.graphics.draw(self:meshFor(rock))
    end
    love.graphics.pop()
end

return FloatingRocks
