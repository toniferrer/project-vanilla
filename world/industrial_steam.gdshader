shader_type canvas_item;

// Cada columna ocupa un único rectángulo. El periodo divide el día de 240 s.
uniform float seconds;
instance uniform float phase = 0.0;
varying vec2 point;

void vertex() {
	point = VERTEX;
}

void fragment() {
	vec2 p = vec2(point.x, -point.y);
	float density = 0.0;
	for (int i = 0; i < 9; i++) {
		float seed = float(i) + phase;
		float t = fract(seconds / 4.0 + seed / 9.0 + phase);
		float radius = 8.0 + 41.0 * t;
		vec2 center = vec2(95.0 * t * t + sin(t * 11.0 + seed * 5.0) * t * 13.0, 164.0 * t);
		vec2 q = (p - center) / radius;
		float puff = 1.0 - smoothstep(0.04, 1.0, dot(q, q));
		density += puff * (1.0 - t) * (1.0 - t) * smoothstep(0.0, 0.08, t);
	}
	float base = (1.0 - smoothstep(3.0, 9.0, abs(p.x))) * (1.0 - smoothstep(0.0, 23.0, p.y));
	float alpha = (1.0 - exp(-1.45 * (density + base))) * smoothstep(-3.0, 1.0, p.y);
	COLOR = vec4(vec3(0.96, 0.98, 1.0), COLOR.a * alpha);
}
