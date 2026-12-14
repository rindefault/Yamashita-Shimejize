#ifndef YS_CLOUD_FOG_GLSL
#define YS_CLOUD_FOG_GLSL

// Reveal the background only in dense atmospheric fog. Clear/near geometry
// retains exact depth occlusion. The reveal ramp joins smoothly at both ends:
// no distance plane or extra dither mask appears as a hill fades into the fog.
float getCloudFogReveal(float fogAmount) {
    float amount = clamp(fogAmount, 0.0, 1.0);
    return amount * smoothstep(0.55, 0.98, amount);
}

// The trace already groups clouds by receiver depth. The rear group replaces
// the fog contribution while the surviving terrain remains visible. Foreground
// clouds occlude both. Rain scales the combined effect once.
vec4 compositeCloudsWithFog(vec3 sceneColor, vec4 visibleClouds, vec4 fogClouds,
                            float fogWeight, vec3 fogTarget, float weatherAlpha) {
    float fogAlpha = fogClouds.a * fogWeight;
    vec3 fogBackground = sceneColor + (fogClouds.rgb - fogTarget) * fogAlpha;
    vec3 composed = mix(fogBackground, visibleClouds.rgb, visibleClouds.a);
    float coverage = visibleClouds.a + fogAlpha * (1.0 - visibleClouds.a);
    return vec4(mix(sceneColor, composed, weatherAlpha), coverage * weatherAlpha);
}

#endif
