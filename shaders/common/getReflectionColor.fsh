#ifndef YS_REFLECTION_COLOR_FSH
#define YS_REFLECTION_COLOR_FSH

// Full-resolution reflections use the pre-translucent RGB/coverage capture
// together with its matching opaque depth. An unconfirmed ray retains the
// original surface; projected overlap alone cannot authorize or occlude sky.
const int MAX_RAYS = (EFFECTS_QUALITY <= 2) ? 8 : 16;
const int MAX_REFINEMENTS = (EFFECTS_QUALITY <= 2) ? 2 : 8;
const float REFLECTION_STEP_GAIN = (EFFECTS_QUALITY <= 2) ? 1.75 : 1.2;

#ifndef YS_REFLECTION_COMMON_UNIFORMS
#define YS_REFLECTION_COMMON_UNIFORMS
uniform float viewWidth, viewHeight, aspectRatio;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform vec3 cameraPosition;
uniform vec3 skyColor;
uniform vec3 fogColor;
uniform float timeAngle;
#endif

#include "/common/atmosphere_state.glsl"
#include "/common/reflection_ripple.glsl"
#include "/common/reflection_source_metadata.glsl"
#include "/common/texture_grad_capabilities.glsl"

vec4 sampleReflectionTexture(sampler2D tex, vec2 uv) {
#ifdef YS_GLSL_MODERN
   return textureLod(tex, uv, 0.0);
#elif defined(YS_TEXTURE_GRAD_ARB)
   return texture2DLod(tex, uv, 0.0);
#else
   // Active source attachments have no mip chain; their centres remain exact.
   return texture2D(tex, uv);
#endif
}

vec3 normalizeReflectionVector(vec3 value) {
   return value * inversesqrt(max(dot(value, value), 1e-8));
}

bool isReflectionUVInside(vec2 uv) {
   return uv.x >= 0.0 && uv.x <= 1.0
       && uv.y >= 0.0 && uv.y <= 1.0;
}

vec2 getFullResolutionReflectionUV(vec2 uv) {
   vec2 resolution = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
   vec2 texel = clamp(floor(uv * resolution), vec2(0.0), resolution - vec2(1.0));
   return (texel + 0.5) / resolution;
}

vec4 sampleSceneInfo(vec2 uv) {
   return sampleReflectionTexture(colortex7, getFullResolutionReflectionUV(uv));
}

bool isSceneInfoWater(vec4 info) {
   return info.x > 0.99;
}

vec3 sampleReflectionScenePos(vec2 uv, out float sampleDepth, out bool sceneHit) {
   vec2 sampleUV = getFullResolutionReflectionUV(uv);
   sampleDepth = sampleReflectionTexture(depthtex1, sampleUV).x;
   sceneHit = sampleDepth < 1.0;
   if (!sceneHit) return vec3(0.0);
   return reconstructViewPositionFast(vec3(sampleUV, sampleDepth));
}

float getReflectionSourceCoverage(vec2 uv) {
   return decodeReflectionSourceCoverage(
      sampleReflectionTexture(colortex5, getFullResolutionReflectionUV(uv)).a);
}

float getReflectionViewPixelSize(float viewZ) {
   float projectionScale = max(abs(gbufferProjection[1].y), 1e-4);
   float viewDistance = max(abs(viewZ), max(near, 0.01));
   return 2.0 * viewDistance / (max(viewHeight, 1.0) * projectionScale);
}

float getReflectionPlanePrecision(vec3 position, vec3 planeNormal) {
   // Receiver bias only: no guessed source plane or normal is used for hits.
   float viewDepthError = 2.0 * position.z * position.z
      / (max(abs(gbufferProjection[3].z), 1e-6) * 16777216.0);
   float planeDepthScale = abs(dot(planeNormal, position)) / max(abs(position.z), 1e-6);
   return viewDepthError * planeDepthScale + max(length(position), 1.0) * 1e-6;
}

float getReflectionScreenRayLimit(vec3 origin, vec3 direction, float rayLimit) {
   vec4 clipOrigin = gbufferProjection * vec4(origin, 1.0);
   vec4 clipDirection = gbufferProjection * vec4(direction, 0.0);
   vec4 distances = clipOrigin.wwww
      + vec4(clipOrigin.x, -clipOrigin.x, clipOrigin.y, -clipOrigin.y);
   vec4 rates = clipDirection.wwww
      + vec4(clipDirection.x, -clipDirection.x, clipDirection.y, -clipDirection.y);
   for (int plane = 0; plane < 4; plane++) {
      if (rates[plane] < 0.0) rayLimit = min(rayLimit, -distances[plane] / rates[plane]);
   }
   return rayLimit;
}

float getReflectionEdgeFade(vec2 uv) {
   vec2 edgeDistance = min(uv, vec2(1.0) - uv);
   vec2 edgeConfidence = smoothstep(vec2(0.0), vec2(0.14, 0.18), edgeDistance);
   return edgeConfidence.x * edgeConfidence.y;
}

float getReflectionFootprintConfidence(vec2 uv, float travel, float rayLimit) {
   return getReflectionEdgeFade(uv)
      * (1.0 - smoothstep(0.85, 1.0, travel / max(rayLimit, 0.000001)));
}

float getReflectionFresnel(float NoV, float baseReflectance) {
   float grazing = 1.0 - clamp(NoV, 0.0, 1.0);
   float grazing2 = grazing * grazing;
   return baseReflectance + (1.0 - baseReflectance) * grazing2 * grazing2 * grazing;
}

vec2 getReflectionWaveOffset(vec3 sourceViewPos) {
   vec2 resolution = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
   vec2 receiverPixels = projectViewToUv(sourceViewPos) * resolution;
   return getReflectionRipplePixels(receiverPixels, frameTimeCounter, rainStrength) / resolution;
}

vec4 getReflectionSurfaceColor(
   vec2 hitUV, vec3 receiverPosition, vec3 receiverNormal,
   float receiverTolerance, vec2 rippleOffset, vec3 confirmedPosition
) {
   vec4 confirmed = sampleReflectionTexture(colortex5, getFullResolutionReflectionUV(hitUV));
   confirmed.a = decodeReflectionSourceCoverage(confirmed.a);
   if (confirmed.a <= 0.0) return vec4(0.0);

   vec2 resolution = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
   vec2 animatedUV = hitUV + rippleOffset;
   if (!isReflectionUVInside(animatedUV)) animatedUV = hitUV;
   // The receiver owns the shared destination-screen cell. Snapping this
   // source UV again would perspective-warp a second, differently sized grid.
   vec2 colorUV = animatedUV;
   // This bound only selects optional displaced COLOR taps. It never rejects
   // a traced hit or reduces its alpha. At a depth/alpha edge, retain the actual
   // covered sample rather than dragging a different layer into a thin stem.
   float colorDepthTolerance = max(0.25,
      getReflectionViewPixelSize(confirmedPosition.z) * 2.0);
   vec2 samplePixel = colorUV * resolution - 0.5;
   vec2 lowerPixel = floor(samplePixel);
   vec2 fraction = fract(samplePixel);
   vec3 colorSum = vec3(0.0);
   float weightSum = 0.0;
   for (int tap = 0; tap < 4; tap++) {
      vec2 offset = vec2(mod(float(tap), 2.0), floor(float(tap) * 0.5));
      vec2 axisWeight = mix(vec2(1.0) - fraction, fraction, offset);
      float weight = axisWeight.x * axisWeight.y;
      vec2 tapUV = (clamp(lowerPixel + offset, vec2(0.0), resolution - 1.0) + 0.5) / resolution;
      #if REFLECTION_FILTER == 0
         if (tap > 0) break;
         tapUV = getFullResolutionReflectionUV(colorUV);
         weight = 1.0;
      #endif
      if (weight <= 0.0) continue;
      vec4 source = sampleReflectionTexture(colortex5, tapUV);
      if (decodeReflectionSourceCoverage(source.a) <= 0.0) continue;
      float tapDepth;
      bool tapHit;
      vec3 tapPosition = sampleReflectionScenePos(tapUV, tapDepth, tapHit);
      if (!tapHit || dot(tapPosition - receiverPosition, receiverNormal) <= receiverTolerance) continue;
      if (abs(tapPosition.z - confirmedPosition.z) > colorDepthTolerance) continue;
      colorSum += max(source.rgb, vec3(0.0)) * weight;
      weightSum += weight;
   }
   // Conditional RGB filtering: cutout coverage is counted by the ray once.
   // Neither transparent neighbours nor a missing ripple sample punch a hole.
   if (weightSum > 0.000001) return vec4(colorSum / weightSum, confirmed.a);
   return confirmed;
}

#include "/common/reflection_trace.glsl"

// Reflection sources are selected by the ray; receiver scene metadata is not
// an input and must not trigger another colortex7 lookup here.
vec4 getReflectionColor(float depth, vec3 normal, vec3 geometricNormal, vec3 fragPos) {
   if (depth >= 1.0) return vec4(0.0);
   vec3 viewToCamera = normalizeReflectionVector(-fragPos);
   vec3 surfaceNormal = normalizeReflectionVector(normal);
   vec3 planeNormal = normalizeReflectionVector(geometricNormal);
   if (dot(surfaceNormal, viewToCamera) < 0.0) surfaceNormal = -surfaceNormal;
   if (dot(planeNormal, viewToCamera) < 0.0) planeNormal = -planeNormal;
   vec3 rayDirection = normalizeReflectionVector(reflect(-viewToCamera, surfaceNormal));
   if (dot(rayDirection, planeNormal) <= 0.0) return vec4(0.0);

   float originBias = getReflectionPlanePrecision(fragPos, planeNormal) * 2.0;
   vec3 rayOrigin = fragPos + planeNormal * originBias;
   float rayLimit = min(max(far * 0.70, 12.0), 96.0);
   float nearLimit = max(near * 0.5, 0.005);
   if (rayDirection.z > 0.000001)
      rayLimit = min(rayLimit, (-nearLimit - rayOrigin.z) / rayDirection.z);
   rayLimit = getReflectionScreenRayLimit(rayOrigin, rayDirection, rayLimit);
   if (rayLimit <= originBias) return vec4(0.0);

   ReflectionTraceResult trace = getReflectionDepthTrace(
      rayOrigin, rayDirection, rayLimit, fragPos, planeNormal, originBias);
   if (!trace.hit) return vec4(0.0);
   vec4 source = getReflectionSurfaceColor(
      trace.uv, fragPos, planeNormal, originBias, getReflectionWaveOffset(fragPos), trace.sourcePosition);
   if (source.a <= 0.0) return vec4(0.0);
   float confidence = getReflectionFootprintConfidence(trace.uv, trace.travel, rayLimit);
   return vec4(source.rgb, source.a * confidence);
}

vec4 getReflectionColor(float depth, vec3 normal, vec3 fragPos) {
   return getReflectionColor(depth, normal, normal, fragPos);
}

#endif
