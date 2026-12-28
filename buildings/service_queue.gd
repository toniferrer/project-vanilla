extends RefCounted

signal occupancy_changed(used: int)
signal job_opening_changed

var _capacity: int
var _shift_capacities: PackedInt32Array
var _reserved: Dictionary[int, bool] = {}
var _serving: Dictionary[int, bool] = {}
var reserved_food_units := 0
var _food_reservations: Dictionary[int, int] = {}
var _employees: Dictionary[int, int] = {}
var _shift_counts := PackedInt32Array()


func _init(capacity: int, shift_capacities: PackedInt32Array) -> void:
	_capacity = capacity
	_shift_capacities = shift_capacities
	_shift_counts.resize(shift_capacities.size())


func set_capacity(capacity: int, shift_capacities: PackedInt32Array) -> void:
	var had_opening := has_job_opening()
	_capacity = capacity
	_shift_capacities = shift_capacities
	if had_opening != has_job_opening():
		job_opening_changed.emit()
	occupancy_changed.emit(_serving.size())


func has_available_place() -> bool:
	return _reserved.size() + _serving.size() < _capacity


func has_job_opening() -> bool:
	return _least_staffed_shift() >= 0


func assigned_jobs() -> int:
	return _employees.size()


func serving_ids() -> Array[int]:
	return _serving.keys()


func jobs_in_shift(shift: int) -> int:
	return _shift_counts[shift]


func employee_ids() -> Array[int]:
	return _employees.keys()


func job_shift(resident_id: int) -> int:
	return _employees.get(resident_id, -1)


func _least_staffed_shift() -> int:
	var best := -1
	var fewest := _capacity
	for shift in _shift_counts.size():
		if _shift_counts[shift] < _shift_capacities[shift] and _shift_counts[shift] < fewest:
			best = shift
			fewest = _shift_counts[shift]
	return best


func assign_job(resident_id: int, preferred_shift := -1, restore_excess := false) -> int:
	if _employees.has(resident_id):
		return _employees[resident_id]
	var shift := preferred_shift
	if shift < 0 or shift >= _shift_counts.size() or (not restore_excess and _shift_counts[shift] >= _shift_capacities[shift]):
		shift = _least_staffed_shift()
	if shift < 0:
		return -1
	var had_opening := has_job_opening()
	_employees[resident_id] = shift
	_shift_counts[shift] += 1
	if had_opening != has_job_opening():
		job_opening_changed.emit()
	return shift


func release_job(resident_id: int) -> void:
	var shift := job_shift(resident_id)
	if shift < 0:
		return
	var had_opening := has_job_opening()
	_employees.erase(resident_id)
	_shift_counts[shift] -= 1
	if had_opening != has_job_opening():
		job_opening_changed.emit()


func job_exceeds_capacity(resident_id: int) -> bool:
	var shift := job_shift(resident_id)
	return shift >= 0 and _shift_counts[shift] > _shift_capacities[shift]


func can_offer_job() -> bool:
	return has_job_opening() and (_shift_counts.size() > 1 or has_available_place())


func try_reserve(resident_id: int) -> bool:
	if _reserved.has(resident_id):
		return true
	if _serving.has(resident_id) or not has_available_place():
		return false
	_reserved[resident_id] = true
	return true


func admit(resident_id: int) -> void:
	if _reserved.erase(resident_id):
		_serving[resident_id] = true
		occupancy_changed.emit(_serving.size())


func admit_employee(resident_id: int) -> bool:
	if not _employees.has(resident_id):
		return false
	_reserved.erase(resident_id)
	_serving[resident_id] = true
	occupancy_changed.emit(_serving.size())
	return true


func restore_place(id: int, admitted: bool) -> void:
	if admitted:
		_serving[id] = true
		occupancy_changed.emit(_serving.size())
	else:
		_reserved[id] = true


func food_reserved_by(resident_id: int) -> int:
	return _food_reservations.get(resident_id, 0)


func reserve_food(resident_id: int, units: int) -> void:
	reserved_food_units += units - food_reserved_by(resident_id)
	_food_reservations[resident_id] = units


func release_food(resident_id: int) -> void:
	reserved_food_units -= food_reserved_by(resident_id)
	_food_reservations.erase(resident_id)


func release(resident_id: int) -> void:
	release_food(resident_id)
	_reserved.erase(resident_id)
	if _serving.erase(resident_id):
		occupancy_changed.emit(_serving.size())
