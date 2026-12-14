#ifndef YS_MINIATURE_WATER_REFLECTION_GLSL
#define YS_MINIATURE_WATER_REFLECTION_GLSL

// Water SSR ported from Miniature Shader 2.18.10, common/getReflectionColor.fsh.
// Copyright (c) 2022 Mateus A. Kreuch. MIT: /lib/licenses/miniature-LICENSE.txt
// https://github.com/mateuskreuch/minecraft-miniature-shader
// Keep the upstream search, depth source, vignette and Fresnel together.
// Search arithmetic is unchanged. Its RGB adapter retains our optional ripple
// and completes the incoming air-volume scene without reading this pass's SSR.
#include "/common/volume_composition.glsl"
#define MINIATURE_SSR_MAX_STEPS 10
#define MINIATURE_SSR_BINARY_STEPS 4
#define MINIATURE_SSR_STEP_SIZE 1.6
#define MINIATURE_SSR_BINARY_Z_CUTOFF 16.0

// A negative distance denotes clear depth, not an unavailable RGB source.
float getMiniatureSourceDistance(vec2 uv, float depth) {
   if (depth >= 1.0) return -1.0;
   return -reconstructViewPosition(uv, depth).z;
}

bool sameMiniatureSourceDistance(float a, float b) {
   if (a < 0.0 || b < 0.0) return a == b;
   return abs(a - b) <= max(0.25, 2.0 * getReflectionViewPixelSize(a));
}

bool isMiniatureSourceHand(vec2 uv) {
   return getDepthHandMask(depthtex1, uv) > 0.0 ||
          decodeEffectHandMask(sampleReflectionTexture(colortex2, uv).a) > 0.0;
}

bool validMiniatureRippleFootprint(vec2 hitUV, vec2 shiftedUV) {
   vec2 origin = getFullResolutionReflectionUV(hitUV);
   vec4 originInfo = sampleSceneInfo(origin);
   float distanceA = getMiniatureSourceDistance(origin, sampleReflectionTexture(depthtex0, origin).r);
   vec2 size = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
   vec2 pixel = shiftedUV * size - 0.5;
   vec2 lower = floor(pixel);
   for (int i = 0; i < 4; i++) {
      vec2 offset = vec2(mod(float(i), 2.0), floor(float(i) * 0.5));
      if ((offset.x > 0.0 && lower.x == pixel.x) || (offset.y > 0.0 && lower.y == pixel.y)) continue;
      vec2 tap = (clamp(lower + offset, vec2(0.0), size - 1.0) + 0.5) / size;
      vec4 tapInfo = sampleSceneInfo(tap);
      if (isMiniatureSourceHand(tap) || tapInfo.x != originInfo.x) return false;
      // The frame and the pane share a tag and can be coplanar. Compare
      // transmission classes, not tint/opacity differences inside a pane.
      if (hasTranslucentFogMetadata(originInfo) && (originInfo.y > 0.0) != (tapInfo.y > 0.0)) return false;
      float distanceB = getMiniatureSourceDistance(tap, sampleReflectionTexture(depthtex0, tap).r);
      if (!sameMiniatureSourceDistance(distanceA, distanceB)) return false;
   }
   return true;
}

vec3 sampleMiniatureWaterColor(vec2 uv, vec3 receiverViewPosition) {
   // Read the immutable incoming scene, AFTER clouds and translucency, but
   // BEFORE this draw writes any SSR. Never sample the composite2 output.
   // Keep native RGB filtering where every contributing texel belongs to A.
   if (WATER_WAVE_SIZE > 0.0) {
      vec2 hitUV = uv;
      vec2 halfTexel = 0.5 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
      uv = clamp(uv + getReflectionWaveOffset(receiverViewPosition),
                 halfTexel, vec2(1.0) - halfTexel);
      if ((uv.x != hitUV.x || uv.y != hitUV.y) && !validMiniatureRippleFootprint(hitUV, uv)) {
         uv = hitUV;
         if (!validMiniatureRippleFootprint(hitUV, uv)) uv = getFullResolutionReflectionUV(hitUV);
      }
   }
   vec3 sourceColor = texture2D(colortex0, uv).rgb;
   #if defined(OVERWORLD) && ENABLE_GODRAYS > 0
      if (isEyeInWater == 0)
         sourceColor = addAirVolumeLight(sourceColor, getResolvedVolumeLight(uv));
   #endif
   return sourceColor;
}

#include "/common/water_screen_support.glsl"

vec4 getMiniatureWaterReflectionColor(float depth, vec3 normal, vec3 viewPos) {
   vec3 V = normalize(viewPos);
   vec3 R = normalize(reflect(V, normal));

   if (R.z >= -0.05) return vec4(0.0);

   float fresnel = 1.0 - dot(normal, -V);
   float grazingEpsilon = rescale(1.0 - abs(dot(R, normal)), 0.95, 1.0);
   float invR = 1.0 / abs(R.z);
   float invFar = 1.0 / (2.0*far);
   float lengthR = 1.0;
   vec3 oldPos = viewPos;

   for (int i = 0; i < MINIATURE_SSR_MAX_STEPS; i++) {
      vec3 curPos = viewPos + R * lengthR;
      vec2 curUV  = projectViewToUv(curPos);

      if (curUV.s < 0.0 || curUV.s > 1.0 || curUV.t < 0.0 || curUV.t > 1.0)
         break;

      float sceneDepth = texture2D(depthtex0, curUV).x;
      float sceneZ = reconstructViewPosition(curUV, sceneDepth).z;
      float distanceEpsilon = clamp(abs(sceneZ) * invFar, 0.0, 1.0);
      float epsilon = 1.0 + 0.1*max(distanceEpsilon, grazingEpsilon);
      float diffZ = curPos.z - sceneZ * epsilon;

      if (diffZ < 0.0) {
         vec3 a = oldPos;
         vec3 b = curPos;

         if (diffZ > -MINIATURE_SSR_BINARY_Z_CUTOFF) {
            // Read both possible second midpoints alongside the first. The
            // four bisections keep their original order when choosing a hit.
            for (int j = 0; j < MINIATURE_SSR_BINARY_STEPS; j += 2) {
               vec3 middle = (a + b) * 0.5;
               vec3 left = (a + middle) * 0.5;
               vec3 right = (middle + b) * 0.5;
               vec2 middleUV = projectViewToUv(middle);
               vec2 leftUV = projectViewToUv(left);
               vec2 rightUV = projectViewToUv(right);
               float middleDepth = texture2D(depthtex0, middleUV).x;
               float leftDepth = texture2D(depthtex0, leftUV).x;
               float rightDepth = texture2D(depthtex0, rightUV).x;
               if (middle.z > reconstructViewPosition(middleUV, middleDepth).z) {
                  a = middle;
                  curPos = right;
                  curUV = rightUV;
                  sceneDepth = rightDepth;
               } else {
                  b = middle;
                  curPos = left;
                  curUV = leftUV;
                  sceneDepth = leftDepth;
               }
               sceneZ = reconstructViewPosition(curUV, sceneDepth).z;
               if (-curPos.z < -sceneZ) { a = curPos; }
               else                     { b = curPos; }
            }
         }

         return sceneDepth + 0.0001 <= depth
               ? vec4(0.0)
               : vec4(sampleMiniatureWaterColor(curUV, viewPos),
                      getMiniatureWaterReflectionVignette(curUV) * fresnel);
      }

      oldPos = curPos;
      lengthR += max(MINIATURE_SSR_STEP_SIZE * abs(diffZ) * invR, 1.0);
   }

   return vec4(0.0);
}

#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
vec2 getCoveredMiniatureSourceUV(vec2 uv) {
   vec2 resolution = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
   vec2 pixel = clamp(floor(uv * resolution), vec2(0.0), resolution - vec2(1.0));
   return (pixel + vec2(0.5)) / resolution;
}

float sampleCoveredMiniatureWaterDepth(vec2 uv) {
   // Preserve primary water in the source depth scene, but remove foreground
   // glass. Replacing water by opaque-only clear depth lets Miniature's first
   // adaptive step jump from the surface straight to the far plane.
   vec3 layer = texture2D(colortex9, getCoveredMiniatureSourceUV(uv)).rgb;
   if (layer.b > 1.0 / 255.0) {
      float waterViewDepth = layer.r / layer.b;
      if (waterViewDepth > 0.0001) {
         vec4 projected = gbufferProjection * vec4(0.0, 0.0, -waterViewDepth, 1.0);
         return projected.z / projected.w * 0.5 + 0.5;
      }
   }
   return texture2D(depthtex1, uv).x;
}

bool validCoveredMiniatureRipple(vec2 hit, vec2 tap) {
   if (isMiniatureSourceHand(tap)) return false;
   vec4 a = sampleReflectionTexture(colortex9, hit);
   vec4 b = sampleReflectionTexture(colortex9, tap);
   if (a.r > 0.0 || b.r > 0.0) {
      // Compare decoded water depth, not P, T, or the front pane's depth.
      // Never replace a useful source with one whose C-P has lost precision.
      if (a.r <= 0.0 || b.r <= 0.0 || min(a.b, b.b) <= 1.0 / 255.0) return false;
      if (b.b < min(a.b, 0.22)) return false;
      return sameMiniatureSourceDistance(a.r / a.b, b.r / b.b);
   }
   // Negative payload: opaque pane frame. Full coverage without a water
   // record: portal or another opaque blocker, not a view into the capture.
   if (min(a.b, b.b) < 0.0 || max(a.a, b.a) >= 1.0) return false;
   float depthA = sampleReflectionTexture(depthtex1, hit).r;
   float depthB = sampleReflectionTexture(depthtex1, tap).r;
   if (depthB < 1.0 && getReflectionSourceCoverage(tap) <= 0.0) return false;
   return sameMiniatureSourceDistance(getMiniatureSourceDistance(hit, depthA),
                                      getMiniatureSourceDistance(tap, depthB));
}

vec4 sampleCoveredMiniatureWaterColor(vec2 uv, vec3 receiverViewPosition) {
   // A foreground pane owns depthtex0/colortex0. Covered water instead reads
   // the retained water layer or immutable opaque depthtex1/colortex5 pair,
   // never an SSR output. Clear-depth RGB is captured too; only its sky RGB may be
   // refreshed before translucency. This is not a general cloud depth layer.
   if (WATER_WAVE_SIZE > 0.0) {
      vec2 halfTexel = 0.5 / vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
      vec2 shiftedUV = clamp(uv + getReflectionWaveOffset(receiverViewPosition),
                             halfTexel, vec2(1.0) - halfTexel);
      vec2 hit = getCoveredMiniatureSourceUV(uv);
      vec2 tap = getCoveredMiniatureSourceUV(shiftedUV);
      if ((hit.x != tap.x || hit.y != tap.y) && validCoveredMiniatureRipple(hit, tap)) uv = shiftedUV;
   }
   // RGB, foreground premultiplication and transmission must use the same
   // raster texel. Interpolating one of them independently would mix layers.
   uv = getCoveredMiniatureSourceUV(uv);
   vec3 sourceLayer = texture2D(colortex9, uv).rgb;
   // C and P use independently rounded R11F RGB. At small T their difference
   // can lose W entirely; finite division alone cannot recover that signal.
   // Fade only this covered-water source, never the direct water path or an
   // opaque/sky capture, so quantization loss reveals the receiver base.
   float sourceConfidence = sourceLayer.r > 0.0
      ? smoothstep(0.06, 0.22, sourceLayer.b) : 1.0;
   vec3 sourceColor;
   if (sourceLayer.b > 1.0 / 255.0 && sourceLayer.r > 0.0) {
      vec3 composed = texture2D(colortex0, uv).rgb;
      vec3 foreground = texture2D(colortex8, uv).rgb;
      // C = P + T*W. Decode only while T has a useful numerical range, and
      // retain finite nonnegative HDR after attachment quantization.
      sourceColor = clamp((composed - foreground) / sourceLayer.b,
                          vec3(0.0), vec3(65024.0));
   } else {
      sourceColor = texture2D(colortex5, uv).rgb;
   }
   #if defined(OVERWORLD) && ENABLE_GODRAYS > 0
      // Reuse the existing camera-ray air cache, without another volume march.
      // Its source-pixel radiance can already be attenuated by foreground
      // glass; do not apply an extra source-glass transmission here. This is
      // the same bounded atmospheric approximation as the direct adapter,
      // not a reconstruction of air along the reflected path behind a pane.
      if (isEyeInWater == 0)
         sourceColor = addAirVolumeLight(sourceColor, getResolvedVolumeLight(uv));
   #endif
   return vec4(sourceColor, sourceConfidence);
}

// Separate source adapter intentionally preserves the direct Miniature body.
// Only the retained-source depth and matching RGB helper differ below.
vec4 getCoveredMiniatureWaterReflectionColor(float depth, vec3 normal, vec3 viewPos) {
   vec3 V = normalize(viewPos);
   vec3 R = normalize(reflect(V, normal));

   if (R.z >= -0.05) return vec4(0.0);

   float fresnel = 1.0 - dot(normal, -V);
   float grazingEpsilon = rescale(1.0 - abs(dot(R, normal)), 0.95, 1.0);
   float invR = 1.0 / abs(R.z);
   float invFar = 1.0 / (2.0*far);
   float lengthR = 1.0;
   vec3 oldPos = viewPos;

   for (int i = 0; i < MINIATURE_SSR_MAX_STEPS; i++) {
      vec3 curPos = viewPos + R * lengthR;
      vec2 curUV  = projectViewToUv(curPos);

      if (curUV.s < 0.0 || curUV.s > 1.0 || curUV.t < 0.0 || curUV.t > 1.0)
         break;

      float sceneDepth = sampleCoveredMiniatureWaterDepth(curUV);
      float sceneZ = reconstructViewPosition(curUV, sceneDepth).z;
      float distanceEpsilon = clamp(abs(sceneZ) * invFar, 0.0, 1.0);
      float epsilon = 1.0 + 0.1*max(distanceEpsilon, grazingEpsilon);
      float diffZ = curPos.z - sceneZ * epsilon;

      if (diffZ < 0.0) {
         vec3 a = oldPos;
         vec3 b = curPos;

         if (diffZ > -MINIATURE_SSR_BINARY_Z_CUTOFF) {
            for (int j = 0; j < MINIATURE_SSR_BINARY_STEPS; j++) {
               curPos = (a + b) * 0.5;
               curUV = projectViewToUv(curPos);
               sceneDepth = sampleCoveredMiniatureWaterDepth(curUV);
               sceneZ = reconstructViewPosition(curUV, sceneDepth).z;

               if (-curPos.z < -sceneZ) { a = curPos; }
               else                     { b = curPos; }
            }
         }

         if (sceneDepth + 0.0001 <= depth) return vec4(0.0);
         vec4 sourceColor = sampleCoveredMiniatureWaterColor(curUV, viewPos);
         return vec4(sourceColor.rgb,
                     getMiniatureWaterReflectionVignette(curUV) * fresnel * sourceColor.a);
      }

      oldPos = curPos;
      lengthR += max(MINIATURE_SSR_STEP_SIZE * abs(diffZ) * invR, 1.0);
   }

   return vec4(0.0);
}

#endif
#endif
