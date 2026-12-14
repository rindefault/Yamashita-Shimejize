#ifndef YS_UNDERWATER_GODRAYS_GLSL
#define YS_UNDERWATER_GODRAYS_GLSL

#include "/common/underwater_surface_lighting.glsl"
#include "/common/atmosphere_state.glsl"
#include "/common/volume_depth.glsl"

#if UNDERWATER_GODRAYS_QUALITY <= 1
const int UNDERWATER_RAY_SAMPLES = 12;
#elif UNDERWATER_GODRAYS_QUALITY == 2
const int UNDERWATER_RAY_SAMPLES = 20;
#else
const int UNDERWATER_RAY_SAMPLES = 28;
#endif

// Evaluated in the reduced-resolution volume pass. Geometry receives its own
// texel-snapped caustics; the volume integrates continuous radiance and does
// not place a Bayer/intensity mask over the rendered scene.
vec3 getUnderwaterVolumeLight(vec2 coord) {
#if defined(YS_SHADOW_DATA_ACTIVE) && SHADOW_MODE != 3
   if (isEyeInWater != 1 || UNDERWATER_GODRAYS_STRENGTH <= 0.0) return vec3(0.0);
   vec3 L = normalize(shadowLightPosition);
   vec3 worldL = normalize(mat3(gbufferModelViewInverse) * L);
   AtmosphereState atmosphere = getAtmosphereSkyState(
      timeAngle, skyColor, fogColor, rainStrength, rainFactor);
   float horizonShadowFade = smoothstep(0.005, 0.06, atmosphere.solarHeight);
   float daylight = atmosphere.daylightAmount * horizonShadowFade;
   float weather = 1.0 - atmosphere.weatherAmount * 0.82;
   if (daylight * weather <= 0.001) return vec3(0.0);

   float sceneDepth = sampleComposite2Texture(depthtex0, coord).r;
   vec3 sceneView = reconstructViewPositionFast(vec3(coord, sceneDepth));
   float rayLength = getVolumeIntegrationLength(length(sceneView));
   if (rayLength <= 0.15) return vec3(0.0);
   vec3 viewRay = normalize(sceneView);
   float segmentLength = rayLength / float(UNDERWATER_RAY_SAMPLES);

   const float cameraExtinction = 0.055;
   float segmentTransmission = exp(-cameraExtinction * segmentLength);
   float cameraTransmission = sqrt(segmentTransmission);
   float segmentScatter = 1.0 - segmentTransmission;
   vec3 integrated = vec3(0.0);

   for (int i = 0; i < UNDERWATER_RAY_SAMPLES; i++) {
      float sampleDistance = (float(i) + 0.5) * segmentLength;
      vec3 playerPos = viewToPlayer(viewRay * sampleDistance);
      WaterColumnSample column = getWaterColumnAt(playerPos);
      if (column.waterMask > 0.0) {
         float visibility = getWaterColumnVisibility(column);
         if (visibility > 0.0) {
            vec3 waterEntry = playerPos + cameraPosition + worldL * column.lightDistance;
            float caustic = getUnderwaterCausticPattern(waterEntry, worldL, frameTimeCounter);
            vec3 transmission = getWaterSunTransmission(column.lightDistance);
            integrated += transmission * (0.76 + caustic * 0.24)
                        * (column.waterMask * visibility * cameraTransmission * segmentScatter);
         }
      }
      cameraTransmission *= segmentTransmission;
   }

   float towardsSun = max(dot(viewRay, L), 0.0);
   float phase = 0.48 + 0.52 * towardsSun * towardsSun * towardsSun;
   return integrated * getUnderwaterMediumLightColor(fogColor)
        * getAtmosphereDirectColor(atmosphere)
        * (phase * daylight * weather * UNDERWATER_GODRAYS_STRENGTH * 1.25);
#else
   return vec3(0.0);
#endif
}

#endif
