shader_type canvas_item;
#include "res://world/weathering.gdshaderinc"

instance uniform vec4 roof_patch = vec4(0.0);
global uniform float building_calendar_day;
instance uniform float construction_day = 1e9;
instance uniform vec2 module_position = vec2(0.0);
varying vec3 patina;

uniform bool lit = false;
uniform sampler2D day_view : source_color, filter_linear_mipmap, repeat_disable;
varying float warmth;

void vertex() {
	patina = vec3(wear_hash(module_position), wear_hash(module_position + 19.5), wear_hash(module_position - 8.3));
	warmth = fract(dot(module_position, vec2(0.0137, 0.0317)));
}

// Tintes de seguridad y contaminación para sprites isométricos. Réplica el
// comportamiento del shader de los Polygon2D: mezcla el color de la textura
// con cada tinte según su alpha, sin alterar la transparencia del sprite.
instance uniform vec4 security_tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
instance uniform vec4 pollution_tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	// Atenuar el grano que ya no se resuelve al alejar la cámara.
	float footprint = length(dFdx(UV / TEXTURE_PIXEL_SIZE));
	float detail = 1.0 - smoothstep(1.5, 6.0, footprint);
	if (roof_patch.z > 0.0 && tex.a > 0.0) {
		vec2 pixel = UV / TEXTURE_PIXEL_SIZE + patina.xy * 521.0;
		float coarse = weathering(pixel / 32.0);
		float grit = mix(0.5, weathering(pixel / 5.0), detail);
		float dirt = smoothstep(0.47, 0.84, coarse * 0.67 + grit * 0.33);
		float tone = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
		vec3 faded = vec3(tone) * vec3(1.09, 1.04, 0.94) + 0.06;
		COLOR.rgb = mix(COLOR.rgb, faded, patina.y * (0.12 + coarse * 0.19));
		COLOR.rgb *= 1.0 + (patina.x - 0.5) * vec3(0.26, 0.16, 0.07);
		float bottom = (1.0 - UV.y) / TEXTURE_PIXEL_SIZE.y;
		float damp = 1.0 - smoothstep(42.0, 130.0, bottom + (coarse - 0.5) * 55.0);
		COLOR.rgb *= 1.0 - dirt * (0.09 + 0.16 * patina.z)
			- damp * vec3(0.31, 0.23, 0.24) * (0.3 + patina.y * 0.7);
		vec2 q = (UV * 160.0 - roof_patch.xy) / roof_patch.zw;
		float mask = 1.0 - smoothstep(0.32, 1.0, dot(q, q));
		float age = building_calendar_day - construction_day;
		if (mask > 0.0 && age >= 100.0) {
			float growth = mix(0.2, 1.0, smoothstep(100.0, 130.0, age));
			float clumps = weathering(pixel / 12.0) * 0.58 + grit * 0.42;
			float moss = mask * smoothstep(0.37, 0.63, clumps + patina.z * 0.19);
			vec3 leaf = vec3(0.32, 0.40, 0.14) * (0.40 + grit * 0.76 + tone * 0.42);
			COLOR.rgb = mix(COLOR.rgb, leaf, growth * moss * (0.38 + patina.z * 0.49));
		}
	}
	if (lit) {
		vec3 change = tex.rgb - texture(day_view, UV).rgb;
		// La luz sigue la cobertura del cristal filtrado, incluso por debajo de un píxel.
		float window = clamp(dot(change.rg, vec2(0.55, 0.45)) * 1.65, 0.0, 1.0);
		// Compensar la luz azul del CanvasModulate solo en los cristales encendidos.
		COLOR.rgb += window * mix(vec3(1.70, 0.56, 0.025), vec3(1.58, 0.91, 0.26), warmth);
	}
	// COLOR ya incluye el color de la textura.
	if (security_tint.a > 0.0) {
		COLOR.rgb = mix(COLOR.rgb, security_tint.rgb, security_tint.a * tex.a);
	}
	if (pollution_tint.a > 0.0) {
		COLOR.rgb = mix(COLOR.rgb, pollution_tint.rgb, pollution_tint.a * tex.a);
	}
}
