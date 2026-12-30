extends PanelContainer

signal closed
signal housing_upgrade_requested
signal property_repurchase_requested
signal economy_requested
signal residents_requested
signal resident_selected(citizen: Building.Inhabitant)

const BalanceText := preload("res://ui/balance_text.gd")
const Currency := preload("res://world/economy/currency.gd")
const Building := preload("res://buildings/building.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const PoliceStation := preload("res://buildings/police_station.gd")
const SecurityManager := preload("res://crime/security_manager.gd")
const PrisonPanel := preload("res://ui/panels/prison_panel.tscn")
const BUILDING_TITLES := ["Vivienda de densidad media", "Industria", "Comercio", "Banco Central", "Comisaría",
	"Cárcel", "Cámara de vigilancia", "Valla", "Farola", "Cementerio", "Vivienda de baja densidad",
	"Casa de Gobierno", "Vivienda de alta densidad", "Chabola", "Vivienda social"]
const BUILDING_CAPTIONS := ["Familias alojadas", "Capacidad", "En atención", "", "En turno", "", "", "", "",
	"Cuerpos almacenados", "Familias alojadas", "", "Familias alojadas", "Familias alojadas", "Familias alojadas"]

enum BusinessSection { TODAY, YESTERDAY, COSTS }

var _building_residents_loaded := false
var _family_cards: Dictionary[int, PanelContainer] = {}
var _selected_family: Building.Inhabitant.Family
var _economy: CityEconomy
var _build_controls: Control
var _city: Node2D
var _security_building: Building
var _security_toggle: Button
var _security_content: VBoxContainer
var _security_meter: ProgressBar
var _security_level: Label
var _upgrade_rows: Dictionary[String, Button] = {}
var _prison_panel: VBoxContainer
var _work_shifts: VBoxContainer
var _patrol_controls: VBoxContainer
var _patrol_status: Label
var _patrol_buttons: Dictionary[String, Button] = {}
var _funeral_details: Label
var _funeral_card: PanelContainer
var _governor_details: Label
var _governor_card: PanelContainer
var _governor_button: Button
var _governor: Building.Inhabitant
var _business_owner: Building.Inhabitant
var _property_owner_button: Button
var _property_owner_id := 0
var _property_rent_label: Label
var _repurchase_button: Button
var _owner_button: Button
var _economy_button: Button
var _compact_detail := false
var _shift_buttons: Array[Button] = []
var _shift_rosters: Array[Label] = []
var _business_toggles: Array[Button] = []
var _business_details: Array[RichTextLabel] = []
var _business_result_card: PanelContainer
var _business_result: Label
var _business_summaries := PackedStringArray(["Hoy", "Ayer", "Precios y costes"])


func configure(economy: CityEconomy, build_controls: Control) -> void:
	_economy = economy
	_build_controls = build_controls


func bind_security(city: Node2D) -> void:
	_city = city


func _ready() -> void:
	%ResidentsToggle.toggled.connect(_on_residents_toggled)
	%UpgradeHousing.pressed.connect(housing_upgrade_requested.emit)
	%ResidentList.meta_clicked.connect(_on_resident_clicked)
	_owner_button = Button.new()
	_owner_button.theme_type_variation = &"MenuPrimaryButton"
	_owner_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_owner_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_owner_button.pressed.connect(func() -> void:
		if is_instance_valid(_business_owner):
			_on_resident_clicked(_business_owner.get_instance_id()))
	$Details.add_child(_owner_button)
	_property_owner_button = Button.new()
	_property_owner_button.theme_type_variation = &"MenuPrimaryButton"
	_property_owner_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_property_owner_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_property_owner_button.pressed.connect(func() -> void: _on_resident_clicked(_property_owner_id))
	$Details.add_child(_property_owner_button)
	_property_rent_label = Label.new()
	_property_rent_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	$Details.add_child(_property_rent_label)
	_repurchase_button = Button.new()
	_repurchase_button.theme_type_variation = &"MenuPrimaryButton"
	_repurchase_button.pressed.connect(property_repurchase_requested.emit)
	$Details.add_child(_repurchase_button)
	_economy_button = Button.new()
	_economy_button.theme_type_variation = &"MenuPrimaryButton"
	_economy_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_economy_button.text = "Abrir Economía"
	_economy_button.pressed.connect(economy_requested.emit)
	$Details.add_child(_economy_button)
	%EmployeesToggle.toggled.connect(func(expanded: bool) -> void:
		%EmployeeSettings.visible = expanded
		%EmployeesToggle.text = "▾ Empleados" if expanded else "▸ Empleados"
		_fit_building_panel.call_deferred())
	%StaffCount.value_changed.connect(func(value: float) -> void:
		if _city != null and %GovernorEmployees.visible:
			_city.set_governor_staff(roundi(value)))
	%StaffWage.value_changed.connect(func(value: float) -> void:
		if _city != null and %GovernorEmployees.visible:
			_city.set_governor_wage(roundi(value * Currency.UNIT)))
	get_viewport().size_changed.connect(_fit_building_panel)
	for section in _business_summaries.size():
		var card := PanelContainer.new()
		card.theme_type_variation = &"DetailCard"
		%BusinessDetails.add_child(card)
		var content := VBoxContainer.new()
		card.add_child(content)
		var toggle := Button.new()
		toggle.toggle_mode = true
		toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
		toggle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var header := HBoxContainer.new()
		content.add_child(header)
		toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(toggle)
		if section == BusinessSection.YESTERDAY:
			_business_result_card = PanelContainer.new()
			_business_result_card.theme_type_variation = &"DetailBalance"
			_business_result_card.hide()
			_business_result_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
			header.add_child(_business_result_card)
			_business_result = Label.new()
			_business_result_card.add_child(_business_result)
		_business_toggles.append(toggle)
		var details := RichTextLabel.new()
		details.theme_type_variation = &"BalanceText"
		details.bbcode_enabled = true
		details.fit_content = true
		details.scroll_active = false
		details.mouse_filter = Control.MOUSE_FILTER_IGNORE
		details.hide()
		content.add_child(details)
		_business_details.append(details)
		toggle.toggled.connect(_toggle_business_section.bind(section))
	var body: VBoxContainer = %Body
	_patrol_controls = VBoxContainer.new()
	body.add_child(_patrol_controls)
	_patrol_controls.hide()
	_patrol_status = Label.new()
	_patrol_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_patrol_controls.add_child(_patrol_status)
	for caption: String in ["Trazar ruta", "Editar ruta", "Deshacer punto", "Cerrar circuito",
			"Guardar ruta", "Cancelar", "Eliminar ruta"]:
		var button := Button.new()
		button.text = caption
		button.pressed.connect(_patrol_action.bind(caption))
		_patrol_controls.add_child(button)
		_patrol_buttons[caption] = button
		if caption in ["Trazar ruta", "Guardar ruta"]:
			button.theme_type_variation = &"MenuPrimaryButton"
	_work_shifts = VBoxContainer.new()
	body.add_child(_work_shifts)
	_work_shifts.hide()
	for shift in Building.Inhabitant.POLICE_SHIFT_COUNT:
		var card := PanelContainer.new()
		card.theme_type_variation = &"DetailCard"
		_work_shifts.add_child(card)
		var content := VBoxContainer.new()
		card.add_child(content)
		var toggle := Button.new()
		toggle.toggle_mode = true
		toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
		content.add_child(toggle)
		_shift_buttons.append(toggle)
		var roster := Label.new()
		roster.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		roster.hide()
		content.add_child(roster)
		_shift_rosters.append(roster)
		toggle.toggled.connect(func(expanded: bool) -> void:
			roster.visible = expanded
			_fit_building_panel.call_deferred())
	_prison_panel = PrisonPanel.instantiate()
	body.add_child(_prison_panel)
	_funeral_card = PanelContainer.new()
	_funeral_card.theme_type_variation = &"DetailCard"
	body.add_child(_funeral_card)
	_funeral_details = Label.new()
	_funeral_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_funeral_card.add_child(_funeral_details)
	_governor_card = PanelContainer.new()
	_governor_card.theme_type_variation = &"DetailCard"
	body.add_child(_governor_card)
	_governor_details = Label.new()
	_governor_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_governor_card.add_child(_governor_details)
	_governor_button = Button.new()
	_governor_button.text = "Inspeccionar gobernador"
	_governor_button.pressed.connect(func() -> void:
		if _city != null and is_instance_valid(_governor):
			_city._ui.open_citizen_panel(_governor)
	)
	$Details.add_child(_governor_button)
	_governor_button.theme_type_variation = &"MenuPrimaryButton"
	_governor_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_security_toggle = Button.new()
	_security_toggle.toggle_mode = true
	_security_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_security_toggle.text = "▸ Seguridad"
	body.add_child(_security_toggle)
	_security_content = VBoxContainer.new()
	_security_content.hide()
	body.add_child(_security_content)
	_security_level = Label.new()
	_security_content.add_child(_security_level)
	_security_meter = ProgressBar.new()
	_security_meter.max_value = 300.0
	_security_meter.custom_minimum_size.y = 12.0
	_security_meter.show_percentage = false
	_security_content.add_child(_security_meter)
	for id in SecurityManager.UPGRADE_COSTS:
		var row := Button.new()
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.pressed.connect(_buy_security_upgrade.bind(id))
		_security_content.add_child(row)
		_upgrade_rows[id] = row
	_security_toggle.toggled.connect(func(expanded: bool) -> void:
		_security_content.visible = expanded
		_security_toggle.text = "▾ Seguridad" if expanded else "▸ Seguridad"
		_fit_building_panel.call_deferred())


func open(family: Building.Inhabitant.Family = null) -> void:
	_selected_family = family
	_security_toggle.button_pressed = false
	%EmployeesToggle.button_pressed = false
	for toggle in _shift_buttons:
		toggle.button_pressed = false
	for toggle in _business_toggles:
		toggle.button_pressed = false
	_building_residents_loaded = false
	%ResidentList.text = ""
	for card: PanelContainer in _family_cards.values():
		%FamilyCards.remove_child(card)
		card.queue_free()
	_family_cards.clear()
	var show_family := family != null
	%ResidentsToggle.set_pressed_no_signal(show_family)
	_on_residents_toggled(show_family)
	show()
	%Scroll.scroll_vertical = 0


func close() -> bool:
	if not visible:
		return false
	hide()
	closed.emit()
	return true


func _on_resident_clicked(metadata: Variant) -> void:
	var citizen := instance_from_id(int(metadata)) as Building.Inhabitant
	if is_instance_valid(citizen) and not citizen.is_queued_for_deletion():
		resident_selected.emit(citizen)


func _on_residents_toggled(expanded: bool) -> void:
	if expanded and not _building_residents_loaded:
		residents_requested.emit()
	%FamilyCards.visible = expanded
	%ResidentList.visible = expanded and not %ResidentList.text.is_empty()
	var caption := "Familia" if _selected_family != null else "Familias alojadas"
	%ResidentsToggle.text = "%s %s" % ["▾" if expanded else "▸", caption]
	_fit_building_panel.call_deferred()


func _show_business_balance(business: Building) -> void:
	_business_owner = business.business_owner
	var has_owner := is_instance_valid(_business_owner) and not _business_owner.is_queued_for_deletion()
	_owner_button.visible = has_owner
	if has_owner:
		_owner_button.text = "Titular · %s  ›" % _business_owner.full_name
	var caption := "Saldo familiar" if has_owner else "Sin propietario · Saldo actual"
	var details := "%s · %s" % [caption, BalanceText.format_balance(self, business.balance, true, true)]
	if %BusinessBalance.text != details:
		%BusinessBalance.text = details


func refresh_residents() -> void:
	_building_residents_loaded = false
	if visible and %ResidentsToggle.visible and %ResidentsToggle.button_pressed:
		residents_requested.emit()
		_fit_building_panel.call_deferred()


func update_residents(residents: Array[Building.Inhabitant]) -> void:
	if _selected_family != null:
		residents = residents.filter(func(resident: Building.Inhabitant) -> bool:
			return resident.family == _selected_family)
	var rows := PackedStringArray()
	if residents.is_empty():
		rows.append("Sin habitantes")
	var families := {}
	var representatives: Dictionary[Building.Inhabitant.Family, String] = {}
	var leaving := PackedStringArray()
	for resident in residents:
		var age_text := "1 año" if resident.age == 1 else "%d años" % resident.age
		var row := "•  [url=%d]%s[/url] · %s" % [
			resident.get_instance_id(), resident.full_name.replace("[", "[lb]"), age_text,
		]
		if is_instance_valid(resident.home_building) and resident.home_building.kind() == Building.Kind.INFORMAL_HOME:
			var minutes := resident.known_commute_minutes()
			if minutes >= 0:
				row += " · %d min al trabajo" % minutes
		if resident.family == null:
			leaving.append(row)
		else:
			if not families.has(resident.family):
				families[resident.family] = []
				representatives[resident.family] = resident.full_name
			families[resident.family].append(row)
	var displayed_families: Array[int] = []
	for family: Building.Inhabitant.Family in families:
		var id := family.get_instance_id()
		displayed_families.append(id)
		var card: PanelContainer = _family_cards.get(id)
		if card == null:
			card = _create_family_card()
			_family_cards[id] = card
		var members: Array = families[family]
		var details := PackedStringArray()
		if family.settlement_previous_rent > 0:
			details.append("Alquiler anterior: %s/día" % Currency.format_amount(family.settlement_previous_rent))
		details.append_array(PackedStringArray(members))
		var content := card.get_node("Content")
		var summary: Button = content.get_node("Summary/Toggle")
		var caption := "%s\n%d %s · %d ud. de comida" % [
			representatives[family],
			members.size(), "persona" if members.size() == 1 else "personas", family.food_stock,
		]
		summary.set_meta(&"caption", caption)
		_set_family_caption(summary)
		var balance: Label = content.get_node("Summary/Balance/Value")
		balance.text = ("+" if family.balance > 0 else "") + Currency.format_amount(family.balance, true)
		if family.balance == 0:
			balance.add_theme_color_override("font_color", get_theme_color(&"ink", &"DetailPanel"))
		else:
			balance.add_theme_color_override("font_color", BalanceText.balance_color(self, family.balance))
		var people: RichTextLabel = content.get_node("People")
		var people_text := "\n".join(details)
		if people.text != people_text:
			people.text = people_text
	for id: int in _family_cards.keys():
		if not displayed_families.has(id):
			var card: PanelContainer = _family_cards[id]
			%FamilyCards.remove_child(card)
			card.queue_free()
			_family_cards.erase(id)
	if not leaving.is_empty():
		rows.append("De salida de la ciudad")
		rows.append_array(leaving)
	%ResidentList.text = "\n".join(rows)
	%ResidentList.visible = %ResidentsToggle.button_pressed and not rows.is_empty()
	_building_residents_loaded = true


func _create_family_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = &"DetailCard"
	var content := VBoxContainer.new()
	content.name = "Content"
	card.add_child(content)
	var summary := HBoxContainer.new()
	summary.name = "Summary"
	content.add_child(summary)
	var toggle := Button.new()
	toggle.name = "Toggle"
	toggle.toggle_mode = true
	toggle.set_pressed_no_signal(_selected_family != null)
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_child(toggle)
	var balance_card := PanelContainer.new()
	balance_card.name = "Balance"
	balance_card.theme_type_variation = &"DetailBalance"
	summary.add_child(balance_card)
	var balance := Label.new()
	balance.name = "Value"
	balance_card.add_child(balance)
	var people := RichTextLabel.new()
	people.name = "People"
	people.bbcode_enabled = true
	people.fit_content = true
	people.scroll_active = false
	people.visible = toggle.button_pressed
	people.meta_clicked.connect(_on_resident_clicked)
	content.add_child(people)
	toggle.toggled.connect(func(expanded: bool) -> void:
		people.visible = expanded
		_set_family_caption(toggle)
		_fit_building_panel.call_deferred())
	%FamilyCards.add_child(card)
	return card


func _set_family_caption(toggle: Button) -> void:
	toggle.text = "%s %s" % ["▾" if toggle.button_pressed else "▸", toggle.get_meta(&"caption")]


func update_property(building: Building, price: int, rent_rate: int) -> void:
	_property_owner_button.visible = building.private_property
	_property_rent_label.visible = building.private_property
	_repurchase_button.visible = building.private_property
	if not building.private_property:
		return
	var owner := building.property_owner
	var has_owner := is_instance_valid(owner) and not owner.is_queued_for_deletion()
	_property_owner_id = owner.get_instance_id() if has_owner else 0
	_property_owner_button.disabled = not has_owner
	_property_owner_button.text = "Propietario del inmueble · %s  ›" % owner.full_name if has_owner else "Herencia sin titular"
	if Building.is_residential(building.kind()):
		_property_rent_label.text = "Tarifa de alquiler · %s por persona y día" % Currency.format_amount(_economy.housing_rent())
	else:
		_property_rent_label.text = "Alquiler · %s por módulo y día" % Currency.format_amount(rent_rate)
	_repurchase_button.text = "Recomprar · %s" % Currency.format_amount(price) if price >= 0 else "Recomprar"
	_repurchase_button.disabled = price < 0 or not _economy.can_afford(price)


func update_condition(days: int, health: int) -> void:
	var value := "%d %s" % [days, "día" if days == 1 else "días"]
	%BuildingAge.text = "Antigüedad: " + value
	%BuildingHealth.text = "Salud: %d %%" % health
	if _compact_detail:
		%BuildingCapacity.text = value


func update_details(building: Building, rent_rate: int, wage: int, housing_upgrade_cost: int,
		texture: Texture2D, reservations: int) -> void:
	_patrol_controls.visible = building is PoliceStation and _city != null
	if _patrol_controls.visible:
		var route: Dictionary = _city.patrol_route_controls(building)
		_patrol_status.text = route.status
		for caption: String in _patrol_buttons:
			_patrol_buttons[caption].visible = caption in route.buttons
			_patrol_buttons[caption].disabled = caption in route.disabled
	var kind := building.kind()
	%UpgradeHousing.visible = housing_upgrade_cost >= 0
	if %UpgradeHousing.visible:
		var target_density := "densidad media" if kind == Building.Kind.LOW_DENSITY_RESIDENTIAL else "densidad alta"
		%UpgradeHousing.text = "Mejorar a %s · %s" % [target_density, Currency.format_amount(housing_upgrade_cost)]
		%UpgradeHousing.disabled = not _economy.can_afford(housing_upgrade_cost)
		%UpgradeHousing.tooltip_text = "Saldo municipal insuficiente" if %UpgradeHousing.disabled else ""
	var capacity := building.group_capacity()
	var used: int = building.officers_on_duty() if building is PoliceStation else building.group_occupancy()
	var is_cemetery := kind == Building.Kind.CEMETERY
	var is_residential := Building.is_residential(kind)
	_security_toggle.visible = not is_cemetery
	_security_content.visible = not is_cemetery and _security_toggle.button_pressed
	_funeral_card.visible = is_cemetery and _city != null
	_governor = building.get("governor") if kind == Building.Kind.GOVERNMENT_HOUSE else null
	_governor_card.visible = is_instance_valid(_governor)
	_governor_button.visible = _governor_card.visible
	%GovernorEmployees.visible = _governor_card.visible and _city != null
	if %GovernorEmployees.visible:
		var limit: int = _city.governor_staff_limit()
		if %StaffCount.max_value != limit:
			%StaffCount.set_block_signals(true)
			%StaffCount.max_value = limit
			%StaffCount.set_block_signals(false)
		%StaffCount.set_value_no_signal(building.group_job_capacity())
		%StaffCount.editable = limit > 0
		%StaffLabel.text = "Puestos de trabajo · Máximo %d" % limit
		%StaffWage.set_value_no_signal(float(wage) / Currency.UNIT)
	if _governor_card.visible:
		_governor_details.text = "%s\nSalud %d / 100 · Energía %d / 100\nDespensa: %d raciones · %s" % [
			_governor.full_name, _governor.health, roundi(_governor.energy), building.get("food_stock"),
			"Ha comido hoy" if _governor.has_eaten_today() else "Aún no ha comido",
		]
	if is_residential and _city != null:
		used = _city._family_count(building)
	elif _funeral_card.visible:
		var counts: Vector2i = _city._funerals.counts(building)
		used = counts.x
		_funeral_details.text = "Plazas reservadas  %d\nCuerpos pendientes en la ciudad  %d\nSueldo por turno  %s\nCoste diario con la plantilla actual  %s\nCoste por módulo  %s" % [
			counts.y, _city._funerals.pending_count(), Currency.format_amount(wage),
			Currency.format_amount(wage * building.employment_service().assigned_jobs()),
			Currency.format_amount(_economy.indexed_price(Building.construction_cost(kind))),
		]
	%BuildingTitle.text = BUILDING_TITLES[kind]
	%BuildingTitle.add_theme_color_override("font_color", get_theme_color(&"closed", &"DetailPanel"))
	_compact_detail = kind in [Building.Kind.SECURITY_CAMERA, Building.Kind.SECURITY_FENCE, Building.Kind.SECURITY_LIGHT]
	%BuildingAge.visible = not _compact_detail
	%BuildingPreview.visible = texture != null
	%BuildingSprite.texture = texture
	%BuildingSprite.custom_minimum_size.y = 110.0 if _compact_detail else 136.0
	%HousingRent.visible = kind in [Building.Kind.INFORMAL_HOME, Building.Kind.SOCIAL_HOUSING]
	%BuildingJobsCard.visible = building.employment_service() != null
	if not Building.is_business(kind):
		_owner_button.hide()
	_economy_button.visible = kind == Building.Kind.CENTRAL_BANK
	var caption: String = BUILDING_CAPTIONS[kind]
	var value := "%d / %d" % [used, capacity]
	var secondary := ""
	var meter_capacity := capacity
	match kind:
		Building.Kind.INDUSTRIAL:
			caption = "Producción hoy"
			value = "%d ud." % building.today.produced
			secondary = "%d ud. en stock" % building.inventory
			meter_capacity = 0
		Building.Kind.COMMERCIAL:
			caption = "Vendidas hoy"
			value = "%d ud." % building.today.sold
			used = building.inventory
			meter_capacity = building.stock_target()
			secondary = "%d / %d en stock · %d / %d en atención" % [used, meter_capacity, building.group_occupancy(), capacity]
		Building.Kind.CENTRAL_BANK:
			caption = "Seguridad"
			used = _security_score(building)
			meter_capacity = 300
			value = "%d / %d" % [used, meter_capacity]
		Building.Kind.POLICE_STATION:
			caption = "Agentes en turno"
		Building.Kind.PRISON:
			caption = "Personas en prisión"
			used = _city._crime.prison_occupancy(building) if _city != null else 0
			value = "%d / %d" % [used, capacity]
		Building.Kind.CEMETERY:
			caption = "Ocupación"
			secondary = "Cuerpos almacenados"
		Building.Kind.GOVERNMENT_HOUSE:
			caption = "Gobierno"
			value = _governor.full_name if is_instance_valid(_governor) else "Sin titular"
			if is_instance_valid(_governor):
				secondary = "En el edificio" if _governor.current_inside_building() == building else "Fuera del edificio"
			meter_capacity = 0
		_:
			if _compact_detail:
				caption = "Antigüedad"
				value = %BuildingCapacity.text
				secondary = "Seguridad urbana"
				meter_capacity = 0
			elif is_residential:
				var free := maxi(0, capacity - used - reservations)
				secondary = ("%d plaza libre" if free == 1 else "%d plazas libres") % free
				if reservations > 0:
					secondary += "\n" + ("%d reservada" if reservations == 1 else "%d reservadas") % reservations
	%BuildingCapacityCaption.text = caption
	%BuildingCapacity.text = value
	%BuildingCapacity.add_theme_font_size_override("font_size", 25 if kind == Building.Kind.GOVERNMENT_HOUSE else 36)
	%BuildingSecondary.text = secondary
	%BuildingSecondary.visible = not secondary.is_empty()
	%BuildingMeter.visible = meter_capacity > 0
	%BuildingMeter.set_counts(used, meter_capacity, reservations)
	%ResidentsToggle.visible = is_residential
	%FamilyCards.visible = is_residential and %ResidentsToggle.button_pressed
	%ResidentList.visible = %FamilyCards.visible and not %ResidentList.text.is_empty()
	var employment := building.employment_service()
	if employment != null:
		%BuildingJobs.text = "%d / %d" % [employment.assigned_jobs(), building.group_job_capacity()]
	%BusinessCard.visible = Building.is_business(kind)
	_work_shifts.visible = employment != null
	if employment != null:
		_update_work_shifts(building, employment)
	if building is Industry:
		_update_industry_details(building, rent_rate, wage)
	elif building is Commerce:
		_update_commerce_details(building, rent_rate, wage)
	_prison_panel.visible = kind == Building.Kind.PRISON
	if _prison_panel.visible and _city != null:
		_prison_panel.refresh(building, _city, wage)
	_update_security(building)
	_fit_building_panel.call_deferred()


func _patrol_action(caption: String) -> void:
	_city.edit_patrol_route(caption)


func _update_work_shifts(building: Building, employment: Building.ServiceQueue) -> void:
	var shift_count := building.employment_shift_count()
	for shift in _shift_buttons.size():
		var toggle := _shift_buttons[shift]
		toggle.get_parent().get_parent().visible = shift < shift_count
		if shift >= shift_count:
			continue
		var start := building.work_shift_start(shift) / 60
		var end := (start + Building.Inhabitant.WORK_SHIFT_MINUTES / 60) % 24
		var arrow := "▾" if toggle.button_pressed else "▸"
		toggle.text = "%s  %02d:00–%02d:00   %d / %d" % [
			arrow, start, end, employment.jobs_in_shift(shift), building.jobs_per_shift(shift)]
	if not _shift_buttons.any(func(toggle: Button) -> bool: return toggle.button_pressed and toggle.is_visible_in_tree()):
		return
	var rosters: Array[PackedStringArray] = [PackedStringArray(), PackedStringArray(), PackedStringArray()]
	var is_station := building is PoliceStation
	var responding: Dictionary = _city._crime._responding_officers() if is_station and _city != null else {}
	for id in employment.employee_ids():
		var shift := employment.job_shift(id)
		if not _shift_buttons[shift].button_pressed:
			continue
		var worker := instance_from_id(id) as Building.Inhabitant
		if not is_instance_valid(worker) or worker.is_queued_for_deletion():
			continue
		var status := "Dormido" if worker.is_sleeping() else "Fuera de turno"
		if worker.duty_workplace() == building:
			status = "De servicio" if is_station else "En turno"
			if responding.has(worker):
				status = "Atendiendo un aviso"
			elif is_station and _city != null and _city._police.is_patrolling(worker):
				status = "Patrullando"
		elif building.kind() == Building.Kind.GOVERNMENT_HOUSE and worker.governor_food_errand:
			status = "Llevando comida" if worker.governor_food_cargo > 0 else "Comprando comida"
		elif worker.is_on_weekly_rest():
			status = "Día libre"
		var worker_name := worker.full_name
		if worker == building.business_owner:
			worker_name += " · Propietario · Sin sueldo"
		rosters[shift].append("%s · %s" % [worker_name, status])
	for shift in shift_count:
		if _shift_buttons[shift].button_pressed:
			rosters[shift].sort()
			_shift_rosters[shift].text = "Sin personal asignado" if rosters[shift].is_empty() else "\n".join(rosters[shift])


func _security_score(building: Building) -> int:
	if _city == null:
		return 0
	return roundi(_city._crime.security.building_security(building,
		_city._modules_by_entrance.get(building, {}), _city._police.covers(building.global_position)))


func _update_security(building: Building) -> void:
	_security_building = building
	if _city == null or not _security_content.visible:
		return
	var allowed := SecurityManager.allowed_upgrades(building.kind())
	var level := _security_score(building)
	if building.kind() == Building.Kind.CENTRAL_BANK:
		%BuildingCapacity.text = "%d / 300" % level
		%BuildingMeter.set_counts(level, 300)
	_security_level.text = "Nivel de seguridad · %d / 300" % level
	_security_meter.value = level
	var municipal := not building.private_property and SecurityManager.municipal(building.kind())
	for id in _upgrade_rows:
		var row := _upgrade_rows[id]
		row.visible = id in allowed
		var installed := building.security_upgrades.has_upgrade(id)
		var price := _economy.indexed_price(SecurityManager.UPGRADE_COSTS[id])
		var title: String = SecurityManager.UPGRADE_TITLES[id]
		if installed:
			row.text = "✓ %s · Instalada" % title
		elif municipal:
			row.text = "%s · Comprar por %s" % [title, Currency.format_amount(price)]
		else:
			row.text = "%s · Pendiente" % title
		row.disabled = installed or not municipal or not _economy.can_afford(price)


func _buy_security_upgrade(id: String) -> void:
	if _city != null and is_instance_valid(_security_building) and not _security_building.private_property:
		_city._crime.security.buy_municipal(_security_building, id, _economy)
		_update_security(_security_building)


func _update_business_section(section: BusinessSection, summary: String, details: String) -> void:
	_business_summaries[section] = summary
	_business_details[section].text = details
	var toggle := _business_toggles[section]
	toggle.text = "%s %s" % ["▾" if toggle.button_pressed else "▸", summary]
	toggle.tooltip_text = summary


func _toggle_business_section(expanded: bool, section: int) -> void:
	_business_details[section].visible = expanded
	_business_toggles[section].text = "%s %s" % ["▾" if expanded else "▸", _business_summaries[section]]
	_fit_building_panel.call_deferred()


func _update_business_close(summary: String, details: String, amount: Variant = null) -> void:
	_business_result_card.visible = amount != null
	if amount != null:
		_business_result.text = ("+" if amount > 0 else "") + Currency.format_amount(int(amount), true)
		var color := get_theme_color(&"ink", &"DetailPanel") if amount == 0 else BalanceText.balance_color(self, amount)
		_business_result.add_theme_color_override("font_color", color)
	_update_business_section(BusinessSection.YESTERDAY, summary, details)


func _update_industry_details(industry: Industry, rent_rate: int, wage: int) -> void:
	_show_business_balance(industry)
	_update_business_section(BusinessSection.TODAY,
		"Hoy · %d producidas · %d en stock" % [industry.today.produced, industry.inventory],
		"Producción hoy · %d ud.\nExistencias · %d ud.\nProducción por turno · %d ud." % [
			industry.today.produced, industry.inventory, Industry.PRODUCTS_PER_SHIFT])
	var sale_price := Currency.format_amount(_economy.indexed_price(Industry.PRODUCT_PRICE))
	var cost_details := "Venta local y exportación · %s/u\nCoste salarial · %s/u\nAlquiler diario · %s" % [
		sale_price, Currency.format_amount(roundi(float(wage) / Industry.PRODUCTS_PER_SHIFT)),
		Currency.format_amount(industry.daily_rent(rent_rate), true)]
	var environmental_tax_per_unit := _economy.industrial_environmental_tax(1)
	if environmental_tax_per_unit > 0:
		cost_details += "\nTasa ambiental · %s/u" % Currency.format_amount(environmental_tax_per_unit)
	_update_business_section(BusinessSection.COSTS, "Precios y costes · %s/u de venta" % sale_price, cost_details)
	var close := industry.yesterday
	if close.is_empty():
		_update_business_close("Ayer · Sin datos", "Aún no hay un cierre diario.")
		return
	var environmental_tax := int(close.get("environmental_tax", 0))
	var result: int = close.revenue - close.wages - close.rent - environmental_tax

	var close_details := "Vendidas a tiendas · %d ud.\nExportadas · %d ud.\nIngresos · %s\nSalarios · %s\nAlquiler · %s" % [
		close.local, close.exported, Currency.format_amount(close.revenue, true),
		Currency.format_amount(close.wages, true), Currency.format_amount(close.rent, true)]
	if environmental_tax > 0:
		close_details += "\nTasa ambiental · %s" % Currency.format_amount(environmental_tax, true)
	close_details += "\nResultado · %s" % BalanceText.format_balance(self, result, true, true)
	_update_business_close("Ayer · Resultado", close_details, result)


func _update_commerce_details(shop: Commerce, rent_rate: int, wage: int) -> void:
	var price := _economy.indexed_price(Building.Inhabitant.FOOD_PRICE)
	var subsidy := _economy.food_subsidy_per_unit(price)
	var local_price := _economy.indexed_price(Industry.PRODUCT_PRICE)
	var base_import_price := _economy.indexed_price(Commerce.IMPORT_PRICE)
	var duty := _economy.food_import_duty(base_import_price)
	var import_price := base_import_price + duty
	var price_details := Currency.format_amount(price - subsidy) + "/u"
	if subsidy > 0:
		price_details += " · Bonificación %s/u" % Currency.format_amount(subsidy)
	var import_details := Currency.format_amount(import_price) + "/u"
	if duty > 0:
		import_details += " · Arancel incluido %s/u" % Currency.format_amount(duty)
	_show_business_balance(shop)
	_update_business_section(BusinessSection.TODAY,
		"Hoy · %d vendidas · %d/%d en stock" % [shop.today.sold, shop.inventory, shop.stock_target()],
		"Vendidas hoy · %d ud.\nExistencias · %d ud.\nObjetivo de reposición · %d ud." % [
			shop.today.sold, shop.inventory, shop.stock_target()])
	_update_business_section(BusinessSection.COSTS,
		"Precios y costes · %s/u al habitante" % Currency.format_amount(price - subsidy),
		("Precio al habitante · %s\nCompra local · %s/u · Margen %s/u\nImportación · %s · Margen %s/u\n" +
		"Salario por turno · %s\nAlquiler diario · %s") % [
			price_details, Currency.format_amount(local_price),
			BalanceText.format_balance(self, price - local_price), import_details,
			BalanceText.format_balance(self, price - import_price), Currency.format_amount(wage),
			Currency.format_amount(shop.daily_rent(rent_rate), true),
		])
	var close := shop.yesterday
	if close.is_empty():
		_update_business_close("Ayer · Sin datos", "Aún no hay un cierre diario.")
		return
	var margin: int = close.revenue - close.cost

	_update_business_close("Ayer · Margen bruto",
		"Vendidas · %d ud.\nRecibidas de fábricas · %d ud.\nImportadas · %d ud.\nIngresos · %s\nMargen bruto · %s" % [
			close.sold, close.local, close.imported, Currency.format_amount(close.revenue, true),
			BalanceText.format_balance(self, margin, true, true)], margin)


func _fit_building_panel() -> void:
	if _build_controls == null or not is_inside_tree():
		return
	var body: VBoxContainer = %Body
	var scroll: ScrollContainer = %Scroll
	var details: VBoxContainer = $Details

	var panel_style := get_theme_stylebox("panel")
	var bottom := get_viewport().get_visible_rect().end.y
	var tools_rect: Rect2 = _build_controls.get_global_rect()
	if tools_rect.end.x > get_global_rect().position.x:
		bottom = minf(bottom, tools_rect.position.y)
	var available := bottom - offset_top - 16.0
	available -= panel_style.get_minimum_size().y
	for child: Control in details.get_children():
		if child != scroll and child.visible:
			available -= child.get_combined_minimum_size().y + details.get_theme_constant("separation")
	var height := minf(body.get_combined_minimum_size().y, maxf(0.0, available))
	if scroll.custom_minimum_size.y != height:
		scroll.custom_minimum_size.y = height
		reset_size.call_deferred()
