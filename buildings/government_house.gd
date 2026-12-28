extends "res://buildings/building.gd"

const DEFAULT_STAFF := 2
const BASE_WAGE := 5 * Currency.UNIT
const INITIAL_FOOD := 3

var food_stock := INITIAL_FOOD
var governor: Inhabitant
var requested_staff := DEFAULT_STAFF
var staff_capacity := 0
var staff_wage := -1


func kind() -> Kind:
	return Kind.GOVERNMENT_HOUSE


func module_capacity() -> int:
	return maxi(1, staff_capacity)


func module_job_capacity() -> int:
	return staff_capacity


func employment_service() -> ServiceQueue:
	return service


func feed_governor() -> bool:
	if food_stock <= 0:
		return false
	food_stock -= 1
	return true


func create_governor(day: int, identity: Dictionary) -> Inhabitant:
	var resident := restore_resident({}, day, 0)
	if not identity.is_empty():
		resident.restore_identity(identity)
	return resident


func restore_resident(state: Dictionary, day: int, _working_age: int, _retirement_age := -1,
		_work_bans := 0) -> Inhabitant:
	governor = Inhabitant.new()
	governor.is_governor = true
	governor.age = 35
	governor.routes = routes
	governor.home_building = self
	governor.home_slot = 0
	governor.position = Vector2.ZERO
	if not state.is_empty():
		governor.restore_progress(state, day)
	add_child(governor)
	governor.settle_at_home()
	governor.set_physics_process(false)
	return governor


func save_state(indices: Dictionary, resident_keys: Dictionary, family_ids: Dictionary,
		route_ids: Dictionary) -> Dictionary:
	var state := super.save_state(indices, resident_keys, family_ids, route_ids)
	state["governor_food"] = food_stock
	state["governor_staff"] = requested_staff
	state["governor_wage"] = staff_wage
	return state
