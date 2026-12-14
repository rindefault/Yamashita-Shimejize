#include "/common/block_lighting.glsl"

float getTorchStrength(float torchLight) {
   return getBlockLightStrength(torchLight);
}
