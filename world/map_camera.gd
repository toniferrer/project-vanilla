extends Camera2D

const Inhabitant := preload("res://inhabitants/inhabitant.gd")
const PAN_SPEED := 600.0
const ZOOM_STEP := 1.15
const MIN_ZOOM := 0.25
const MAX_ZOOM := 4.0
const OVERVIEW_ZOOM := 0.5

var _dragging := false
var _followed_citizen: Inhabitant
var _crime_suspect_id := 0


func is_overview() -> bool:
	return zoom.x <= OVERVIEW_ZOOM


func follow_citizen(citizen: Inhabitant) -> void:
	_followed_citizen = citizen


func follow_crime_suspect(suspect: Inhabitant) -> void:
	var suspect_id := suspect.get_instance_id() if is_instance_valid(suspect) else 0
	if suspect_id == _crime_suspect_id:
		return
	if suspect_id != 0:
		follow_citizen(suspect)
		if is_overview():
			zoom = Vector2.ONE * OVERVIEW_ZOOM * ZOOM_STEP
	elif is_instance_valid(_followed_citizen) and _followed_citizen.get_instance_id() == _crime_suspect_id:
		follow_citizen(null)
	_crime_suspect_id = suspect_id


func _process(delta: float) -> void:
	var direction := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	)
	if direction != Vector2.ZERO:
		_followed_citizen = null
		position += direction.normalized() * PAN_SPEED * delta / (zoom.x * Engine.time_scale)
	elif is_instance_valid(_followed_citizen) and not _followed_citizen.is_queued_for_deletion():
		var fraction := Engine.get_physics_interpolation_fraction() if not get_tree().paused else 1.0
		global_position = _followed_citizen.visual_position(Engine.get_physics_frames(), fraction)
	_keep_inside_map()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		_dragging = false
	elif event is InputEventMouseMotion and _dragging and is_processing():
		if not (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
			_dragging = false
			return
		_followed_citizen = null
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
