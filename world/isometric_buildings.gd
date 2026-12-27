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
const MODELS := {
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
const INDUSTRIAL_ANIMATED := preload("res://buildings/industrial_isometric/animated.tscn")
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
const BUILD_MODE_ALPHA := 0.5
const PEDESTRIAN_OCCLUSION_CELL := 32.0
const PEDESTRIAN_HALF_WIDTH := 5.0
const PEDESTRIAN_TOP := 13.0
const PEDESTRIAN_BOTTOM := 1.0
# Giro 0: entrada +X (delante a la derecha). Giro 1: +Y (delante a la izquierda).
const VIEW_NAMES := [
	&"View04EntrancePositiveX", &"View01EntrancePositiveY",
	&"View02EntranceNegativeX", &"View03EntranceNegativeY",
]

class ModelViews:
	var textures: Array[Texture2D] = []
	var night_textures: Array[Texture2D] = []
	var offsets: Array[Vector2] = []
	var animation_frames: Array = []
	var animation_offsets: Array[Vector2] = []
	var animation_fps := 6.0
	var sprite_scale: Vector2


class PedestrianOccluder:
	var feet_area: Rect2
	var depth: float


var _models: Dictionary[Building.Kind, Array] = {}
var _tree_views: ModelViews
var _tree_views_b: ModelViews
var _modules: Dictionary[Building, Sprite2D] = {}
var _pedestrian_occluders: Dictionary[Building, PedestrianOccluder] = {}
var _pedestrian_occlusion_cells: Dictionary[Vector2i, Array] = {}
var _pedestrian_texture_bounds: Dictionary[Texture2D, Rect2] = {}
var _night_occupied: Dictionary[Building, bool] = {}
var _industrial_active: Dictionary[Building, bool] = {}
var _animation_time := 0.0
var _animation_frame := 0
var _preview: Array[Sprite2D] = []
var _demolition_targets: Array[Sprite2D] = []
var _build_mode_dim := false
var _overview := false
var _night := false
var _fence_sides: Array[MultiMeshInstance2D] = []
var _highlighted_modules: Dictionary[Building, bool] = {}
var _sprite_material: ShaderMaterial
var _contact_shadow_texture := GradientTexture2D.new()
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
	_contact_shadow_texture.fill = GradientTexture2D.FILL_RADIAL
	_contact_shadow_texture.fill_from = Vector2(0.5, 0.5)
	_contact_shadow_texture.fill_to = Vector2(1.0, 0.5)
	_sprite_material = ShaderMaterial.new()
	_sprite_material.shader = SpriteSecurityTint
	# Las calles son planas en el suelo: se dibujan sobre el terreno y bajo peatones y edificios.
	add_child(streets)
	for kind: Building.Kind in MODELS:
		var scene: PackedScene = MODELS[kind]
		var model := scene.instantiate()
		var diamond: Vector2 = model.get_meta(&"tile_diamond_pixels")
		var security_module := Building.is_security_module(kind)
		var size := Building.SECURITY_MODULE_SIZE if security_module else Building.MODULE_SIZE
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
		if kind == Building.Kind.INDUSTRIAL:
			var animated := INDUSTRIAL_ANIMATED.instantiate()
			_read_animation(animated, view_names, variants[0])
			animated.free()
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


func _process(delta: float) -> void:
	if _industrial_active.is_empty():
		return
	_animation_time += delta
	var variants: Array = _models.get(Building.Kind.INDUSTRIAL, [])
	if variants.is_empty():
		return
	var views: ModelViews = variants[0]
	if views.animation_frames.is_empty():
		return
	var frame_count: int = views.animation_frames[0].size()
	var frame := floori(_animation_time * views.animation_fps) % frame_count
	if frame == _animation_frame:
		return
	_animation_frame = frame
	for module: Building in _industrial_active:
		if _industrial_active[module] and _modules.has(module):
			update_module(module)


func _read_animation(model: Node, view_names: Array, views: ModelViews) -> void:
	var diamond: Vector2 = model.get_meta(&"tile_diamond_pixels")
	var animated_scale := Camera.PROJECTION.x.x * Building.MODULE_SIZE * 2.0 / diamond.x
	if not is_equal_approx(animated_scale, views.sprite_scale.x):
		push_error("La animación industrial y el modelo estático deben compartir escala")
		return
	var frames_by_view: Array = []
	var offsets: Array[Vector2] = []
	var fps := -1.0
	var frame_count := -1
	for view_name in view_names:
		var view := model.get_node_or_null(NodePath(view_name)) as AnimatedSprite2D
		if view == null or view.sprite_frames == null or not view.sprite_frames.has_animation(&"default"):
			return
		var frames := view.sprite_frames
		var count := frames.get_frame_count(&"default")
		var view_fps := frames.get_animation_speed(&"default")
		if count <= 0 or (frame_count >= 0 and count != frame_count):
			return
		if fps >= 0.0 and not is_equal_approx(fps, view_fps):
			return
		frame_count = count
		fps = view_fps
		var textures: Array[Texture2D] = []
		for index in count:
			textures.append(frames.get_frame_texture(&"default", index))
		frames_by_view.append(textures)
		offsets.append(view.offset)
	if frames_by_view.size() == views.textures.size():
		views.animation_frames = frames_by_view
		views.animation_offsets = offsets
		views.animation_fps = fps


func _read_views(model: Node, view_names: Array, sprite_scale: float) -> ModelViews:
	var views := ModelViews.new()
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
			_add_contact_shadow(sprite, Vector2(20.0, 12.0), 2.0)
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
	if not _modules.has(module) or _industrial_active.get(module, false) == active:
		return
	_industrial_active[module] = active
	# La ocupación del servicio industrial también indica si hay personas dentro
	# para seleccionar la textura nocturna sin esperar al refresco periódico.
	_night_occupied[module] = active
	update_module(module)


func add_module(module: Building) -> void:
	if not supports(module.kind()):
		return
	var sprite := _new_sprite()
	_modules[module] = sprite
	module.self_modulate.a = 1.0 if _overview else 0.0
	sprite.visible = not _overview
	_apply_build_mode_dim(sprite)
	update_module(module)
	var footprint_width := Building.module_footprint(Vector2.ZERO, module.kind()).size.x
	var footprint_scale := footprint_width / Building.MODULE_SIZE
	_add_contact_shadow(sprite, Vector2(86.0, 51.0) * footprint_scale, 3.0 * footprint_scale)


func _add_contact_shadow(sprite: Sprite2D, projected_size: Vector2, offset_y: float) -> void:
	var shadow := Sprite2D.new()
	shadow.texture = _contact_shadow_texture
	shadow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	shadow.position = Vector2(0.0, offset_y) / sprite.scale
	shadow.scale = projected_size / _contact_shadow_texture.get_size() / sprite.scale
	# Sobre el terreno y debajo de los módulos y peatones, con el mismo anclaje.
	shadow.z_index = -1
	sprite.add_child(shadow)


func update_module(module: Building) -> void:
	if _modules.has(module):
		var use_night: bool = _night and _night_occupied.get(module, false)
		var use_animation: bool = module.kind() == Building.Kind.INDUSTRIAL \
			and _industrial_active.get(module, false) and not use_night
		_set_view(_modules[module], _views_for(module.kind(), module.variant),
			module.global_position, module.entrance_turns, use_night, use_animation)
		_update_pedestrian_occluder(module, _modules[module], use_animation)


func remove_module(module: Building) -> void:
	var sprite: Sprite2D = _modules.get(module)
	_night_occupied.erase(module)
	_industrial_active.erase(module)
	if sprite != null:
		_remove_pedestrian_occluder(module)
		_modules.erase(module)
		_highlighted_modules.erase(module)
		remove_child(sprite)
		sprite.queue_free()


func pedestrian_foreground_depth(feet: Vector2) -> float:
	var candidates: Variant = _pedestrian_occlusion_cells.get(_pedestrian_occlusion_cell(feet))
	var depth := -INF
	if candidates != null:
		for occluder: PedestrianOccluder in candidates:
			if occluder.depth > depth and occluder.depth < feet.y and occluder.feet_area.has_point(feet):
				depth = occluder.depth
	return depth


func _update_pedestrian_occluder(module: Building, sprite: Sprite2D, animated: bool) -> void:
	var rect := sprite.get_rect()
	if not animated:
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
	var previous: PedestrianOccluder = _pedestrian_occluders.get(module)
	if previous != null and previous.feet_area == area and previous.depth == sprite.position.y:
		return
	_remove_pedestrian_occluder(module)
	var occluder := PedestrianOccluder.new()
	occluder.feet_area = area
	occluder.depth = sprite.position.y
	_pedestrian_occluders[module] = occluder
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
	sprite.centered = false
	sprite.material = _sprite_material
	add_child(sprite)
	return sprite


func _set_view(sprite: Sprite2D, model: ModelViews, location: Vector2, turns: int, night := false, animated := false) -> void:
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
	if animated and not model.animation_frames.is_empty():
		var frames: Array = model.animation_frames[view]
		sprite.texture = frames[posmod(_animation_frame, frames.size())]
		sprite.offset = model.animation_offsets[view]
