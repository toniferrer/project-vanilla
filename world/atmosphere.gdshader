shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
// Tiempo de simulación, luz directa, crepúsculo y luz ambiental.
uniform vec4 sky;
varying vec2 ground;

void vertex() {
	ground = VERTEX;
}

float hash(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float noise_at(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
		mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float warm_light(vec2 uv) {
	vec3 s = textureLod(scene, uv, 0.0).rgb;
	return smoothstep(0.50, 0.89, s.r) * smoothstep(0.08, 0.34, s.r - s.b);
}

void fragment() {
	vec3 c = textureLod(scene, SCREEN_UV, 0.0).rgb;
	float cloud = 0.0;
	if (sky.y > 0.0) {
		vec2 p = ground / vec2(480.0, 350.0) - sky.x * vec2(0.032, 0.014);
		float field = noise_at(p) * 0.65 + noise_at(p * 2.17 + 7.3) * 0.25
			+ noise_at(p * 4.63) * 0.10;
		cloud = smoothstep(0.37, 0.72, field) * sky.y;
	}
	float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
	// Contraste en S, sombras frías y luces cálidas sin recortar los blancos.
	vec3 room = c * (1.0 - c);
	c += room * ((luma - 0.42) * 0.38 * sky.w
		+ mix(vec3(-0.04, 0.012, 0.105), vec3(0.12, 0.04, -0.07),
			smoothstep(0.14, 0.65, luma)) * (0.55 + sky.z));
	c *= 1.0 - cloud * vec3(0.205, 0.165, 0.115);
	if (sky.w == 0.0) {
		float halo = 0.0;
		for (int i = 0; i < 8; i++) {
			float angle = float(i) * 2.39996;
			vec2 delta = vec2(cos(angle), sin(angle)) * (1.5 + float(i) * 0.88);
			halo += warm_light(SCREEN_UV + delta * SCREEN_PIXEL_SIZE);
		}
		c += (1.0 - c) * vec3(0.063, 0.031, 0.009) * halo;
	}
	COLOR = vec4(c, 1.0);
}
