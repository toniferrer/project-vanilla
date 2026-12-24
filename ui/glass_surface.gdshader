shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 size = 1.0 / max(fwidth(UV), vec2(0.00001));
	vec2 pixel = floor(UV * size);
	vec2 edge = min(pixel, floor((1.0 - UV) * size));

	vec3 coal = vec3(28.0, 31.0, 26.0) / 255.0;
	vec3 bunker = vec3(43.0, 51.0, 34.0) / 255.0;
	vec3 olive = vec3(63.0, 71.0, 51.0) / 255.0;
	vec3 rust = vec3(200.0, 90.0, 23.0) / 255.0;
	vec3 ember = vec3(242.0, 140.0, 51.0) / 255.0;

	vec3 surface = olive;
	if (pixel.y >= size.y - 7.0 || pixel.x >= size.x - 5.0) {
		surface = bunker;
	}
	if (pixel.y < 5.0 && edge.x >= 4.0) {
		surface = rust;
	}
	if (pixel.y < 3.0 && pixel.x < 24.0 && edge.x >= 6.0) {
		surface = ember;
	}
	if (edge.x < 2.0 || edge.y < 2.0 || (edge.x < 4.0 && edge.y < 4.0)) {
		surface = coal;
	}
	COLOR = vec4(surface, 1.0);
}
