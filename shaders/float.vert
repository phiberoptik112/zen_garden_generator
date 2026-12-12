// Vertex shader for floating islands. Unlike the sand, which is a flat sheet
// pushed up by the height map, an island is a real 3D mesh built in
// Island.lua, with a position, a normal and a material ("kind") per vertex.
//
// Each vertex is placed in garden coordinates (x right, y down, z up), then
// drawn the same way as the iso view's sand: raising by z moves a point by
// (-z, -z) before LÖVE's iso transform. In the top-down view z is ignored.
//
// Depth: rocks can hide one another and ground rocks can hide them. Nearer
// the viewer means bigger x + y + z in the iso view (the camera looks along
// (-1, -1, -1)), or bigger z from straight above. That is written as the
// vertex's depth so the GPU's depth test sorts it out per pixel.

attribute vec3 VertexNormal;   // custom per-vertex values, set in the mesh
attribute float VertexKind;    // 0 sand, 1 rock, 2 bark, 3 leaves

uniform vec3 rockOrigin;       // where the rock's centre is, in garden coords
uniform float isoMode;         // 1 = iso view, 0 = top-down
uniform float depthRange;      // largest x + y + z expected, to scale depth

varying vec3 vNormal;
varying vec3 vWorld;           // garden position of this point
varying vec3 vLocal;           // position relative to the island's centre
varying float vKind;

vec4 position(mat4 transform_projection, vec4 vertex_position) {
    vec3 world = rockOrigin + vertex_position.xyz;
    vNormal = VertexNormal;
    vKind = VertexKind;
    vWorld = world;
    vLocal = vertex_position.xyz;

    vec2 xy = world.xy - isoMode * vec2(world.z, world.z);
    vec4 pos = transform_projection * vec4(xy, 0.0, 1.0);
    float nearness = mix(world.z, world.x + world.y + world.z, isoMode);
    // Clip-space depth runs -1 (near) to 1 (far).
    pos.z = 1.0 - 2.0 * clamp(nearness / depthRange, 0.0, 1.0);
    return pos;
}
