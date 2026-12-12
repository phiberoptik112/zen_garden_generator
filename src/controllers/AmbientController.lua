-- Ambient mode: the garden looks after itself.
--
-- Each garden goes through a cycle:
--   rising     rocks rise out of flat sand; floating rocks drift down into place
--   raking     the rake draws every ring and line, one pass at a time
--   resting    the finished garden sits while the light moves
--   smoothing  the back of the rake smooths the sand flat again
--   sinking    rocks sink away, floating rocks drift up and fade
-- then a new seed is generated and the cycle starts again. Meanwhile the sun
-- crosses the sky and night falls (see DayCycle.lua).
--
-- This controller only moves time forward and writes the result into
-- model.ambient; GardenView reads it to draw.
local IsoView = require('src/utils/IsoView')
local DayCycle = require('src/utils/DayCycle')
local Toolpath = require('src/utils/Toolpath')

local AmbientController = {}
AmbientController.__index = AmbientController

-- Pace, in garden pixels (or seconds) at speed 1.
local RAKE_SPEED = 140     -- rake moving through sand, px per second
local LIFT_SPEED = 480     -- rake lifted, moving between passes
local SMOOTH_SPEED = 650   -- smoothing pass
local REST_TIME = 75       -- seconds to show the finished garden
local ROCK_TIME = 3        -- seconds for rocks to rise or sink
local DAY_LENGTH = 720     -- seconds for a full day and night
local SMOOTH_BAND = 60     -- width of the smoothing board
local FLOAT_TRAVEL = 90    -- how far floating rocks drift in and out

local function ease(x)
    x = math.max(0, math.min(1, x))
    return x * x * (3 - 2 * x)
end

function AmbientController:new(model)
    local ac = setmetatable({}, AmbientController)
    ac.model = model
    model.ambient = {
        active = false,
        speed = 1,
        time = 0.30,        -- time of day; start in the morning
        clock = 0,          -- seconds of ambient time, for bobbing
        phase = "resting",
        phaseTime = 0,
        rockScale = 1,      -- 0 = rocks sunk into the sand, 1 = full height
        floatLift = 0,      -- extra height of floating rocks while they come and go
        floatAlpha = 1,
        reveal = nil,       -- the passes being drawn and how far along they are
        head = nil,         -- where to draw the rake, if it's out
        light = DayCycle.at(0.30),
        gardenId = model.gardenId,
    }
    return ac
end

function AmbientController:isActive()
    return self.model.ambient.active
end

-- Start the living garden. The current garden is shown finished, rests, and
-- then the cycle carries on from there.
function AmbientController:start()
    local a = self.model.ambient
    if a.active then return end
    a.active = true
    a.gardenId = self.model.gardenId
    self:setPhase("resting")
    a.reveal, a.head = nil, nil
    a.rockScale, a.floatLift, a.floatAlpha = 1, 0, 1
end

-- Stop, leaving the garden finished and the light where it is, ready to edit.
function AmbientController:stop()
    local a = self.model.ambient
    if not a.active then return end
    a.active = false
    a.reveal, a.head = nil, nil
    a.rockScale, a.floatLift, a.floatAlpha = 1, 0, 1
end

function AmbientController:toggle()
    if self.model.ambient.active then self:stop() else self:start() end
end

-- Faster or slower, for impatient viewers: 1/4x to 16x.
function AmbientController:changeSpeed(factor)
    local a = self.model.ambient
    a.speed = math.max(0.25, math.min(16, a.speed * factor))
end

function AmbientController:setPhase(phase)
    self.model.ambient.phase = phase
    self.model.ambient.phaseTime = 0
end

-- A new garden appeared (from the cycle, or N / [ ] / chaos): rake it from
-- flat sand.
function AmbientController:beginGarden()
    local a = self.model.ambient
    a.gardenId = self.model.gardenId
    a.revealId = (a.revealId or 0) + 1
    a.reveal = {id = a.revealId, base = "flat", passes = self.model.toolpath or {},
                passIndex = 1, p = 0}
    a.travel = nil
    a.rockScale, a.floatLift, a.floatAlpha = 0, FLOAT_TRAVEL, 0
    self:setPhase("rising")
end

function AmbientController:beginSmoothing()
    local a = self.model.ambient
    a.revealId = (a.revealId or 0) + 1
    a.reveal = {id = a.revealId, base = "current",
                passes = Toolpath.smoothing(self.model.width, self.model.height, SMOOTH_BAND),
                passIndex = 1, p = 0}
    a.travel = nil
    self:setPhase("smoothing")
end

function AmbientController:update(dt)
    local a = self.model.ambient
    if not a.active then return end
    local step = dt * a.speed
    a.clock = a.clock + step
    a.phaseTime = a.phaseTime + step

    -- The day moves on regardless of what the garden is doing.
    a.time = (a.time + step / DAY_LENGTH) % 1
    a.light = DayCycle.at(a.time)
    local rs = self.model.renderSettings
    -- DayCycle's arc is set for a camera at the (+x, +y) corner (azimuth
    -- 45): turn it with the camera, so the sun still rises on the left and
    -- passes behind the garden.
    rs.sunAngle = (a.light.sunAngle + IsoView.AZIMUTH - 45) % 360
    rs.sunHeight = a.light.sunHeight

    if self.model.gardenId ~= a.gardenId then
        self:beginGarden()
    end

    if a.phase == "rising" then
        local k = ease(a.phaseTime / ROCK_TIME)
        a.rockScale, a.floatLift, a.floatAlpha = k, (1 - k) * FLOAT_TRAVEL, k
        if a.phaseTime >= ROCK_TIME then self:setPhase("raking") end
    elseif a.phase == "raking" then
        if self:advance(step, RAKE_SPEED) then
            a.reveal, a.head = nil, nil
            self:setPhase("resting")
        end
    elseif a.phase == "resting" then
        if a.phaseTime >= REST_TIME then self:beginSmoothing() end
    elseif a.phase == "smoothing" then
        if self:advance(step, SMOOTH_SPEED) then
            a.head = nil
            self:setPhase("sinking")
        end
    elseif a.phase == "sinking" then
        local k = ease(a.phaseTime / ROCK_TIME)
        a.rockScale, a.floatLift, a.floatAlpha = 1 - k, k * FLOAT_TRAVEL, 1 - k
        if a.phaseTime >= ROCK_TIME then
            self.model:newGarden()  -- picked up as a new garden next frame
        end
    end
end

-- Where along `pass` the rake touches sand: returns whether it's down at p,
-- and the next p at which that changes.
local function contactAt(pass, p)
    for _, span in ipairs(pass.contact) do
        if p < span[1] then return false, span[1] end
        if p < span[2] then return true, span[2] end
    end
    return false, math.huge
end

local function lastContact(pass)
    local spans = pass.contact
    return #spans > 0 and spans[#spans][2] or 0
end

-- Move the rake `step` seconds further along the reveal's passes. Returns
-- true once every pass is done.
function AmbientController:advance(step, speed)
    local a = self.model.ambient
    local rv = a.reveal
    local passes = rv.passes
    local remaining = step

    while remaining > 0 and rv.passIndex <= #passes do
        local pass = passes[rv.passIndex]
        if #pass.chunks == 0 then
            rv.passIndex, rv.p = rv.passIndex + 1, 0
        elseif a.travel then
            -- Rake lifted, gliding to the start of this pass.
            local t = a.travel
            local need = (t.length - t.done) / LIFT_SPEED
            if remaining >= need then
                remaining = remaining - need
                a.travel = nil
            else
                t.done = t.done + remaining * LIFT_SPEED
                remaining = 0
            end
        else
            local down, boundary = contactAt(pass, rv.p)
            local finish = lastContact(pass)
            local v = down and speed or LIFT_SPEED
            local target = math.min(boundary, finish)
            local need = (target - rv.p) / v
            if remaining >= need then
                remaining = remaining - need
                rv.p = target
                if rv.p >= finish then
                    -- Pass done: lift and glide to where the next one starts.
                    local fx, fy = pass.head(rv.p)
                    rv.passIndex = rv.passIndex + 1
                    local nextPass = passes[rv.passIndex]
                    while nextPass and #nextPass.chunks == 0 do
                        rv.passIndex = rv.passIndex + 1
                        nextPass = passes[rv.passIndex]
                    end
                    if nextPass then
                        rv.p = nextPass.contact[1][1]
                        local tx, ty = nextPass.head(rv.p)
                        a.travel = {fx = fx, fy = fy, tx = tx, ty = ty, done = 0,
                                    length = math.sqrt((tx - fx)^2 + (ty - fy)^2)}
                    end
                end
            else
                rv.p = rv.p + remaining * v
                remaining = 0
            end
        end
    end

    -- Where to draw the rake.
    local pass = passes[math.min(rv.passIndex, #passes)]
    if rv.passIndex > #passes or not pass then
        a.head = nil
        return true
    end
    local width = pass.profile.length
    if a.travel then
        local t = a.travel
        local f = t.length > 0 and t.done / t.length or 1
        local _, _, dx, dy = pass.head(rv.p)
        a.head = {x = t.fx + (t.tx - t.fx) * f, y = t.fy + (t.ty - t.fy) * f,
                  dx = dx, dy = dy, lifted = true, width = width, flat = pass.flat}
    else
        local x, y, dx, dy = pass.head(rv.p)
        a.head = {x = x, y = y, dx = dx, dy = dy, lifted = not contactAt(pass, rv.p),
                  width = width, flat = pass.flat}
    end
    return false
end

-- Height of a floating rock right now: its place in the composition, plus
-- drifting in or out, plus a slow bob while the garden is alive.
function AmbientController.floatHeight(rock, ambient)
    local z = rock.z
    if ambient and ambient.active then
        z = z + ambient.floatLift + 5 * math.sin(ambient.clock * 2 * math.pi / rock.period + rock.phase)
    end
    return z
end

return AmbientController
