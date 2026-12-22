extends PanelContainer

const Inhabitant := preload("res://inhabitants/inhabitant.gd")
const Currency := preload("res://world/economy/currency.gd")

signal citizen_changed(citizen: Inhabitant)

var _citizen: Inhabitant


func _ready() -> void:
	%CitizenClose.pressed.connect(close)


func open(citizen: Inhabitant) -> void:
	_citizen = citizen
	%CitizenName.text = citizen.full_name
	show()
	refresh()
	%CitizenClose.grab_focus()
	citizen_changed.emit(_citizen)


func close() -> bool:
	if not visible:
		return false
	_citizen = null
	hide()
	citizen_changed.emit(null)
	return true


func refresh() -> void:
	if not visible:
		return
	if not is_instance_valid(_citizen) or _citizen.is_queued_for_deletion():
		close()
		return
	var age := "1 año" if _citizen.age == 1 else "%d años" % _citizen.age
	var balance_label := "Saldo familiar" if _citizen.family != null else "Saldo personal"
	var employment := "Sin empleo"
	if _citizen.has_job():
		employment = "Con empleo"
	elif _citizen.is_retired():
		employment = "Jubilado"
	elif not _citizen.can_work():
		employment = "Por debajo de la edad laboral"
	var details := "Edad  %s\n%s  %s\nSituación laboral  %s" % [
		age, balance_label, _format_balance(_citizen.money), employment,
	]
	var start_minute := _citizen.work_start_minute()
	if start_minute >= 0:
		@warning_ignore("integer_division")
		details += "\nInicio previsto del trabajo  %02d:%02d" % [start_minute / 60, start_minute % 60]
	var profile := _citizen.criminal_profile
	%Record.visible = profile != null
	if profile != null:
		var states := ["Sin actividad delictiva", "Delincuente potencial", "Activo", "En fuga",
			"Detenido", "En prisión", "Rehabilitado"]
		%RecordDetails.text = "Estado  %s\nDelitos cometidos  %d\nDetenciones  %d\nÍndice criminal  %d / 100" % [
			states[profile.state], profile.crimes_committed, profile.times_arrested, roundi(profile.criminal_index)]
		%RecordMeter.value = profile.criminal_index
	if %CitizenDetails.text != details:
		%CitizenDetails.text = details
	if %HealthMeter.value != _citizen.health:
		%HealthMeter.set_value_no_signal(_citizen.health)
		%HealthStatus.text = "%d / 100" % _citizen.health
	var has_eaten := _citizen.has_eaten_today()
	var food_status := "Cubierta" if has_eaten else "Pendiente"
	if %FoodStatus.text != food_status:
		%FoodStatus.text = food_status
		%FoodMeter.set_value_no_signal(1.0 if has_eaten else 0.0)


func _format_balance(amount: int) -> String:
	var value := Currency.format_amount(amount, true)
	if amount == 0:
		return value
	var key := &"positive_balance" if amount > 0 else &"negative_balance"
	return "[color=#%s]%s[/color]" % [get_theme_color(key, &"BalanceText").to_html(false), value]
