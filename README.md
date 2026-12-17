# Zen Garden Generator

A small LÖVE (Love2D) sketch for building karesansui-style sand gardens, and for
learning how GLSL shaders work. The goal is an ambient generator that composes,
rakes and lights a garden by itself.

## Run

Install [LÖVE 11.5](https://love2d.org), then from this folder:

```sh
/Applications/love.app/Contents/MacOS/love .
```

## Controls

The app opens in ambient mode: a garden composes itself, rakes itself and
changes with the time of day. Controls start hidden; press **Tab** to show
or hide the panels. The hint along the bottom fades after a few seconds.

| Key | Action |
| --- | --- |
| Space | Pause or resume ambient mode (also the **Living** button) |
| - / = | Ambient speed down / up (1/4x to 16x) |
| F11, Cmd+F or Alt+Enter | Fullscreen on or off |
| O | Show or hide the floating islands |
| P | Switch palette: Reference (cream sand, dark stone, dark backdrop) or Classic |
| B | Focus blur (depth of field) on or off |
| N | New garden from a random seed |
| [ / ] | Previous / next seed |
| Tab | Show or hide the controls |
| F5 | Reload shaders from disk (edit a `.frag`, press F5, see it) |
| H | Show the raw height map (red = sand surface, green = rocks) |
| V | Switch between the 3D and top-down views |
| Up / Down | Tilt the 3D camera higher or lower (6° to 60°, default 20°) |
| Left / Right | Walk the camera around the garden |
| L | Scenery behind the garden on or off |
| R / K | Rock tool / rake tool (editing the garden pauses ambient mode) |
| Click, drag, right-click | Place, move, delete a rock (rock tool) |
| F / S | Rake mode: freehand, shape stamp (progressive is in the sidebar) |
| G | Scatter up to 10 random rocks onto the current garden |
| C | Clear rake patterns |
| X | Clear all rocks |
| 1 / 2 | Rock size down / up |
| 3 / 4 | Max rocks down / up |
| 5 / 6 | Min rock spacing down / up |
| 7 / 8 | Edge padding down / up |
| Esc | Quit |

## Generated gardens

The app opens on a garden composed from a random seed; the seed is shown at
the bottom left. `src/utils/GardenGenerator.lua` builds it:

- Rocks come in groups of 1, 3 or 5, each with one large main rock and
  smaller companions at uneven angles. Groups sit near rule-of-thirds points,
  at least 240 px apart, leaving open sand.
- Rings of raking ripple out around each group.
- Parallel lines fill the rest. Depending on the seed they either stop at the
  outer ring (traditional) or flow around it.
- A few islands float above the sand, in groups of up to three. The main one
  always carries a bonsai; the others get a tree, a few shrubs or a jagged
  rock. They're placed in the open spaces the sand groups leave, judged both
  on the ground and where they appear on screen, so they rarely hide a sand
  group, and tall trees stay over the board.

The same seed always gives the same garden. The **Chaos** slider (Tools
section) loosens the rules: placement drifts, even-sized groups appear,
sizes vary more and flowing lines become likelier. Moving it regenerates the
current seed, so you can watch the rules loosen. **New** in the sidebar does
the same as N.

## Ambient mode

`src/controllers/AmbientController.lua` takes each garden through a cycle:

1. **Rising**: rocks rise out of flat sand; floating islands drift down.
2. **Raking**: a rake draws each group's rings, inside out, then the
   lines, back and forth. It lifts over rings and rocks it mustn't disturb.
   The route comes from the generator (`src/utils/Toolpath.lua`).
3. **Resting**: the finished garden stays for a while.
4. **Smoothing**: the back of the rake smooths the sand flat.
5. **Sinking**: rocks sink away, and a new seed starts the cycle again.

At normal speed raking takes about two minutes and a full cycle about four.
Meanwhile `src/utils/DayCycle.lua` moves the sun across the sky. The sun
rises on the left, passes behind the garden at noon and sets on the right.
At night the garden takes on a cool moonlit palette.

## Look

`src/utils/Palette.lua` holds the colour sets. **Reference** (the default)
follows a reference image: pale cream sand, charcoal stone, warm sepia
shadows and a dark backdrop with a vignette. **Classic** is the original
warmer sand, grey granite and sky gradient. P or the palette button in the
Render section switches.

In the 3D view the garden stands in a misty canyon (`src/utils/Backdrop.lua`,
`shaders/backdrop.frag`), generated from the garden's seed: layers of cliff
walls either side of a gap straight ahead, paler with distance, with pines on
their ledges and tops, sometimes walkways strung across, and usually a
pagoda at the far end. Mist pools low and drifts slowly. It's a painted
panorama all the way round, lit and coloured for the time of day, so walking
the camera round pans across it and the sun glows through the gap. L turns
it off, back to the plain backdrop.

In the 3D view the frame is drawn offscreen with its depth buffer,
then `shaders/post.frag` blurs whatever is nearer or further than the middle
of the garden, like a camera lens focused there, and darkens the corners.
B or **Focus blur** turns the blur off. A full day takes 12
minutes. The time, seed and phase show in the bottom hint.

## How the sand is drawn

1. `HeightMap.lua` draws every rake stroke and rock into an offscreen canvas:
   ridges and grooves in the red channel, rock domes in the green channel. It
   is then blurred so grooves have rounded profiles. In ambient mode the
   unblurred canvas is kept, so a few grooves can be added behind the rake
   each frame.
2. `shaders/sand.frag` draws that canvas. Per pixel it adds grain, shades the
   slope against the sun, darkens groove troughs (they see less sky than the
   crests), and steps toward the sun to find shadows, including shadows cast
   by floating islands. It also darkens the sand slightly under an island,
   where it blocks part of the sky. Sky light takes the palette's shadow
   tint, so shade comes out warm in the Reference palette.
3. `shaders/rock.frag` draws each rock, lit from the same sun using the rock
   domes in the height map.
4. For the 3D view (the default), that finished top-down image is wrapped
   over a grid mesh, and `shaders/iso.vert` lifts each grid point by the
   height map so rocks stand up. The camera (`src/utils/IsoView.lua`)
   stands at the garden's front edge, 20° above the horizon, close enough
   for strong perspective, so the sand runs past the sides of the frame and
   the scenery fills the top, like a photo taken standing there. It's one 4x4 matrix that the vertex
   shaders multiply each point by; Lua uses the same maths to place the rake
   and to map clicks back to the sand.
   `shaders/iso.frag` then lights the rocks per pixel from the height map's
   slope, with sky and sand-bounce light, since their sides barely exist in
   the top-down image. Clicks are mapped back to the ground plane, so editing
   works in either view.

5. Floating islands can't live in a height map because they have an
   underside, so each is a real 3D mesh built in `src/utils/Island.lua`: a
   rounded slab of sand with dunes, a short rock side, an underside that
   tapers down to hanging points, and a tree (a tapering trunk and branches
   with clumps of leaf blobs), shrubs or a rock spire on top. Each vertex
   records its material and some baked shading. `shaders/float.vert` places
   the mesh in either view and writes depth, so islands and ground rocks
   hide each other correctly. `shaders/float.frag` lights it and textures
   each material, adding raked rings to the sand on top.
   `src/utils/FloatingRocks.lua` caches the meshes and draws them, and
   `shaders/floatmap.frag` draws the islands from straight above into a
   "float map" of each spot's lowest and highest point, which the sand
   shader reads for their shadows.

The height map is rebuilt only when the garden changes, and the sand is relit
only when the light changes. In ambient mode the light changes every frame,
which costs about 2 ms. Sun Angle and Sun Height are in the Render section of
the sidebar; moving them pauses the day cycle.

In shape mode, the Topographic stamp draws rings around the rock nearest the
click; the Contour Spacing slider sets the gap between rings.

## Layout

- `main.lua`, `conf.lua`: LÖVE entry points and window settings
- `src/models/GardenModel.lua`: rocks, rake strokes, settings
- `src/views/GardenView.lua`: drawing and the control panels
- `src/controllers/GardenController.lua`: mouse and keyboard input
- `src/controllers/AmbientController.lua`: the self-raking cycle and the clock
- `src/utils/Renderer.lua`: loads shaders and draws sand and rocks
- `src/utils/HeightMap.lua`: builds the height map the shaders read
- `src/utils/IsoView.lua`: 3D camera, garden mesh, projection and mouse mapping
- `src/utils/GardenGenerator.lua`: composes a garden from a seed
- `src/utils/Toolpath.lua`: the rake's route through a generated garden
- `src/utils/DayCycle.lua`: sun, moon and colours by time of day
- `src/utils/FloatingRocks.lua`: floating island mesh cache, drawing and shadow map
- `src/utils/Island.lua`: builds an island mesh (slab, underside, tree, shrubs, spire)
- `src/utils/Palette.lua`: colour sets
- `src/utils/Backdrop.lua`: the generated canyon scenery
- `src/utils/RakePatterns.lua`: rake line shapes and cutting lines around rocks
- `src/utils/PathGenerator.lua`: your earlier toolpath experiment, not used
- `shaders/*.frag`: sand, rock and blur fragment shaders
- `shaders/iso.vert`, `shaders/iso.frag`: raise the garden mesh, project it and light its rocks
- `shaders/float.vert`, `float.frag`, `floatmap.frag`: floating islands and their shadows
- `shaders/post.frag`: depth of field and vignette over the finished frame
- `shaders/backdrop.frag`: colours, lights and hazes the scenery
