extends "res://buildings/building.gd"

const CAPACITY := 3

enum Slot { FREE, RESERVED, OCCUPIED }

var _slots: Array[Slot] = [Slot.FREE, Slot.FREE, Slot.FREE]


func kind() -> Kind:
	return Kind.RESIDENTIAL


func module_capacity() -> int:
	return CAPACITY


func resident_count() -> int:
	return _slots.count(Slot.OCCUPIED)


func vacant_slot() -> int:
	return _slots.find(Slot.FREE)


func reserve_slot(slot: int) -> void:
	_slots[slot] = Slot.RESERVED


func settle_arrival(inhabitant: Inhabitant, slot: int) -> void:
	_configure_resident(inhabitant, slot)
	inhabitant.reparent(self, false)
	inhabitant.z_index = 0
	inhabitant.settle_at_home()
	inhabitant_spawned.emit(inhabitant)


func restore_resident(state: Dictionary, day: int, working_age: int) -> Inhabitant:
	var inhabitant := Inhabitant.new()
	inhabitant.minimum_working_age = working_age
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
	_slots[slot] = Slot.OCCUPIED


func _release_slot(slot: int) -> void:
	_slots[slot] = Slot.FREE
