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
| Tab | Show or hide the controls |
| R / K | Rock tool / rake tool |
| Click, drag, right-click | Place, move, delete a rock (rock tool) |
| F / P / S | Rake mode: freehand, progressive, shape stamp |
| G | Scatter up to 10 random rocks |
| C | Clear rake patterns |
| X | Clear all rocks |
| 1 / 2 | Rock size down / up |
| 3 / 4 | Max rocks down / up |
| 5 / 6 | Min rock spacing down / up |
| 7 / 8 | Edge padding down / up |
| Esc | Quit |

In shape mode, the Topographic stamp draws rings around the rock nearest the
click; the Contour Spacing slider sets the gap between rings.

## Layout

- `main.lua`, `conf.lua`: LÖVE entry points and window settings
- `src/models/GardenModel.lua`: rocks, rake strokes, settings
- `src/views/GardenView.lua`: drawing and the control panels
- `src/controllers/GardenController.lua`: mouse and keyboard input
- `src/utils/Renderer.lua`: loads shaders and draws sand and rocks
- `src/utils/RakePatterns.lua`: rake line shapes and cutting lines around rocks
- `src/utils/PathGenerator.lua`: automatic patterns, not wired in yet
- `shaders/*.frag`: sand and rock fragment shaders
