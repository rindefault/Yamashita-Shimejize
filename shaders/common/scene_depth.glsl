#ifndef YS_SCENE_DEPTH_GLSL
#define YS_SCENE_DEPTH_GLSL

// Fast scalar eye-depth linearization from 24/32-bit hardware depth (exact for
// standard perspective projections where projInv[0..1].w == 0).
float linearizePerspectiveDepth(float depth, mat4 projInv) {
    return -projInv[3][2] / (projInv[2][3] * (depth * 2.0 - 1.0) + projInv[3][3]);
}

#if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
#ifndef YS_DH_DEPTH_UNIFORMS
#define YS_DH_DEPTH_UNIFORMS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjectionInverse;
#endif

float dhLinearZ(float dhDepth) {
    return linearizePerspectiveDepth(dhDepth, dhProjectionInverse);
}

vec3 dhViewPosFromZ(ivec2 coord, float zPos, vec2 invSize) {
    vec2 ndc = (vec2(coord) + 0.5) * (2.0 * invSize) - 1.0;
    return vec3(
        (dhProjectionInverse[0][0] * ndc.x + dhProjectionInverse[3][0]) * zPos,
        (dhProjectionInverse[1][1] * ndc.y + dhProjectionInverse[3][1]) * zPos,
        -zPos
    );
}

bool reconstructDhViewPos(vec2 uv, float dhDepth, out vec3 viewPos) {
    vec4 clip = vec4(uv * 2.0 - 1.0, dhDepth * 2.0 - 1.0, 1.0);
    vec4 view = dhProjectionInverse * clip;
    if (abs(view.w) <= 1e-6) {
        viewPos = vec3(0.0);
        return false;
    }
    viewPos = view.xyz / view.w;
    return true;
}
#endif

// True only when neither native opaque geometry nor Distant Horizons LODs occupy uv.
bool isSceneSky(vec2 uv, float opaqueDepth) {
    if (opaqueDepth < 1.0) return false;
    #if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
        if (texture2D(dhDepthTex0, uv).r < 1.0) return false;
    #endif
    return true;
}

#ifdef YS_SCENE_DEPTH_RESOLVE
// Resolve nearest eye-space position across native depth and Distant Horizons LODs.
void resolveNearestScene(vec2 uv, float vanillaDepth, out vec3 viewPos, out float linearDist, out bool hasGeometry, out bool isDh) {
    hasGeometry = vanillaDepth < 1.0;
    isDh = false;
    vec4 clip = vec4(uv * 2.0 - 1.0, hasGeometry ? (vanillaDepth * 2.0 - 1.0) : 1.0, 1.0);
    vec4 view = gbufferProjectionInverse * clip;
    viewPos = view.xyz / view.w;
    linearDist = hasGeometry ? length(viewPos) : 1e20;
    #if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
        float dhDepth = texture2D(dhDepthTex0, uv).r;
        if (dhDepth < 1.0) {
            vec3 dhViewPos;
            if (reconstructDhViewPos(uv, dhDepth, dhViewPos)) {
                float dhDist = length(dhViewPos);
                if (dhDist < linearDist) {
                    viewPos = dhViewPos;
                    linearDist = dhDist;
                    hasGeometry = true;
                    isDh = true;
                }
            }
        }
    #endif
}
#endif

#endif
