shader_type canvas_item;
render_mode blend_premul_alpha;

uniform sampler2D pedestrian_atlas : filter_linear, repeat_disable;
uniform float adult_age;
uniform float quad_size;

varying flat vec3 coat;
varying flat float variant;
varying vec2 body_uv;
varying vec2 shadow_uv;

void vertex() {
	coat = INSTANCE_CUSTOM.rgb;
	int appearance = int(round(INSTANCE_CUSTOM.a));
	variant = float(appearance % 9);
	float age = float(appearance / 9);
	float growth = smoothstep(0.0, adult_age, age);
	vec2 body_scale = vec2(mix(0.78, 1.0, growth),
			mix(0.62, 1.0, growth) - 0.1 * smoothstep(55.0, 85.0, age));

	const float feet_y = 3.0;
	vec2 body = (VERTEX - vec2(0.0, feet_y * (1.0 - body_scale.y))) / body_scale;
	body_uv = body / quad_size + 0.5;
	shadow_uv = vec2(VERTEX.x / body_scale.x, VERTEX.y) / quad_size + 0.5;
}

void fragment() {
	// Las filas contienen el cuerpo premultiplicado, la máscara de la ropa y la sombra.
	const vec2 atlas_grid = vec2(9.0, 3.0);
	const float half_texel = 0.5 / 56.0;
	vec2 body = clamp(body_uv, vec2(half_texel), vec2(1.0 - half_texel));
	vec2 shadow = clamp(shadow_uv, vec2(half_texel), vec2(1.0 - half_texel));
	vec4 figure = texture(pedestrian_atlas, (body + vec2(variant, 0.0)) / atlas_grid);
	float coat_coverage = texture(pedestrian_atlas, (body + vec2(variant, 1.0)) / atlas_grid).r;
	vec4 shade = texture(pedestrian_atlas, (shadow + vec2(0.0, 2.0)) / atlas_grid);
	figure.rgb += coat * coat_coverage;
	figure += shade * (1.0 - figure.a);
	COLOR = vec4(figure.rgb * COLOR.rgb * COLOR.a, figure.a * COLOR.a);
}
