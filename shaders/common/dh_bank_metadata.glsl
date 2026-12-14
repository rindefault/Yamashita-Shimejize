#ifndef YS_DH_BANK_METADATA_GLSL
#define YS_DH_BANK_METADATA_GLSL

// Shared packing for colortex15.a between DH terrain/generic producers and
// world0/deferred2. All values >= 1.0 survive RGBA16F exactly before deferred2
// unconditionally replaces colortex15.a with linear eye depth z for water SSR.
const float DH_BANK_META_BASE = 1.0;
const float DH_BANK_META_LEAF_BIT = 2.0;
const float DH_BANK_META_EMISSIVE_BIT = 4.0;
// DH generic objects (e.g. distant beacon pillars): skyLinear=1, isLeaf=0, isEmissive=1.
const float DH_BANK_META_GENERIC_EMISSIVE = 6.0;

float encodeDhBankMeta(float skyLinear, bool isLeaf, bool isEmissive) {
    return DH_BANK_META_BASE
         + clamp(skyLinear, 0.0, 1.0)
         + (isLeaf ? DH_BANK_META_LEAF_BIT : 0.0)
         + (isEmissive ? DH_BANK_META_EMISSIVE_BIT : 0.0);
}

void decodeDhBankMeta(float encoded, out float skyLinear, out bool isLeaf, out bool isEmissive) {
    float v = max(encoded - DH_BANK_META_BASE, 0.0);
    isEmissive = v >= 3.5;
    if (isEmissive) v -= DH_BANK_META_EMISSIVE_BIT;
    isLeaf = v >= 1.5;
    if (isLeaf) v -= DH_BANK_META_LEAF_BIT;
    skyLinear = clamp(v, 0.0, 1.0);
}

#endif
