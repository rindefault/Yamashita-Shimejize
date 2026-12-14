#ifndef YS_MATH_GLSL
#define YS_MATH_GLSL

float luma(vec3 color) {
	return dot(vec3(0.299, 0.587, 0.114), color);
}

float luma(vec4 color) {
  return dot(color.rgb, vec3(0.299, 0.587, 0.114));
}

float rescale(float x, float a, float b) {
	return clamp((x - a) / (b - a), 0.0, 1.0);
}

vec3 rescale(vec3 x, vec3 a, vec3 b) {
	return clamp((x - a) / (b - a), vec3(0.0), vec3(1.0));
}

vec3 perspectiveDivide(vec4 pos) {
	return pos.xyz / pos.w;
}

vec3 safeNormalize(vec3 v, vec3 fallback) {
	float len2 = dot(v, v);
	return len2 > 1e-20 ? v * inversesqrt(len2) : fallback;
}

float pow2(float x) {
	return x*x;
}

vec2 pow2(vec2 x) {
    return x * x;
}
vec3 pow2(vec3 x) {
    return x * x;
}
vec4 pow2(vec4 x) {
    return x * x;
}
int min1(int x) {
    // GLSL 1.20 has no integer min/max overloads (strict OptiFine/AMD).
    return x < 1 ? x : 1;
}
float min1(float x) {
    return min(x, 1.0);
}

float approxPowOnePointFive(float x) { // Faster pow(x, 1.5) approximation (that isn't accurate at all) if x is between 0 and 1
    return x - x * pow2(1.0 - x); // Thanks to SixthSurge
}
vec2 approxPowOnePointFive(vec2 x) {
    return x - x * pow2(1.0 - x);
}
vec3 approxPowOnePointFive(vec3 x) {
    return x - x * pow2(1.0 - x);
}
vec4 approxPowOnePointFive(vec4 x) {
    return x - x * pow2(1.0 - x);
}

//Dithering from Jodie
float bayer2(vec2 a) {
	a = floor(a);
	return fract(a.x * 0.5 + a.y * a.y * 0.75);
}

float bayer4(vec2 a) {
	return bayer2(a * 0.5) * 0.25 + bayer2(a);
}

#endif
