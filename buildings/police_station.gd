class_name PoliceStation
extends "res://buildings/building.gd"


func kind() -> Kind:
	return Kind.POLICE_STATION


const COVERAGE_RADIUS := 20
const OFFICERS_PER_SHIFT := 4
const JOB_CAPACITY := OFFICERS_PER_SHIFT * Inhabitant.POLICE_SHIFT_COUNT


func module_capacity() -> int:
	return OFFICERS_PER_SHIFT


func module_job_capacity() -> int:
	return JOB_CAPACITY


func employment_service() -> ServiceQueue:
	return service


func officers_on_duty() -> int:
	var count := 0
	for id in service.serving_ids():
		var officer := instance_from_id(id) as Inhabitant
		if is_instance_valid(officer) and officer.duty_workplace() == self:
			count += 1
	return count
