extends Polygon2D

const Building := preload("res://buildings/building.gd")
const IsometricBuildings := preload("res://world/isometric_buildings.gd")
const Park := preload("res://buildings/park.gd")
const CobblestoneStreet := preload("res://world/transport/cobblestone_street.gd")
const PollutionManager := preload("res://pollution/pollution_manager.gd")
const GRID_SPACING := 24.0
const GRID_SNAP_DISTANCE := 6.0
const MODULE_SNAP_DISTANCE := GRID_SPACING * 0.5
const MODULE_SIDES := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
const PREVIEW_OPACITY := 0.45
const BLOCKED_COLOR := Color(0.25, 0.25, 0.25, PREVIEW_OPACITY)
const POLLUTION_PREVIEW_COLOR := Color(0.651, 0.173, 0.133, 0.15)
const POLLUTION_PREVIEW_BORDER := Color(0.651, 0.173, 0.133, 0.4)

var active := false
var placing_park := false
var placing_street := false
var pedestrian_street := false
var kind := Building.Kind.RESIDENTIAL
var turns := 0
var variant := 0
var prefer_module_entrance := false
var dragging := false
var drag_origin := Vector2.ZERO
var _drag_end := Vector2.ZERO
var _drag_locations: Array[Vector2] = []
var _drag_plan_ready := false
var _building_outline: PackedVector2Array
var _entrance: Polygon2D
var _building_material: Material
var _drag_material := CanvasItemMaterial.new()
var _covers_pointer: Callable
var _can_place: Callable
var _can_place_park: Callable
var _can_place_street: Callable
var _border_street_center: Vector2
var _parks: Node2D
var _isometric: IsometricBuildings
var _pollution_preview: Node2D


func configure(
	template: Building, covers_pointer: Callable, can_place: Callable,
	can_place_park: Callable, parks: Node2D, can_place_street: Callable,
	isometric: IsometricBuildings, border_street_center: Vector2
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
	_can_place_street = can_place_street
	_border_street_center = border_street_center
	_parks = parks
	_isometric = isometric
	_pollution_preview = Node2D.new()
	_pollution_preview.name = "PollutionPreview"
	var unshaded := CanvasItemMaterial.new()
	unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	_pollution_preview.material = unshaded
	_pollution_preview.draw.connect(_draw_pollution_preview)
	_pollution_preview.hide()
	add_child(_pollution_preview)


func start(building_kind: Building.Kind) -> void:
	dragging = false
	placing_park = false
	placing_street = false
	kind = building_kind
	# La variante visual se sortea al seleccionar el edificio, antes de mostrar
	# la vista previa, y no depende de la casilla donde se coloca.
	variant = randi() % IsometricBuildings.variant_count(building_kind)
	polygon = _current_outline()
	material = null if Building.is_security_module(kind) else _building_material
	_entrance.visible = not Building.is_security_module(kind)
	turns = 0
	prefer_module_entrance = false
	active = true
	_update_pollution_preview()


func start_park() -> void:
	dragging = false
	placing_street = false
	polygon = PackedVector2Array(Park.OUTLINE)
	active = true
	placing_park = true
	material = null
	_entrance.hide()
	_update_pollution_preview()


func start_street(pedestrian := false) -> void:
	pedestrian_street = pedestrian
	dragging = false
	placing_park = false
	polygon = PackedVector2Array(CobblestoneStreet.OUTLINE)
	active = true
	placing_street = true
	material = null
	_entrance.hide()
	turns = 0
	prefer_module_entrance = false
	_update_pollution_preview()


func finish() -> void:
	dragging = false
	active = false
	placing_park = false
	placing_street = false
	material = _building_material
	_isometric.show_preview(kind, [], turns, false, variant)
	_isometric.streets.show_preview([], false)
	_update_pollution_preview()
	hide()


func begin_drag(pointer: Vector2) -> void:
	drag_origin = placement_position(pointer)
	dragging = true
	_drag_plan_ready = false


func cancel_drag() -> void:
	dragging = false
	_isometric.show_preview(kind, [], turns, false, variant)
	_isometric.streets.show_preview([], false)
	_update_pollution_preview()
	queue_redraw()


func drag_locations(pointer: Vector2, plan: Callable, refresh := false) -> Array[Vector2]:
	var buildings := get_parent() as Node2D
	var map_pointer := buildings.get_global_transform_with_canvas().affine_inverse() * pointer
	var outline := _current_outline()
	var module_size := outline[2] - outline[0]
	var end := ((map_pointer - drag_origin) / module_size).round() * module_size
	if placing_street and _points_at_border_door(map_pointer) \
			and is_equal_approx(drag_origin.x, _border_street_center.x):
		end = _border_street_center - drag_origin
	if refresh or not _drag_plan_ready or end != _drag_end:
		_drag_end = end
		_drag_locations = plan.call(drag_origin, module_size, end)
		_drag_plan_ready = true
		queue_redraw()
	if visible:
		if placing_street:
			_isometric.streets.show_preview(_drag_locations, true, pedestrian_street)
		elif _uses_isometric_art():
			_isometric.show_preview(kind, _drag_locations, turns, true, variant)
	return _drag_locations


func pointer_is_on_map(pointer: Vector2) -> bool:
	return get_viewport_rect().has_point(pointer) and not _covers_pointer.call(pointer)


func handle_rotation(event: InputEvent) -> bool:
	if not active or placing_park or placing_street \
			or (Building.is_security_module(kind) and kind != Building.Kind.SECURITY_FENCE) \
			or not event is InputEventKey or not event.pressed or event.echo or event.keycode != KEY_R:
		return false
	turns = (turns + 1) % 4
	prefer_module_entrance = not Building.is_security_module(kind)
	_drag_plan_ready = false
	update_preview(get_viewport().get_mouse_position())
	return true


func _draw_pollution_preview() -> void:
	var radius := PollutionManager.INDUSTRIAL_RADIUS * PollutionManager.CELL_SIZE
	_pollution_preview.draw_circle(Vector2.ZERO, radius, POLLUTION_PREVIEW_COLOR, true, -1.0, true)
	_pollution_preview.draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, POLLUTION_PREVIEW_BORDER, 2.0, true)


func _update_pollution_preview() -> void:
	var show_pollution: bool = active and not placing_park and not placing_street \
		and kind == Building.Kind.INDUSTRIAL and visible and not dragging
	_pollution_preview.visible = show_pollution
	if show_pollution:
		_pollution_preview.queue_redraw()


func update_preview(pointer: Vector2) -> void:
	visible = pointer_is_on_map(pointer)
	if not visible:
		_isometric.show_preview(kind, [], turns, false, variant)
		_isometric.streets.show_preview([], false)
		_update_pollution_preview()
		return
	var isometric := _uses_isometric_art()
	self_modulate.a = 0.0 if isometric and not dragging else 1.0
	if dragging:
		position = drag_origin
		# La selección se dibuja en _draw, sin el polígono ni la puerta individuales.
		if not polygon.is_empty():
			polygon = PackedVector2Array()
		material = _drag_material
		_entrance.hide()
		_update_pollution_preview()
		return
	if polygon.is_empty():
		polygon = _current_outline()
		material = null if placing_park or placing_street or Building.is_security_module(kind) else _building_material
	_entrance.visible = not isometric and not placing_park and not placing_street \
		and not Building.is_security_module(kind)
	position = placement_position(pointer)
	if not placing_park and not placing_street:
		_entrance.rotation = turns * PI / 2.0
	var module_color: Color = Building.COLORS[kind]
	if placing_park:
		module_color = Park.COLOR
	elif placing_street:
		module_color = CobblestoneStreet.COLOR
	var can_place := _can_place_at(position)
	if placing_street:
		if _isometric.streets.has_module_center(global_position):
			_isometric.streets.show_preview([], false)
		else:
			_isometric.streets.show_preview([position], can_place, pedestrian_street)
	elif isometric:
		_isometric.show_preview(kind, [position], turns, can_place, variant)
	else:
		_isometric.show_preview(kind, [], turns, false, variant)
	if not can_place:
		color = BLOCKED_COLOR
	else:
		color = Color(module_color, PREVIEW_OPACITY)
	_update_pollution_preview()


func _draw() -> void:
	if not dragging:
		return
	var outline := _current_outline()
	var module_color: Color = Building.COLORS[kind]
	if placing_park:
		module_color = Park.COLOR
	elif placing_street:
		module_color = CobblestoneStreet.COLOR
	if _drag_locations.is_empty() and not (placing_street and _isometric.streets.has_module_center(global_position)):
		draw_colored_polygon(outline, BLOCKED_COLOR)
	if _uses_isometric_art():
		return
	for location in _drag_locations:
		var footprint := Rect2(location - drag_origin + outline[0], outline[2] - outline[0])
		draw_rect(footprint, Color(module_color, PREVIEW_OPACITY))
		draw_rect(footprint, Color(module_color.lightened(0.35), 0.85), false, 2.0)


func _uses_isometric_art() -> bool:
	return placing_street or (not placing_park and IsometricBuildings.supports(kind))


func placement_position(pointer: Vector2) -> Vector2:
	var buildings := get_parent() as Node2D
	var map_pointer := buildings.get_global_transform_with_canvas().affine_inverse() * pointer
	if not placing_park and not placing_street and Building.is_security_module(kind):
		var grid := Vector2.ONE * Building.SECURITY_MODULE_SIZE
		return (map_pointer / grid).floor() * grid + grid * 0.5
	if placing_street:
		return _street_placement(map_pointer)
	var module_parent := buildings
	var module_size := Vector2.ONE * Building.module_size(kind)
	if placing_park:
		module_parent = _parks
		module_size = Park.SIZE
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


func _street_placement(map_pointer: Vector2) -> Vector2:
	if _points_at_border_door(map_pointer):
		return _border_street_center
	var buildings := get_parent() as Node2D
	var world_pointer := buildings.to_global(map_pointer)
	var existing := _isometric.streets.module_at(world_pointer)
	if existing != null:
		return buildings.to_local(existing.global_position)
	# Las calles se colocan en la rejilla de 24 px (media baldosa).
	var nearest := map_pointer.snapped(Vector2.ONE * CobblestoneStreet.LATTICE)
	var best_distance := MODULE_SNAP_DISTANCE * MODULE_SNAP_DISTANCE
	for center in _isometric.streets.adjacent_centers(world_pointer, MODULE_SNAP_DISTANCE):
		var candidate := buildings.to_local(center)
		var distance := map_pointer.distance_squared_to(candidate)
		if distance < best_distance and _can_place_street.call(candidate):
			nearest = candidate
			best_distance = distance
	# Imán a los bordes de los edificios cercanos, solo en posiciones de la rejilla.
	for module in buildings.get_children():
		if not module is Building:
			continue
		var footprint := Building.module_footprint(module.position, module.kind())
		var offset: Vector2 = (map_pointer - footprint.get_center()).abs()
		if offset.x > footprint.size.x * 0.5 + CobblestoneStreet.HALF_SIZE.x + MODULE_SNAP_DISTANCE \
				or offset.y > footprint.size.y * 0.5 + CobblestoneStreet.HALF_SIZE.y + MODULE_SNAP_DISTANCE:
			continue
		for side: Vector2 in MODULE_SIDES:
			var candidate: Vector2 = footprint.get_center() \
				+ side * (footprint.size * 0.5 + CobblestoneStreet.HALF_SIZE)
			if not _on_street_lattice(candidate):
				continue
			var distance := map_pointer.distance_squared_to(candidate)
			if distance < best_distance and _can_place_street.call(candidate):
				nearest = candidate
				best_distance = distance
	return nearest


func _points_at_border_door(map_pointer: Vector2) -> bool:
	var door := _border_street_center - Vector2(0, CobblestoneStreet.HALF_SIZE.y)
	var distance := (map_pointer - door).abs()
	return distance.x <= MODULE_SNAP_DISTANCE and distance.y <= CobblestoneStreet.HALF_SIZE.y


static func _on_street_lattice(position: Vector2) -> bool:
	return is_zero_approx(fposmod(position.x, CobblestoneStreet.LATTICE)) \
		and is_zero_approx(fposmod(position.y, CobblestoneStreet.LATTICE))


func _current_outline() -> PackedVector2Array:
	if placing_park:
		return PackedVector2Array(Park.OUTLINE)
	if placing_street:
		return PackedVector2Array(CobblestoneStreet.OUTLINE)
	return Transform2D(0.0, Vector2.ONE * Building.module_size(kind) / Building.MODULE_SIZE,
		0.0, Vector2.ZERO) * _building_outline


func _can_place_at(location: Vector2) -> bool:
	if placing_park:
		return _can_place_park.call(location)
	if placing_street:
		return _can_place_street.call(location)
	return _can_place.call(location, kind, turns, prefer_module_entrance)


static func snap_to_grid(position_on_map: Vector2) -> Vector2:
	var grid_position := position_on_map.snapped(Vector2.ONE * GRID_SPACING)
	if absf(position_on_map.x - grid_position.x) <= GRID_SNAP_DISTANCE:
		position_on_map.x = grid_position.x
	if absf(position_on_map.y - grid_position.y) <= GRID_SNAP_DISTANCE:
		position_on_map.y = grid_position.y
	return position_on_map
