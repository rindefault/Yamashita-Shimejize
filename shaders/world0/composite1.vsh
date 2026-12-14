#version 120
#include "/shader.h"
#include "/common/volume_night.glsl"

uniform float timeAngle;
uniform int isEyeInWater;
varying vec2 texcoord;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
    // Every consumer returns before sampling this frame's unused volume.
    gl_Position = !isVolumeMediumActive(isEyeInWater) ? vec4(-2.0, -2.0, 0.0, 1.0)
        : (isSolarVolumeDark(timeAngle) ? vec4(-2.0, -2.0, 0.0, 1.0) : ftransform());
}
