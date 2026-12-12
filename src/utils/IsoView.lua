-- Isometric view of the garden.
--
-- The garden is first drawn top-down into an image (sand, shading, shadows,
-- rocks). Here that image is wrapped over a grid mesh, and shaders/iso.vert
-- lifts each grid point by the height map so rocks stand up. Because lighting
-- was already worked out top-down, it carries over unchanged.
--
-- The projection is the classic 2:1 isometric view: the garden is turned 45
-- degrees and squashed to half height.
local IsoView = {}
IsoView.__index = IsoView

local C = math.cos(math.rad(30))  -- 0.866, horizontal factor of the 2:1 view
local S = 0.5                     -- vertical factor

-- width, height: garden size in pixels. step: grid spacing in pixels; smaller
-- gives crisper rock edges at the cost of more triangles.
function IsoView:new(width, height, step)
    local iso = setmetatable({}, IsoView)
    iso.width, iso.height = width, height
    iso.heightScale = 1.0
    iso.slabDepth = 14  -- thickness of the sand bed's visible front edges
    iso.transform = love.math.newTransform()
    iso.scale = 1

    local cols = math.floor(width / step) + 1
    local rows = math.floor(height / step) + 1
    local vertices = {}
    for j = 0, rows - 1 do
        for i = 0, cols - 1 do
            local x = math.min(i * step, width)
            local y = math.min(j * step, height)
            table.insert(vertices, {x, y, x / width, y / height, 1, 1, 1, 1})
        end
    end

    -- Draw the grid from the back corner toward the viewer. Points further
    -- from the viewer have a smaller i + j, so sorting quads by i + j means
    -- nearer geometry (like a rock's front face) is drawn over what's behind
    -- it, with no depth buffer needed.
    local quads = {}
    for j = 0, rows - 2 do
        for i = 0, cols - 2 do
            table.insert(quads, {i, j})
        end
    end
    table.sort(quads, function(a, b) return a[1] + a[2] < b[1] + b[2] end)

    local map = {}
    local function index(i, j) return j * cols + i + 1 end
    for _, q in ipairs(quads) do
        local i, j = q[1], q[2]
        local a, b, c, d = index(i, j), index(i + 1, j), index(i, j + 1), index(i + 1, j + 1)
        map[#map + 1] = a; map[#map + 1] = b; map[#map + 1] = c
        map[#map + 1] = b; map[#map + 1] = d; map[#map + 1] = c
    end

    iso.mesh = love.graphics.newMesh(vertices, "triangles", "static")
    iso.mesh:setVertexMap(map)
    return iso
end

-- Fit the view into a screen rectangle, leaving `headroom` pixels of height
-- above the garden for the tallest rocks.
function IsoView:layout(areaX, areaY, areaW, areaH, margin, headroom)
    local w, h = self.width, self.height
    local isoW = (w + h) * C
    local isoH = (w + h) * S + self.slabDepth + headroom
    local s = math.min((areaW - 2 * margin) / isoW, (areaH - 2 * margin) / isoH)
    -- The garden corner (0, h) is the leftmost point; shift so it lands at the
    -- left edge of the centred view.
    local ox = areaX + (areaW - isoW * s) / 2 + h * C * s
    local oy = areaY + (areaH - isoH * s) / 2 + headroom * s
    self.scale = s
    self.transform:setMatrix(C * s, -C * s, 0, ox,
                             S * s,  S * s, 0, oy,
                             0,      0,     1, 0,
                             0,      0,     0, 1)
end

-- Screen point to garden ground coordinates (ignores height, so a click on
-- top of a tall rock lands on the ground just behind it).
function IsoView:toGarden(sx, sy)
    return self.transform:inverseTransformPoint(sx, sy)
end

-- Draw `scene` (the top-down garden image) lifted by `heightMap`.
-- `light` holds what iso.frag needs to light rocks: sun, sunColor, ambient,
-- the rock material (color, specular, roughness), and tint, the time-of-day
-- colour the whole garden is multiplied by.
function IsoView:draw(scene, heightMap, shader, sandDepth, rockHeight, light)
    local w, h, t = self.width, self.height, self.slabDepth
    love.graphics.push("all")
    love.graphics.applyTransform(self.transform)

    -- Front edges of the sand bed. In garden units, (+1, +1) points straight
    -- down the screen, so each face is its top edge pushed by (t, t).
    -- They're the sand's colour in shade: darker on the right, away from
    -- the usual light.
    local tint = light.tint or {1, 1, 1}
    local sand = light.sandColor
    love.graphics.setColor(0.52 * sand[1] * tint[1], 0.47 * sand[2] * tint[2], 0.42 * sand[3] * tint[3])
    love.graphics.polygon("fill", 0, h, w, h, w + t, h + t, t, h + t)
    love.graphics.setColor(0.40 * sand[1] * tint[1], 0.35 * sand[2] * tint[2], 0.31 * sand[3] * tint[3])
    love.graphics.polygon("fill", w, 0, w, h, w + t, h + t, w + t, t)

    love.graphics.setColor(tint[1], tint[2], tint[3])
    self.mesh:setTexture(scene)
    -- Write depth, so floating rocks drawn afterwards are hidden behind
    -- ground rocks nearer the viewer.
    love.graphics.setDepthMode("lequal", true)
    if shader then
        love.graphics.setShader(shader)
        shader:send("depthRange", 2000)
        shader:send("heightMap", heightMap.canvas)
        shader:send("sandDepth", sandDepth)
        shader:send("rockHeight", rockHeight)
        shader:send("heightScale", self.heightScale)
        shader:send("gardenSize", {w, h})
        shader:send("sunDirection", light.sun)
        shader:send("sunColor", light.sunColor)
        shader:send("ambientStrength", light.ambient)
        shader:send("shadowTint", light.shadowTint)
        shader:send("rockColor", light.material.color)
        shader:send("rockSpecular", light.material.specular)
        shader:send("rockRoughness", light.material.roughness)
    end
    love.graphics.draw(self.mesh)
    love.graphics.pop()
end

-- Draw overlays (boundary, rock preview) in garden coordinates on the ground.
function IsoView:applyTransform()
    love.graphics.applyTransform(self.transform)
end

return IsoView
