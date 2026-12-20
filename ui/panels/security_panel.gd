extends PanelContainer

const CrimeSystem := preload("res://crime/crime_system.gd")
const Building := preload("res://buildings/building.gd")

signal close_requested


func _ready() -> void:
	%Close.pressed.connect(close_requested.emit)


func refresh(map) -> void:
	if not visible:
		return
	var crime: CrimeSystem = map._crime
	var building_count := 0
	var covered := 0
	var prison_capacity := 0
	for building: Building in map._modules_by_entrance:
		if building.kind() >= Building.Kind.SECURITY_CAMERA:
			continue
		building_count += 1
		covered += int(map._police.covers(building.global_position))
		if building.kind() == Building.Kind.PRISON:
			prison_capacity += building.group_capacity()
	var coverage := roundi(100.0 * covered / building_count) if building_count > 0 else 0
	%Index.value = crime.average_criminal_index
	%IndexLabel.text = "Índice de criminalidad · %d %%" % roundi(crime.average_criminal_index)
	%Coverage.value = coverage
	%CoverageLabel.text = "Cobertura policial · %d %%" % coverage
	%Population.text = "Delincuentes activos  %d / %d\nEn cárcel  %d / %d" % [
		crime.active.size(), CrimeSystem.MAX_ACTIVE_CRIMINALS, crime.imprisoned.size(), prison_capacity]
	var totals := PackedStringArray(["Intentos hoy · consumados"])
	for type in CrimeSystem.CRIME_NAMES.size():
		totals.append("%s  %d · %d" % [CrimeSystem.CRIME_NAMES[type], crime.counts_today[type], crime.successful_today[type]])
	%Today.text = "\n".join(totals)
	var recent := PackedStringArray()
	for index in range(crime.history.size() - 1, -1, -1):
		var event := crime.history[index]
		var minute := int(event.minute)
		var point := SaveGames.read_vector(event.location)
		recent.append("Día %d · %02d:%02d · %s%s\nCasilla %d, %d" % [
			int(event.day), minute / 60, minute % 60, CrimeSystem.CRIME_NAMES[int(event.type)],
			"" if event.success else " (frustrado)", floori(point.x / 48.0), floori(point.y / 48.0)])
	%History.text = "\n".join(recent) if not recent.is_empty() else "Sin incidentes registrados"
