#ifndef MATERIAL_IDS_GLSL
#define MATERIAL_IDS_GLSL

// Material IDs shared by vanilla terrain, legacy gbuffers, and Voxy LODs.
// Keep heat (distortion) separate from emission (bloom): a glowing block is
// not automatically a hot block.
const float MATERIAL_WATER = 10008.0;
const float MATERIAL_HOT_LAVA = 10068.0;
const float MATERIAL_HOT_WARM_SMALL = 10089.0;
const float MATERIAL_HOT_WARM_STRONG = 10090.0;
// Iris virtual flame geometry is an exact entity marker, never a hue guess.
const int ENTITY_FLAME = 11003;
const int ENTITY_EXPERIENCE_ORB = 11004;
const float MATERIAL_EMISSIVE_WARM = 10091.0;
const float MATERIAL_NETHER_PORTAL = 10092.0;
const float MATERIAL_END_PORTAL = 60025.0;
const float MATERIAL_HOT_COOL_STRONG = 10111.0;
const float MATERIAL_HOT_RED_SMALL = 10112.0;
const float MATERIAL_EMISSIVE_COOL = 10113.0;
const float MATERIAL_EMISSIVE_GREEN = 10114.0;
const float MATERIAL_EMISSIVE_RED = 10115.0;
const float MATERIAL_EMISSIVE_PURPLE = 10116.0;
const float MATERIAL_EMISSIVE_NEUTRAL = 10117.0;
const float MATERIAL_EMISSIVE_LOW = 10118.0;
const float MATERIAL_EMISSIVE_FOLIAGE_GREEN = 10119.0;
const float MATERIAL_EMISSIVE_FOLIAGE_WARM = 10120.0;
const float MATERIAL_EMISSIVE_FOLIAGE_LOW = 10121.0;
const float MATERIAL_NETHER_FUNGUS = 10180.0;
const float MATERIAL_POTTED_NETHER_FUNGUS = 10181.0;
const float MATERIAL_EMISSIVE_COOL_LOW = 10123.0;
// Torch sprites need to distinguish their wooden shaft from their fire. Keep
// lantern/candle classes separate; their coloured casing is not torch wood.
const float MATERIAL_TORCH_WARM = 10124.0;
const float MATERIAL_TORCH_COOL = 10125.0;
const float MATERIAL_TORCH_GREEN = 10126.0;
// Lantern inserts emit independently of illumination; their frames do not.
const float MATERIAL_LANTERN_WARM = 10127.0;
const float MATERIAL_LANTERN_COOL = 10128.0;
const float MATERIAL_LANTERN_GREEN = 10129.0;
// Source-radiance classes distinguish luminous solids from mixed casing.
const float MATERIAL_EMISSIVE_FULL_WARM = 10130.0;
const float MATERIAL_EMISSIVE_FULL_COOL = 10131.0;
const float MATERIAL_EMISSIVE_FULL_GREEN = 10132.0;
const float MATERIAL_CAMPFIRE_WARM = 10133.0;
const float MATERIAL_CAMPFIRE_COOL = 10134.0;
const float MATERIAL_HOT_WINDOW = 10135.0;
const float MATERIAL_LAVA_CAULDRON = 10136.0;
const float MATERIAL_MAGMA = 10137.0;
const float MATERIAL_JACK_O_LANTERN = 10138.0;
const float MATERIAL_COPPER_BULB = 10139.0;
const float MATERIAL_COPPER_BULB_DIM = 10140.0;
const float MATERIAL_CREAKING_HEART_WARM = 10141.0;
const float MATERIAL_REDSTONE_LAMP = 10142.0;
const float MATERIAL_EMISSIVE_SCULK = 10143.0;
const float MATERIAL_EMISSIVE_AMETHYST = 10144.0;
const float MATERIAL_ENDER_CHEST = 10145.0;
const float MATERIAL_EMISSIVE_AMETHYST_SMALL = 10146.0;
// Gem ore pixels may be self-lit, but are not heat/bloom/spill emitters.
const float MATERIAL_ORE_METAL = 10014.0;
const float MATERIAL_ORE_DIAMOND = 10147.0;
const float MATERIAL_ORE_EMERALD = 10148.0;
const float MATERIAL_ORE_LAPIS = 10149.0;
const float MATERIAL_ORE_NETHER = 10150.0;
const float MATERIAL_ORE_REDSTONE_UNLIT = 10151.0;
const float MATERIAL_ORE_REDSTONE_LIT = 10152.0;
// Broad surface classes for vanilla-resource-pack specular response. These are
// intentionally independent of emissive classes so a light source never turns
// into polished plastic just because it is bright.
const float MATERIAL_SURFACE_METAL = 10200.0;
const float MATERIAL_SURFACE_POLISHED = 10201.0;
const float MATERIAL_SURFACE_GLAZED = 10202.0;
const float MATERIAL_SURFACE_ICE = 10203.0;
const float MATERIAL_SURFACE_GRASS_BLOCK = 10204.0;
const float MATERIAL_SURFACE_SAND = 10205.0;
const float MATERIAL_SURFACE_RED_SAND = 10206.0;
const float MATERIAL_SURFACE_SANDSTONE = 10207.0;
const float MATERIAL_SURFACE_ROUGH_STONE = 10208.0;
const float MATERIAL_SURFACE_EARTH = 10209.0;
const float MATERIAL_SURFACE_WOOD = 10210.0;
const float MATERIAL_SURFACE_BARK = 10211.0;
// Snow eligibility is independent of the camera's precipitation/biome state.
const float MATERIAL_SURFACE_SNOW = 10212.0;
const float MATERIAL_SURFACE_SNOWY_GRASS_BLOCK = 10213.0;
const float MATERIAL_SURFACE_CRYSTAL = 10214.0;
const float MATERIAL_SURFACE_RAW_METAL = 10215.0;
const float MATERIAL_SURFACE_OXIDIZED_COPPER = 10216.0;

const float EMISSIVE_FAMILY_WARM = 1.0;
const float EMISSIVE_FAMILY_COOL = 2.0;
const float EMISSIVE_FAMILY_GREEN = 3.0;
const float EMISSIVE_FAMILY_RED = 4.0;
const float EMISSIVE_FAMILY_PURPLE = 5.0;
const float EMISSIVE_FAMILY_NEUTRAL = 6.0;

float getDecodedMaterialId(float encodedMaterialId) {
	// A material is discrete metadata, not a continuously interpolated value.
	// GLSL 1.20 carries it through a float varying; perspective interpolation
	// may return 10059 +/- an ULP even when every vertex contains 10059.
	// Decode the integer payload before ANY exact material comparison. This
	// does not quantize light, colour, alpha coverage or surface coordinates.
	return floor(encodedMaterialId + 0.5);
}

// Only the entity fragment route calls this selector. Preserve other materials.
float getEntityEmissiveMaterialId(float materialId, int entityId) {
	return entityId == ENTITY_FLAME ? MATERIAL_HOT_WARM_STRONG : materialId;
}

bool isGemOreBlock(float blockId) {
	blockId = getDecodedMaterialId(blockId);
	return blockId == MATERIAL_ORE_DIAMOND || blockId == MATERIAL_ORE_EMERALD
		|| blockId == MATERIAL_ORE_LAPIS;
}

bool isAnyOreBlock(float blockId) {
	blockId = getDecodedMaterialId(blockId);
	return blockId == MATERIAL_ORE_METAL || isGemOreBlock(blockId)
		|| blockId == MATERIAL_ORE_NETHER
		|| blockId == MATERIAL_ORE_REDSTONE_UNLIT
		|| blockId == MATERIAL_ORE_REDSTONE_LIT;
}

bool isFoliageWindBlock(float blockId) {
	blockId = getDecodedMaterialId(blockId);
	return blockId == 10059.0 || blockId == 10060.0 || blockId == 10061.0
		|| blockId == 10032.0 || blockId == MATERIAL_EMISSIVE_FOLIAGE_GREEN
		|| blockId == MATERIAL_EMISSIVE_FOLIAGE_WARM
		|| blockId == MATERIAL_EMISSIVE_FOLIAGE_LOW || blockId == MATERIAL_NETHER_FUNGUS;
}

bool isWaterBlock(float blockId) {
	blockId = getDecodedMaterialId(blockId);
	return blockId == MATERIAL_WATER;
}

bool isNetherPortalBlock(float blockId) {
	blockId = getDecodedMaterialId(blockId);
	return blockId == MATERIAL_NETHER_PORTAL;
}

// x = heat-haze strength, y = bloom/emission strength, z = color family.
vec3 getMaterialEffectData(float blockId) {
	blockId = getDecodedMaterialId(blockId);
	if (blockId == MATERIAL_HOT_LAVA)
		return vec3(1.0, 0.90, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_HOT_WARM_SMALL || blockId == MATERIAL_TORCH_WARM || blockId == MATERIAL_LANTERN_WARM)
		return vec3(0.34, 0.68, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_HOT_WARM_STRONG || blockId == MATERIAL_CAMPFIRE_WARM
		|| blockId == MATERIAL_LAVA_CAULDRON)
		return vec3(0.90, 0.82, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_HOT_WINDOW)
		return vec3(0.55, 0.78, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_MAGMA)
		return vec3(0.65, 0.65, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_EMISSIVE_WARM || blockId == MATERIAL_EMISSIVE_FULL_WARM
		|| blockId == MATERIAL_COPPER_BULB || blockId == MATERIAL_JACK_O_LANTERN)
		return vec3(0.0, 0.72, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_COPPER_BULB_DIM)
		return vec3(0.0, 0.40, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_CREAKING_HEART_WARM)
		return vec3(0.0, 0.35, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_REDSTONE_LAMP)
		return vec3(0.0, 0.80, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_EMISSIVE_SCULK)
		return vec3(0.0, 0.65, EMISSIVE_FAMILY_COOL);
	if (blockId == MATERIAL_EMISSIVE_AMETHYST)
		return vec3(0.0, 0.55, EMISSIVE_FAMILY_PURPLE);
	if (blockId == MATERIAL_EMISSIVE_AMETHYST_SMALL)
		return vec3(0.0, 0.25, EMISSIVE_FAMILY_PURPLE);
	if (blockId == MATERIAL_ENDER_CHEST)
		return vec3(0.0, 0.35, EMISSIVE_FAMILY_COOL);
	if (blockId == MATERIAL_TORCH_COOL || blockId == MATERIAL_LANTERN_COOL)
		return vec3(0.34, 0.68, EMISSIVE_FAMILY_COOL);
	if (blockId == MATERIAL_HOT_COOL_STRONG || blockId == MATERIAL_CAMPFIRE_COOL)
		return vec3(0.90, 0.82, EMISSIVE_FAMILY_COOL);
	if (blockId == MATERIAL_HOT_RED_SMALL)
		return vec3(0.30, 0.64, EMISSIVE_FAMILY_RED);
	if (blockId == MATERIAL_TORCH_GREEN || blockId == MATERIAL_LANTERN_GREEN)
		return vec3(0.34, 0.68, EMISSIVE_FAMILY_GREEN);
	if (blockId == MATERIAL_EMISSIVE_COOL || blockId == MATERIAL_EMISSIVE_FULL_COOL)
		return vec3(0.0, 1.0, EMISSIVE_FAMILY_COOL);
	if (blockId == MATERIAL_EMISSIVE_GREEN || blockId == MATERIAL_EMISSIVE_FULL_GREEN)
		return vec3(0.0, 1.0, EMISSIVE_FAMILY_GREEN);
	if (blockId == MATERIAL_EMISSIVE_FOLIAGE_GREEN)
		return vec3(0.0, 0.60, EMISSIVE_FAMILY_GREEN);
	if (blockId == MATERIAL_EMISSIVE_RED || blockId == MATERIAL_ORE_REDSTONE_LIT)
		return vec3(0.0, 1.0, EMISSIVE_FAMILY_RED);
	if (blockId == MATERIAL_EMISSIVE_PURPLE || blockId == MATERIAL_NETHER_PORTAL || blockId == MATERIAL_END_PORTAL)
		return vec3(0.0, 1.0, EMISSIVE_FAMILY_PURPLE);
	if (blockId == MATERIAL_EMISSIVE_NEUTRAL)
		return vec3(0.0, 1.0, EMISSIVE_FAMILY_NEUTRAL);
	if (blockId == MATERIAL_EMISSIVE_LOW)
		return vec3(0.0, 0.45, EMISSIVE_FAMILY_NEUTRAL);
	if (blockId == MATERIAL_EMISSIVE_COOL_LOW)
		return vec3(0.0, 0.40, EMISSIVE_FAMILY_COOL);
	if (blockId == MATERIAL_EMISSIVE_FOLIAGE_WARM)
		return vec3(0.0, 0.85, EMISSIVE_FAMILY_WARM);
	if (blockId == MATERIAL_EMISSIVE_FOLIAGE_LOW)
		return vec3(0.0, 0.35, EMISSIVE_FAMILY_WARM);
	// A texture-defined source. Keep the block-wide glow at zero so the
	// pot and unlit parts retain their original specular and relief response.
	if (blockId == MATERIAL_NETHER_FUNGUS || blockId == MATERIAL_POTTED_NETHER_FUNGUS)
		return vec3(0.0, 0.0, EMISSIVE_FAMILY_WARM);
	return vec3(0.0);
}

#endif
