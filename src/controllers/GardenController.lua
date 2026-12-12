local GardenController = {}
GardenController.__index = GardenController
local UI = require('src/utils/UI')

-- Which model setter each slider drives.
local sliderSetters = {
    size_slider = "setRockSize",
    max_slider = "setMaxRocks",
    distance_slider = "setMinDistance",
    sand_pixel_slider = "setSandPixelSize",
    sand_grain_slider = "setSandGrainIntensity",
    sand_variation_slider = "setSandColorVariation",
    contour_spacing_slider = "setContourSpacing",
    sun_angle_slider = "setSunAngle",
    sun_height_slider = "setSunHeight",
    chaos_slider = "setChaos",
}

function GardenController:new(model, view, ambient)
    local controller = setmetatable({}, GardenController)
    controller.model = model
    controller.view = view
    controller.ambient = ambient
    controller.lastRakeX = nil
    controller.lastRakeY = nil
    controller.raking = false
    return controller
end

function GardenController:update(dt)
    if self.ambient then
        self.ambient:update(dt)
    end
end

-- Editing the garden by hand stops ambient mode, leaving the garden finished.
function GardenController:stopAmbient()
    if self.ambient then
        self.ambient:stop()
    end
end

function GardenController:toggleFullscreen()
    love.window.setFullscreen(not love.window.getFullscreen(), "desktop")
    self.view:onResize()
end

function GardenController:mousepressed(x, y, button, istouch, presses)
    if button == 1 then
        local uiElement = self.view:getUIElementAt(x, y, self.model)
        
        if uiElement then
            self.model:setUIPressed(uiElement)
            self:handleUIClick(uiElement, x, y)
            return
        end
    end
    
    self.view:noteInput()
    if not self.view:isInGarden(x, y, self.model) then
        return
    end
    
    local gardenX, gardenY = self.view:screenToGarden(x, y)
    self:stopAmbient()
    
    if self.model.selectedTool == "rock" and button == 1 then
        local rockIndex, rock = self.model:getRockAt(gardenX, gardenY)
        
        if rockIndex then
            self.model.dragging = true
            self.model.draggedRock = rockIndex
        else
            self.model:addRock(gardenX, gardenY)
        end
    elseif self.model.selectedTool == "rock" and button == 2 then
        local rockIndex = self.model:getRockAt(gardenX, gardenY)
        if rockIndex then
            self.model:removeRock(rockIndex)
        end
    elseif self.model.selectedTool == "rake" and button == 1 then
        if self.model.patternMode == "progressive" then
            self.raking = true
            self.model:addProgressiveStroke(gardenX, gardenY)
        elseif self.model.patternMode == "shape" then
            self.model:generatePatternShape(gardenX, gardenY, 100)
        else
            self.raking = true
            self.lastRakeX = gardenX
            self.lastRakeY = gardenY
        end
    end
end

function GardenController:mousereleased(x, y, button, istouch, presses)
    if button == 1 then
        self.model.dragging = false
        self.model.draggedRock = nil
        self.model:setDraggingSlider(nil)
        
        if self.model.patternMode == "progressive" and self.raking then
            self.model:finishProgressiveStroke()
        end
        
        self.raking = false
        self.lastRakeX = nil
        self.lastRakeY = nil
    end
end

function GardenController:mousemoved(x, y, dx, dy, istouch)
    self.view:noteInput()
    self.model:updateMousePosition(x, y)
    self.model:updateUIMousePosition(x, y)
    
    local uiElement = self.view:getUIElementAt(x, y, self.model)
    self.model:setUIHover(uiElement)
    
    if self.model.ui.draggingSlider then
        self:handleSliderDrag(self.model.ui.draggingSlider, x)
        return
    end
    
    local gardenX, gardenY = self.view:screenToGarden(x, y)
    self.model:updateMousePosition(gardenX, gardenY)
    
    if self.model.dragging and self.model.draggedRock then
        local rock = self.model.rocks[self.model.draggedRock]
        if rock then
            rock.x = gardenX
            rock.y = gardenY
            self.model:constrainRockToBoundary(rock)
        end
    end
    
    if self.raking and self.view:isInGarden(x, y, self.model) then
        if self.model.patternMode == "progressive" then
            self.model:addProgressiveStroke(gardenX, gardenY)
        elseif self.lastRakeX and self.lastRakeY then
            local distance = math.sqrt((gardenX - self.lastRakeX)^2 + (gardenY - self.lastRakeY)^2)
            if distance > 5 then
                self.model:addRakeStroke(self.lastRakeX, self.lastRakeY, gardenX, gardenY)
                self.lastRakeX = gardenX
                self.lastRakeY = gardenY
            end
        end
    end
end

function GardenController:keypressed(key)
    self.view:noteInput()
    local cmd = love.keyboard.isDown("lgui", "rgui")
    local alt = love.keyboard.isDown("lalt", "ralt")
    if key == "f11" or (key == "f" and cmd) or (key == "return" and alt) then
        self:toggleFullscreen()
    elseif key == "space" then
        if self.ambient then self.ambient:toggle() end
    elseif key == "=" or key == "kp+" then
        if self.ambient then self.ambient:changeSpeed(2) end
    elseif key == "-" or key == "kp-" then
        if self.ambient then self.ambient:changeSpeed(0.5) end
    elseif key == "o" then
        self.model:toggleFloating()
    elseif key == "p" then
        self.model:cyclePalette()
    elseif key == "b" then
        self.model:toggleDepthOfField()
    elseif key == "tab" then
        self.view:toggleUI()
    elseif key == "f5" then
        self.view:reloadShaders()
    elseif key == "h" then
        self.view:toggleHeightMap()
    elseif key == "l" then
        self.model:toggleScenery()
    elseif key == "v" then
        self.view:toggleIsometric()
    elseif key == "up" or key == "down" then
        -- Tilt the camera: up looks down more steeply, down lowers it.
        self.view.iso:setElevation(self.view.iso.elevation + (key == "up" and 3 or -3))
    elseif key == "left" or key == "right" then
        -- Walk the camera around the garden.
        self.view.iso:setAzimuth(self.view.iso.azimuth + (key == "left" and -5 or 5))
    elseif key == "n" then
        self.model:newGarden()
    elseif key == "[" then
        self.model:stepSeed(-1)
    elseif key == "]" then
        self.model:stepSeed(1)
    elseif key == "r" then
        self.model:setSelectedTool("rock")
    elseif key == "k" then
        self.model:setSelectedTool("rake")
    elseif key == "c" then
        self:stopAmbient()
        self.model:clearRakePattern()
    elseif key == "g" then
        self:stopAmbient()
        local count = math.min(10, self.model.rockSettings.maxRocks - #self.model.rocks)
        self.model:generateRandomRocks(count)
    elseif key == "x" then
        self:stopAmbient()
        self.model:clearAllRocks()
    elseif key == "1" then
        local newSize = self.model.rockSettings.currentSize - 5
        self.model:setRockSize(newSize)
    elseif key == "2" then
        local newSize = self.model.rockSettings.currentSize + 5
        self.model:setRockSize(newSize)
    elseif key == "3" then
        local newMax = self.model.rockSettings.maxRocks - 5
        self.model:setMaxRocks(newMax)
    elseif key == "4" then
        local newMax = self.model.rockSettings.maxRocks + 5
        self.model:setMaxRocks(newMax)
    elseif key == "5" then
        local newDist = self.model.rockSettings.minDistance - 2
        self.model:setMinDistance(newDist)
    elseif key == "6" then
        local newDist = self.model.rockSettings.minDistance + 2
        self.model:setMinDistance(newDist)
    elseif key == "7" then
        local newPadding = self.model.rockSettings.boundaryPadding - 5
        self.model:setBoundaryPadding(newPadding)
    elseif key == "8" then
        local newPadding = self.model.rockSettings.boundaryPadding + 5
        self.model:setBoundaryPadding(newPadding)
    elseif key == "s" then
        self.model:setPatternMode("shape")
    elseif key == "f" then
        self.model:setPatternMode("freehand")
    elseif key == "escape" then
        love.event.quit()
    end
end

function GardenController:handleUIClick(element, x, y)
    if element == "rock_tool" then
        self.model:setSelectedTool("rock")
    elseif element == "rake_tool" then
        self.model:setSelectedTool("rake")
    elseif element == "ambient_toggle" then
        if self.ambient then self.ambient:toggle() end
    elseif element == "palette_toggle" then
        self.model:cyclePalette()
    elseif element == "dof_toggle" then
        self.model:toggleDepthOfField()
    elseif element == "floating_toggle" then
        self.model:toggleFloating()
    elseif element == "clear_patterns" then
        self:stopAmbient()
        self.model:clearRakePattern()
    elseif element == "generate_garden" then
        self.model:newGarden()
    elseif element == "generate_rocks" then
        local count = math.min(10, self.model.rockSettings.maxRocks - #self.model.rocks)
        self.model:generateRandomRocks(count)
    elseif element == "clear_rocks" then
        self:stopAmbient()
        self.model:clearAllRocks()
    elseif element:match("^pattern_mode_") then
        local mode = element:match("^pattern_mode_(.+)")
        if mode then
            self.model:setPatternMode(mode)
        end
    elseif element:match("^rake_profile_") then
        local profileIndex = tonumber(element:match("%d+"))
        if profileIndex then
            self.model:setRakeProfile(profileIndex)
        end
    elseif element:match("^pattern_shape_") then
        local shapeIndex = tonumber(element:match("%d+"))
        if shapeIndex then
            self.model:setPatternShape(shapeIndex)
        end
    elseif element:match("^rock_material_") then
        local materialIndex = tonumber(element:match("%d+"))
        if materialIndex then
            self.model:setRockMaterial(materialIndex)
        end
    elseif element == "sand_shader_toggle" then
        self.model:toggleSandShader()
    elseif element == "rock_shader_toggle" then
        self.model:toggleRockShader()
    elseif element == "iso_toggle" then
        self.view:toggleIsometric()
    elseif sliderSetters[element] then
        -- The day cycle moves the sun; taking the sun by hand stops it.
        if element == "sun_angle_slider" or element == "sun_height_slider" then
            self:stopAmbient()
        end
        -- Jump to the click point, then keep following the mouse while held.
        self.model:setDraggingSlider(element)
        self:handleSliderDrag(element, x)
    end
end

-- The slider's position and range come from the view's layout, so moving a
-- slider in the sidebar never needs a matching change here.
function GardenController:handleSliderDrag(sliderType, mouseX)
    local setter = sliderSetters[sliderType]
    local widget = self.view:getWidget(sliderType, self.model)
    if not setter or not widget then return end
    local value = UI.getSliderValue(mouseX, widget.x, widget.w, widget.min, widget.max)
    self.model[setter](self.model, value)
end

return GardenController