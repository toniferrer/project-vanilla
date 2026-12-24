extends "res://buildings/building.gd"

signal resident_count_changed(delta: int)

const MapCamera := preload("res://world/map_camera.gd")
const CAPACITY := 3

enum Slot { FREE, RESERVED, OCCUPIED }

var _slots: Dictionary[int, Slot] = {}
var _residents := 0
var _vacancy_warning: Node2D


func kind() -> Kind:
	return Kind.RESIDENTIAL


func module_capacity() -> int:
	return family_capacity(kind())


static func family_capacity(building_kind: Kind) -> int:
	return 1 if building_kind == Kind.LOW_DENSITY_RESIDENTIAL else CAPACITY


func resident_count() -> int:
	return _residents


func set_group_capacity(capacity: int, residents: int, jobs: int) -> void:
	super.set_group_capacity(capacity, residents, jobs)
	_update_vacancy_warning()


func set_group_resident_count(count: int) -> void:
	_update_occupancy(count)
	_update_vacancy_warning()


func _update_vacancy_warning() -> void:
	var empty_home := group_capacity() > 0 and group_occupancy() == 0
	if empty_home and _vacancy_warning == null:
		_vacancy_warning = Node2D.new()
		_vacancy_warning.name = "NoResidentsWarning"
		_vacancy_warning.z_index = 2
		_vacancy_warning.transform = MapCamera.UNPROJECT.scaled_local(Vector2.ONE * 0.65)
		_vacancy_warning.position = MapCamera.UNPROJECT * Vector2(0, -42)
		var unshaded := CanvasItemMaterial.new()
		unshaded.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
		_vacancy_warning.material = unshaded
		_vacancy_warning.draw.connect(_draw_vacancy_warning)
		add_child(_vacancy_warning)
	if _vacancy_warning != null:
		_vacancy_warning.visible = empty_home


func _draw_vacancy_warning() -> void:
	var amber := Color("#ffd48b")
	_vacancy_warning.draw_circle(Vector2.ZERO, 14.0, Color("#24364afa"), true, -1.0, true)
	_vacancy_warning.draw_arc(Vector2.ZERO, 13.0, 0.0, TAU, 32, amber, 2.0, true)
	_vacancy_warning.draw_line(Vector2(0, -6), Vector2(0, 1), amber, 3.0, true)
	_vacancy_warning.draw_circle(Vector2(0, 6), 1.6, amber, true, -1.0, true)


func vacant_slot() -> int:
	var slot := 0
	while _slots.has(slot):
		slot += 1
	return slot


func move_resident_here(inhabitant: Inhabitant) -> void:
	var previous_home := inhabitant.get_parent() as Polygon2D
	var previous_slot := inhabitant.home_slot
	inhabitant.departed.disconnect(previous_home._release_slot.bind(previous_slot))
	previous_home._release_slot(previous_slot)
	_configure_resident(inhabitant, vacant_slot())
	inhabitant.resettle_at_home(self)


func reserve_slot(slot: int) -> void:
	_set_slot(slot, Slot.RESERVED)


func release_reservation(slot: int) -> void:
	_set_slot(slot, Slot.FREE)


func settle_arrival(inhabitant: Inhabitant, slot: int) -> void:
	_configure_resident(inhabitant, slot)
	inhabitant.reparent(self, false)
	inhabitant.z_index = 0
	inhabitant.settle_at_home()
	inhabitant_spawned.emit(inhabitant)


func restore_resident(state: Dictionary, day: int, working_age: int, retirement_age := -1) -> Inhabitant:
	var inhabitant := Inhabitant.new()
	inhabitant.minimum_working_age = working_age
	inhabitant.retirement_age = retirement_age
	_configure_resident(inhabitant, int(state.slot))
	inhabitant.position = to_local(_entrance.global_position)
	inhabitant.restore_progress(state, day)
	add_child(inhabitant)
	return inhabitant


func _configure_resident(inhabitant: Inhabitant, slot: int) -> void:
	inhabitant.color = color
	inhabitant.routes = routes
	inhabitant.home_building = _entrance
	inhabitant.home_slot = slot
	inhabitant.parking_offset_y = (posmod(slot, 3) - 1) * 6.0
	inhabitant.departed.connect(_release_slot.bind(slot))
	_set_slot(slot, Slot.OCCUPIED)


func _release_slot(slot: int) -> void:
	_set_slot(slot, Slot.FREE)


func _set_slot(slot: int, state: Slot) -> void:
	var delta := int(state == Slot.OCCUPIED) - int(_slots.get(slot) == Slot.OCCUPIED)
	if state == Slot.FREE:
		_slots.erase(slot)
	else:
		_slots[slot] = state
	if delta != 0:
		_residents += delta
		resident_count_changed.emit(delta)
