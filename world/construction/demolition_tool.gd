extends Node2D

signal targets_changed(targets: Array[Node2D])

const Building := preload("res://buildings/building.gd")
const IsometricBuildings := preload("res://world/isometric_buildings.gd")
const Camera := preload("res://world/map_camera.gd")
const Park := preload("res://buildings/park.gd")
const CobblestoneStreet := preload("res://world/transport/cobblestone_street.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const HIGHLIGHT_COLOR := Color("#ff4141b3")
const AREA_COLOR := Color("#ff414129")
const DRAG_THRESHOLD := 4.0

var active := false
var dragging := false
var _targets: Array[Node2D] = []
var _press_pointer := Vector2.ZERO
var _origin := Vector2.ZERO
var _area := Rect2()
var _selecting_area := false
var _modules: Array[Node2D]
var _tram_lines: Node2D
var _camera: Camera
var _module_at: Callable
var _streets_in_area: Callable
var _covers_pointer: Callable
var _can_demolish: Callable


func _ready() -> void:
	var highlight_material := CanvasItemMaterial.new()
	highlight_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = highlight_material


func configure(modules: Array[Node2D], streets_in_area: Callable, tram_lines: Node2D,
		camera: Camera, module_at: Callable, covers_pointer: Callable, can_demolish: Callable) -> void:
	_modules = modules
	_streets_in_area = streets_in_area
	_tram_lines = tram_lines
	_camera = camera
	_module_at = module_at
	_covers_pointer = covers_pointer
	_can_demolish = can_demolish


func set_active(enabled: bool) -> void:
	active = enabled
	if not enabled:
		clear_preview()


func clear_preview() -> void:
	dragging = false
	_selecting_area = false
	_area = Rect2()
	_targets.clear()
	targets_changed.emit(_targets)
	hide()


func begin_drag(pointer: Vector2) -> void:
	dragging = true
	_press_pointer = pointer
	_origin = _world_point(pointer)
	update_preview(pointer)


func release_drag(pointer: Vector2) -> Array[Node2D]:
	var targets: Array[Node2D] = []
	if _pointer_is_on_map(pointer):
		update_preview(pointer)
		targets.assign(_targets)
	clear_preview()
	return targets


func update_preview(pointer: Vector2) -> void:
	var on_map := _pointer_is_on_map(pointer)
	if dragging and pointer.distance_squared_to(_press_pointer) >= DRAG_THRESHOLD * DRAG_THRESHOLD:
		_selecting_area = true
	if not on_map:
		if visible:
			var no_targets: Array[Node2D] = []
			targets_changed.emit(no_targets)
		hide()
		return
	if _selecting_area:
		var area := Rect2(_origin, _world_point(pointer) - _origin).abs()
		area.size = area.size.max(Vector2(0.001, 0.001))
		if not visible or area != _area:
			_area = area
			_targets = _targets_in_area(area)
			targets_changed.emit(_targets)
			queue_redraw()
		show()
		return

	var target := _target_at(_origin if dragging else _world_point(pointer))
	if visible and _targets.size() == 1 and _targets[0] == target:
		return
	_targets.clear()
	if target != null:
		_targets.append(target)
	targets_changed.emit(_targets)
	visible = target != null
	queue_redraw()


func _pointer_is_on_map(pointer: Vector2) -> bool:
	return get_viewport_rect().has_point(pointer) and not _covers_pointer.call(pointer)


func _world_point(pointer: Vector2) -> Vector2:
	return get_canvas_transform().affine_inverse() * pointer


func _targets_in_area(area: Rect2) -> Array[Node2D]:
	var targets: Array[Node2D] = []
	for container in _modules:
		for module in container.get_children():
			if not (module is Park or (module is Building and _can_demolish.call(module))):
				continue
			var bounds := Rect2(module.to_global(module.polygon[0]), Vector2.ZERO)
			for point in module.polygon:
				bounds = bounds.expand(module.to_global(point))
			if area.intersects(bounds):
				targets.append(module)
	targets.append_array(_streets_in_area.call(area))
	for line: TramLine in _tram_lines.get_children():
		if _path_intersects(area.grow(TramLine.TRACK_BED_WIDTH * 0.5), line.segments()):
			targets.append(line)
			continue
		for stop in line.stop_count():
			var point := line.stop_position(stop)
			if point.distance_squared_to(point.clamp(area.position, area.end)) <= TramLine.STOP_RADIUS * TramLine.STOP_RADIUS:
				targets.append(line)
				break
	return targets


func _path_intersects(area: Rect2, points: PackedVector2Array) -> bool:
	for index in range(1, points.size()):
		if Routes.segment_intersects_area(points[index - 1], points[index], area):
			return true
	return false


func _target_at(point: Vector2) -> Node2D:
	var module: Polygon2D = _module_at.call(point)
	if module != null:
		return module
	var closest: TramLine
	var distance_limit := maxf(6.0, 8.0 / _camera.zoom.x)
	for line: TramLine in _tram_lines.get_children():
		var distance := line.distance_to_track(point)
		if distance < distance_limit:
			distance_limit = distance
			closest = line
	return closest


func _draw() -> void:
	if _selecting_area:
		var rect := Rect2(to_local(_area.position), _area.size)
		draw_rect(rect, AREA_COLOR)
		draw_rect(rect, HIGHLIGHT_COLOR, false, 3.0 / _camera.zoom.x, true)
	for target in _targets:
		_draw_target(target)


func _draw_target(target: Node2D) -> void:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return
	if target is Building and IsometricBuildings.supports(target.kind()):
		return # IsometricBuildings resalta el sprite.
	if target is CobblestoneStreet:
		return # La capa de calles resalta la pieza.
	if target is Polygon2D:
		var outline := PackedVector2Array()
		for point in target.polygon:
			outline.append(to_local(target.to_global(point)))
		draw_colored_polygon(outline, HIGHLIGHT_COLOR)
	elif target is TramLine:
		var points := PackedVector2Array()
		for point in target.segments():
			points.append(to_local(point))
		draw_polyline(points, HIGHLIGHT_COLOR, TramLine.TRACK_BED_WIDTH, true)
		for stop in target.stop_count():
			draw_arc(to_local(target.stop_position(stop)), TramLine.STOP_RADIUS,
				0.0, TAU, 32, HIGHLIGHT_COLOR, 3.0, true)
