-- LÖVE reads this before main.lua; window settings live here.
function love.conf(t)
    t.identity = "zen_garden_generator"
    t.version = "11.5"
    t.window.title = "Zen Garden Generator"
    t.window.width = 1060  -- 800 garden + 230 sidebar + margins
    t.window.height = 768
    t.window.resizable = true
    t.window.minwidth, t.window.minheight = 640, 480
    -- A depth buffer, so floating rocks and ground rocks hide each other
    -- correctly in the iso view.
    t.window.depth = 24
end
