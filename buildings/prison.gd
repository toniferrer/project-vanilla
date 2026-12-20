class_name Prison
extends "res://buildings/building.gd"


func kind() -> Kind:
	return Kind.PRISON


const CAPACITY_PER_MODULE := 4


func module_capacity() -> int:
	return CAPACITY_PER_MODULE
