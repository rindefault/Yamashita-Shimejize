#version 120

#ifdef IS_IRIS
uniform float viewWidth;
uniform float viewHeight;
#endif

void main() {
  gl_Position = ftransform();
  #ifdef IS_IRIS
    // All bloom reads, including linear-filter support, fit inside this quad.
    // Keep the old full quad for tiny windows; the viewport itself is unchanged.
    if (viewWidth >= 256.0 && viewHeight >= 256.0) {
      // The rightmost LOD2 tile ends at x=.25. The highest tile edge is
      // LOD3 at y=.26+.125. Keep two full pixels for linear reads and quads.
      vec2 resolution = vec2(viewWidth, viewHeight);
      vec2 extent = ceil(vec2(0.25, 0.385) * resolution) + 2.0;
      gl_Position.xy = (gl_Position.xy + gl_Position.w) * (extent / resolution)
                     - gl_Position.w;
    }
  #endif
}
