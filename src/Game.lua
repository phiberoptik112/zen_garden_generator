local GardenController = require('src/controllers/GardenController')
local GardenView = require('src/views/GardenView')
local GardenModel = require('src/models/GardenModel')
local AmbientController = require('src/controllers/AmbientController')

local Game = {}

function Game:load()
    self.model = GardenModel:new()
    self.view = GardenView:new()
    self.ambient = AmbientController:new(self.model)
    self.controller = GardenController:new(self.model, self.view, self.ambient)
    
    -- Ambient first: open on a freshly composed garden that rakes itself.
    self.ambient:start()
    self.model:newGarden()
end

function Game:resize(w, h)
    self.view:onResize()
end

function Game:update(dt)
    self.controller:update(dt)
end

function Game:draw()
    self.view:draw(self.model)
end

function Game:mousepressed(x, y, button, istouch, presses)
    self.controller:mousepressed(x, y, button, istouch, presses)
end

function Game:mousereleased(x, y, button, istouch, presses)
    self.controller:mousereleased(x, y, button, istouch, presses)
end

function Game:mousemoved(x, y, dx, dy, istouch)
    self.controller:mousemoved(x, y, dx, dy, istouch)
end

function Game:keypressed(key)
    self.controller:keypressed(key)
end

return Game