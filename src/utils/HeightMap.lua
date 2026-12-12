-- The garden's height map: an offscreen canvas that records the shape of the
-- surface, which the sand and rock shaders read to light it.
--
--   red channel   = sand surface: 0.5 is flat, higher is a ridge, lower a groove
--   green channel = rock height: 0 on open sand, up to 1 at a rock's peak
--
-- Keeping rocks in their own channel means grooves get the full red range for
-- detail, while rocks can be far taller without crushing that detail.
--
-- It's rebuilt only when the garden changes, then blurred so grooves have soft,
-- rounded profiles instead of hard pixel steps.
local RakePatterns = require('src/utils/RakePatterns')

local HeightMap = {}
HeightMap.__index = HeightMap

local FLAT, RIDGE, GROOVE = 0.5, 0.75, 0.2

-- Pixel heights the channels stand for. The shaders get these as uniforms.
HeightMap.SAND_DEPTH = 4    -- red 0..1 spans 4 px of height
HeightMap.ROCK_HEIGHT = 60  -- green 1 is 60 px tall

function HeightMap:new(width, height)
    local hm = setmetatable({}, HeightMap)
    hm.width, hm.height = width, height
    -- 16-bit float channels keep slopes smooth after blurring; fall back to
    -- 8-bit on GPUs that can't render to float canvases.
    local format = love.graphics.getCanvasFormats().rgba16f and "rgba16f" or "rgba8"
    hm.canvas = love.graphics.newCanvas(width, height, {format = format})
    hm.scratch = love.graphics.newCanvas(width, height, {format = format})
    hm.blurSpread = 0.7  -- pixels between blur taps; larger = softer grooves
    return hm
end

-- Freehand strokes store only their centre line; expand them into tines here.
local function strokeSegments(stroke)
    if stroke.segments then
        return stroke.segments
    end
    return RakePatterns.straight(stroke.x1, stroke.y1, stroke.x2, stroke.y2, stroke.profile)
end

-- A rake pushes sand into ridges between its tines and digs a groove under
-- each one. Draw the ridge band first, then cut the grooves into it.
local function drawStroke(segments, profile)
    local spacing = profile and profile.spacing or 4
    love.graphics.setColor(RIDGE, 0, 0, 1)
    love.graphics.setLineWidth(spacing + 1)
    for _, s in ipairs(segments) do
        love.graphics.line(s.x1, s.y1, s.x2, s.y2)
    end
    love.graphics.setColor(GROOVE, 0, 0, 1)
    for _, s in ipairs(segments) do
        love.graphics.setLineWidth(s.thickness or 2)
        love.graphics.line(s.x1, s.y1, s.x2, s.y2)
    end
end

-- A rock as stacked, shrinking copies of its outline, each a little higher:
-- a dome with a steep edge, so it casts a clear shadow.
local function drawRock(rock, renderer)
    local radius = rock.size / 2
    -- Zen garden rocks tend to stand tall; peak height is a bit over the radius.
    local peak = math.min(1, radius * 1.1 / HeightMap.ROCK_HEIGHT)
    local steps = 24  -- enough layers that the blur hides the steps between them
    for k = 0, steps - 1 do
        local f = 1 - k / steps  -- fraction of the radius: 1 at the edge
        local h = peak * (0.4 + 0.6 * math.sqrt(1 - f * f))
        -- Red = flat sand under the rock, so no groove shows through it.
        love.graphics.setColor(FLAT, h, 0, 1)
        love.graphics.polygon("fill", renderer:rockOutline(rock.x, rock.y, radius * f, rock.seed))
    end
end

-- Redraw the height map from the model. `renderer` supplies rock outlines and
-- the blur shader (if the shader failed to load, the map is left unblurred).
function HeightMap:build(model, renderer)
    love.graphics.push("all")
    love.graphics.origin()
    love.graphics.setShader()
    love.graphics.setCanvas(self.canvas)
    love.graphics.clear(FLAT, 0, 0, 1)
    love.graphics.setLineStyle("smooth")

    -- Sand: write only the red channel.
    love.graphics.setColorMask(true, false, false, false)
    for _, stroke in ipairs(model.rakePattern) do
        drawStroke(strokeSegments(stroke), stroke.profile)
    end
    for _, stroke in ipairs(model.progressiveStrokes) do
        drawStroke(stroke.segments, stroke.profile)
    end

    -- Rocks: write rock height to green and flatten the sand (red) beneath.
    love.graphics.setColorMask(true, true, false, false)
    for _, rock in ipairs(model.rocks) do
        drawRock(rock, renderer)
    end
    love.graphics.setColorMask()

    -- Blur horizontally into scratch, then vertically back into the canvas.
    local blur = renderer.blurShader
    if blur then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setShader(blur)
        love.graphics.setCanvas(self.scratch)
        blur:send("direction", {self.blurSpread / self.width, 0})
        love.graphics.draw(self.canvas)
        love.graphics.setCanvas(self.canvas)
        blur:send("direction", {0, self.blurSpread / self.height})
        love.graphics.draw(self.scratch)
    end

    love.graphics.pop()
end

return HeightMap
