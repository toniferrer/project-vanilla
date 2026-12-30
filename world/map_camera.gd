extends Node2D

signal zoom_changed

const Inhabitant := preload("res://inhabitants/inhabitant.gd")
const PAN_SPEED := 600.0
const ZOOM_STEP := 1.15
const MIN_ZOOM := 0.25
const MAX_ZOOM := 4.0
const OVERVIEW_ZOOM := 0.5
# La simulación conserva sus coordenadas cartesianas. Solo se proyecta el lienzo.
const PROJECTION := Transform2D(Vector2(0.70710678, 0.40824829),
	Vector2(-0.70710678, 0.40824829), Vector2.ZERO)
static var UNPROJECT := PROJECTION.affine_inverse()

@export var map_half_size := Vector2(6144, 6144)
var zoom := Vector2.ONE:
	set(value):
		zoom = value
		if is_node_ready():
			_update_canvas()
			zoom_changed.emit()
var _dragging := false
var _followed_citizen: Inhabitant
var _crime_suspect_id := 0
var _canvas_dirty := true


func _ready() -> void:
	get_viewport().size_changed.connect(_update_canvas)
	_update_canvas()


func _exit_tree() -> void:
	get_viewport().canvas_transform = Transform2D.IDENTITY


func center_on(point: Vector2) -> void:
	global_position = point
	_update_canvas()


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
	if direction != Vector2.ZERO and not get_viewport().gui_get_focus_owner() is LineEdit:
		_followed_citizen = null
		var previous := position
		position += UNPROJECT * (direction.normalized() * PAN_SPEED * delta / (zoom.x * Engine.time_scale))
		_canvas_dirty = _canvas_dirty or position != previous
	elif is_instance_valid(_followed_citizen) and not _followed_citizen.is_queued_for_deletion():
		var fraction := Engine.get_physics_interpolation_fraction() if not get_tree().paused else 1.0
		var target := _followed_citizen.visual_position(Engine.get_physics_frames(), fraction)
		if global_position != target:
			global_position = target
			_canvas_dirty = true
	if _canvas_dirty:
		_update_canvas()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		_dragging = false
	elif event is InputEventMouseMotion and _dragging and is_processing():
		if not (event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
			_dragging = false
			return
		_followed_citizen = null
		position -= UNPROJECT * (event.relative / zoom)
		_update_canvas()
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
	get_viewport().set_input_as_handled()


func _update_canvas() -> void:
	var view_size := get_viewport_rect().size
	# Limita el centro para que la frontera siga siendo accesible a cualquier zoom.
	position = position.clamp(-map_half_size, map_half_size)
	var projection := PROJECTION.scaled(zoom)
	projection.origin = view_size * 0.5 - projection.basis_xform(global_position)
	get_viewport().canvas_transform = projection
	_canvas_dirty = false
