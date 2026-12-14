#ifndef YS_VOLUME_DH_DEPTH_GLSL
#define YS_VOLUME_DH_DEPTH_GLSL

#include "/common/scene_depth.glsl"

// Bound open-air volume integration and bilateral resolve by nearest visible
// surface across native and Distant Horizons geometry.
float applyVolumeDhEndDistance(vec2 coord, float nativeDepth, float nativeDistance) {
    #if defined(YS_VOLUME_DH_DEPTH) && defined(DISTANT_HORIZONS) && defined(OVERWORLD)
    if (isEyeInWater == 0) {
        float dhDepth = texture2D(dhDepthTex0, coord).r;
        if (dhDepth < 1.0) {
            vec3 dhView;
            if (reconstructDhViewPos(coord, dhDepth, dhView)) {
                float dhDist = length(dhView);
                float baseDist = nativeDepth < 1.0 ? nativeDistance : 1e20;
                if (dhDist < baseDist) return dhDist;
            }
        }
    }
    #endif
    return nativeDistance;
}

#endif
