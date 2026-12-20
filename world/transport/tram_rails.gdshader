shader_type canvas_item;

void fragment() {
	// Los raíles se dibujan encima del pavimento. El balasto queda debajo.
	float distance_to_rail = min(abs(UV.y - 0.258), abs(UV.y - 0.747));
	COLOR.a *= 1.0 - smoothstep(0.048, 0.066, distance_to_rail);
}
