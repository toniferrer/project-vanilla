shader_type canvas_item;

uniform float night_window_light = 0.0;
uniform bool map_overview = false;
uniform bool use_roof_textures = false;
uniform sampler2D residential_roof : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D residential_roof_aged : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D residential_roof_damaged : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D residential_roof_overgrown : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D industrial_roof : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D commercial_roof : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D central_bank_roof : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D cemetery_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D prison_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D police_station_texture : source_color, filter_linear_mipmap, repeat_disable;

const float HALF_SIZE = 24.0;
const float CORNER_RADIUS = 5.0;
const int POLICE_STATION_KIND = 4;
const int PRISON_KIND = 5;
const int CEMETERY_KIND = 9;

// Superior, derecha, inferior, izquierda para los intervalos de cada lado.
instance uniform vec4 join_start = vec4(24.0);
instance uniform vec4 join_end = vec4(24.0);
instance uniform vec4 second_join_start = vec4(24.0);
instance uniform vec4 second_join_end = vec4(24.0);
// Superior izquierda, superior derecha, inferior derecha, inferior izquierda.
instance uniform vec4 square_corners = vec4(0.0);
instance uniform int roof_kind = -1;
instance uniform vec2 roof_offset = vec2(0.0);
instance uniform float roof_variant = 0.0;
instance uniform vec2 entrance_direction = vec2(0.0);
instance uniform bool highlighted = false;
instance uniform bool industrial_roof_active = false;
instance uniform vec4 security_tint : source_color = vec4(0.0);

varying vec2 local_position;

void vertex() {
	local_position = VERTEX;
}

float box_mask(vec2 point, vec2 center, vec2 half_size, float edge_width) {
	vec2 edge = abs(point - center) - half_size;
	return 1.0 - smoothstep(-edge_width, edge_width, max(edge.x, edge.y));
}

vec4 residential_roof_texel(vec2 tile_uv, float building_variant) {
	if (building_variant < 0.25) {
		return texture(residential_roof, (vec2(143.0, 100.0) + tile_uv * vec2(969.0, 986.0)) / 1254.0);
	}
	if (building_variant < 0.5) {
		return texture(residential_roof_aged, (vec2(42.0, 28.0) + tile_uv * vec2(300.0, 305.0)) / 384.0);
	}
	if (building_variant < 0.75) {
		return texture(residential_roof_damaged, (vec2(37.0, 27.0) + tile_uv * vec2(309.0, 309.0)) / 384.0);
	}
	return texture(residential_roof_overgrown, (vec2(41.0, 29.0) + tile_uv * vec2(303.0, 306.0)) / 384.0);
}

void fragment() {
	vec2 point = local_position;
	vec2 corner = abs(point) - vec2(HALF_SIZE - CORNER_RADIUS);
	float distance_to_edge = length(max(corner, vec2(0.0))) - CORNER_RADIUS;
	float pixel = max(length(dFdx(point)), length(dFdy(point)));
	float edge_width = max(fwidth(distance_to_edge), 0.001);
	float square_corner = point.y < 0.0
		? (point.x < 0.0 ? square_corners.x : square_corners.y)
		: (point.x < 0.0 ? square_corners.w : square_corners.z);
	COLOR.a *= 1.0 - (1.0 - square_corner) * smoothstep(-edge_width, 0.0, distance_to_edge);

	if (map_overview && roof_kind >= 0) {
		if (highlighted) {
			float outline = smoothstep(-3.0 - edge_width, -3.0 + edge_width, distance_to_edge);
			COLOR.rgb = mix(COLOR.rgb * 1.15, vec3(0.66, 0.88, 1.0), outline);
		}
	} else if (use_roof_textures && (roof_kind == CEMETERY_KIND || roof_kind == PRISON_KIND || roof_kind == POLICE_STATION_KIND)) {
		vec2 tile_uv = (point + HALF_SIZE) / (2.0 * HALF_SIZE);
		vec4 texel;
		if (roof_kind == POLICE_STATION_KIND) {
			texel = texture(police_station_texture, tile_uv);
		} else if (roof_kind == PRISON_KIND) {
			texel = texture(prison_texture, tile_uv);
		} else {
			texel = texture(cemetery_texture, tile_uv);
		}
		float outline = highlighted ? smoothstep(-3.0 - edge_width, -3.0 + edge_width, distance_to_edge) : 0.0;
		COLOR.rgb = mix(texel.rgb, vec3(0.66, 0.88, 1.0), outline);
		COLOR.a *= max(texel.a, outline);
	} else if (roof_kind >= 0) {
		float detail = 1.0 - smoothstep(0.65, 1.5, pixel);
		vec2 roof = point + roof_offset;
		int variant = min(int(roof_variant * 3.0), 2);
		float aa = max(pixel * 0.5, 0.01);
		vec3 accent = COLOR.rgb;
		vec3 surface;
		// Recortar los márgenes y los toldos impresos. La entrada se dibuja según su orientación real.
		vec2 tile_uv = (point + HALF_SIZE) / (2.0 * HALF_SIZE);
		if (roof_kind == 0) {
			// Los faldones comparten dirección y fase en todo el conjunto.
			if (roof_variant > 0.5) {
				roof = roof.yx;
			}
			float pitch = mod(roof.y + 24.0, 48.0) - 24.0;
			float lit = 1.0 - smoothstep(-pixel, pixel, pitch);
			surface = mix(vec3(0.44, 0.22, 0.18), vec3(0.70, 0.40, 0.30), lit);
			surface *= 1.0 - 0.10 * abs(pitch) / 24.0;
			surface = mix(surface, vec3(0.78, 0.49, 0.38), 0.7 * (1.0 - smoothstep(1.0, 1.0 + pixel, abs(pitch))));
			float row = floor(roof.y / 4.0);
			float tile_joint = min(mod(roof.x + mod(row, 2.0) * 3.0, 6.0), mod(roof.y, 4.0));
			surface *= 1.0 - 0.16 * detail * (1.0 - smoothstep(0.0, 0.9, tile_joint));
			if (variant == 1) {
				// Teja oscura con dos buhardillas por módulo.
				surface *= vec3(0.74, 0.78, 0.88);
				vec2 dormer = vec2(mod(roof.x + 12.0, 24.0) - 12.0, pitch);
				surface = mix(surface, vec3(0.55, 0.32, 0.27),
					box_mask(dormer, vec2(0.0, -11.0), vec2(3.5, 4.0), aa));
				surface = mix(surface, vec3(0.74, 0.82, 0.79),
					box_mask(dormer, vec2(0.0, -9.5), vec2(2.0, 1.4), aa));
			} else if (variant == 2) {
				// Azotea de terracota con lucernario y peto.
				vec2 terrace = mod(roof + 24.0, 48.0) - 24.0;
				surface = mix(vec3(0.40, 0.22, 0.17), vec3(0.64, 0.36, 0.25),
					box_mask(terrace, vec2(0.0), vec2(20.0), aa));
				surface = mix(surface, vec3(0.83, 0.59, 0.42),
					box_mask(terrace, vec2(-5.0, 5.0), vec2(8.0, 5.0), aa));
				surface = mix(surface, vec3(0.30, 0.47, 0.51),
					box_mask(terrace, vec2(-5.0, 5.0), vec2(6.5, 3.5), aa));
			}
			if (use_roof_textures) {
				vec4 texel = residential_roof_texel(tile_uv, roof_variant);
				surface = mix(surface, texel.rgb, texel.a);
			}
		} else if (roof_kind == 1) {
			float bay = mod(roof.y + 24.0, 16.0);
			surface = mix(vec3(0.35, 0.40, 0.37), vec3(0.58, 0.64, 0.59), bay / 16.0);
			float row = floor(roof.y / 4.0);
			float tile_joint = min(mod(roof.x + mod(row, 2.0) * 3.0, 6.0), mod(roof.y, 4.0));
			surface *= 1.0 - 0.16 * detail * (1.0 - smoothstep(0.0, 0.9, tile_joint));
			if (use_roof_textures) {
				vec4 texel = texture(industrial_roof, (vec2(120.0, 116.0) + tile_uv * vec2(1011.0, 949.0)) / 1254.0);
				surface = mix(surface, texel.rgb, texel.a);
			}
			// Las aspas se superponen al extractor del PNG durante los turnos.
			vec2 fan_center = use_roof_textures ? vec2(14.0, -14.0) : vec2(11.0, -13.0);
			vec2 fan = point - fan_center;
			float radius = length(fan);
			float angle = atan(fan.y, fan.x + 0.0001);
			float rotation = industrial_roof_active ? TIME * 3.0 : 0.0;
			float blades = smoothstep(0.0, 0.6, cos((angle - rotation) * 3.0 + radius * 0.45));
			float housing = 1.0 - smoothstep(5.8 - aa, 5.8 + aa, radius);
			float opening = 1.0 - smoothstep(4.6 - aa, 4.6 + aa, radius);
			float hub = 1.0 - smoothstep(1.0, 1.0 + aa, radius);
			if (!use_roof_textures || industrial_roof_active) {
				surface = mix(surface, vec3(0.69, 0.73, 0.65), housing * detail);
				vec3 rotor = mix(vec3(0.19, 0.24, 0.22), vec3(0.76, 0.81, 0.72), max(blades, hub));
				surface = mix(surface, rotor, opening * detail);
			}
		} else {
			surface = vec3(0.36, 0.43, 0.49);
			vec2 equipment = mod(roof + vec2(32.0, 30.0), vec2(48.0)) - vec2(24.0);
			float casing = box_mask(equipment, vec2(0.0), vec2(6.0, 4.0), pixel * 0.5);
			surface = mix(surface, vec3(0.64, 0.71, 0.75), casing);
			float vent = box_mask(equipment, vec2(1.0, 0.0), vec2(3.0, 2.0), pixel * 0.5);
			surface *= 1.0 - vent * (0.19 + 0.20 * detail * step(0.8, mod(equipment.x, 2.0)));
			if (variant == 1) {
				vec2 mall = mod(roof + 24.0, 48.0) - 24.0;
				surface = mix(surface, vec3(0.66, 0.79, 0.83),
					box_mask(mall, vec2(0.0, 5.0), vec2(15.0, 6.0), aa));
				float panes = box_mask(mall, vec2(0.0, 5.0), vec2(13.5, 4.5), aa);
				surface = mix(surface, vec3(0.23, 0.48, 0.58), panes * step(1.0, mod(mall.x, 5.0)));
			} else if (variant == 2) {
				vec2 garden = mod(roof + 24.0, 48.0) - 24.0;
				surface = mix(surface, vec3(0.56, 0.61, 0.61),
					box_mask(garden, vec2(0.0, 6.0), vec2(16.0, 11.0), aa));
				float planter = box_mask(vec2(abs(garden.x), garden.y), vec2(9.0, 6.0), vec2(4.0, 8.5), aa);
				surface = mix(surface, vec3(0.36, 0.53, 0.34), planter);
			}
		}
		if (use_roof_textures && roof_kind == 2) {
			vec4 texel = texture(commercial_roof, (vec2(142.0, 129.0) + tile_uv * vec2(969.0, 985.0)) / 1254.0);
			surface = mix(surface, texel.rgb, texel.a);
		} else if (use_roof_textures && roof_kind == 3) {
			vec4 texel = texture(central_bank_roof, (vec2(95.0, 108.0) + tile_uv * vec2(1065.0, 963.0)) / 1254.0);
			surface = mix(surface, texel.rgb, texel.a);
		}
		surface *= mix(0.90, 1.10, roof_variant);

		vec4 along = point.xyxy;
		vec4 distances = vec4(point.y, -point.x, -point.y, point.x) + HALF_SIZE;
		for (int side = 0; side < 4; side++) {
			// Un lateral puede tocar dos módulos y seguir expuesto entre ambos.
			bool joined = (along[side] >= join_start[side] && along[side] < join_end[side])
				|| (along[side] >= second_join_start[side] && along[side] < second_join_end[side]);
			if (joined) {
				distances[side] = HALF_SIZE;
			}
		}
		float lit_edge = min(distances.x, distances.w);
		float dark_edge = min(distances.y, distances.z);
		float trim = min(lit_edge, dark_edge);
		vec3 rim = mix(surface, accent, 0.46);
		rim *= lit_edge <= dark_edge ? 1.18 : 0.72;
		surface = mix(rim, surface, smoothstep(2.5 - pixel * 0.5, 2.5 + pixel * 0.5, trim));
		for (int side = 0; side < 4; side++) {
			// Dibujar ventanas y zócalos solo en las fachadas expuestas.
			float spacing = roof_kind == 1 ? 12.0 : (variant == 0 ? 8.0 : 11.0);
			float along_wall = mod(along[side] + spacing * 0.5, spacing) - spacing * 0.5;
			float windows = box_mask(vec2(along_wall, distances[side]), vec2(0.0, 4.2),
				vec2(roof_kind == 2 ? 3.4 : 2.1, 1.05), aa);
			vec3 glazing = roof_kind == 0 ? vec3(0.92, 0.73, 0.49) : vec3(0.51, 0.72, 0.79);
			surface = mix(surface, glazing, windows * detail * (side < 2 ? 0.68 : 0.44));
			float window_index = floor(along[side] / spacing + 0.5);
			float window_seed = window_index + float(side) * 13.0 + roof_variant * 101.0;
			float lit_window = step(0.36, fract(sin(window_seed * 12.9898) * 43758.5453));
			surface = mix(surface, vec3(1.0, 0.89, 0.54), windows * detail * lit_window * night_window_light);
		}

		if (dot(entrance_direction, entrance_direction) > 0.5) {
			vec2 side_axis = vec2(-entrance_direction.y, entrance_direction.x);
			vec2 entry = vec2(dot(point, entrance_direction), dot(point, side_axis));
			float width = roof_kind == 1 ? 9.0 : (variant == 2 ? 8.0 : 6.0);
			float canopy = box_mask(entry, vec2(19.5, 0.0), vec2(4.5, width), pixel * 0.5);
			vec3 entry_color = roof_kind == 1 ? vec3(0.68, 0.65, 0.55) : mix(accent, vec3(0.84), 0.34);
			if (roof_kind == 2) {
				entry_color = mix(entry_color, vec3(0.82, 0.88, 0.92), 0.32 * step(2.0, mod(entry.y, 4.0)) * detail);
			}
			surface = mix(surface, entry_color, canopy);
			if (roof_kind == 0) {
				float porch_posts = box_mask(vec2(entry.x, abs(entry.y)), vec2(21.5, 4.5), vec2(0.9), pixel * 0.5);
				surface = mix(surface, vec3(0.84, 0.70, 0.54), detail * porch_posts);
			} else if (roof_kind == 1) {
				float loading_marks = box_mask(vec2(entry.x, abs(entry.y)), vec2(19.5, 7.5), vec2(3.0, 0.45), pixel * 0.5);
				surface = mix(surface, vec3(0.88, 0.76, 0.45), detail * loading_marks);
			}
			float threshold = box_mask(entry, vec2(23.0, 0.0), vec2(1.0, width - 1.0), pixel * 0.5);
			surface = mix(surface, entry_color * 0.65, threshold);
		}
		if (highlighted) {
			float outline_distance = trim;
			if (min(corner.x, corner.y) > 0.0 && square_corner < 0.5) {
				outline_distance = -distance_to_edge;
			}
			float outline = 1.0 - smoothstep(3.0 - aa, 3.0 + aa, outline_distance);
			surface = mix(surface * 1.15, vec3(0.66, 0.88, 1.0), outline);
		}
		COLOR.rgb = surface;
	}
	COLOR.rgb = mix(COLOR.rgb, security_tint.rgb, security_tint.a);
}
