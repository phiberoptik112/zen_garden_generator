-- The 3D view of the garden, seen by a camera standing off one corner.
--
-- The garden is first drawn top-down into an image (sand, shading, shadows,
-- rocks). Here that image is wrapped over a grid mesh, and shaders/iso.vert
-- lifts each grid point by the height map, so rocks stand up, and then
-- projects it through this camera. Because lighting was already worked out
-- top-down, it carries over unchanged.
--
-- The camera stands `azimuth` degrees around the garden (0 = off the +x
-- side, 90 = off the +y side, the bottom edge of the top-down view, 45 = the
-- (+x, +y) corner) and `elevation` degrees above the horizon, looking at
-- the garden's centre. True isometric is azimuth 45, elevation about 35.
-- The default is low and straight on, like a person standing at the
-- garden's front edge looking across it. `distance` (in garden diagonals)
-- sets the perspective: nearer means things in front look bigger than
-- things behind; nil means none at all (orthographic).
--
-- The projection is one 4x4 matrix (see buildMatrix). Lua uses the same
-- maths, in project and toGarden, to place the rake and overlays and to turn
-- clicks back into garden points.
local IsoView = {}
IsoView.__index = IsoView

IsoView.ELEVATION = 20           -- default camera angle above the horizon, degrees
IsoView.MIN_ELEVATION, IsoView.MAX_ELEVATION = 6, 60
IsoView.AZIMUTH = 90             -- default direction the camera stands in, degrees
local DISTANCE = 0.7             -- camera distance, in garden diagonals
local FILL = 1.45                -- zoom past fitting the whole board
local HEADROOM = 300             -- height above the sand kept on screen, px
local BOTTOM_GAP = 0.05          -- space below the board, as a fraction of the screen

local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end

-- width, height: garden size in pixels. step: grid spacing in pixels; smaller
-- gives crisper rock edges at the cost of more triangles.
function IsoView:new(width, height, step)
    local iso = setmetatable({}, IsoView)
    iso.width, iso.height = width, height
    iso.heightScale = 1.0
    iso.slabDepth = 14  -- thickness of the sand bed's visible front edges
    iso.elevation = IsoView.ELEVATION
    iso.azimuth = IsoView.AZIMUTH
    iso.distance = DISTANCE
    iso.fill = FILL  -- > 1 zooms in past the board's sides, cropping its front corners
    iso.unitScale = 1   -- screen pixels per garden pixel, at the garden's centre
    iso.area = {0, 0, width, height, 0}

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
    local map = {}
    local function index(i, j) return j * cols + i + 1 end
    for j = 0, rows - 2 do
        for i = 0, cols - 2 do
            local a, b, c, d = index(i, j), index(i + 1, j), index(i, j + 1), index(i + 1, j + 1)
            map[#map + 1] = a; map[#map + 1] = b; map[#map + 1] = c
            map[#map + 1] = b; map[#map + 1] = d; map[#map + 1] = c
        end
    end
    iso.mesh = love.graphics.newMesh(vertices, "triangles", "static")
    iso.mesh:setVertexMap(map)
    iso:aim()
    return iso
end

-- Place the camera, looking at the garden's centre. `right` and `up` are
-- the screen's directions in the garden, and `forward` the way the camera
-- looks; all three are at right angles.
function IsoView:aim()
    local w, h = self.width, self.height
    local e, a = math.rad(self.elevation), math.rad(self.azimuth)
    local c, s = math.cos(e), math.sin(e)
    local ca, sa = math.cos(a), math.sin(a)
    local back = {c * ca, c * sa, s}  -- from the centre toward the camera
    self.D = (self.distance or 4) * math.sqrt(w * w + h * h)
    self.eye = {w / 2 + back[1] * self.D, h / 2 + back[2] * self.D, back[3] * self.D}
    self.forward = {-back[1], -back[2], -back[3]}
    self.right = {sa, -ca, 0}
    self.up = {-s * ca, -s * sa, c}
end

-- A garden point in camera terms, before scaling to the screen: X, Y are
-- across and up the view (in garden pixels at the centre's distance), and
-- depth is the distance in front of the camera.
function IsoView:view(x, y, z)
    local v = {x - self.eye[1], y - self.eye[2], z - self.eye[3]}
    local xv, yv, depth = dot(v, self.right), dot(v, self.up), dot(v, self.forward)
    if self.distance then
        return xv / depth * self.D, yv / depth * self.D, depth
    end
    return xv, yv, depth
end

-- Fit the view into a screen rectangle: the whole board, its front edges and
-- HEADROOM px of height above it (for floating islands and trees) must show.
function IsoView:layout(areaX, areaY, areaW, areaH, margin)
    self.area = {areaX, areaY, areaW, areaH, margin}
    self:aim()
    local w, h = self.width, self.height
    local minX, maxX, minY, maxY = math.huge, -math.huge, math.huge, -math.huge
    local near, far = math.huge, -math.huge
    for _, z in ipairs({-self.slabDepth, HEADROOM}) do
        for _, corner in ipairs({{0, 0}, {w, 0}, {0, h}, {w, h}}) do
            local X, Y, depth = self:view(corner[1], corner[2], z)
            minX, maxX = math.min(minX, X), math.max(maxX, X)
            minY, maxY = math.min(minY, Y), math.max(maxY, Y)
            near, far = math.min(near, depth), math.max(far, depth)
        end
    end
    local kw = (areaW - 2 * margin) / (maxX - minX)
    local kh = (areaH - 2 * margin) / (maxY - minY)
    local k = math.min(kw * (self.fill or 1), kh)
    self.k = k
    self.cx = areaX + areaW / 2 - k * (minX + maxX) / 2
    if kw * (self.fill or 1) < kh then
        -- Room to spare above and below: sit the board low in the frame,
        -- leaving the top for the scenery, as a photo of it would.
        self.cy = areaY + areaH - margin - BOTTOM_GAP * areaH + k * minY
    else
        self.cy = areaY + areaH / 2 + k * (minY + maxY) / 2
    end
    self.unitScale = k
    -- Depth buffer range, with room for anything poking past the box.
    self.depthNear, self.depthFar = near - 300, far + 300
    -- The centre's distance and how deep the board runs, for focus blur.
    self.focusDepth = self.D
    local _, _, d1 = self:view(0, 0, 0)
    local _, _, d2 = self:view(w, h, 0)
    self.depthExtent = math.abs(d1 - d2)
    self:buildMatrix()
end

-- Raise or lower the camera, keeping it within sensible angles.
function IsoView:setElevation(degrees)
    self.elevation = math.max(IsoView.MIN_ELEVATION, math.min(IsoView.MAX_ELEVATION, degrees))
    local a = self.area
    self:layout(a[1], a[2], a[3], a[4], a[5])
end

-- Walk the camera around the garden.
function IsoView:setAzimuth(degrees)
    self.azimuth = degrees % 360
    local a = self.area
    self:layout(a[1], a[2], a[3], a[4], a[5])
end

-- Screen height of the horizon: where the flat ground would meet the sky
-- if it went on for ever. The backdrop is drawn relative to it.
function IsoView:horizonY()
    local e = math.rad(self.elevation)
    if self.distance then
        return self.cy - self.k * self.D * math.tan(e)
    end
    return -math.huge
end

-- The same projection as one matrix for the shaders. For a garden point Q,
-- c = M * (Q, 1) gives the screen position as c.xy / c.w, and the distance
-- from the camera as c.z. With perspective c.w is that distance, which is
-- what makes far things smaller; without it, c.w is 1.
function IsoView:buildMatrix()
    local function row(v, scale, add)
        return {v[1] * scale, v[2] * scale, v[3] * scale, -dot(v, self.eye) * scale + (add or 0)}
    end
    local k, cx, cy = self.k, self.cx, self.cy
    local depthRow = row(self.forward, 1)
    local rx, ry
    if self.distance then
        local D = self.D
        rx, ry = row(self.right, k * D), row(self.up, -k * D)
        for i = 1, 4 do
            rx[i] = rx[i] + cx * depthRow[i]
            ry[i] = ry[i] + cy * depthRow[i]
        end
        self.matrix = {rx, ry, depthRow, depthRow}
    else
        rx, ry = row(self.right, k, cx), row(self.up, -k, cy)
        self.matrix = {rx, ry, depthRow, {0, 0, 0, 1}}
    end
end

-- Hand the camera to a shader that projects with it (iso.vert, float.vert).
function IsoView:sendCamera(shader)
    local function send(name, ...)
        if shader:hasUniform(name) then shader:send(name, ...) end
    end
    send("cameraMatrix", "row", self.matrix)
    send("depthNear", self.depthNear)
    send("depthFar", self.depthFar)
    send("viewDir", {-self.forward[1], -self.forward[2], -self.forward[3]})
end

-- Garden point (x, y, height z) to screen pixels.
function IsoView:project(x, y, z)
    local X, Y = self:view(x, y, z or 0)
    return self.cx + self.k * X, self.cy - self.k * Y
end

-- Screen point to garden ground coordinates: follow the ray from the camera
-- through that pixel down to the sand (height 0). A click on top of a tall
-- rock lands on the ground behind it.
function IsoView:toGarden(sx, sy)
    local X, Y = (sx - self.cx) / self.k, (self.cy - sy) / self.k
    local o, d
    if self.distance then
        local a, b = X / self.D, Y / self.D
        o = self.eye
        d = {self.forward[1] + a * self.right[1] + b * self.up[1],
             self.forward[2] + a * self.right[2] + b * self.up[2],
             self.forward[3] + a * self.right[3] + b * self.up[3]}
    else
        o = {self.eye[1] + X * self.right[1] + Y * self.up[1],
             self.eye[2] + X * self.right[2] + Y * self.up[2],
             self.eye[3] + X * self.right[3] + Y * self.up[3]}
        d = self.forward
    end
    if d[3] >= 0 then return -1, -1 end  -- looking above the horizon
    local t = -o[3] / d[3]
    return o[1] + t * d[1], o[2] + t * d[2]
end

-- A polygon of garden points {x, y, z, ...} as screen coordinates.
function IsoView:projectPolygon(points)
    local out = {}
    for i = 1, #points, 3 do
        local px, py = self:project(points[i], points[i + 1], points[i + 2])
        out[#out + 1] = px; out[#out + 1] = py
    end
    return out
end

-- Draw `scene` (the top-down garden image) lifted by `heightMap`.
-- `light` holds what iso.frag needs to light rocks: sun, sunColor, ambient,
-- shadowTint, the rock material (color, specular, roughness), sandColor,
-- and tint, the time-of-day colour the whole garden is multiplied by.
function IsoView:draw(scene, heightMap, shader, sandDepth, rockHeight, light)
    local w, h, t = self.width, self.height, self.slabDepth
    love.graphics.push("all")
    love.graphics.origin()

    -- The sand bed's sides, those facing the camera. They're the sand's
    -- colour in shade, the +x and -y sides darker.
    local tint = light.tint or {1, 1, 1}
    local sand = light.sandColor
    local eye = self.eye
    local sides = {
        {eye[2] > h, 0.52, {0, h, 0, w, h, 0, w, h, -t, 0, h, -t}},
        {eye[1] > w, 0.40, {w, 0, 0, w, h, 0, w, h, -t, w, 0, -t}},
        {eye[2] < 0, 0.40, {0, 0, 0, w, 0, 0, w, 0, -t, 0, 0, -t}},
        {eye[1] < 0, 0.52, {0, 0, 0, 0, h, 0, 0, h, -t, 0, 0, -t}},
    }
    for _, side in ipairs(sides) do
        if side[1] then
            local k = side[2]
            love.graphics.setColor(k * sand[1] * tint[1], (k - 0.05) * sand[2] * tint[2],
                                   (k - 0.10) * sand[3] * tint[3])
            love.graphics.polygon("fill", self:projectPolygon(side[3]))
        end
    end

    love.graphics.setColor(tint[1], tint[2], tint[3])
    self.mesh:setTexture(scene)
    -- Test and write depth, so rocks hide what's behind them, and floating
    -- islands drawn afterwards are hidden behind ground rocks nearer the
    -- camera.
    love.graphics.setDepthMode("lequal", true)
    if shader then
        love.graphics.setShader(shader)
        self:sendCamera(shader)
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

return IsoView
