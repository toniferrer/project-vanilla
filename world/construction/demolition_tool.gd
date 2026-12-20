extends Node2D

const PedestrianStreet := preload("res://world/transport/pedestrian_street.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const HIGHLIGHT_COLOR := Color("#ff4141b3")

var active := false
var _target: Node2D
var _tram_lines: Node2D
var _camera: Camera2D
var _module_at: Callable
var _street_near: Callable
var _covers_pointer: Callable


func _ready() -> void:
	var highlight_material := CanvasItemMaterial.new()
	highlight_material.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = highlight_material


func configure(tram_lines: Node2D, camera: Camera2D, module_at: Callable,
		street_near: Callable, covers_pointer: Callable) -> void:
	_tram_lines = tram_lines
	_camera = camera
	_module_at = module_at
	_street_near = street_near
	_covers_pointer = covers_pointer


func set_active(enabled: bool) -> void:
	active = enabled
	if not enabled:
		clear_preview()


func clear_preview() -> void:
	_target = null
	hide()


func update_preview(pointer: Vector2) -> void:
	var target: Node2D
	if get_viewport_rect().has_point(pointer) and not _covers_pointer.call(pointer):
		target = target_at(pointer)
	if target == _target:
		return
	_target = target
	visible = target != null
	queue_redraw()


func target_at(pointer: Vector2) -> Node2D:
	var point := get_canvas_transform().affine_inverse() * pointer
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
	var street: PedestrianStreet = _street_near.call(point, distance_limit)
	return street if street != null else closest


func _draw() -> void:
	if _target is Polygon2D:
		var outline := PackedVector2Array()
		for point in _target.polygon:
			outline.append(to_local(_target.to_global(point)))
		draw_colored_polygon(outline, HIGHLIGHT_COLOR)
	elif _target is PedestrianStreet or _target is TramLine:
		var points := PackedVector2Array()
		for point in _target.segments():
			points.append(to_local(point))
		var width := PedestrianStreet.STREET_WIDTH if _target is PedestrianStreet else TramLine.TRACK_BED_WIDTH
		draw_polyline(points, HIGHLIGHT_COLOR, width, true)
		if _target is TramLine:
			for stop in _target.stop_count():
				draw_arc(to_local(_target.stop_position(stop)), TramLine.STOP_RADIUS,
					0.0, TAU, 32, HIGHLIGHT_COLOR, 3.0, true)
