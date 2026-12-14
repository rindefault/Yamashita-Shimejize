#ifndef YS_AURORA_FSH
#define YS_AURORA_FSH

#include "/common/texture_grad_capabilities.glsl"

// Preserve the original acid-violet / lime curtain palette.
const vec3 auroraLowCol = vec3(7.0, 2.1, 8.0);
const vec3 auroraHighCol = vec3(8.0, 12.0, 6.0);

vec4 sampleAuroraNoiseTex(vec2 uv) {
  // Cell traversal/cache branches diverge per fragment. Explicit level zero
  // avoids relying on undefined implicit derivatives inside those branches.
  #ifdef YS_GLSL_MODERN
    return textureLod(noisetex, uv, 0.0);
  #elif defined(YS_TEXTURE_GRAD_ARB)
    return texture2DLod(noisetex, uv, 0.0);
  #else
    // Legacy hardware without explicit LOD: noisetex has only the base level.
    return texture2D(noisetex, uv);
  #endif
}

float isNightTime() {
  // The closed dawn endpoint is dark. sin(3.14159) leaves a positive residual.
  if (time >= 23000.0) return 0.0;
  float nightDuration = 23000.0 - 11000.0;
  float t = clamp((time - 11000.0) / nightDuration, 0.0, 1.0);

  // Keep the original night envelope, peaking at 0.88 near midnight.
  return 0.8 * sin(t * 3.14159) * 1.1;
}

// Rain strength also represents snowfall in the cold-biome Aurora route.
float getAuroraWeatherVisibility(float precipitation) {
  return 1.0 - smoothstep(0.0, 1.0, precipitation);
}

float sampleAuroraCellEmission(vec2 cell, float animation) {
  vec2 planeUV = cell * 0.0007;
  float ridge = sampleAuroraNoiseTex(planeUV).b;
  ridge = pow2(pow2(pow2(pow2(1.0 - 2.0 * abs(ridge - 0.5)))));
  if (ridge <= 1e-6) return 0.0;
  float detail = approxPowOnePointFive(sampleAuroraNoiseTex(planeUV * 100.0 + animation).b);
  return ridge * detail;
}

float getAuroraCellEmission(vec2 cell, float animation,
                            inout vec2 cachedCell, inout float cachedEmission) {
  // Far quads can share a corner with the preceding exact cell or quad.
  if (all(equal(cell, cachedCell))) return cachedEmission;
  cachedCell = cell;
  cachedEmission = sampleAuroraCellEmission(cell, animation);
  return cachedEmission;
}

vec3 getAuroraIntervalWeight(float start, float end) {
  // Exact polynomial quadrature over u = (layer + 1 + phase) / 12 using
  // midpoint moments of m = 1 - u^2 for the original violet/lime curtain palette.
  float width = end - start;
  float middle = (start + end) * 0.5;
  float middle2 = middle * middle;
  float half2 = width * width * 0.25;
  float remaining = 1.0 - middle2;
  float mean1 = remaining - half2 / 3.0;
  float mean3 = remaining * remaining * remaining
              + half2 * (4.0 * remaining * middle2 - remaining * remaining)
              + half2 * half2 * (0.6 * remaining - 2.4 * middle2)
              - half2 * half2 * half2 / 7.0;
  return width * (auroraLowCol * mean1 + (auroraHighCol - auroraLowCol) * mean3);
}

float getAuroraTailEmission(vec2 baseCell, vec2 localPosition, float animation,
                           inout vec2 cachedQuad, inout vec4 cachedQuadEmission,
                           inout vec2 cachedCell, inout float cachedEmission) {
  // Interpolate completed original cell radiance, not noise before its powers.
  // Cell-centred interpolation is continuous across both grid axes. The whole
  // quad can be reused when consecutive short-tail samples remain inside it.
  vec2 centred = localPosition - 0.5;
  vec2 quad = baseCell + floor(centred);
  vec2 fraction = fract(centred);
  if (!all(equal(quad, cachedQuad))) {
    cachedQuadEmission.x = getAuroraCellEmission(quad, animation, cachedCell, cachedEmission);
    cachedQuadEmission.y = getAuroraCellEmission(quad + vec2(1.0, 0.0), animation, cachedCell, cachedEmission);
    cachedQuadEmission.z = getAuroraCellEmission(quad + vec2(0.0, 1.0), animation, cachedCell, cachedEmission);
    cachedQuadEmission.w = getAuroraCellEmission(quad + vec2(1.0), animation, cachedCell, cachedEmission);
    cachedQuad = quad;
  }
  return mix(mix(cachedQuadEmission.x, cachedQuadEmission.y, fraction.x),
             mix(cachedQuadEmission.z, cachedQuadEmission.w, fraction.x), fraction.y);
}

vec3 getAuroraPhaseIntegral(vec2 rayPlane, vec2 cameraOffset, float animation) {
  // The ten contiguous shared-phase intervals combine into u=[1/12,11/12].
  // Traverse t=u*u: the original floor-cell field is linear in this variable.
  // There are no fixed u sheets, per-effect Bayer, or temporal samples left.
  const float PHASE_START = 1.0 / 12.0;
  const float T_START = 1.0 / 144.0;
  const float T_SPAN = 120.0 / 144.0;
  const int MAX_EXACT_CELLS = 64;
  const float EXACT_SPATIAL_SPAN = 62.0;
  const int FAR_TAIL_BINS = 8;

  vec2 absoluteStart = rayPlane * ((1.2 + T_START) * 11.0) + cameraOffset;
  vec2 baseCell = floor(absoluteStart);
  vec2 origin = absoluteStart - baseCell;
  vec2 delta = rayPlane * (11.0 * T_SPAN);
  vec2 cell = floor(origin);
  if (delta.x < 0.0 && origin.x == cell.x) cell.x -= 1.0;
  if (delta.y < 0.0 && origin.y == cell.y) cell.y -= 1.0;

  // A continuous L1 path length of 62 intersects at most 64 cells. Unlike a
  // cutoff after an integer cell count, this boundary never moves one whole
  // cell when the starting point crosses a grid edge. Ordinary upper sky is
  // entirely exact; the distant residual interval grows continuously from 0.
  float frontEnd = min(1.0, EXACT_SPATIAL_SPAN / max(abs(delta.x) + abs(delta.y), 1e-6));

  vec2 direction = sign(delta);
  vec2 nextBoundary = vec2(1e20);
  vec2 crossingStep = vec2(1e20);
  if (delta.x != 0.0) {
    float boundary = delta.x > 0.0 ? cell.x + 1.0 : cell.x;
    nextBoundary.x = (boundary - origin.x) / delta.x;
    crossingStep.x = abs(1.0 / delta.x);
  }
  if (delta.y != 0.0) {
    float boundary = delta.y > 0.0 ? cell.y + 1.0 : cell.y;
    nextBoundary.y = (boundary - origin.y) / delta.y;
    crossingStep.y = abs(1.0 / delta.y);
  }

  vec3 result = vec3(0.0);
  vec2 cachedCell = vec2(1e20);
  float cachedEmission = 0.0;
  float previous = 0.0;
  float cachedPhaseAt = 0.0;
  float previousPhase = PHASE_START;
  for (int i = 0; i < MAX_EXACT_CELLS; i++) {
    float end = min(min(nextBoundary.x, nextBoundary.y), frontEnd);
    // Include the endpoint even if repeated float additions leave a tiny
    // residual interval in the final permitted exact cell.
    if (i == MAX_EXACT_CELLS - 1) end = frontEnd;
    if (end > previous) {
      #if defined(YS_GLSL_MODERN) || defined(YS_TEXTURE_GRAD_ARB)
        // A DDA crossing advances to a new integer cell. Keep its emission
        // for the first far quad, which can revisit this exact endpoint.
        cachedCell = baseCell + cell;
        cachedEmission = sampleAuroraCellEmission(cachedCell, animation);
        float emitted = cachedEmission;
      #else
        float emitted = getAuroraCellEmission(baseCell + cell, animation, cachedCell, cachedEmission);
      #endif
      if (emitted > 1e-6) {
        if (cachedPhaseAt != previous) {
          previousPhase = sqrt(T_START + T_SPAN * previous);
        }
        float endPhase = sqrt(T_START + T_SPAN * end);
        result += emitted * getAuroraIntervalWeight(previousPhase, endPhase);
        previousPhase = endPhase;
        cachedPhaseAt = end;
      }
    }
    previous = end;
    if (end >= 1.0) return result;
    if (end >= frontEnd) break;
    bool crossX = nextBoundary.x <= nextBoundary.y;
    bool crossY = nextBoundary.y <= nextBoundary.x;
    if (crossX) { cell.x += direction.x; nextBoundary.x += crossingStep.x; }
    if (crossY) { cell.y += direction.y; nextBoundary.y += crossingStep.y; }
  }

  // Preserve the entire remaining interval, not just its first visible cells.
  // Positions and completed-cell interpolation vary continuously: no major-
  // axis selection, integer stride changes or per-effect screen pattern.
  // The spectral weight remains analytical, only distant emission is sampled.
  // At most 64 exact cells * 2 + 8 tail quads * 8 = 192 texture reads, often fewer
  // through early completion and repeated-quad reuse near the tail onset.
  vec2 cachedQuad = vec2(1e20);
  vec4 cachedQuadEmission = vec4(0.0);
  for (int j = 0; j < FAR_TAIL_BINS; j++) {
    float end = j == FAR_TAIL_BINS - 1 ? 1.0
              : frontEnd + (1.0 - frontEnd) * (float(j + 1) / float(FAR_TAIL_BINS));
    if (end > previous) {
      vec2 localPosition = origin + delta * ((previous + end) * 0.5);
      float emitted = getAuroraTailEmission(baseCell, localPosition, animation,
                                           cachedQuad, cachedQuadEmission, cachedCell, cachedEmission);
      if (emitted > 1e-6) {
        if (cachedPhaseAt != previous) {
          previousPhase = sqrt(T_START + T_SPAN * previous);
        }
        float endPhase = sqrt(T_START + T_SPAN * end);
        result += emitted * getAuroraIntervalWeight(previousPhase, endPhase);
        previousPhase = endPhase;
        cachedPhaseAt = end;
      }
    }
    previous = end;
    if (end >= 1.0) break;
  }
  return result;
}

vec3 getAurora(vec3 viewPos) {

  // Appear once every 3 nights in cold biomes with clear skies.
  float visibility = isNightTime() * isCold
    * ((mod(float(worldDay), 3.0) == 0.0) ? 1.0 : 0.0)
    * getAuroraWeatherVisibility(rainStrength);

  // Get view pos height
  float posHeight = dot(normalize(viewPos), upVec);

  // The horizon envelope is exactly zero below this elevation. Reject before
  // plane division and noise reads, not after evaluating invisible geometry.
  if (posHeight > 0.02 && visibility > 0.0) {

      // World pos position
      vec3 wpos = mat3(gbufferModelViewInverse) * viewPos;
           wpos.xz /= wpos.y;

      vec2 cameraPositionM = cameraPosition.xz * 0.075;

      float auroraAnimate = frameTimeCounter * 0.001;
      vec3 aurora = getAuroraPhaseIntegral(wpos.xz, cameraPositionM, auroraAnimate);

      // Atmospheric perspective: fade aurora near the horizon.
      // At low elevation (posHeight ≈ 0), the plane projection makes wpos.xz
      // enormous, so retain HEAD's smooth horizon envelope alongside the
      // phase integral. The underlying original floor-cell field remains.
      // Smoothstep in sine elevation reaches full strength near 11.5 degrees.
      float horizonFade = smoothstep(0.02, 0.20, posHeight);

      // Original .8/10 combined with dPhase=12*du gives .96, not a second
      // normalization by the interval length. Final owns the only quantizer.
      return aurora * (0.96 * visibility * horizonFade);
  }

  else return vec3(0.0);
}

float getNoise(vec2 pos) {
	return fract(sin(dot(pos, vec2(12.9898, 4.1414))) * 43758.5453);
}

vec3 getStars(vec3 viewPos) {
	float nightVisibility = isNightTime();
	if (nightVisibility == 0.0) return vec3(0.0);
	vec3 wpos = mat3(gbufferModelViewInverse) * viewPos;
	vec3 planeCoord = wpos / max(wpos.y + length(wpos.xz), 1e-4);
	vec2 wind = vec2(frameTimeCounter, 0.0);
	vec2 coord = planeCoord.xz * 0.4 + cameraPosition.xz * 0.0001 + wind * 0.00125;
	coord = floor(coord * 1024.0) / 1024.0;

	float VoU = clamp(dot(normalize(viewPos), upVec), 0.0, 1.0);
	float multiplier = sqrt(sqrt(VoU)) * 5.0 * (1.0 - rainStrength) * 1.0;

	float star = 1.0;

	if (VoU > 0.0) {
		star *= getNoise(coord.xy);
		star *= getNoise(coord.xy + 0.10);
		star *= getNoise(coord.xy + 0.23);
	}
	star = clamp(star - 0.7825, 0.0, 1.0) * multiplier;
  vec3 finalStars = star * pow(vec3(1.5, 1.3, 1.0), vec3(2.3));// * isNightTime();

  // Blur
	return finalStars * nightVisibility;
}

#endif
