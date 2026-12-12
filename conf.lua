-- LÖVE reads this before main.lua; window settings live here.
function love.conf(t)
    t.identity = "zen_garden_generator"
    t.version = "11.5"
    t.window.title = "Zen Garden Generator"
    t.window.width = 1060  -- 800 garden + 230 sidebar + margins
    t.window.height = 768
end
