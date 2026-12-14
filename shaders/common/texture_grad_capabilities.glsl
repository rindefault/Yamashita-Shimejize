#ifndef YS_TEXTURE_GRAD_CAPABILITIES_GLSL
#define YS_TEXTURE_GRAD_CAPABILITIES_GLSL

// Iris/OptiFine preprocess shaderpack conditionals BEFORE the driver sees
// them. The loader exposes extension names as MC_GL_*, whereas a direct GLSL
// compiler exposes GL_*. Testing only GL_* silently selected the no-wind path
// on Iris even though its GPU supports explicit texture gradients.
#if defined(MC_GL_ARB_shader_texture_lod) || defined(GL_ARB_shader_texture_lod)
  #define YS_TEXTURE_GRAD_ARB
#endif

#endif
