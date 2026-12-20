class_name SecurityCamera
extends "res://buildings/building.gd"


func kind() -> Kind:
	return Kind.SECURITY_CAMERA


const DETECTION_RADIUS := 8
const SECURITY_BONUS := 15.0
