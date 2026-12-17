local HeightMap = require('src/utils/HeightMap')

local Renderer = {}

function Renderer:new()
    local renderer = setmetatable({}, {__index = Renderer})
    
    renderer.sandShader = nil
    renderer.rockShader = nil
    renderer.sandCanvas = nil
    
    renderer.sandParams = {
        pixelSize = 1.0,
        grainIntensity = 0.3,
        colorVariation = 0.2,
        sandColor = {0.9, 0.85, 0.7},
        noiseScale = 32.0
    }
    
    renderer.rockMaterials = {
        granite = {
            color = {0.5, 0.5, 0.5},
            roughness = 0.7,
            metallic = 0.1,
            specular = 0.3,
            crackIntensity = 0.2,
            weathering = 0.1
        },
        sandstone = {
            color = {0.8, 0.7, 0.5},
            roughness = 0.8,
            metallic = 0.0,
            specular = 0.2,
            crackIntensity = 0.1,
            weathering = 0.3
        },
        marble = {
            color = {0.9, 0.9, 0.9},
            roughness = 0.2,
            metallic = 0.0,
            specular = 0.8,
            crackIntensity = 0.05,
            weathering = 0.05
        },
        slate = {
            color = {0.3, 0.3, 0.4},
            roughness = 0.5,
            metallic = 0.2,
            specular = 0.4,
            crackIntensity = 0.4,
            weathering = 0.2
        }
    }
    
    -- One sun lights everything. `sun` is a unit vector pointing toward it
    -- (x right, y down, z up); setSun fills it in from an angle and a height.
    renderer.sun = {0, 0, 1}
    renderer.lightColor = {1.0, 0.95, 0.8}
    renderer.ambientStrength = 0.35
    -- Colour of the sky light in shadows; set by the palette (Palette.lua).
    renderer.shadowTint = {1, 1, 1}
    renderer:setSun(225, 30)
    
    -- Set by the view before drawing rocks, so the rock shader can find each
    -- rock's spot in the height map.
    renderer.heightMap = nil
    renderer.gardenOrigin = {0, 0}
    -- Ground rocks' height, 0..1: ambient mode sinks and raises them.
    renderer.rockScale = 1
    -- Floating rocks seen from above (FloatingRocks.lua), for their shadows.
    renderer.floatMap = nil
    renderer.floatScale = 400
    
    return renderer
end

function Renderer:loadShaders()
    -- Fragment-only shaders: LÖVE supplies a default vertex shader.
    -- love.filesystem.read returns (contents, size); the extra parentheses keep
    -- only the contents, otherwise newShader treats the size as vertex code.
    self.sandShader = love.graphics.newShader((love.filesystem.read("shaders/sand.frag")))
    self.rockShader = love.graphics.newShader((love.filesystem.read("shaders/rock.frag")))
    self.blurShader = love.graphics.newShader((love.filesystem.read("shaders/blur.frag")))
    -- Isometric view: iso.frag lights rocks, iso.vert raises the mesh.
    self.isoShader = love.graphics.newShader((love.filesystem.read("shaders/iso.frag")),
                                             (love.filesystem.read("shaders/iso.vert")))
    -- Floating rocks: float.vert places a 3D mesh; float.frag lights it,
    -- floatmap.frag records it from above for shadows.
    local floatVert = (love.filesystem.read("shaders/float.vert"))
    self.floatShader = love.graphics.newShader((love.filesystem.read("shaders/float.frag")), floatVert)
    self.floatMapShader = love.graphics.newShader((love.filesystem.read("shaders/floatmap.frag")), floatVert)
    -- Depth of field and vignette over the finished frame.
    self.postShader = love.graphics.newShader((love.filesystem.read("shaders/post.frag")))
    -- The canyon scenery behind the garden.
    self.backdropShader = love.graphics.newShader((love.filesystem.read("shaders/backdrop.frag")))
end

-- angle: compass direction the light comes from, in degrees (0 = from the
-- right, 90 = from below, 225 = from the top left). height: degrees above the
-- horizon; low suns give long shadows.
function Renderer:setSun(angle, height)
    local az, el = math.rad(angle), math.rad(height)
    self.sun = {math.cos(el) * math.cos(az), math.cos(el) * math.sin(az), math.sin(el)}
end

-- Render the lit sand into a canvas by drawing the height map through the sand
-- shader. Drawing an image (rather than a plain rectangle) is what gives the
-- shader real texture coordinates. Without a shader, fill with flat sand colour.
function Renderer:renderSand(heightMap)
    local width, height = heightMap.width, heightMap.height
    if not self.sandCanvas or self.sandCanvas:getWidth() ~= width
       or self.sandCanvas:getHeight() ~= height then
        self.sandCanvas = love.graphics.newCanvas(width, height)
    end
    
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setCanvas(self.sandCanvas)
    love.graphics.clear(1, 1, 1, 1)
    
    if self.sandShader then
        love.graphics.setShader(self.sandShader)
        self:updateSandShaderParams(width, height)
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(heightMap.canvas)
    else
        love.graphics.setColor(self.sandParams.sandColor)
        love.graphics.rectangle("fill", 0, 0, width, height)
    end
    
    love.graphics.pop()
end

function Renderer:updateSandShaderParams(width, height)
    if not self.sandShader then return end
    
    local shader = self.sandShader
    shader:send("pixelSize", self.sandParams.pixelSize)
    shader:send("grainIntensity", self.sandParams.grainIntensity)
    shader:send("colorVariation", self.sandParams.colorVariation)
    shader:send("sandColor", self.sandParams.sandColor)
    shader:send("noiseScale", self.sandParams.noiseScale)
    shader:send("resolution", {width, height})
    shader:send("sunDirection", self.sun)
    shader:send("sunColor", self.lightColor)
    shader:send("ambientStrength", self.ambientStrength)
    shader:send("shadowTint", self.shadowTint)
    shader:send("sandDepth", HeightMap.SAND_DEPTH)
    shader:send("rockHeight", HeightMap.ROCK_HEIGHT * self.rockScale)
    if self.floatMap then
        shader:send("floatMap", self.floatMap)
        shader:send("floatScale", self.floatScale)
    end
end

function Renderer:updateRockShaderParams(material, seed)
    if not self.rockShader then return end
    
    local mat = self.rockMaterials[material] or self.rockMaterials.granite
    
    self.rockShader:send("rockColor", mat.color)
    self.rockShader:send("roughness", mat.roughness)
    self.rockShader:send("metallic", mat.metallic)
    self.rockShader:send("specular", mat.specular)
    self.rockShader:send("crackIntensity", mat.crackIntensity)
    self.rockShader:send("weathering", mat.weathering)
    -- The rock shader expects the direction light travels, i.e. away from the sun.
    self.rockShader:send("lightDirection", {-self.sun[1], -self.sun[2], -self.sun[3]})
    self.rockShader:send("lightColor", self.lightColor)
    self.rockShader:send("ambientStrength", self.ambientStrength)
    self.rockShader:send("shadowTint", self.shadowTint)
    self.rockShader:send("time", love.timer.getTime())
    self.rockShader:send("textureScale", 160.0)
    seed = seed or 0
    self.rockShader:send("seedOffset", {seed * 13.37 % 97, seed * 7.31 % 89})
    if self.heightMap then
        self.rockShader:send("heightMap", self.heightMap.canvas)
        self.rockShader:send("gardenOrigin", self.gardenOrigin)
        self.rockShader:send("gardenSize", {self.heightMap.width, self.heightMap.height})
        self.rockShader:send("rockHeight", HeightMap.ROCK_HEIGHT * self.rockScale)
    end
end

-- Outline of a rock as a flat list of x, y pairs. The seed shifts the bumps so
-- each rock gets its own silhouette.
function Renderer:rockOutline(x, y, radius, seed)
    seed = seed or 0
    local segments = 32
    local vertices = {}
    local p1, p2 = seed * 1.7, seed * 2.9
    for i = 0, segments - 1 do
        local angle = (i / segments) * math.pi * 2
        local variation = (math.sin(angle * 3 + p1) + math.cos(angle * 5 + p2)) * 0.08 + 1
        local r = radius * variation
        table.insert(vertices, x + math.cos(angle) * r)
        table.insert(vertices, y + math.sin(angle) * r)
    end
    return vertices
end

function Renderer:drawSand(x, y)
    if self.sandCanvas then
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(self.sandCanvas, x, y)
    end
end

-- alpha (default 1) fades the rock, for sinking away in ambient mode.
function Renderer:drawRock(x, y, radius, material, seed, alpha)
    material = material or "granite"
    alpha = alpha or 1
    local mat = self.rockMaterials[material] or self.rockMaterials.granite
    local vertices = self:rockOutline(x, y, radius, seed)
    
    if self.rockShader then
        love.graphics.setShader(self.rockShader)
        self:updateRockShaderParams(material, seed)
    end
    
    love.graphics.setColor(mat.color[1], mat.color[2], mat.color[3], alpha)
    love.graphics.polygon("fill", vertices)
    
    if self.rockShader then
        love.graphics.setShader()
    end
    
    self:drawRockHighlights(x, y, radius, mat, vertices, alpha)
end

function Renderer:drawRockHighlights(x, y, radius, mat, vertices, alpha)
    alpha = alpha or 1
    love.graphics.setColor(mat.color[1] * 0.7, mat.color[2] * 0.7, mat.color[3] * 0.7, alpha)
    love.graphics.setLineWidth(2)
    love.graphics.polygon("line", vertices)
    
    if mat.specular > 0.5 then
        love.graphics.setColor(1, 1, 1, mat.specular * 0.5 * alpha)
        love.graphics.circle("fill", x - radius * 0.3, y - radius * 0.3, radius * 0.2)
    end
    
    love.graphics.setColor(1, 1, 1)
end

function Renderer:generateRockTexture(size, material)
    local canvas = love.graphics.newCanvas(size, size)
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    
    local mat = self.rockMaterials[material] or self.rockMaterials.granite
    
    if self.rockShader then
        love.graphics.setShader(self.rockShader)
        self:updateRockShaderParams(material)
        love.graphics.setColor(1, 1, 1)
        love.graphics.rectangle("fill", 0, 0, size, size)
        love.graphics.setShader()
    else
        love.graphics.setColor(mat.color)
        love.graphics.rectangle("fill", 0, 0, size, size)
    end
    
    love.graphics.setCanvas()
    return canvas
end

function Renderer:setSandParameter(param, value)
    if self.sandParams[param] then
        self.sandParams[param] = value
    end
end

function Renderer:setRockMaterial(materialName, properties)
    if self.rockMaterials[materialName] then
        for key, value in pairs(properties) do
            if self.rockMaterials[materialName][key] then
                self.rockMaterials[materialName][key] = value
            end
        end
    end
end

function Renderer:setLighting(color, ambient)
    self.lightColor = color or self.lightColor
    self.ambientStrength = ambient or self.ambientStrength
end

return Renderer