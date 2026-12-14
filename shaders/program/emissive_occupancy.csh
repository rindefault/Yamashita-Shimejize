// Exact current-frame source-presence bits, not average strengths or colour.
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(0.25, 0.25);
layout(rgba8) writeonly uniform image2D colorimg4;
uniform sampler2D colortex2;
uniform float viewWidth;
uniform float viewHeight;
uniform int isEyeInWater;
shared uint occupiedBits;

void writeEmissiveOccupancyTile(vec4 occupancyValue) {
    ivec2 sourceSize = ivec2(viewWidth, viewHeight);
    ivec2 atlasSize = (sourceSize + ivec2(63)) / 64;
    ivec2 tile = ivec2(gl_WorkGroupID.xy);
    imageStore(colorimg4, tile, occupancyValue);
    // A centre UV can round toward its adjacent texel under LINEAR filtering.
    // Every reachable neighbour is this frame's atlas or this explicit zero
    // border. Last-row/column lane zero owns each border texel exactly once.
    bool lastColumn = tile.x == atlasSize.x - 1;
    bool lastRow = tile.y == atlasSize.y - 1;
    bool borderX = atlasSize.x < sourceSize.x;
    bool borderY = atlasSize.y < sourceSize.y;
    if (lastColumn && borderX)
        imageStore(colorimg4, ivec2(atlasSize.x, tile.y), vec4(0.0));
    if (lastRow && borderY)
        imageStore(colorimg4, ivec2(tile.x, atlasSize.y), vec4(0.0));
    if (lastColumn && lastRow && borderX && borderY)
        imageStore(colorimg4, atlasSize, vec4(0.0));
}

void main() {
    // Uniform across every lane: all skip together, before any shared barrier.
    if (!isColoredLightingActive() && !isLocalHeatActive(isEyeInWater)) {
        if (gl_LocalInvocationIndex == 0u) {
            writeEmissiveOccupancyTile(vec4(0.0));
        }
        return;
    }
    if (gl_LocalInvocationIndex == 0u) occupiedBits = 0u;
    memoryBarrierShared();
    barrier();

    ivec2 sourceSize = ivec2(viewWidth, viewHeight);
    ivec2 sourceOrigin = ivec2(gl_WorkGroupID.xy) * 64
                      + ivec2(gl_LocalInvocationID.xy);
    uint localBits = 0u;
    for (int sampleIndex = 0; sampleIndex < 16; ++sampleIndex) {
        // One 16x16 coalesced patch per iteration, covering all 64x64 inputs.
        ivec2 sourceTexel = sourceOrigin
                         + ivec2(sampleIndex & 3, sampleIndex >> 2) * 16;
        if (all(lessThan(sourceTexel, sourceSize))) {
            vec2 sourceMask = texelFetch(colortex2, sourceTexel, 0).rg;
            if (sourceMask.r > 0.0) localBits |= 1u;
            if (sourceMask.g > 0.0) localBits |= 2u;
        }
        if (localBits == 3u) break;
    }
    if (localBits != 0u) atomicOr(occupiedBits, localBits);
    memoryBarrierShared();
    barrier();

    if (gl_LocalInvocationIndex == 0u) {
        writeEmissiveOccupancyTile(vec4(float((occupiedBits & 1u) != 0u),
                                      float((occupiedBits & 2u) != 0u), 0.0, 0.0));
    }
}
