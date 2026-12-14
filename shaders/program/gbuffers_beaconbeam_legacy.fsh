#define gbuffers_beaconbeam_legacy

#include "/shader.h"

uniform sampler2D texture;
uniform float fogStart;
uniform float fogEnd;
uniform float far, timeAngle, rainStrength;
uniform int fogShape, isEyeInWater;
#include "/common/math.glsl"
#include "/common/getFogMix.vsh"
#include "/common/blindness_fog.glsl"

varying vec2 texUV;
varying vec4 color;
varying vec3 beamPlayerPos;

#define fragColor0 gl_FragData[0]
#define hotMaskOut gl_FragData[1]
#define infoOut gl_FragData[2]
#include "/common/end_bloom_geometry.glsl"
#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
#ifndef YS_END_BLOOM_FOREGROUND
#if defined(OVERWORLD) && defined(DISTANT_HORIZONS) && REFLECTIONS > 0
/* RENDERTARGETS: 0,2,7,9,14 */
#define dhWaterOverlayOut gl_FragData[4]
#elif REFLECTIONS > 0
/* RENDERTARGETS: 0,2,7,9 */
#else
/* DRAWBUFFERS:027 */
#endif
#endif
#else
/* DRAWBUFFERS:027 */
#endif
#if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
#define waterPayloadInvalidOut gl_FragData[3]
#endif

void main() {
   #if REFLECTIONS > 0 && defined(YS_EXTENDED_MRT)
      waterPayloadInvalidOut = vec4(0.0);
   #endif
   vec4 beam = texture2D(texture, texUV) * color;

   if (beam.a < 0.001) {
      discard;
   }

   if (beam.a < 0.5) {
      beam.a *= 0.85;
   }
   #ifdef ENABLE_FOG
      // An emitting column over a scene that already contains air. Fade the
      // source coverage, not the sky colour; do not leave hidden MRT/depth.
      beam.a *= 1.0 - getFogMix(beamPlayerPos);
   #endif
   beam.a *= 1.0 - getBlindnessFogFactor(length(beamPlayerPos));
   if (beam.a <= 0.0) discard;

   fragColor0 = beam;
   #ifdef dhWaterOverlayOut
      dhWaterOverlayOut = vec4(0.0, 0.0, 0.0, clamp(beam.a, 0.0, 1.0));
   #endif
   #ifdef YS_END_BLOOM_FOREGROUND
       endGeometryColor = beam;
   #endif
   #ifdef YS_PER_BUFFER_BLEND
      // RGB are destination attenuation factors, not stored emitter values.
      // The beam covers existing heat/glow, but adds no glass layer to B.
      hotMaskOut = vec4(beam.a, beam.a, 0.0, 0.82);
      infoOut = vec4(0.0);
   #else
      // Without per-buffer blend.gbuffers_beaconbeam.colortex2, writing beam.a
      // into RG would inject lava heat-haze onto the beacon column, and writing
      // alpha 1.0 would spoof handMask in colortex2 and punch holes in colortex7.
      hotMaskOut = vec4(0.0);
      infoOut = vec4(0.0);
   #endif
}
