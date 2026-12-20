extends Polygon2D

const Building := preload("res://buildings/building.gd")
const Park := preload("res://buildings/park.gd")
const GRID_SPACING := 24.0
const GRID_SNAP_DISTANCE := 6.0
const PREVIEW_OPACITY := 0.45
const BLOCKED_COLOR := Color(0.25, 0.25, 0.25, PREVIEW_OPACITY)

var active := false
var placing_park := false
var kind := Building.Kind.RESIDENTIAL
var turns := 0
var prefer_module_entrance := false
var _building_outline: PackedVector2Array
var _entrance: Polygon2D
var _building_material: Material
var _covers_pointer: Callable
var _can_place: Callable
var _can_place_park: Callable


func configure(template: Building, covers_pointer: Callable, can_place: Callable, can_place_park: Callable) -> void:
	_building_outline = template.polygon
	polygon = _building_outline
	_building_material = template.material
	material = _building_material
	_entrance = template.get_node("Entrance").duplicate() as Polygon2D
	_entrance.color = Color(0.12, 0.19, 0.26)
	_entrance.show()
	add_child(_entrance)
	_covers_pointer = covers_pointer
	_can_place = can_place
	_can_place_park = can_place_park


func start(building_kind: Building.Kind) -> void:
	polygon = _building_outline
	placing_park = false
	material = _building_material
	_entrance.show()
	kind = building_kind
	turns = 0
	prefer_module_entrance = false
	active = true


func start_park() -> void:
	polygon = PackedVector2Array(Park.OUTLINE)
	active = true
	placing_park = true
	material = null
	_entrance.hide()


func finish() -> void:
	active = false
	placing_park = false
	material = _building_material
	hide()


func handle_rotation(event: InputEvent) -> bool:
	if not active or placing_park or not event is InputEventKey or not event.pressed or event.echo or event.keycode != KEY_R:
		return false
	turns = (turns + 1) % 4
	prefer_module_entrance = true
	update_preview(get_viewport().get_mouse_position())
	return true


func update_preview(pointer: Vector2) -> void:
	visible = get_viewport_rect().has_point(pointer) and not _covers_pointer.call(pointer)
	if not visible:
		return
	position = placement_position(pointer)
	if placing_park:
		color = Color(Park.COLOR, PREVIEW_OPACITY) if _can_place_park.call(position) else BLOCKED_COLOR
		return
	_entrance.rotation = turns * PI / 2.0
	color = Color(Building.COLORS[kind], PREVIEW_OPACITY) if _can_place.call(position, kind, turns, prefer_module_entrance) else BLOCKED_COLOR


func placement_position(pointer: Vector2) -> Vector2:
	var buildings := get_parent() as Node2D
	return snap_to_grid(buildings.get_global_transform_with_canvas().affine_inverse() * pointer)


static func snap_to_grid(position_on_map: Vector2) -> Vector2:
	var grid_position := position_on_map.snapped(Vector2.ONE * GRID_SPACING)
	if absf(position_on_map.x - grid_position.x) <= GRID_SNAP_DISTANCE:
		position_on_map.x = grid_position.x
	if absf(position_on_map.y - grid_position.y) <= GRID_SNAP_DISTANCE:
		position_on_map.y = grid_position.y
	return position_on_map
