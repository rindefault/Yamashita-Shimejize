#ifndef YS_WATER_LIGHT_GLSL
#define YS_WATER_LIGHT_GLSL

// shadowtex0 contains the nearest surface, including water; shadowtex1
// contains opaque/cutout casters. Shadow colour alpha is an exact water
// material marker, not a colour or height heuristic.
struct WaterColumnSample {
   float waterMask;
   float lightDistance;
   vec3 shadowUV;
};

bool hasWaterMarkerAtShadowUV(vec2 shadowMapUV) {
#if defined(YS_SHADOW_DATA_ACTIVE) && SHADOW_MODE != 3
   float halfTexel = 0.5 / float(shadowMapResolution);
   if (shadowMapUV.x <= halfTexel || shadowMapUV.x >= 1.0 - halfTexel
       || shadowMapUV.y <= halfTexel || shadowMapUV.y >= 1.0 - halfTexel)
      return false;
   vec2 sampleUV = (floor(shadowMapUV * float(shadowMapResolution)) + 0.5)
                 / float(shadowMapResolution);
   return texture2D(shadowcolor0, sampleUV).a >= 0.5;
#else
   return false;
#endif
}

WaterColumnSample getWaterColumnAt(vec3 playerPos) {
   WaterColumnSample column;
   column.waterMask = 0.0;
   column.lightDistance = 0.0;
   column.shadowUV = vec3(0.0);

#if defined(YS_SHADOW_DATA_ACTIVE) && SHADOW_MODE != 3
   vec4 lightView = shadowModelView * vec4(playerPos, 1.0);
   vec4 lightClip = shadowProjection * lightView;
   if (abs(lightClip.w) < 1e-6) return column;
   float mapDistance = length(lightView.xy) / max(shadowDistance, 1.0);
   if (mapDistance >= 1.0) return column;

   vec3 shadowUV = getShadowDistortion(lightClip.xyz) / lightClip.w * 0.5 + 0.5;
   float halfTexel = 0.5 / float(shadowMapResolution);
   if (shadowUV.x <= halfTexel || shadowUV.x >= 1.0 - halfTexel
       || shadowUV.y <= halfTexel || shadowUV.y >= 1.0 - halfTexel
       || shadowUV.z <= 0.0 || shadowUV.z >= 1.0) return column;

   // Read depth and marker from the same texel. Interpolating the marker
   // across a bank would classify dry soil as submerged water.
   vec2 sampleUV = (floor(shadowUV.xy * float(shadowMapResolution)) + 0.5)
                 / float(shadowMapResolution);
   #ifdef IS_GBUFFERS_TERRAIN
   // Terrain caustics can reject a dry caster before fetching its depth.
   // Volume and generic surface consumers retain their depth-first ordering.
   float waterMarker = texture2D(shadowcolor0, sampleUV).a;
   if (waterMarker < 0.5) return column;
   #endif
   float entryDepth = texture2D(shadowtex0, sampleUV).r;
   if (entryDepth >= shadowUV.z || entryDepth >= 0.99999) return column;
   #ifndef IS_GBUFFERS_TERRAIN
   float waterMarker = texture2D(shadowcolor0, sampleUV).a;
   if (waterMarker < 0.5) return column;
   #endif

   // Undo the exact orthographic projection and shared 0.2 clip-Z distortion,
   // followed by 0.5 NDC conversion, to recover blocks along the light ray.
   float depthPerBlock = max(abs(shadowProjection[2].z) * 0.1, 1e-6);
   column.lightDistance = max(shadowUV.z - entryDepth, 0.0) / depthPerBlock;
   column.waterMask = smoothstep(0.035, 0.16, column.lightDistance)
                    * (1.0 - smoothstep(0.86, 1.0, mapDistance));
   column.shadowUV = vec3(sampleUV, shadowUV.z);
#endif
   return column;
}

float getWaterColumnVisibility(WaterColumnSample column, float biasTexels) {
#if defined(YS_SHADOW_DATA_ACTIVE) && SHADOW_MODE != 3
   if (column.waterMask <= 0.0) return 0.0;
   float storedDepth = sampleShadowDepth(column.shadowUV.xy);
   float bias = biasTexels / float(shadowMapResolution);
   return 1.0 - compareShadowDepth(storedDepth, column.shadowUV.z - bias);
#else
   return 0.0;
#endif
}

float getWaterColumnVisibility(WaterColumnSample column) {
   return getWaterColumnVisibility(column, 0.04);
}

vec3 getWaterSunTransmission(float lightDistance) {
   // Red light is absorbed first. Receivers and shafts share this path.
   return exp(-max(lightDistance, 0.0) * vec3(0.12, 0.055, 0.030));
}

#endif
