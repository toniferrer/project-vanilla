extends Camera2D

const PAN_SPEED := 600.0
const ZOOM_STEP := 1.15
const MIN_ZOOM := 0.25
const MAX_ZOOM := 4.0

var _dragging := false


func _process(delta: float) -> void:
	var direction := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	)
	position += direction.normalized() * PAN_SPEED * delta / (zoom.x * Engine.time_scale)
	_keep_inside_map()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		_dragging = false
	elif event is InputEventMouseMotion and _dragging and is_processing():
		if not (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
			_dragging = false
			return
		position -= event.relative / zoom
		_keep_inside_map()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_dragging = false


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed:
		return

	var new_zoom := zoom.x
	match event.button_index:
		MOUSE_BUTTON_RIGHT:
			_dragging = true
			get_viewport().set_input_as_handled()
			return
		MOUSE_BUTTON_WHEEL_UP:
			new_zoom *= ZOOM_STEP
		MOUSE_BUTTON_WHEEL_DOWN:
			new_zoom /= ZOOM_STEP
		_:
			return

	zoom = Vector2.ONE * clampf(new_zoom, MIN_ZOOM, MAX_ZOOM)
	_keep_inside_map()
	get_viewport().set_input_as_handled()


func _keep_inside_map() -> void:
	var map_start := Vector2(limit_left, limit_top)
	var map_end := Vector2(limit_right, limit_bottom)
	var half_view := get_viewport_rect().size / (2.0 * zoom)
	half_view = half_view.min((map_end - map_start) / 2.0)
	position = position.clamp(map_start + half_view, map_end - half_view)
