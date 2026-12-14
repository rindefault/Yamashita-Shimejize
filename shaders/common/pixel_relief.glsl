#ifndef YS_PIXEL_RELIEF_GLSL
#define YS_PIXEL_RELIEF_GLSL

#include "/common/texture_grad_capabilities.glsl"

// A small, texture-locked shading relief; never moves geometry, UVs, alpha,
// shadow receivers or reflection planes. No screen-colour derivatives/noise.
struct PixelReliefFrame {
   vec3 tangent;
   vec3 bitangent;
   float detail;
};

PixelReliefFrame getPixelReliefFrameFromDerivatives(
   vec3 positionDx, vec3 positionDy, vec2 derivativeDx, vec2 derivativeDy,
   vec3 normalPlayer, float materialId
) {
   // Use the same vertex-local UV basis as texel lighting. Differencing large
   // normalized atlas coordinates perturbed the tangent within a flat texel.
   vec2 uvDx = derivativeDx * vec2(atlasSize);
   vec2 uvDy = derivativeDy * vec2(atlasSize);
   PixelReliefFrame frame;
   frame.tangent = vec3(0.0);
   frame.bitangent = vec3(0.0);
   frame.detail = 0.0;
   // Leaf material already returns its geometric normal in the sole consumer.
   // Keep all derivatives above on the full quad, including alpha holes, but
   // do not build/normalize an unused tangent frame for overlapping leaf faces.
   if (materialId == 10061.0) return frame;
   // Exact continuous early-out at the existing footprint >= 0.95 fade limit
   // (detail == 0.0), skipping tangent basis construction and 4 atlas reads.
   if (max(dot(uvDx, uvDx), dot(uvDy, uvDy)) >= 0.9025) return frame;
   float determinant = uvDx.x * uvDy.y - uvDx.y * uvDy.x;
   float axisProduct = dot(uvDx, uvDx) * dot(uvDy, uvDy);
   if (axisProduct < 1e-30 || determinant * determinant <= axisProduct * 1e-8)
      return frame;
   vec3 tangent = (positionDx * uvDy.y - positionDy * uvDx.y) / determinant;
   vec3 bitangent = (positionDy * uvDx.x - positionDx * uvDy.x) / determinant;
   tangent -= normalPlayer * dot(normalPlayer, tangent);
   bitangent -= normalPlayer * dot(normalPlayer, bitangent);
   float tangentLength2 = dot(tangent, tangent);
   float bitangentLength2 = dot(bitangent, bitangent);
   if (min(tangentLength2, bitangentLength2) < 1e-16) return frame;
   frame.tangent = tangent * inversesqrt(tangentLength2);
   frame.bitangent = bitangent * inversesqrt(bitangentLength2);
   // One normal belongs to the whole atlas texel, not to fractional positions
   // inside it. Fade the two-texel height gradient before it becomes subpixel;
   // central differences also reject an alternating one-texel height pattern.
   float footprint = max(length(uvDx), length(uvDy));
   frame.detail = 1.0 - smoothstep(0.35, 0.95, footprint);
   return frame;
}

vec4 getPixelReliefTexel(sampler2D tex, vec2 uv) {
#ifdef YS_GLSL_MODERN
   return textureLod(tex, uv, 0.0);
#elif defined(YS_TEXTURE_GRAD_ARB)
   return texture2DLod(tex, uv, 0.0);
#else
   return vec4(0.0);
#endif
}

float getPixelReliefHeight(vec4 sampleColor, float centerHeight) {
   // Alpha holes are not height pits. Only fully opaque neighbours contribute.
   return mix(centerHeight, luma(sampleColor.rgb), step(0.98, sampleColor.a));
}

float getPixelReliefMaterialScale(float materialId, vec3 geometricNormal) {
   float surfaceId = getDecodedMaterialId(materialId);
   // Height still comes from the actual atlas. Only the material depth scale
   // differs: tiny sand grains must not become chunky stone-shaped dents.
   // Soil needs shallow texture relief, including the dirt side/bottom of a
   // grass block. Its upward grassy face keeps the original full response.
   if (surfaceId == MATERIAL_SURFACE_EARTH) return 0.45;
   if (surfaceId == MATERIAL_SURFACE_GRASS_BLOCK && geometricNormal.y <= 0.5)
      return 0.45;
   if (surfaceId == MATERIAL_SURFACE_SAND || surfaceId == MATERIAL_SURFACE_RED_SAND)
      return 0.70;
   if (surfaceId == MATERIAL_SURFACE_SANDSTONE) return 0.75;
   if (surfaceId == MATERIAL_SURFACE_ROUGH_STONE || isAnyOreBlock(surfaceId))
      return 1.10;
   if (surfaceId == MATERIAL_SURFACE_WOOD) return 0.70;
   if (surfaceId == MATERIAL_SURFACE_BARK) return 0.85;
   return 1.0;
}

vec3 getPixelReliefNormalFromDerivatives(sampler2D tex, vec2 uv, vec4 spriteBounds,
                         vec4 unlitTexel, vec3 normalPlayer, float materialId,
                         float materialEmissionMask,
                         vec3 positionDx, vec3 positionDy,
                         vec2 derivativeDx, vec2 derivativeDy) {
#if ENABLE_PIXEL_RELIEF == 0 || (!defined(YS_GLSL_MODERN) && !defined(YS_TEXTURE_GRAD_ARB))
   return normalPlayer;
#else
   // Foliage needs transmission, not a rough normal map on its alpha cards.
   // Emission and translucent surfaces keep their dedicated material model.
   if (PIXEL_RELIEF_STRENGTH <= 0.0
       || unlitTexel.a < 0.98 || getSurfaceFoliageAmount(materialId) > 0.0
       || materialEmissionMask > 0.0) return normalPlayer;
   // Only pure construction moves here; callers captured these derivatives
   // on the complete quad before coverage/discard and shadow branches.
   PixelReliefFrame frame = getPixelReliefFrameFromDerivatives(positionDx,
      positionDy, derivativeDx, derivativeDy, normalPlayer, materialId);
   if (frame.detail <= 0.001) return normalPlayer;
   vec2 atlas = max(vec2(atlasSize), vec2(1.0));
   vec4 bounds = floor(spriteBounds * atlas.xyxy + 0.5);
   if (min(bounds.z - bounds.x, bounds.w - bounds.y) < 2.0) return normalPlayer;
   vec2 low = bounds.xy + 0.5;
   vec2 high = bounds.zw - 0.5;
   vec2 center = clamp(floor(uv * atlas) + 0.5, low, high);
   float centerHeight = luma(unlitTexel.rgb);
   float left = getPixelReliefHeight(getPixelReliefTexel(tex,
      clamp(center - vec2(1.0, 0.0), low, high) / atlas), centerHeight);
   float right = getPixelReliefHeight(getPixelReliefTexel(tex,
      clamp(center + vec2(1.0, 0.0), low, high) / atlas), centerHeight);
   float down = getPixelReliefHeight(getPixelReliefTexel(tex,
      clamp(center - vec2(0.0, 1.0), low, high) / atlas), centerHeight);
   float up = getPixelReliefHeight(getPixelReliefTexel(tex,
      clamp(center + vec2(0.0, 1.0), low, high) / atlas), centerHeight);
   // Texture-centred height differences produce ONE normal for this texel.
   // Fractional-UV bevel ramps previously cut the large texture pixel into
   // lit/dark facets: snapping shadow and specular positions cannot make a
   // changing normal constant. Keep body relief without those sub-texel bands.
   vec2 bodySlope = vec2(right - left, up - down) * 0.5;
   bodySlope = sign(bodySlope) * max(abs(bodySlope) - 0.010, vec2(0.0));
   bodySlope = clamp(bodySlope, vec2(-0.16), vec2(0.16));
   vec2 slope = bodySlope * (2.4 * frame.detail * PIXEL_RELIEF_STRENGTH
      * getPixelReliefMaterialScale(materialId, normalPlayer));
   vec3 tilt = frame.tangent * slope.x + frame.bitangent * slope.y;
   tilt *= min(1.0, 0.85 * inversesqrt(max(dot(tilt, tilt), 1e-12)));
   return normalize(normalPlayer - tilt);
#endif
}

#endif
