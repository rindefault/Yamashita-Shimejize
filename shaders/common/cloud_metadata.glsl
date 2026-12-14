#ifndef YS_CLOUD_METADATA_GLSL
#define YS_CLOUD_METADATA_GLSL

// Native colortex3 uses ONE ONE_MINUS_SRC_ALPHA ZERO ONE: G follows the
// same source-over composition as cloud RGB; A retains the original cloud
// coverage for distant sky visibility. RA is not a camera packet until C2.
#ifdef YS_PER_BUFFER_BLEND
vec4 encodeTranslucentCloudMetadata(float materialAlpha, float frontCloudCoverage) {
    float alpha = clamp(materialAlpha, 0.0, 1.0);
    return vec4(alpha, alpha * clamp(frontCloudCoverage, 0.0, 1.0), 0.0, alpha);
}
#else
vec4 encodeTranslucentCloudMetadata(float materialAlpha, float frontCloudCoverage) {
    float alpha = clamp(materialAlpha, 0.0, 1.0);
    return vec4(alpha, alpha * clamp(frontCloudCoverage, 0.0, 1.0), 0.0, 0.0);
}
#endif

#ifdef YS_END_BLOOM_FOREGROUND
// End has no cloud pass. This draw's indexed blend is ONE, ONE_MINUS_SRC_ALPHA:
// zero alpha keeps a previous boundary set even under multiple dense panes.
vec4 encodeEndBloomBoundary(float waterMask, float portalMask) {
    return vec4(0.0, 0.0, float(waterMask > 0.5 || portalMask > 0.5), 0.0);
}
#endif

#endif
