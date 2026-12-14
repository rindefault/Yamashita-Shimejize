#version 330 compatibility
#define YS_GLSL_MODERN

#define OVERWORLD
#include "/shader.h"
#include "/common/cloud_tile_route.glsl"

#ifdef YS_CLOUD_TILE_AVAILABLE
uniform int isEyeInWater;
uniform float viewWidth;
uniform float viewHeight;
#include "/common/cloud_tile_grid.glsl"
#endif

void main() {
    gl_Position = ftransform();
    #ifdef YS_CLOUD_TILE_AVAILABLE
        // The only consumer skips the cloud mask whenever the camera is immersed.
        if (isEyeInWater != 0) {
            gl_Position = vec4(2.0, 2.0, 0.0, 1.0);
            return;
        }
        vec2 grid = vec2(getCloudTileGrid(vec2(viewWidth, viewHeight)));
        vec2 scale = grid / vec2(CLOUD_TILE_CAPACITY);
        gl_Position.xy = (gl_Position.xy + gl_Position.ww) * scale - gl_Position.ww;
    #endif
}
