#ifndef YS_WATER_ATLAS_RELIEF_GLSL
#define YS_WATER_ATLAS_RELIEF_GLSL

#include "/common/texture_grad_capabilities.glsl"

vec4 sampleWaterAtlasTexel(sampler2D tex, vec2 uv) {
#ifdef YS_GLSL_MODERN
   return textureLod(tex, uv, 0.0);
#elif defined(YS_TEXTURE_GRAD_ARB)
   return texture2DLod(tex, uv, 0.0);
#else
   return vec4(0.0);
#endif
}

// 4-tap central-difference gradient of the actual water_still sprite, mapped
// into world (X, Z) slope. One slope per atlas texel, strictly clamped inside
// spriteBounds so neighbouring atlas tiles never bleed into the direct glint.
vec2 getWaterAtlasGlintSlope(
   sampler2D tex, vec2 uv, vec4 spriteBounds,
   vec2 posDxXZ, vec2 posDyXZ, vec2 uvDx, vec2 uvDy
) {
#if !defined(YS_GLSL_MODERN) && !defined(YS_TEXTURE_GRAD_ARB)
   return vec2(0.0);
#else
   vec2 atlas = max(vec2(atlasSize), vec2(1.0));
   vec4 bounds = floor(spriteBounds * atlas.xyxy + 0.5);
   if (min(bounds.z - bounds.x, bounds.w - bounds.y) < 2.0) return vec2(0.0);

   vec2 texUvDx = uvDx * atlas;
   vec2 texUvDy = uvDy * atlas;
   float det = texUvDx.x * texUvDy.y - texUvDx.y * texUvDy.x;
   float axisProd = dot(texUvDx, texUvDx) * dot(texUvDy, texUvDy);
   if (axisProd < 1e-30 || det * det <= axisProd * 1e-8) return vec2(0.0);

   vec2 tangentXZ = (posDxXZ * texUvDy.y - posDyXZ * texUvDx.y) / det;
   vec2 bitangentXZ = (posDyXZ * texUvDx.x - posDxXZ * texUvDy.x) / det;
   float tLen2 = dot(tangentXZ, tangentXZ);
   float bLen2 = dot(bitangentXZ, bitangentXZ);
   if (min(tLen2, bLen2) < 1e-16) return vec2(0.0);
   tangentXZ *= inversesqrt(tLen2);
   bitangentXZ *= inversesqrt(bLen2);

   vec2 low = bounds.xy + 0.5;
   vec2 high = bounds.zw - 0.5;
   vec2 center = clamp(floor(uv * atlas) + 0.5, low, high);
   float left  = luma(sampleWaterAtlasTexel(tex, clamp(center - vec2(1.0, 0.0), low, high) / atlas).rgb);
   float right = luma(sampleWaterAtlasTexel(tex, clamp(center + vec2(1.0, 0.0), low, high) / atlas).rgb);
   float down  = luma(sampleWaterAtlasTexel(tex, clamp(center - vec2(0.0, 1.0), low, high) / atlas).rgb);
   float up    = luma(sampleWaterAtlasTexel(tex, clamp(center + vec2(0.0, 1.0), low, high) / atlas).rgb);

   vec2 bodySlope = vec2(right - left, up - down) * 0.5;
   bodySlope = sign(bodySlope) * max(abs(bodySlope) - 0.008, vec2(0.0));
   bodySlope = clamp(bodySlope, vec2(-0.14), vec2(0.14)) * 2.2;
   return tangentXZ * bodySlope.x + bitangentXZ * bodySlope.y;
#endif
}

#endif
