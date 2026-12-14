#define gbuffers_weather

#include "/shader.h"

uniform sampler2D texture;
uniform float timeBrightness;
uniform float fogStart, fogEnd, far, timeAngle, rainStrength;
uniform int fogShape, isEyeInWater;
#include "/common/math.glsl"
#include "/common/getFogMix.vsh"
#include "/common/blindness_fog.glsl"
varying vec3 weatherPlayerPos;

varying vec2 texUV;
varying vec2 lightUV;
varying vec4 color;
varying float weatherDistXZ;
varying float weatherRelativeY;

#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#if REFLECTIONS > 0
#ifdef YS_END_BLOOM_FOREGROUND
/* RENDERTARGETS: 0,8,9,1 */
#elif defined(OVERWORLD) && defined(DISTANT_HORIZONS) && defined(YS_EXTENDED_MRT)
/* RENDERTARGETS: 0,8,9,14 */
#define YS_DH_WEATHER_OVERLAY
#else
/* RENDERTARGETS: 0,8,9 */
#endif
#elif defined(YS_END_BLOOM_FOREGROUND_ONLY)
/* RENDERTARGETS: 0,8 */
#else
/* DRAWBUFFERS:0 */
#endif
#else
/* DRAWBUFFERS:0 */
#endif

void main() {
   vec4 albedo = texture2D(texture, texUV) * color;
   // Skip empty transparent texels and invisible alpha tails (~85-90% of rain/snow
   // curtain area) before lighting, fog, and expensive multi-target RMW blending.
   if (albedo.a < 0.045) discard;

   // Neutral gray rain that follows actual scene brightness:
   // dark in shadow/night, lighter in torch/day light.
   float day = clamp(timeBrightness, 0.0, 1.0);
   float lum = dot(albedo.rgb, vec3(0.299, 0.587, 0.114));
   // Local block light (torches etc.) from lightmap coords.
   float blockL = clamp(lightUV.s * 1.18, 0.0, 1.0);
   float skyL = clamp(lightUV.t, 0.0, 1.0);
   float lightInfluence = max(lum, max(blockL, day * skyL));
   float shade = smoothstep(0.06, 0.88, lightInfluence);
   shade = shade * shade * (3.0 - 2.0 * shade);
   float grayLevel = mix(0.18, 0.50, shade);
   // Saturation must be zero: force fully neutral grayscale.
   albedo.rgb = vec3(grayLevel);
   // Minimal floor to keep streaks visible, but stay dark at night.
   albedo.rgb = max(albedo.rgb, vec3(0.05) * albedo.a);

   // Keep streaks translucent at all times and avoid opaque "blue bars".
   albedo.a *= WEATHER_OPACITY;
   albedo.a *= mix(0.88, 1.0, day);
   // A curtain is an overlay, not a solid fog-coloured surface. Apply T
   // once to its coverage before copying it to the retained glass layers.
   albedo.a *= 1.0 - getFogMix(weatherPlayerPos);
   albedo.a *= 1.0 - getBlindnessFogFactor(length(weatherPlayerPos));
   if (albedo.a < 0.008) discard;

   #if CLOUD_STYLE != 2
      // Vanilla/fallback clouds render before the weather pass. The moving band
      // comes from the upper edge of the camera-centered rain/snow curtain, so
      // fade that slice by height relative to the camera, not absolute world Y.
      float upperCurtain = smoothstep(2.0, 10.5, weatherRelativeY);
      float farCurtain = smoothstep(24.0, 96.0, weatherDistXZ);
      float cloudCurtainFade = upperCurtain * farCurtain;
      albedo.a *= 1.0 - clamp(cloudCurtainFade, 0.0, 0.96);
   #endif

   #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
      gl_FragData[0] = albedo;
      // Weather uses native SRC_ALPHA / ONE_MINUS_SRC_ALPHA scene blending.
      // Retain that same foreground in P; attenuate the existing water payload
      // and accumulate opacity A, so C = P + T*B still holds behind a window.
      // Zeroing payload A here used to turn a rainy pane into T=1 for puddles.
      gl_FragData[1] = albedo;
      gl_FragData[2] = vec4(0.0, 0.0, 0.0, clamp(albedo.a, 0.0, 1.0));
      #ifdef YS_END_BLOOM_FOREGROUND
         gl_FragData[3] = albedo;
      #elif defined(YS_DH_WEATHER_OVERLAY)
         gl_FragData[3] = vec4(0.0, 0.0, 0.0, clamp(albedo.a, 0.0, 1.0));
      #endif
   #elif defined(YS_END_BLOOM_FOREGROUND_ONLY)
      gl_FragData[0] = albedo;
      gl_FragData[1] = albedo;
   #else
      gl_FragColor = albedo;
   #endif
}
