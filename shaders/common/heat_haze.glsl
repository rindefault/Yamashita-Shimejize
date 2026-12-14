#ifndef YS_HEAT_HAZE_GLSL
#define YS_HEAT_HAZE_GLSL

// Project world-up at this ray, including perspective and camera roll. A
// fixed screen-Y plume would fall sideways when the camera tilts/rolls.
vec2 getHeatScreenUp(vec2 uv, vec2 resolution, vec3 viewUp, vec2 projectionScale) {
    vec2 projected = (projectionScale * viewUp.xy + (uv * 2.0 - 1.0) * viewUp.z)
                   * resolution;
    float magnitude2 = dot(projected, projected);
    return magnitude2 > 0.000001 ? projected * inversesqrt(magnitude2) : vec2(0.0, 1.0);
}

vec2 getHeatPlumeOffset(vec2 direction, vec2 screenUp) {
    vec2 right = vec2(screenUp.y, -screenUp.x);
    // Gather sources mostly BELOW the receiver: the apparent air volume rises
    // above fire. The narrow base retains a little lateral/below-source heat.
    return right * (direction.x * 0.65)
         + screenUp * ((direction.y - 0.65) * 1.35);
}

vec2 getHeatFlow(vec2 screenPosition, vec2 screenUp, float time) {
    vec2 right = vec2(screenUp.y, -screenUp.x);
    vec2 q = vec2(dot(screenPosition, right), dot(screenPosition, screenUp)) / 28.0;
    q.y -= time * 0.85;
    // Analytic curl of two smooth scalar waves, advected upward. Do not
    // normalise: low gradients should settle, not jump to a fixed radius.
    float a = 1.3 * q.x + 0.35 * sin(0.7 * q.y);
    float b = 1.8 * q.y;
    // Let the finer eddies rise faster than the broad curl. A shared phase
    // merely scrolls one frozen pattern; independent drift makes it evolve.
    float c = 2.4 * q.x - 1.2 * q.y + time * 0.42;
    float dx = 1.3 * cos(a) * sin(b) + 0.84 * cos(c);
    float dy = 0.245 * cos(0.7 * q.y) * cos(a) * sin(b)
             + 1.8 * sin(a) * cos(b) - 0.42 * cos(c);
    return (right * dy - screenUp * dx) * 0.35;
}

vec2 getHeatLensDisplacement(vec2 flow, float field, float strength) {
    // Heat controls the ray offset, not an opacity over an unchanged image.
    // Keep the physical offset continuous; composite2 converts its fraction
    // to ordered coverage of exact source pixels, without filtered RGB.
    float control = clamp(strength, 0.0, 1.5);
    // Vanilla fire/campfire texels carry modest heat, not a full-strength
    // mask. This gain moves real contours; strength still scales to zero.
    vec2 displacement = flow * (20.0 * sqrt(clamp(field, 0.0, 1.0)) * control);
    float maxDistance = 12.0 * control;
    float distance2 = dot(displacement, displacement);
    if (distance2 > maxDistance * maxDistance && distance2 > 0.0) {
        displacement *= maxDistance * inversesqrt(distance2);
    }
    return displacement;
}

float getHeatRefractionVisibility(float centerDepth, float centerDistance,
                                  float sampleDepth, float sampleDistance) {
    if (sampleDepth < 0.56) return 0.0;
    // Only the cleared depth is sky. .9999 also includes real distant leaves.
    if ((centerDepth >= 1.0) != (sampleDepth >= 1.0)) return 0.0;
    if (centerDepth >= 1.0) return 1.0;
    float tolerance = max(0.5, centerDistance * 0.035);
    // Reject nearer foreground as well as farther discontinuities. The old
    // one-sided test dragged foreground silhouettes into the heated air.
    return 1.0 - smoothstep(tolerance, tolerance * 2.0,
                           abs(sampleDistance - centerDistance));
}

#endif
