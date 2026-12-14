#define gbuffers_beaconbeam_legacy

varying vec2 texUV;
varying vec4 color;
uniform mat4 gbufferModelViewInverse;
varying vec3 beamPlayerPos;

void main() {
   gl_Position = ftransform();

   texUV = (gl_TextureMatrix[0] * gl_MultiTexCoord0).st;
   color = gl_Color;
   beamPlayerPos = (gbufferModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
}
