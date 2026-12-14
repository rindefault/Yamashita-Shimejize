#define gbuffers_skybasic

#include "/shader.h"

uniform vec3 cameraPosition;

uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;

uniform sampler2D noisetex;

uniform int   worldDay;
uniform int   worldTime;
uniform float frameTimeCounter;

uniform float viewWidth, viewHeight;
uniform float rainStrength, rainFactor, timeAngle;
uniform int   isEyeInWater;
uniform vec3  fogColor, skyColor;
uniform float isCold;

varying vec4  glColor;
varying float alpha;
varying vec3  upVec;
varying vec3  sunVec;
varying vec2  texUV;

#include "/common/math.glsl"
#define time float(worldTime)
#include "/common/getAurora.fsh"
#undef time
#include "/common/getSkyAndFogColors.fsh"
#include "/common/getSubmergedFogColor.glsl"
#include "/common/blindness_fog.glsl"

void main() {
    // Native stars are replaced by getStars below. Alpha-zero output alone
    // depends on loader blend state; reject the hidden primitive before writes.
    if (alpha <= 0.0) discard;

    /* DRAWBUFFERS:0 */
    #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
      // Pre-1.13 glSkyList is a flat ceiling above the horizon. Output clean zero
      // so gbuffers_skytextured draws sun/moon over black and deferred1 renders
      // one seamless sky dome from zenith to horizon without a glSkyList seam.
      gl_FragData[0] = vec4(0.0, 0.0, 0.0, 1.0);
      return;
    #endif

    float fog = 0.0; // aurora already has horizonFade; no gl_Fog in core profile
    
    // Viewpos
		vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
		vec4 clipPos = vec4((screenUV) * 2.0 - 1.0, 1.0, 1.0);
		vec4 viewPos = gbufferProjectionInverse * clipPos;
		viewPos /= viewPos.w;

    float VoU = clamp(dot(normalize(viewPos.rgb), upVec), 0.0, 1.0);
    float VoL = clamp(dot(normalize(viewPos.rgb), sunVec), 0.0, 1.0);

    // Final color with perfect band transitions
    vec4 finalColor = glColor;

    if (isEyeInWater != 0) {
      finalColor.rgb = getSubmergedFogColor(isEyeInWater, fogColor) * (1.0 - getBlindnessDarknessStrength());

      gl_FragData[0] = vec4(finalColor.rgb, 1.0);
      return;
    }

    // Fog & sky colors
    finalColor.rgb = getSky(VoU, VoL, 0.5);

		// Stars
		finalColor.rgb += getStars(viewPos.xyz);
    
    // Aurora
    #if ENABLE_AURORA > 0
			
			vec3 aurora = getAurora(viewPos.xyz);
			finalColor.rgb += aurora * (1.0 - fog);

    #endif

    finalColor.rgb *= 1.0 - getBlindnessDarknessStrength();
    gl_FragData[0] = vec4(finalColor.rgb, alpha);
}
