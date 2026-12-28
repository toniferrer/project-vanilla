shader_type canvas_item;
#include "res://world/weathering.gdshaderinc"

varying vec2 pavement;

void vertex() {
	// La capa ya coloca cada rectángulo en coordenadas proyectadas del mapa.
	pavement = VERTEX * vec2(1.0, 1.73);
}

void fragment() {
	float wear = weathering(pavement / 33.0) * 0.74 + weathering(pavement / 4.0) * 0.26;
	float polish = smoothstep(0.44, 0.83, wear);
	COLOR.rgb *= mix(vec3(0.86, 0.84, 0.79), vec3(1.14, 1.11, 1.06), polish);
	COLOR.rgb = mix(COLOR.rgb, vec3(0.56, 0.52, 0.45), polish * 0.14);
}
