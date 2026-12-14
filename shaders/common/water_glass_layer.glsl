#ifndef YS_WATER_GLASS_LAYER_GLSL
#define YS_WATER_GLASS_LAYER_GLSL

// Native back-to-front translucency, without sampling an active attachment:
// colortex8 = premultiplied foreground colour P (standard alpha blending).
// colortex9.rgb = (positive water view depth -Z, packed normal/fog, 1) * T.
// An opaque ordinary-glass texel instead retains (-viewDepth, 0, -1) * T.
// Its negative sign distinguishes a blocking frame from reflective water;
// nearer panes preserve the endpoint ratio without changing native scene RGB.
// Its blend is ONE, ONE_MINUS_SRC_ALPHA. Water resets both records; glass
// accumulates P and attenuates all three payload components by the same T.
// Neither target is flipped or used as temporal history.
vec2 waterLayerSignNotZero(vec2 value) {
    return step(vec2(0.0), value) * 2.0 - 1.0;
}

float packWaterLayerNormalFog(vec3 worldNormal, float fogAmount) {
    vec3 n = normalize(worldNormal);
    n /= max(abs(n.x) + abs(n.y) + abs(n.z), 0.0001);
    vec2 oct = n.xy;
    if (n.z < 0.0) oct = (1.0 - abs(oct.yx)) * waterLayerSignNotZero(oct);
    vec2 code = floor(clamp(oct, -1.0, 1.0) * 63.0 + 63.5);
    // Put the less sensitive fog in the LOW byte, with guard codes either
    // side. Roundoff in (packed*T)/T must never carry into a normal component.
    // Packing normal in the low bits can flip an axis after several panes.
    float fogCode = 64.0 + floor(clamp(fogAmount, 0.0, 1.0) * 127.0 + 0.5);
    return fogCode + code.x * 256.0 + code.y * 32768.0;
}

void unpackWaterLayerNormalFog(float packedValue, out vec3 worldNormal, out float fogAmount) {
    float packedCode = floor(packedValue + 0.5);
    float normalCode = floor(packedCode / 256.0);
    vec2 code = vec2(mod(normalCode, 128.0), floor(normalCode / 128.0));
    vec2 oct = clamp((code - 63.0) / 63.0, -1.0, 1.0);
    vec3 n = vec3(oct, 1.0 - abs(oct.x) - abs(oct.y));
    n.xy -= waterLayerSignNotZero(n.xy) * max(-n.z, 0.0);
    worldNormal = normalize(n);
    fogAmount = clamp((mod(packedCode, 256.0) - 64.0) / 127.0, 0.0, 1.0);
}

void encodeWaterGlassLayer(vec4 scene, float waterMask, float portalMask,
                          vec3 worldNormal, float linearViewDepth, float fogAmount,
                          out vec4 foreground, out vec4 payload) {
    float alpha = clamp(scene.a, 0.0, 1.0);
    foreground = vec4(scene.rgb, alpha);
    payload = vec4(0.0, 0.0, 0.0, alpha);
    if (waterMask > 0.5) {
        foreground = vec4(0.0, 0.0, 0.0, 1.0);
        payload = vec4(max(linearViewDepth, 0.0),
                       packWaterLayerNormalFog(worldNormal, fogAmount), 1.0, 1.0);
    } else if (portalMask > 0.5) {
        foreground = vec4(0.0, 0.0, 0.0, 1.0);
        payload = vec4(0.0, 0.0, 0.0, 1.0);
    } else if (alpha >= 1.0) {
        // Exactly opaque only: partial glass keeps its original transmission.
        // Both signed components cross every nearer pane with the same blend.
        payload = vec4(-max(linearViewDepth, 0.0), 0.0, -1.0, 1.0);
    }
}

#endif
