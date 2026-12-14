#ifndef YS_ORE_GLOW_GLSL
#define YS_ORE_GLOW_GLSL

// Read the existing raw atlas texel, never the lit/biome-tinted surface. These
// vanilla gem hues exclude neutral stone and the slightly blue deepslate base.
// Other resource-pack palettes may need authored masks; RGB cannot infer them.
float getGemOreCore(float materialId, vec3 sourceColor) {
	float blockId = getDecodedMaterialId(materialId);
	// A pale highlight can have low chroma. A similarly coloured midtone
	// often comes from a distant mip that averaged the vein with its casing.
	float peak = max(sourceColor.r, max(sourceColor.g, sourceColor.b));
	float fullContrast = clamp(1.10 - peak, 0.12, 0.36);
	if (blockId == MATERIAL_ORE_DIAMOND)
		return smoothstep(0.04, fullContrast, min(sourceColor.g, sourceColor.b) - sourceColor.r);
	// Vanilla's pale mint highlight carries almost as much blue as green.
	// Require both green contrasts, allowing the blue-rich facet to stay lit.
	if (blockId == MATERIAL_ORE_EMERALD)
		return smoothstep(0.04, fullContrast, min(sourceColor.g - sourceColor.r,
			2.0 * (sourceColor.g - sourceColor.b)));
	if (blockId == MATERIAL_ORE_LAPIS)
		return smoothstep(0.04, fullContrast, sourceColor.b - max(sourceColor.r, sourceColor.g));
	return 0.0;
}

vec4 getGemOreSurfaceResponse(float materialId, vec3 sourceColor, float sourceAlpha) {
	float core = getGemOreCore(materialId, sourceColor) * step(0.1, sourceAlpha);
	return vec4(0.0, 0.0, core, 0.0);
}

// A dark mineral edge emits less than a bright facet. Squaring the atlas
// channels also retains the gem colour in shadows. Each channel has its own
// floor so red torchlight cannot suppress the blue light of a lapis vein.
vec3 applyGemOreGlow(vec3 litColor, vec3 sourceColor, float core) {
	if (core <= 0.0 || ORE_GLOW_STRENGTH <= 0.0) return litColor;
	vec3 veinEmission = sourceColor * sourceColor * (core * ORE_GLOW_STRENGTH);
	return max(litColor, veinEmission);
}

#endif
