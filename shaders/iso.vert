// Vertex shader for the isometric view: lifts each point of the garden mesh by
// the height map, so rocks stand up out of the sand.
//
// A vertex shader runs once per corner (vertex) of a mesh, not once per pixel.
// It decides where on screen that corner goes; the GPU then fills the
// triangles in between and runs the pixel shader for each pixel.
//
// The mesh is laid out in garden coordinates (x right, y down). LÖVE's current
// transform, set from IsoView.lua, turns garden coordinates into the isometric
// view. In that view, moving a point by (-1, -1) in garden units moves it
// straight up the screen, so raising a point by z is just p -= (z, z).

uniform Image heightMap;   // same map the sand shader reads
uniform float sandDepth;   // pixels of height for the red channel's 0..1 range
uniform float rockHeight;  // pixels of height for green = 1
uniform float heightScale; // exaggerate (>1) or flatten (<1) the relief
uniform float depthRange;  // scales depth; must match float.vert

varying float vHeight;     // passed on to iso.frag; interpolated across triangles

vec4 position(mat4 transform_projection, vec4 vertex_position) {
    vec4 h = Texel(heightMap, VertexTexCoord.xy);
    float z = ((h.r - 0.5) * sandDepth + h.g * rockHeight) * heightScale;
    vHeight = z;
    // Depth for the depth test against floating rocks: see float.vert.
    float nearness = vertex_position.x + vertex_position.y + z;
    vertex_position.xy -= vec2(z, z);
    vec4 pos = transform_projection * vertex_position;
    pos.z = 1.0 - 2.0 * clamp(nearness / depthRange, 0.0, 1.0);
    return pos;
}
