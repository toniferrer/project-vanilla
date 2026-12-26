extends PanelContainer

const Building := preload("res://buildings/building.gd")
const Residential := preload("res://buildings/residential.gd")
const PollutionManager := preload("res://pollution/pollution_manager.gd")

signal close_requested


func _ready() -> void:
	%Close.pressed.connect(close_requested.emit)


func refresh(map) -> void:
	if not visible:
		return
	var pollution: PollutionManager = map._pollution
	var total := 0.0
	var clean := 0
	var low := 0
	var medium := 0
	var high := 0
	var severe := 0
	var affected_homes := 0
	var building_count := 0
	for entrance: Building in map._modules_by_entrance:
		building_count += 1
		var level: float = pollution.building_pollution(entrance)
		total += level
		if level <= 0.05:
			clean += 1
		elif level < 0.25:
			low += 1
		elif level < 0.50:
			medium += 1
		elif level < 0.75:
			high += 1
		else:
			severe += 1
		if entrance is Residential and level > 0.3:
			affected_homes += 1
	var average := total / building_count if building_count > 0 else 0.0
	%AverageLabel.text = "Contaminación media · %d %%" % roundi(average * 100.0)
	%Average.value = average * 100.0
	%Sources.text = "Industrias activas  %d\nParques reductores  %d" % [
		pollution.industry_count(), pollution.park_count()]
	%Distribution.text = "Edificios por nivel\n" \
		+ "  Limpios    %d\n  Bajos      %d\n  Medios     %d\n  Altos      %d\n  Severos    %d" % [
			clean, low, medium, high, severe]
	%Homes.text = "Viviendas en zona contaminada  %d" % affected_homes
