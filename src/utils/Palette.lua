-- Colour sets for the whole garden. P switches between them.
--
--   reference  pale cream sand, charcoal stone, warm sepia shadows and a dark
--              backdrop with a vignette (after the reference image)
--   classic    the original warmer sand, grey granite and the sky gradient
--
-- Each set gives:
--   sand          base sand colour before lighting
--   shadowTint    colour of the sky light that fills shadows; below 1 in blue
--                 makes shadows warm instead of grey
--   rocks         base colour per rock material
--   bark, leaf    for the trees on floating islands
--   backdrop      top and bottom of the background gradient, or nil to use
--                 the day cycle's sky colours (with scenery off, or top-down)
--   scenery       colours for the canyon behind the garden (Backdrop.lua):
--                 sky high up, mist at the horizon, cliff rock, pine
--                 foliage, structures (pagoda, walkways) and the sandy floor
--   vignette      how much the corners of the frame darken, 0..1
local Palette = {}

Palette.order = {"reference", "classic"}

Palette.sets = {
    reference = {
        name = "Reference",
        sand = {0.96, 0.93, 0.86},
        shadowTint = {0.86, 0.74, 0.62},
        rocks = {
            granite = {0.12, 0.11, 0.10},
            sandstone = {0.42, 0.36, 0.29},
            marble = {0.86, 0.85, 0.81},
            slate = {0.15, 0.15, 0.17},
        },
        bark = {0.16, 0.13, 0.11},
        leaf = {0.45, 0.70, 0.21},
        backdrop = {{0.035, 0.03, 0.025}, {0.15, 0.13, 0.10}},
        scenery = {
            sky = {0.46, 0.54, 0.60}, mist = {0.80, 0.83, 0.84},
            rock = {0.30, 0.31, 0.31}, foliage = {0.10, 0.15, 0.11},
            structure = {0.12, 0.12, 0.13}, floor = {0.86, 0.84, 0.78},
        },
        vignette = 0.4,
    },
    classic = {
        name = "Classic",
        sand = {0.9, 0.85, 0.7},
        shadowTint = {1, 1, 1},
        rocks = {
            granite = {0.5, 0.5, 0.5},
            sandstone = {0.8, 0.7, 0.5},
            marble = {0.9, 0.9, 0.9},
            slate = {0.3, 0.3, 0.4},
        },
        bark = {0.30, 0.22, 0.15},
        leaf = {0.38, 0.55, 0.22},
        backdrop = nil,
        scenery = {
            sky = {0.40, 0.55, 0.78}, mist = {0.85, 0.84, 0.80},
            rock = {0.42, 0.38, 0.33}, foliage = {0.16, 0.24, 0.12},
            structure = {0.22, 0.16, 0.12}, floor = {0.86, 0.80, 0.66},
        },
        vignette = 0,
    },
}

function Palette.get(name)
    return Palette.sets[name] or Palette.sets.reference
end

-- The set after `name`, for cycling with a key.
function Palette.next(name)
    for i, id in ipairs(Palette.order) do
        if id == name then
            return Palette.order[i % #Palette.order + 1]
        end
    end
    return Palette.order[1]
end

-- Point the renderer at a set: sand colour, shadow tint, rock colours.
function Palette.apply(renderer, name)
    local set = Palette.get(name)
    renderer.palette = set
    renderer.sandParams.sandColor = set.sand
    renderer.shadowTint = set.shadowTint
    for id, color in pairs(set.rocks) do
        if renderer.rockMaterials[id] then
            renderer.rockMaterials[id].color = color
        end
    end
end

return Palette
