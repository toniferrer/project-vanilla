extends Polygon2D

const Building := preload("res://buildings/building.gd")
const Park := preload("res://buildings/park.gd")
const MODULE_TEXTURES := {
	Building.Kind.CEMETERY: preload("res://buildings/cemetery.png"),
	Building.Kind.PRISON: preload("res://buildings/prison.png"),
	Building.Kind.POLICE_STATION: preload("res://buildings/police_station.png"),
}
const GRID_SPACING := 24.0
const GRID_SNAP_DISTANCE := 6.0
const MODULE_SNAP_DISTANCE := GRID_SPACING * 0.5
const MODULE_SIDES := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
const PREVIEW_OPACITY := 0.45
const BLOCKED_COLOR := Color(0.25, 0.25, 0.25, PREVIEW_OPACITY)

var active := false
var placing_park := false
var kind := Building.Kind.RESIDENTIAL
var turns := 0
var prefer_module_entrance := false
var dragging := false
var drag_origin := Vector2.ZERO
var _drag_end := Vector2i.ZERO
var _drag_locations: Array[Vector2] = []
var _drag_plan_ready := false
var _building_outline: PackedVector2Array
var _entrance: Polygon2D
var _building_material: Material
var _drag_material := CanvasItemMaterial.new()
var _covers_pointer: Callable
var _can_place: Callable
var _can_place_park: Callable
var _parks: Node2D


func configure(
	template: Building, covers_pointer: Callable, can_place: Callable,
	can_place_park: Callable, parks: Node2D
) -> void:
	_building_outline = template.polygon
	polygon = _building_outline
	_building_material = template.material
	material = _building_material
	_drag_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_entrance = template.get_node("Entrance").duplicate() as Polygon2D
	_entrance.color = Color(0.12, 0.19, 0.26)
	_entrance.show()
	add_child(_entrance)
	_covers_pointer = covers_pointer
	_can_place = can_place
	_can_place_park = can_place_park
	_parks = parks


func start(building_kind: Building.Kind) -> void:
	dragging = false
	placing_park = false
	kind = building_kind
	polygon = _current_outline()
	material = null if Building.is_security_module(kind) else _building_material
	_entrance.visible = not Building.is_security_module(kind)
	turns = 0
	prefer_module_entrance = false
	active = true


func start_park() -> void:
	dragging = false
	polygon = PackedVector2Array(Park.OUTLINE)
	active = true
	placing_park = true
	material = null
	_entrance.hide()


func finish() -> void:
	dragging = false
	active = false
	placing_park = false
	material = _building_material
	hide()


func begin_drag(pointer: Vector2) -> void:
	drag_origin = placement_position(pointer)
	dragging = true
	_drag_plan_ready = false


func cancel_drag() -> void:
	dragging = false
	queue_redraw()


func drag_locations(pointer: Vector2, plan: Callable, refresh := false) -> Array[Vector2]:
	var buildings := get_parent() as Node2D
	var map_pointer := buildings.get_global_transform_with_canvas().affine_inverse() * pointer
	var outline := _current_outline()
	var module_size := outline[2] - outline[0]
	var end := Vector2i(((map_pointer - drag_origin) / module_size).round())
	if refresh or not _drag_plan_ready or end != _drag_end:
		_drag_end = end
		_drag_locations = plan.call(drag_origin, module_size, end)
		_drag_plan_ready = true
		queue_redraw()
	return _drag_locations


func pointer_is_on_map(pointer: Vector2) -> bool:
	return get_viewport_rect().has_point(pointer) and not _covers_pointer.call(pointer)


func handle_rotation(event: InputEvent) -> bool:
	if not active or placing_park or Building.is_security_module(kind) \
			or not event is InputEventKey or not event.pressed or event.echo or event.keycode != KEY_R:
		return false
	turns = (turns + 1) % 4
	prefer_module_entrance = true
	_drag_plan_ready = false
	update_preview(get_viewport().get_mouse_position())
	return true


func update_preview(pointer: Vector2) -> void:
	visible = pointer_is_on_map(pointer)
	if not visible:
		return
	if dragging:
		position = drag_origin
		# La selección se dibuja en _draw, sin el polígono ni la puerta individuales.
		if not polygon.is_empty():
			polygon = PackedVector2Array()
		material = _drag_material
		_entrance.hide()
		return
	if polygon.is_empty():
		polygon = _current_outline()
		material = null if placing_park or Building.is_security_module(kind) else _building_material
	_entrance.visible = not placing_park and not Building.is_security_module(kind)
	position = placement_position(pointer)
	if not placing_park:
		_entrance.rotation = turns * PI / 2.0
	var module_color: Color = Park.COLOR if placing_park else Building.COLORS[kind]
	var can_place := _can_place_at(position)
	var preview_texture: Texture2D = MODULE_TEXTURES.get(kind) if can_place and not placing_park else null
	if texture != preview_texture:
		texture = preview_texture
		if texture != null:
			var texture_size := texture.get_size()
			uv = PackedVector2Array([Vector2.ZERO, Vector2(texture_size.x, 0.0),
				texture_size, Vector2(0.0, texture_size.y)])
	if not can_place:
		color = BLOCKED_COLOR
	else:
		color = Color(Color.WHITE if texture != null else module_color, PREVIEW_OPACITY)


func _draw() -> void:
	if not dragging:
		return
	var outline := _current_outline()
	var module_color: Color = Park.COLOR if placing_park else Building.COLORS[kind]
	if _drag_locations.is_empty():
		draw_colored_polygon(outline, BLOCKED_COLOR)
	for location in _drag_locations:
		var footprint := Rect2(location - drag_origin + outline[0], outline[2] - outline[0])
		draw_rect(footprint, Color(module_color, PREVIEW_OPACITY))
		draw_rect(footprint, Color(module_color.lightened(0.35), 0.85), false, 2.0)


func placement_position(pointer: Vector2) -> Vector2:
	var buildings := get_parent() as Node2D
	var map_pointer := buildings.get_global_transform_with_canvas().affine_inverse() * pointer
	if not placing_park and Building.is_security_module(kind):
		var grid := Vector2.ONE * Building.SECURITY_MODULE_SIZE
		return (map_pointer / grid).floor() * grid + grid * 0.5
	var module_parent := _parks if placing_park else buildings
	var module_size := Park.SIZE if placing_park else _building_outline[2] - _building_outline[0]
	var nearest := snap_to_grid(map_pointer)
	var best_distance := MODULE_SNAP_DISTANCE * MODULE_SNAP_DISTANCE
	for module in module_parent.get_children():
		if not placing_park and (not module is Building or module.kind() != kind):
			continue
		var offset: Vector2 = (map_pointer - module.position).abs()
		if offset.x > module_size.x + MODULE_SNAP_DISTANCE or offset.y > module_size.y + MODULE_SNAP_DISTANCE:
			continue
		for side: Vector2 in MODULE_SIDES:
			var candidate: Vector2 = module.position + side * module_size
			var distance := map_pointer.distance_squared_to(candidate)
			if distance < best_distance and _can_place_at(candidate):
				nearest = candidate
				best_distance = distance
	return nearest


func _current_outline() -> PackedVector2Array:
	if placing_park:
		return PackedVector2Array(Park.OUTLINE)
	if Building.is_security_module(kind):
		return Transform2D(0.0, Vector2.ONE * Building.SECURITY_MODULE_SIZE / Building.MODULE_SIZE,
			0.0, Vector2.ZERO) * _building_outline
	return _building_outline


func _can_place_at(location: Vector2) -> bool:
	if placing_park:
		return _can_place_park.call(location)
	return _can_place.call(location, kind, turns, prefer_module_entrance)


static func snap_to_grid(position_on_map: Vector2) -> Vector2:
	var grid_position := position_on_map.snapped(Vector2.ONE * GRID_SPACING)
	if absf(position_on_map.x - grid_position.x) <= GRID_SNAP_DISTANCE:
		position_on_map.x = grid_position.x
	if absf(position_on_map.y - grid_position.y) <= GRID_SNAP_DISTANCE:
		position_on_map.y = grid_position.y
	return position_on_map
