extends Node2D

const Building := preload("res://buildings/building.gd")
const Camera := preload("res://world/map_camera.gd")
const Park := preload("res://buildings/park.gd")
const StreetLayer := preload("res://world/transport/cobblestone_layer.gd")
const SpriteSecurityTint := preload("res://world/sprite_security_tint.gdshader")
const PARK_TREE := preload("res://buildings/park_tree/tree.tscn")
const PARK_TREE_B := preload("res://buildings/park_tree_b/tree.tscn")
const PARK_TREE_VIEWS := [&"View01", &"View02", &"View03", &"View04"]
const PARK_TILE_METERS := 8.0
# Boca de la chimenea en píxeles, en el orden de VIEW_NAMES (04, 01, 02, 03).
const STACK_PIXELS := [Vector2(178, 22), Vector2(292, 47), Vector2(182, 94), Vector2(68, 22)]
const MODELS := {
	Building.Kind.SOCIAL_HOUSING: preload("res://buildings/social_housing_isometric/building.tscn"),
	Building.Kind.INFORMAL_HOME: preload("res://buildings/informal_home_isometric/building.tscn"),
	Building.Kind.RESIDENTIAL: preload("res://buildings/residential_isometric/building.tscn"),
	Building.Kind.LOW_DENSITY_RESIDENTIAL: preload("res://buildings/low_density_residential_isometric/building.tscn"),
	Building.Kind.HIGH_DENSITY_RESIDENTIAL: preload("res://buildings/high_density_residential_isometric_a/building.tscn"),
	Building.Kind.COMMERCIAL: preload("res://buildings/commercial_isometric/building.tscn"),
	Building.Kind.INDUSTRIAL: preload("res://buildings/industrial_isometric/building.tscn"),
	Building.Kind.CEMETERY: preload("res://buildings/cemetery_isometric/building.tscn"),
	Building.Kind.POLICE_STATION: preload("res://buildings/police_station_isometric/building.tscn"),
	Building.Kind.CENTRAL_BANK: preload("res://buildings/central_bank_isometric/building.tscn"),
	Building.Kind.GOVERNMENT_HOUSE: preload("res://buildings/government_house_isometric/building.tscn"),
	Building.Kind.PRISON: preload("res://buildings/prison_isometric/building.tscn"),
	Building.Kind.SECURITY_FENCE: preload("res://buildings/security_fence_isometric/building.tscn"),
	Building.Kind.SECURITY_LIGHT: preload("res://buildings/security_light_isometric/building.tscn"),
	Building.Kind.SECURITY_CAMERA: preload("res://buildings/security_camera_isometric/building.tscn"),
}
# Variantes visuales adicionales por tipo de módulo. La vivienda unifamiliar
# sortea entre el modelo original, el modelo con seto perimetral y la casa en L
# con garaje. El edificio residencial sortea entre el modelo original y estas
# dos variantes: fachada verde y fachada blanca, ambas con tejado a cuatro aguas.
const MODEL_VARIANTS := {
	Building.Kind.RESIDENTIAL: [
		preload("res://buildings/residential_isometric_b/building.tscn"),
		preload("res://buildings/residential_isometric_c/building.tscn"),
	],
	Building.Kind.LOW_DENSITY_RESIDENTIAL: [
		preload("res://buildings/low_density_residential_isometric_b/building.tscn"),
		preload("res://buildings/low_density_residential_isometric_c/building.tscn"),
	],
}
const SECURITY_VIEWS := [&"View01", &"View02", &"View03", &"View04"]
const BUILD_MODE_ALPHA := 0.65
const PEDESTRIAN_OCCLUSION_CELL := 32.0
const PEDESTRIAN_HALF_WIDTH := 5.0
const PEDESTRIAN_TOP := 13.0
const PEDESTRIAN_BOTTOM := 1.0
# Giro 0: entrada +X (delante a la derecha). Giro 1: +Y (delante a la izquierda).
const VIEW_NAMES := [
	&"View04EntrancePositiveX", &"View01EntrancePositiveY",
	&"View02EntranceNegativeX", &"View03EntranceNegativeY",
]

# Elipses interiores de cubierta (centro y radios sobre una vista de 160 × 160).
# Orden VIEW_NAMES. Sin entrada no se aplica ningún efecto de fachada ni musgo.
const ROOF_PATCHES := {
	"central_bank_isometric": [Vector4(60,42,30,18), Vector4(100,42,30,18), Vector4(60,42,30,18), Vector4(100,42,30,18)],
	"commercial_isometric": [Vector4(83,60,17,10), Vector4(55,51,14,9), Vector4(73,39,13,9), Vector4(106,43,11,6)],
	"government_house_isometric": [Vector4(96,48,11,5), Vector4(57,45,11,5), Vector4(53,37,9,5), Vector4(106,40,9,5)],
	"high_density_residential_isometric_a": [Vector4(73,8,17,1.9), Vector4(52,6.7,17,1.8), Vector4(79,5,16,1.8), Vector4(112,6.6,15,1.8)],
	"industrial_isometric": [Vector4(73,49,17,9), Vector4(72,36,17,8), Vector4(82,26,13,7), Vector4(93,33,15,8)],
	"low_density_residential_isometric": [Vector4(47,51,16,15), Vector4(116,51,15,15), Vector4(74,54,15,16), Vector4(86,55,14,16)],
	"low_density_residential_isometric_b": [Vector4(50,52,16,13), Vector4(83,45,17,11), Vector4(87,45,16,11), Vector4(96,56,12,10)],
	"low_density_residential_isometric_c": [Vector4(52,51,16,13), Vector4(85,45,17,11), Vector4(85,48,16,11), Vector4(96,56,12,10)],
	"police_station_isometric": [Vector4(65,42,23,13), Vector4(99,41,23,14), Vector4(92,50,24,14), Vector4(68,53,24,13)],
	"prison_isometric": [Vector4(91,80,14,8), Vector4(66,78,13,8), Vector4(75,58,14,8), Vector4(87,58,14,8)],
	"residential_isometric": [Vector4(80,39,19,10), Vector4(106,37,15,8), Vector4(79,40,18,10), Vector4(103,36,13,7)],
	"residential_isometric_b": [Vector4(90,22,12,6), Vector4(112,35,13,7), Vector4(82,44,14,7), Vector4(59,42,13,7)],
	"residential_isometric_c": [Vector4(60,38,10,5), Vector4(99,49,9,5), Vector4(87,40,8,5), Vector4(85,41,9,5)],
}

class ModelViews:
	var roof_patches: Array = []
	var textures: Array[Texture2D] = []
	var night_textures: Array[Texture2D] = []
	var offsets: Array[Vector2] = []
	var sprite_scale: Vector2


class PedestrianOccluder:
	var feet_area: Rect2
	var footprint: Rect2
	var depth: float


var _models: Dictionary[Building.Kind, Array] = {}
var _tree_views: ModelViews
var _tree_views_b: ModelViews
var _modules: Dictionary[Building, Sprite2D] = {}
var pedestrian_occlusion_revision := 0
var _pedestrian_occluders: Dictionary[Building, PedestrianOccluder] = {}
var _pedestrian_occlusion_cells: Dictionary[Vector2i, Array] = {}
var _pedestrian_texture_bounds: Dictionary[Texture2D, Rect2] = {}
var _night_occupied: Dictionary[Building, bool] = {}
var _preview: Array[Sprite2D] = []
var _demolition_targets: Array[Sprite2D] = []
var _build_mode_dim := false
var _overview := false
var _night := false
var _fence_sides: Array[MultiMeshInstance2D] = []
var _highlighted_modules: Dictionary[Building, bool] = {}
var _sprite_material: ShaderMaterial
var _lit_materials: Dictionary[Texture2D, ShaderMaterial] = {}
var _steam_material := ShaderMaterial.new()
var _stacks: Dictionary[Building, Polygon2D] = {}
var _contact_shadow_texture := GradientTexture2D.new()
var _solar := ShaderMaterial.new()
var _tree_solar := ShaderMaterial.new()
var streets := StreetLayer.new()
@onready var _park_trees := Node2D.new()


func _ready() -> void:
	transform = Camera.UNPROJECT
	y_sort_enabled = true
	var shadow_gradient := Gradient.new()
	shadow_gradient.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
	shadow_gradient.colors = PackedColorArray([
		Color(0.11, 0.12, 0.10, 0.40),
		Color(0.11, 0.12, 0.10, 0.30),
		Color(0.11, 0.12, 0.10, 0.0),
	])
	_contact_shadow_texture.gradient = shadow_gradient
	_solar.shader = preload("res://world/solar_shadow.gdshader")
	_tree_solar.shader = _solar.shader
	_tree_solar.set_shader_parameter(&"tree", true)
	_contact_shadow_texture.fill = GradientTexture2D.FILL_RADIAL
	_contact_shadow_texture.fill_from = Vector2(0.5, 0.5)
	_contact_shadow_texture.fill_to = Vector2(1.0, 0.5)
	_sprite_material = ShaderMaterial.new()
	_sprite_material.shader = SpriteSecurityTint
	_steam_material.shader = preload("res://world/industrial_steam.gdshader")
	# Las calles son planas en el suelo: se dibujan sobre el terreno y bajo peatones y edificios.
	add_child(streets)
	for kind: Building.Kind in MODELS:
		var scene: PackedScene = MODELS[kind]
		var model := scene.instantiate()
		var diamond: Vector2 = model.get_meta(&"tile_diamond_pixels")
		var security_module := Building.is_security_module(kind)
		var size := Building.module_size(kind)
		var view_names := SECURITY_VIEWS if security_module else VIEW_NAMES
		var sprite_scale := Camera.PROJECTION.x.x * size * 2.0 / diamond.x
		var variants: Array = [_read_views(model, view_names, sprite_scale)]
		model.free()
		for variant_scene: PackedScene in MODEL_VARIANTS.get(kind, []):
			var variant := variant_scene.instantiate()
			var variant_diamond: Vector2 = variant.get_meta(&"tile_diamond_pixels")
			var variant_scale := Camera.PROJECTION.x.x * size * 2.0 / variant_diamond.x
			variants.append(_read_views(variant, view_names, variant_scale))
			variant.free()
		_models[kind] = variants
	var tree := PARK_TREE.instantiate()
	var pixels_per_meter: float = tree.get_meta(&"reference_pixels_per_meter")
	_tree_views = _read_views(tree, PARK_TREE_VIEWS, Park.SIZE.x / PARK_TILE_METERS / pixels_per_meter)
	tree.free()
	var tree_b := PARK_TREE_B.instantiate()
	var pixels_per_meter_b: float = tree_b.get_meta(&"reference_pixels_per_meter")
	_tree_views_b = _read_views(tree_b, PARK_TREE_VIEWS, Park.SIZE.x / PARK_TILE_METERS / pixels_per_meter_b)
	tree_b.free()
	_park_trees.y_sort_enabled = true
	add_child(_park_trees)


func _read_views(model: Node, view_names: Array, sprite_scale: float) -> ModelViews:
	var views := ModelViews.new()
	views.roof_patches = ROOF_PATCHES.get(model.scene_file_path.get_base_dir().get_file(), [])
	views.sprite_scale = Vector2.ONE * sprite_scale
	for view_name in view_names:
		var view := model.get_node(NodePath(view_name)) as Sprite2D
		views.textures.append(view.texture)
		views.offsets.append(view.offset)
		var night_view := model.get_node_or_null(NodePath(String(view_name) + "Night")) as Sprite2D
		if night_view != null:
			views.night_textures.append(night_view.texture)
	# Si faltara alguna vista nocturna, se usan las diurnas en todas las orientaciones.
	if views.night_textures.size() != views.textures.size():
		views.night_textures.clear()
	return views


# La variante visual se sortea al seleccionar el edificio en Construir, antes de
# mostrar la vista previa, y se conserva en cada módulo: no depende de la casilla.
func _views_for(kind: Building.Kind, variant: int) -> ModelViews:
	var variants: Array = _models[kind]
	return variants[posmod(variant, variants.size())]


func update_park_trees(parks: Array[Node]) -> void:
	for sprite in _park_trees.get_children():
		_park_trees.remove_child(sprite)
		sprite.queue_free()
	for park: Park in parks:
		for index in park.trees.size():
			var sprite := Sprite2D.new()
			sprite.centered = false
			# La variante codifica modelo (0 = park_tree, 1 = park_tree_b) y orientación.
			var variant := park.tree_variants[index]
			var views := _tree_views_b if variant >= 4 else _tree_views
			_set_view(sprite, views, park.trees[index], variant % 4)
			_add_contact_shadow(sprite, Vector2(20.0, 12.0), 2.0, true)
			_park_trees.add_child(sprite)


func update_park_tree_visibility(is_bare: Callable) -> void:
	var unproject := Camera.PROJECTION.affine_inverse()
	for sprite: Sprite2D in _park_trees.get_children():
		sprite.visible = not is_bare.call(unproject * sprite.position)


func set_park_trees_visible(enabled: bool) -> void:
	_park_trees.visible = enabled


func draw_courtyard_tree_shadow(layer: Node2D, center: Vector2) -> void:
	layer.draw_texture_rect(_contact_shadow_texture,
		Rect2(center - Vector2(8.0, 7.0), Vector2(18.0, 18.0)), false)


# En la vista general (zoom <= 0.5) se ocultan los sprites PNG y se muestran
# los Polygon2D subyacentes con su color plano por tipo de edificio.
func set_overview(enabled: bool) -> void:
	if _overview == enabled:
		return
	_overview = enabled
	for module in _modules:
		module.self_modulate.a = 1.0 if enabled else 0.0
	for sprite in _modules.values():
		sprite.visible = not enabled
	_park_trees.visible = not enabled
	for fence in _fence_sides:
		fence.visible = not enabled
	streets.set_overview(enabled)


# En el modo Construir los módulos ya colocados se dibujan semitransparentes
# para poder ver lo que queda detrás al colocar algo nuevo.
func set_build_mode_dim(enabled: bool) -> void:
	_build_mode_dim = enabled
	for sprite in _modules.values():
		_apply_build_mode_dim(sprite)


func _apply_build_mode_dim(sprite: Sprite2D) -> void:
	sprite.modulate.a = BUILD_MODE_ALPHA if _build_mode_dim else 1.0


func _dim_alpha() -> float:
	return BUILD_MODE_ALPHA if _build_mode_dim else 1.0


func add_boundary_fence(map_bounds: Rect2, gate_x: float) -> void:
	var spacing := Building.SECURITY_MODULE_SIZE
	var boundary := map_bounds.grow(-spacing * 0.5)
	for side in 4:
		var start := boundary.position
		var along := Vector2.RIGHT if side < 2 else Vector2.DOWN
		if side == 1:
			start.y = boundary.end.y
		elif side == 3:
			start.x = boundary.end.x
		var length := boundary.size.dot(along)
		var positions := PackedVector2Array()
		for index in floori(length / spacing):
			var center := start + along * (index + 0.5) * spacing
			if side == 0 and absf(center.x - gate_x) <= 2.0 * spacing:
				continue
			positions.append(Camera.PROJECTION * center)
		_add_fence_side(positions, 0 if side < 2 else 1)


func _add_fence_side(positions: PackedVector2Array, view: int) -> void:
	var model: ModelViews = _models[Building.Kind.SECURITY_FENCE][0]
	var texture := model.textures[view]
	var quad := QuadMesh.new()
	quad.size = texture.get_size() * model.sprite_scale
	var center_offset := model.offsets[view] * model.sprite_scale + quad.size * 0.5
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_2D
	mesh.mesh = quad
	mesh.instance_count = positions.size()
	for index in positions.size():
		# La malla QuadMesh trae el eje vertical de sus UV invertido para el lienzo 2D.
		var placement := Transform2D(Vector2.RIGHT, Vector2.UP, positions[index] + center_offset)
		mesh.set_instance_transform_2d(index, placement)
	var side := MultiMeshInstance2D.new()
	side.z_index = -1
	side.multimesh = mesh
	side.texture = texture
	add_child(side)
	_fence_sides.append(side)


static func supports(kind: Building.Kind) -> bool:
	return MODELS.has(kind)


static func variant_count(kind: Building.Kind) -> int:
	return 1 + MODEL_VARIANTS.get(kind, []).size()


func module_texture(module: Building) -> Texture2D:
	var sprite: Sprite2D = _modules.get(module)
	return sprite.texture if sprite != null else null


func has_night_views(module: Building) -> bool:
	return _models.has(module.kind()) and not _views_for(module.kind(), module.variant).night_textures.is_empty()


func set_night(enabled: bool) -> void:
	if _night == enabled:
		return
	_night = enabled
	for module: Building in _modules:
		update_module(module)


func set_module_night_occupied(module: Building, occupied: bool) -> void:
	if not _modules.has(module) or _night_occupied.get(module, false) == occupied:
		return
	_night_occupied[module] = occupied
	update_module(module)


func set_module_industrial_active(module: Building, active: bool) -> void:
	if not _modules.has(module):
		return
	_stacks[module].visible = active
	set_module_night_occupied(module, active)


func set_steam_time(seconds: float) -> void:
	if not _stacks.is_empty() and not _overview:
		_steam_material.set_shader_parameter(&"seconds", seconds)


func add_module(module: Building) -> void:
	if not supports(module.kind()):
		return
	var sprite := _new_sprite()
	_modules[module] = sprite
	sprite.set_instance_shader_parameter(&"construction_day", float(module.construction_day))
	module.self_modulate.a = 1.0 if _overview else 0.0
	sprite.visible = not _overview
	_apply_build_mode_dim(sprite)
	update_module(module)
	var footprint_width := Building.module_footprint(Vector2.ZERO, module.kind()).size.x
	var footprint_scale := footprint_width / Building.MODULE_SIZE
	_add_contact_shadow(sprite, Vector2(86.0, 51.0) * footprint_scale, 3.0 * footprint_scale)
	if module.kind() == Building.Kind.INDUSTRIAL:
		var steam := Polygon2D.new()
		steam.polygon = PackedVector2Array([Vector2(-56, -212), Vector2(160, -212),
			Vector2(160, 4), Vector2(-56, 4)])
		steam.material = _steam_material
		steam.set_instance_shader_parameter(&"phase", fposmod(module.global_position.dot(Vector2(0.137, 0.317)), 1.0))
		steam.visible = false
		steam.position = sprite.offset + STACK_PIXELS[posmod(module.entrance_turns, 4)]
		sprite.add_child(steam)
		_stacks[module] = steam


func set_sun(sun: Vector3) -> void:
	_solar.set_shader_parameter(&"sun", sun)
	_tree_solar.set_shader_parameter(&"sun", sun)


func _add_contact_shadow(sprite: Sprite2D, projected_size: Vector2, offset_y: float, tree := false) -> void:
	var shadow := Sprite2D.new()
	shadow.material = _tree_solar if tree else _solar
	shadow.texture = _contact_shadow_texture
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	shadow.position = Vector2(0.0, offset_y) / sprite.scale
	shadow.scale = 4.0 * projected_size / _contact_shadow_texture.get_size() / sprite.scale
	# Sobre el terreno y debajo de los módulos y peatones, con el mismo anclaje.
	shadow.z_index = -1
	sprite.add_child(shadow)


func update_module(module: Building) -> void:
	if _modules.has(module):
		var use_night: bool = _night and _night_occupied.get(module, false)
		var sprite := _modules[module]
		var views := _views_for(module.kind(), module.variant)
		_set_view(sprite, views, module.global_position, module.entrance_turns, use_night)
		var view := posmod(module.entrance_turns, views.textures.size())
		if _stacks.has(module):
			_stacks[module].position = sprite.offset + STACK_PIXELS[view]
		var lit := use_night and not views.night_textures.is_empty()
		if lit and not _lit_materials.has(sprite.texture):
			var material := ShaderMaterial.new()
			material.shader = SpriteSecurityTint
			material.set_shader_parameter(&"day_view", views.textures[view])
			material.set_shader_parameter(&"lit", true)
			_lit_materials[sprite.texture] = material
		sprite.material = _lit_materials[sprite.texture] if lit else _sprite_material
		if sprite.get_child_count() > 0:
			var spill := 0.45 if module.kind() == Building.Kind.INDUSTRIAL else 1.0
			sprite.get_child(0).set_instance_shader_parameter(&"spill", spill if lit else 0.0)
		_update_pedestrian_occluder(module, _modules[module])


func remove_module(module: Building) -> void:
	var sprite: Sprite2D = _modules.get(module)
	_night_occupied.erase(module)
	_stacks.erase(module)
	if sprite != null:
		_remove_pedestrian_occluder(module)
		_modules.erase(module)
		_highlighted_modules.erase(module)
		remove_child(sprite)
		sprite.queue_free()


func pedestrian_step_may_be_in_foreground(start: Vector2, end: Vector2) -> bool:
	var projected_start := Camera.PROJECTION * start
	var projected_end := Camera.PROJECTION * end
	var sweep := Rect2(projected_start, projected_end - projected_start).abs()
	var frontmost := start.max(end)
	var first := _pedestrian_occlusion_cell(sweep.position)
	var last := _pedestrian_occlusion_cell(sweep.end)
	if first == last:
		return _pedestrian_cell_may_occlude(first, sweep, frontmost)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			if _pedestrian_cell_may_occlude(Vector2i(x, y), sweep, frontmost):
				return true
	return false


func _pedestrian_cell_may_occlude(cell: Vector2i, sweep: Rect2, frontmost: Vector2) -> bool:
	var candidates: Variant = _pedestrian_occlusion_cells.get(cell)
	if candidates != null:
		for occluder: PedestrianOccluder in candidates:
			var front := occluder.footprint.end
			if (frontmost.x >= front.x or frontmost.y >= front.y) and occluder.feet_area.intersects(sweep, true):
				return true
	return false


func pedestrian_foreground_depth(feet: Vector2, projected_feet: Vector2) -> float:
	var candidates: Variant = _pedestrian_occlusion_cells.get(_pedestrian_occlusion_cell(projected_feet))
	var depth := -INF
	if candidates != null:
		for occluder: PedestrianOccluder in candidates:
			if occluder.depth <= depth or not occluder.feet_area.has_point(projected_feet):
				continue
			# En el suelo, +X y +Y son las dos fachadas que miran a la cámara.
			var front := occluder.footprint.end
			if feet.x >= front.x or feet.y >= front.y:
				depth = occluder.depth
	return depth


func _update_pedestrian_occluder(module: Building, sprite: Sprite2D) -> void:
	var rect := sprite.get_rect()
	if not _pedestrian_texture_bounds.has(sprite.texture):
		var image := sprite.texture.get_image()
		var used := image.get_used_rect() if image != null and not image.is_compressed() else Rect2i()
		_pedestrian_texture_bounds[sprite.texture] = Rect2(used) if used.has_area() else Rect2(Vector2.ZERO, rect.size)
	var opaque := _pedestrian_texture_bounds[sprite.texture]
	rect = Rect2(rect.position + opaque.position, opaque.size)
	var area := sprite.transform * rect
	# Indexa dónde pueden estar los pies para que el cuerpo se cruce con el sprite.
	area.position -= Vector2(PEDESTRIAN_HALF_WIDTH, PEDESTRIAN_BOTTOM)
	area.size += Vector2(2.0 * PEDESTRIAN_HALF_WIDTH, PEDESTRIAN_TOP + PEDESTRIAN_BOTTOM)
	var footprint := Building.module_footprint(module.global_position, module.kind())
	var previous: PedestrianOccluder = _pedestrian_occluders.get(module)
	if previous != null and previous.feet_area == area and previous.footprint == footprint:
		return
	_remove_pedestrian_occluder(module)
	var occluder := PedestrianOccluder.new()
	occluder.feet_area = area
	occluder.footprint = footprint
	occluder.depth = sprite.position.y
	_pedestrian_occluders[module] = occluder
	pedestrian_occlusion_revision += 1
	var first := _pedestrian_occlusion_cell(area.position)
	var last := _pedestrian_occlusion_cell(area.end)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, y)
			if not _pedestrian_occlusion_cells.has(key):
				_pedestrian_occlusion_cells[key] = []
			_pedestrian_occlusion_cells[key].append(occluder)


func _remove_pedestrian_occluder(module: Building) -> void:
	var occluder: PedestrianOccluder = _pedestrian_occluders.get(module)
	if occluder == null:
		return
	var first := _pedestrian_occlusion_cell(occluder.feet_area.position)
	var last := _pedestrian_occlusion_cell(occluder.feet_area.end)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, y)
			var cell := _pedestrian_occlusion_cells[key]
			cell.erase(occluder)
			if cell.is_empty():
				_pedestrian_occlusion_cells.erase(key)
	_pedestrian_occluders.erase(module)
	pedestrian_occlusion_revision += 1


static func _pedestrian_occlusion_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / PEDESTRIAN_OCCLUSION_CELL).floor())


func set_highlighted(module: Building, highlighted: bool) -> void:
	_highlighted_modules[module] = highlighted
	_update_sprite_self_modulate(module)


# Aplica el tinte de seguridad al sprite isométrico via instance uniform del
# shader. En la vista normal los Polygon2D están ocultos, así que el tinte
# debe aplicarse al sprite visible.
func set_security_tint(module: Building, color: Color) -> void:
	var sprite: Sprite2D = _modules.get(module)
	if sprite != null:
		sprite.set_instance_shader_parameter(&"security_tint", color)


func clear_security_tints() -> void:
	for sprite in _modules.values():
		sprite.set_instance_shader_parameter(&"security_tint", Color(1.0, 1.0, 1.0, 0.0))


func set_pollution_tint(module: Building, color: Color) -> void:
	var sprite: Sprite2D = _modules.get(module)
	if sprite != null:
		sprite.set_instance_shader_parameter(&"pollution_tint", color)


func clear_pollution_tints() -> void:
	for sprite in _modules.values():
		sprite.set_instance_shader_parameter(&"pollution_tint", Color(1.0, 1.0, 1.0, 0.0))


func _update_sprite_self_modulate(module: Building) -> void:
	var sprite: Sprite2D = _modules.get(module)
	if sprite == null:
		return
	sprite.self_modulate = Color(0.75, 0.93, 1.25) if _highlighted_modules.get(module, false) else Color.WHITE


func set_demolition_targets(targets: Array[Node2D]) -> void:
	streets.set_demolition_targets(targets)
	for sprite in _demolition_targets:
		if is_instance_valid(sprite):
			sprite.modulate = Color(1.0, 1.0, 1.0, _dim_alpha())
	_demolition_targets.clear()
	for target in targets:
		if not target is Building:
			continue
		var sprite: Sprite2D = _modules.get(target)
		if sprite != null:
			sprite.modulate = Color(1.0, 0.38, 0.38, _dim_alpha())
			_demolition_targets.append(sprite)


func module_at(world_point: Vector2) -> Building:
	var point := Camera.PROJECTION * world_point
	var closest: Building
	var depth := -INF
	for module in _modules:
		var sprite := _modules[module]
		if sprite.position.y < depth:
			continue
		var pixel := (point - sprite.position) / sprite.scale
		if sprite.get_rect().has_point(pixel) and sprite.is_pixel_opaque(pixel):
			closest = module
			depth = sprite.position.y
	return closest


func show_preview(kind: Building.Kind, locations: Array[Vector2], turns: int, allowed: bool, variant: int) -> void:
	while _preview.size() > locations.size():
		var sprite: Sprite2D = _preview.pop_back()
		remove_child(sprite)
		sprite.queue_free()
	for index in locations.size():
		if index == _preview.size():
			_preview.append(_new_sprite())
		var sprite := _preview[index]
		_set_view(sprite, _views_for(kind, variant), locations[index], turns)
		sprite.self_modulate = Color(1.0, 1.0, 1.0, 0.55) if allowed else Color(1.0, 0.45, 0.45, 0.5)


func _new_sprite() -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sprite.centered = false
	sprite.material = _sprite_material
	add_child(sprite)
	return sprite


func _set_view(sprite: Sprite2D, model: ModelViews, location: Vector2, turns: int, night := false) -> void:
	var view := posmod(turns, model.textures.size())
	sprite.position = Camera.PROJECTION * location
	if sprite.scale != model.sprite_scale and sprite.get_child_count() > 0:
		var shadow := sprite.get_child(0) as Sprite2D
		var scale_ratio := sprite.scale / model.sprite_scale
		shadow.position *= scale_ratio
		shadow.scale *= scale_ratio
	sprite.scale = model.sprite_scale
	sprite.texture = model.night_textures[view] if night and not model.night_textures.is_empty() else model.textures[view]
	sprite.offset = model.offsets[view]
	if sprite.material != null:
		# La matriz de dibujo puede incluir la cámara. La semilla debe ser del mundo.
		sprite.set_instance_shader_parameter(&"module_position", location)
		sprite.set_instance_shader_parameter(&"roof_patch",
			Vector4.ZERO if model.roof_patches.is_empty() else model.roof_patches[view])
