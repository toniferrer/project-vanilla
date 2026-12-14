extends RefCounted

signal occupancy_changed(used: int)

var _capacity: int
var _reserved: Dictionary[int, bool] = {}
var _serving: Dictionary[int, bool] = {}
var _employees: Dictionary[int, bool] = {}


func _init(capacity: int) -> void:
	_capacity = capacity


func set_capacity(capacity: int) -> void:
	_capacity = capacity
	occupancy_changed.emit(_serving.size())


func has_available_place() -> bool:
	return _reserved.size() + _serving.size() < _capacity


func has_job_opening() -> bool:
	return _employees.size() < _capacity


func assigned_jobs() -> int:
	return _employees.size()


func assign_job(resident_id: int) -> void:
	_employees[resident_id] = true


func release_job(resident_id: int) -> void:
	_employees.erase(resident_id)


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


func restore_place(id: int, admitted: bool) -> void:
	if admitted:
		_serving[id] = true
		occupancy_changed.emit(_serving.size())
	else:
		_reserved[id] = true


func release(resident_id: int) -> void:
	_reserved.erase(resident_id)
	if _serving.erase(resident_id):
		occupancy_changed.emit(_serving.size())
