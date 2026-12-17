// Vertex shader for floating islands. Unlike the sand, which is a flat sheet
// pushed up by the height map, an island is a real 3D mesh built in
// Island.lua, with a position, a normal and a material ("kind") per vertex.
//
// Each vertex is placed in garden coordinates (x right, y down, z up). In
// the 3D view it is projected through the camera, exactly as iso.vert does
// for the sand, and its distance from the camera becomes its depth, so the
// GPU's depth test sorts islands and ground rocks out per pixel. In the
// top-down view (used for the shadow map too) z is dropped and height is
// the depth instead: higher = nearer.

attribute vec3 VertexNormal;   // custom per-vertex values, set in the mesh
attribute float VertexKind;    // 0 sand, 1 rock, 2 bark, 3 leaves

uniform vec3 rockOrigin;       // where the island's centre is, in garden coords
uniform float isoMode;         // 1 = 3D view, 0 = top-down
uniform mat4 cameraMatrix;     // see IsoView:buildMatrix
uniform float depthNear;       // must match iso.vert
uniform float depthFar;
uniform float depthRange;      // top-down: largest height expected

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

    if (isoMode > 0.5) {
        vec4 c = cameraMatrix * vec4(world, 1.0);
        vec4 pos = transform_projection * vec4(c.xy / c.w, 0.0, 1.0);
        pos.z = 2.0 * clamp((c.z - depthNear) / (depthFar - depthNear), 0.0, 1.0) - 1.0;
        return pos;
    }
    vec4 pos = transform_projection * vec4(world.xy, 0.0, 1.0);
    // Clip-space depth runs -1 (near) to 1 (far).
    pos.z = 1.0 - 2.0 * clamp(world.z / depthRange, 0.0, 1.0);
    return pos;
}
