class_name PoliceStation
extends "res://buildings/building.gd"


func kind() -> Kind:
	return Kind.POLICE_STATION


const COVERAGE_RADIUS := 20
const JOB_CAPACITY := 4


func module_capacity() -> int:
	return JOB_CAPACITY


func module_job_capacity() -> int:
	return JOB_CAPACITY


func employment_service() -> ServiceQueue:
	return service
