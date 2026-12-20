shader_type canvas_item;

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

	float grain = 0.0;
	if (detail > 0.0) {
		grain = terrain_noise(point / 2.0) - 0.5;
	}

	float patches = terrain_noise(point / 18.0) - 0.5;

	vec3 earth = COLOR.rgb;
	earth *= 1.0 + grain * 0.30 * detail;
	earth *= 1.0 + patches * 0.12;

	COLOR.rgb = earth;
}
