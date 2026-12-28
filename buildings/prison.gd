class_name Prison
extends "res://buildings/building.gd"

const CAPACITY_PER_EMPLOYEE := 4
const MAX_STAFF := 20
const BASE_WAGE := 5 * Currency.UNIT

var requested_staff := 0
var staff_wage := -1


func kind() -> Kind:
	return Kind.PRISON


func module_capacity() -> int:
	# La cola de empleo debe seguir disponible con cero puestos.
	return maxi(1, requested_staff)


func module_job_capacity() -> int:
	return requested_staff


func employment_service() -> ServiceQueue:
	return service


func group_capacity() -> int:
	return mini(group_job_capacity(), service.assigned_jobs()) * CAPACITY_PER_EMPLOYEE if service != null else 0


func save_state(indices: Dictionary, resident_keys: Dictionary, family_ids: Dictionary,
		route_ids: Dictionary) -> Dictionary:
	var state := super.save_state(indices, resident_keys, family_ids, route_ids)
	state["prison_staff"] = requested_staff
	state["prison_wage"] = staff_wage
	return state
