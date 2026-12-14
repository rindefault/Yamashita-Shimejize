#ifndef YS_REFLECTION_TRACE_GLSL
#define YS_REFLECTION_TRACE_GLSL

struct ReflectionTraceResult {
   vec2 uv;
   vec3 sourcePosition;
   float travel;
   bool hit;
};

bool getReflectionCoveredSource(
   vec2 uv, vec3 receiverPosition, vec3 receiverNormal, float receiverTolerance,
   out vec3 position
) {
   float sourceDepth;
   bool finiteSource;
   position = sampleReflectionScenePos(uv, sourceDepth, finiteSource);
   if (!finiteSource || dot(position - receiverPosition, receiverNormal) <= receiverTolerance)
      return false;
   // depthtex1 can contain the first-person hand. The same-frame opaque
   // capture explicitly excludes it, so depth alone cannot authorize a hit.
   return getReflectionSourceCoverage(uv) > 0.0;
}

ReflectionTraceResult getReflectionDepthTrace(
   vec3 origin, vec3 direction, float rayLimit,
   vec3 receiverPosition, vec3 receiverNormal, float receiverTolerance
) {
   ReflectionTraceResult result;
   result.uv = vec2(0.0);
   result.sourcePosition = vec3(0.0);
   result.travel = 0.0;
   result.hit = false;
   // Short view-space steps keep a nearby bank inside the first interval.
   // Empty/hand/below-plane pixels cannot use riverbed depth to jump over it.
   float minimumStep = min(0.25, rayLimit / float(MAX_RAYS));
   float travel = minimumStep;
   float previousTravel = 0.0;
   // From below water, the reflected bed may only become primary-visible
   // after a wide empty-sky interval. A quarter-step march cannot cover that
   // interval in this budget. Grow only unavailable-source progress there;
   // short clipped rays already fit the original budget and keep its steps.
   bool advanceUnavailable = isEyeInWater == 1
      && rayLimit > 0.25 * float(MAX_RAYS);
   float unavailableStep = 1.0;
   float inverseDepthRate = 1.0 / max(abs(direction.z), 0.05);
   float grazing = clamp((1.0 - abs(dot(direction, receiverNormal)) - 0.95) / 0.05, 0.0, 1.0);
   vec4 clipOrigin = gbufferProjection * vec4(origin, 1.0);
   vec4 clipDirection = gbufferProjection * vec4(direction, 0.0);

   // One adaptive view-space march, then one bounded binary refinement.
   // No source-axis extrapolation, depth-thickness alpha, hierarchy or retry.
   for (int rayIndex = 0; rayIndex < MAX_RAYS; rayIndex++) {
      float pointZ = origin.z + direction.z * travel;
      vec4 clipPoint = clipOrigin + clipDirection * travel;
      if (clipPoint.w <= 0.0) break;
      vec2 uv = (clipPoint.xy / clipPoint.w) * 0.5 + 0.5;
      if (!isReflectionUVInside(uv)) break;
      vec3 sourcePosition;
      bool covered = getReflectionCoveredSource(
         uv, receiverPosition, receiverNormal, receiverTolerance, sourcePosition);
      float depthGap = pointZ - sourcePosition.z;
      float crossingGap = depthGap;
      if (covered) {
         float distanceSlack = clamp(abs(sourcePosition.z) / max(2.0 * far, 0.01), 0.0, 1.0);
         float depthScale = 1.0 + 0.1 * max(distanceSlack, grazing);
         crossingGap = pointZ - sourcePosition.z * depthScale;
      }
      if (covered && crossingGap < 0.0) {
         float frontTravel = previousTravel;
         float backTravel = travel;
         result.uv = uv;
         result.sourcePosition = sourcePosition;
         result.travel = travel;
         result.hit = true;
         for (int refinement = 0; refinement < MAX_REFINEMENTS; refinement++) {
            float middleTravel = (frontTravel + backTravel) * 0.5;
            float middleZ = origin.z + direction.z * middleTravel;
            vec4 middleClip = clipOrigin + clipDirection * middleTravel;
            vec2 middleUV = (middleClip.xy / max(middleClip.w, 1e-6)) * 0.5 + 0.5;
            vec3 middleSource;
            bool middleCovered = getReflectionCoveredSource(
               middleUV, receiverPosition, receiverNormal, receiverTolerance, middleSource);
            if (middleCovered && middleZ <= middleSource.z) {
               backTravel = middleTravel;
               result.uv = middleUV;
               result.sourcePosition = middleSource;
               result.travel = middleTravel;
            } else {
               frontTravel = middleTravel;
            }
         }
         // The retained endpoint is a real covered source. A later midpoint
         // landing in cutout/hand/sky never erases that source or invents RGB.
         return result;
      }
      if (travel >= rayLimit) break;
      float stepLength = minimumStep;
      if (covered) {
         stepLength = max(REFLECTION_STEP_GAIN * abs(crossingGap) * inverseDepthRate, minimumStep);
         unavailableStep = 1.0;
      } else if (advanceUnavailable) {
         stepLength = unavailableStep;
         unavailableStep *= REFLECTION_STEP_GAIN;
      }
      previousTravel = travel;
      travel = min(travel + stepLength, rayLimit);
   }
   return result;
}

#endif
