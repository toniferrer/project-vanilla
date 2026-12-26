extends "res://buildings/residential.gd"

var upgraded_to_medium_density := false


func kind() -> Kind:
	if upgraded_to_high_density:
		return Kind.HIGH_DENSITY_RESIDENTIAL
	return Kind.RESIDENTIAL if upgraded_to_medium_density else Kind.LOW_DENSITY_RESIDENTIAL
