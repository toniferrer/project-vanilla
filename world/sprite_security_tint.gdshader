shader_type canvas_item;

// Tintes de seguridad y contaminación para sprites isométricos. Réplica el
// comportamiento del shader de los Polygon2D: mezcla el color de la textura
// con cada tinte según su alpha, sin alterar la transparencia del sprite.
instance uniform vec4 security_tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);
instance uniform vec4 pollution_tint : source_color = vec4(1.0, 1.0, 1.0, 0.0);

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	// COLOR ya incluye el color de la textura.
	if (security_tint.a > 0.0) {
		COLOR.rgb = mix(COLOR.rgb, security_tint.rgb, security_tint.a * tex.a);
	}
	if (pollution_tint.a > 0.0) {
		COLOR.rgb = mix(COLOR.rgb, pollution_tint.rgb, pollution_tint.a * tex.a);
	}
}
