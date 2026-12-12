// Vertex shader for the 3D view: lifts each point of the garden mesh by the
// height map, so rocks stand up out of the sand, then projects it through
// the camera (IsoView.lua).
//
// A vertex shader runs once per corner (vertex) of a mesh, not once per pixel.
// It decides where on screen that corner goes; the GPU then fills the
// triangles in between and runs the pixel shader for each pixel.
//
// The mesh is laid out in garden coordinates (x right, y down) with z as
// height. cameraMatrix turns a garden point into c, where c.xy / c.w is its
// screen position in pixels and c.z its distance from the camera. Dividing
// by c.w is what gives perspective: c.w grows with distance, so far things
// shrink. The screen position then goes through LÖVE's usual
// transform_projection, which maps pixels to the window (or a canvas).

uniform Image heightMap;   // same map the sand shader reads
uniform float sandDepth;   // pixels of height for the red channel's 0..1 range
uniform float rockHeight;  // pixels of height for green = 1
uniform float heightScale; // exaggerate (>1) or flatten (<1) the relief
uniform mat4 cameraMatrix; // garden point -> screen, see IsoView:buildMatrix
uniform float depthNear;   // camera distances mapped to the depth buffer's
uniform float depthFar;    // near and far ends; must match float.vert

varying float vHeight;     // passed on to iso.frag; interpolated across triangles

vec4 position(mat4 transform_projection, vec4 vertex_position) {
    vec4 h = Texel(heightMap, VertexTexCoord.xy);
    float z = ((h.r - 0.5) * sandDepth + h.g * rockHeight) * heightScale;
    vHeight = z;
    vec4 c = cameraMatrix * vec4(vertex_position.xy, z, 1.0);
    vec4 pos = transform_projection * vec4(c.xy / c.w, 0.0, 1.0);
    // Depth for the depth test: nearer the camera = smaller. Clip-space
    // depth runs -1 (near) to 1 (far).
    pos.z = 2.0 * clamp((c.z - depthNear) / (depthFar - depthNear), 0.0, 1.0) - 1.0;
    return pos;
}
