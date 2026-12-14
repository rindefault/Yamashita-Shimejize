varying vec2 texUV;
varying float alpha;
varying float shadowMaterialId;
varying float shadowCutoutMask;
varying vec3 shadowLeafPosition;
varying vec3 shadowLeafNormal;

attribute vec4 mc_Entity;

uniform int renderStage;
uniform vec3 cameraPosition;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

#include "/shader.h"
#include "/common/shadow_foliage_capabilities.glsl"
#include "/common/getShadowDistortion.glsl"
#include "/common/material_ids.glsl"

#ifdef YS_SHADOW_FOLIAGE_WIND_ACTIVE
attribute vec4 mc_midTexCoord;
#ifdef YS_FOLIAGE_AT_MIDBLOCK
attribute vec3 at_midBlock;
#endif
varying vec4 shadowFoliageSpriteBounds;
varying vec2 shadowFoliageLocalUV;
varying float shadowFoliageSkyUV;
varying vec2 shadowFoliageWorldXZ;
#endif

void clipShadowVertex() {
   // Iris/Sodium still links this program when all shadow work is disabled.
   // Keep the real renderer transform (including its required region offset)
   // live in x/y/w; a constant position lets the linker remove that uniform.
   // z > |w| clips the whole primitive for either depth convention. The
   // doubled magnitude also keeps the margin representable for large w.
   gl_Position = ftransform();
   gl_Position.z = 2.0 * abs(gl_Position.w) + 1.0;
   texUV = vec2(0.0);
   alpha = 0.0;
   shadowMaterialId = 0.0;
   shadowCutoutMask = 0.0;
   shadowLeafPosition = vec3(0.0);
   shadowLeafNormal = vec3(0.0);
   #ifdef YS_SHADOW_FOLIAGE_WIND_ACTIVE
      shadowFoliageSpriteBounds = vec4(0.0);
      shadowFoliageLocalUV = vec2(0.0);
      shadowFoliageSkyUV = 0.0;
      shadowFoliageWorldXZ = vec2(0.0);
   #endif
}

// renderStage is the only loader-owned, material-independent way to separate
// world geometry from entities in a shared shadow program. Both Iris and
// OptiFine 1.19.4+ expose these core stages. If an older loader does not expose
// the complete set, modes 2/3 deliberately keep unknown casters instead of
// guessing from mc_Entity (that attribute is only defined for mapped blocks).
#ifdef MC_RENDER_STAGE_TERRAIN_SOLID
   #ifdef MC_RENDER_STAGE_ENTITIES
      #ifdef MC_RENDER_STAGE_BLOCK_ENTITIES
         #define YS_HAS_EXACT_SHADOW_STAGE_CLASSIFICATION
      #endif
   #endif
#endif

#ifdef YS_HAS_EXACT_SHADOW_STAGE_CLASSIFICATION
bool isWorldShadowStage(int stage) {
   bool isWorld = stage == MC_RENDER_STAGE_TERRAIN_SOLID;
   #ifdef MC_RENDER_STAGE_TERRAIN_CUTOUT
      isWorld = isWorld || stage == MC_RENDER_STAGE_TERRAIN_CUTOUT;
   #endif
   #ifdef MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED
      isWorld = isWorld || stage == MC_RENDER_STAGE_TERRAIN_CUTOUT_MIPPED;
   #endif
   #ifdef MC_RENDER_STAGE_TERRAIN_TRANSLUCENT
      isWorld = isWorld || stage == MC_RENDER_STAGE_TERRAIN_TRANSLUCENT;
   #endif
   #ifdef MC_RENDER_STAGE_CLOUDS
      isWorld = isWorld || stage == MC_RENDER_STAGE_CLOUDS;
   #endif
   return isWorld;
}

bool isEntityShadowStage(int stage) {
   return stage == MC_RENDER_STAGE_ENTITIES
       || stage == MC_RENDER_STAGE_BLOCK_ENTITIES;
}
#endif

bool shouldClipShadowStage() {
    #if SHADOW_MODE == 0
       #ifdef YS_AUX_SHADOW_DATA_ACTIVE
          // These casters feed only independent air/water lighting. Surface
          // receivers remain disabled by YS_SHADOW_MAP_ACTIVE.
          return false;
       #else
       return true;
       #endif
   #elif SHADOW_MODE == 1
      return false;
   #elif defined(YS_HAS_EXACT_SHADOW_STAGE_CLASSIFICATION)
      bool isWorld = isWorldShadowStage(renderStage);
      bool isEntity = isEntityShadowStage(renderStage);
      #if SHADOW_MODE == 2
         return isEntity;
      #else
         return isWorld;
      #endif
   #else
      // Exact category metadata is unavailable. Preserve a complete W&E map;
      // leaking neither terrain nor entities is preferable to a material-ID
      // whitelist that changes as chunks, resource packs or mods change.
      return false;
   #endif
}

void main() {
   #if defined(THE_NETHER) || defined(THE_END) || defined(NETHER) || defined(END)
      // Keep the renderer-owned shadow pipeline alive so Minecraft does not
      // fall back to circular entity blobs, but clip every caster in dimensions
      // where this pack has no directional shadow receiver. This avoids paying
      // for an unused Nether/End shadow map.
      clipShadowVertex();
      return;
   #endif

   if (shouldClipShadowStage()) {
      clipShadowVertex();
      return;
   }

   // Let the renderer supply the complete transform for every caster type.
   // chunkOffset is terrain-specific state and must never be applied to
   // entities by this shared shadow program.
   gl_Position = ftransform();
   gl_Position.xyz = getShadowDistortion(gl_Position.xyz);

   texUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
   alpha = gl_Color.a;
   shadowMaterialId = mc_Entity.x;
   shadowCutoutMask = float(isFoliageWindBlock(mc_Entity.x));
   #ifdef YS_SHADOW_FOLIAGE_WIND_ACTIVE
      vec2 foliageSpriteMid = (gl_TextureMatrix[0] * vec4(mc_midTexCoord.xy, 0.0, 1.0)).xy;
      shadowFoliageLocalUV = texUV - foliageSpriteMid;
      vec2 foliageSpriteHalf = abs(shadowFoliageLocalUV);
      shadowFoliageSpriteBounds = vec4(foliageSpriteMid - foliageSpriteHalf,
                                      foliageSpriteMid + foliageSpriteHalf);
      shadowFoliageSkyUV = (gl_TextureMatrix[1] * gl_MultiTexCoord1).y;
      shadowFoliageWorldXZ = vec2(0.0);
      if (shadowCutoutMask > 0.5) {
         #ifdef YS_FOLIAGE_AT_MIDBLOCK
            vec3 windLightPos = (gl_ModelViewMatrix * vec4(gl_Vertex.xyz + at_midBlock.xyz / 64.0, 1.0)).xyz
                              - shadowModelView[3].xyz;
            mat3 windLightRot = mat3(shadowModelView);
            shadowFoliageWorldXZ = floor(vec2(dot(windLightRot[0], windLightPos),
                                              dot(windLightRot[2], windLightPos)) + cameraPosition.xz) + 0.5;
         #else
            vec3 windLightPos = (gl_ModelViewMatrix * gl_Vertex).xyz - shadowModelView[3].xyz;
            mat3 windLightRot = mat3(shadowModelView);
            shadowFoliageWorldXZ = vec2(dot(windLightRot[0], windLightPos),
                                        dot(windLightRot[2], windLightPos)) + cameraPosition.xz;
         #endif
      }
   #endif
   shadowLeafPosition = vec3(0.0);
   shadowLeafNormal = vec3(0.0);
   if (getDecodedMaterialId(mc_Entity.x) == 10061.0) {
      // Preserve the actual, unwarped caster surface as a varying. Analytic
      // inverse radial distortion cannot undo rasterised vertex interpolation.
      vec3 lightPosition = (gl_ModelViewMatrix * gl_Vertex).xyz
                         - shadowModelView[3].xyz;
      mat3 lightRotation = mat3(shadowModelView);
      shadowLeafPosition = vec3(dot(lightRotation[0], lightPosition),
                                dot(lightRotation[1], lightPosition),
                                dot(lightRotation[2], lightPosition));
      vec3 lightNormal = gl_NormalMatrix * gl_Normal;
      lightNormal *= inversesqrt(max(dot(lightNormal, lightNormal), 1e-20));
      shadowLeafNormal = vec3(dot(lightRotation[0], lightNormal),
                              dot(lightRotation[1], lightNormal),
                              dot(lightRotation[2], lightNormal));
   }
}
