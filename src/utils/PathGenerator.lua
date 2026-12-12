-- src/utils/PathGenerator.lua
local PathGenerator = {}
PathGenerator.__index = PathGenerator

function PathGenerator.new()
    local self = setmetatable({}, PathGenerator)
    self.paths = {}
    self.currentPath = {}
    self.toolPosition = {x = 0, y = 0}
    self.toolRadius = 5
    self.stepSize = 2
    self.feedRate = 1.0  -- Speed multiplier for path generation
    return self
end

-- CNC-style movement commands
function PathGenerator:moveTo(x, y)
    self.toolPosition.x = x
    self.toolPosition.y = y
    -- Start new path segment (rapid move - non-cutting)
    self.currentPath = {{x = x, y = y, type = "rapid"}}
end

function PathGenerator:lineTo(x, y)
    -- Linear interpolation for smooth cutting paths
    local steps = math.floor(self:distance(self.toolPosition.x, self.toolPosition.y, x, y) / self.stepSize)
    
    for i = 1, steps do
        local t = i / steps
        local px = self.toolPosition.x + (x - self.toolPosition.x) * t
        local py = self.toolPosition.y + (y - self.toolPosition.y) * t
        table.insert(self.currentPath, {x = px, y = py, type = "cut"})
    end
    
    self.toolPosition.x = x
    self.toolPosition.y = y
end

function PathGenerator:arcTo(centerX, centerY, radius, startAngle, endAngle, clockwise)
    local angleStep = (clockwise and -1 or 1) * self.stepSize / radius
    local currentAngle = startAngle
    
    while (clockwise and currentAngle > endAngle) or (not clockwise and currentAngle < endAngle) do
        local x = centerX + math.cos(currentAngle) * radius
        local y = centerY + math.sin(currentAngle) * radius
        table.insert(self.currentPath, {x = x, y = y, type = "cut"})
        currentAngle = currentAngle + angleStep
    end
    
    -- Ensure we end exactly at the target
    local x = centerX + math.cos(endAngle) * radius
    local y = centerY + math.sin(endAngle) * radius
    table.insert(self.currentPath, {x = x, y = y, type = "cut"})
    self.toolPosition.x = x
    self.toolPosition.y = y
end

function PathGenerator:finishPath()
    if #self.currentPath > 1 then
        table.insert(self.paths, self.currentPath)
        self.currentPath = {}
    end
end

function PathGenerator:distance(x1, y1, x2, y2)
    return math.sqrt((x2 - x1)^2 + (y2 - y1)^2)
end

-- Generate concentric circles around rocks
function PathGenerator:concentricCircles(rocks, gardenBounds, profile)
    for _, rock in ipairs(rocks) do
        local maxRadius = math.min(
            rock.x - gardenBounds.left,
            gardenBounds.right - rock.x,
            rock.y - gardenBounds.top,
            gardenBounds.bottom - rock.y
        ) - 20 -- margin
        
        local startRadius = rock.size/2 + 15
        local spacing = profile.contourSpacing or 20
        
        for radius = startRadius, maxRadius, spacing do
            -- Check if circle intersects other rocks
            if not self:intersectsRocks(rock.x, rock.y, radius, rocks, rock) then
                self:moveTo(rock.x + radius, rock.y)
                self:arcTo(rock.x, rock.y, radius, 0, 2 * math.pi, false)
                self:finishPath()
            end
        end
    end
end

-- Generate flowing lines that deflect around obstacles
function PathGenerator:flowingLines(rocks, gardenBounds, direction, profile)
    direction = direction or 0 -- angle in radians
    local spacing = profile.spacing or 15
    local lineLength = gardenBounds.right - gardenBounds.left
    
    -- Calculate perpendicular direction for line spacing
    local perpDir = direction + math.pi / 2
    local startX = gardenBounds.left + math.cos(perpDir) * (-lineLength)
    local startY = gardenBounds.top + math.sin(perpDir) * (-lineLength)
    
    local lines = math.floor(lineLength * 2 / spacing)
    
    for i = 0, lines do
        local lineStart = {
            x = startX + math.cos(perpDir) * (i * spacing),
            y = startY + math.sin(perpDir) * (i * spacing)
        }
        
        self:drawFlowingLine(lineStart, direction, lineLength, rocks, gardenBounds)
    end
end

function PathGenerator:drawFlowingLine(start, direction, length, rocks, bounds)
    local points = {}
    local stepSize = 5
    local steps = math.floor(length / stepSize)
    
    for i = 0, steps do
        local baseX = start.x + math.cos(direction) * (i * stepSize)
        local baseY = start.y + math.sin(direction) * (i * stepSize)
        
        -- Apply deflection around rocks
        local deflection = self:calculateDeflection(baseX, baseY, rocks)
        
        table.insert(points, {
            x = baseX + deflection.x,
            y = baseY + deflection.y
        })
    end
    
    -- Generate smooth path through points
    if #points > 1 then
        self:moveTo(points[1].x, points[1].y)
        for i = 2, #points do
            -- Check if point is within bounds
            if points[i].x >= bounds.left and points[i].x <= bounds.right and
               points[i].y >= bounds.top and points[i].y <= bounds.bottom then
                self:lineTo(points[i].x, points[i].y)
            end
        end
        self:finishPath()
    end
end

-- Calculate magnetic-like deflection around rocks
function PathGenerator:calculateDeflection(x, y, rocks)
    local totalDeflection = {x = 0, y = 0}
    
    for _, rock in ipairs(rocks) do
        local dx = x - rock.x
        local dy = y - rock.y
        local distance = math.sqrt(dx * dx + dy * dy)
        local influence = rock.size/2 + 30 -- influence zone
        
        if distance < influence and distance > 0 then
            local strength = (influence - distance) / influence
            local deflectionMagnitude = strength * 20 -- max deflection
            
            -- Deflect perpendicular to rock direction
            local perpX = -dy / distance
            local perpY = dx / distance
            
            totalDeflection.x = totalDeflection.x + perpX * deflectionMagnitude
            totalDeflection.y = totalDeflection.y + perpY * deflectionMagnitude
        end
    end
    
    return totalDeflection
end

-- Generate spiral patterns
function PathGenerator:spiralPattern(centerX, centerY, startRadius, endRadius, turns, profile)
    local totalAngle = turns * 2 * math.pi
    local angleStep = 0.1
    local radiusStep = (endRadius - startRadius) / (totalAngle / angleStep)
    
    local currentRadius = startRadius
    local angle = 0
    
    local startX = centerX + math.cos(angle) * currentRadius
    local startY = centerY + math.sin(angle) * currentRadius
    self:moveTo(startX, startY)
    
    while angle < totalAngle do
        angle = angle + angleStep
        currentRadius = currentRadius + radiusStep
        
        local x = centerX + math.cos(angle) * currentRadius
        local y = centerY + math.sin(angle) * currentRadius
        self:lineTo(x, y)
    end
    
    self:finishPath()
end

-- CNC-style tool path optimization (traveling salesman approximation)
function PathGenerator:optimizeToolPaths()
    if #self.paths <= 1 then return self.paths end
    
    local optimized = {}
    local used = {}
    
    -- Start with first path
    table.insert(optimized, self.paths[1])
    used[1] = true
    
    local currentEnd = self.paths[1][#self.paths[1]]
    
    -- Find nearest unused path start
    for i = 2, #self.paths do
        local nearestIndex = nil
        local nearestDistance = math.huge
        
        for j, path in ipairs(self.paths) do
            if not used[j] then
                local distance = self:distance(currentEnd.x, currentEnd.y, path[1].x, path[1].y)
                if distance < nearestDistance then
                    nearestDistance = distance
                    nearestIndex = j
                end
            end
        end
        
        if nearestIndex then
            table.insert(optimized, self.paths[nearestIndex])
            used[nearestIndex] = true
            currentEnd = self.paths[nearestIndex][#self.paths[nearestIndex]]
        end
    end
    
    self.paths = optimized
    return optimized
end

-- Add rapid positioning moves (non-cutting moves)
function PathGenerator:addRapidMoves()
    local completeToolpath = {}
    
    for i, path in ipairs(self.paths) do
        if i > 1 then
            -- Add rapid move from previous path end to current path start
            local prevEnd = self.paths[i-1][#self.paths[i-1]]
            local currentStart = path[1]
            
            table.insert(completeToolpath, {
                type = "rapid",
                from = {x = prevEnd.x, y = prevEnd.y},
                to = {x = currentStart.x, y = currentStart.y}
            })
        end
        
        table.insert(completeToolpath, {
            type = "cut",
            path = path
        })
    end
    
    return completeToolpath
end

-- Convert paths to rake segments for existing system compatibility
function PathGenerator:convertToRakeSegments(profile)
    local segments = {}
    
    for _, path in ipairs(self.paths) do
        for i = 1, #path - 1 do
            local p1, p2 = path[i], path[i + 1]
            
            -- Only add cutting moves, skip rapid moves
            if p1.type == "cut" or p2.type == "cut" then
                table.insert(segments, {
                    x1 = p1.x,
                    y1 = p1.y,
                    x2 = p2.x,
                    y2 = p2.y,
                    thickness = profile.thickness or 2
                })
            end
        end
    end
    
    return segments
end

function PathGenerator:intersectsRocks(x, y, radius, rocks, excludeRock)
    for _, rock in ipairs(rocks) do
        if rock ~= excludeRock then
            local distance = math.sqrt((x - rock.x)^2 + (y - rock.y)^2)
            if distance < radius + rock.size/2 + 5 then -- 5 pixel buffer
                return true
            end
        end
    end
    return false
end

-- Clear all paths
function PathGenerator:clear()
    self.paths = {}
    self.currentPath = {}
end

return PathGenerator