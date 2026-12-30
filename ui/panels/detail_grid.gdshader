shader_type canvas_item;
render_mode unshaded;

varying vec2 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	vec2 grid = vec2(local_position.x + 2.0 * local_position.y,
		local_position.x - 2.0 * local_position.y);
	vec2 distance_to_line = abs(fract(grid / 32.0 + 0.5) - 0.5) * 32.0;
	vec3 bunker = vec3(43.0, 51.0, 34.0) / 255.0;
	vec3 olive = vec3(63.0, 71.0, 51.0) / 255.0;
	float line = 1.0 - smoothstep(0.5, 1.5, min(distance_to_line.x, distance_to_line.y));
	COLOR = vec4(mix(bunker, olive, line), 1.0);
}