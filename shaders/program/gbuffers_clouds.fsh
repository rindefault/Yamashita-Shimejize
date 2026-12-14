#define gbuffers_clouds

#include "/shader.h"

uniform vec3 fogColor;
uniform vec3 skyColor;
uniform float fogEnd;
uniform float far;
uniform float timeAngle;
uniform float rainStrength;
uniform float rainFactor;
uniform int isEyeInWater;

varying vec4 color;
varying vec3 worldPos;

#include "/common/math.glsl"
#include "/common/blindness_fog.glsl"
#include "/common/atmosphere_fog.glsl"
#include "/common/atmosphere_state.glsl"
#include "/common/pixel_style.glsl"

void main() {
   #if defined(THE_NETHER) || defined(THE_END) || defined(NETHER) || defined(END)
      discard;
   #elif CLOUD_STYLE == 2
      discard;
   #else
      if (isEyeInWater != 0) discard;

      AtmosphereState atmosphere = getAtmosphereState(
         timeAngle, skyColor, fogColor, rainStrength, rainFactor);
      vec3 solarDirection = getAtmosphereSunDirection(timeAngle);
      vec3 viewRay = worldPos / max(length(worldPos), 0.001);
      // Minecraft supplies the independent native cloud face/time palette.
      vec3 cloudRgb = color.rgb;
      vec3 skyTarget = evaluateAtmosphereSky(
         atmosphere, viewRay.y, dot(viewRay, solarDirection));
      skyTarget = getStyledAtmosphereColor(skyTarget, gl_FragCoord.xy);
      #ifdef YS_RUNTIME_FOG_UNIFORMS
      float cloudFogEnd = fogEnd;
      #else
      float cloudFogEnd = far;
      #endif
      float cloudFog = getAtmosphereCloudFog(length(worldPos.xz), viewRay.y, far, cloudFogEnd);
      cloudRgb = mix(cloudRgb, skyTarget, cloudFog);
      float cloudAlpha = 0.8 * color.a * pow(max(1.0 - cloudFog, 0.0), 0.65);
      cloudAlpha *= mix(1.0, 0.76, atmosphere.weatherAmount);
      cloudAlpha *= CLOUD_OPACITY;
      cloudAlpha *= 1.0 - getBlindnessFogFactor(length(worldPos));
      if (cloudAlpha <= 0.0) discard;

#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#if defined(OVERWORLD) && defined(DISTANT_HORIZONS) && REFLECTIONS > 0
      /* RENDERTARGETS: 0,3,14 */
#define YS_DH_CLOUD_OVERLAY
#else
      /* DRAWBUFFERS:03 */
#endif
#else
      /* DRAWBUFFERS:03 */
#endif
      gl_FragData[0] = vec4(cloudRgb, cloudAlpha);
      gl_FragData[1] = vec4(1.0, cloudAlpha, 0.0, cloudAlpha);
#ifdef YS_DH_CLOUD_OVERLAY
      gl_FragData[2] = vec4(0.0, 0.0, 0.0, clamp(cloudAlpha, 0.0, 1.0));
#endif
   #endif
}
