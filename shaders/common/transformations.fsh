#ifndef YS_TRANSFORMATIONS_FSH
#define YS_TRANSFORMATIONS_FSH

uniform ivec2 atlasSize;

vec2 projectViewToUv(vec3 screen) {
   return ((0.5*perspectiveDivide(gbufferProjection * vec4(screen, 1.0)) + 0.5).st);
}

vec2 computeTexelOffsetFromDerivatives(vec2 uv, vec4 texelSize,
                                      vec2 derivativeDx, vec2 derivativeDy) {
   // This is an offset in the UV derivative basis, paired with snapToTexel,
   // not a standalone perspective-projected screen displacement. On a triangle
   // the position/lightmap/colour varyings are affine in UV, so applying their
   // SAME derivative basis reconstructs the atlas centre even in perspective.
   // Condition the inverse in actual texels. A fixed epsilon in normalized
   // atlas UV disabled snapping on close blocks and large atlases, precisely
   // where the individual texels are most visible.
   vec2 texelPosition = uv * texelSize.zw;
   vec2 texelDelta = floor(texelPosition) + 0.5 - texelPosition;
   // A large atlas origin must not enter the derivative subtraction. Terrain
   // supplies UV-minus-quad-mid interpolated from the vertex stage: subtracting
   // the midpoint here would be too late to recover interpolation precision.
   // The actual sample/floor coordinate above remains the original atlas UV.
   vec2 texelDx = derivativeDx * texelSize.zw;
   vec2 texelDy = derivativeDy * texelSize.zw;
   float determinant = texelDx.x * texelDy.y - texelDy.x * texelDx.y;
   float axisProduct = dot(texelDx, texelDx) * dot(texelDy, texelDy);
   if (axisProduct < 1e-30 || determinant * determinant <= axisProduct * 1e-8) {
      return vec2(0.0);
   }
   vec2 screenOffset = vec2(
      texelDelta.x * texelDy.y - texelDelta.y * texelDy.x,
      texelDelta.y * texelDx.x - texelDelta.x * texelDx.y) / determinant;
   // Once an atlas texel is smaller than a screen pixel it must integrate
   // rather than switch between distant samples as the camera moves.
   float footprint = max(length(texelDx), length(texelDy));
   return screenOffset * (1.0 - smoothstep(0.75, 1.50, footprint));
}

#ifndef YS_COMPUTE_SHADER
vec2 computeTexelOffset(vec2 uv, vec4 texelSize, vec2 derivativeUV) {
   vec2 derivativeDx = dFdx(derivativeUV);
   vec2 derivativeDy = dFdy(derivativeUV);
   return computeTexelOffsetFromDerivatives(uv, texelSize, derivativeDx, derivativeDy);
}

vec2 computeTexelOffset(vec2 uv, vec4 texelSize) {
   return computeTexelOffset(uv, texelSize, uv);
}

vec2 computeTexelOffset(sampler2D tex, vec2 uv, vec2 derivativeUV, float densityScale) {
#ifndef YS_GLSL_MODERN
   vec2 texSize = vec2(
      max(float(atlasSize.x), 1.0),
      max(float(atlasSize.y), 1.0));
   if (texSize.x <= 1.0 || texSize.y <= 1.0) return vec2(0.0);
   texSize *= max(densityScale, 0.0625);
   vec4 texelSize = vec4(1.0 / texSize.xy, texSize.xy);
   return computeTexelOffset(uv, texelSize, derivativeUV);
#else
   vec2 texSize = vec2(ivec2(textureSize(tex, 0))) * max(densityScale, 0.0625);
   vec4 texelSize = vec4(1.0 / texSize.xy, texSize.xy);

   return computeTexelOffset(uv, texelSize, derivativeUV);
#endif
}

vec2 computeTexelOffset(sampler2D tex, vec2 uv, float densityScale) {
   return computeTexelOffset(tex, uv, uv, densityScale);
}

vec2 computeTexelOffset(sampler2D tex, vec2 uv, vec2 derivativeUV) {
   return computeTexelOffset(tex, uv, derivativeUV, 1.0);
}

vec2 computeTexelOffset(sampler2D tex, vec2 uv) {
   return computeTexelOffset(tex, uv, 1.0);
}
#endif

// Terrain captures the quad derivatives before alpha rejection. These overloads
// only reconstruct values; they are safe after discard and retain the original
// multiply/add/clamp order, including the legacy one-unit offset bound.
vec4 snapToTexel(vec4 value, vec2 texelOffset, vec4 dx, vec4 dy) {
   vec4 valueOffset = dx * texelOffset.x + dy * texelOffset.y;
   valueOffset = clamp(valueOffset, -1.0, 1.0);
   return value + valueOffset;
}

vec3 snapToTexel(vec3 value, vec2 texelOffset, vec3 dx, vec3 dy) {
   vec3 valueOffset = dx * texelOffset.x + dy * texelOffset.y;
   valueOffset = clamp(valueOffset, -1.0, 1.0);
   return value + valueOffset;
}

vec2 snapToTexel(vec2 value, vec2 texelOffset, vec2 dx, vec2 dy) {
   vec2 valueOffset = dx * texelOffset.x + dy * texelOffset.y;
   valueOffset = clamp(valueOffset, -1.0, 1.0);
   return value + valueOffset;
}

float snapToTexel(float value, vec2 texelOffset, float dx, float dy) {
   float valueOffset = dx * texelOffset.x + dy * texelOffset.y;
   valueOffset = clamp(valueOffset, -1.0, 1.0);
   return value + valueOffset;
}

#ifndef YS_COMPUTE_SHADER
vec4 snapToTexel(vec4 value, vec2 texelOffset) {
   vec4 dx = dFdx(value);
   vec4 dy = dFdy(value);

   vec4 valueOffset = dx * texelOffset.x + dy * texelOffset.y;
   valueOffset = clamp(valueOffset, -1.0, 1.0);

   return value + valueOffset;
}

vec3 snapToTexel(vec3 value, vec2 texelOffset) {
   vec3 dx = dFdx(value);
   vec3 dy = dFdy(value);

   vec3 valueOffset = dx * texelOffset.x + dy * texelOffset.y;
   valueOffset = clamp(valueOffset, -1.0, 1.0);

   return value + valueOffset;
}

vec2 snapToTexel(vec2 value, vec2 texelOffset) {
   vec2 dx = dFdx(value);
   vec2 dy = dFdy(value);

   vec2 valueOffset = dx * texelOffset.x + dy * texelOffset.y;
   valueOffset = clamp(valueOffset, -1.0, 1.0);

   return value + valueOffset;
}

float snapToTexel(float value, vec2 texelOffset) {
   float dx = dFdx(value);
   float dy = dFdy(value);

   float valueOffset = dx * texelOffset.x + dy * texelOffset.y;
   valueOffset = clamp(valueOffset, -1.0, 1.0);

   return value + valueOffset;
}
#endif

vec3 viewToPlayer(vec3 pos) {
   return mat3(gbufferModelViewInverse) * pos + gbufferModelViewInverse[3].xyz;
}

vec3 playerToView(vec3 pos) {
   return mat3(gbufferModelView) * pos + gbufferModelView[3].xyz;
}

#include "/common/view_reconstruction.glsl"

vec3 reconstructViewPosition(vec2 uv, float depth) {
   return perspectiveDivide(gbufferProjectionInverse * vec4(2.0*vec3(uv, depth) - 1.0, 1.0));
}

vec3 rotateWorldToView(vec3 world) {
   return mat3(gbufferModelView) * world;
}

#endif
