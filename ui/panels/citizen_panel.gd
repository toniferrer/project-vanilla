extends PanelContainer

const Inhabitant := preload("res://inhabitants/inhabitant.gd")
const Building := preload("res://buildings/building.gd")
const BuildingPanel := preload("res://ui/panels/building_panel.gd")
const Currency := preload("res://world/economy/currency.gd")
const BalanceText := preload("res://ui/balance_text.gd")
const RECORD_STATES := ["Sin actividad delictiva", "Delincuente potencial", "Activo", "En fuga",
	"Detenido", "En prisión", "Rehabilitado"]

signal citizen_changed(citizen: Inhabitant)
signal building_requested(building: Building, family: Inhabitant.Family)

var _citizen: Inhabitant
var _portraits: Array[AtlasTexture] = []
var _read_household: Callable
var _read_businesses: Callable
var _read_properties: Callable
var _business_ids: Array[int] = []
var _property_ids: Array[int] = []
var _execution_status: Callable
var _request_execution: Callable
var _build_controls: Control
var _sections: Array[Button]
var _contents: Array[Control]
var _household_members := ""
var _household_checked_at := -1000


func configure(read_household: Callable, read_businesses: Callable, read_properties: Callable, build_controls: Control,
		execution_status: Callable, request_execution: Callable) -> void:
	_read_household = read_household
	_read_businesses = read_businesses
	_read_properties = read_properties
	_build_controls = build_controls
	_execution_status = execution_status
	_request_execution = request_execution


func _ready() -> void:
	for atlas: Texture2D in [preload("res://inhabitants/pedestrian_walk_atlas.png"),
			preload("res://inhabitants/pedestrian_woman_atlas.png")]:
		var portrait := AtlasTexture.new()
		portrait.atlas = atlas
		portrait.region = Rect2(256, 0, 64, 64)
		portrait.filter_clip = true
		_portraits.append(portrait)
	_sections.assign([%WellbeingToggle, %WorkToggle, %BusinessesToggle, %PropertiesToggle, %HouseholdToggle, %RecordToggle])
	_contents.assign([%WellbeingContent, %WorkContent, %BusinessesContent, %PropertiesContent, %HouseholdContent, %RecordContent])
	for index in _sections.size():
		_sections[index].toggled.connect(_toggle_section.bind(index))
	%CitizenClose.pressed.connect(close)
	%ExecuteResident.pressed.connect(_execute_resident)
	%WorkLink.pressed.connect(_request_building.bind(false))
	%HouseholdLink.pressed.connect(_request_building.bind(true))
	get_viewport().size_changed.connect(_fit_panel)
	%Body.minimum_size_changed.connect(_fit_panel)


func open(citizen: Inhabitant) -> void:
	_citizen = citizen
	%CitizenSprite.texture = _portraits[1 if citizen.sex == Inhabitant.Sex.WOMAN else 0]
	for index in _sections.size():
		_sections[index].set_pressed_no_signal(false)
		_contents[index].hide()
	_household_members = ""
	_household_checked_at = -1000
	show()
	%Scroll.scroll_vertical = 0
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
	if not _valid_citizen():
		close()
		return
	var age := "1 año" if _citizen.age == 1 else "%d años" % _citizen.age
	_update_text(%CitizenName, "%s · %s" % [_citizen.full_name, age])
	_update_text(%CitizenSex, "Sexo: %s" % ("Mujer" if _citizen.sex == Inhabitant.Sex.WOMAN else "Hombre"))
	_update_text(%CitizenOrigin, _origin_text())
	_update_text(%CitizenActivity, _activity_text())
	var execution_status: String = _execution_status.call(_citizen)
	%ExecuteResident.disabled = not execution_status.is_empty()
	%ExecutionStatus.visible = not execution_status.is_empty()
	_update_text(%ExecutionStatus, execution_status)
	var balance_label := "Saldo familiar" if _citizen.family != null else "Saldo personal"
	_update_text(%CitizenBalance, "%s · %s" % [balance_label,
		BalanceText.format_balance(self, _citizen.money, true, true)])
	_refresh_wellbeing()
	_refresh_work()
	_refresh_businesses()
	_refresh_properties()
	_refresh_household()
	_refresh_record()
	_fit_panel.call_deferred()


func _origin_text() -> String:
	match _citizen.origin:
		Inhabitant.Origin.NATIVE:
			return "Origen: Nació en la ciudad"
		Inhabitant.Origin.OUTSIDE:
			return "Origen: Llegó del exterior"
	return "Origen: Desconocido"


func _valid_citizen() -> bool:
	return is_instance_valid(_citizen) and not _citizen.is_queued_for_deletion()


func _execute_resident() -> void:
	if _valid_citizen():
		_request_execution.call(_citizen)
		refresh()


func _toggle_section(expanded: bool, index: int) -> void:
	_contents[index].visible = expanded
	if _sections[index] == %HouseholdToggle and expanded:
		_household_checked_at = -1000
	refresh()


func _update_text(control: Control, value: String) -> void:
	if control.text != value:
		control.text = value


func _update_toggle(toggle: Button, summary: String) -> void:
	_update_text(toggle, "%s %s" % ["▾" if toggle.button_pressed else "▸", summary])
	if toggle.tooltip_text != summary:
		toggle.tooltip_text = summary


func _refresh_wellbeing() -> void:
	var health: int = _citizen.health
	var energy := roundi(_citizen.energy)
	var leisure := roundi(_citizen.leisure)
	var has_eaten := _citizen.has_eaten_today()
	var summary := "Bienestar · "
	if not has_eaten:
		summary += "Comida pendiente"
	elif health <= energy and health <= leisure:
		summary += "Salud %d/100" % health
	elif energy <= leisure:
		summary += "Energía %d/100" % energy
	else:
		summary += "Ocio %d/100" % leisure
	_update_toggle(%WellbeingToggle, summary)
	if not %WellbeingToggle.button_pressed:
		return
	_update_text(%FoodStatus, "Cubierta" if has_eaten else "Pendiente")
	_update_meter(%HealthMeter, %HealthStatus, health)
	_update_meter(%EnergyMeter, %EnergyStatus, energy)
	_update_meter(%LeisureMeter, %LeisureStatus, leisure)


func _update_meter(meter: ProgressBar, status: Label, value: int) -> void:
	if meter.value != value:
		meter.set_value_no_signal(value)
	_update_text(status, "%d / 100" % value)


func _refresh_work() -> void:
	var workplace := _citizen._workplace as Building
	var has_workplace := _available_building(workplace)
	var summary := "Sin empleo"
	var details := "Sin puesto asignado."
	if has_workplace:
		var place := _building_title(workplace)
		var start := _citizen.work_start_minute()
		summary = place
		details = "Lugar de trabajo · %s" % place
		if start >= 0:
			@warning_ignore("integer_division")
			var hour := "%02d:%02d" % [start / 60, start % 60]
			summary += " · %s" % hour
			details += "\nInicio previsto del turno · %s" % hour
			var rest_days := _citizen.upcoming_rest_days()
			if not rest_days.is_empty():
				details += "\nPróximos días libres · %s" % ", ".join(rest_days)
	elif _citizen.is_retired():
		summary = "Jubilado"
		details = "En edad de jubilación."
	elif _citizen.is_work_banned():
		summary = "Trabajo prohibido"
		details = "La ley vigente le impide trabajar."
	elif not _citizen.can_work():
		summary = "Fuera de la edad laboral"
		details = "Por debajo de la edad laboral."
	_update_toggle(%WorkToggle, "Trabajo · %s" % summary)
	if %WorkToggle.button_pressed:
		_update_text(%WorkDetails, details)
		%WorkLink.visible = has_workplace


func _refresh_businesses() -> void:
	var businesses: Array[Building] = _read_businesses.call(_citizen)
	var count := businesses.size()
	_update_toggle(%BusinessesToggle, "Empresas · %d" % count)
	if not %BusinessesToggle.button_pressed:
		return
	%NoBusinesses.visible = businesses.is_empty()
	_business_ids = _refresh_building_links(businesses, %BusinessLinks, _business_ids, _request_owned_business)


func _refresh_properties() -> void:
	var properties: Array[Building] = _read_properties.call(_citizen)
	%Properties.visible = not properties.is_empty()
	_update_toggle(%PropertiesToggle, "Propiedades privadas · %d" % properties.size())
	if %PropertiesToggle.button_pressed:
		_property_ids = _refresh_building_links(properties, %PropertyLinks, _property_ids, _request_owned_property)


func _refresh_building_links(buildings: Array[Building], links: VBoxContainer, previous_ids: Array[int],
		request: Callable) -> Array[int]:
	var ids: Array[int] = []
	for building in buildings:
		ids.append(building.get_instance_id())
	if ids == previous_ids:
		return previous_ids
	for child in links.get_children():
		links.remove_child(child)
		child.queue_free()
	for building in buildings:
		var cell := Vector2i((building.position / Building.MODULE_SIZE).floor())
		var link := Button.new()
		link.text = "%s · Casilla (%d, %d)" % [_building_title(building), cell.x, cell.y]
		link.tooltip_text = link.text
		link.alignment = HORIZONTAL_ALIGNMENT_LEFT
		link.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		link.pressed.connect(request.bind(building.get_instance_id()))
		links.add_child(link)
	return ids


func _request_owned_business(instance_id: int) -> void:
	var business := instance_from_id(instance_id) as Building
	if _valid_citizen() and _available_building(business) and business.business_owner == _citizen:
		building_requested.emit(business, null)


func _request_owned_property(instance_id: int) -> void:
	var property := instance_from_id(instance_id) as Building
	if _valid_citizen() and _available_building(property) and property.private_property and property.property_owner == _citizen:
		building_requested.emit(property, null)


func _refresh_household() -> void:
	var family := _citizen.family
	var home := _citizen.home_building as Building
	var has_home := _available_building(home)
	_update_toggle(%HouseholdToggle, "Hogar y familia · %d ud. de comida" % family.food_stock
		if family != null else "Hogar y familia · Sin familia")
	if not %HouseholdToggle.button_pressed:
		return
	var details := _building_title(home) if has_home else "Sin vivienda"
	if family != null:
		details += "\nComida en casa · %d ud." % family.food_stock
		var now := Time.get_ticks_msec()
		if now - _household_checked_at >= 1000 and _read_household.is_valid():
			_household_checked_at = now
			var names: PackedStringArray = _read_household.call(_citizen)
			_household_members = "\n".join(names)
		if not _household_members.is_empty():
			details += "\n\nMiembros de la familia\n" + _household_members
	_update_text(%HouseholdDetails, details)
	%HouseholdLink.visible = has_home


func _refresh_record() -> void:
	var profile := _citizen.criminal_profile
	%Record.visible = profile != null
	if profile == null:
		return
	var state: String = RECORD_STATES[profile.state]
	_update_toggle(%RecordToggle, "Antecedentes · %s" % state)
	if %RecordToggle.button_pressed:
		_update_text(%RecordDetails, "Estado · %s\nDelitos cometidos · %d\nDetenciones · %d\nÍndice criminal · %d / 100" % [
			state, profile.crimes_committed, profile.times_arrested, roundi(profile.criminal_index)])
		if %RecordMeter.value != roundi(profile.criminal_index):
			%RecordMeter.set_value_no_signal(roundi(profile.criminal_index))


func _activity_text() -> String:
	if _citizen.is_in_prison():
		if _citizen.criminal_profile != null and _citizen.criminal_profile.state == Inhabitant.CriminalProfile.State.ARRESTED:
			return "Detenido · Sin plaza en prisión"
		return "En prisión"
	if _citizen.is_leaving_city():
		return "Saliendo de la ciudad"
	if _citizen._inbound:
		return "Llegando a la ciudad · Vivienda"
	if _citizen.is_sleeping():
		return "Durmiendo · En casa"
	if _citizen._waiting_at_home:
		return "Esperando en casa"
	if _citizen.has_funeral_trip():
		return "De servicio funerario"
	if _citizen.security_destination().is_finite():
		return "De servicio policial"
	if is_instance_valid(_citizen._park_module):
		return "En el parque"
	var workplace := _citizen.duty_workplace() as Building
	if _available_building(workplace):
		return "Trabajando · %s" % _building_title(workplace)
	var visit := _citizen._visit
	var activity := _citizen._activity
	var destination: Building
	if visit != null:
		activity = _citizen._arrival_activity
		destination = visit.building as Building
	var label := ""
	match activity:
		Inhabitant.Activity.WORK:
			if _citizen.has_job():
				label = "De camino al trabajo"
				destination = _citizen._workplace as Building
		Inhabitant.Activity.BUY_FOOD:
			label = "Comprando comida" if _citizen._wait_remaining > 0 else "Va a comprar comida"
		Inhabitant.Activity.VISIT_NEIGHBOR:
			label = "Visitando a un vecino" if _citizen._wait_remaining > 0 else "Va a visitar a un vecino"
		Inhabitant.Activity.PARK:
			label = "De camino al parque"
		Inhabitant.Activity.RETURN_HOME, Inhabitant.Activity.SLEEP_HOME, Inhabitant.Activity.REST_HOME:
			label = "Volviendo a casa"
			destination = _citizen.home_building as Building
		Inhabitant.Activity.RENT_HOME:
			label = "En casa" if _citizen._is_inside_home() else "Volviendo a casa"
			destination = _citizen.home_building as Building
	var place := _building_title(destination) if _available_building(destination) else ""
	if activity == Inhabitant.Activity.PARK:
		place = "Parque"
	elif activity == Inhabitant.Activity.BUY_FOOD and place.is_empty():
		place = "Comercio" if visit != null else ""
	if _citizen._movement == Inhabitant.Movement.WAITING_FOR_TRAM and visit != null and is_instance_valid(visit.tram):
		label = "Esperando el tranvía %d" % visit.tram.line_number
	elif _citizen._movement == Inhabitant.Movement.RIDING_TRAM and is_instance_valid(_citizen._tram):
		label = "En el tranvía %d" % _citizen._tram.line_number
	elif label.is_empty():
		return "En casa" if _citizen._is_inside_home() else "Tiempo libre"
	elif activity == Inhabitant.Activity.PARK:
		place = ""
	return label if place.is_empty() else "%s · %s" % [label, place]


func _request_building(home: bool) -> void:
	if not _valid_citizen():
		return
	var building := (_citizen.home_building if home else _citizen._workplace) as Building
	if _available_building(building):
		building_requested.emit(building, _citizen.family if home else null)


func _available_building(building: Building) -> bool:
	return is_instance_valid(building) and not building.is_queued_for_deletion()


func _building_title(building: Building) -> String:
	return BuildingPanel.BUILDING_TITLES[building.kind()]


func _fit_panel() -> void:
	if not visible:
		return
	var bottom := get_viewport().get_visible_rect().end.y
	if is_instance_valid(_build_controls):
		var tools_rect := _build_controls.get_global_rect()
		if tools_rect.end.x > get_global_rect().position.x:
			bottom = minf(bottom, tools_rect.position.y)
	var body: VBoxContainer = %Body
	var scroll: ScrollContainer = %Scroll
	var details: VBoxContainer = $Details
	var padding := get_theme_stylebox("panel").get_minimum_size().y
	var fixed_height := padding + details.get_theme_constant("separation") * (details.get_child_count() - 1)
	for child: Control in details.get_children():
		if child != scroll:
			fixed_height += child.get_combined_minimum_size().y
	var available := maxf(0, bottom - get_global_rect().position.y - fixed_height - 16)
	var height := minf(available, body.get_combined_minimum_size().y)
	if scroll.custom_minimum_size.y != height:
		scroll.custom_minimum_size.y = height
		reset_size.call_deferred()
