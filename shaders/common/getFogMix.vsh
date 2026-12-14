#include "/common/atmosphere_fog.glsl"
#include "/common/nether_atmosphere.glsl"

// A collapsed loader range is a boundary, not 0/0 at its endpoint.
float getRuntimeDistanceFog(float distanceToSurface, float start, float end) {
   if (end == start) return step(end, distanceToSurface);
   return rescale(distanceToSurface, start, end);
}

float getFogMix(vec3 worldPos) {
#if defined(ENABLE_FOG)
   #if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11300
      float len = fogShape == 1 ? max(length(worldPos.xz), abs(worldPos.y)) : length(worldPos);
      float runtimeFogStart = fogStart;
      float runtimeFogEnd = fogEnd;
   #else
      float len = length(worldPos);
      float runtimeFogStart = gl_Fog.start;
      float runtimeFogEnd = gl_Fog.end;
   #endif

   #if defined gbuffers_clouds

      // Use the same aerial perspective for both cloud renderers. Horizontal
      // distance keeps clouds overhead from dissolving because of altitude.
      float hLen = length(worldPos.xz);
      float posHeight = clamp(worldPos.y / max(length(worldPos), 0.001), 0.0, 1.0);
      #if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11300
         float cloudFogEnd = fogEnd;
      #else
         float cloudFogEnd = far;
      #endif
      return getAtmosphereCloudFog(hLen, posHeight, far, cloudFogEnd);

   #elif defined OVERWORLD

      // When the camera is inside water, lava, or powder snow, use the
      // medium-provided fog range directly. The custom far-plane fog logic
      // below is only meant for open-air overworld atmosphere and makes
      // submerged vision almost perfectly clear.
      if (isEyeInWater != 0) {
         #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
            return smoothstep(0.0, isEyeInWater == 2 ? 2.5 : 32.0, len);
         #else
            return getRuntimeDistanceFog(len, runtimeFogStart, runtimeFogEnd);
         #endif
      }

      return getOverworldAerialFog(len, worldPos.y, far, timeAngle, rainStrength);

   #elif defined(THE_END) || defined(END)

      if (isEyeInWater != 0) {
         #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
            return smoothstep(0.0, isEyeInWater == 2 ? 2.5 : 32.0, len);
         #else
            return getRuntimeDistanceFog(len, runtimeFogStart, runtimeFogEnd);
         #endif
      }

      float farPlane = max(far, 1.0);
      #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
         float endFloor = farPlane * 0.75;
         if (runtimeFogEnd < endFloor) {
            runtimeFogEnd = endFloor;
            runtimeFogStart = max(runtimeFogStart, endFloor * 0.25);
         }
         runtimeFogStart = min(runtimeFogStart, runtimeFogEnd * 0.85);
      #endif
      float vanillaFog = getRuntimeDistanceFog(len, runtimeFogStart, runtimeFogEnd);

      // The End needs a persistent distance veil even when the runtime reports
      // a very weak fog range, otherwise the sky and terrain separate visually.
      float bodyFog = rescale(len, 0.26 * farPlane, 0.82 * farPlane) * 0.76;
      float haze = rescale(len, 0.12 * farPlane, 0.56 * farPlane) * 0.18;
      float edgeFog = smoothstep(0.78 * farPlane, farPlane, len) * 0.16;

      return min(1.0, max(vanillaFog, bodyFog + haze + edgeFog));

   #elif defined THE_NETHER

      if (isEyeInWater != 0) {
         #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
            return smoothstep(0.0, isEyeInWater == 2 ? 2.5 : 32.0, len);
         #else
            return getRuntimeDistanceFog(len, runtimeFogStart, runtimeFogEnd);
         #endif
      }
      #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
         if (runtimeFogEnd <= 1.0) {
            runtimeFogEnd = min(max(far, 16.0), 192.0) * 0.5;
            runtimeFogStart = runtimeFogEnd * 0.1;
         }
      #endif
      return getNetherAirFogDistance(len, runtimeFogStart, runtimeFogEnd);

   #else

      #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
         if (isEyeInWater != 0) {
            return smoothstep(0.0, isEyeInWater == 2 ? 2.5 : 32.0, len);
         }
      #endif
      return getRuntimeDistanceFog(len, runtimeFogStart, runtimeFogEnd);

   #endif
#else

   return 0.0;

#endif
}
