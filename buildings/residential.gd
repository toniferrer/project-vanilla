extends "res://buildings/building.gd"

signal vacancy_changed
signal resident_count_changed(delta: int)

const CAPACITY := 3

enum Slot { FREE, RESERVED, OCCUPIED }

var _slots: Array[Slot] = [Slot.FREE, Slot.FREE, Slot.FREE]
var _vacancy_warning: Node2D


func kind() -> Kind:
	return Kind.RESIDENTIAL


func module_capacity() -> int:
	return CAPACITY


func resident_count() -> int:
	return _slots.count(Slot.OCCUPIED)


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
	return _slots.find(Slot.FREE)


func vacant_slot_count() -> int:
	return _slots.count(Slot.FREE)


func move_resident_here(inhabitant: Inhabitant) -> void:
	var previous_home := inhabitant.get_parent() as Polygon2D
	var previous_slot := roundi(inhabitant.parking_offset_y / 6.0) + 1
	inhabitant.departed.disconnect(previous_home._release_slot.bind(previous_slot))
	previous_home._release_slot(previous_slot)
	_configure_resident(inhabitant, vacant_slot())
	inhabitant.resettle_at_home(self)


func reserve_slot(slot: int) -> void:
	_set_slot(slot, Slot.RESERVED)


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
	inhabitant.parking_offset_y = (slot - 1) * 6.0
	inhabitant.departed.connect(_release_slot.bind(slot))
	_set_slot(slot, Slot.OCCUPIED)


func _release_slot(slot: int) -> void:
	_set_slot(slot, Slot.FREE)


func _set_slot(slot: int, state: Slot) -> void:
	var had_vacancy := vacant_slot() >= 0
	var delta := int(state == Slot.OCCUPIED) - int(_slots[slot] == Slot.OCCUPIED)
	_slots[slot] = state
	if delta != 0:
		resident_count_changed.emit(delta)
	if had_vacancy != (vacant_slot() >= 0):
		vacancy_changed.emit()
