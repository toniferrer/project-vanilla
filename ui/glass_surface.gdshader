shader_type canvas_item;

uniform sampler2D backdrop : hint_screen_texture, repeat_disable, filter_linear_mipmap;

float rounded_rectangle(vec2 point, vec2 half_size, float radius) {
	vec2 corner = abs(point) - half_size + vec2(radius);
	return length(max(corner, vec2(0.0))) + min(max(corner.x, corner.y), 0.0) - radius;
}

void fragment() {
	vec2 size = 1.0 / fwidth(UV);
	vec2 half_size = size * 0.5;
	vec2 point = (UV - vec2(0.5)) * size;
	float radius = min(18.0, half_size.y);
	float distance_to_edge = rounded_rectangle(point, half_size - vec2(1.0), radius);
	float coverage = 1.0 - smoothstep(-0.65, 0.65, distance_to_edge);

	// Keep details legible with a clear center and a stronger bend at the rim.
	float bevel = exp(min(distance_to_edge, 0.0) / 5.0);
	vec2 direction = point / max(half_size, vec2(1.0));
	vec2 refracted_uv = SCREEN_UV - direction * SCREEN_PIXEL_SIZE * (1.5 + bevel * 10.0);
	vec3 clear = textureLod(backdrop, refracted_uv, 0.0).rgb;
	vec3 frosted = textureLod(backdrop, refracted_uv, 2.4).rgb;
	vec3 glass = mix(clear, frosted, 0.54);

	vec3 tint = mix(vec3(0.12, 0.20, 0.29), vec3(0.047, 0.08, 0.13), UV.y);
	vec3 surface = mix(glass, tint, 0.73 - bevel * 0.12);
	float sheen = exp(-UV.y * 7.0) * (0.9 - UV.x * 0.4);
	surface += vec3(0.085, 0.11, 0.14) * sheen;

	float rim = (1.0 - smoothstep(0.35, 1.6, abs(distance_to_edge + 0.6)));
	float upper_glint = exp(-UV.y * 6.0 - UV.x * 2.3);
	float rim_light = 0.09 + 0.37 * upper_glint;
	surface = mix(surface, vec3(0.83, 0.94, 1.0), rim * rim_light);
	COLOR = vec4(surface, coverage);
}
