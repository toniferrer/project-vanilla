extends Node2D

const Building := preload("res://buildings/building.gd")
const PollutionManager := preload("res://pollution/pollution_manager.gd")

const CELL_SIZE := 48.0
const MIN_CELL_LEVEL := 0.02
const GREEN := Color(0.435, 0.561, 0.306)
const YELLOW := Color(0.898, 0.663, 0.235)
const RED := Color(0.651, 0.173, 0.133)
const CELL_ALPHA := 0.35
const TINT_ALPHA := 0.55

var city: Node2D
var _cached_revision := -1
var _elapsed := 0.0
var _cell_colors: Dictionary[Vector2i, Color] = {}


func _ready() -> void:
	hide()
	set_process(false)


func set_active(enabled: bool) -> void:
	visible = enabled
	set_process(enabled)
	if enabled:
		_rebuild()
	else:
		for tile: Building in city._building_entrances:
			tile.set_instance_shader_parameter(&"pollution_tint", Color.TRANSPARENT)
		city._isometric.clear_pollution_tints()
		_cell_colors.clear()
	queue_redraw()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < 0.15:
		return
	_elapsed = 0.0
	if _cached_revision != city._pollution.revision:
		_rebuild()
	queue_redraw()


func _rebuild() -> void:
	_cached_revision = city._pollution.revision
	_cell_colors.clear()
	# Recopilar las celdas dentro del radio de cada fuente de contaminación.
	var cells := {}
	for industry: Node2D in city._pollution._industries:
		if is_instance_valid(industry):
			_collect_cells(cells, industry.global_position, PollutionManager.INDUSTRIAL_RADIUS)
	for park: Node2D in city._pollution._parks:
		if is_instance_valid(park):
			_collect_cells(cells, park.global_position, PollutionManager.PARK_RADIUS)
	# Calcular el color de cada celda única.
	for cell: Vector2i in cells:
		var center := Vector2(cell) * CELL_SIZE + Vector2.ONE * CELL_SIZE * 0.5
		var level: float = city._pollution.pollution_at(center)
		if level > MIN_CELL_LEVEL:
			_cell_colors[cell] = _gradient(level)
	# Teñir los edificios según la contaminación de su posición.
	for entrance: Building in city._modules_by_entrance:
		var pollution: float = city._pollution.building_pollution(entrance)
		var color := _gradient(pollution)
		color.a = TINT_ALPHA if pollution > MIN_CELL_LEVEL else 0.0
		var modules: Dictionary = city._modules_by_entrance[entrance]
		for tile: Building in modules:
			tile.set_instance_shader_parameter(&"pollution_tint", color)
			city._isometric.set_pollution_tint(tile, color)


func _collect_cells(cells: Dictionary, center: Vector2, radius_cells: float) -> void:
	var cell := Vector2i((center / CELL_SIZE).floor())
	var r := int(ceil(radius_cells))
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			cells[cell + Vector2i(dx, dy)] = true


func _draw() -> void:
	if not visible or city == null:
		return
	for cell: Vector2i in _cell_colors:
		var rect := Rect2(Vector2(cell) * CELL_SIZE, Vector2.ONE * CELL_SIZE)
		draw_rect(rect, _cell_colors[cell], true)


# Gradiente verde → amarillo → rojo según el nivel (0.0 - 1.0).
func _gradient(level: float) -> Color:
	var t := clampf(level, 0.0, 1.0)
	var color: Color = GREEN.lerp(YELLOW, t * 2.0) if t < 0.5 else YELLOW.lerp(RED, (t - 0.5) * 2.0)
	color.a = CELL_ALPHA
	return color
