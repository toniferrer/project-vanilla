// Ruido estable, sin texturas adicionales ni dependencia del reloj.
float wear_hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float weathering(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(wear_hash(i), wear_hash(i + vec2(1, 0)), f.x),
		mix(wear_hash(i + vec2(0, 1)), wear_hash(i + vec2(1, 1)), f.x), f.y);
}
