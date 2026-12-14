#ifndef YASHIJI_ATMOSPHERE_TIME_GLSL
#define YASHIJI_ATMOSPHERE_TIME_GLSL

// Use the same eased celestial angle as Minecraft and the vertex sun vector.
// Raw sin(worldTime / 24000) puts the atmosphere's horizon about 750 ticks
// away from the rendered sun, changing cloud lighting too early.
float getAtmosphereCelestialAngle(float cycleAngle) {
  float cycle = fract(cycleAngle - 0.25);
  return (cycle + (0.5 - 0.5 * cos(cycle * 3.14159265359) - cycle) / 3.0)
       * 6.28318530718;
}

vec3 getAtmosphereSunDirection(float cycleAngle) {
  float celestialAngle = getAtmosphereCelestialAngle(cycleAngle);
  float rotation = sunPathRotation * 0.01745329252;
  return vec3(-sin(celestialAngle), cos(celestialAngle) * cos(rotation),
              -cos(celestialAngle) * sin(rotation));
}

float getAtmosphereSolarHeight(float cycleAngle) {
  return getAtmosphereSunDirection(cycleAngle).y;
}

// Ordered, overlapping transitions form a partition of unity. Lighting never
// changes at an arbitrary tick boundary or passes through a missing phase.
void getAtmospherePhaseWeights(
  float cycleAngle,
  out float solarHeight,
  out float dawnWeight,
  out float dayWeight,
  out float duskWeight,
  out float nightWeight
) {
  const float YS_TAU = 6.28318530718;
  float phase = cycleAngle * YS_TAU;
  solarHeight = getAtmosphereSolarHeight(cycleAngle);

  // Day fades in slowly enough that dawn colour remains present after the sun
  // clears the horizon. Night finishes before the day ramp begins, leaving a
  // continuous twilight interval rather than an overlapping grey interval.
  dayWeight = smoothstep(0.04, 0.52, solarHeight);
  nightWeight = 1.0 - smoothstep(-0.34, -0.06, solarHeight);
  float twilightWeight = max(1.0 - dayWeight - nightWeight, 0.0);

  // cos(phase) is positive on the rising half of the cycle and negative on
  // the setting half. A soft split avoids a discontinuity at noon/midnight.
  float dawnSide = smoothstep(-0.18, 0.18, cos(phase));
  dawnWeight = twilightWeight * dawnSide;
  duskWeight = twilightWeight * (1.0 - dawnSide);

  float weightSum = max(dawnWeight + dayWeight + duskWeight + nightWeight, 1e-5);
  dawnWeight /= weightSum;
  dayWeight /= weightSum;
  duskWeight /= weightSum;
  nightWeight /= weightSum;
}

#endif
