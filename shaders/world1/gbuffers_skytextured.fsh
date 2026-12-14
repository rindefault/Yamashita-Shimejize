#version 120

#define THE_END

#include "/shader.h"

uniform sampler2D texture;
uniform float frameTimeCounter;
uniform int isEyeInWater;
uniform vec3 fogColor;
uniform float endBossFogFade;

#include "/common/blindness_fog.glsl"

varying vec2 texUV;
varying vec4 color;
varying vec3 worldPos;

const float STAR_BLOCK = 4.0;

vec4 getStarRadiance(float invDist, float sliceOffset, float phase) {
   return clamp(exp(fract(invDist + sliceOffset + phase) * -END_STARS_DRAG) / invDist,
                vec4(0.0), vec4(1.0));
}

// Columns hold the current and previous phase at the same reconstructed ray.
mat2x4 getStarPhases(vec3 pos, vec2 phases) {
   if (pos.x == 0.0 && pos.y == 0.0) return mat2x4(0.0);

   float theta = mod(atan(pos.y, pos.x), PI) - 0.5 * PI;
   float phi = acos(clamp(pos.z / length(pos), -1.0, 1.0)) - 0.5 * PI;
   float radiusSquared = theta * theta + phi * phi;
   if (radiusSquared == 0.0) return mat2x4(0.0);

   float slice = ceil(atan(theta, phi) * END_STARS_AMOUNT);
   float offset = cos(slice);
   // Negative radiance was already clamped to zero in both phases.
   if (offset <= 0.0) return mat2x4(0.0);
   float invDist = offset / radiusSquared;
   float sliceOffset = slice * offset;
   return mat2x4(getStarRadiance(invDist, sliceOffset, phases.x),
                 getStarRadiance(invDist, sliceOffset, phases.y));
}

mat2x4 sampleStarPhases(vec3 pos, vec3 posDx, vec3 posDy, vec2 samplePixel, vec2 phases) {
   vec2 delta = samplePixel - gl_FragCoord.xy;
   return getStarPhases(pos + posDx * delta.x + posDy * delta.y, phases);
}

mat2x4 getFilteredStarPhases(vec3 pos, vec3 posDx, vec3 posDy, vec2 cell, vec2 phases) {
   vec2 centerPixel = (cell + 0.5) * STAR_BLOCK;
   float sub = mix(0.85, 1.35, clamp(END_STARS_SPEED * 4.0, 0.0, 1.0));
   mat2x4 center = sampleStarPhases(pos, posDx, posDy, centerPixel, phases);
   mat2x4 avg = center * 0.40
              + sampleStarPhases(pos, posDx, posDy, centerPixel + vec2(-sub, -sub), phases) * 0.15
              + sampleStarPhases(pos, posDx, posDy, centerPixel + vec2( sub, -sub), phases) * 0.15
              + sampleStarPhases(pos, posDx, posDy, centerPixel + vec2(-sub,  sub), phases) * 0.15
              + sampleStarPhases(pos, posDx, posDy, centerPixel + vec2( sub,  sub), phases) * 0.15;
   return center + (avg - center) * 0.72;
}

mat2x4 mixStarPhases(mat2x4 a, mat2x4 b, float weight) {
   return mat2x4(mix(a[0], b[0], weight), mix(a[1], b[1], weight));
}

vec4 getMotionCompensatedMiniatureStars(vec3 pos) {
   float speed = clamp(END_STARS_SPEED * 6.0, 0.0, 1.0);
   float phase = frameTimeCounter * END_STARS_SPEED;
   vec2 phases = vec2(phase, phase - mix(0.0025, 0.0140, speed));
   vec2 cell = floor(gl_FragCoord.xy / STAR_BLOCK);
   vec2 blend = smoothstep(vec2(0.18), vec2(0.82), fract(gl_FragCoord.xy / STAR_BLOCK));
   vec3 posDx = dFdx(pos);
   vec3 posDy = dFdy(pos);

   mat2x4 stars00 = getFilteredStarPhases(pos, posDx, posDy, cell, phases);
   mat2x4 stars10 = getFilteredStarPhases(pos, posDx, posDy, cell + vec2(1.0, 0.0), phases);
   mat2x4 stars01 = getFilteredStarPhases(pos, posDx, posDy, cell + vec2(0.0, 1.0), phases);
   mat2x4 stars11 = getFilteredStarPhases(pos, posDx, posDy, cell + vec2(1.0), phases);
   mat2x4 stars = mixStarPhases(mixStarPhases(stars00, stars10, blend.x),
                                mixStarPhases(stars01, stars11, blend.x), blend.y);
   vec4 center = stars[0];
   vec4 tail = max(stars[1] - center, vec4(0.0));
   float centerMask = clamp(max(max(center.r, center.g), max(center.b, center.a)), 0.0, 1.0);
   float tailStrength = mix(0.18, 0.32, speed);
   return clamp(center + tail * tailStrength * (1.0 - centerMask), vec4(0.0), vec4(1.0));
}

void main() {
   /* DRAWBUFFERS:0 */
   if (isEyeInWater != 0) discard;
   vec3 skyVec = worldPos - vec3(0.0, END_STARS_FLOOR, 0.0);
   vec3 skyRay = skyVec * inversesqrt(max(dot(skyVec, skyVec), 1e-8));
   vec3 rayDx = dFdx(skyRay);
   vec3 rayDy = dFdy(skyRay);
   vec2 uvDx = dFdx(texUV);
   vec2 uvDy = dFdy(texUV);
   float rayRate2 = dot(rayDx, rayDx) + dot(rayDy, rayDy);
   float uvRate2 = dot(uvDx, uvDx) + dot(uvDy, uvDy);
   bool isEndSkyCube = uvRate2 >= 20.25 * rayRate2;
   float endSkyReveal = smoothstep(0.0, 1.0, 1.0 - clamp(endBossFogFade, 0.0, 1.0));
   if (!isEndSkyCube) {
      vec4 flash = texture2D(texture, texUV) * color;
      flash.rgb *= endSkyReveal * (1.0 - getBlindnessDarknessStrength());
      gl_FragData[0] = flash;
      return;
   }
   vec4 texSample = texture2D(texture, texUV);
   vec3 skyBase = vec3(0.055, 0.038, 0.085);
   vec3 nebula = texSample.rgb * vec3(0.24, 0.17, 0.32);
   vec4 albedo = vec4(skyBase + nebula, texSample.a);
   if (END_STARS_OPACITY > 0.0) {
      vec4 stars = getMotionCompensatedMiniatureStars(worldPos);
      albedo += stars * END_STARS_OPACITY;
   }
   albedo.rgb = mix(fogColor, albedo.rgb, endSkyReveal);
   albedo.rgb *= 1.0 - getBlindnessDarknessStrength();
   gl_FragData[0] = albedo;
}
