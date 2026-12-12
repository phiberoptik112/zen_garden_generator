local GardenView = {}
GardenView.__index = GardenView
local UI = require('src/utils/UI')
local Renderer = require('src/utils/Renderer')
local HeightMap = require('src/utils/HeightMap')
local IsoView = require('src/utils/IsoView')
local FloatingRocks = require('src/utils/FloatingRocks')
local DayCycle = require('src/utils/DayCycle')
local Palette = require('src/utils/Palette')
local Backdrop = require('src/utils/Backdrop')

local SIDEBAR_WIDTH = 230
local MARGIN = 10
local GARDEN_WIDTH, GARDEN_HEIGHT = 800, 600

function GardenView:new()
    local view = setmetatable({}, GardenView)
    
    -- Ambient first: controls start hidden; Tab shows them.
    view.showUI = false
    -- Isometric by default; V switches to straight top-down.
    view.isometric = true
    view.iso = IsoView:new(GARDEN_WIDTH, GARDEN_HEIGHT, 4)
    view.backdrop = Backdrop:new()
    -- The finished top-down garden (lit sand + rocks), wrapped over the iso mesh.
    -- Mipmaps and anisotropic filtering keep fine grooves from shimmering when
    -- the iso view squashes this image to half height.
    view.sceneCanvas = love.graphics.newCanvas(GARDEN_WIDTH, GARDEN_HEIGHT, {mipmaps = "auto"})
    view.sceneCanvas:setFilter("linear", "linear", 8)
    view.sceneCanvas:setMipmapFilter("linear")
    view:layoutGarden()
    
    -- Signatures the height map and lit sand were last built from (see
    -- groundSignature and lightSignature); they're rebuilt only on a change.
    view.groundKey, view.lightKey = nil, nil
    
    view.renderer = Renderer:new()
    Palette.apply(view.renderer, "reference")
    
    local success, error = pcall(function()
        view.renderer:loadShaders()
    end)
    
    if not success then
        print("Warning: Could not load shaders - " .. (error or "unknown error"))
    end
    
    view.heightMap = HeightMap:new(GARDEN_WIDTH, GARDEN_HEIGHT)
    view.renderer.heightMap = view.heightMap
    view.floats = FloatingRocks:new(GARDEN_WIDTH, GARDEN_HEIGHT)
    view.renderer.floatMap = view.floats.map
    view.renderer.floatScale = FloatingRocks.FLOAT_SCALE
    
    -- Backdrop gradient; its colours follow the time of day.
    view.sky = love.graphics.newMesh(4, "fan", "dynamic")
    -- When the mouse or keyboard was last used; hints fade after a while.
    view.lastInput = love.timer.getTime()
    
    return view
end

-- Called on any mouse or key input: bring the hint and cursor back.
function GardenView:noteInput()
    self.lastInput = love.timer.getTime()
    love.mouse.setVisible(true)
end

-- Light for this frame. In ambient mode it comes from the day cycle; once
-- ambient mode stops, the last light stays (the sun sliders still work).
function GardenView:lighting(model)
    local renderer = self.renderer
    local a = model.ambient
    local materialId = model.renderSettings.selectedRockMaterial
    return {
        sun = renderer.sun,
        sunColor = renderer.lightColor,
        ambient = renderer.ambientStrength,
        material = renderer.rockMaterials[materialId] or renderer.rockMaterials.granite,
        sandColor = renderer.sandParams.sandColor,
        shadowTint = renderer.shadowTint,
        bark = renderer.palette.bark,
        leaf = renderer.palette.leaf,
        tint = (a and a.light) and a.light.tint or {1, 1, 1},
    }
end

-- The backdrop. A palette with its own backdrop (the dark reference look)
-- uses it, dimmed by the time of day; otherwise the day cycle's sky colours.
function GardenView:drawSky(model)
    local a = model.ambient
    local top = (a and a.light) and a.light.skyTop or {0.05, 0.05, 0.06}
    local bottom = (a and a.light) and a.light.skyBottom or {0.12, 0.12, 0.13}
    local backdrop = self.renderer.palette.backdrop
    if backdrop then
        local t = (a and a.light) and a.light.tint or {1, 1, 1}
        top = {backdrop[1][1] * t[1], backdrop[1][2] * t[2], backdrop[1][3] * t[3]}
        bottom = {backdrop[2][1] * t[1], backdrop[2][2] * t[2], backdrop[2][3] * t[3]}
    end
    local w, h = love.graphics.getDimensions()
    self.sky:setVertices({
        {0, 0, 0, 0, top[1], top[2], top[3], 1},
        {w, 0, 0, 0, top[1], top[2], top[3], 1},
        {w, h, 0, 0, bottom[1], bottom[2], bottom[3], 1},
        {0, h, 0, 0, bottom[1], bottom[2], bottom[3], 1},
    })
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.sky)
end

-- The rake, while ambient mode is raking or smoothing. It's laid out in
-- garden coordinates and each point projected to the screen: a bar across the direction of travel with tines down to the
-- sand, and a long handle reaching forward and up toward the (unseen)
-- gardener pulling it. Lifted, it floats a little above the sand. Its shadow
-- is the same lines flattened onto the sand, pushed away from the sun.
function GardenView:drawRake(model)
    local a = model.ambient
    local head = a and a.active and a.head
    if not head then return end
    love.graphics.push("all")
    love.graphics.origin()
    local iso = self.isometric and self.iso
    local gx, gy = self.gardenX, self.gardenY
    local scale = iso and iso.unitScale or 1  -- line widths, screen px per garden px
    local sun = self.renderer.sun
    local sx, sy = sun[1] / math.max(sun[3], 0.2), sun[2] / math.max(sun[3], 0.2)
    -- Garden point at height z to the screen; shadow = true drops it onto
    -- the sand along the sun's rays first.
    local function at(x, y, z, shadow)
        if shadow then
            x, y, z = x - sx * z, y - sy * z, 0
        end
        if iso then return iso:project(x, y, z) end
        return gx + x, gy + y
    end

    -- Stay on the board at the ends of a pass.
    local x = math.max(4, math.min(model.width - 4, head.x))
    local y = math.max(4, math.min(model.height - 4, head.y))
    local lift = head.lifted and 10 or 0
    local px, py = -head.dy, head.dx  -- across the direction of travel
    local half = head.width / 2 + 3
    local barZ = lift + 6
    local ax, ay = x + px * half, y + py * half
    local bx, by = x - px * half, y - py * half
    local hx, hy = x + head.dx * 110, y + head.dy * 110
    local lines = {}  -- {x1, y1, z1, x2, y2, z2, width, wood shade}
    table.insert(lines, {x, y, barZ, hx, hy, barZ + 95, 3.5, 0.55})
    if head.flat then
        -- Smoothing with the flat back of the rake: a broad board.
        table.insert(lines, {ax, ay, lift + 2, bx, by, lift + 2, 6, 0.42})
    else
        table.insert(lines, {ax, ay, barZ, bx, by, barZ, 5, 0.42})
        local tines = math.max(2, math.floor(head.width / 5))
        for k = 0, tines do
            local f = k / tines
            local tx, ty = ax + (bx - ax) * f, ay + (by - ay) * f
            table.insert(lines, {tx, ty, barZ, tx, ty, lift, 2, 0.36})
        end
    end

    local t = a.light and a.light.tint or {1, 1, 1}
    -- The shadow fades with the light, and as the sun gets low (when it
    -- would stretch right across the garden).
    local strength = math.min(1, (a.light and a.light.lightColor[1] or 1) * 1.2)
                   * math.max(0, math.min(1, (sun[3] - 0.2) / 0.25))
    -- Shadows only fall on the sand: a stencil of the garden's outline masks
    -- out anything that would land past its edge.
    local W, H = model.width, model.height
    love.graphics.stencil(function()
        local pts = {}
        for _, c in ipairs({{0, 0}, {W, 0}, {W, H}, {0, H}}) do
            local px, py = at(c[1], c[2], 0)
            pts[#pts + 1] = px; pts[#pts + 1] = py
        end
        love.graphics.polygon("fill", pts)
    end, "replace", 1)
    for pass = 1, 2 do
        local shadow = pass == 1
        if shadow then
            love.graphics.setStencilTest("equal", 1)
        else
            love.graphics.setStencilTest()
        end
        for _, l in ipairs(lines) do
            if shadow then
                love.graphics.setColor(0.1, 0.08, 0.05, 0.28 * strength)
            else
                love.graphics.setColor(l[8] * t[1], l[8] * 0.76 * t[2], l[8] * 0.47 * t[3])
            end
            love.graphics.setLineWidth(l[7] * scale)
            local x1, y1 = at(l[1], l[2], l[3], shadow)
            local x2, y2 = at(l[4], l[5], l[6], shadow)
            love.graphics.line(x1, y1, x2, y2)
        end
    end
    love.graphics.pop()
end

function GardenView:draw(model)
    self:updateRenderer(model)
    local renderer = self.renderer
    local post = renderer.postShader
    local dof = self.isometric and model.renderSettings.depthOfField
    if post and (dof or renderer.palette.vignette > 0) then
        -- Draw the world into an offscreen frame with its own depth buffer,
        -- then to the screen through the post shader (depth of field and
        -- vignette). The depth buffer is "readable" so the shader can see it.
        self:prepareFrame()
        love.graphics.push("all")
        love.graphics.setCanvas({self.frame, depthstencil = self.frameDepth})
        love.graphics.clear(0, 0, 0, 1, 0, 1)
        self:drawWorld(model)
        love.graphics.pop()
        self:drawFrame(post, dof)
    else
        self:drawWorld(model)
    end
    if self.showUI then
        self:drawUI(model)
    else
        self:drawHint(model)
    end
end

-- The offscreen frame and depth buffer, remade when the window size changes.
function GardenView:prepareFrame()
    local w, h = love.graphics.getDimensions()
    if self.frame and self.frame:getWidth() == w and self.frame:getHeight() == h then
        return
    end
    self.frame = love.graphics.newCanvas(w, h)
    self.frameDepth = love.graphics.newCanvas(w, h, {format = "depth24stencil8", readable = true})
end

-- Focus settings for the depth of field, as fractions of how deep the board
-- runs away from the camera. Focus sits in front of the garden's centre,
-- where floating islands are; the sharp band is 2 * FOCUS_RANGE deep.
local FOCUS_SHIFT, FOCUS_RANGE, BLUR_RANGE, MAX_BLUR = 0.2, 0.2, 0.35, 6

function GardenView:drawFrame(shader, dof)
    local pw, ph = self.frame:getPixelDimensions()
    love.graphics.push("all")
    love.graphics.setShader(shader)
    shader:send("depthMap", self.frameDepth)
    shader:send("texel", {1 / pw, 1 / ph})
    local iso, extent = self.iso, self.iso.depthExtent
    shader:send("depthNear", iso.depthNear)
    shader:send("depthFar", iso.depthFar)
    shader:send("focus", iso.focusDepth - FOCUS_SHIFT * extent)
    shader:send("focusRange", FOCUS_RANGE * extent)
    shader:send("blurRange", BLUR_RANGE * extent)
    -- The radius is in real pixels, so double it on high-DPI screens.
    shader:send("maxRadius", dof and MAX_BLUR * self.frame:getDPIScale() * iso.unitScale or 0)
    shader:send("vignette", self.renderer.palette.vignette)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.frame, 0, 0)
    love.graphics.pop()
end

-- Everything but the controls: backdrop, garden, floating islands, rake.
function GardenView:drawWorld(model)
    local renderer = self.renderer
    local light = self:lighting(model)
    local scenery = renderer.palette.scenery
    if self.isometric and model.renderSettings.scenery and scenery and renderer.backdropShader then
        local seed = model.generator and model.generator.seed or 0
        if self.backdrop.seed ~= seed then
            self.backdrop:generate(seed)
        end
        local a = model.ambient
        self.backdrop:draw(self.iso, renderer.backdropShader, scenery, light, a and a.light)
    else
        self:drawSky(model)
    end
    if self.isometric then
        self.iso:draw(self.sceneCanvas, self.heightMap, renderer.isoShader,
                      HeightMap.SAND_DEPTH, HeightMap.ROCK_HEIGHT * renderer.rockScale, light)
        self.floats:draw(model, renderer.floatShader, self.iso, nil, nil, light)
    else
        self:drawTopDown(model)
        -- Time-of-day tint: multiply the garden by it.
        love.graphics.push("all")
        love.graphics.setBlendMode("multiply", "premultiplied")
        love.graphics.setColor(light.tint[1], light.tint[2], light.tint[3], 1)
        love.graphics.rectangle("fill", self.gardenX, self.gardenY, model.width, model.height)
        love.graphics.pop()
        self.floats:draw(model, renderer.floatShader, nil, self.gardenX, self.gardenY, light)
    end
    self:drawRake(model)
end

-- Status and keys along the bottom. They fade out a few seconds after the
-- last input (and the cursor hides in fullscreen), leaving just the garden.
function GardenView:drawHint(model)
    local idle = love.timer.getTime() - self.lastInput
    local alpha = 0.6 * math.max(0, math.min(1, 1 - (idle - 5) / 1.5))
    if idle > 6.5 and love.window.getFullscreen() then
        love.mouse.setVisible(false)
    end
    if alpha <= 0 then return end
    local gen = model.generator
    local a = model.ambient
    local parts = {}
    if gen.seed then
        local s = gen.summary
        table.insert(parts, string.format("Seed %d   %s lines   %d floating", gen.seed, s.style, s.floating or 0))
    end
    if a and a.light then
        table.insert(parts, DayCycle.clock(a.time))
    end
    if a and a.active then
        table.insert(parts, a.phase .. (a.speed ~= 1 and string.format("  (%gx)", a.speed) or ""))
    elseif a then
        table.insert(parts, "paused")
    end
    local h = love.graphics.getHeight()
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.print(table.concat(parts, "   ·   "), 10, h - 40)
    love.graphics.print("Space: pause/live   N: new garden   [ ]: nearby seeds   - =: speed   "
                        .. "P: palette   B: blur   L: scenery   arrows: camera   F11: fullscreen   Tab: controls", 10, h - 22)
    love.graphics.setColor(1, 1, 1)
end

-- The straight-down view: sand canvas, then rocks drawn on top.
function GardenView:drawTopDown(model)
    if self.showHeightMap then
        -- Debug view (H): the raw height map. Red = sand surface, green = rocks.
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(self.heightMap.canvas, self.gardenX, self.gardenY)
    else
        self.renderer:drawSand(self.gardenX, self.gardenY)
    end
    
    love.graphics.setColor(0.6, 0.5, 0.4)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", self.gardenX - 2, self.gardenY - 2, model.width + 4, model.height + 4)
    
    -- With the sand shader on, rake grooves are part of the lit sand. Without
    -- it, fall back to drawing the rake lines on top.
    if not model.renderSettings.useSandShader then
        self:drawRakePattern(model)
    end
    self:drawRocks(model)
end

-- Draw the finished top-down garden into sceneCanvas for the iso view.
-- drawRakePattern and drawRocks place things at gardenX/gardenY, so point
-- those at the canvas origin while drawing, then put them back.
function GardenView:buildScene(model)
    local savedX, savedY = self.gardenX, self.gardenY
    self.gardenX, self.gardenY = 0, 0
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setCanvas(self.sceneCanvas)
    love.graphics.clear(0, 0, 0, 1)
    love.graphics.setColor(1, 1, 1)
    if self.showHeightMap then
        love.graphics.draw(self.heightMap.canvas, 0, 0)
    else
        love.graphics.draw(self.renderer.sandCanvas, 0, 0)
    end
    if not model.renderSettings.useSandShader then
        self:drawRakePattern(model)
    end
    self:drawRocks(model)
    love.graphics.pop()
    self.gardenX, self.gardenY = savedX, savedY
end

function GardenView:toggleUI()
    self.showUI = not self.showUI
    self:layoutGarden()
end

-- The window changed size or went fullscreen. Lay out again, and redraw the
-- offscreen images from scratch: some systems drop their contents when the
-- window is recreated. Mid-reveal, the grooves drawn so far are redrawn too.
function GardenView:onResize()
    self:layoutGarden()
    self.mode = nil
    self.forceRebuild = true
end

function GardenView:toggleIsometric()
    self.isometric = not self.isometric
end

-- With controls hidden the garden is centred; with them shown it moves left to
-- make room for the sidebar on the right.
function GardenView:layoutGarden()
    local windowWidth, windowHeight = love.graphics.getDimensions()
    self.gardenY = math.floor((windowHeight - GARDEN_HEIGHT) / 2)
    if self.showUI then
        self.gardenX = MARGIN
        self.sidebarX = MARGIN + GARDEN_WIDTH + MARGIN
    else
        self.gardenX = math.floor((windowWidth - GARDEN_WIDTH) / 2)
    end
    -- The iso view fills the space left of the sidebar (or the whole window).
    local areaWidth = self.showUI and (self.sidebarX - MARGIN) or windowWidth
    self.iso:layout(0, 0, areaWidth, windowHeight, MARGIN, HeightMap.ROCK_HEIGHT)
end

function GardenView:drawRocks(model)
    self.renderer.gardenOrigin = {self.gardenX, self.gardenY}
    -- Rocks fade as they sink in ambient mode (rockScale goes to 0).
    local alpha = math.min(1, self.renderer.rockScale * 1.5)
    for _, rock in ipairs(model.rocks) do
        local material = model.renderSettings.selectedRockMaterial
        if model.renderSettings.useRockShader then
            self.renderer:drawRock(self.gardenX + rock.x, self.gardenY + rock.y, rock.size / 2, material, rock.seed, alpha)
        else
            love.graphics.setColor(rock.color)
            love.graphics.circle("fill", self.gardenX + rock.x, self.gardenY + rock.y, rock.size / 2)
            
            love.graphics.setColor(rock.color[1] * 0.7, rock.color[2] * 0.7, rock.color[3] * 0.7)
            love.graphics.setLineWidth(2)
            love.graphics.circle("line", self.gardenX + rock.x, self.gardenY + rock.y, rock.size / 2)
            
            love.graphics.setColor(rock.color[1] * 1.3, rock.color[2] * 1.3, rock.color[3] * 1.3)
            love.graphics.circle("fill", self.gardenX + rock.x - rock.size * 0.15, self.gardenY + rock.y - rock.size * 0.15, rock.size * 0.1)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

function GardenView:drawRakePattern(model)
    for _, stroke in ipairs(model.rakePattern) do
        self:drawStroke(stroke)
    end
    
    for _, progressiveStroke in ipairs(model.progressiveStrokes) do
        self:drawProgressiveStroke(progressiveStroke)
    end
end

function GardenView:drawStroke(stroke)
    local alpha = stroke.alpha or 1.0
    
    if stroke.segments then
        for _, segment in ipairs(stroke.segments) do
            love.graphics.setColor(0.8, 0.75, 0.6, alpha)
            love.graphics.setLineWidth(segment.thickness or 2)
            love.graphics.line(
                self.gardenX + segment.x1,
                self.gardenY + segment.y1,
                self.gardenX + segment.x2,
                self.gardenY + segment.y2
            )
        end
    else
        love.graphics.setColor(0.8, 0.75, 0.6, alpha)
        local profile = stroke.profile or {spacing = 4, thickness = 2, length = 20}
        local numLines = math.floor(profile.length / profile.spacing)
        
        for i = -math.floor(numLines/2), math.floor(numLines/2) do
            local offset = i * profile.spacing
            local dx = stroke.y2 - stroke.y1
            local dy = stroke.x1 - stroke.x2
            local length = math.sqrt(dx^2 + dy^2)
            if length > 0 then
                dx = dx / length * offset
                dy = dy / length * offset
            end
            
            love.graphics.setLineWidth(profile.thickness)
            love.graphics.line(
                self.gardenX + stroke.x1 + dx,
                self.gardenY + stroke.y1 + dy,
                self.gardenX + stroke.x2 + dx,
                self.gardenY + stroke.y2 + dy
            )
        end
    end
end

function GardenView:drawProgressiveStroke(progressiveStroke)
    local alpha = progressiveStroke.alpha or 1.0
    
    for _, segment in ipairs(progressiveStroke.segments) do
        love.graphics.setColor(0.7, 0.65, 0.5, alpha)
        love.graphics.setLineWidth(segment.thickness or 2)
        love.graphics.line(
            self.gardenX + segment.x1,
            self.gardenY + segment.y1,
            self.gardenX + segment.x2,
            self.gardenY + segment.y2
        )
    end
    
    if #progressiveStroke.points > 1 then
        love.graphics.setColor(0.6, 0.55, 0.4, alpha * 0.5)
        love.graphics.setLineWidth(1)
        for i = 1, #progressiveStroke.points - 1 do
            local p1, p2 = progressiveStroke.points[i], progressiveStroke.points[i + 1]
            love.graphics.line(
                self.gardenX + p1.x, self.gardenY + p1.y,
                self.gardenX + p2.x, self.gardenY + p2.y
            )
        end
    end
end

-- Draws the sidebar from the same widget list that click detection uses.
function GardenView:drawUI(model)
    local widgets = self:buildSidebar(model)
    UI.panel(self.sidebarX, MARGIN, SIDEBAR_WIDTH, self.sidebarHeight)
    
    local hovered = model.ui.hoveredElement
    local dragging = model.ui.draggingSlider
    local font = love.graphics.getFont()
    
    for _, w in ipairs(widgets) do
        if w.kind == "header" then
            love.graphics.setColor(0, 0, 0)
            love.graphics.rectangle("fill", w.x, w.y, w.w, w.h)
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(w.text, w.x + 10, w.y + (w.h - font:getHeight()) / 2)
        elseif w.kind == "label" then
            love.graphics.setColor(0, 0, 0)
            love.graphics.print(w.text, w.x, w.y)
        elseif w.kind == "button" then
            UI.button(w.x, w.y, w.w, w.h, w.text, false, hovered == w.id)
        elseif w.kind == "toggle" and w.enabled then
            UI.toggleButton(w.x, w.y, w.w, w.h, w.text, w.active, hovered == w.id)
        elseif w.kind == "toggle" then
            -- Disabled: greyed out and not clickable.
            love.graphics.setColor(0.85, 0.85, 0.85)
            love.graphics.rectangle("fill", w.x, w.y, w.w, w.h)
            love.graphics.setColor(0.6, 0.6, 0.6)
            love.graphics.rectangle("line", w.x, w.y, w.w, w.h)
            love.graphics.print(w.text, w.x + (w.w - font:getWidth(w.text)) / 2,
                                w.y + (w.h - font:getHeight()) / 2)
        elseif w.kind == "slider" then
            UI.slider(w.x, w.y, w.w, w.h, w.value, w.min, w.max, w.text,
                      hovered == w.id, dragging == w.id)
        end
    end
    
    love.graphics.setColor(1, 1, 1)
    self:drawBoundaryVisualization(model)
end

-- Builds the sidebar as a flat list of widgets, top to bottom. Drawing and click
-- detection both read this one list, so their positions can't drift apart.
-- Widgets with an `id` are interactive; `enabled = false` makes them inert.
function GardenView:buildSidebar(model)
    local x0 = self.sidebarX + 10
    local width = SIDEBAR_WIDTH - 20
    local y = MARGIN
    local widgets = {}
    
    local function add(w)
        if w.id and w.enabled == nil then w.enabled = true end
        table.insert(widgets, w)
    end
    local function header(title)
        add({kind = "header", text = title, x = self.sidebarX, y = y, w = SIDEBAR_WIDTH, h = 20})
        y = y + 26
    end
    local function label(text)
        add({kind = "label", text = text, x = x0, y = y})
        y = y + 16
    end
    -- Buttons laid out `cols` per row. Items default to toggles.
    local function grid(items, cols)
        local gap = 6
        local bw = (width - gap * (cols - 1)) / cols
        for i, item in ipairs(items) do
            item.kind = item.kind or "toggle"
            item.x = x0 + ((i - 1) % cols) * (bw + gap)
            item.y = y + math.floor((i - 1) / cols) * 21
            item.w, item.h = bw, 18
            add(item)
        end
        y = y + math.ceil(#items / cols) * 21 + 4
    end
    -- UI.slider prints its label just above the bar, so leave room for it.
    local function slider(id, text, value, min, max)
        add({kind = "slider", id = id, text = text, value = value, min = min, max = max,
             x = x0, y = y + 17, w = width, h = 13})
        y = y + 34
    end
    -- Two half-width sliders side by side. Each arg: {id, text, value, min, max}.
    local function sliderPair(a, b)
        local half = (width - 10) / 2
        for i, sl in ipairs({a, b}) do
            add({kind = "slider", id = sl[1], text = sl[2], value = sl[3], min = sl[4], max = sl[5],
                 x = x0 + (i - 1) * (half + 10), y = y + 17, w = half, h = 13})
        end
        y = y + 34
    end
    
    header("Tools")
    grid({
        {id = "rock_tool", text = "Rock", active = model.selectedTool == "rock"},
        {id = "rake_tool", text = "Rake", active = model.selectedTool == "rake"},
        {id = "ambient_toggle", text = "Living", active = model.ambient and model.ambient.active},
    }, 3)
    grid({
        {id = "generate_garden", text = "New", kind = "button"},
        {id = "clear_patterns", text = "Clear", kind = "button"},
        {id = "clear_rocks", text = "Clear All", kind = "button"},
    }, 3)
    -- Chaos slider on the left half, the current seed on the right.
    local gen = model.generator
    local half = (width - 10) / 2
    add({kind = "slider", id = "chaos_slider", text = "Chaos", value = gen.chaos, min = 0, max = 1,
         x = x0, y = y + 17, w = half, h = 13})
    add({kind = "label", text = gen.seed and ("Seed " .. gen.seed) or "Hand-made",
         x = x0 + half + 10, y = y + 15})
    y = y + 34
    
    header("Rake")
    label("Mode")
    grid({
        {id = "pattern_mode_freehand", text = "Freehand", active = model.patternMode == "freehand"},
        {id = "pattern_mode_progressive", text = "Progressive", active = model.patternMode == "progressive"},
        {id = "pattern_mode_shape", text = "Shape", active = model.patternMode == "shape"},
    }, 2)
    label("Profile")
    local profiles = {}
    for i, profile in ipairs(model.rakeProfiles) do
        table.insert(profiles, {id = "rake_profile_" .. i, text = profile.name,
                                active = model.selectedRakeProfile == i})
    end
    grid(profiles, 2)
    local shapeMode = model.patternMode == "shape"
    label(shapeMode and "Pattern" or "Pattern (Shape mode only)")
    local shapes = {}
    for i, shape in ipairs(model.patternShapes) do
        table.insert(shapes, {id = "pattern_shape_" .. i, text = shape.name,
                              active = model.selectedPatternShape == i, enabled = shapeMode})
    end
    grid(shapes, 2)
    if shapeMode and model.patternShapes[model.selectedPatternShape].id == "topographic" then
        slider("contour_spacing_slider", "Contour Spacing", model.renderSettings.contourSpacing, 5, 100)
    end
    
    header("Rocks")
    label("Material")
    local materials = {}
    for i, material in ipairs(model.rockMaterials) do
        table.insert(materials, {id = "rock_material_" .. i, text = material.name,
                                 active = model.selectedRockMaterial == i})
    end
    grid(materials, 2)
    slider("size_slider", "Size", model.rockSettings.currentSize,
           model.rockSettings.minSize, model.rockSettings.maxSize)
    sliderPair({"max_slider", "Max Rocks", model.rockSettings.maxRocks, 10, 100},
               {"distance_slider", "Spacing", model.rockSettings.minDistance, 0, 30})
    label("Rocks: " .. #model.rocks .. "/" .. model.rockSettings.maxRocks)
    
    header("Render")
    grid({
        {id = "sand_shader_toggle", text = "Sand", active = model.renderSettings.useSandShader},
        {id = "rock_shader_toggle", text = "Rocks", active = model.renderSettings.useRockShader},
        {id = "floating_toggle", text = "Floating", active = model.renderSettings.showFloating},
        {id = "iso_toggle", text = "Iso view", active = self.isometric},
        {id = "palette_toggle", text = Palette.get(model.renderSettings.palette).name, kind = "button"},
        {id = "dof_toggle", text = "Focus blur", active = model.renderSettings.depthOfField},
    }, 2)
    local rs = model.renderSettings
    sliderPair({"sun_angle_slider", "Sun Angle", rs.sunAngle, 0, 360},
               {"sun_height_slider", "Sun Height", rs.sunHeight, 5, 80})
    sliderPair({"sand_grain_slider", "Grain", rs.sandGrainIntensity, 0, 1},
               {"sand_variation_slider", "Variation", rs.sandColorVariation, 0, 1})
    slider("sand_pixel_slider", "Pixel Size", rs.sandPixelSize, 1, 16)
    label("Tab hide  Space living  - = speed")
    label("N new  [ ] seeds  V view  L scenery")
    
    self.sidebarHeight = y - MARGIN + 4
    return widgets
end

-- The widget with this id, for reading a slider's position and range.
function GardenView:getWidget(id, model)
    if not self.showUI then return nil end
    for _, w in ipairs(self:buildSidebar(model)) do
        if w.id == id then return w end
    end
    return nil
end


-- Editor overlays, laid out in garden coordinates: the edge-padding rectangle
-- and a preview of the rock about to be placed. In the 3D view they lie on
-- the ground plane, so the circle becomes an ellipse.
function GardenView:drawBoundaryVisualization(model)
    love.graphics.push("all")
    love.graphics.origin()
    -- Garden ground points {x, y, x, y, ...} to screen coordinates.
    local function screen(points)
        local out = {}
        for i = 1, #points, 2 do
            local px, py
            if self.isometric then
                px, py = self.iso:project(points[i], points[i + 1], 0)
            else
                px, py = self.gardenX + points[i], self.gardenY + points[i + 1]
            end
            out[#out + 1] = px; out[#out + 1] = py
        end
        return out
    end

    local p = model.rockSettings.boundaryPadding
    local w, h = model.width, model.height
    love.graphics.setColor(1, 0, 0, 0.3)
    love.graphics.setLineWidth(1)
    love.graphics.polygon("line", screen({p, p, w - p, p, w - p, h - p, p, h - p}))

    -- Rock preview only while the mouse is over the garden.
    if model.selectedTool == "rock" and self:isInGarden(love.mouse.getX(), love.mouse.getY(), model) then
        local radius = model.rockSettings.currentSize / 2
        local ring = {}
        for k = 0, 31 do
            local a = k / 32 * math.pi * 2
            ring[#ring + 1] = model.mouseX + math.cos(a) * radius
            ring[#ring + 1] = model.mouseY + math.sin(a) * radius
        end
        love.graphics.setColor(0, 1, 0, 0.5)
        love.graphics.polygon("line", screen(ring))
    end
    love.graphics.pop()
end

function GardenView:isInGarden(x, y, model)
    local gx, gy = self:screenToGarden(x, y)
    return gx >= 0 and gx <= model.width and gy >= 0 and gy <= model.height
end

function GardenView:screenToGarden(x, y)
    if self.isometric then
        return self.iso:toGarden(x, y)
    end
    return x - self.gardenX, y - self.gardenY
end

function GardenView:getUIElementAt(x, y, model)
    if not self.showUI then
        return nil
    end
    for _, w in ipairs(self:buildSidebar(model)) do
        if w.id and w.enabled and UI.isPointInRect(x, y, w.x, w.y, w.w, w.h) then
            return w.id
        end
    end
    return nil
end

-- A short string that changes whenever the shape of the garden changes:
-- rocks or rake strokes. Comparing it each frame tells us when the height
-- map needs redrawing.
function GardenView:groundSignature(model)
    local parts = {model.gardenId, #model.rakePattern, #model.progressiveStrokes}
    local last = model.progressiveStrokes[#model.progressiveStrokes]
    if last then
        table.insert(parts, #last.segments)
    end
    for _, rock in ipairs(model.rocks) do
        table.insert(parts, string.format("%.1f,%.1f,%.1f", rock.x, rock.y, rock.size))
    end
    return table.concat(parts, "|")
end

-- Changes whenever the lit sand would look different without the shape
-- changing: sand settings, sun and light, rock height, floating rocks.
function GardenView:lightSignature(model)
    local rs = model.renderSettings
    local r = self.renderer
    return table.concat({rs.palette, tostring(rs.useSandShader), rs.sandPixelSize, rs.sandGrainIntensity,
        rs.sandColorVariation, string.format("%.3f,%.3f", rs.sunAngle, rs.sunHeight),
        string.format("%.3f,%.3f,%.3f,%.3f", r.lightColor[1], r.lightColor[2], r.lightColor[3],
                      r.ambientStrength),
        string.format("%.3f", r.rockScale),
        rs.selectedRockMaterial, tostring(rs.useRockShader), tostring(self.showHeightMap),
        FloatingRocks.signature(model)}, "|")
end

-- Ambient mode reveals the garden a few chunks at a time behind the rake.
-- self.reveal remembers how far this view has drawn; model.ambient.reveal
-- says how far the rake has got. Returns true if the height map changed.
function GardenView:advanceReveal(model)
    local rv = model.ambient.reveal
    local cur = self.reveal
    local changed = false
    if self.mode ~= "reveal" or not cur or cur.id ~= rv.id then
        if rv.base == "flat" then
            self.heightMap:beginFlat(model, self.renderer)
        elseif self.mode ~= "static" and self.mode ~= "reveal" then
            self.heightMap:build(model, self.renderer)  -- nothing drawn yet
        end
        cur = {id = rv.id, pass = 1, chunk = 0}
        self.reveal = cur
        changed = true
    end

    local passes = rv.passes
    local batch = {}
    while cur.pass <= #passes do
        local chunks = passes[cur.pass].chunks
        local limit
        if cur.pass < rv.passIndex then
            limit = math.huge
        elseif cur.pass == rv.passIndex then
            limit = rv.p
        else
            break
        end
        while cur.chunk < #chunks and chunks[cur.chunk + 1].p <= limit do
            cur.chunk = cur.chunk + 1
            batch[#batch + 1] = chunks[cur.chunk]
        end
        if cur.pass < rv.passIndex then
            cur.pass, cur.chunk = cur.pass + 1, 0
        else
            break
        end
    end
    if #batch > 0 then
        self.heightMap:addChunks(batch, passes[1].profile, self.renderer)
        changed = true
    end
    return changed
end

function GardenView:updateRenderer(model)
    local rs = model.renderSettings
    local renderer = self.renderer
    local a = model.ambient
    Palette.apply(renderer, rs.palette)
    renderer:setSandParameter("pixelSize", rs.sandPixelSize)
    renderer:setSandParameter("grainIntensity", rs.sandGrainIntensity)
    renderer:setSandParameter("colorVariation", rs.sandColorVariation)
    renderer:setSun(rs.sunAngle, rs.sunHeight)
    if a and a.light then
        renderer:setLighting(a.light.lightColor, a.light.ambient)
    end
    renderer.rockScale = (a and a.active) and a.rockScale or 1
    if model.gardenId ~= self.prunedId then
        self.prunedId = model.gardenId
        self.floats:prune(model.floatingRocks)
    end
    
    -- The height map: drawn bit by bit behind the rake in ambient mode,
    -- otherwise rebuilt whole when the garden's shape changes.
    local changed = false
    if a and a.active and a.reveal then
        changed = self:advanceReveal(model)
        self.mode = "reveal"
    else
        local key = self:groundSignature(model)
        if key ~= self.groundKey or self.mode ~= "static" or self.forceRebuild then
            self.groundKey = key
            self.heightMap:build(model, renderer)
            changed = true
        end
        self.mode = "static"
    end
    
    -- Lighting the sand is the other expensive step; redo it when the shape
    -- or the light changed (every frame while the sun moves).
    local lightKey = self:lightSignature(model)
    if changed or lightKey ~= self.lightKey or self.forceRebuild then
        self.lightKey = lightKey
        self.forceRebuild = false
        self.floats:buildMap(model, renderer.floatMapShader)
        local shader = renderer.sandShader
        if not rs.useSandShader then renderer.sandShader = nil end
        renderer:renderSand(self.heightMap)
        renderer.sandShader = shader
        self:buildScene(model)
    end
end

function GardenView:toggleHeightMap()
    self.showHeightMap = not self.showHeightMap
end

-- Reload shaders from disk (F5), so shader edits show without restarting.
function GardenView:reloadShaders()
    local ok, err = pcall(function() self.renderer:loadShaders() end)
    print(ok and "Shaders reloaded" or ("Shader error: " .. tostring(err)))
    self.forceRebuild = true
end


return GardenView