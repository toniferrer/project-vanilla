shader_type canvas_item;
render_mode blend_premul_alpha, skip_vertex_transform;

uniform sampler2D walk_atlas : filter_linear, repeat_disable;
uniform sampler2D woman_atlas : filter_linear, repeat_disable;
uniform float adult_age;
uniform float quad_size;
uniform float walk_frame;
uniform vec4 billboard_basis;
uniform bool interpolate_position;
uniform float step_fraction;
uniform vec2 world_billboard_x;

varying flat vec2 cell;
varying flat float uniform_variant;
varying flat float atlas_index;
varying vec2 sprite_uv;

void vertex() {
	sprite_uv = VERTEX / quad_size + 0.5;
	float age = INSTANCE_CUSTOM.x;
	float growth = smoothstep(0.0, adult_age, age);
	float facing = INSTANCE_CUSTOM.y;
	bool seated = facing >= 12.0;
	if (!seated) {
		VERTEX.y -= 6.0;
	}
	VERTEX *= vec2(mix(0.78, 1.0, growth),
			mix(0.62, 1.0, growth) - 0.1 * smoothstep(55.0, 85.0, age));
	if (facing >= 8.0) {
		// El asiento o andén gira con la vía. La figura sigue erguida en pantalla.
		mat2 model_basis = mat2(MODEL_MATRIX[0].xy, MODEL_MATRIX[1].xy);
		mat2 upright = mat2(billboard_basis.xy, billboard_basis.zw);
		VERTEX = inverse(model_basis) * upright * (VERTEX * length(model_basis[0]));
	}
	float frame = seated ? 5.0 : 4.0;
	atlas_index = floor(INSTANCE_CUSTOM.z * 0.25);
	if (facing < 4.0) {
		frame = mod(walk_frame + INSTANCE_CUSTOM.z, 4.0);
	}
	cell = vec2(frame, mod(facing, 4.0));
	uniform_variant = INSTANCE_CUSTOM.w;
	if (interpolate_position) {
		// El lote general guarda el desplazamiento del paso en la primera columna.
		VERTEX = MODEL_MATRIX[3].xy + MODEL_MATRIX[0].xy * step_fraction
				+ world_billboard_x * VERTEX.x + MODEL_MATRIX[1].xy * VERTEX.y;
	} else {
		VERTEX = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	}
}

void fragment() {
	const float half_texel = 0.5 / 64.0;
	vec2 frame_uv = clamp(sprite_uv, vec2(half_texel), vec2(1.0 - half_texel));
	vec2 atlas_uv = (cell + frame_uv) / vec2(6.0, 4.0);
	vec4 figure;
	if (atlas_index >= 1.0) {
		figure = texture(woman_atlas, atlas_uv);
	} else {
		figure = texture(walk_atlas, atlas_uv);
	}
	if (uniform_variant > 0.0) {
		float jacket = smoothstep(0.11, 0.24, frame_uv.y)
				* (1.0 - smoothstep(0.48, 0.58, frame_uv.y));
		float lightness = dot(figure.rgb, vec3(0.299, 0.587, 0.114));
		vec3 cloth = uniform_variant < 2.0 ? vec3(0.47, 0.86, 1.43) : vec3(0.48, 0.54, 0.62);
		figure.rgb = mix(figure.rgb, lightness * cloth, jacket);
	}
	COLOR = vec4(figure.rgb * COLOR.rgb * COLOR.a, figure.a * COLOR.a);
}
