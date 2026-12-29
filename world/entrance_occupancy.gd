extends RefCounted

const Building := preload("res://buildings/building.gd")
const Resident := Building.Inhabitant

# Las puertas siguen siendo las referencias de los habitantes aunque un módulo cambie de entrada.
var _door_by_resident: Dictionary[int, int] = {}
var _residents_by_door: Dictionary[int, int] = {}
var _entrance_by_door: Dictionary[int, int] = {}
var _occupants_by_entrance: Dictionary[int, int] = {}
var _changed_entrances: Dictionary[int, bool] = {}


func track_resident(resident: Resident) -> void:
	var id := resident.get_instance_id()
	resident.indoor_building_changed.connect(_on_indoor_building_changed.bind(id))
	_on_indoor_building_changed(resident.current_inside_building(), id)


func untrack_resident(resident: Resident) -> void:
	var id := resident.get_instance_id()
	var callback := _on_indoor_building_changed.bind(id)
	if resident.indoor_building_changed.is_connected(callback):
		resident.indoor_building_changed.disconnect(callback)
		_on_indoor_building_changed(null, id)


func set_module_entrance(module: Building, entrance: Building) -> void:
	var door := module.get_instance_id()
	var previous: int = _entrance_by_door.get(door, door)
	var next := entrance.get_instance_id() if entrance != null else door
	if entrance != null:
		_entrance_by_door[door] = next
		_changed_entrances[next] = true
	else:
		_entrance_by_door.erase(door)
	if previous != next:
		var occupants: int = _residents_by_door.get(door, 0)
		_change_occupants(previous, -occupants)
		_change_occupants(next, occupants)


func change_prison_occupancy(prison: Building, delta: int) -> void:
	if is_instance_valid(prison):
		_change_occupants(prison.get_instance_id(), delta)


func occupant_count(entrance: Building) -> int:
	return _occupants_by_entrance.get(entrance.get_instance_id(), 0)


func invalidate_entrance(entrance: Building) -> void:
	_changed_entrances[entrance.get_instance_id()] = true


func take_changed_entrances() -> Array[int]:
	var changed := _changed_entrances.keys()
	_changed_entrances.clear()
	return changed


func _on_indoor_building_changed(building: Polygon2D, resident: int) -> void:
	var previous: int = _door_by_resident.get(resident, 0)
	var next := building.get_instance_id() if is_instance_valid(building) and building is Building else 0
	if previous == next:
		return
	if previous != 0:
		_change_door_occupancy(previous, -1)
	if next != 0:
		_door_by_resident[resident] = next
		_change_door_occupancy(next, 1)
	else:
		_door_by_resident.erase(resident)


func _change_door_occupancy(door: int, delta: int) -> void:
	var count: int = _residents_by_door.get(door, 0) + delta
	if count == 0:
		_residents_by_door.erase(door)
	else:
		_residents_by_door[door] = count
	_change_occupants(_entrance_by_door.get(door, door), delta)


func _change_occupants(entrance: int, delta: int) -> void:
	if delta == 0:
		return
	var previous: int = _occupants_by_entrance.get(entrance, 0)
	var count := previous + delta
	if count == 0:
		_occupants_by_entrance.erase(entrance)
	else:
		_occupants_by_entrance[entrance] = count
	if (previous == 0) != (count == 0):
		_changed_entrances[entrance] = true
