#ifndef YS_LEAF_SHADOW_RECEIVER_GLSL
#define YS_LEAF_SHADOW_RECEIVER_GLSL

// A leaf cube represents a thin volume, not an opaque wall at its silhouette.
// At grazing incidence the face has zero projected area before radial warp;
// its warped vertex chords and the analytic receiver curve do not coincide.
// Sample just inside this leaf volume instead of on that unstable boundary.
// This is a material receiver model, NOT a change to caster alpha or map size.
vec3 getLeafShadowReceiverPosition(vec3 playerPosition, vec3 geometricWorldNormal) {
#if SHADOW_PROJECTION == 1 && defined(IS_GBUFFERS_TERRAIN) && defined(YS_SHADOW_MAP_ACTIVE)
   vec3 axisNormal = sign(geometricWorldNormal)
      * step(vec3(0.999), abs(geometricWorldNormal));
   if (dot(axisNormal, axisNormal) < 0.5) return playerPosition;
   vec3 towardsLight = vec3(shadowModelView[0].z, shadowModelView[1].z,
                            shadowModelView[2].z);
   float alignment = abs(dot(axisNormal, towardsLight));
   // The existing smoothstep is exactly one here: no inset is possible, so
   // do not reconstruct the block-face phase for an unchanged receiver.
   if (alignment >= 0.20) return playerPosition;
   // Do not move inset/slab/custom leaf cards merely because they have an
   // axis-aligned normal. Only a face on the actual block boundary qualifies.
   float faceCoordinate = dot(playerPosition + fract(cameraPosition), abs(axisNormal));
   float facePhase = fract(faceCoordinate);
   if (min(facePhase, 1.0 - facePhase) > 0.002) return playerPosition;

   float grazingWeight = 1.0 - smoothstep(0.08, 0.20, alignment);
   // Constant world-space inset of three vanilla texels; walking cannot
   // change its size.
   // Non-grazing faces, non-cube geometry and the uniform path stay unchanged.
   return playerPosition - axisNormal * (0.1875 * grazingWeight);
#else
   return playerPosition;
#endif
}

#endif
