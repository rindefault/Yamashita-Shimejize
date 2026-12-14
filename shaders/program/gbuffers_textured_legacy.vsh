#define gbuffers_textured_legacy
#define YS_LEGACY_VERTEX_PATH

#include "/shader.h"

#ifdef IS_IRIS
attribute vec4 vaColor;
#endif

uniform float fogEnd;
uniform float fogStart;
uniform float far;
uniform float timeAngle;
uniform float rainStrength;
uniform int fogShape;
uniform int isEyeInWater;
uniform int worldTime;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
#if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300 && (defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT))
uniform ivec2 eyeBrightnessSmooth;
#endif

varying vec2 lmcoord;
varying vec3 normal;
varying vec3 upVec;
varying vec3 sunVec;
varying float fogMix;
varying vec2 lightUV;
varying vec2 texUV;
varying vec3 worldPos;
varying vec4 color;
varying vec4 attrColor;
varying float foliageWindMask;

#ifndef MC_RENDER_STAGE_WORLD_BORDER
   #define MC_RENDER_STAGE_WORLD_BORDER 22
#endif

#include "/common/math.glsl"
#include "/common/getFogMix.vsh"
#include "/common/getWorldPosition.vsh"
#include "/common/vertex_lighting.vsh"

#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
uniform vec3 shadowLightPosition;

varying vec3 sunColor;
varying float diffuse;

#include "/common/getDiffuse.vsh"
#include "/common/getSunColor.vsh"
#endif

void main() {
   gl_Position = ftransform();

   vec2 vertexLightUV = (gl_TextureMatrix[1] * gl_MultiTexCoord1).st;
   #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
      #if defined(IS_GBUFFERS_TEXTURED)
         // Unlit textured passes in pre-1.13 OptiFine omit gl_MultiTexCoord1 (0,0).
         // Preserve valid dark lightmap coordinates like (0.03125, 0.03125) in the Nether.
         if (dot(vertexLightUV, vertexLightUV) < 1e-4) {
            vertexLightUV = mix(vec2(0.03125), vec2(0.96875), clamp(vec2(eyeBrightnessSmooth) / 240.0, 0.0, 1.0));
         }
      #elif defined(IS_GBUFFERS_TEXTURED_LIT)
         // Guard against unbound lightmap matrix/coords (0,0) while preserving dark caves (0.03125).
         if (dot(vertexLightUV, vertexLightUV) < 1e-4) {
            vertexLightUV = mix(vec2(0.03125), vec2(0.96875), clamp(vec2(eyeBrightnessSmooth) / 240.0, 0.0, 1.0));
         }
      #endif
   #endif
   lightUV = vertexLightUV;
   lmcoord = getNormalizedLmcoord(vertexLightUV);
   texUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
   getSunAndUpVectors(timeAngle, sunVec, upVec);
   #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300 && (defined(IS_GBUFFERS_TEXTURED) || defined(IS_GBUFFERS_TEXTURED_LIT))
      // Pre-1.13 particle vertex formats omit gl_Normal; avoid stale downward normals.
      vec3 viewNormal = upVec;
   #else
      vec3 viewNormal = safeNormalize(gl_NormalMatrix * gl_Normal, vec3(0.0, 0.0, 1.0));
   #endif
   normal = viewNormal;
   vec4 vertexColor = gl_Color;
   #ifdef IS_IRIS
      attrColor = vaColor;
   #else
      attrColor = vec4(1.0);
   #endif
   foliageWindMask = 0.0;
   color = vertexColor;

   vec3 vertexWorldPos = getWorldPosition();
   worldPos = vertexWorldPos;
   float vertexFogMix = getFogMix(vertexWorldPos);
   fogMix = vertexFogMix;

   #ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
      diffuse = getDiffuse(vertexLightUV.t, viewNormal, vertexFogMix);
      sunColor = getSunColor(vertexLightUV.t);
   #endif
}
