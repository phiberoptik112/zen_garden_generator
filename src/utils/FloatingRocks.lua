-- Floating islands: slabs of sand with a craggy rock underside, often with a
-- bonsai on top, hovering above the garden.
--
-- The sand and ground rocks are a height map, which can only describe a
-- surface with nothing underneath. An island has an underside (and a tree has
-- branches), so each one is a real 3D mesh instead, built in Island.lua and
-- drawn with shaders/float.vert and float.frag.
--
-- For their shadows, the islands are also drawn from straight above into the
-- "float map" (shaders/floatmap.frag), which records each spot's lowest and
-- highest point. The sand shader reads it to see whether a sun ray is blocked.
--
-- In the model they're still "floating rocks": each has x, y, z (z = height
-- of the island's rim above the sand), size (diameter), seed and feature.
local AmbientController = require('src/controllers/AmbientController')
local Island = require('src/utils/Island')

local FloatingRocks = {}
FloatingRocks.__index = FloatingRocks

FloatingRocks.FLOAT_SCALE = 400  -- float map value 1.0 = 400 px above the sand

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

local function meshKey(rock)
    return string.format("%.1f:%.4f:%s", rock.size, rock.seed, rock.feature or "none")
end

function FloatingRocks:meshFor(rock)
    local key = meshKey(rock)
    if not self.meshes[key] then
        self.meshes[key] = (Island.build(rock.size, rock.seed, rock.feature))
    end
    return self.meshes[key]
end

-- Forget meshes of rocks that are gone, so the cache doesn't grow forever.
function FloatingRocks:prune(rocks)
    local keep = {}
    for _, rock in ipairs(rocks) do
        keep[meshKey(rock)] = true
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
-- `light`: sun, sunColor, ambient, shadowTint, material, sandColor, bark,
-- leaf, tint.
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
    send(shader, "shadowTint", light.shadowTint)
    send(shader, "rockColor", light.material.color)
    send(shader, "rockSpecular", light.material.specular)
    send(shader, "rockRoughness", light.material.roughness)
    send(shader, "sandColor", light.sandColor)
    send(shader, "barkColor", light.bark)
    send(shader, "leafColor", light.leaf)
    local v = iso and 1 / math.sqrt(3) or 0
    send(shader, "viewDir", iso and {v, v, v} or {0, 0, 1})
    local t = light.tint
    love.graphics.setColor(t[1], t[2], t[3], alphaOf(model))
    for _, rock in ipairs(model.floatingRocks) do
        send(shader, "rockOrigin", {rock.x, rock.y, AmbientController.floatHeight(rock, model.ambient)})
        send(shader, "seed", rock.seed % 97)
        send(shader, "islandRadius", rock.size / 2)
        love.graphics.draw(self:meshFor(rock))
    end
    love.graphics.pop()
end

return FloatingRocks
