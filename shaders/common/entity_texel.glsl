#ifndef YS_ENTITY_TEXEL_GLSL
#define YS_ENTITY_TEXEL_GLSL

vec3 getEntityShadowSamplePosition(sampler2D entityTexture, vec2 uv, vec3 playerPos) {
   #if SHADOW_PIXEL <= 0
      return playerPos;
   #else
      #ifdef IS_IRIS
         // Iris upgrades legacy raster programs to GLSL 330 before linking.
         // Query the draw's sampler; a bind-time size uniform can be stale.
         vec2 textureDimensions = vec2(textureSize(entityTexture, 0));
      #elif defined(YS_ENTITY_TEXTURE_SIZE_EXT) && defined(GL_EXT_gpu_shader4)
         vec2 textureDimensions = vec2(textureSize2D(entityTexture, 0));
      #else
         // Legacy loaders without a bound-texture query keep the receiver
         // continuous. Never substitute a terrain atlas or a guessed skin size.
         vec2 textureDimensions = vec2(0.0);
      #endif
      vec2 gridDimensions = textureDimensions * (float(SHADOW_PIXEL) / 16.0);
      // Resolve every derivative before any fragment-dependent validity test.
      // These are the SAME original, animated triangle bases: world position
      // is affine in its texture coordinates even under perspective.
      vec2 texelDx = dFdx(uv) * gridDimensions;
      vec2 texelDy = dFdy(uv) * gridDimensions;
      vec3 positionDx = dFdx(playerPos);
      vec3 positionDy = dFdy(playerPos);
      if (textureDimensions.x < 1.0 || textureDimensions.y < 1.0) return playerPos;

      // Normalise the inverse's conditioning test. A very magnified but valid
      // skin must not become continuous because determinant^2 underflows.
      float basisScale = max(max(abs(texelDx.x), abs(texelDx.y)),
                             max(abs(texelDy.x), abs(texelDy.y)));
      if (!(basisScale > 1e-20) || basisScale > 1e20) return playerPos;
      vec2 basisDx = texelDx / basisScale;
      vec2 basisDy = texelDy / basisScale;
      float determinant = basisDx.x * basisDy.y - basisDy.x * basisDx.y;
      float axisProduct = dot(basisDx, basisDx) * dot(basisDy, basisDy);
      if (determinant * determinant <= axisProduct * 1e-8) return playerPos;

      // Each UV axis has its own screen-space gradient length. On an oblique
      // limb one axis can be subpixel while the other still spans many pixels.
      // Fading both from max(length(dFdx(uv)), length(dFdy(uv))) erased that
      // visible grid and made its fade change when the camera rolled.
      vec2 axisFootprint = vec2(length(vec2(texelDx.x, texelDy.x)),
                                length(vec2(texelDx.y, texelDy.y)));
      vec2 resolvedAxes = vec2(1.0) - smoothstep(vec2(0.75), vec2(1.50), axisFootprint);
      vec2 texelPosition = uv * gridDimensions;
      vec2 texelDelta = (floor(texelPosition) + 0.5 - texelPosition) * resolvedAxes;
      vec2 screenOffset = vec2(
         texelDelta.x * basisDy.y - texelDelta.y * basisDy.x,
         texelDelta.y * basisDx.x - texelDelta.x * basisDx.y)
         / determinant / basisScale;

      // Do not clamp displacement in world axes: a large model/coarse texel
      // can legitimately need >1 block. Such a clamp changes its centre from
      // fragment to fragment and can move rotated receivers off their plane.
      return playerPos + positionDx * screenOffset.x + positionDy * screenOffset.y;
   #endif
}

#endif
