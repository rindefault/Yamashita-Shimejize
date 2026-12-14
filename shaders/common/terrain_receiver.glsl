#ifndef YS_TERRAIN_RECEIVER_GLSL
#define YS_TERRAIN_RECEIVER_GLSL

// Capture on the complete fragment quad, including atlas alpha holes. Keeping
// the raw basis separate lets rejected fragments skip receiver construction
// without evaluating any derivative after discard.
struct TerrainReceiverDerivatives {
   vec3 positionDx;
   vec3 positionDy;
   vec2 uvDx;
   vec2 uvDy;
   vec4 colorDx;
   vec4 colorDy;
   vec2 lightDx;
   vec2 lightDy;
   float fogDx;
   float fogDy;
};

TerrainReceiverDerivatives getTerrainReceiverDerivatives(
   vec3 playerPosition, vec2 derivativeUV, vec4 vertexColor,
   vec2 vertexLightUV, float vertexFog
) {
   TerrainReceiverDerivatives derivatives;
   derivatives.positionDx = dFdx(playerPosition);
   derivatives.positionDy = dFdy(playerPosition);
   derivatives.uvDx = dFdx(derivativeUV);
   derivatives.uvDy = dFdy(derivativeUV);
   derivatives.colorDx = dFdx(vertexColor);
   derivatives.colorDy = dFdy(vertexColor);
   derivatives.lightDx = dFdx(vertexLightUV);
   derivatives.lightDy = dFdy(vertexLightUV);
   derivatives.fogDx = dFdx(vertexFog);
   derivatives.fogDy = dFdy(vertexFog);
   return derivatives;
}

vec2 getTerrainTexelOffset(sampler2D tex, vec2 uv,
                          TerrainReceiverDerivatives derivatives, float densityScale) {
#ifndef YS_GLSL_MODERN
   vec2 texSize = vec2(max(float(atlasSize.x), 1.0), max(float(atlasSize.y), 1.0));
   if (texSize.x <= 1.0 || texSize.y <= 1.0) return vec2(0.0);
   texSize *= max(densityScale, 0.0625);
#else
   vec2 texSize = vec2(ivec2(textureSize(tex, 0))) * max(densityScale, 0.0625);
#endif
   vec4 texelSize = vec4(1.0 / texSize.xy, texSize.xy);
   return computeTexelOffsetFromDerivatives(uv, texelSize, derivatives.uvDx, derivatives.uvDy);
}

#endif
