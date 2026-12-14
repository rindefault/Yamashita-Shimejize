#ifndef YS_DOF_RECTANGLE_GLSL
#define YS_DOF_RECTANGLE_GLSL

// Medium's symmetric eight taps map to four distinct source texels when
// each snapped axis has two coordinates. These are the ORIGINAL samples,
// not a bilinear approximation or a lower-resolution depth/color input.
// Group RGB kernel multiplicities; keep normalization in its original order
// so a rounded sum cannot flip the existing weightSum <= 0.10 early return.
void accumulateRectangleDofWeight(inout float weightSum, float alpha, float kernelWeight) {
    float tapWeight = kernelWeight * alpha;
    weightSum += tapWeight;
}

void accumulateRectangleWorldDof(inout vec3 blur, inout float weightSum,
    vec2 uv, CameraSceneSample centerScene, float linearDepth,
    float depthTolerance, float skyWeight, vec2 zeroUV, vec2 positiveUV, vec2 alternateUV) {
    float cardinal = getDofTapWeight(0);
    float diagonal = getDofTapWeight(4);
    vec4 zeroTap = sampleDofTap(zeroUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
    blur += zeroTap.rgb * ((2.0 * cardinal + diagonal) * zeroTap.a);
    vec4 horizontalTap = sampleDofTap(vec2(alternateUV.x, zeroUV.y), uv, centerScene,
                                    linearDepth, depthTolerance, skyWeight);
    blur += horizontalTap.rgb * ((cardinal + diagonal) * horizontalTap.a);
    vec4 verticalTap = sampleDofTap(vec2(zeroUV.x, alternateUV.y), uv, centerScene,
                                  linearDepth, depthTolerance, skyWeight);
    blur += verticalTap.rgb * ((cardinal + diagonal) * verticalTap.a);
    vec4 diagonalTap = sampleDofTap(alternateUV, uv, centerScene, linearDepth, depthTolerance, skyWeight);
    blur += diagonalTap.rgb * (diagonal * diagonalTap.a);

    bool positiveXIsZero = positiveUV.x == zeroUV.x;
    bool positiveYIsZero = positiveUV.y == zeroUV.y;
    float positiveX = positiveXIsZero ? zeroTap.a : horizontalTap.a;
    float negativeX = positiveXIsZero ? horizontalTap.a : zeroTap.a;
    float positiveY = positiveYIsZero ? zeroTap.a : verticalTap.a;
    float negativeY = positiveYIsZero ? verticalTap.a : zeroTap.a;
    float positiveXY = positiveXIsZero
        ? (positiveYIsZero ? zeroTap.a : verticalTap.a)
        : (positiveYIsZero ? horizontalTap.a : diagonalTap.a);
    float negativeXPositiveY = positiveXIsZero
        ? (positiveYIsZero ? horizontalTap.a : diagonalTap.a)
        : (positiveYIsZero ? zeroTap.a : verticalTap.a);
    float positiveXNegativeY = positiveXIsZero
        ? (positiveYIsZero ? verticalTap.a : zeroTap.a)
        : (positiveYIsZero ? diagonalTap.a : horizontalTap.a);
    float negativeXY = positiveXIsZero
        ? (positiveYIsZero ? diagonalTap.a : horizontalTap.a)
        : (positiveYIsZero ? verticalTap.a : zeroTap.a);
    accumulateRectangleDofWeight(weightSum, positiveX, cardinal);
    accumulateRectangleDofWeight(weightSum, negativeX, cardinal);
    accumulateRectangleDofWeight(weightSum, positiveY, cardinal);
    accumulateRectangleDofWeight(weightSum, negativeY, cardinal);
    accumulateRectangleDofWeight(weightSum, positiveXY, diagonal);
    accumulateRectangleDofWeight(weightSum, negativeXPositiveY, diagonal);
    accumulateRectangleDofWeight(weightSum, positiveXNegativeY, diagonal);
    accumulateRectangleDofWeight(weightSum, negativeXY, diagonal);
}

#endif
