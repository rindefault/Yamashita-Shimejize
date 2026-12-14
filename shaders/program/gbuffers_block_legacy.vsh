#define gbuffers_block_legacy
#define YS_LEGACY_VERTEX_PATH

#include "/shader.h"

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

varying vec2 lmcoord;
varying vec3 normal;
varying vec3 upVec;
varying vec3 sunVec;
varying vec3 eastVec;
varying float fogMix;
varying vec2 lightUV;
varying vec2 texUV;
varying vec3 worldPos;
varying vec4 color;
varying vec4 portalProj0;

#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
uniform vec3 shadowLightPosition;

varying vec3 sunColor;
varying float diffuse;
#endif

#include "/common/math.glsl"
#include "/common/getFogMix.vsh"
#include "/common/getWorldPosition.vsh"
#include "/common/vertex_lighting.vsh"

#ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
float getBlockDiffuse(float skyLight, vec3 viewNormal, float vertexFogMix) {
   float directionalDiffuse = clamp(2.5 * dot(safeNormalize(viewNormal, vec3(0.0, 0.0, 1.0)), safeNormalize(sunVec, vec3(0.0, 1.0, 0.0))), -0.3333, 1.0);

   return (isEyeInWater == 0 ? 1.0 : 0.5)
        * (1.0 - vertexFogMix)
        * (1.0 - rainStrength)
        * rescale(skyLight, 0.3137, 0.6235)
        * directionalDiffuse;
}

#include "/common/getSunColor.vsh"
#endif

void main() {
   vec4 clipPos = ftransform();
   gl_Position = clipPos;
   vec4 portalProj = clipPos * 0.5;
   portalProj.xy = vec2(portalProj.x + portalProj.w, portalProj.y + portalProj.w);
   portalProj.zw = clipPos.zw;
   portalProj0 = portalProj;

   vec2 vertexLightUV = (gl_TextureMatrix[1] * gl_MultiTexCoord1).st;
   lightUV = vertexLightUV;
   lmcoord = getNormalizedLmcoord(vertexLightUV);
   texUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
   vec3 viewNormal = safeNormalize(gl_NormalMatrix * gl_Normal, vec3(0.0, 0.0, 1.0));
   normal = viewNormal;
   color = gl_Color;

   getSunAndUpVectors(timeAngle, sunVec, upVec);
   eastVec = normalize(gbufferModelView[0].xyz);

   vec3 vertexWorldPos = getWorldPosition();
   worldPos = vertexWorldPos;
   float vertexFogMix = getFogMix(vertexWorldPos);
   fogMix = vertexFogMix;

   #ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
      diffuse = getBlockDiffuse(vertexLightUV.t, viewNormal, vertexFogMix);
      sunColor = getSunColor(vertexLightUV.t);
   #endif
}
