extends VBoxContainer

const Building := preload("res://buildings/building.gd")


func refresh(building: Building, sentences: Dictionary) -> void:
	var rows := PackedStringArray()
	for resident: Building.Inhabitant in sentences:
		if is_instance_valid(resident) and sentences[resident].prison == building:
			rows.append("%s · %d días" % [resident.full_name, resident.criminal_profile.days_in_prison_remaining])
	%Capacity.text = "Personas en prisión  %d / %d" % [rows.size(), building.group_capacity()]
	%Inmates.text = "\n".join(rows) if not rows.is_empty() else "Sin personas en prisión"
