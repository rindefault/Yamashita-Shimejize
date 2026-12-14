#ifndef YS_CLOUD_RENDER_GLSL
#define YS_CLOUD_RENDER_GLSL

#include "/common/cloud_sky_blend.glsl"

// Shared cloud geometry and shading. Include after cloud_field.glsl,
// atmosphere_state.glsl and pixel_style.glsl, with the usual cloud uniforms.
float getCloudLayerHorizontalRange(float layerBot, float layerTop) {
  float baseRange = getAtmosphereCloudRange(far, fogEnd);
  float separation = max(max(layerBot - cameraPosition.y,
                              cameraPosition.y - layerTop), 0.0);
  // Preserve the nearby layer's range. A high layer needs a wider horizontal
  // footprint: the old 768m cap removed a 1024m layer even on a 45-degree ray.
  // Distance fog and traversal consume this same bounded layer-specific range.
  return max(baseRange, min(separation * 3.0, 4096.0));
}

float getCloudRayMaxT(vec3 rayDir, float layerBot, float layerTop) {
  float horizontalRange = getCloudLayerHorizontalRange(layerBot, layerTop);
  return horizontalRange / max(length(rayDir.xz), 0.0001);
}

float getCloudDistanceFog(float hDist, float rayUp, float layerRange) {
  float baseRange = getAtmosphereCloudRange(far, fogEnd);
  return getAtmosphereCloudFog(hDist * (baseRange / layerRange), rayUp, far, fogEnd);
}

float getCloudFogDissolve(float cloudFog) {
  return pow(max(1.0 - cloudFog, 0.0), 0.65);
}

vec4 applyCloudAerialPerspective(vec4 cloudSample, float hitT, vec3 rayDir, vec3 fogTarget,
                                float layerBot, float layerTop) {
  if (cloudSample.a <= 0.0 || hitT >= 1e19) return cloudSample;

  float hDist = length(rayDir.xz) * max(hitT, 0.0);
  float layerRange = getCloudLayerHorizontalRange(layerBot, layerTop);
  float cloudFog = getCloudDistanceFog(hDist, rayDir.y, layerRange);
  float cloudDissolve = getCloudFogDissolve(cloudFog);
  // Distance fog is artistic and need not reach full opacity at the finite
  // ray cutoff. Close that support explicitly, including rays that only just
  // enter a high layer at its outer rim; traversal-budget fading alone does
  // not cover those rays because their distance INSIDE the slab is near zero.
  cloudDissolve *= 1.0 - smoothstep(layerRange * 0.85, layerRange, hDist);

  cloudSample.rgb = mix(cloudSample.rgb, fogTarget, cloudFog);
  cloudSample.a *= cloudDissolve;

  return cloudSample;
}

float getCloudHitHeight(float layerBot, float layerTop, float hitY) {
  float thickness = max(layerTop - layerBot, 0.001);
  return clamp((hitY - layerBot) / thickness, 0.0, 1.0);
}

float getCloudTopViewWeight(float layerBot, float layerTop, float alphaMul, vec3 camPos, vec3 rayDir) {
  float thickness = max(layerTop - layerBot, 0.001);
  float camH = (camPos.y - layerBot) / thickness;
  float insideUpper = smoothstep(0.22, 0.80, camH);
  float aboveLayer = smoothstep(0.80, 1.12, camH);
  float verticalWeight = max(insideUpper * 0.95, aboveLayer);
  float lookDown = smoothstep(-0.12, 0.20, -rayDir.y);
  float denseLayer = mix(0.58, 1.0, smoothstep(0.20, 0.82, alphaMul));
  return clamp(verticalWeight * lookDown * denseLayer, 0.0, 1.0);
}

float getCloudColumnCoverage(float h) {
  return clamp((h - 0.5 * h * h) * 2.0, 0.0, 1.0);
}

float getCloudEdgeOpacity(float columnDepth, float cellSize) {
  // World-space column depth gives shallow mass a soft optical response.
  // This is bounded thinness, not distance to the lateral silhouette: a thin
  // interior column may soften too. Thick cores retain their material weight.
  // One first-hit RGB per bank remains; this is not ray-length integration.
  float opticalDepth = max(columnDepth, 0.0) / max(2.0 * cellSize, 0.001);
  return 1.0 - 0.28 * exp2(-opticalDepth);
}

float getCloudCoreOpacity(float alpha, float columnDepth, float cellSize, float upperLayer) {
  // Preserve a dense primary material core without another geometry read.
  // Thin and upper columns return the previous alpha exactly; this is not
  // ray-length integration. Later near/traversal/atmospheric fades still apply.
  float coreDensity = smoothstep(3.0, 6.0,
      columnDepth / max(cellSize, 0.001)) * (1.0 - upperLayer);
  if (coreDensity > 0.0)
    return 1.0 - pow(max(1.0 - alpha, 0.0), 1.0 + 3.0 * coreDensity);
  return alpha;
}

float getCloudHitOpacity(float layerBot, float layerTop, float alphaMul,
                         vec3 camPos, vec3 rayDir, float entryY, float hitY) {
  float thickness = max(layerTop - layerBot, 0.001);
  float camH = clamp((camPos.y - layerBot) / thickness, 0.0, 1.25);
  float hitH = getCloudHitHeight(layerBot, layerTop, hitY);
  float entryH = getCloudHitHeight(layerBot, layerTop, entryY);
  float topViewWeight = getCloudTopViewWeight(layerBot, layerTop, alphaMul, camPos, rayDir);
  float coverH = mix(hitH, max(max(hitH, entryH), camH * 0.88), topViewWeight);
  float topViewAlpha = alphaMul * mix(0.56, 0.92, sqrt(getCloudColumnCoverage(coverH)));
  return getCloudOpacity(hitH, alphaMul, topViewAlpha, topViewWeight);
}

#if defined(OVERWORLD) && CLOUD_STYLE == 2
AtmosphereState getCloudAirState() {
  #ifdef YS_CLOUD_FRAME_FRAGMENT
    return readCloudFrameAtmosphere();
  #else
    return getAtmosphereState(timeAngle, skyColor, fogColor, rainStrength, rainFactor);
  #endif
}
#endif

vec3 getCloudWorldSunDir() {
  #ifdef YS_CLOUD_FRAME_FRAGMENT
    return cloudFrameSun.xyz;
  #else
  // Cloud sunlight must not abruptly reverse at the shadow-map moon handoff.
  return getAtmosphereSunDirection(timeAngle);
  #endif
}

vec3 getCloudSkyGradientColor(vec3 rayDir, vec3 sunDir, AtmosphereState atmosphere) {
  float VdotU = dot(rayDir, vec3(0.0, 1.0, 0.0));
  // The sky lobe follows the sun even after shadowLightPosition switches to
  // the moon. Surface fog and the sky pass use this same solar direction.
  float VdotS = dot(rayDir, sunDir);
  #ifdef YS_COMPUTE_SHADER
    vec2 cloudFragCoord = vec2(gl_GlobalInvocationID.xy) * 2.0 + 1.0;
  #else
    vec2 cloudFragCoord = gl_FragCoord.xy;
  #endif
  return getStyledAtmosphereColor(
    evaluateAtmosphereSky(atmosphere, VdotU, VdotS), cloudFragCoord);
}

// Two broad light probes in the same packed column field as the visible
// geometry. Decode before interpolating: interpolated bitfields are not density.
// This replaces the projected outline search, not the camera's exact DDA.
float getCloudProbeOcclusion(vec3 worldPos, float seed, vec2 layerBounds, float softness) {
  #if defined(YS_GLSL_MODERN) || defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod) || defined(YS_TEXTURE_GRAD_ARB)
    // Even the fullest packed column has zero support outside this band.
    // Keep the implicit-LOD fallback sample in its original control flow.
    if (worldPos.y <= layerBounds.x - softness || worldPos.y >= layerBounds.y + softness)
      return 0.0;
  #endif
  vec2 scroll = getCloudGridOffset(seed);
  vec2 grid = (worldPos.xz + scroll) / getCloudCellSize(seed) - 0.5;
  vec4 packedCells = sampleCloudCellData(floor(grid), seed);
  vec2 r = getCloudCellBounds(layerBounds.x, layerBounds.y, packedCells.r, seed);
  vec2 g = getCloudCellBounds(layerBounds.x, layerBounds.y, packedCells.g, seed);
  vec2 b = getCloudCellBounds(layerBounds.x, layerBounds.y, packedCells.b, seed);
  vec2 a = getCloudCellBounds(layerBounds.x, layerBounds.y, packedCells.a, seed);
  vec4 lower = vec4(r.x, g.x, b.x, a.x);
  vec4 upper = vec4(r.y, g.y, b.y, a.y);
  vec4 occupied = step(vec4(0.5), packedCells);
  vec4 cover = smoothstep(lower - vec4(softness), lower + vec4(softness), vec4(worldPos.y))
      * (vec4(1.0) - smoothstep(upper - vec4(softness), upper + vec4(softness), vec4(worldPos.y))) * occupied;
  vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(grid));
  return mix(mix(cover.r, cover.g, f.x), mix(cover.b, cover.a, f.x), f.y);
}

float getCloudLightVisibility(vec3 worldPos, vec3 lightDir, float seed, vec2 layerBounds) {
  float cellSize = getCloudCellSize(seed);
  // These are volume samples, not surface-shadow rays. A voxel-face bias
  // moved the sampled light whenever the visible staircase changed axis.
  vec3 origin = worldPos + lightDir * (cellSize * 0.08);
#if CLOUD_LIGHTING_STYLE == 2
  // One broad volume footprint softens the local self-shadow.
  float cover = getCloudProbeOcclusion(origin + lightDir * (cellSize * 1.43),
      seed, layerBounds, cellSize * 0.64);
  return 1.0 - 0.70 * cover;
#else
  float nearCover = getCloudProbeOcclusion(origin + lightDir * (cellSize * 0.9),
      seed, layerBounds, cellSize * 0.45);
  float farCover = getCloudProbeOcclusion(origin + lightDir * (cellSize * 2.6),
      seed, layerBounds, cellSize * 0.9);
  // Multiple scattering keeps occluded cloud faces softly lit. This bounded
  // local approximation is not a second raymarch or a terrain shadow map.
  return 1.0 - 0.48 * nearCover - 0.22 * farCover;
#endif
}

vec3 getCloudLightingNormal(vec2 edgeGradient, float relativeHeight) {
  // Illuminate the bank, not the slope of each lower terrace. Occupied
  // support supplies a real exterior direction; the vertical lobe is broad.
  float upperWeight = smoothstep(0.12, 0.68, relativeHeight);
  float vertical = 2.0 * upperWeight - 1.0;
  vec2 outward = -edgeGradient / max(length(edgeGradient), 1.0);
  // A crown still has an exterior shoulder when its vertical lobe is full.
  // Keep that broad bank direction instead of losing low-sun light at q=.68.
  float sideWeight = min(1.0, 1.0 - abs(vertical) + 0.50 * upperWeight);
  return vec3(outward.x * sideWeight, vertical, outward.y * sideWeight);
}

// Horizontal height differences live between pairs of occupied cell centres.
vec2 getCloudUpperSecants(vec4 cells) {
  vec4 top = mod(floor((cells * 65535.0 + 0.5) * (1.0 / 1024.0)), 16.0);
  vec4 filled = step(vec4(0.5), cells);
  return (top.ga - top.rb) * (1.0 / 16.0) * filled.ga * filled.rb;
}

// xyz: continuous mean lighting normal; w: filtered column thickness.
// Exact DDA shape, depth and alpha stay independent of this light envelope.
vec4 getCloudShadingEnvelope(vec3 worldPos, float seed, vec2 slopeAxes) {
  vec2 scroll = getCloudGridOffset(seed);
  float cellSize = getCloudCellSize(seed);
  vec2 grid = (worldPos.xz + scroll) / cellSize - 0.5;
  vec4 cells = sampleCloudCellData(floor(grid), seed);
  vec2 phase = fract(grid);
  vec2 f = smoothstep(vec2(0.0), vec2(1.0), phase);
  vec2 derivative = 6.0 * phase * (vec2(1.0) - phase);
  vec4 occupied = step(vec4(0.5), cells);
  vec4 weights = vec4((1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y),
                      (1.0 - f.x) * f.y, f.x * f.y) * occupied;
  vec4 dx = vec4(f.y - 1.0, 1.0 - f.y, -f.y, f.y) * occupied * derivative.x;
  vec4 dz = vec4(f.x - 1.0, -f.x, 1.0 - f.x, f.x) * occupied * derivative.y;
  float support = max(dot(weights, vec4(1.0)), 0.000001);
  vec2 r = getCloudCellBounds(0.0, 1.0, cells.r, seed);
  vec2 g = getCloudCellBounds(0.0, 1.0, cells.g, seed);
  vec2 b = getCloudCellBounds(0.0, 1.0, cells.b, seed);
  vec2 a = getCloudCellBounds(0.0, 1.0, cells.a, seed);
  vec4 lower = vec4(r.x, g.x, b.x, a.x);
  vec4 upper = vec4(r.y, g.y, b.y, a.y);
  vec2 envelope = vec2(dot(lower, weights), dot(upper, weights)) / support;
  vec2 edgeGradient = vec2(dot(dx, vec4(1.0)), dot(dz, vec4(1.0)));
  vec2 bounds = seed == 1500.0 ? getCloudLayer2Bounds() : getCloudLayer1Bounds();
  float bankHeight = max(bounds.y - bounds.x, 0.001);
  float thickness = max(envelope.y - envelope.x, 0.001);
  float relativeHeight = clamp(((worldPos.y - bounds.x) / bankHeight - envelope.x)
      / thickness, 0.0, 1.0);
  vec2 upperGradient = (vec2(dot(upper, dx), dot(upper, dz))
      - envelope.y * edgeGradient) / support;
  // A cap needs both slope components. The top of an adjoining lower
  // column exposes a side riser that varies only along its horizontal tangent.
  vec2 cell = floor(grid);
  vec2 side = 2.0 * step(vec2(0.5), phase) - 1.0;
#if defined(YS_GLSL_MODERN) || defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod) || defined(YS_TEXTURE_GRAD_ARB) || defined(YS_DEFERRED_CLOUD_LOD)
  if (slopeAxes.x > 0.99)
#endif
  {
    vec2 slopes = mix((upper.ga - upper.rb) * occupied.ga * occupied.rb,
        getCloudUpperSecants(sampleCloudCellData(cell + vec2(side.x, 0.0), seed)),
        abs(phase.x - 0.5));
#if !defined(YS_GLSL_MODERN) && !defined(MC_GL_ARB_shader_texture_lod) && !defined(GL_ARB_shader_texture_lod) && !defined(YS_TEXTURE_GRAD_ARB) && !defined(YS_DEFERRED_CLOUD_LOD)
    if (slopeAxes.x > 0.99)
#endif
    upperGradient.x = mix(slopes.x, slopes.y, f.y);
  }
#if defined(YS_GLSL_MODERN) || defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod) || defined(YS_TEXTURE_GRAD_ARB) || defined(YS_DEFERRED_CLOUD_LOD)
  if (slopeAxes.y > 0.99)
#endif
  {
    vec2 slopes = mix((upper.ba - upper.rg) * occupied.ba * occupied.rg,
        getCloudUpperSecants(sampleCloudCellData(cell + vec2(0.0, side.y), seed).rbga),
        abs(phase.y - 0.5));
#if !defined(YS_GLSL_MODERN) && !defined(MC_GL_ARB_shader_texture_lod) && !defined(GL_ARB_shader_texture_lod) && !defined(YS_TEXTURE_GRAD_ARB) && !defined(YS_DEFERRED_CLOUD_LOD)
    if (slopeAxes.y > 0.99)
#endif
    upperGradient.y = mix(slopes.x, slopes.y, f.x);
  }
  vec2 upperSlope = upperGradient * (bankHeight / cellSize);
  vec3 headNormal = normalize(vec3(-upperSlope.x, 1.0, -upperSlope.y));
  float headWeight = 0.90 * smoothstep(0.40, 0.85, relativeHeight);
  vec3 lightingNormal = getCloudLightingNormal(edgeGradient, relativeHeight)
      + headWeight * (headNormal - vec3(0.0, 1.0, 0.0));
  // The blended mass normal may exceed unit length at a shoulder.
  // Bound only that excess so a steep dome does not saturate every
  // upper face into the same white band; weak interior normals stay weak.
  lightingNormal /= max(length(lightingNormal), 1.0);
  return vec4(lightingNormal, thickness);
}

#if CLOUD_LIGHTING_STYLE == 1
// Pearl uses the bank normal and optical depth to light broad shoulders.
// The weights scale ambient, sun, moon and the pearlescent sky tint, respectively.
vec4 getPearlCloudLightWeights(vec3 lightingNormal, vec3 lightDir, vec3 rayDir,
    float face, float riser, float shoulder, float base, float escape,
    float sunPresence, float weather) {
  float daylight = smoothstep(0.03, 0.75, lightDir.y);
  float incidence = dot(lightingNormal, lightDir);
  float sunFacing = smoothstep(-0.57, 0.91, incidence);
  float moonFacing = smoothstep(-0.45, 0.87, -incidence);
  float silver = smoothstep(0.30, 0.96, dot(rayDir, lightDir)) * (1.0 - daylight);
  float shoulderLight = shoulder * sunFacing;
  float skyGain = 0.61 + 0.42 * escape + 0.22 * base + face * (0.12 - 0.07 * riser)
      + 0.06 * shoulder - 0.27 * shoulder * daylight;
  float warmShare = shoulderLight * (1.0 - daylight) * sunPresence;
  skyGain -= 0.48 * warmShare + 0.14 * shoulderLight * daylight;
  skyGain = mix(skyGain, 0.90, weather * 0.62);

  float directDay = shoulder * (0.035 + 0.49 * sunFacing)
      + 0.065 * escape * (1.0 - shoulder);
  float directDusk = shoulder * (0.06 + 0.65 * sunFacing + 0.28 * silver * (0.65 + 0.35 * escape))
      + 0.24 * warmShare;
  float sun = mix(directDusk, directDay, daylight);
  float pearl = face * shoulder * (1.0 - shoulder) * 4.0 * (1.0 - riser)
      * (1.0 - 0.7 * shoulderLight) * (1.0 - 0.7 * weather);
  float moon = (0.015 + 0.32 * shoulder * moonFacing) * (0.80 + 0.20 * escape);
  return vec4(skyGain, sun, moon, pearl);
}
#endif
// Retain the original midpoint on a riser. A short step samples only
// a small part of the wall gradient; tall exposed faces keep their full range.
float getCloudWallLightHeight(float y, float bottom, float top, float bankHeight) {
  float span = max(top - bottom, 0.001);
  float offset = y - bottom - 0.5 * span;
  return clamp(0.5 + offset / max(span, 0.58 * bankHeight), 0.0, 1.0);
}

void shadeCloudHit(
  float layerBot,
  float layerTop,
  float alphaMul,
  float seed,
  vec3 camPos,
  vec3 rayDir,
  vec3 lightDir,
  vec3 cloudAmbient,
  vec3 cloudDirect,
  vec3 cloudMoon,
  vec3 cloudSkyColor,
  vec3 surfaceNormal,
  float sideLightBottom,
  float sideLightTop,
  float hitDistance,
  vec2 hitWorldXZ,
  out vec4 cloudSample
) {
  float topViewWeight = getCloudTopViewWeight(layerBot, layerTop, alphaMul, camPos, rayDir);
  vec2 lightLayerBounds = seed == 1500.0 ? getCloudLayer2Bounds() : getCloudLayer1Bounds();
  float weather = getAtmosphereWeatherAmount(rainStrength, rainFactor);
  float cellSize = getCloudCellSize(seed);
  float sunPresence = getCloudSunPresence(lightDir.y);
  float upperLayer = seed == 1500.0 ? 1.0 : 0.0;

  // Two transport regions share the same bank: cool lower mass and directly
  // illuminated upper shoulders. Fine lower steps never become solar rims.
  float bankHeight = max(lightLayerBounds.y - lightLayerBounds.x, 0.001);
  float hitY = camPos.y + rayDir.y * hitDistance;
  vec3 geometricHit = vec3(hitWorldXZ.x, hitY, hitWorldXZ.y);
  // The normalized camera ray already gives a distance in blocks. Subtracting
  // absolute positions would lose the close-entry distance near the world border.
  float exteriorWeight = smoothstep(0.0, 4.0, hitDistance);
  vec3 entryNormal = normalize(mix(-rayDir, surfaceNormal, exteriorWeight));
  vec3 worldHit = getCloudLightSamplePosition(geometricHit, seed);
  // Quantise the face's two tangential coordinates, never move its plane.
  // Envelope, shoulder gradient and light probes share this texel; depth,
  // coverage and the distance to the real entry remain continuous.
  worldHit = mix(worldHit, geometricHit, step(vec3(0.5), abs(surfaceNormal)));
  vec4 envelope = vec4(0.0, 0.0, 0.0, 1.0);
  if (dot(abs(cloudAmbient) + abs(cloudDirect) + abs(cloudMoon), vec3(1.0)) > 0.0) {
    vec2 slopeAxes = (seed == 1500.0) ? vec2(0.0)
        : (surfaceNormal.y > 0.5 ? vec2(1.0)
            : sideLightBottom > layerBot ? abs(surfaceNormal.zx) : vec2(0.0));
    envelope = getCloudShadingEnvelope(worldHit, seed, slopeAxes);
  }
  float thickness = clamp(envelope.w, 0.0, 1.0);
  vec3 lightingNormal = envelope.xyz;
#if CLOUD_LIGHTING_STYLE == 1
  float face = 1.0 - abs(entryNormal.y);
  float surfaceHeight = getCloudWallLightHeight(worldHit.y, sideLightBottom, sideLightTop, bankHeight);
  float shoulder = clamp(0.5 + 0.5 * lightingNormal.y, 0.0, 1.0);
  shoulder = mix(shoulder, smoothstep(0.04, 0.98, surfaceHeight), 0.34 * face);
  float base = clamp((layerBot - lightLayerBounds.x) / (0.48 * bankHeight), 0.0, 1.0);
  float depth = mix(thickness * bankHeight, layerTop - layerBot, 0.52) / cellSize;
  float escape = exp2(-depth * 0.30);
  float riser = face * (1.0 - smoothstep(0.42, 0.56,
      (sideLightTop - layerBot) / max(layerTop - layerBot, 0.001)));
  float lowerMass = max(max(-entryNormal.y, 0.0), riser) * (1.0 - upperLayer);
  shoulder *= 1.0 - lowerMass;

  vec4 weights = getPearlCloudLightWeights(lightingNormal, lightDir, rayDir,
      face, riser, shoulder, base, escape, sunPresence, weather);
  vec3 litCloud = cloudAmbient * weights.x * vec3(1.0 + 0.22 * weights.w, 1.0, 1.0 + 0.09 * weights.w)
      + cloudDirect * weights.y + cloudMoon * weights.z;
#else
  float sideFace = 1.0 - abs(entryNormal.y);
  // Classify the actual exposed segment relative to this local solid, not
  // a shared bank-wide plane: different cumulus lobes have different centres.
  float lowerSpanTop = (sideLightTop - layerBot) / max(layerTop - layerBot, 0.001);
  float lowerSpan = 1.0 - smoothstep(0.42, 0.56, lowerSpanTop);
  float lowerRiser = sideFace * lowerSpan * (1.0 - upperLayer);
  float underside = max(max(-entryNormal.y, 0.0), lowerRiser) * (1.0 - upperLayer);
  float upperLobe = clamp(0.5 + 0.5 * lightingNormal.y, 0.0, 1.0);
  float upperShoulder = mix(smoothstep(0.08, 0.75, upperLobe)
      * (1.0 - underside), 1.0, upperLayer);
  float solarElevation = smoothstep(0.35, 0.80, lightDir.y);
  // A real vertical wall shades over its own exposed span. Reapplying the
  // mass-normal smoothstep reaches full light too early and makes a common
  // pale band in the upper third. Lower internal risers retain their mask.
  float exposedSideH = getCloudWallLightHeight(worldHit.y, sideLightBottom, sideLightTop, bankHeight);
  float broadWallShoulder = smoothstep(0.0, 1.0, exposedSideH)
      * (1.0 - underside);
  // Preserve the original moon response separately. Solar shoulder
  // midtones extend through dusk over this exposed wall, with a bounded
  // blend that retains broad-head orientation and all lower-riser masks.
  float lunarShoulder = upperShoulder;
  float solarWallBlend = max(solarElevation,
      sunPresence);
  upperShoulder = mix(upperShoulder, broadWallShoulder,
      solarWallBlend * sideFace * (1.0 - upperLayer));
  float lowSun = 1.0 - smoothstep(0.08, 0.55, abs(lightDir.y));
  float nightCalm = smoothstep(0.35, 0.90, -lightDir.y);
  float sunVisibility = 1.0;
  float moonVisibility = 1.0;
  if (dot(abs(cloudDirect), vec3(1.0)) > 0.0)
    sunVisibility = getCloudLightVisibility(worldHit, lightDir, seed, lightLayerBounds);
  if (dot(abs(cloudMoon), vec3(1.0)) > 0.0)
    moonVisibility = getCloudLightVisibility(worldHit, -lightDir, seed, lightLayerBounds);
  float sunDot = dot(lightingNormal, lightDir);
  float planeSunDot = dot(entryNormal, lightDir) + 0.10 * solarElevation;
  float sunFacing = mix(smoothstep(-0.15, 1.10, sunDot),
      smoothstep(-0.35, 0.75, planeSunDot), 0.18 + 0.24 * solarElevation * sideFace);
  // At low sun the broad head slope carries the light direction. Axial
  // staircase faces should not alternate orange and blue around one head.
  // A solar-facing vertical wall traverses a broad angular lobe as its
  // mean normal rises. The narrower lobe creates a warm stripe even when
  // its spatial shoulder mask is smooth. Upward crowns and moonlight keep
  // the previous response, without another geometry lookup.
  float warmWallFacing = mix(smoothstep(-0.15, 0.90, sunDot),
      smoothstep(-0.45, 1.25, sunDot),
      sunPresence * sideFace * (1.0 - upperLayer));
  sunFacing = mix(sunFacing, warmWallFacing, 0.68 * lowSun);
  float moonFacing = smoothstep(-0.25, 0.85, dot(lightingNormal, -lightDir));
  float sunForward = smoothstep(0.0, 0.90, dot(rayDir, lightDir));
  float moonForward = pow(max(dot(rayDir, -lightDir), 0.0), 6.0);
  float daylightModelling = solarElevation
      * (1.0 - upperLayer) * (1.0 - 0.65 * weather);
  // Thickness gives broad variation across the base. Its small geometric
  // ledge response belongs to cool sky irradiance, never orange direct light.
  float opticalEscape = exp2(-thickness * bankHeight / (1.5 * cellSize));
  // A long sky path models broad diffuse illumination through the bank.
  // Retain part of the exact column depth so authored lower terraces remain
  // distinct planes instead of one filtered blue sheet.
  float skyDepth = mix(thickness * bankHeight, layerTop - layerBot, 0.75);
  float skyEscape = exp2(-skyDepth / (4.0 * cellSize));
  // Preserve the established sky-fill response to physical base height.
  // This irradiance scale is independent of the column endpoint encoding.
  float baseHeight = clamp((layerBot - lightLayerBounds.x) / (0.48 * bankHeight), 0.0, 1.0);
  float baseSky = 0.58 + 0.46 * skyEscape + 0.24 * baseHeight;
  // A small daylight-only sky fill lifts dense lower mass while
  // physical depth and floor height retain the broad lobe modelling.
  baseSky += 0.05 * daylightModelling;
  // An exposed wall sees more of the upper sky hemisphere. A short internal
  // lower riser only gets a small cool response; it cannot inherit warm sun.
  float sideSky = sideFace * mix(0.15, 0.06, lowerRiser);
  float skyGain = baseSky + sideSky + 0.06 * upperLobe
      - 0.30 * upperShoulder * daylightModelling;
  skyGain = mix(skyGain, 0.90, weather * 0.65);
  // At low sun a long path through the upper mass also scatters light toward
  // the camera. An opaque surface shadow must not extinguish that transport.
  // The lower-region mask still removes both terms from internal base steps.
  float clearSunPath = smoothstep(0.30, 1.0, sunVisibility);
  float directVisibility = mix(clearSunPath, 0.21 + 0.79 * clearSunPath, lowSun);
  // Slightly subdue directly lit upward day caps while preserving the
  // source spectrum and the shared transport budget. Night and upper-layer
  // response remain unchanged; this is a lighting response, never alpha.
  float solarCap = 1.0 - 0.10 * daylightModelling * max(entryNormal.y, 0.0);
  float surfaceResponse = ((0.045 + 0.575 * sunFacing) / 0.62)
      * directVisibility * solarCap;
  float forwardResponse = lowSun * sunForward * (0.55 + 0.45 * skyEscape)
      * mix(0.92, 1.0, opticalEscape) * (1.0 - 0.75 * weather);
  // Surface and forward transport share one bounded energy budget. Interior
  // crowns may scatter too; a footprint edge is not required for an upper head.
  float upperResponse = 1.0 - (1.0 - surfaceResponse) * (1.0 - forwardResponse);
  float solarDiffuse = upperShoulder * (0.045 + 0.575 * sunFacing)
      * directVisibility * solarCap;
  float solarTransmission = 0.62 * upperShoulder * (1.0 - surfaceResponse) * forwardResponse;
  // Allocate source light in place of part of the blue hemispherical fill.
  // Adding the two in full makes sunset shoulders grey-pink and noon cyan.
  // Only illuminated upper mass participates; lower steps remain sky-lit.
  float illuminatedUpper = upperShoulder
      * mix(sunFacing * directVisibility, upperResponse, lowSun);
  float upperWarm = illuminatedUpper * lowSun * sunPresence;
  float upperDay = illuminatedUpper * daylightModelling;
  skyGain -= 0.69 * upperWarm + 0.18 * upperDay;
  solarDiffuse += 0.44 * upperWarm + 0.10 * upperDay;
  float lowerTransport = 1.0 - upperShoulder;
  float solarBodyTransport = 0.08 * opticalEscape
      * lowerTransport * daylightModelling;
  // Moon edges remain quiet. Solar scattering is carried by the broad upper
  // transport above, rather than a bright outline around every voxel step.
  float edgePath = length(lightingNormal.xz) * lunarShoulder;
  // Model moon-facing shoulders without brightening the whole night bank.
  float lunarDiffuse = (0.015 + 0.35 * lunarShoulder * moonFacing) * moonVisibility;
  float lunarTransmission = 0.018 * edgePath * moonForward * moonVisibility
      * (1.0 - 0.70 * nightCalm);
  // A broad cool-to-warm shoulder bridge follows the local mass,
  // not a global horizontal stripe or an outline around every cube.
  // Its tint multiplies existing sky irradiance; zero source channels stay zero.
  // Preserve the quiet original night bridge exactly. Sunlit walls
  // use a wider pearl window, so its onset does not form a bright thin line.
  float nightShoulderBridge = smoothstep(0.15, 0.40, sunFacing)
      * (1.0 - smoothstep(0.65, 0.95, sunFacing))
      * (1.0 - max(entryNormal.y, 0.0))
      * (1.0 - underside) * (1.0 - upperLayer);
  float solarShoulderBridge = smoothstep(
      mix(-0.05, -0.15, solarElevation),
      mix(0.55, 0.40, solarElevation), sunFacing)
      * (1.0 - smoothstep(
          mix(0.50, 0.60, solarElevation),
          mix(1.05, 1.15, solarElevation), sunFacing))
      * (1.0 - max(entryNormal.y, 0.0))
      * (1.0 - underside) * (1.0 - upperLayer);
  float shoulderBridge = mix(nightShoulderBridge, solarShoulderBridge,
      sunPresence);
  float bridgeLight = shoulderBridge * (1.0 - 0.65 * weather)
      * (1.0 - 0.70 * nightCalm) * (1.0 - 0.65 * illuminatedUpper);
  vec3 pearlSky = mix(vec3(1.0), vec3(1.25, 1.0, 1.06), bridgeLight);
  vec3 litCloud = cloudAmbient * skyGain * pearlSky
      + cloudDirect * (solarDiffuse + solarBodyTransport
          + solarTransmission)
      + cloudMoon * (lunarDiffuse + lunarTransmission);
#endif

  float lightHitH = getCloudHitHeight(layerBot, layerTop, worldHit.y);
  float capHaze = smoothstep(0.82, 1.0, lightHitH) * topViewWeight * 0.10;
  cloudSample.a = getCloudHitOpacity(lightLayerBounds.x, lightLayerBounds.y, alphaMul,
      camPos, rayDir, clamp(camPos.y, lightLayerBounds.x, lightLayerBounds.y), hitY);
  // Full and finite-prefix draws use the same actual column and first hit.
  // Do not use the receiver's glass depth or a view-facing alpha here.
  cloudSample.a *= getCloudEdgeOpacity(layerTop - layerBot, cellSize);
  cloudSample.a *= getCloudLayerDensity(seed);
  // An eye inside the solid has no exterior dense-core face at t=0. Keep
  // the authored translucent material there; outside keeps its surface.
  float exteriorAlpha = getCloudCoreOpacity(cloudSample.a, layerTop - layerBot,
      cellSize, upperLayer);
  cloudSample.a = mix(cloudSample.a, exteriorAlpha, exteriorWeight);
  // User density applies after dense-core closure in both full and finite
  // draws. It cannot be overridden by an opaque core or glass receiver depth.
  cloudSample.a *= float(CLOUD_OPACITY);
  cloudSample.rgb = getCloudSkyBlend(litCloud, cloudSkyColor, capHaze);
}

bool getCloudLayerSegment(float layerBot, float layerTop, vec3 camPos, vec3 rayDir, out float tStart, out float tEnd) {
  tStart = 0.0;
  tEnd = 0.0;
  float rayY = rayDir.y;

  if (rayY == 0.0) {
    if (camPos.y < layerBot || camPos.y > layerTop) return false;
    tEnd = getCloudRayMaxT(rayDir, layerBot, layerTop);
    return tEnd > 0.0;
  }

  float entryHeight = rayY > 0.0 ? layerBot - camPos.y : camPos.y - layerTop;
  float exitHeight = rayY > 0.0 ? layerTop - camPos.y : camPos.y - layerBot;
  if (exitHeight <= 0.0) return false;
  float maxT = getCloudRayMaxT(rayDir, layerBot, layerTop);
  // Clip in height before dividing. A grazing ray can enter a nearby bank,
  // and a nearly parallel miss never needs an unbounded intersection.
  float heightAtRange = abs(rayY) * maxT;
  if (entryHeight >= heightAtRange) return false;
  tStart = max(entryHeight, 0.0) / abs(rayY);
  tEnd = exitHeight < heightAtRange ? exitHeight / abs(rayY) : maxT;
  return tEnd > tStart;
}

float getNextCloudBoundary(float originCoord, float dirCoord, float cellCoord) {
  if (abs(dirCoord) < 1e-5) return 1e20;

  float boundary = dirCoord > 0.0 ? cellCoord + 1.0 : cellCoord;
  return (boundary - originCoord) / dirCoord;
}

struct CloudLayerHit {
  vec2 cell;
  vec2 bounds;
  vec3 normal;
  float sideLightBottom;
  float sideLightTop;
  float distance;
  float traversalFade;
};

CloudLayerHit getEmptyCloudLayerHit() {
  return CloudLayerHit(vec2(0.0), vec2(0.0), vec3(0.0, 1.0, 0.0), 0.0, 0.0, 1e20, 1.0);
}

// A scalar-code DDA cursor survives the first-hit and run-end queries.
// Never retain an RGBA quartet: that earlier cache lost measured GPU time.
struct CloudDDA {
  vec2 cell;
  vec2 nextT;
  vec3 normal;
  vec2 previousBounds;
  vec2 bounds;
  float currentT;
  float code;
  float loaded;
  float scanStart;
};

CloudDDA getCloudDDA(float layerBot, float layerTop, float seed,
    vec3 camPos, vec3 rayDir, float startT) {
  float cellSize = getCloudCellSize(seed);
  vec2 origin = (camPos.xz + getCloudGridOffset(seed)) / cellSize;
  vec2 direction = rayDir.xz / cellSize;
  vec2 cell = floor(origin + direction * (startT + 0.0001));
  vec2 nextT = vec2(getNextCloudBoundary(origin.x, direction.x, cell.x),
                    getNextCloudBoundary(origin.y, direction.y, cell.y));
  vec3 normal = rayDir.y != 0.0
      ? vec3(0.0, -sign(rayDir.y), 0.0)
      : normalize(vec3(-rayDir.x, 0.0, -rayDir.z));
  return CloudDDA(cell, nextT, normal, vec2(layerTop, layerBot),
      vec2(layerBot, layerTop), startT, 0.0, 0.0, startT);
}

void loadCloudDDA(float layerBot, float layerTop, float seed, inout CloudDDA cursor) {
  if (cursor.loaded < 0.5) {
    #ifdef YS_DEFERRED_CLOUD_LOD
      cursor.code = sampleRawCloudCellData(cursor.cell, seed).r;
      if (seed == 1500.0 && cursor.code >= 0.5 && cursor.code < 0.75) cursor.code = 0.0;
    #else
    cursor.code = sampleCloudCellData(cursor.cell, seed).r;
    #endif
    cursor.bounds = cursor.code > 0.5
        ? getCloudCellBounds(layerBot, layerTop, cursor.code, seed)
        : vec2(layerBot, layerTop);
    cursor.loaded = 1.0;
  }
}

void advanceCloudDDA(float layerBot, float layerTop, vec2 stepDir,
    vec2 delta, inout CloudDDA cursor) {
  cursor.currentT = min(cursor.nextT.x, cursor.nextT.y);
  if (abs(cursor.nextT.x - cursor.nextT.y) <= 0.0001) {
    cursor.previousBounds = vec2(layerTop, layerBot);
    cursor.cell += stepDir;
    cursor.normal = normalize(vec3(-stepDir.x, 0.0, -stepDir.y));
    cursor.nextT += delta;
  } else if (cursor.nextT.x < cursor.nextT.y) {
    cursor.previousBounds = cursor.code > 0.5 ? cursor.bounds : vec2(layerTop, layerBot);
    cursor.cell.x += stepDir.x;
    cursor.normal = vec3(-stepDir.x, 0.0, 0.0);
    cursor.nextT.x += delta.x;
  } else {
    cursor.previousBounds = cursor.code > 0.5 ? cursor.bounds : vec2(layerTop, layerBot);
    cursor.cell.y += stepDir.y;
    cursor.normal = vec3(0.0, 0.0, -stepDir.y);
    cursor.nextT.y += delta.y;
  }
  cursor.loaded = 0.0;
}

vec2 getCloudDDAInterval(CloudDDA cursor, vec3 camPos, vec3 rayDir, float cellEnd) {
  float begin = cursor.currentT;
  float end = cellEnd;
  if (cursor.code <= 0.5) return vec2(begin);
  if (rayDir.y != 0.0) {
    float a = (cursor.bounds.x - camPos.y) / rayDir.y;
    float b = (cursor.bounds.y - camPos.y) / rayDir.y;
    begin = max(begin, min(a, b));
    end = min(end, max(a, b));
  } else if (camPos.y < cursor.bounds.x || camPos.y > cursor.bounds.y) {
    end = begin;
  }
  return vec2(begin, end);
}

#ifdef YS_DEFERRED_CLOUD_LOD
// Jump to the nearer second grid-plane crossing, at most three distinct
// DDA steps away. Keep both per-axis additions in their original FP order.
float skipEmptyCloudInterval(float layerBot, float layerTop, vec2 stepDir, vec2 delta,
    float endT, int remaining, inout CloudDDA cursor) {
  vec2 first = cursor.nextT;
  vec2 second = first + delta;
  float fence = min(second.x, second.y);
  // Preserve unit integer addition even beyond the largest vanilla world coordinates.
  if (max(abs(cursor.cell.x), abs(cursor.cell.y)) >= 8388608.0) return 0.0;
  // The ray stays clear up to the receiver, including a corner tie.
  // Exhaust this seek's budget without advancing its unused cursor.
  if (fence >= endT) return float(remaining);
  // Each axis crosses at most twice by this time. A corner crossing is one
  // fine DDA step even though it advances both coordinates.
  vec2 counts = step(first - vec2(fence), vec2(0.0001)) + step(second - vec2(fence), vec2(0.0001));
  float ties = float(abs(first.x - first.y) <= 0.0001) + float(abs(second.x - first.y) <= 0.0001)
             + float(abs(first.x - second.y) <= 0.0001) + float(abs(second.x - second.y) <= 0.0001);
  float steps = counts.x + counts.y - ties;
  vec2 last = vec2(counts.x == 2.0 ? second.x : counts.x == 1.0 ? first.x : -1e20,
                   counts.y == 2.0 ? second.y : counts.y == 1.0 ? first.y : -1e20);
  if (abs(last.x - last.y) <= 0.0001) {
    cursor.currentT = min(last.x, last.y);
    cursor.normal = normalize(vec3(-stepDir.x, 0.0, -stepDir.y));
  } else if (last.x > last.y) {
    cursor.currentT = last.x;
    cursor.normal = vec3(-stepDir.x, 0.0, 0.0);
  } else {
    cursor.currentT = last.y;
    cursor.normal = vec3(0.0, 0.0, -stepDir.y);
  }
  cursor.cell += counts * stepDir;
  cursor.nextT = vec2(counts.x == 2.0 ? second.x + delta.x : counts.x == 1.0 ? second.x : first.x,
                      counts.y == 2.0 ? second.y + delta.y : counts.y == 1.0 ? second.y : first.y);
  cursor.previousBounds = vec2(layerTop, layerBot);
  cursor.loaded = 0.0;
  return steps;
}
#endif

bool seekCloudLayerHit(float layerBot, float layerTop, float seed,
    vec3 camPos, vec3 rayDir, float endT, vec2 stepDir, vec2 delta,
    inout CloudDDA cursor, out CloudLayerHit hit, int firstStep) {
  hit = getEmptyCloudLayerHit();
  #if CLOUD_QUALITY <= 1
    const int MAX_CLOUD_CELLS = 56;
  #elif CLOUD_QUALITY >= 3
    const int MAX_CLOUD_CELLS = 128;
  #else
    const int MAX_CLOUD_CELLS = 64;
  #endif
  float budgetSpan = (float(MAX_CLOUD_CELLS) - 2.0)
      / max((abs(rayDir.x) + abs(rayDir.z)) / getCloudCellSize(seed), 0.0001);
  if (cursor.currentT + 0.0001 >= endT) return false;
  #ifdef YS_DEFERRED_CLOUD_LOD
  float levelScale = 16.0 / (layerTop - layerBot);
  float levelAtEye = (camPos.y - layerBot) * levelScale;
  float levelSlope = rayDir.y * levelScale;
  // All later event times lie within the finite ray. Bound rounding even
  // when a high-altitude camera projects down to a small cloud height band.
  float levelGuard = 0.002 + 0.000002 * (abs(levelAtEye) + abs(levelSlope) * endT);
  #endif
  for (int i = firstStep; i < MAX_CLOUD_CELLS; i++) {
    #ifdef YS_DEFERRED_CLOUD_LOD
    if (cursor.loaded < 0.5) {
      vec4 cellData = sampleRawCloudCellData(cursor.cell, seed);
      cursor.code = cellData.r;
      if (seed == 1500.0 && cursor.code >= 0.5 && cursor.code < 0.75) cursor.code = 0.0;
      cursor.bounds = cursor.code > 0.5 ? getCloudCellBounds(layerBot, layerTop, cursor.code, seed) : vec2(layerBot, layerTop);
      cursor.loaded = 1.0;
      // The low bits of the neighbouring columns in GBA describe the
      // entire 5x5 area. Upper-deck bounds use two-voxel height bands.
      vec2 levels = vec2(0.0);
      if (seed == 1500.0) {
        float word = mod(floor(cellData.a * 65535.0 + 0.5), 64.0);
        levels = vec2(mod(word, 8.0), floor(word / 8.0) + 1.0) * 2.0;
      } else {
        levels = mod(floor(cellData.gb * 65535.0 + 0.5), 16.0) + vec2(0.0, 1.0);
      }
      vec2 fence = cursor.nextT + delta;
      // Include the cell entered at the second crossing. A ray that
      // misses this entire height range cannot enter through its side.
      vec2 times = vec2(cursor.currentT, min(min(fence.x, fence.y), endT));
      vec2 heights = vec2(levelAtEye) + levelSlope * times;
      bool outside = max(heights.x, heights.y) < levels.x - levelGuard
          || min(heights.x, heights.y) > levels.y + levelGuard || levels.x > levels.y;
      if (outside && i <= MAX_CLOUD_CELLS - 3) {
        float skipped = skipEmptyCloudInterval(layerBot, layerTop, stepDir, delta,
            endT, MAX_CLOUD_CELLS - i, cursor);
        if (skipped > 0.0) {
          i += int(skipped) - 1;
          continue;
        }
      }
    }
    #else
    loadCloudDDA(layerBot, layerTop, seed, cursor);
    #endif
    float cellEnd = min(min(cursor.nextT.x, cursor.nextT.y), endT);
    vec2 interval = getCloudDDAInterval(cursor, camPos, rayDir, cellEnd);
    if (interval.y > interval.x) {
      vec3 normal = cursor.normal;
      if (interval.x > cursor.currentT)
        normal = vec3(0.0, -sign(rayDir.y), 0.0);
      hit.cell = cursor.cell;
      hit.bounds = cursor.bounds;
      // At t=0 there is no entry plane. Keep the volume lattice on all
      // three axes; the material retains its view-facing interior response.
      hit.normal = interval.x > 0.0 ? normal : vec3(0.0);
      hit.sideLightBottom = cursor.bounds.x;
      hit.sideLightTop = cursor.bounds.y;
      if (normal.y == 0.0 && cursor.previousBounds.x < cursor.previousBounds.y) {
        float entryY = camPos.y + rayDir.y * interval.x;
        if (entryY <= cursor.previousBounds.x)
          hit.sideLightTop = min(cursor.previousBounds.x, cursor.bounds.y);
        else if (entryY >= cursor.previousBounds.y)
          hit.sideLightBottom = max(cursor.previousBounds.y, cursor.bounds.x);
      }
      hit.distance = interval.x;
      hit.traversalFade = 1.0 - smoothstep(budgetSpan * 0.80, budgetSpan,
          interval.x - cursor.scanStart);
      return true;
    }
    if (cellEnd >= endT) break;
    advanceCloudDDA(layerBot, layerTop, stepDir, delta, cursor);
  }
  return false;
}

bool seekCloudLayerHit(float layerBot, float layerTop, float seed,
    vec3 camPos, vec3 rayDir, float endT, vec2 stepDir, vec2 delta,
    inout CloudDDA cursor, out CloudLayerHit hit) {
  return seekCloudLayerHit(layerBot, layerTop, seed, camPos, rayDir, endT, stepDir, delta, cursor, hit, 0);
}

vec4 compositeCloudLayers(vec4 frontCloud, vec4 backCloud) {
  vec4 result = vec4(0.0);
  result.a = frontCloud.a + backCloud.a * (1.0 - frontCloud.a);

  if (result.a > 0.0) {
    result.rgb = (frontCloud.rgb * frontCloud.a
                + backCloud.rgb * backCloud.a * (1.0 - frontCloud.a)) / result.a;
  }

  return result;
}

#if defined(OVERWORLD) && CLOUD_STYLE == 2
// Continue only when the first surface actually transmits a visible weight.
// One scalar cell code is consumed at each DDA step: no RGBA quartet cache.
// Return run end, occupied length, and occupied length before the receiver.
// Continue the exact same cursor; each scalar texel code is read once.
vec3 getCloudRunSpan(float layerBot, float layerTop, float seed,
    vec3 camPos, vec3 rayDir, float startT, float endT, float sceneT,
    vec2 stepDir, vec2 delta, inout CloudDDA cursor) {
  #if CLOUD_QUALITY <= 1
    const int MAX_RUN_CELLS = 64;
  #elif CLOUD_QUALITY >= 3
    const int MAX_RUN_CELLS = 128;
  #else
    const int MAX_RUN_CELLS = 96;
  #endif
  cursor.currentT = startT;
  float runEnd = startT;
  float occupiedLength = 0.0;
  float frontLength = 0.0;
  for (int i = 0; i < MAX_RUN_CELLS; i++) {
    loadCloudDDA(layerBot, layerTop, seed, cursor);
    float cellEnd = min(min(cursor.nextT.x, cursor.nextT.y), endT);
    vec2 interval = getCloudDDAInterval(cursor, camPos, rayDir, cellEnd);
    if (interval.y <= interval.x || interval.x > runEnd + 0.0001) break;
    occupiedLength += interval.y - interval.x;
    frontLength += max(min(interval.y, sceneT) - interval.x, 0.0);
    runEnd = interval.y;
    if (interval.y < cellEnd || cellEnd >= endT) break;
    advanceCloudDDA(layerBot, layerTop, stepDir, delta, cursor);
  }
  return vec3(runEnd, occupiedLength, frontLength);
}

void restartCloudDDA(float layerBot, float layerTop, vec3 rayDir, float nextT,
    vec2 stepDir, vec2 delta, inout CloudDDA cursor) {
  if (nextT + 0.0001 >= min(cursor.nextT.x, cursor.nextT.y))
    advanceCloudDDA(layerBot, layerTop, stepDir, delta, cursor);
  cursor.currentT = nextT;
  cursor.scanStart = nextT;
  cursor.previousBounds = vec2(layerTop, layerBot);
  cursor.normal = abs(rayDir.y) > 0.001
      ? vec3(0.0, -sign(rayDir.y), 0.0)
      : normalize(vec3(-rayDir.x, 0.0, -rayDir.z));
}

float getCloudRunOpacityWeight(float occupiedLength, float entryT, float cellSize) {
  // The inside response follows occupied distance, not the length of air gaps.
  // Outside the original first surface is retained. This cumulative function
  // is shared by the producer and every finite transparent prefix.
  float nearWeight = 1.0 - exp2(-max(occupiedLength, 0.0) / (cellSize * 0.5));
  return mix(nearWeight, 1.0, smoothstep(0.0, 4.0, entryT));
}

float getCloudTraversalEnd(float startT, float endT, vec3 rayDir, float seed) {
  #if CLOUD_QUALITY <= 1
    const float MAX_TRACE_CELLS = 64.0;
  #elif CLOUD_QUALITY >= 3
    const float MAX_TRACE_CELLS = 128.0;
  #else
    const float MAX_TRACE_CELLS = 96.0;
  #endif
  float span = (MAX_TRACE_CELLS - 2.0)
      / max((abs(rayDir.x) + abs(rayDir.z)) / getCloudCellSize(seed), 0.0001);
  return min(endT, startT + span);
}

// Six owner bits label actual toroidal XY components. Their span is <=56
// cells; the entire ray advances <=126, versus >=201 between repeated copies.
// Four 16-bit lanes stay exact in GLSL120 floats, without arrays or bit ops.
bool claimCloudOwner(float packedCell, inout vec4 owners) {
  float owner = mod(floor(packedCell * 65535.0 + 0.5), 64.0);
  float lane = floor(owner / 16.0);
  float bit = exp2(mod(owner, 16.0));
  vec4 laneMask = vec4(1.0) - step(vec4(0.5), abs(vec4(0.0, 1.0, 2.0, 3.0) - lane));
  if (mod(floor(dot(owners, laneMask) / bit), 2.0) > 0.5) return false;
  owners += laneMask * bit;
  return true;
}

#ifdef YS_DEFERRED_CLOUD_LOD
void shadeCloudLayerSurface(bool second, CloudLayerHit hit, vec3 camPos, vec3 rayDir,
    vec3 lightDir, AtmosphereState atmosphere, vec3 sky, out vec4 sampleCol) {
  // Literal layer parameters let the driver specialize the expensive face lighting.
  if (second) {
    shadeCloudHit(hit.bounds.x, hit.bounds.y, 0.4, 1500.0,
        camPos, rayDir, lightDir,
        atmosphere.cloudAmbient * 1.05,
        atmosphere.cloudDirect * 1.08,
        atmosphere.cloudMoon * 1.08, sky,
        hit.normal, hit.sideLightBottom, hit.sideLightTop,
        hit.distance,
        camPos.xz + rayDir.xz * hit.distance, sampleCol);
  } else {
    shadeCloudHit(hit.bounds.x, hit.bounds.y, 0.9, 0.0,
        camPos, rayDir, lightDir,
        atmosphere.cloudAmbient * 1.0,
        atmosphere.cloudDirect * 1.0,
        atmosphere.cloudMoon * 1.0, sky,
        hit.normal, hit.sideLightBottom, hit.sideLightTop,
        hit.distance,
        camPos.xz + rayDir.xz * hit.distance, sampleCol);
  }
}
#endif

void compositeCloudRun(vec4 sampleCol, float entryT, float sceneT, float seed,
    float owner, bool nearOwner, vec3 span, inout vec3 nearInfo,
    inout vec4 frontClouds, inout vec4 backClouds) {
  float fullAlpha = sampleCol.a;
  float frontAlpha = entryT < sceneT ? fullAlpha : 0.0;
  if (nearOwner) {
    // Both occupied length and physical run entry increase, so the
    // cumulative response is monotone. A distant same-owner return
    // reaches the original surface alpha without reshading its wall.
    float previousAlpha = nearInfo.z;
    float fullCumulative = max(previousAlpha, sampleCol.a *
        getCloudRunOpacityWeight(nearInfo.y + span.y, entryT, getCloudCellSize(seed)));
    float frontCumulative = previousAlpha;
    if (span.z > 0.0)
      frontCumulative = span.z == span.y ? fullCumulative : max(previousAlpha,
          sampleCol.a * getCloudRunOpacityWeight(nearInfo.y + span.z,
              entryT, getCloudCellSize(seed)));
    fullAlpha = (fullCumulative - previousAlpha) / max(1.0 - previousAlpha, 0.000001);
    frontAlpha = (frontCumulative - previousAlpha) / max(1.0 - previousAlpha, 0.000001);
    nearInfo = vec3(owner, nearInfo.y + span.y, fullCumulative);
  }
  // Each real span adds only its remaining owner transmittance, in actual
  // A/B/A order. Finite glass prefixes use the identical per-span split.
  float backAlpha = max(fullAlpha - frontAlpha, 0.0) / max(1.0 - frontAlpha, 0.000001);
  frontClouds = compositeCloudLayers(frontClouds, vec4(sampleCol.rgb, frontAlpha));
  backClouds = compositeCloudLayers(backClouds, vec4(sampleCol.rgb, backAlpha));
}

float getRearCloudVisibility(vec3 camPos, vec3 rayDir, vec2 mainBounds) {
  // Only simplify a distant view from below. Keep the full volume when
  // walking into a bank or when custom deck heights overlap or swap order.
  float distanceBelow = mainBounds.x - camPos.y;
  if (distanceBelow <= 4.0) return 1.0;
  #if ENABLE_CLOUD_LAYER2 > 0
    if (CLOUD_LAYER2_AMOUNT > 0.0 && getCloudLayer2Bounds().x <= mainBounds.y)
      return 1.0;
  #endif
  // Restore the true stacked coverage across the 16-to-6 degree annulus
  // around the sun and moon. Geometry determines this weight at any opacity.
  float disk = smoothstep(0.9612617, 0.9945219, abs(dot(rayDir, getCloudWorldSunDir())));
  return max(1.0 - smoothstep(4.0, 36.0, distanceBelow), disk);
}

// One shared foreground/background representation for deferred and native/
// Voxy translucent writers. Banks merge by actual entry distance, including
// different banks in the same slab. RGB remains one first surface per owner;
// this does not claim arbitrary intra-bank coloured scattering.
#ifdef YS_DEFERRED_CLOUD_LOD
#ifdef IS_IRIS
uniform sampler2D cloudtracedistances;

// 0 proves empty, 1 proves at most one owner, 2 requests the full traversal.
float getCloudSegmentOwnerLimit(vec2 startCell, vec2 direction, float startT, float endT, float seed) {
  if (max(abs(startCell.x), abs(startCell.y)) >= 8388480.0) return 2.0;
  vec2 halfSpan = direction * (0.5 * (endT - startT));
  vec2 middle = startCell + floor(halfSpan + vec2(0.5));
  float radius = ceil(max(abs(halfSpan.x), abs(halfSpan.y))) + 2.0;
  vec2 wrapped = mod(middle + vec2(seed * 11.0, seed * 3.0), vec2(256.0));
  vec4 distances = floor(texture2DLod(cloudtracedistances, (wrapped + 0.5) / 256.0, 0.0) * 255.0 + 0.5);
  // On a 256-cell torus both distances are at most 128. The second
  // distinct owner is always positive. An incomplete sampler returns (0,0,0,1).
  if (max(distances.g, distances.a) > 128.0 || min(distances.g, distances.a) < 1.0
      || distances.r > distances.g || distances.b > distances.a) return 2.0;
  vec2 owners = seed == 1500.0 ? distances.ba : distances.rg;
  return owners.x > radius ? 0.0 : owners.y > radius ? 1.0 : 2.0;
}
#endif

// Disjoint decks are consumed in ray order; inside-camera opacity stays per owner.
// The original DDA determines all intervals and scan origins, including epsilons.
vec4 sampleOrderedCloudSurface(vec2 bounds, float seed, CloudLayerHit hit, vec3 camPos,
    vec3 rayDir, vec3 lightDir, AtmosphereState atmosphere, vec3 sky) {
  vec4 surface = vec4(0.0);
  shadeCloudLayerSurface(seed == 1500.0, hit, camPos, rayDir, lightDir, atmosphere, sky, surface);
  surface.a *= hit.traversalFade;
  return applyCloudAerialPerspective(surface, hit.distance, rayDir, sky, bounds.x, bounds.y);
}

void traceOrderedCloudDeck(vec2 bounds, float seed, vec3 camPos, vec3 rayDir,
    float sceneT, float startT, float endT, float nearT, bool canFinishOwner, float rearVisibility, inout int remainingRuns,
    inout vec4 frontClouds, inout vec4 backClouds) {
  vec2 direction = rayDir.xz / getCloudCellSize(seed);
  vec2 stepDir = sign(rayDir.xz);
  vec2 delta = vec2(abs(direction.x) > 0.00001 ? abs(1.0 / direction.x) : 1e20,
                    abs(direction.y) > 0.00001 ? abs(1.0 / direction.y) : 1e20);
  CloudDDA cursor = getCloudDDA(bounds.x, bounds.y, seed, camPos, rayDir, startT);
  #ifdef IS_IRIS
    float ownerLimit = getCloudSegmentOwnerLimit(cursor.cell, direction, startT, endT, seed);
    if (ownerLimit == 0.0) return;
  #endif
  int firstStep = 0;
  #ifdef YS_CLOUD_TILE_MASK
    // A metre of clearance plus one complete grid crossing leaves the regular
    // seek in charge of the incoming normal and neighbouring height interval.
    // Step from the original lattice phase without loading any column texels.
    if (nearT > startT) {
      if (nearT >= endT) return;
      float warmT = nearT - min(delta.x, delta.y) - 0.001;
      for (int step = 0; step < 60; step++) {
        float boundary = min(cursor.nextT.x, cursor.nextT.y);
        if (boundary >= warmT) break;
        bool corner = abs(cursor.nextT.x - cursor.nextT.y) <= 0.0001;
        vec2 axes = corner ? vec2(1.0) : vec2(lessThanEqual(cursor.nextT, vec2(boundary)));
        cursor.cell += stepDir * axes;
        cursor.nextT += delta * axes;
        cursor.currentT = boundary;
        firstStep++;
      }
    }
  #endif
  CloudLayerHit hit = getEmptyCloudLayerHit();
  if (!seekCloudLayerHit(bounds.x, bounds.y, seed, camPos, rayDir, endT,
        stepDir, delta, cursor, hit, firstStep)) return;
  AtmosphereState atmosphere = getCloudAirState();
  vec3 lightDir = getCloudWorldSunDir();
  vec3 sky = getCloudSkyGradientColor(rayDir, lightDir, atmosphere);
  // This is the existing first contributing surface of this deck. The
  // normal loop stops here for an exterior ray whose rear weight is zero.
  // A fully dissolved surface and all interior volumes keep the ordinary scan.
  if (rearVisibility == 0.0 && hit.distance >= 4.0) {
    vec4 surface = sampleOrderedCloudSurface(bounds, seed, hit, camPos, rayDir, lightDir, atmosphere, sky);
    if (surface.a > 0.0) {
      vec3 unusedNear = vec3(-1.0, 0.0, 0.0);
      compositeCloudRun(surface, hit.distance, sceneT, seed, 0.0, false, vec3(0.0),
          unusedNear, frontClouds, backClouds);
      remainingRuns = remainingRuns - 1;
      return;
    }
  }
  bool hasSurface = false;
  vec4 owners = vec4(0.0);
  vec4 nearSample = vec4(0.0);
  vec3 nearInfo = vec3(-1.0, 0.0, 0.0);
  #if CLOUD_QUALITY <= 1
    const int MAX_ORDERED_RUNS = 64;
  #elif CLOUD_QUALITY >= 3
    const int MAX_ORDERED_RUNS = 256;
  #else
    const int MAX_ORDERED_RUNS = 96;
  #endif
  for (int i = 0; i < MAX_ORDERED_RUNS; i++) {
    remainingRuns = remainingRuns - 1;
    float owner = mod(floor(cursor.code * 65535.0 + 0.5), 64.0);
    bool firstOwner = claimCloudOwner(cursor.code, owners);
    bool nearEntry = firstOwner && hit.distance < 4.0;
    vec4 sampleCol = nearSample;
    if (firstOwner) {
      sampleCol = sampleOrderedCloudSurface(bounds, seed, hit, camPos, rayDir, lightDir, atmosphere, sky);
      if (hasSurface) sampleCol.a *= rearVisibility;
      else if (sampleCol.a > 0.0) hasSurface = true;
      if (nearEntry) {
        nearInfo = vec3(owner, 0.0, 0.0);
        nearSample = sampleCol;
      }
    }
    bool nearOwner = nearInfo.x == owner;
    vec3 span = vec3(hit.distance, 0.0, 0.0);
    if (nearOwner) {
      span = getCloudRunSpan(bounds.x, bounds.y, seed, camPos, rayDir,
          hit.distance, endT, sceneT, stepDir, delta, cursor);
    }
    if (firstOwner || nearOwner) {
      compositeCloudRun(sampleCol, hit.distance, sceneT, seed, owner, nearOwner, span,
          nearInfo, frontClouds, backClouds);
      if ((1.0 - frontClouds.a) * (1.0 - backClouds.a) <= 0.02) break;
      if (rearVisibility == 0.0 && sampleCol.a > 0.0) break;
      #ifdef IS_IRIS
        // No later material contribution or pending deck can observe the discarded runs.
        if (canFinishOwner && ownerLimit == 1.0 && !nearOwner) break;
      #endif
    }
    if (remainingRuns == 0) break;
    if (!nearOwner) {
      span = getCloudRunSpan(bounds.x, bounds.y, seed, camPos, rayDir,
          hit.distance, endT, sceneT, stepDir, delta, cursor);
    }
    float nextT = span.x + 0.0001;
    if (nextT >= endT) break;
    restartCloudDDA(bounds.x, bounds.y, rayDir, nextT, stepDir, delta, cursor);
    if (!seekCloudLayerHit(bounds.x, bounds.y, seed, camPos, rayDir,
          endT, stepDir, delta, cursor, hit)) break;
  }
}
#endif

#ifdef YS_CLOUD_TILE_MASK
// Zero means unknown, 255 means empty. Codes 1..8 enclose the last
// possible solid in the original tile frustum. Keep a spare vertical metre
// beyond that slab so floating-point boundary touches stay inside the trace.
float getCloudTileFarEnd(float code, vec2 bounds, vec3 camPos, float rayY, float endT) {
  if (code < 1.0 || code > 8.0 || abs(rayY) < 0.0001) return endT;
  float edge = (rayY > 0.0 ? code : code - 1.0) * 0.125;
  float plane = bounds.x + (bounds.y - bounds.x) * edge + sign(rayY);
  return min(endT, max((plane - camPos.y) / rayY, 0.0));
}
#endif

void getCloudRayLayers(vec3 camPos, vec3 rayDir, float sceneT, float traceEnd,
    #ifdef YS_CLOUD_TILE_MASK
    vec2 tileHint,
    #endif
    out vec4 frontClouds, out vec4 backClouds) {
  frontClouds = vec4(0.0);
  backClouds = vec4(0.0);
  if (CLOUD_OPACITY <= 0.0) return;
  vec2 bounds1 = getCloudLayer1Bounds();
  vec2 bounds2 = getCloudLayer2Bounds();
  float start1 = 0.0;
  float end1 = 0.0;
  float start2 = 0.0;
  float end2 = 0.0;
  bool visible1 = getCloudLayerSegment(bounds1.x, bounds1.y, camPos, rayDir, start1, end1);
  bool visible2 = false;
  #if ENABLE_CLOUD_LAYER2 > 0
    if (CLOUD_LAYER2_AMOUNT > 0.0)
      visible2 = getCloudLayerSegment(bounds2.x, bounds2.y, camPos, rayDir, start2, end2);
  #endif
  float nearT1 = 0.0;
  float nearT2 = 0.0;
  #ifdef YS_CLOUD_TILE_MASK
    // Far-plane sky rays match the prepass exactly. Opaque depth also shares
    // these directions for a central projection without a translated eye.
    if (sceneT > 1e19 || (all(equal(gbufferModelViewInverse[3].xyz, vec3(0.0))) &&
                          all(equal(gbufferProjectionInverse[2].xyz, vec3(0.0))))) {

      // Only 255 crosses half intensity. Zero preserves the full interval.
      // Codes 1..64 encode the far band and the number of empty near bands.
      visible1 = visible1 && tileHint.r < 0.5;
      visible2 = visible2 && tileHint.g < 0.5;
      vec2 codes = floor(tileHint * 255.0 + 0.5);
      vec2 nearBand = floor(max(codes - 1.0, 0.0) * 0.125);
      vec2 farBand = codes - 8.0 * nearBand;
      // The prepass only encodes near bands for disjoint decks seen from deep below.
      // A known empty prefix can end at a real receiver without changing its split.
      if (rayDir.y > 0.04) {
        if (nearBand.x > 0.0 && codes.x < 128.0)
          nearT1 = (bounds1.x + (bounds1.y - bounds1.x) * (nearBand.x * 0.125) - 1.0 - camPos.y) / rayDir.y;
        if (nearBand.y > 0.0 && codes.y < 128.0)
          nearT2 = (bounds2.x + (bounds2.y - bounds2.x) * (nearBand.y * 0.125) - 1.0 - camPos.y) / rayDir.y;
      }
      end1 = getCloudTileFarEnd(farBand.r, bounds1, camPos, rayDir.y, end1);
      end2 = getCloudTileFarEnd(farBand.g, bounds2, camPos, rayDir.y, end2);
    }
  #endif
  // Most ground-level translucent receivers end before either cloud deck.
  // Their finite prefix needs neither grid cursor nor traversal budget.
  if (!(visible1 && start1 < traceEnd) && !(visible2 && start2 < traceEnd)) return;
  float rearVisibility = getRearCloudVisibility(camPos, rayDir, bounds1);
  end1 = min(getCloudTraversalEnd(start1, end1, rayDir, 0.0), traceEnd);
  end2 = min(getCloudTraversalEnd(start2, end2, rayDir, 1500.0), traceEnd);
  #ifdef YS_DEFERRED_CLOUD_LOD
    bool trace1 = visible1 && start1 < end1;
    bool trace2 = visible2 && start2 < end2;
    // Bounds depend only on user settings. With separate decks the compiler
    // can discard the overlapping two-cursor traversal for every camera ray.
    bool disjoint = ENABLE_CLOUD_LAYER2 == 0 || CLOUD_LAYER2_AMOUNT <= 0.0
        || bounds1.y < bounds2.x || bounds2.y < bounds1.x;
    if (disjoint) {
      #if CLOUD_QUALITY <= 1
        int remainingRuns = 64;
      #elif CLOUD_QUALITY >= 3
        int remainingRuns = 256;
      #else
        int remainingRuns = 96;
      #endif
      bool finishFirst = false;
      #ifdef IS_IRIS
        // Each visited column contains one continuous Y interval. When both
        // decks fit in the run quota, later hits of an already shaded distant
        // owner cannot change the other deck's share. Keep FP32 headroom.
        float thicknessInCells = (bounds1.y - bounds1.x) / getCloudCellSize(0.0)
                               + (bounds2.y - bounds2.x) / getCloudCellSize(1500.0);
        finishFirst = max(end1, end2) < 8192.0
                   && max(abs(camPos.x), abs(camPos.z)) + abs(getCloudScroll()) < 65536.0
                   && thicknessInCells * (abs(rayDir.x) + abs(rayDir.z))
                      < float(remainingRuns - 16) * abs(rayDir.y);
      #endif
      bool second = trace2 && (!trace1 || start2 < start1);
      for (int layer = 0; layer < 2; layer++) {
        if (second) {
          if (trace2) traceOrderedCloudDeck(bounds2, 1500.0, camPos, rayDir,
              sceneT, start2, end2, nearT2, layer != 0 || !trace1 || !trace2 || finishFirst, rearVisibility, remainingRuns, frontClouds, backClouds);
        } else {
          if (trace1) traceOrderedCloudDeck(bounds1, 0.0, camPos, rayDir,
              sceneT, start1, end1, nearT1, layer != 0 || !trace1 || !trace2 || finishFirst, rearVisibility, remainingRuns, frontClouds, backClouds);
        }
        if (remainingRuns == 0 || (1.0 - frontClouds.a) * (1.0 - backClouds.a) <= 0.02) break;
        if (rainStrength > 0.7 && !second && (frontClouds.a > 0.88 || backClouds.a > 0.88)) break;
        second = !second;
      }
      return;
    }
  #endif
  vec2 direction1 = rayDir.xz / getCloudCellSize(0.0);
  vec2 direction2 = rayDir.xz / getCloudCellSize(1500.0);
  vec2 stepDir = sign(rayDir.xz);
  vec2 delta1 = vec2(abs(direction1.x) > 0.00001 ? abs(1.0 / direction1.x) : 1e20,
                     abs(direction1.y) > 0.00001 ? abs(1.0 / direction1.y) : 1e20);
  vec2 delta2 = vec2(abs(direction2.x) > 0.00001 ? abs(1.0 / direction2.x) : 1e20,
                     abs(direction2.y) > 0.00001 ? abs(1.0 / direction2.y) : 1e20);
  CloudDDA cursor1 = getCloudDDA(bounds1.x, bounds1.y, 0.0, camPos, rayDir, start1);
  CloudDDA cursor2 = getCloudDDA(bounds2.x, bounds2.y, 1500.0, camPos, rayDir, start2);
  CloudLayerHit hit1 = getEmptyCloudLayerHit();
  CloudLayerHit hit2 = getEmptyCloudLayerHit();
  bool found1 = false;
  bool found2 = false;
  if (visible1 && start1 < end1)
    found1 = seekCloudLayerHit(bounds1.x, bounds1.y, 0.0,
        camPos, rayDir, end1, stepDir, delta1, cursor1, hit1);
  #if ENABLE_CLOUD_LAYER2 > 0
    if (visible2 && start2 < end2)
      found2 = seekCloudLayerHit(bounds2.x, bounds2.y, 1500.0,
          camPos, rayDir, end2, stepDir, delta2, cursor2, hit2);
  #endif
  if (!found1 && !found2) return;
  // Preserve the empty-ray fast path: palette and lighting probes are lazy.
  AtmosphereState atmosphere = getCloudAirState();
  vec3 lightDir = getCloudWorldSunDir();
  vec3 sky = getCloudSkyGradientColor(rayDir, lightDir, atmosphere);
  #if CLOUD_QUALITY <= 1
    const int MAX_CLOUD_RUNS = 64;
  #elif CLOUD_QUALITY >= 3
    const int MAX_CLOUD_RUNS = 256;
  #else
    const int MAX_CLOUD_RUNS = 96;
  #endif
  vec2 seenDeck = vec2(0.0);
  vec4 owners1 = vec4(0.0);
  vec4 owners2 = vec4(0.0);
  // At most one owner per layer can enter within4m: distinct components
  // have at least two empty cells between them (12m even in the high deck).
  // Cache that owner's first material, not its later exposed face colours.
  vec4 nearSample1 = vec4(0.0);
  vec4 nearSample2 = vec4(0.0);
  // owner ID, accumulated occupied length, accumulated owner alpha.
  vec3 nearInfo1 = vec3(-1.0, 0.0, 0.0);
  vec3 nearInfo2 = vec3(-1.0, 0.0, 0.0);
  for (int i = 0; i < MAX_CLOUD_RUNS; i++) {
    bool second = found2 && (!found1 || hit2.distance < hit1.distance);
    CloudLayerHit hit = hit1;
    if (second) hit = hit2;
    float seed = second ? 1500.0 : 0.0;
    vec2 bounds = second ? bounds2 : bounds1;
    float endT = second ? end2 : end1;
    float packedCell = second ? cursor2.code : cursor1.code;
    float owner = mod(floor(packedCell * 65535.0 + 0.5), 64.0);
    bool firstOwner = false;
    if (second) firstOwner = claimCloudOwner(packedCell, owners2);
    else firstOwner = claimCloudOwner(packedCell, owners1);
    vec4 sampleCol = second ? nearSample2 : nearSample1;
    vec3 nearInfo = second ? nearInfo2 : nearInfo1;
    bool nearEntry = firstOwner && hit.distance < 4.0;
    if (firstOwner) {
      #ifdef YS_DEFERRED_CLOUD_LOD
      shadeCloudLayerSurface(second, hit, camPos, rayDir, lightDir, atmosphere, sky, sampleCol);
      #else
      // The implicit-LOD atlas sampler needs the original active fragment lanes.
      shadeCloudHit(hit.bounds.x, hit.bounds.y, second ? 0.4 : 0.9, seed,
          camPos, rayDir, lightDir,
          atmosphere.cloudAmbient * (second ? 1.05 : 1.0),
          atmosphere.cloudDirect * (second ? 1.08 : 1.0),
          atmosphere.cloudMoon * (second ? 1.08 : 1.0), sky,
          hit.normal, hit.sideLightBottom, hit.sideLightTop,
          hit.distance,
          camPos.xz + rayDir.xz * hit.distance, sampleCol);
      #endif
      sampleCol.a *= hit.traversalFade;
      sampleCol = applyCloudAerialPerspective(sampleCol, hit.distance,
          rayDir, sky, bounds.x, bounds.y);
      if ((second ? seenDeck.y : seenDeck.x) > 0.0) sampleCol.a *= rearVisibility;
      else if (sampleCol.a > 0.0) {
        if (second) seenDeck.y = 1.0;
        else seenDeck.x = 1.0;
      }
      if (nearEntry) {
        nearInfo = vec3(owner, 0.0, 0.0);
        if (second) nearSample2 = sampleCol;
        else nearSample1 = sampleCol;
      }
    }
    bool nearOwner = nearInfo.x == owner;
    vec3 span = vec3(hit.distance, 0.0, 0.0);
    if (nearOwner) {
      if (second)
        span = getCloudRunSpan(bounds.x, bounds.y, seed, camPos, rayDir,
            hit.distance, endT, sceneT, stepDir, delta2, cursor2);
      else
        span = getCloudRunSpan(bounds.x, bounds.y, seed, camPos, rayDir,
            hit.distance, endT, sceneT, stepDir, delta1, cursor1);
    }
    if (firstOwner || nearOwner) {
      compositeCloudRun(sampleCol, hit.distance, sceneT, seed, owner, nearOwner, span,
          nearInfo, frontClouds, backClouds);
      if (nearOwner) {
        if (second) nearInfo2 = nearInfo;
        else nearInfo1 = nearInfo;
      }
      if ((1.0 - frontClouds.a) * (1.0 - backClouds.a) <= 0.02) break;
      if (rearVisibility == 0.0 && sampleCol.a > 0.0) {
        if (second) found2 = false;
        else found1 = false;
        if (!found1 && !found2) break;
        continue;
      }
    }
    if (!nearOwner) {
      if (second)
        span = getCloudRunSpan(bounds.x, bounds.y, seed, camPos, rayDir,
            hit.distance, endT, sceneT, stepDir, delta2, cursor2);
      else
        span = getCloudRunSpan(bounds.x, bounds.y, seed, camPos, rayDir,
            hit.distance, endT, sceneT, stepDir, delta1, cursor1);
    }
    float nextT = span.x + 0.0001;
    if (second) {
      restartCloudDDA(bounds2.x, bounds2.y, rayDir, nextT, stepDir, delta2, cursor2);
      found2 = nextT < end2 && seekCloudLayerHit(bounds2.x, bounds2.y, 1500.0,
          camPos, rayDir, end2, stepDir, delta2, cursor2, hit2);
    } else {
      restartCloudDDA(bounds1.x, bounds1.y, rayDir, nextT, stepDir, delta1, cursor1);
      found1 = nextT < end1 && seekCloudLayerHit(bounds1.x, bounds1.y, 0.0,
          camPos, rayDir, end1, stepDir, delta1, cursor1, hit1);
    }
    if (!found1 && !found2) break;
  }
}

#endif // Advanced Overworld ray composition

#endif
