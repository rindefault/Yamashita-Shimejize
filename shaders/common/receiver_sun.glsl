#ifndef YS_RECEIVER_SUN_GLSL
#define YS_RECEIVER_SUN_GLSL
void getSunAndUpVectors(float localTimeAngle, out vec3 localSunVec, out vec3 localUpVec) {
	const vec2 sunRotationData = vec2(cos(sunPathRotation * 0.01745329251994), -sin(sunPathRotation * 0.01745329251994));
	float ang = fract(localTimeAngle - 0.25);
	ang = (ang + (cos(ang * 3.14159265358979) * -0.5 + 0.5 - ang) / 3.0) * 6.28318530717959;

	localSunVec = normalize(mat3(gbufferModelView) * vec3(-sin(ang), cos(ang) * sunRotationData));
	localUpVec = normalize(gbufferModelView[1].xyz);
}
#endif
