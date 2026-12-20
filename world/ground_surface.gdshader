shader_type canvas_item;

uniform bool map_overview = false;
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

float scattered_tuft(vec2 point) {
	vec2 tuft_cell = floor(point / 5.0);
	vec2 tuft_point = fract(point / 5.0);
	float tuft = 1.0 - smoothstep(0.12, 0.30, length((tuft_point - vec2(0.5)) * vec2(1.7, 0.75)));
	return step(0.74, grain_hash(tuft_cell)) * tuft;
}

vec3 detailed_ground(vec3 base_color) {
	vec2 point = map_position;
	float pixel = max(length(dFdx(point)), length(dFdy(point)));
	float detail = 1.0 - smoothstep(1.0, 2.8, pixel);
	float grain = 0.0;
	if (detail > 0.0) {
		grain = terrain_noise(point / 2.0) - 0.5;
	}

	if (courtyard) {
		float lawn = terrain_noise(point / 22.0);
		vec3 lawn_color = mix(vec3(0.35, 0.47, 0.28), vec3(0.49, 0.58, 0.36), lawn);
		if (detail > 0.0) {
			lawn_color += vec3((grain * 0.06 - scattered_tuft(point) * 0.08) * detail);
		}
		return lawn_color;
	}
	if (gravel) {
		return base_color * (1.0 + grain * 0.34 * detail);
	}

	float meadow = 0.72 * terrain_noise(point / 210.0) + 0.28 * terrain_noise(point / 54.0);
	vec3 grass_color = mix(vec3(0.36, 0.46, 0.29), vec3(0.54, 0.61, 0.40), meadow);

	float bare_ground = 0.70 * terrain_noise(point / 82.0 + vec2(23.0, 71.0));
	bare_ground += 0.30 * terrain_noise(point / 15.0);
	float earth = smoothstep(0.69, 0.88, bare_ground) * 0.88;
	vec3 earth_color = mix(vec3(0.51, 0.43, 0.32), vec3(0.61, 0.53, 0.40), meadow);

	if (detail > 0.0) {
		float tufts = scattered_tuft(point) + 0.55 * scattered_tuft(point * 1.35 + vec2(17.2, 9.6));
		grass_color += detail * (vec3(grain * 0.048) + tufts * vec3(0.051, 0.062, 0.028));
		earth_color += vec3(grain * 0.070 * detail);
	}
	return mix(grass_color, earth_color, earth);
}

void fragment() {
	if (map_overview) {
		COLOR.rgb = courtyard ? vec3(0.42, 0.52, 0.32) : vec3(0.45, 0.54, 0.35);
	} else {
		COLOR.rgb = detailed_ground(COLOR.rgb);
	}
}
