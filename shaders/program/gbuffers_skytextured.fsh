#define gbuffers_skytextured

#include "/shader.h"
#include "/common/pixel_style.glsl"
#include "/common/weather_lighting.glsl"
#include "/common/blindness_fog.glsl"

uniform float rainStrength;
#ifdef OVERWORLD
uniform float rainFactor;
#endif
uniform int isEyeInWater;
uniform sampler2D texture;
uniform int renderStage;
uniform vec3 sunPosition;

varying vec2 texUV;
varying vec4 glColor;
varying vec3 viewPos;

void main() {
  if (isEyeInWater != 0) discard;

  vec4 color = texture2D(texture, texUV);
  float textureCoverage = color.a;
  color *= glColor;

  // Native texture texels define the square disk and moon phase. The bloom
  // chain supplies its atmospheric glow; blurring the atlas four times here
  // added four complete copies of its brightness and made a bright square rim.
  // Geometric direction guard works around Iris 1.8.0-1.8.13 tagging the sun
  // draw with MC_RENDER_STAGE_MOON.
  float sunLenSq = dot(sunPosition, sunPosition);
  float viewLenSq = dot(viewPos, viewPos);
  bool isSunDirection = (sunLenSq > 1e-6 && viewLenSq > 1e-6)
      ? (dot(viewPos, sunPosition) > 0.0)
      : false;
  bool isSunStage = false;
  #ifdef MC_RENDER_STAGE_SUN
    if (renderStage == MC_RENDER_STAGE_SUN) isSunStage = true;
  #endif
  #ifdef MC_RENDER_STAGE_MOON
    if (renderStage == MC_RENDER_STAGE_MOON && isSunDirection) isSunStage = true;
  #endif
  if (isSunStage) {
    color.rgb *= vec3(1.0, 0.97, 0.91) * 1.90;
  }
  #ifdef MC_RENDER_STAGE_MOON
    else if (renderStage == MC_RENDER_STAGE_MOON) {
      vec3 moonTint = vec3(0.92, 0.96, 1.0) + MOON_COLOR * 0.16;
      color.rgb *= moonTint * 1.15;
    }
  #endif

  // Fade coverage only. Applying weather to RGB as well dims the light twice
  // under alpha blending, prematurely turning a setting sun gray.
  color.rgb = getStyledAtmosphereColor(color.rgb, gl_FragCoord.xy);
  color.a *= 1.0 - rainStrength;
  #if defined(OVERWORLD) && defined(MC_RENDER_STAGE_SUN)
    if (isSunStage) {
      float weatherAmount = getAtmosphereWeatherAmount(rainStrength, rainFactor);
      if (weatherAmount > 0.0) {
        // Native vertex alpha may already contain the rain fade. Only the
        // recognized sun owns this replacement; moon/custom-sky alpha and
        // clear weather keep their exact original route. Clouds still cover
        // the disk later, before transparent terrain is composited.
        color.a = textureCoverage * getRainSolarTransmission(weatherAmount);
      }
    }
  #endif

  float blindFade = 1.0 - getBlindnessDarknessStrength();
  color.rgb *= blindFade;
  color.a *= blindFade;

  #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
    if (color.a <= 0.001) discard;
  #endif

  #if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11605
  /* RENDERTARGETS: 0 */
  #else
  /* DRAWBUFFERS:07 */
  #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
    // Mark only real sun/moon pixels in colortex7.r (0.02 stays strictly below
    // hasEndPortalHue 0.12 even across 5 additive layers) so deferred1 adds
    // colortex0 only on celestials and never doubles vanilla fogColor at horizon.
    gl_FragData[1] = vec4(0.02, 0.0, 0.0, 1.0);
  #else
    gl_FragData[1] = vec4(0.0);
  #endif
  #endif
  gl_FragData[0] = color;
}
