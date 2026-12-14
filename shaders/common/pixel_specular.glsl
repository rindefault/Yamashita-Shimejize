#ifndef YS_PIXEL_SPECULAR_GLSL
#define YS_PIXEL_SPECULAR_GLSL

vec3 normalizeSpecularVector(vec3 value) {
   return value * inversesqrt(max(dot(value, value), 1e-8));
}

vec3 getSpecularLightColor(vec3 vertexSunColor, vec3 sceneDirectColor) {
   // Diffuse, transmission and glints see the same emitter colour.
   return max(sceneDirectColor, vec3(0.0));
}

float getSpecularFifthPower(float value) {
   float squared = value * value;
   return squared * squared * value;
}

vec3 getClosestSquareSunDirection(
   vec3 normalView,
   vec3 lightView,
   vec3 viewToCamera
) {
   vec3 N = normalizeSpecularVector(normalView);
   vec3 L = normalizeSpecularVector(lightView);
   vec3 V = normalizeSpecularVector(viewToCamera);
   vec3 reflectedView = reflect(-V, N);

   vec3 referenceAxis = abs(L.y) < 0.94
      ? vec3(0.0, 1.0, 0.0)
      : vec3(1.0, 0.0, 0.0);
   vec3 tangent = normalizeSpecularVector(cross(referenceAxis, L));
   vec3 bitangent = cross(L, tangent);
   float forward = dot(reflectedView, L);
   if (forward <= 0.0001) return L;

   // Minecraft's emitter is a square sprite, not a mathematical point. Clamp
   // the reflected direction to the closest point on that finite angular
   // square before evaluating the BRDF. A sharp surface therefore converges
   // to a square glint instead of an isotropic circular disc.
   const float SUN_HALF_ANGLE_TAN = 0.014;
   vec2 projected = vec2(dot(reflectedView, tangent),
                         dot(reflectedView, bitangent)) / forward;
   vec2 closest = clamp(projected,
                        vec2(-SUN_HALF_ANGLE_TAN),
                        vec2( SUN_HALF_ANGLE_TAN));
   return normalizeSpecularVector(L + tangent * closest.x + bitangent * closest.y);
}

vec2 getSpecularSurfaceCoord(vec3 absoluteWorldPos, vec3 worldNormal) {
   vec3 axisWeight = abs(worldNormal);
   if (axisWeight.y >= axisWeight.x && axisWeight.y >= axisWeight.z) {
      return absoluteWorldPos.xz;
   }
   if (axisWeight.x >= axisWeight.z) {
      return absoluteWorldPos.zy;
   }
   return absoluteWorldPos.xy;
}

float evaluateGGXSun(
   vec3 normalView,
   vec3 lightView,
   vec3 viewToCamera,
   float perceptualRoughness,
   float baseReflectance
) {
   vec3 N = normalizeSpecularVector(normalView);
   vec3 V = normalizeSpecularVector(viewToCamera);
   vec3 L = getClosestSquareSunDirection(N, lightView, V);
   vec3 H = normalizeSpecularVector(L + V);

   float NoL = max(dot(N, L), 0.0);
   float NoV = max(dot(N, V), 0.0);
   if (NoL <= 0.0 || NoV <= 0.0) return 0.0;

   float NoH = max(dot(N, H), 0.0);
   float VoH = max(dot(V, H), 0.0);

   // A finite minimum roughness approximates the angular size of Minecraft's
   // square sun and prevents a one-pixel mathematical singularity.
   float roughness = clamp(perceptualRoughness, 0.075, 1.0);
   float alpha = roughness * roughness;
   float alphaSquared = alpha * alpha;
   float distributionDenom = NoH * NoH * (alphaSquared - 1.0) + 1.0;
   float distribution = alphaSquared
                      / max(PI * distributionDenom * distributionDenom, 1e-5);

   float geometryK = (roughness + 1.0);
   geometryK = geometryK * geometryK * 0.125;
   float geometryView = NoV / mix(NoV, 1.0, geometryK);
   float geometryLight = NoL / mix(NoL, 1.0, geometryK);
   float geometry = geometryView * geometryLight;

   float fresnel = baseReflectance
                 + (1.0 - baseReflectance) * getSpecularFifthPower(1.0 - VoH);
   float brdf = distribution * geometry * fresnel
              / max(4.0 * NoV * NoL, 1e-4);

   // Keep direct reflection as scene-linear HDR radiance. A local shoulder
   // turned the centre into a flat disc and duplicated the final tonemap.
   return max(brdf * NoL, 0.0);
}

float getSurfaceSunSpecularTerm(
   vec3 normalView,
   vec3 lightView,
   vec3 viewToCamera,
   float perceptualRoughness,
   float baseReflectance
) {
   vec3 N = normalizeSpecularVector(normalView);
   vec3 V = normalizeSpecularVector(viewToCamera);
   vec3 L = getClosestSquareSunDirection(N, lightView, V);
   vec3 H = normalizeSpecularVector(L + V);
   float NoL = clamp(dot(N, L), 0.0, 1.0);
   float NoV = clamp(dot(N, V), 0.0, 1.0);
   if (NoL <= 0.0 || NoV <= 0.0) return 0.0;

   float NoH = clamp(dot(N, H), 0.0, 1.0);
   float VoH = clamp(dot(V, H), 0.0, 1.0);
   float roughness = clamp(perceptualRoughness, 0.20, 1.0);
   float alpha = roughness * roughness;
   float alphaSquared = alpha * alpha;
   float distributionDenom = NoH * NoH * (alphaSquared - 1.0) + 1.0;
   float distribution = alphaSquared
      / max(PI * distributionDenom * distributionDenom, 1e-5);

   // Height-correlated Smith visibility retains the broad grazing response
   // of rough dielectrics. The previous Schlick geometry approximation with
   // k=(roughness+1)^2/8 over-suppressed both a low sun and a low camera angle.
   // This is the solid-surface path only; water keeps its separate calibration.
   float lambdaView = NoL * sqrt(NoV * NoV * (1.0 - alphaSquared) + alphaSquared);
   float lambdaLight = NoV * sqrt(NoL * NoL * (1.0 - alphaSquared) + alphaSquared);
   float visibility = 0.5 / max(lambdaView + lambdaLight, 1e-5);
   float fresnel = baseReflectance + (1.0 - baseReflectance)
                 * getSpecularFifthPower(1.0 - VoH);
   return max(distribution * visibility * fresnel * NoL, 0.0);
}

float getSurfaceSpecularSkyAccess(float lightmapY) {
   // Use the same normalized skylight range as diffuse lighting. A second
   // high .52-.92 threshold erased valid sunlit patches beneath tree crowns;
   // actual shadow visibility still blocks the sun where geometry occludes it.
   float skyAccess = clamp((lightmapY - 0.03125) * (16.0 / 15.0), 0.0, 1.0);
   return skyAccess * skyAccess * (3.0 - 2.0 * skyAccess);
}

vec3 getSurfaceSpecularNormalWorld(vec3 geometricNormal, vec3 reliefNormal) {
   // Diffuse describes the full matte relief. The broader specular coating
   // sees its softened average rather than producing sharp edge-only sparks.
   float normalAmount = 0.75 * clamp(MATERIAL_NORMAL_STRENGTH, 0.0, 1.5);
   return normalizeSpecularVector(mix(geometricNormal, reliefNormal, normalAmount));
}

float getPixelSpecularTerm(
   vec3 normalView,
   vec3 lightView,
   vec3 viewToCamera,
   float roughness,
   float baseReflectance,
   float solarHeight
) {
   // The caller supplies the texture-texel centre before divergent material branches.
   vec3 facetView = viewToCamera;
   float smoothTerm = getSurfaceSunSpecularTerm(
      normalView, lightView, facetView, roughness, baseReflectance);
   // A rough coating spreads low sunlight across many texels. Keep its broad
   // tails readable against the dawn atmosphere without narrowing roughness,
   // boosting polished/metal glints or creating a second clearcoat hotspot.
   // Only the emitter elevation changes this response; neither camera motion
   // nor texture colour controls the gain. The caller still supplies actual
   // shadow visibility, skylight, AO and the existing material strength.
   float lowSun = 1.0 - smoothstep(0.15, 0.65, max(solarHeight, 0.0));
   float roughCoating = smoothstep(0.55, 0.85, roughness);
   float lowSunGain = 1.0 + 0.55 * lowSun * roughCoating;
   return smoothTerm * (5.0 * lowSunGain);
}

float getPixelWaterSpecularTerm(
   vec3 normalView,
   vec3 lightView,
   vec3 viewToCamera,
   float roughness,
   float baseReflectance
) {
   float smoothTerm = evaluateGGXSun(
      normalView, lightView, viewToCamera, roughness, baseReflectance);
   if (smoothTerm <= 0.0) return 0.0;

   // The caller supplies a fixed receiver-texel view vector. There is no
   // wave normal or second world-grid quantizer hidden in this BRDF.
   return smoothTerm;
}

vec2 getPixelWaterWaveGradient(vec2 worldXZ, float animationTime) {
   // Analytic slope of three waves at world-locked sample cells. The previous
   // four finite differences evaluated twelve sine waves per water pixel.
   vec2 fine = (floor(worldXZ * 8.0) + 0.5) * 0.125;
   vec2 broad = (floor(worldXZ * 2.0) + 0.5) * 0.5;
   float t = animationTime;
   vec2 directionA = vec2(1.17, 0.43);
   vec2 directionB = vec2(-0.38, 1.41);
   vec2 directionC = vec2(2.03, 1.73);
   vec2 gradient = cos(dot(broad, directionA) + t * 1.05)
                 * directionA * 0.52;
   gradient += cos(dot(fine, directionB) - t * 0.73 + 1.7)
             * directionB * 0.32;
   gradient += cos(dot(fine, directionC) + t * 0.39 + 4.1)
             * directionC * 0.16;
   return gradient;
}

vec2 getWaterSurfaceCoord(vec3 absoluteWorldPos, vec3 worldNormal) {
   return getSpecularSurfaceCoord(absoluteWorldPos, worldNormal);
}

float getWaterDetailVisibility(vec3 absoluteWorldPos, vec3 worldNormal) {
   vec2 surfaceCoord = getWaterSurfaceCoord(absoluteWorldPos, worldNormal);
   float footprint = max(length(dFdx(surfaceCoord)), length(dFdy(surfaceCoord)));
   return 1.0 - smoothstep(0.10, 0.42, footprint);
}

float getPixelWaterRoughness(float detailVisibility) {
   // Normal detail which is too small for the current pixel footprint becomes
   // microfacet variance instead of simply disappearing into a flat, still-
   // sharp plane. This is the normal-filtering energy conservation invariant.
   const float resolvedRoughness = 0.15;
   float unresolvedVariance = (1.0 - clamp(detailVisibility, 0.0, 1.0)) * 0.055;
   return clamp(sqrt(resolvedRoughness * resolvedRoughness + unresolvedVariance),
                resolvedRoughness, 0.48);
}

#endif
