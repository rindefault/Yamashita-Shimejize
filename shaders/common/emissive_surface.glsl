#ifndef EMISSIVE_SURFACE_GLSL
#define EMISSIVE_SURFACE_GLSL

#include "/common/emissive_materials.glsl"
#include "/common/source_radiance.glsl"
#if ENABLE_ORE_GLOW > 0
#include "/common/ore_glow.glsl"
#endif

// Explicit vanilla source profiles have no authored biome/power tint. Their
// vertex RGB may contain baked face lighting, which must not dim a lamp.
// Generic materials keep authored tint (notably redstone power and plants).
vec3 getEmissiveSourceColor(float materialId, vec3 textureColor, vec3 tintedColor) {
	float blockId = getDecodedMaterialId(materialId);
	bool intrinsicTexture = (blockId >= MATERIAL_EMISSIVE_FULL_WARM
		&& blockId <= MATERIAL_EMISSIVE_AMETHYST_SMALL)
		|| blockId == MATERIAL_HOT_LAVA || blockId == MATERIAL_HOT_WARM_STRONG
		|| blockId == MATERIAL_NETHER_FUNGUS || blockId == MATERIAL_POTTED_NETHER_FUNGUS
		|| blockId == MATERIAL_HOT_COOL_STRONG || isGemOreBlock(blockId);
	return intrinsicTexture ? textureColor : tintedColor;
}

// These profiles distinguish an authored luminous surface from its casing.
// Inspect the untinted texture: baked vertex face shading is illumination,
// not a property of an emitter. Resource packs can author different palettes;
// these conservative masks target the installed vanilla material textures.
float getWarmCampfireCore(vec3 sourceColor) {
	float yellowWhite = smoothstep(1.13, 1.35, dot(sourceColor, sourceColor));
	float redFlame = smoothstep(0.08, 0.14, sourceColor.r - sourceColor.g)
		* (1.0 - smoothstep(0.20, 0.28, sourceColor.b / max(sourceColor.r, 0.001)));
	return max(yellowWhite, redFlame);
}

float getWarmWindowCore(vec3 sourceColor) {
	float redFlame = smoothstep(0.135, 0.160, sourceColor.r - sourceColor.g)
		* smoothstep(0.05, 0.16, sourceColor.g - sourceColor.b);
	float yellowFlame = smoothstep(0.65, 0.83, min(sourceColor.r, sourceColor.g))
		* smoothstep(0.14, 0.23, sourceColor.g - sourceColor.b);
	// The furnace has actual white-hot pixels. Its brightest stone is 197/255;
	// a hue-only warm test loses the flame, a luma-only test lights the stone.
	float whiteFlame = smoothstep(0.90, 0.97,
		min(sourceColor.r, min(sourceColor.g, sourceColor.b)));
	return max(redFlame, max(yellowFlame, whiteFlame));
}

// Bright texture details feed the glow field; a luminous surface is not a
// uniform bloom mask. Keep this below the extraction knee's saturation so
// broad sources retain their pattern instead of adding a second white face.
// This also moderates their existing coloured spill, not the block lightmap.
float getEmissiveSurfaceGlow(vec3 sourceColor) {
	return 0.24 * smoothstep(0.18, 0.90, dot(sourceColor, vec3(0.299, 0.587, 0.114)));
}

// x/y are the heat/glow metadata; z is the intrinsic surface support; w is
// its scene-encoded radiance floor. Glow strength and source brightness are
// separate: dark authored details can be self-lit without producing a halo.
vec4 getEmissiveSurfaceResponse(
	float materialId,
	vec3 sourceColor,
	float sourceAlpha,
	vec3 materialEffects
) {
	#if ENABLE_ORE_GLOW > 0
		if (isGemOreBlock(materialId))
			return getGemOreSurfaceResponse(materialId, sourceColor, sourceAlpha);
	#endif
	if (materialEffects.xy == vec2(0.0)) {
		// Perspective interpolation on crossed plant quads can shift a constant
		// family tag by a few ULPs. Decode it like the other emissive families.
		if (getFamilyMatch(materialEffects.z, EMISSIVE_FAMILY_WARM) == 0.0) return vec4(0.0);
		float fungusId = getDecodedMaterialId(materialId);
		if (fungusId != MATERIAL_NETHER_FUNGUS && fungusId != MATERIAL_POTTED_NETHER_FUNGUS)
			return vec4(0.0);
		// Only the orange flecks emit, including on the potted plant mesh.
		float flecks = smoothstep(0.72, 0.89, sourceColor.r)
			* smoothstep(0.10, 0.18, sourceColor.g - sourceColor.b);
		float support = flecks * step(0.1, sourceAlpha) * FUNGUS_GLOW_STRENGTH;
		return vec4(0.0, 0.22 * support, support, 1.06);
	}
	float blockId = getDecodedMaterialId(materialId);
	float core = 0.0;
	float radianceFloor = 0.0;
	if (blockId == MATERIAL_EMISSIVE_FULL_WARM) {
		core = 1.0;
		radianceFloor = 1.10;
	} else if (blockId == MATERIAL_EMISSIVE_FULL_COOL
		|| blockId == MATERIAL_EMISSIVE_FULL_GREEN) {
		core = 1.0;
		radianceFloor = 1.05;
	} else if (blockId == MATERIAL_CAMPFIRE_WARM) {
		core = getWarmCampfireCore(sourceColor);
		radianceFloor = 1.40;
	} else if (blockId == MATERIAL_CAMPFIRE_COOL) {
		core = max(smoothstep(0.08, 0.15,
			min(sourceColor.g, sourceColor.b) - sourceColor.r),
			smoothstep(2.60, 2.90, dot(sourceColor, sourceColor)));
		radianceFloor = 1.30;
	} else if (blockId == MATERIAL_HOT_WINDOW) {
		core = getWarmWindowCore(sourceColor);
		radianceFloor = 1.25;
	} else if (blockId == MATERIAL_LAVA_CAULDRON || blockId == MATERIAL_MAGMA) {
		core = getWarmWindowCore(sourceColor);
		radianceFloor = blockId == MATERIAL_MAGMA ? 1.10 : 1.30;
	} else if (blockId == MATERIAL_JACK_O_LANTERN) {
		core = smoothstep(0.91, 0.97, sourceColor.r)
			* smoothstep(0.70, 0.75, sourceColor.g);
		radianceFloor = 1.20;
	} else if (blockId == MATERIAL_COPPER_BULB) {
		core = smoothstep(0.15, 0.19, sourceColor.g - sourceColor.b)
			* smoothstep(0.67, 0.77, sourceColor.r);
		core = max(core, smoothstep(0.72, 0.86, min(sourceColor.r, sourceColor.g)));
		radianceFloor = 1.15;
	} else if (blockId == MATERIAL_COPPER_BULB_DIM) {
		core = smoothstep(0.06, 0.135, sourceColor.r - sourceColor.g)
			* smoothstep(0.15, 0.19, sourceColor.g - sourceColor.b);
		radianceFloor = 1.02;
	} else if (blockId == MATERIAL_CREAKING_HEART_WARM) {
		core = smoothstep(0.10, 0.22,
			sourceColor.r - max(sourceColor.g, sourceColor.b))
			* smoothstep(0.35, 0.50, sourceColor.r);
		radianceFloor = 1.05;
	} else if (blockId == MATERIAL_REDSTONE_LAMP) {
		core = smoothstep(0.30, 0.54, sourceColor.r);
		radianceFloor = 1.15;
	} else if (blockId == MATERIAL_EMISSIVE_SCULK) {
		core = smoothstep(0.15, 0.25, min(sourceColor.g, sourceColor.b) - sourceColor.r)
			* smoothstep(0.33, 0.55, min(sourceColor.g, sourceColor.b));
		radianceFloor = 1.05;
	} else if (blockId == MATERIAL_EMISSIVE_AMETHYST
		|| blockId == MATERIAL_EMISSIVE_AMETHYST_SMALL) {
		// Cream-coloured tips are part of the luminous crystal too.
		core = 1.0;
		radianceFloor = blockId == MATERIAL_EMISSIVE_AMETHYST_SMALL ? 1.00 : 1.05;
	} else if (blockId == MATERIAL_ENDER_CHEST) {
		core = smoothstep(0.05, 0.11, sourceColor.g - max(sourceColor.r, sourceColor.b))
			* smoothstep(0.45, 0.60, sourceColor.g);
		radianceFloor = 1.02;
	} else if (blockId == MATERIAL_HOT_LAVA
		|| blockId == MATERIAL_HOT_WARM_STRONG
		|| blockId == MATERIAL_HOT_COOL_STRONG) {
		// Fire sprites no longer share a material with furnace/campfire casing.
		core = 1.0;
		radianceFloor = blockId == MATERIAL_HOT_COOL_STRONG ? 1.30 : 1.40;
	} else if (blockId == MATERIAL_HOT_WARM_SMALL) {
		// Lit candle/cake geometry contains wax and wick, not the flame sprite.
		// Their actual flame is a separately fullbright particle; candle colour
		// cannot distinguish orange wax from orange fire. Do not light the wax.
		return vec4(0.0);
	} else {
		vec2 originalEffects = getMaterialSurfaceEffects(sourceColor, sourceAlpha,
			materialEffects.x, materialEffects.y, materialEffects.z);
		// A light level on machinery/foliage is not an emissive texture mask.
		// Keep their existing effect metadata until explicit source support is
		// available; never make a vault cage, book or firefly bush self-lit.
		if (blockId == MATERIAL_EMISSIVE_LOW || blockId == MATERIAL_EMISSIVE_NEUTRAL
			|| blockId == MATERIAL_EMISSIVE_FOLIAGE_GREEN
			|| blockId == MATERIAL_HOT_RED_SMALL || blockId == MATERIAL_NETHER_PORTAL
			|| blockId == MATERIAL_END_PORTAL || blockId == MATERIAL_TORCH_WARM || blockId == MATERIAL_TORCH_COOL
			|| blockId == MATERIAL_TORCH_GREEN || blockId == MATERIAL_LANTERN_WARM
			|| blockId == MATERIAL_LANTERN_COOL || blockId == MATERIAL_LANTERN_GREEN)
			return vec4(originalEffects, 0.0, 0.0);
		core = materialEffects.y > 0.0
			? clamp(originalEffects.y / materialEffects.y, 0.0, 1.0) : 0.0;
		return vec4(originalEffects, core, 1.0 + 0.15 * materialEffects.y);
	}
	core *= step(0.1, sourceAlpha);
	float glow = getEmissiveSurfaceGlow(sourceColor);
	#ifdef THE_NETHER
		if (blockId == MATERIAL_HOT_LAVA && NETHER_LAVA_GLOW > 0.0) {
			float veins = smoothstep(0.50, 0.77, ysEmissiveLuma(sourceColor)) * NETHER_LAVA_GLOW;
			glow += 0.025 * veins;
			radianceFloor += 0.12 * veins;
		}
	#endif
	vec2 sourceEffects = vec2(materialEffects.x, materialEffects.y * glow);
	return vec4(clamp(sourceEffects * core, 0.0, 1.0), core, radianceFloor);
}

// Apply before surface fog and before glass is composited. This is a colour
// source floor, not additive illumination of neighbours. Preserve texture
// contrast/hue, HDR and stronger incident light; zero support is an identity.
vec3 getMaterialSourceRadiance(vec3 litColor, vec3 sourceColor, vec4 response) {
	return getSourceRadianceFloor(litColor, sourceColor, response.z, response.w);
}

vec3 getMaterialSourceRadiance(vec3 litColor, vec3 sourceColor, vec4 response, float materialId) {
	#if ENABLE_ORE_GLOW > 0
		if (isGemOreBlock(materialId)) return applyGemOreGlow(litColor, sourceColor, response.z);
	#endif
	return getMaterialSourceRadiance(litColor, sourceColor, response);
}

#endif
