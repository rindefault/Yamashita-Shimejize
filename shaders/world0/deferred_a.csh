#version 430
#define YS_GLSL_MODERN
#define YS_REFLECTION_CAPTURE_WORLD0
#include "/shader.h"
#include "/common/reflection_capture_route.glsl"
#include "/common/emissive_occupancy_route.glsl"
#ifdef YS_EMISSIVE_OCCUPANCY_ACTIVE
#include "/common/emissive_activity.glsl"
#include "/program/emissive_occupancy.csh"
#else
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
void main() {}
#endif
