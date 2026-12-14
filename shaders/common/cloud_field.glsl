#ifndef YS_CLOUD_FIELD_GLSL
#define YS_CLOUD_FIELD_GLSL

#ifndef YS_CLOUD_TEX
  #define YS_CLOUD_TEX() cloudstex
#endif

// Include after shader.h and declarations of cloudstex/frameTimeCounter.
// The cloud renderer, terrain shadows and atmospheric shafts all query this
// same world-space mask, with the same cell size, wrap, scroll and layer seeds.
const float CLOUD_WORLD_CELL_SIZE = 9.0;
const float CLOUD_SCROLL_SPEED = 1.7066666667;
// Offset all cloud box planes by 1/32 block so no horizontal terrace or
// vertical wall can lie coplanar with 1/16-block Minecraft block faces.
const float CLOUD_BLOCK_PLANE_OFFSET = 0.03125;

float getCloudCellSize(float seed) {
  // The upper deck has half the vertical envelope. A smaller footprint keeps
  // its whole banks compact instead of flattening primary-sized masses.
  return seed == 1500.0 ? CLOUD_WORLD_CELL_SIZE * (2.0 / 3.0) : CLOUD_WORLD_CELL_SIZE;
}

// The high veil is subordinate to the main bank. Use the same optical
// weight for visible alpha and the corresponding upper-layer solar shadow.
float getCloudLayerDensity(float seed) {
  return seed == 1500.0 ? 0.45 * float(CLOUD_LAYER2_AMOUNT) : 1.0;
}

vec2 getCloudCellBounds(float layerBot, float layerTop, float packedR, float seed) {
  // RGBA16 normalized payload: occupancy/dense flags occupy the high bits;
  // The eight height bits are zero in empty columns. The low six bits hold
  // an occupied component ID or two capped empty-space distances.
  // Independent endpoints span the full bank height on a 16-level grid.
  // The offline solid union guarantees one connected vertical interval per
  // column; no horizontal slab is required to connect all occupied cells.
  // Both decks decode actual volume endpoints. The high deck still selects
  // sparse crown groups; selection does not flatten their height profiles.
  float code = floor(packedR * 65535.0 + 0.5);
  float profile = floor(mod(code, 16384.0) / 64.0);
  float lower = mod(profile, 16.0) * (1.0 / 16.0);
  float upper = max(lower + 1.0 / 16.0,
      (floor(profile / 16.0) + 1.0) * (1.0 / 16.0));
  return vec2(layerBot) + (layerTop - layerBot) * vec2(lower, upper);
}

vec2 getCloudLayerBounds(float bottom, float thickness) {
  float height = max(thickness * float(CLOUD_VERTICAL_STRETCH), 0.001);
  float shiftedBottom = bottom - CLOUD_BLOCK_PLANE_OFFSET;
  return vec2(shiftedBottom, shiftedBottom + height);
}

vec2 getCloudLayer1Bounds() {
  return getCloudLayerBounds(float(CLOUD_LAYER1_HEIGHT), float(CLOUD_LAYER1_THICKNESS));
}

vec2 getCloudLayer2Bounds() {
  return getCloudLayerBounds(float(CLOUD_LAYER2_HEIGHT), float(CLOUD_LAYER2_THICKNESS));
}

vec2 getCloudMaskTextureSize() {
  #ifndef YS_GLSL_MODERN
    return vec2(256.0);
  #else
    return vec2(ivec2(textureSize(YS_CLOUD_TEX(), 0)));
  #endif
}

float getCloudScroll() {
  // Base displacement; each layer scales it to its own world-space grid.
  return frameTimeCounter * CLOUD_SCROLL_SPEED * float(CLOUD_SPEED);
}

float getCloudLayerScroll(float seed) {
  // Both masks move one 256-cell period per hour (2304m primary,1536m upper).
  return getCloudScroll() * (getCloudCellSize(seed) / 24.0);
}

vec2 getCloudGridOffset(float seed) {
  return vec2(getCloudLayerScroll(seed) + seed, seed * 0.5) + vec2(CLOUD_BLOCK_PLANE_OFFSET);
}

// Cloud-face texels follow their authored cube dimensions and moving lattice.
// Rays, occupied endpoints and transparent receiver positions stay unsnapped.
vec3 getCloudLightSamplePosition(vec3 worldPosition, float seed) {
  #if LIGHT_PIXEL_DENSITY > 0
    vec2 gridOffset = getCloudGridOffset(seed);
    vec2 bounds = seed == 1500.0 ? getCloudLayer2Bounds() : getCloudLayer1Bounds();
    // Sixteen texels per large cloud cube must remain visible; applying the
    // terrain's sixteen-per-metre grid here made its colour look continuous.
    float cellSize = getCloudCellSize(seed);
    // Thickness scales occupied intervals, not the material on their faces.
    float texelSize = cellSize / float(LIGHT_PIXEL_DENSITY);
    vec3 offset = vec3(gridOffset.x, -bounds.x, gridOffset.y);
    return (floor((worldPosition + offset) / texelSize) + 0.5)
        * texelSize - offset;
  #else
    return worldPosition;
  #endif
}

vec4 sampleRawCloudCellData(vec2 cell, float seed) {
  #if !defined(IS_IRIS) && defined(MC_VERSION) && MC_VERSION < 11300
    // OptiFine < 1.13 lacks raw RGBA16 .dat bindings. Decode the lossless 512x512
    // 24-bit RGB8 cloud_legacy.png (upper half: hi/lo RGB pairs, lower half: hi/lo A).
    vec2 wrapped = mod(floor(cell) + vec2(seed * 11.0, seed * 3.0), 256.0);
    vec2 invSize = vec2(1.0 / 512.0);
    vec2 uvHi = vec2(wrapped.x * 2.0 + 0.5, wrapped.y + 0.5) * invSize;
    vec2 uvLo = vec2(wrapped.x * 2.0 + 1.5, wrapped.y + 0.5) * invSize;
    vec2 uvA  = vec2(wrapped.x + 0.5, wrapped.y + 256.5) * invSize;
    #if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod) || defined(YS_TEXTURE_GRAD_ARB) || defined(YS_DEFERRED_CLOUD_LOD)
      vec3 hi  = floor(texture2DLod(YS_CLOUD_TEX(), uvHi, 0.0).rgb * 255.0 + 0.5);
      vec3 lo  = floor(texture2DLod(YS_CLOUD_TEX(), uvLo, 0.0).rgb * 255.0 + 0.5);
      vec2 chA = floor(texture2DLod(YS_CLOUD_TEX(), uvA,  0.0).rg  * 255.0 + 0.5);
    #else
      vec3 hi  = floor(texture2D(YS_CLOUD_TEX(), uvHi, -16.0).rgb * 255.0 + 0.5);
      vec3 lo  = floor(texture2D(YS_CLOUD_TEX(), uvLo, -16.0).rgb * 255.0 + 0.5);
      vec2 chA = floor(texture2D(YS_CLOUD_TEX(), uvA,  -16.0).rg  * 255.0 + 0.5);
    #endif
    return vec4(hi * 256.0 + lo, chA.x * 256.0 + chA.y) * (1.0 / 65535.0);
  #elif defined(YS_DEFERRED_CLOUD_LOD) && !defined(YS_GLSL_MODERN)
    // The level-zero geometry texture repeats on both axes. Its upper-deck
    // translation is (1500 * vec2(11, 3)) modulo the 256-cell period.
    vec2 foldedOffset = seed == 1500.0 ? vec2(116.0, 148.0) : vec2(0.0);
    vec2 coords = (cell + foldedOffset + 0.5) * (1.0 / 256.0);
    return texture2DLod(YS_CLOUD_TEX(), coords, 0.0);
  #else
  vec2 texSize = getCloudMaskTextureSize();
  vec2 wrapped = mod(cell + vec2(seed * 11.0, seed * 3.0), texSize);
  vec2 texel = (wrapped + 0.5) / texSize;
  #ifndef YS_GLSL_MODERN
    #if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod) || defined(YS_TEXTURE_GRAD_ARB) || defined(YS_DEFERRED_CLOUD_LOD)
      vec4 cloudTexel = texture2DLod(YS_CLOUD_TEX(), texel, 0.0);
    #else
      vec4 cloudTexel = texture2D(YS_CLOUD_TEX(), texel, -16.0);
    #endif
  #else
    vec4 cloudTexel = texelFetch(YS_CLOUD_TEX(), ivec2(wrapped), 0);
  #endif
  return cloudTexel;
  #endif
}

vec4 sampleCloudCellData(vec2 cell, float seed) {
  vec4 cloudTexel = sampleRawCloudCellData(cell, seed);
  // The high flag selects sparse, supported crown groups for the high veil.
  // It is independent of the primary contour and its lighting gradient.
  // Apply to all four cells here so visible geometry and shadows agree.
  if (seed == 1500.0) cloudTexel *= step(vec4(0.75), cloudTexel);
  return cloudTexel;
}

float sampleCloudMaskTexel(vec2 cell, float seed) {
  // Empty distance hints stay below 64. Both decks classify coverage by
  // the high occupancy flag, independently of the low-bit payload.
  return step(0.5, sampleCloudCellData(cell, seed).r);
}

float getCloudCellSliceCoverage(float packedCell, float seed, vec2 sliceBounds) {
  if (packedCell < 0.5) return 0.0;
  vec2 bounds = getCloudCellBounds(0.0, 1.0, packedCell, seed);
  // Integrate the real remaining column within this normalized optical slice.
  // Decode before filtering: neither packed codes nor height indices are alpha.
  return max(min(bounds.y, sliceBounds.y) - max(bounds.x, sliceBounds.x), 0.0);
}

#if defined(IS_IRIS) && defined(OVERWORLD) && defined(IS_GBUFFERS_TERRAIN) && CLOUD_SHADOWS > 0 && CLOUD_STYLE == 2 && defined(YS_TEXTURE_GRAD_ARB)
#define YS_TERRAIN_CLOUD_SLICES
uniform sampler2D cloudReceiverSlices;
#endif

float getCloudShadowCoverage(vec2 worldCell, vec2 penumbraRadius, float seed,
                             vec2 sliceBounds, vec2 plane, bool complete) {
  // Cloud geometry occupies [cell, cell + 1]. Interpolate between its centres
  // so the 50% shadow edge stays on that same world-space boundary. Filtering
  // only receiver coverage keeps the rendered cloud silhouettes voxel-shaped.
  vec2 centredCell = worldCell - 0.5;
  vec2 baseCell = floor(centredCell);
  vec2 radiusInCells = clamp(penumbraRadius / getCloudCellSize(seed),
                            vec2(0.0625), vec2(0.5));
  vec2 weight = smoothstep(vec2(0.5) - radiusInCells,
                          vec2(0.5) + radiusInCells, fract(centredCell));
  vec4 coverage;
  #ifdef YS_TERRAIN_CLOUD_SLICES
    // Each tile integrates a full slab for the same four neighbours as cloudstex.
    // Receivers inside that slab must clip its actual geometry below the eye.
    if (complete) {
      vec2 wrapped = mod(baseCell + vec2(seed * 11.0, seed * 3.0), 256.0);
      vec2 texel = wrapped + plane * 256.0;
      #ifdef YS_GLSL_MODERN
        coverage = texelFetch(cloudReceiverSlices, ivec2(texel), 0) * (255.0 / 48.0);
      #else
        coverage = texture2DLod(cloudReceiverSlices, (texel + 0.5) / 512.0, 0.0) * (255.0 / 48.0);
      #endif
    } else
  #endif
  {
    vec4 cells = sampleCloudCellData(baseCell, seed);
    coverage = vec4(getCloudCellSliceCoverage(cells.r, seed, sliceBounds),
                    getCloudCellSliceCoverage(cells.g, seed, sliceBounds),
                    getCloudCellSliceCoverage(cells.b, seed, sliceBounds),
                    getCloudCellSliceCoverage(cells.a, seed, sliceBounds));
  }
  float coverage00 = coverage.r;
  float coverage10 = coverage.g;
  float coverage01 = coverage.b;
  float coverage11 = coverage.a;
  // Convex weights retain [0, 1] without a post-filter threshold that would
  // sharpen the penumbra back into the original binary mask.
  return mix(mix(coverage00, coverage10, weight.x),
             mix(coverage01, coverage11, weight.x), weight.y);
}

float getCloudSlabSunCoverage(vec3 absoluteWorldPos, vec3 worldLight,
                              vec2 layerBounds, vec2 sliceBounds, float seed, vec2 plane) {
  if (absoluteWorldPos.y >= sliceBounds.y) return 0.0;
  float upperLight = max(worldLight.y, 0.015);
  // One projected lookup integrates exact per-cell overlap with this slice.
  // Three slice centres approximate horizontal transport at oblique angles;
  // they are not an exact ray march through the seven physical terrace bands.
  float entryHeight = max(absoluteWorldPos.y, sliceBounds.x);
  float projectionHeight = (entryHeight + sliceBounds.y) * 0.5;
  float sunDistance = (projectionHeight - absoluteWorldPos.y) / upperLight;
  vec2 projectedXZ = absoluteWorldPos.xz + worldLight.xz * sunDistance;
  vec2 shiftedXZ = projectedXZ + getCloudGridOffset(seed);
  // A fixed angular footprint grows with cloud-to-receiver separation, and
  // stretches along the projected light direction at grazing solar angles.
  // The compact cubic kernel is bounded to one cloud cell: one packed LOD0
  // read per optical slice, with four decoded column overlaps and cubic interpolation.
  vec2 projectionSlope = worldLight.xz / upperLight;
  vec2 penumbraRadius = sunDistance * 0.035
                     * sqrt(vec2(1.0) + projectionSlope * projectionSlope);
  vec2 normalizedSlice = (vec2(entryHeight, sliceBounds.y) - vec2(layerBounds.x))
      / max(layerBounds.y - layerBounds.x, 0.001);
  return getCloudShadowCoverage(shiftedXZ / getCloudCellSize(seed),
                                penumbraRadius, seed, normalizedSlice, plane, absoluteWorldPos.y <= sliceBounds.x);
}

float getCloudLayerSunCoverage(vec3 absoluteWorldPos, vec3 worldLight, vec2 layerBounds, float seed) {
  if (seed == 1500.0)
    return getCloudSlabSunCoverage(absoluteWorldPos, worldLight, layerBounds, layerBounds, seed, vec2(1.0, 1.0));
  // Keep the accepted three-query primary budget. Independent profile heights
  // are integrated before interpolation rather than thresholded as old tiers.
  float lowerSplit = mix(layerBounds.x, layerBounds.y, 1.0 / 3.0);
  float upperSplit = mix(layerBounds.x, layerBounds.y, 2.0 / 3.0);
  float lower = getCloudSlabSunCoverage(absoluteWorldPos, worldLight,
      layerBounds, vec2(layerBounds.x, lowerSplit), seed, vec2(0.0, 0.0));
  float middle = getCloudSlabSunCoverage(absoluteWorldPos, worldLight,
      layerBounds, vec2(lowerSplit, upperSplit), seed, vec2(1.0, 0.0));
  float upper = getCloudSlabSunCoverage(absoluteWorldPos, worldLight,
      layerBounds, vec2(upperSplit, layerBounds.y), seed, vec2(0.0, 1.0));
  return lower + middle + upper;
}

float getCloudSunTransmission(vec3 absoluteWorldPos, vec3 worldLight) {
  #if CLOUD_SHADOWS > 0 && CLOUD_STYLE == 2 && defined(OVERWORLD)
    if (worldLight.y <= 0.01 || CLOUD_SHADOW_STRENGTH <= 0.0 || CLOUD_OPACITY <= 0.0) return 1.0;
    // Surface light and the low-frequency atmospheric cache use the same
    // softened coverage. Dense clouds attenuate sunlight, never sky fill or
    // block light; increasing cloud altitude cannot create black mask cells.
    float coverage1 = getCloudLayerSunCoverage(
      absoluteWorldPos, worldLight, getCloudLayer1Bounds(), 0.0);
    float coverage2 = 0.0;
    #if ENABLE_CLOUD_LAYER2 > 0
      if (CLOUD_LAYER2_AMOUNT > 0.0)
        coverage2 = getCloudLayerSunCoverage(
          absoluteWorldPos, worldLight, getCloudLayer2Bounds(), 1500.0);
    #endif
    // Coverage union avoids the clipped, flat plateaus of clamp(layer1 +
    // layer2). Both individual penumbras remain continuous through overlaps.
    float coverage = 1.0 - (1.0 - coverage1 * CLOUD_OPACITY)
        * (1.0 - coverage2 * 0.42 * getCloudLayerDensity(1500.0) * CLOUD_OPACITY);
    return 1.0 - clamp(coverage * CLOUD_SHADOW_STRENGTH * 0.58, 0.0, 0.92);
  #else
    return 1.0;
  #endif
}

#endif
