float getDiffuse(float skyLight, vec3 viewNormal, float vertexFogMix) {
  #ifdef IS_GBUFFERS_TERRAIN
  bool isThin = mc_Entity.x == 10031.0 || mc_Entity.x == 10032.0
             || mc_Entity.x == 10059.0 || mc_Entity.x == 10060.0
             || mc_Entity.x == 10061.0
             || mc_Entity.x == MATERIAL_EMISSIVE_FOLIAGE_GREEN
             || mc_Entity.x == MATERIAL_EMISSIVE_FOLIAGE_WARM
             || mc_Entity.x == MATERIAL_EMISSIVE_FOLIAGE_LOW
             || mc_Entity.x == MATERIAL_NETHER_FUNGUS;
  #else
  bool isThin = false;
  #endif
  float directionalDiffuse = clamp(2.5 * dot(safeNormalize(viewNormal, vec3(0.0, 0.0, 1.0)),
                                              safeNormalize(sunVec, vec3(0.0, 1.0, 0.0))), -0.3333, 1.0);

        //  reduce under water
  return (isEyeInWater == 0 ? 1.0 : 0.5)
        //  reduce with fog
          * (1.0 - vertexFogMix)
        //  reduce with rain strength
          * (1.0 - rainStrength)
        //  reduce with sky light
          * rescale(skyLight, 0.3137, 0.6235)
        //  thin objects keep constant diffuse
          * (isThin ? 0.75 : directionalDiffuse);
}
