#ifndef YS_SURFACE_REFLECTIONS_GLSL
#define YS_SURFACE_REFLECTIONS_GLSL

#include "/common/pixel_specular.glsl"
#include "/common/puddle_tint.glsl"
#include "/common/receiver_sun.glsl"
#include "/common/getReflectionColor.fsh"
#include "/common/miniature_water_reflection.glsl"
#include "/common/surface_fog.glsl"
#include "/common/scene_fog_metadata.glsl"
#include "/common/cloud_translucent.glsl"
#if REFLECTIONS > 0
#ifdef YS_EXTENDED_MRT
#include "/common/water_glass_layer.glsl"
#endif
#include "/common/reflection_pixel_receiver.glsl"
#endif

#if defined(OVERWORLD) && defined(DISTANT_HORIZONS) && REFLECTIONS > 0
#include "/common/unified_water.glsl"
#endif

#if defined(OVERWORLD) && ENABLE_PUDDLES > 0 && REFLECTIONS > 0
vec3 getPuddleWaterTint(vec3 baseColor, vec4 foregroundCloud) {
	float waterOpacity = clamp(WATER_A, 0.0, 1.0);
	vec3 tint = getPuddleBaseTint();
	tint = mix(tint, foregroundCloud.rgb, foregroundCloud.a);

	return mix(baseColor, tint, waterOpacity * 0.42);
}

vec4 getPuddleReflectionColor(vec2 uv, float depth, vec3 normal, vec3 fragPos) {
	// Shading direction must never tilt the geometric plane rejection test.
	vec3 geometricNormal = normalize(rotateWorldToView(vec3(0.0, 1.0, 0.0)));
	return getReflectionColor(depth, normal, geometricNormal, fragPos);
}

vec3 applyPuddleReflections(vec3 color, vec2 uv, float depth, vec4 info,
                            vec4 effectData, float effectBlockMask) {
	float puddleMask = 0.0;
	float puddleDepth = depth;
	float puddleTransmission = 1.0 - clamp(effectData.b, 0.0, 1.0);
	bool puddleBehindGlass = false;
	vec3 puddleFragPos = vec3(0.0);
	vec3 puddlePlayerPos = vec3(0.0);
	float puddleWetness = smoothstep(0.05, 0.24, max(rainStrength, wetness));
	// The decoded mask is bounded by one: below this uniform wetness no
	// pixel can enter the puddle branch. Inside, skip non-puddle pixels
	// before view reconstruction or depth reads; the known upward face
	// normal uses no derivatives so quad neighbours stay independent.
	if (puddleWetness > 0.12) {
		float puddleCandidate = decodeEffectPuddleMask(effectData.a) * puddleWetness * (1.0 - effectBlockMask);
		bool puddleTranslucent = hasTranslucentFogMetadata(info);
		if (puddleCandidate > 0.12 && effectBlockMask < 0.5 && info.x <= 0.99
		    && (puddleTranslucent || (hasTerrainFogMetadata(info) && depth < 0.9999))) {
			bool puddleHasMetadata = hasTerrainFogMetadata(info);
			if (puddleTranslucent) {
				vec2 puddleUV = getFullResolutionReflectionUV(uv);
				float opaqueDepth = sampleReflectionTexture(depthtex1, puddleUV).r;
				// The preserved material tag belongs to the opaque epoch, not
				// the window. Water/portals/opaque frames block that epoch.
				puddleTransmission = getOpaqueEffectCacheTransmission(puddleUV, effectData, opaqueDepth);
				if (puddleTransmission > 0.0 && opaqueDepth > depth && opaqueDepth < 0.9999) {
					puddleBehindGlass = true;
					puddleDepth = opaqueDepth;
					puddleHasMetadata = true;
				} else {
					puddleTransmission = 0.0;
				}
			}
			if (puddleHasMetadata && puddleTransmission > 0.0) {
				puddleFragPos = reconstructViewPosition(uv, puddleDepth);
				puddlePlayerPos = viewToPlayer(puddleFragPos);
				puddleMask = puddleCandidate;
			}
		}
	}
	if (puddleMask > 0.12 && effectBlockMask < 0.5 && puddleDepth < 0.9999
	    && info.x <= 0.99 && puddleTransmission > 0.0) {
		vec3 puddleOriginalColor = color;
		vec4 foregroundCloud = vec4(0.0);
		#if defined(OVERWORLD) && CLOUD_STYLE == 2
			if (max(cameraPosition.y, cameraPosition.y + puddlePlayerPos.y) >= getCloudLayer1Bounds().x - 2.0) {
				foregroundCloud = getCloudTranslucentLayer(puddlePlayerPos);
			}
		#else
			foregroundCloud = getCloudTranslucentLayer(puddlePlayerPos);
		#endif
		// Like water, a puddle animates its reflected image, not its geometry.
		vec3 puddleWorldNormal = vec3(0.0, 1.0, 0.0);
		vec3 puddleNormal = normalize(rotateWorldToView(puddleWorldNormal));
		float puddleFogFade = getPuddleFogFade(puddleFragPos);
		float puddleNoV = clamp(abs(dot(
			puddleNormal, normalizeReflectionVector(-puddleFragPos))), 0.0, 1.0);
		float fresnel = getReflectionFresnel(puddleNoV, 0.025);
		float grazing = 1.0 - puddleNoV;
		float rimMask = smoothstep(0.04, 0.95, grazing);
		float flatViewMask = 1.0 - rimMask;
		float bodyMask = smoothstep(0.10, 0.34, puddleMask);
		float reflectionStrength = clamp(0.1 * REFLECTIONS, 0.0, 1.0);
		float puddleCoverage = clamp(bodyMask * 0.34 + puddleMask * 0.24, 0.0, 1.0);
		float maximumReflectionWeight = fresnel * reflectionStrength * puddleCoverage;
		vec4 puddleReflection = vec4(0.0);
		if (maximumReflectionWeight * puddleFogFade > 0.015) {
			#ifdef YS_HALF_RES_SSR_ACTIVE
				vec2 halfRes = max(floor(vec2(max(viewWidth, 1.0), max(viewHeight, 1.0)) * 0.5), vec2(1.0));
				vec2 halfInv = 1.0 / halfRes;
				vec2 hCoord = uv * halfRes - 0.5;
				vec2 h0 = floor(hCoord);
				vec2 hf = clamp(hCoord - h0, 0.0, 1.0);
				float linearZ = max(-puddleFragPos.z, 0.0);
				float tol = max(0.65, 0.07 * linearZ);
				vec4 accum = vec4(0.0);
				float wSum = 0.0;
				for (int dy = 0; dy <= 1; ++dy) {
					float wy = dy == 0 ? (1.0 - hf.y) : hf.y;
					for (int dx = 0; dx <= 1; ++dx) {
						float wx = dx == 0 ? (1.0 - hf.x) : hf.x;
						vec2 hq = clamp(h0 + vec2(float(dx), float(dy)), vec2(0.0), halfRes - vec2(1.0));
						vec2 hUV = (hq + 0.5) * halfInv;
						vec4 meta = sampleReflectionTexture(colortex11, hUV);
						if (meta.w > 0.5 && abs(meta.y - 2.0) < 0.25) {
							float wZ = 1.0 - smoothstep(tol, tol * 2.5, abs(meta.x - linearZ));
							float w = (wx * wy) * wZ;
							accum += sampleReflectionTexture(colortex10, hUV) * w;
							wSum += w;
						}
					}
				}
				if (wSum > 0.001) {
					puddleReflection = accum / wSum;
				} else {
					ReflectionPixelReceiver receiver = getPuddleReflectionPixelReceiver(
						uv, puddleDepth, puddleNormal, puddleFragPos, info, puddleWetness);
					puddleReflection = getPuddleReflectionColor(
						uv, receiver.depth, receiver.normal, receiver.position);
				}
			#else
				ReflectionPixelReceiver receiver = getPuddleReflectionPixelReceiver(
					uv, puddleDepth, puddleNormal, puddleFragPos, info, puddleWetness);
				puddleReflection = getPuddleReflectionColor(
					uv, receiver.depth, receiver.normal, receiver.position);
			#endif
		}
		float wetDarken = (bodyMask * 0.034 + puddleMask * mix(0.010, 0.026, rimMask)) * puddleFogFade;
		float ssrAlpha = clamp(puddleReflection.a, 0.0, 1.0);
		float ssrSoft = smoothstep(0.02, 0.22, ssrAlpha);
		vec3 puddleTint = getPuddleWaterTint(color, foregroundCloud);
		AtmosphereState puddleAtmosphere = getAtmosphereSkyState(
			timeAngle, skyColor, fogColor, rainStrength, rainFactor);
		vec3 directPuddleSpecular = vec3(0.0);
		#if ENABLE_SPECULAR > 0
			float directSkyVisibility = puddleAtmosphere.daylightAmount
				* (1.0 - puddleAtmosphere.weatherAmount * 0.82);
			if (directSkyVisibility > 0.05 && WET_SPECULAR_STRENGTH > 0.0) {
				// Puddles already require open skylight (>0.62) in gbuffers_terrain.
				// Avoid a 4-tap shadowtex1 lookup in composite2 for subtle wet sheen.
				float puddleShadowVisibility = smoothstep(0.04, 0.30, directSkyVisibility);
				vec3 puddleSpecularPos =
					(floor((puddlePlayerPos + cameraPosition) * 16.0) + 0.5) / 16.0
					- cameraPosition;
				puddleSpecularPos.y = puddlePlayerPos.y;
				vec3 puddleSunVec, puddleUpVec;
				getSunAndUpVectors(timeAngle, puddleSunVec, puddleUpVec);
				float puddleSpecularTerm = getPixelWaterSpecularTerm(
					puddleNormal, puddleSunVec, -playerToView(puddleSpecularPos),
					0.32, 0.025);
				directPuddleSpecular = getAtmosphereDirectColor(puddleAtmosphere) * puddleSpecularTerm
					* puddleShadowVisibility * directSkyVisibility
					* (WET_SPECULAR_STRENGTH * 0.60) * bodyMask * puddleMask * puddleFogFade;
			}
		#endif
		float tintAmount = puddleMask *
			(0.08 + 0.16 * bodyMask + 0.14 * flatViewMask) *
			clamp(WATER_A, 0.0, 1.0) *
			(1.0 - 0.25 * ssrSoft) *
			puddleFogFade;
		float reflectAmount = ssrAlpha * maximumReflectionWeight;
		// Modify the wet surface, not the cloud already in front of it.
		color = color * (1.0 - wetDarken)
			+ foregroundCloud.rgb * (foregroundCloud.a * wetDarken);
		color = mix(color, puddleTint, clamp(tintAmount, 0.0, 0.44));
		if (reflectAmount > 0.0) {
			vec3 foggedPuddleReflection = mix(puddleReflection.rgb,
				getFinalSurfaceFogColor(puddleFragPos, puddleAtmosphere), 1.0 - puddleFogFade);
			foggedPuddleReflection = mix(foggedPuddleReflection, foregroundCloud.rgb, foregroundCloud.a);
			color = mix(color, foggedPuddleReflection, clamp(reflectAmount, 0.0, 0.70));
		}
		color += directPuddleSpecular * (1.0 - foregroundCloud.a);
		#ifdef YS_EXTENDED_MRT
			if (puddleBehindGlass) {
				// Fetch decomposition only for an eligible puddle, not every
				// wet window pixel. B above is an RGBA8 visibility guard;
				// composition uses the matching float blend record instead.
				vec2 puddleUV = getFullResolutionReflectionUV(uv);
				puddleTransmission = 1.0 - clamp(
					sampleReflectionTexture(colortex9, puddleUV).a, 0.0, 1.0);
				vec3 puddleForeground = sampleReflectionTexture(colortex8, puddleUV).rgb;
				// The material above is affine: f(B) = a*B + b. Apply it only
				// to B in C=P+T*B, retaining every foreground pane exactly once.
				// No division by small T, no second alpha, no extra SSR trace.
				float tintWeight = clamp(tintAmount, 0.0, 0.44);
				float puddleBaseWeight = mix(1.0 - wetDarken,
					1.0 - clamp(WATER_A, 0.0, 1.0) * 0.42, tintWeight)
					* (1.0 - clamp(reflectAmount, 0.0, 0.70));
				vec3 materialOffset = color - puddleBaseWeight * puddleOriginalColor;
				color = puddleBaseWeight * puddleOriginalColor
					+ (1.0 - puddleBaseWeight) * puddleForeground
					+ puddleTransmission * materialOffset;
			}
		#endif
	}
	return color;
}
#endif

// Water uses Miniature's post-translucent scene/depth pair (colortex0/depthtex0).
// Puddles keep their independent opaque capture (colortex5/depthtex1) and
// geometric self-reflection rejection. Both inputs are immutable during SSR;
// optional heat has changed only the local receiver base, not either source.
vec3 applySurfaceReflections(vec3 color, vec2 uv, vec4 effectData, float effectBlockMask,
                            out bool airVolumeResolvedWithWater) {
	airVolumeResolvedWithWater = false;
	float depth = sampleReflectionTexture(depthtex0, uv).r;
	vec4 info = sampleSceneInfo(uv);

	#if REFLECTIONS > 0
	#if defined(OVERWORLD) && defined(DISTANT_HORIZONS)
	if (isEyeInWater == 0) {
		// Skip RGBA32F colortex9 and RGBA16F colortex14 reads on opaque native land:
		// water/glass/DH water can only exist when depth >= 1.0, water, translucent,
		// foreground overlay, or non-terrain overlays (vanilla clouds / selection lines).
		bool mayHaveUnifiedWater = depth >= 1.0 || isSceneInfoWater(info)
			|| hasTranslucentFogMetadata(info) || effectData.a > 0.75;
		#if CLOUD_STYLE != 2
		mayHaveUnifiedWater = mayHaveUnifiedWater || sampleReflectionTexture(colortex14, uv).a > 0.0;
		#else
		if (!mayHaveUnifiedWater && !hasTerrainFogMetadata(info))
			mayHaveUnifiedWater = sampleReflectionTexture(colortex14, uv).a > 0.0;
		#endif
		if (mayHaveUnifiedWater)
			color = applyUnifiedWater(color, uv, effectBlockMask, airVolumeResolvedWithWater);
	} else
	#endif
	if (isSceneInfoWater(info)) {
		// the normal doesn't come premultiplied by the normal matrix to
		// avoid the modelview transformations when view bobbing is on
		// which causes severe artifacts when moving
		vec3 prenormal = sampleReflectionTexture(colortex6, uv).xyz*2.0 - 1.0;
		// RGBA8 cannot encode 0.5 exactly. Remove its half-code zero error
		// before a tiny false slope becomes a half-block plane error in the distance.
		// This keeps exact voxel normals without another full-screen float buffer.
		prenormal *= step(vec3(1.5 / 255.0), abs(prenormal));

		vec3 normal = normalize(rotateWorldToView(prenormal));
		vec3 fragPos = reconstructViewPosition(uv, depth);
		#if defined(OVERWORLD) && ENABLE_GODRAYS > 0
			// The mirrored RGB adapter completes the same immutable air scene.
			// Complete this receiver before mixing too; composite2 must not add
			// its air volume again. Puddles keep their original post-SSR order.
			if (isEyeInWater == 0 && effectBlockMask < 0.5) {
				color = addAirVolumeLight(color, getWaterReceiverVolumeLight(uv, depth));
				airVolumeResolvedWithWater = true;
			}
		#endif
		ReflectionPixelReceiver receiver = getWaterReflectionPixelReceiver(
			uv, depth, normal, fragPos, info, false, effectBlockMask);
		// One existing trace at a real same-plane texel. Original per-pixel
		// water, coverage and fog remain local; boundaries keep their own ray.
		vec4 reflectionColor = getMiniatureWaterReflectionColor(
			receiver.depth, receiver.normal, receiver.position);
		reflectionColor.a = clamp(reflectionColor.a, 0.0, 1.0);
		// Miniature's water material reflectivity is 0.99. Its helper already
		// applies Fresnel/vignette. Stored surface fog only limits visibility:
		// re-fogging source RGB would count its existing camera-path fog twice.
		// This horizon closure is not a reconstruction of reflected optical depth.
		float reflectionVisibility = 1.0 - getRecordedSurfaceFog(info);
		// The receiver already contains camera-to-water clouds. Give the
		// replacement RGB the same foreground, without moving the SSR source.
		#if defined(IS_IRIS) || !defined(MC_VERSION) || MC_VERSION >= 11300 || !defined(OVERWORLD)
		if (reflectionColor.a * reflectionVisibility > 0.0) {
			reflectionColor.rgb = getCloudTranslucentColor(reflectionColor.rgb, viewToPlayer(fragPos));
			color = mix(color, reflectionColor.rgb,
				clamp(reflectionColor.a * 0.99 * 0.1 * REFLECTIONS * reflectionVisibility, 0.0, 1.0));
		}
		#else
		if (isEyeInWater == 0 && reflectionVisibility > 0.0) {
			vec3 viewDir = normalize(fragPos);
			vec3 reflWorld = normalize(mat3(gbufferModelViewInverse) * reflect(viewDir, normal));
			float NoV = clamp(dot(normal, -viewDir), 0.0, 1.0);
			float fresnel = clamp(0.10 + 0.88 * pow(1.0 - NoV, 3.0), 0.0, 0.99);
			float skyAccess = smoothstep(0.05, 0.85, info.z);
			AtmosphereState reflAir = getAtmosphereSkyState(
				timeAngle, skyColor, fogColor, rainStrength, rainFactor);
			vec3 reflSunDir = getAtmosphereSunDirection(timeAngle);
			vec3 skyFallback = evaluateAtmosphereSky(
				reflAir, max(reflWorld.y, 0.0), max(dot(reflWorld, reflSunDir), 0.0));
			float hitWeight = clamp(reflectionColor.a / max(1.0 - NoV, 0.001), 0.0, 1.0);
			vec3 envColor = mix(skyFallback, reflectionColor.rgb, hitWeight);
			float envAlpha = mix(fresnel * skyAccess, reflectionColor.a, hitWeight);
			if (envAlpha > 0.0) {
				envColor = getCloudTranslucentColor(envColor, viewToPlayer(fragPos));
				color = mix(color, envColor,
					clamp(envAlpha * 0.99 * 0.1 * REFLECTIONS * reflectionVisibility, 0.0, 1.0));
			}
		} else if (reflectionColor.a * reflectionVisibility > 0.0) {
			reflectionColor.rgb = getCloudTranslucentColor(reflectionColor.rgb, viewToPlayer(fragPos));
			color = mix(color, reflectionColor.rgb,
				clamp(reflectionColor.a * 0.99 * 0.1 * REFLECTIONS * reflectionVisibility, 0.0, 1.0));
		}
		#endif
	#ifdef YS_EXTENDED_MRT
	} else if (hasTranslucentFogMetadata(info) && isEyeInWater == 0 && effectBlockMask < 0.5) {
		// Only the covered receiver uses this separate layer. Keep the direct
		// Miniature branch (including its post-translucent depth/RGB pair)
		// unchanged. Nearest reads keep neighbouring window pixels independent.
		vec2 size = vec2(max(viewWidth, 1.0), max(viewHeight, 1.0));
		vec2 layerUV = (floor(clamp(uv * size, vec2(0.0), size - 1.0)) + 0.5) / size;
		vec3 layer = texture2D(colortex9, layerUV).rgb;
		float transmission = clamp(layer.b, 0.0, 1.0);
		// Vanishing transmission is invisible and unsafe to divide. The record
		// is zero for no water, opaque occluders and unsupported intervening draws.
		if (transmission > 1.0 / 255.0) {
			float waterViewDepth = layer.r / transmission;
			vec3 frontPosition = reconstructViewPosition(uv, depth);
			vec3 waterPosition = frontPosition * (waterViewDepth / max(-frontPosition.z, 0.0001));
			vec4 waterClip = gbufferProjection * vec4(waterPosition, 1.0);
			float waterDepth = waterClip.z / waterClip.w * 0.5 + 0.5;
			if (waterViewDepth > -frontPosition.z + 0.0001 && waterDepth < 1.0) {
				vec3 waterWorldNormal;
				float waterFog;
				unpackWaterLayerNormalFog(layer.g / transmission, waterWorldNormal, waterFog);
				ReflectionPixelReceiver receiver = getWaterReflectionPixelReceiver(
					uv, waterDepth, normalize(rotateWorldToView(waterWorldNormal)),
					waterPosition, info, true, effectBlockMask);
				vec4 reflectionColor = getCoveredMiniatureWaterReflectionColor(
					receiver.depth, receiver.normal, receiver.position);
				float weight = clamp(reflectionColor.a * 0.99 * 0.1 * REFLECTIONS
					* (1.0 - waterFog), 0.0, 1.0);
				if (weight > 0.0) {
					vec3 foreground = texture2D(colortex8, layerUV).rgb;
					reflectionColor.rgb = getCloudTranslucentColor(reflectionColor.rgb, viewToPlayer(waterPosition));
					// C=P+T*W -> (1-w)*C+w*(P+T*R). This changes only the water,
					// not the tint/opacity of one or several foreground panes.
					// Work BEFORE nonlinear receiver air composition; composite2 adds
					// the camera-path volume once afterwards, retaining fog over glass.
					color = mix(color, foreground + transmission * reflectionColor.rgb, weight);
				}
			}
		}
	#endif
	}
	#endif

	#if defined(OVERWORLD) && ENABLE_PUDDLES > 0 && REFLECTIONS > 0
		if (!isSceneInfoWater(info) && depth < 0.9999) {
			color = applyPuddleReflections(color, uv, depth, info, effectData, effectBlockMask);
		}
	#endif

	return color;
}

#endif
