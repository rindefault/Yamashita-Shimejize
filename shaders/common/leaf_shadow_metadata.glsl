#ifndef YS_LEAF_SHADOW_METADATA_GLSL
#define YS_LEAF_SHADOW_METADATA_GLSL

// Both caster and receiver use the current camera-relative origin. Keeping
// only its fractional phase avoids adding large absolute world coordinates.
// The inward offset selects the leaf voxel, not the neighbour across its face.
vec3 getLeafShadowCell(vec3 playerPosition, vec3 worldNormal) {
   return floor(playerPosition + fract(cameraPosition) - worldNormal * 0.015);
}

vec3 getLeafShadowCellColor(vec3 cell) {
   // The receiver must also require a short depth gap: these three UNORM8
   // coordinates intentionally repeat every 256 blocks.
   return mod(cell, 256.0) / 255.0;
}

bool isLeafShadowAxisNormal(vec3 normalizedWorldNormal) {
   vec3 axisWeight = abs(normalizedWorldNormal);
   return max(max(axisWeight.x, axisWeight.y), axisWeight.z) > 0.999;
}

#endif
