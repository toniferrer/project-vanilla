shader_type canvas_item;
render_mode unshaded;

// xy: desplazamiento en unidades de la sombra de contacto. z: luz directa.
uniform vec3 sun;
uniform bool tree = false;
instance uniform float spill = 0.0;
varying vec2 point;
varying float opacity;

void vertex() {
	opacity = COLOR.a;
	// El rectángulo reservado para el descarte incluye la sombra más larga.
	// Rasterizar solo la parte que ocupa la proyección actual.
	vec2 delta = sun.xy * (tree ? 1.45 : 1.0);
	point = (UV - 0.5) * (1.0 + abs(delta) + step(0.01, spill) * 0.8) + delta * 0.5;
	VERTEX = point / TEXTURE_PIXEL_SIZE * 0.25;
}

void fragment() {
	vec2 p = point;
	float contact = texture(TEXTURE, clamp(p + 0.5, vec2(0.0), vec2(1.0))).a;
	vec2 d = sun.xy * (tree ? 1.45 : 1.0);
	// La huella barrida por el sol es un rombo extendido a lo largo de d.
	vec2 q = p - 0.5 * d;
	vec2 axes = abs(vec2(q.x + q.y, q.x - q.y))
		- 0.5 * abs(vec2(d.x + d.y, d.x - d.y));
	float edge = max(axes.x, axes.y);
	float side = abs(q.x * d.y - q.y * d.x) / max(max(abs(d.x), abs(d.y)), 0.001);
	float cast_mask = 1.0 - smoothstep(0.31, 0.42, max(edge, side));
	if (tree) {
		float t = clamp(dot(p, d) / max(dot(d, d), 0.001), 0.0, 1.0);
		cast_mask = 1.0 - smoothstep(0.18, 0.45, length(p - d * t) + 0.2 * (1.0 - t));
	}
	float shade = cast_mask * sun.z * 0.32;
	COLOR = vec4(0.075, 0.095, 0.135, opacity * (contact + shade * (1.0 - contact)));
	if (spill > 0.0) {
		// Luz indirecta sobre el suelo, concentrada frente a las dos fachadas.
		vec2 local = vec2(abs(p.x), p.y);
		vec2 along = vec2(local.x - local.y, local.x + local.y - 0.39);
		float pool = 1.0 - smoothstep(0.0, 1.0, length(along * vec2(1.38, 2.15)));
		float light = pool * pool * 0.27 * spill;
		float a = light + contact * (1.0 - light);
		COLOR = vec4(mix(COLOR.rgb, vec3(1.0, 0.59, 0.21), light / max(a, 0.001)), a * opacity);
	}
}
