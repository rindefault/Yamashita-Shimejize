#ifndef YS_EMISSIVE_OCCUPANCY_GLSL
#define YS_EMISSIVE_OCCUPANCY_GLSL

// An exact zero certificate, not an intensity approximation. The producer ORs
// current opaque colortex2 RG into 64x64 source tiles stored at MAIN4's origin.
// Only positivity is observed. The guarded loader binds level-zero LINEAR:
// a tile boundary tests both neighbours without averaging away a weak source.
vec2 getEmissiveSourcePresence(vec2 coord, vec2 resolution) {
    vec2 fullResolution = max(resolution, vec2(1.0));
    vec2 receiverPixel = coord * fullResolution;
    // Largest heat plume is 53.46 pixels in any quality/orientation; the
    // largest configured colour ring is 30. Keep 56 plus one filter texel.
    vec2 lowPixel = clamp(floor(receiverPixel - 57.0), vec2(0.0), fullResolution - 1.0);
    vec2 highPixel = clamp(floor(receiverPixel + 57.0), vec2(0.0), fullResolution - 1.0);
    vec2 lowTile = floor(lowPixel / 64.0);
    vec2 highTile = floor(highPixel / 64.0);
    // At most three tiles per axis. The first boundary covers low and low+1;
    // the last centre covers high. A single tile collapses both to its centre.
    vec2 first = min(lowTile + vec2(1.0), highTile + vec2(0.5)) / fullResolution;
    vec2 last = (highTile + vec2(0.5)) / fullResolution;
    vec2 sourcePresence = texture2D(colortex4, first).rg;
    if (sourcePresence.r > 0.0 && sourcePresence.g > 0.0) return sourcePresence;
    sourcePresence = max(sourcePresence, texture2D(colortex4, vec2(last.x, first.y)).rg);
    if (sourcePresence.r > 0.0 && sourcePresence.g > 0.0) return sourcePresence;
    sourcePresence = max(sourcePresence, texture2D(colortex4, vec2(first.x, last.y)).rg);
    if (sourcePresence.r > 0.0 && sourcePresence.g > 0.0) return sourcePresence;
    return max(sourcePresence, texture2D(colortex4, last).rg);
}

#endif
