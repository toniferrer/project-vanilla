shader_type canvas_item;
render_mode unshaded;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float amplitude = 0.5;
	for (int i = 0; i < 4; i++) {
		value += noise(p) * amplitude;
		p = p * 2.03 + vec2(17.1, 31.7);
		amplitude *= 0.5;
	}
	return value;
}

float ash_layer(vec2 uv, float scale, float speed, float density) {
	vec2 drift = vec2(-TIME * speed * 0.65, -TIME * speed);
	vec2 p = (uv + drift) * scale;
	vec2 cell = floor(p);
	vec2 local = fract(p) - 0.5;
	float rnd = hash(cell);
	vec2 offset = vec2(hash(cell + 13.7), hash(cell + 29.3)) - 0.5;
	float dist = length(local - offset * 0.55);
	float speck = (1.0 - smoothstep(0.02, 0.11, dist)) * step(1.0 - density, rnd);
	return speck;
}

void fragment() {
	vec2 cell = floor(FRAGCOORD.xy / 4.0);
	vec2 uv = UV - (mod(FRAGCOORD.xy, 4.0) - 2.0) * fwidth(UV);
	vec3 coal = vec3(28.0, 31.0, 26.0) / 255.0;
	vec3 bunker = vec3(43.0, 51.0, 34.0) / 255.0;
	vec3 olive = vec3(63.0, 71.0, 51.0) / 255.0;
	vec3 copper = vec3(122.0, 46.0, 14.0) / 255.0;
	vec3 rust = vec3(200.0, 90.0, 23.0) / 255.0;

	float smoke = fbm(vec2(uv.x * 4.0 + TIME * 0.012, uv.y * 3.0 - TIME * 0.005));
	float horizon = 0.69 + (smoke - 0.5) * 0.16;
	float glow = exp(-length((uv - vec2(0.25, horizon)) * vec2(2.0, 9.0)));
	float dither = (mod(cell.x + cell.y, 2.0) - 0.5) * 0.08;

	vec3 color = bunker;
	if (smoke + dither > 0.49 && uv.y < horizon) {
		color = olive;
	}
	if (glow + dither > 0.43 && uv.y < horizon + 0.04) {
		color = copper;
	}
	if (glow + dither > 0.78 && uv.y < horizon) {
		color = rust;
	}
	if (uv.y > horizon + 0.04 + dither * 0.3) {
		color = coal;
	}
	float ash = ash_layer(uv, 26.0, 0.018, 0.10) + ash_layer(uv, 44.0, 0.028, 0.09);
	if (ash > 0.85 && uv.y < horizon + 0.1) {
		color = olive;
	}
	COLOR = vec4(color, 1.0);
}
