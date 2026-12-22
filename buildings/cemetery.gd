extends "res://buildings/building.gd"

const BODIES_PER_MODULE := 100
const WORKERS_PER_SHIFT := 2
const JOB_CAPACITY := WORKERS_PER_SHIFT * 3


func kind() -> Kind:
	return Kind.CEMETERY


func module_capacity() -> int:
	return BODIES_PER_MODULE


func module_job_capacity() -> int:
	return JOB_CAPACITY


func employment_service() -> ServiceQueue:
	return service
