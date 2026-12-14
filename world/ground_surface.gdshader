shader_type canvas_item;

instance uniform bool gravel = false;
instance uniform bool courtyard = false;

varying vec2 map_position;

void vertex() {
	map_position = VERTEX;
}

float grain_hash(vec2 cell) {
	vec3 seed = fract(vec3(cell.xyx) * 0.1031);
	seed += dot(seed, seed.yzx + 33.33);
	return fract((seed.x + seed.y) * seed.z);
}

float terrain_noise(vec2 point) {
	vec2 cell = floor(point);
	vec2 blend = smoothstep(vec2(0.0), vec2(1.0), fract(point));
	return mix(
		mix(grain_hash(cell), grain_hash(cell + vec2(1.0, 0.0)), blend.x),
		mix(grain_hash(cell + vec2(0.0, 1.0)), grain_hash(cell + vec2(1.0)), blend.x),
		blend.y
	);
}

void fragment() {
	vec2 point = map_position;
	float pixel = max(length(dFdx(point)), length(dFdy(point)));
	float detail = 1.0 - smoothstep(1.0, 2.8, pixel);
	float patches = 0.72 * terrain_noise(point / 210.0) + 0.28 * terrain_noise(point / 70.0);
	vec3 soil = mix(vec3(0.57, 0.68, 0.43), vec3(0.78, 0.82, 0.57), patches);
	float grain = terrain_noise(point / 2.0) - 0.5;
	soil += vec3(grain * 0.040 * detail);

	float grass_density = terrain_noise(point / 105.0 + vec2(23.0, 71.0));
	grass_density += 0.19 * terrain_noise(point / 30.0);
	float grass = smoothstep(0.76, 0.95, grass_density);
	soil = mix(soil, vec3(0.48, 0.62, 0.36), grass * 0.42);
	vec2 tuft_cell = floor(point / 5.0);
	vec2 tuft_point = fract(point / 5.0);
	float tuft = 1.0 - smoothstep(0.12, 0.30, length((tuft_point - vec2(0.5)) * vec2(1.7, 0.75)));
	float scattered_tuft = step(0.74, grain_hash(tuft_cell)) * tuft;
	soil = mix(soil, vec3(0.40, 0.55, 0.31), grass * scattered_tuft * detail * 0.32);
	if (courtyard) {
		float lawn = terrain_noise(point / 22.0);
		COLOR.rgb = mix(vec3(0.32, 0.52, 0.26), vec3(0.50, 0.67, 0.33), lawn);
		COLOR.rgb += vec3((grain * 0.06 - scattered_tuft * 0.08) * detail);
	} else if (gravel) {
		COLOR.rgb *= 1.0 + grain * 0.34 * detail;
	} else {
		COLOR.rgb = soil;
	}
}
