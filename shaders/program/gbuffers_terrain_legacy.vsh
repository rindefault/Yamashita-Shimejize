#define gbuffers_terrain_legacy
#define IS_TERRAIN
#define YS_LEGACY_VERTEX_PATH

#include "/shader.h"

attribute vec4 mc_Entity;
attribute vec4 mc_midTexCoord;
varying vec4 foliageSpriteBounds;
#ifdef YS_FOLIAGE_AT_MIDBLOCK
attribute vec3 at_midBlock;
uniform vec3 cameraPosition;
varying vec2 foliageGustXZ;
#endif
#if defined(THE_NETHER) && NETHER_LAVA_STABILIZATION > 0
uniform sampler2D texture;
uniform ivec2 atlasSize;
varying float lavaFrameAdjustment;
#include "/common/lava_frame.vsh"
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

varying vec2 lmcoord;
varying vec3 normal;
varying vec3 upVec;
varying vec3 sunVec;
varying float fogMix;
varying float isLava;
varying vec2 lightUV;
varying vec2 texUV;
varying vec2 surfaceLocalUV;
varying vec3 worldPos;
varying vec4 color;
varying float foliageWindMask;
varying float materialId;
varying float hotSourceMask;
varying float hotGlowSourceMask;
varying float emissiveColorFamily;

#include "/common/math.glsl"
#include "/common/getFogMix.vsh"
#include "/common/getWorldPosition.vsh"
#include "/common/material_ids.glsl"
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
   lightUV = vertexLightUV;
   lmcoord = getNormalizedLmcoord(vertexLightUV);
   vec2 vertexTexUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
   texUV = vertexTexUV;
   vec2 spriteMid = (gl_TextureMatrix[0] * vec4(mc_midTexCoord.xy, 0.0, 1.0)).xy;
   surfaceLocalUV = vertexTexUV - spriteMid;
   vec2 spriteHalf = abs(vertexTexUV - spriteMid);
   foliageSpriteBounds = vec4(spriteMid - spriteHalf, spriteMid + spriteHalf);
   vec3 viewNormal = safeNormalize(gl_NormalMatrix * gl_Normal, vec3(0.0, 0.0, 1.0));
   normal = viewNormal;
   vec4 vertexColor = gl_Color;
   materialId = mc_Entity.x;
   foliageWindMask = float(isFoliageWindBlock(mc_Entity.x));

   float vertexIsLava = float(mc_Entity.x == MATERIAL_HOT_LAVA);
   isLava = vertexIsLava;
   #if defined(THE_NETHER) && NETHER_LAVA_STABILIZATION > 0
   lavaFrameAdjustment = 0.0;
   if (vertexIsLava > 0.5)
      lavaFrameAdjustment = getLavaFrameGain(texture, vertexTexUV, spriteMid, gl_Normal, atlasSize) - 1.0;
   #endif
   vec3 materialEffects = getMaterialEffectData(mc_Entity.x);
   hotSourceMask = materialEffects.x;
   hotGlowSourceMask = materialEffects.y;
   emissiveColorFamily = materialEffects.z;
   getSunAndUpVectors(timeAngle, sunVec, upVec);

   if (vertexIsLava > 0.9) {
      vertexColor.rgb = mix(vec3(0.8, 0.5, 0.3), vec3(1.0), rescale(vertexColor.rgb, vec3(0.54), vec3(0.9)));
   }
   color = vertexColor;

   vec3 vertexWorldPos = getWorldPosition();
   worldPos = vertexWorldPos;
   #ifdef YS_FOLIAGE_AT_MIDBLOCK
      if (foliageWindMask > 0.5) {
         vec3 midWorldPos = (gbufferModelViewInverse * (gl_ModelViewMatrix * vec4(gl_Vertex.xyz + at_midBlock.xyz / 64.0, 1.0))).xyz;
         foliageGustXZ = floor(midWorldPos.xz + cameraPosition.xz) + 0.5;
      } else {
         foliageGustXZ = vec2(0.0);
      }
   #endif
   float vertexFogMix = getFogMix(vertexWorldPos);
   fogMix = vertexFogMix;

   #ifdef YS_DIRECTIONAL_LIGHT_ACTIVE
      diffuse = getDiffuse(vertexLightUV.t, viewNormal, vertexFogMix);
      sunColor = getSunColor(vertexLightUV.t);
   #endif
}
