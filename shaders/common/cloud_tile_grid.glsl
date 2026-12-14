#ifndef YS_CLOUD_TILE_GRID_GLSL
#define YS_CLOUD_TILE_GRID_GLSL

// The fixed attachment also works when the window is smaller than one tile.
// Match size.buffer.colortex13. Coarser tiles above 2560x1440 remain conservative.
const ivec2 CLOUD_TILE_CAPACITY = ivec2(320, 180);

ivec2 getCloudTileGrid(vec2 screenSize) {
    return clamp(ivec2(screenSize) / 8, ivec2(1), CLOUD_TILE_CAPACITY);
}

#endif
