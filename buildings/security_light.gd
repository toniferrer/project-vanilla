class_name SecurityLight
extends "res://buildings/building.gd"


func kind() -> Kind:
	return Kind.SECURITY_LIGHT


const LIGHT_RADIUS := 5
const SECURITY_BONUS := 8.0
