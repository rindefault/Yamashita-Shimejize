#ifndef YS_CAMERA_SCENE_GLSL
#define YS_CAMERA_SCENE_GLSL

#include "/common/climate_scene.glsl"
#include "/common/camera_epoch.glsl"
#include "/common/effect_metadata_nearest.glsl"
#include "/common/scene_depth.glsl"

// After composite2, colortex3.ra contains two normalized bytes. G remains
// cloud feature coverage and B remains the final display-style weight.
// Three kind bits + thirteen logarithmic eye-depth bits fit the existing
// RGBA8 attachment. This is bounded depth quantization, not exact depth.
// Kind 7 is INVALID, including the old cloud marker (r,a)=(1,1).
const float CAMERA_SURFACE = 0.0;
const float CAMERA_WATER = 1.0;
const float CAMERA_GLASS_SURFACE = 2.0;
const float CAMERA_GLASS_WATER = 3.0;
const float CAMERA_GLASS_SKY = 4.0;
const float CAMERA_SKY = 5.0;
const float CAMERA_PROTECTED = 6.0;

struct CameraSceneSample {
    float depth;
    float viewDepth;
    float kind;
    bool valid;
};

vec2 getCameraSceneUV(vec2 uv) {
    vec2 resolution = max(vec2(viewWidth, viewHeight), vec2(1.0));
    vec2 pixel = clamp(floor(uv * resolution), vec2(0.0), resolution - 1.0);
    return (pixel + 0.5) / resolution;
}

bool isCameraSceneSky(CameraSceneSample scene) {
    return scene.kind == CAMERA_SKY || scene.kind == CAMERA_GLASS_SKY;
}

bool isCameraSceneWater(CameraSceneSample scene) {
    return scene.kind == CAMERA_WATER || scene.kind == CAMERA_GLASS_WATER;
}

bool isCameraSceneGlass(CameraSceneSample scene) {
    return scene.kind >= CAMERA_GLASS_SURFACE && scene.kind <= CAMERA_GLASS_SKY;
}

bool isCameraSceneProtected(CameraSceneSample scene) {
    return !scene.valid || scene.kind == CAMERA_PROTECTED;
}

float getCameraDepthFromDistance(float distance) {
    float safeNear = max(near, 0.0001);
    float safeFar = max(far, safeNear + 0.0001);
    return clamp((safeFar + safeNear - 2.0 * safeNear * safeFar
        / max(distance, safeNear)) / (safeFar - safeNear) * 0.5 + 0.5, 0.0, 1.0);
}

vec2 encodeCameraSceneDistance(float distance, float kind) {
    float quantized = 0.0;
    if (kind < CAMERA_GLASS_SKY) {
        float safeNear = max(near, 0.0001);
        float safeFar = max(far, safeNear + 0.0001);
        float logRange = max(log2(safeFar / safeNear), 0.0001);
        float position = clamp(log2(max(distance, safeNear) / safeNear) / logRange, 0.0, 1.0);
        quantized = 1.0 + floor(position * 8190.0 + 0.5);
    }
    float code = kind * 8192.0 + quantized;
    return vec2(floor(code / 256.0), mod(code, 256.0)) / 255.0;
}

vec2 encodeCameraSceneSample(CameraSceneSample scene) {
    if (!scene.valid) return vec2(0.0);
    // A transported decoded packet must not roundtrip through nonlinear depth
    // first: far-plane cancellation could change its selected logarithmic bin.
    return encodeCameraSceneDistance(scene.viewDepth, scene.kind);
}

CameraSceneSample decodeCameraSceneDepth(vec2 packedDepth) {
    vec2 bytes = floor(clamp(packedDepth, 0.0, 1.0) * 255.0 + 0.5);
    float code = bytes.x * 256.0 + bytes.y;
    CameraSceneSample scene;
    scene.kind = floor(code / 8192.0);
    float quantized = mod(code, 8192.0);
    scene.valid = code > 0.0 && scene.kind < 7.0
        && (scene.kind >= CAMERA_GLASS_SKY || quantized >= 1.0);
    scene.depth = 1.0;
    scene.viewDepth = max(far, near);
    if (scene.valid && scene.kind < CAMERA_GLASS_SKY) {
        float safeNear = max(near, 0.0001);
        float safeFar = max(far, safeNear + 0.0001);
        float position = (quantized - 1.0) / 8190.0;
        scene.viewDepth = safeNear * exp2(position * log2(safeFar / safeNear));
        scene.depth = getCameraDepthFromDistance(scene.viewDepth);
    }
    if (scene.kind == CAMERA_PROTECTED) {
        scene.depth = 0.0;
        scene.viewDepth = 0.0;
    }
    return scene;
}

CameraSceneSample buildCameraSceneSample(vec2 uv) {
    uv = getCameraSceneUV(uv);
    CameraSceneSample scene;
    scene.valid = true;
    scene.kind = CAMERA_SURFACE;
    float nearestDepth = texture2D(depthtex0, uv).r;
    float opaqueDepth = texture2D(depthtex1, uv).r;
    float handMask = sampleEffectHandMaskNearest(colortex2, uv);
    if (nearestDepth < 0.56 || opaqueDepth < 0.56 || handMask > 0.5) {
        scene.depth = 0.0;
        scene.viewDepth = 0.0;
        scene.kind = CAMERA_PROTECTED;
        return scene;
    }
    // The shared selector follows glass to retained water before opaque depth
    // in every dimension. Never substitute depth1 indiscriminately here.
    vec4 info = texture2D(colortex7, uv);
    VolumeSceneRay ray = getTransparentSceneRay(uv, true, info, nearestDepth, opaqueDepth);
    scene.depth = ray.depth;
    scene.viewDepth = linearizeDepthValue(scene.depth, near, far);
    bool glass = hasTranslucentFogMetadata(info) && info.y > 0.0
        && ray.frontDistance < 1e19;
    bool water = info.x > 0.99 || (glass && ray.retainedWater);
    if (scene.depth >= 1.0) {
        #if defined(DISTANT_HORIZONS) && defined(OVERWORLD)
        float dhDepth = texture2D(dhDepthTex0, uv).r;
        if (dhDepth < 1.0) {
            vec3 dhViewPos;
            if (reconstructDhViewPos(uv, dhDepth, dhViewPos)) {
                scene.viewDepth = max(-dhViewPos.z, near);
                scene.depth = getCameraDepthFromDistance(scene.viewDepth);
                scene.kind = glass ? CAMERA_GLASS_SURFACE : CAMERA_SURFACE;
                return scene;
            }
        }
        #endif
        scene.kind = glass ? CAMERA_GLASS_SKY : CAMERA_SKY;
    } else if (glass)
        scene.kind = water ? CAMERA_GLASS_WATER : CAMERA_GLASS_SURFACE;
    else if (water)
        scene.kind = CAMERA_WATER;
    return scene;
}

#ifdef YS_CAMERA_PACKET_INPUT
CameraSceneSample getCameraSceneFromPacket(vec2 uv, vec2 packet) {
    CameraSceneSample scene = decodeCameraSceneDepth(packet);
    if (!scene.valid) scene = buildCameraSceneSample(uv);
    return scene;
}
#endif

CameraSceneSample getCameraSceneSample(vec2 uv) {
    uv = getCameraSceneUV(uv);
    #ifdef YS_CAMERA_PACKET_INPUT
    return getCameraSceneFromPacket(uv, texture2D(colortex3, uv).ra);
    #else
    return buildCameraSceneSample(uv);
    #endif
}

float getCameraScenePairVisibility(vec2 centerUV, CameraSceneSample center,
                                   vec2 tapUV, CameraSceneSample tap) {
    if (isCameraSceneProtected(center) || isCameraSceneProtected(tap)) return 0.0;
    if (isCameraSceneGlass(center) != isCameraSceneGlass(tap)) return 0.0;
    if (isCameraSceneWater(center) != isCameraSceneWater(tap)) return 0.0;
    // Individual filters own their sky/finite weighting. This shared part
    // protects foreground panes, including constant-tint multilayer stacks.
    if (isCameraSceneGlass(center)) {
        centerUV = getCameraSceneUV(centerUV);
        tapUV = getCameraSceneUV(tapUV);
        ClimateSceneSample centerLayer = getClimateSceneSample(centerUV);
        ClimateSceneSample tapLayer = getClimateSceneSample(tapUV);
        return getClimateScenePairVisibility(centerLayer, tapLayer);
    }
    return 1.0;
}

#endif
