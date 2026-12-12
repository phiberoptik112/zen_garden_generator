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

Controls start hidden. Press **Tab** to show or hide the panels.

| Key | Action |
| --- | --- |
| N | New garden from a random seed |
| [ / ] | Previous / next seed |
| Tab | Show or hide the controls |
| F5 | Reload shaders from disk (edit a `.frag`, press F5, see it) |
| H | Show the raw height map (red = sand surface, green = rocks) |
| V | Switch between isometric and top-down views |
| R / K | Rock tool / rake tool |
| Click, drag, right-click | Place, move, delete a rock (rock tool) |
| F / P / S | Rake mode: freehand, progressive, shape stamp |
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

The same seed always gives the same garden. The **Chaos** slider (Tools
section) loosens the rules: placement drifts, even-sized groups appear,
sizes vary more and flowing lines become likelier. Moving it regenerates the
current seed, so you can watch the rules loosen. **New** in the sidebar does
the same as N.

## How the sand is drawn

1. `HeightMap.lua` draws every rake stroke and rock into an offscreen canvas:
   ridges and grooves in the red channel, rock domes in the green channel. It
   is then blurred so grooves have rounded profiles.
2. `shaders/sand.frag` draws that canvas. Per pixel it adds grain, shades the
   slope against the sun, and steps toward the sun to find shadows.
3. `shaders/rock.frag` draws each rock, lit from the same sun using the rock
   domes in the height map.
4. For the isometric view (the default), that finished top-down image is
   wrapped over a grid mesh, and `shaders/iso.vert` lifts each grid point by
   the height map so rocks stand up (`src/utils/IsoView.lua`).
   `shaders/iso.frag` then lights the rocks per pixel from the height map's
   slope, with sky and sand-bounce light, since their sides barely exist in
   the top-down image. Clicks are mapped back to the ground plane, so editing
   works in either view.

The height map and sand are only rebuilt when the garden or a sand setting
changes. Sun Angle and Sun Height are in the Render section of the sidebar.

In shape mode, the Topographic stamp draws rings around the rock nearest the
click; the Contour Spacing slider sets the gap between rings.

## Layout

- `main.lua`, `conf.lua`: LÖVE entry points and window settings
- `src/models/GardenModel.lua`: rocks, rake strokes, settings
- `src/views/GardenView.lua`: drawing and the control panels
- `src/controllers/GardenController.lua`: mouse and keyboard input
- `src/utils/Renderer.lua`: loads shaders and draws sand and rocks
- `src/utils/HeightMap.lua`: builds the height map the shaders read
- `src/utils/IsoView.lua`: isometric mesh, projection and mouse mapping
- `src/utils/GardenGenerator.lua`: composes a garden from a seed
- `src/utils/RakePatterns.lua`: rake line shapes and cutting lines around rocks
- `src/utils/PathGenerator.lua`: toolpath helpers, kept for the self-raking animation
- `shaders/*.frag`: sand, rock and blur fragment shaders
- `shaders/iso.vert`, `shaders/iso.frag`: raise the isometric mesh and light its rocks
