extends CanvasLayer

signal build_requested(kind: Building.Kind)
signal park_requested
signal tram_toggled(enabled: bool)
signal street_toggled(enabled: bool)
signal bulldozer_toggled(enabled: bool)
signal build_tab_changed(tab: int)
signal session_menu_changed(open: bool)
signal game_speed_changed(multiplier: int)
signal simulation_pause_changed(paused: bool)
signal save_requested
signal leave_requested(save_first: bool)
signal building_panel_closed
signal building_residents_requested
signal citizen_changed(citizen: Building.Inhabitant)
signal negative_family_selected(family: Building.Inhabitant.Family)

const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const BalancesPanel := preload("res://ui/panels/balances_panel.gd")
const BalanceText := preload("res://ui/balance_text.gd")
const TramPanel := preload("res://ui/panels/tram_panel.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const Currency := preload("res://world/economy/currency.gd")
const Building := preload("res://buildings/building.gd")
const Park := preload("res://buildings/park.gd")
const CityLaws := preload("res://laws/city_laws.gd")
const LawsPanel := preload("res://laws/laws_panel.gd")
const WikiPanel := preload("res://ui/panels/wiki_panel.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const EconomyPanel := preload("res://ui/panels/economy_panel.gd")
const BuildingPanel := preload("res://ui/panels/building_panel.gd")
const CitizenPanel := preload("res://ui/panels/citizen_panel.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const Residential := preload("res://buildings/residential.gd")
const Cemetery := preload("res://buildings/cemetery.gd")
const PedestrianStreet := preload("res://world/transport/pedestrian_street.gd")
const SecurityPanel := preload("res://ui/panels/security_panel.tscn")
const CrimeSystem := preload("res://crime/crime_system.gd")
const SecurityOverlay := preload("res://ui/security_overlay.gd")
const BUILD_MENU_TRANSITION_SECONDS := 0.26

var _build_menu_tween: Tween
var _construction_mode_active := false
var _build_button_titles: Array[String] = []
var _economy: CityEconomy
var _displayed_minute := -1
var _simulation_minute := -1
var _has_central_bank := false
var _security_build_buttons: Dictionary[Building.Kind, Button] = {}
var _security_build_titles: Dictionary[Building.Kind, String] = {}
var _security_panel: PanelContainer
var _security_legend: PanelContainer
var _security_button: Button
var _overlay_status: Label
var _security_city: Node2D

var _negative_family_count := 0
var _negative_families: Array[Dictionary] = []

@onready var _hud: HBoxContainer = $HUD
@onready var _wealth_stat: RichTextLabel = %WealthStat
@onready var _unemployment_stat: Label = %UnemploymentStat
@onready var _hud_buttons: Array[Button] = [%MoneyCount, %PopulationCount]
@onready var _hud_popovers: Array[PanelContainer] = [$BalancesPanel, $PopulationDetails]
@onready var _hud_chevrons: Array[Label] = [%MoneyChevron, %PopulationChevron]
@onready var _laws_panel: LawsPanel = $LawsPanel
@onready var _balances_panel: BalancesPanel = $BalancesPanel
@onready var _wiki_panel: WikiPanel = $WikiPanel
@onready var _economy_panel: EconomyPanel = $EconomyPanel
@onready var _day_count: Label = %DayCount
@onready var _clock: Label = %Clock
@onready var _game_speed: OptionButton = %GameSpeed
@onready var _build_buttons: Array[Button] = [%Red, %Green, %Blue]
@onready var _tram_panel: TramPanel = $TramPanel
@onready var _building_panel: BuildingPanel = $BuildingPanel
@onready var _citizen_panel: CitizenPanel = $CitizenPanel


func _ready() -> void:
	%SessionButton.pressed.connect(_open_session_menu)
	_game_speed.item_selected.connect(_on_game_speed_selected)
	%PauseSimulation.toggled.connect(_on_simulation_pause_toggled)
	%SaveCity.pressed.connect(func() -> void: save_requested.emit())
	%LeaveCity.pressed.connect(_show_leave_confirmation.bind(true))
	%ResumeCity.pressed.connect(_close_session_menu)
	%SaveAndLeave.pressed.connect(func() -> void: leave_requested.emit(true))
	%DiscardCity.pressed.connect(func() -> void: leave_requested.emit(false))
	%CancelLeave.pressed.connect(_show_leave_confirmation.bind(false))
	for index in _build_buttons.size():
		var button := _build_buttons[index]
		_build_button_titles.append(button.text)
		button.icon = _make_swatch(Building.COLORS[index].lightened(0.25))
	%TramTool.icon = _make_swatch(Routes.TramLine.TRACK_COLOR)
	%StreetTool.icon = _make_swatch(PedestrianStreet.STREET_COLOR)
	%ParkTool.icon = _make_swatch(Park.COLOR)
	%CentralBankTool.icon = _make_swatch(Building.COLORS[Building.Kind.CENTRAL_BANK])
	var build_tabs := $BuildControls/Content/Tools/BuildTabs
	_add_security_build_button(build_tabs.get_node("Servicios"), Building.Kind.SECURITY_CAMERA, "Cámara de vigilancia")
	_add_security_build_button(build_tabs.get_node("Servicios"), Building.Kind.SECURITY_FENCE, "Valla de seguridad")
	_add_security_build_button(build_tabs.get_node("Servicios"), Building.Kind.SECURITY_LIGHT, "Foco de seguridad")
	_add_security_build_button(build_tabs.get_node("Gobierno"), Building.Kind.POLICE_STATION, "Comisaría")
	_add_security_build_button(build_tabs.get_node("Gobierno"), Building.Kind.PRISON, "Cárcel")
	_add_security_build_button(build_tabs.get_node("Salud"), Building.Kind.CEMETERY, "Cementerio")
	%LawsButton.pressed.connect(_toggle_laws)
	%WikiButton.pressed.connect(_toggle_wiki)
	_wiki_panel.close_requested.connect(_close_wiki)
	%EconomyButton.pressed.connect(_toggle_economy)
	_economy_panel.close_requested.connect(close_economy)
	_building_panel.closed.connect(building_panel_closed.emit)
	_building_panel.residents_requested.connect(building_residents_requested.emit)
	_building_panel.resident_selected.connect(open_citizen_panel)
	_citizen_panel.citizen_changed.connect(citizen_changed.emit)
	%PopulationAgeToggle.toggled.connect(_toggle_population_ages)
	%NegativeBalancesToggle.toggled.connect(_toggle_negative_families)
	_laws_panel.close_requested.connect(close_laws)
	update_population_age_counts(PackedInt32Array([0, 0, 0, 0, 0]))
	update_average_wealth(0.0)
	for index in _hud_buttons.size():
		_hud_buttons[index].toggled.connect(_toggle_hud_popover.bind(index))
		_hud_popovers[index].minimum_size_changed.connect(_position_hud_popover.bind(index), CONNECT_DEFERRED)
	_hud.resized.connect(_position_hud_popovers)
	get_viewport().size_changed.connect(_position_hud_popovers)


func set_game_speed(multiplier: int) -> void:
	_game_speed.select(_game_speed.get_item_index(multiplier))


func _on_simulation_pause_toggled(paused: bool) -> void:
	%PauseSimulation.text = "▶" if paused else "Ⅱ"
	%PauseSimulation.tooltip_text = "Reanudar simulación" if paused else "Pausar simulación"
	simulation_pause_changed.emit(paused)


func _on_game_speed_selected(index: int) -> void:
	game_speed_changed.emit(_game_speed.get_item_id(index))


func _make_swatch(color: Color) -> ImageTexture:
	var image := Image.create_empty(12, 12, false, Image.FORMAT_RGBA8)
	image.fill_rect(Rect2i(1, 0, 10, 12), color)
	image.fill_rect(Rect2i(0, 1, 12, 10), color)
	return ImageTexture.create_from_image(image)


func update_city_notifications(housing_shortage: bool, stock_warnings: PackedStringArray) -> void:
	$Notifications.update_city_warnings(housing_shortage, stock_warnings)


func show_crime_approach(crime_type: int, minute: int, destination: Vector2) -> void:
	_show_crime_notification(crime_type, "Sospechoso salió hacia el objetivo · %s" % CrimeSystem.CRIME_NAMES[crime_type], minute, destination)


func show_crime_alert(entry: Dictionary) -> void:
	var title: String = CrimeSystem.CRIME_NAMES[int(entry.type)]
	if not entry.success:
		title = "Intento frustrado · %s" % title
	_show_crime_notification(int(entry.type), title, int(entry.minute), SaveGames.read_vector(entry.location))


func _show_crime_notification(crime_type: int, title: String, minute: int, point: Vector2) -> void:
	var is_theft := crime_type in [
		Crime.Type.THEFT_HOME, Crime.Type.THEFT_SHOP, Crime.Type.THEFT_INDUSTRY, Crime.Type.BANK_ROBBERY,
	]
	var expires_at := _simulation_minute + 24 * 60 if is_theft else -1
	$Notifications.show_crime_alert(title, "%02d:%02d · Casilla %d, %d" % [
		minute / 60, minute % 60, floori(point.x / 48.0), floori(point.y / 48.0)], expires_at)
	if pauses_on_crime_alert():
		%PauseSimulation.button_pressed = true


func bind_security(city: Node2D, overlay: SecurityOverlay) -> void:
	_security_city = city
	_building_panel.bind_security(city)
	var glass: Material = $PolicyButtons/LawsButtonPanel.material
	_security_panel = SecurityPanel.instantiate()
	_security_panel.material = glass
	add_child(_security_panel)
	var surface := PanelContainer.new()
	surface.material = glass
	$SecurityButtons.add_child(surface)
	_security_button = Button.new()
	_security_button.text = "Seguridad"
	_security_button.tooltip_text = "Mostrar estadísticas y mapa de seguridad"
	_security_button.theme_type_variation = &"HUDButton"
	_security_button.toggle_mode = true
	_security_button.custom_minimum_size = Vector2(32.0, 31.0)
	surface.add_child(_security_button)
	_security_panel.close_requested.connect(_close_security)
	_security_legend = PanelContainer.new()
	_security_legend.theme = $SecurityButtons.theme
	_security_legend.material = glass
	add_child(_security_legend)
	var content := VBoxContainer.new()
	_security_legend.add_child(content)
	var header := HBoxContainer.new()
	content.add_child(header)
	var title := Label.new()
	title.text = "Vista de seguridad"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := Button.new()
	close.text = "Cerrar"
	close.pressed.connect(_close_security)
	header.add_child(close)
	var legend := RichTextLabel.new()
	legend.bbcode_enabled = true
	legend.fit_content = true
	legend.scroll_active = false
	legend.custom_minimum_size.x = 275.0
	legend.text = "[color=#65dc77]● Seguro[/color]   [color=#e9df64]● Medio[/color]\n" \
		+ "[color=#ffa450]● Vulnerable[/color]   [color=#ff6868]● En riesgo[/color]\n[color=#81a9ff]● Cobertura policial[/color]"
	content.add_child(legend)
	for item in [["Radios de cámaras y focos", "show_modules"], ["Cobertura de comisarías", "show_police"],
			["Delincuentes activos", "show_criminals"]]:
		var check := CheckBox.new()
		check.text = item[0]
		check.button_pressed = true
		var property: String = item[1]
		check.toggled.connect(func(enabled: bool) -> void:
			overlay.set(property, enabled)
			overlay.queue_redraw())
		content.add_child(check)
	_overlay_status = Label.new()
	content.add_child(_overlay_status)
	_security_legend.hide()
	_security_button.toggled.connect(func(enabled: bool) -> void:
		if enabled:
			city.prepare_security_overlay()
		overlay.set_active(enabled)
		_security_panel.visible = enabled
		_security_legend.visible = enabled
		refresh_security()
		_fit_security_panels.call_deferred())
	get_viewport().size_changed.connect(_fit_security_panels)
	_fit_security_panels()


func _close_security() -> void:
	_security_button.button_pressed = false
	_security_button.grab_focus()


func _fit_security_panels() -> void:
	if not is_inside_tree():
		return
	var screen := get_viewport().get_visible_rect().size
	_security_panel.get_node("Content/Scroll").custom_minimum_size.y = clampf(screen.y - 235.0, 120.0, 420.0)
	_security_panel.reset_size()
	_security_legend.reset_size()
	_security_legend.position = Vector2(maxf(16.0, screen.x - _security_legend.size.x - 16.0),
		maxf(110.0, screen.y - _security_legend.size.y - 75.0))


func refresh_security() -> void:
	if _security_panel.visible:
		_security_panel.refresh(_security_city)
	if _security_legend.visible:
		var active: Dictionary = _security_city._crime.active
		var fleeing := 0
		for citizen: Building.Inhabitant in active:
			if is_instance_valid(citizen) and citizen.criminal_profile.state == CriminalProfile.State.FLEEING:
				fleeing += 1
		_overlay_status.text = "Delincuentes activos · %d\n%d hacia el objetivo · %d en fuga" % [
			active.size(), active.size() - fleeing, fleeing]


func pauses_on_crime_alert() -> bool:
	return _security_panel != null and _security_panel.get_node("%PauseAlerts").button_pressed


func restore_crime_alert_setting(enabled: bool) -> void:
	_security_panel.get_node("%PauseAlerts").set_pressed_no_signal(enabled)


func update_demography(index: float, factors: PackedFloat32Array, recent: int, previous: int) -> void:
	%BirthIndex.text = "Índice anual de natalidad  %.2f %%" % index
	%BirthFactors.text = "Vivienda %+.2f · Comida %+.2f · Saldo %+.2f\nBienestar %+.2f · Empleo %+.2f" % Array(factors)
	%DemographicBalance.text = "Balance demográfico\nÚltimos 360 días  %+d\n360 días anteriores  %+d" % [recent, previous]


func update_body_notifications(pending: int, cemeteries: int, inaccessible: int) -> void:
	$Notifications.update_body_warnings(pending, cemeteries, inaccessible)


func update_population(total: int) -> void:
	%PopulationValue.text = Currency.format_whole(total)


func update_population_age_counts(counts: PackedInt32Array) -> void:
	%PopulationAges.text = (
		"%d menores de 5 años\n"
		+ "%d de 5 a 13 años\n"
		+ "%d de 14 a 17 años\n"
		+ "%d de 18 a 67 años\n"
		+ "%d mayores de 67 años"
	) % Array(counts)


func update_average_wealth(average_wealth: float) -> void:
	var amount := ("%.2f" % average_wealth).replace(".", ",")
	_wealth_stat.text = BalanceText.color_balance(_hud, amount + " ç", average_wealth)


func update_wellbeing(percent: int) -> void:
	%Wellbeing.text = "%d %%" % percent
	%WellbeingMeter.value = percent


func update_unemployment(total: int) -> void:
	_unemployment_stat.text = str(total)
	$Notifications.update_job_shortage(maxi(0, -total))


func update_negative_balances_yesterday(total: int, families: Array[Dictionary]) -> void:
	_negative_family_count = total
	_negative_families = families
	_toggle_negative_families(%NegativeBalancesToggle.button_pressed)


func _toggle_negative_families(expanded: bool) -> void:
	var count_text := Currency.format_whole(_negative_family_count) if _negative_family_count >= 0 else "—"
	%NegativeBalancesToggle.text = "%s Familias con saldo negativo ayer · %s" % ["▾" if expanded else "▸", count_text]
	%NegativeFamiliesDetails.visible = expanded
	for row in %NegativeFamiliesList.get_children():
		%NegativeFamiliesList.remove_child(row)
		row.queue_free()
	if not expanded:
		return
	%NegativeFamiliesScroll.visible = not _negative_families.is_empty()
	%NegativeFamiliesMessage.visible = _negative_families.is_empty()
	if _negative_families.is_empty():
		%NegativeFamiliesMessage.text = (
			"Ninguna familia cerró el día con saldo negativo." if _negative_family_count == 0
			else "El desglose de ayer no está disponible."
		)
		return
	for entry in _negative_families:
		var button := Button.new()
		button.custom_minimum_size.y = 36
		button.theme_type_variation = &"HUDButton"
		button.tooltip_text = entry.names
		button.disabled = entry.family == null
		if button.disabled:
			button.tooltip_text += "\nEsta familia ya no reside en la ciudad."
		button.pressed.connect(negative_family_selected.emit.bind(entry.family))
		%NegativeFamiliesList.add_child(button)

		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		button.add_child(row)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 10
		row.offset_right = -10

		var names := Label.new()
		names.text = entry.names
		names.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(names)

		var balance := Label.new()
		balance.text = Currency.format_amount(entry.balance, true)
		balance.add_theme_color_override("font_color", BalanceText.balance_color(button, entry.balance))
		row.add_child(balance)
	%NegativeFamiliesScroll.custom_minimum_size.y = minf(136.0, %NegativeFamiliesList.get_combined_minimum_size().y)


func show_unavailable_family() -> void:
	%NegativeFamiliesMessage.text = "Esta familia ya no reside en la ciudad."
	%NegativeFamiliesMessage.show()


func _toggle_population_ages(expanded: bool) -> void:
	%PopulationAgeToggle.text = "▾ Ver por edades" if expanded else "▸ Ver por edades"
	%AgeDetails.visible = expanded


func update_money(amount: int) -> void:
	%MoneyValue.text = BalanceText.format_balance(_hud, amount, true)
	for button in _build_buttons:
		button.disabled = amount < _economy.indexed_price(Building.CONSTRUCTION_COST)
	%ParkTool.disabled = amount < _economy.indexed_price(Park.CONSTRUCTION_COST)
	for kind in _security_build_buttons:
		var button := _security_build_buttons[kind]
		var cost := _economy.indexed_price(Building.construction_cost(kind))
		var title := _security_build_titles[kind]
		button.disabled = amount < cost
		button.text = "%s  %s" % [title, Currency.format_amount(cost)]
		button.tooltip_text = "Saldo insuficiente para construir." if button.disabled else "Pulsa R para girar el módulo."
	%CentralBankTool.disabled = _has_central_bank or amount < _central_bank_cost()
	if _has_central_bank:
		%CentralBankTool.tooltip_text = "Ya hay un Banco Central en la ciudad."
	elif %CentralBankTool.disabled:
		%CentralBankTool.tooltip_text = "Saldo insuficiente para construir el Banco Central."
	else:
		%CentralBankTool.tooltip_text = "Desbloquea Economía. Pulsa R para girar el módulo."


func _central_bank_cost() -> int:
	return _economy.indexed_price(Building.construction_cost(Building.Kind.CENTRAL_BANK))


func _add_security_build_button(tab: Control, kind: Building.Kind, title: String) -> void:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 44
	button.icon = _make_swatch(Building.COLORS[kind])
	button.pressed.connect(build_requested.emit.bind(kind))
	tab.add_child(button)
	_security_build_buttons[kind] = button
	_security_build_titles[kind] = title


func update_day(day: int, month: int, year: int) -> void:
	_day_count.text = "%d/%d/%d" % [day, month, year]


func update_clock(minute_of_day: int, simulation_minute: int) -> void:
	if simulation_minute != _simulation_minute:
		_simulation_minute = simulation_minute
		$Notifications.expire_crime_alerts(simulation_minute)
	if minute_of_day == _displayed_minute:
		return
	_displayed_minute = minute_of_day
	@warning_ignore("integer_division")
	var hour := minute_of_day / 60
	_clock.text = "%02d:%02d" % [hour, minute_of_day % 60]


func _toggle_hud_popover(expanded: bool, index: int) -> void:
	if expanded:
		_close_hud_popovers()
		if _laws_panel.visible:
			_laws_panel.request_close(_close_laws_and_open.bind(_toggle_hud_popover.bind(true, index)))
			return
		close_economy()
		_close_wiki()
		_hud_buttons[index].grab_focus()
	_set_hud_popover(index, expanded)


func _set_hud_popover(index: int, open: bool) -> void:
	_hud_buttons[index].set_pressed_no_signal(open)
	_hud_chevrons[index].text = "▴" if open else "▾"
	_hud_popovers[index].visible = open
	if open:
		_position_hud_popover(index)


func _close_hud_popovers() -> void:
	for index in _hud_popovers.size():
		_set_hud_popover(index, false)


func _position_hud_popovers() -> void:
	for index in _hud_popovers.size():
		_position_hud_popover(index)


func _position_hud_popover(index: int) -> void:
	var panel := _hud_popovers[index]
	if not panel.visible:
		return
	panel.reset_size()
	var trigger := _hud_card_rect(index)
	var max_x := get_viewport().get_visible_rect().end.x - panel.size.x - 16.0
	panel.position = Vector2(clampf(trigger.position.x, 16.0, maxf(16.0, max_x)), trigger.end.y + 8.0)


func _hud_card_rect(index: int) -> Rect2:
	var card := _hud_buttons[index].get_parent() as Control
	return card.get_global_transform() * Rect2(Vector2.ZERO, card.size)


func bind_laws(laws: CityLaws) -> void:
	_laws_panel.bind_laws(laws)
	_balances_panel.bind_laws(laws)


func _toggle_wiki() -> void:
	if not _close_wiki():
		_open_wiki()


func _open_wiki() -> void:
	if _laws_panel.visible:
		%WikiButton.set_pressed_no_signal(false)
		_laws_panel.request_close(_close_laws_and_open.bind(_open_wiki))
		return
	close_economy()
	_close_hud_popovers()
	_wiki_panel.open()
	%WikiButton.set_pressed_no_signal(true)


func _close_wiki() -> bool:
	if not _wiki_panel.visible:
		return false
	_wiki_panel.hide()
	%WikiButton.set_pressed_no_signal(false)
	%WikiButton.grab_focus()
	return true


func _toggle_laws() -> void:
	if not close_laws():
		close_economy()
		_close_wiki()
		_close_hud_popovers()
		_laws_panel.open()
		%LawsButton.set_pressed_no_signal(true)


func close_laws() -> bool:
	if not _laws_panel.visible:
		return false
	%LawsButton.set_pressed_no_signal(true)
	_laws_panel.request_close(_close_laws_and_open)
	return true


func _close_laws_and_open(next: Callable = Callable()) -> void:
	_laws_panel.hide()
	%LawsButton.set_pressed_no_signal(false)
	%LawsButton.grab_focus()
	if next.is_valid():
		next.call()


func bind_economy(economy: CityEconomy) -> void:
	_economy = economy
	_tram_panel.economy = economy
	_building_panel.configure(economy, $BuildControls)
	_economy_panel.bind_economy(economy)
	economy.monetary_state_changed.connect(refresh_economy)


func refresh_economy() -> void:
	var cost := _economy.indexed_price(Building.CONSTRUCTION_COST)
	for index in _build_buttons.size():
		_build_buttons[index].text = "%s  %s" % [_build_button_titles[index], Currency.format_amount(cost)]
	%ParkTool.text = "Parque  %s" % Currency.format_amount(_economy.indexed_price(Park.CONSTRUCTION_COST))
	%CentralBankTool.text = "Banco Central  %s" % Currency.format_amount(_central_bank_cost())
	update_money(_economy.money)
	_economy_panel.refresh()
	_tram_panel.refresh()


func _toggle_economy() -> void:
	if not close_economy():
		open_economy()


func open_economy() -> void:
	if not _has_central_bank:
		return
	if _laws_panel.visible:
		%EconomyButton.set_pressed_no_signal(false)
		_laws_panel.request_close(_close_laws_and_open.bind(open_economy))
		return
	_close_hud_popovers()
	_close_wiki()
	_economy_panel.open()
	%EconomyButton.set_pressed_no_signal(true)


func set_central_bank_built(built: bool) -> void:
	_has_central_bank = built
	if not built:
		close_economy()
	%EconomyButton.disabled = not built
	%EconomyButton.tooltip_text = "" if built else "Construye un Banco Central en Gobierno para abrir Economía."
	update_money(_economy.money)


func close_economy() -> bool:
	if not _economy_panel.visible:
		return false
	_economy_panel.hide()
	%EconomyButton.set_pressed_no_signal(false)
	%EconomyButton.grab_focus()
	return true


func update_daily_balances(transport: int, rent: int, transport_yesterday: int, rent_yesterday: int,
		laws_today: Dictionary, laws_yesterday: Dictionary) -> void:
	_balances_panel.update_daily_balances(transport, rent, transport_yesterday, rent_yesterday, laws_today, laws_yesterday)


func open_tram_panel(line: TramLine) -> void:
	close_building_panel()
	_tram_panel.open(line)


func selected_tram() -> TramLine:
	return _tram_panel.selected_tram()


func close_tram_panel(line: TramLine = null) -> bool:
	return _tram_panel.close(line)


func open_building_panel(family: Building.Inhabitant.Family = null) -> void:
	close_tram_panel()
	if family != null:
		_close_hud_popovers()
	_building_panel.open(family)


func close_building_panel() -> bool:
	return _building_panel.close()


func open_citizen_panel(citizen: Building.Inhabitant) -> void:
	close_building_panel()
	close_tram_panel()
	_citizen_panel.open(citizen)


func close_citizen_panel() -> bool:
	return _citizen_panel.close()


func refresh_citizen_panel() -> void:
	_citizen_panel.refresh()


func refresh_building_residents() -> void:
	_building_panel.refresh_residents()


func update_building_residents(residents: Array[Building.Inhabitant]) -> void:
	_building_panel.update_residents(residents)


func update_building_details(building: Building, rent_rate: int, wage: int) -> void:
	_building_panel.update_details(building, rent_rate, wage)


func covers_pointer(viewport_position: Vector2) -> bool:
	for index in _hud_buttons.size():
		if _hud_card_rect(index).has_point(viewport_position):
			return true
		var panel := _hud_popovers[index]
		if panel.visible and panel.get_global_rect().has_point(viewport_position):
			return true
	return (
		%SessionOverlay.visible
		or development_panel_covers_pointer(viewport_position)
		or $Notifications.covers_pointer(viewport_position)
		or _game_speed.get_popup().visible
		or $RightHUD/WikiButtonPanel.get_global_rect().has_point(viewport_position)
		or $RightHUD/SessionPanel.get_global_rect().has_point(viewport_position)
		or $PolicyButtons.get_global_rect().has_point(viewport_position)
		or $SecurityButtons.get_global_rect().has_point(viewport_position)
		or (_economy_panel.visible and _economy_panel.get_global_rect().has_point(viewport_position))
		or (_laws_panel.visible and _laws_panel.get_global_rect().has_point(viewport_position))
		or (_wiki_panel.visible and _wiki_panel.get_global_rect().has_point(viewport_position))
		or (_tram_panel.visible and _tram_panel.get_global_rect().has_point(viewport_position))
		or (_building_panel.visible and _building_panel.get_global_rect().has_point(viewport_position))
		or (_citizen_panel.visible and _citizen_panel.get_global_rect().has_point(viewport_position))
		or (_security_panel != null and _security_panel.visible and _security_panel.get_global_rect().has_point(viewport_position))
		or (_security_legend != null and _security_legend.visible and _security_legend.get_global_rect().has_point(viewport_position))
		or $RightHUD/DayPanel.get_global_rect().has_point(viewport_position)
		or $BuildControls.get_global_rect().has_point(viewport_position)
	)


func development_panel_covers_pointer(viewport_position: Vector2) -> bool:
	return $DevelopmentMode.visible and $DevelopmentMode.get_global_rect().has_point(viewport_position)


func update_development_routes(routes: Routes) -> void:
	if not $DevelopmentMode.visible:
		return
	var counts := routes.resident_route_counts()
	var total := maxi(1, counts.x + counts.y + counts.z)
	var rows: Array[Node] = $DevelopmentMode/Content/RouteStates.get_children()
	for index in rows.size():
		var row := rows[index]
		var count: Label = row.get_node("Count")
		var meter: ProgressBar = row.get_node("Meter")
		count.text = str(counts[index])
		meter.max_value = total
		meter.value = counts[index]


func _input(event: InputEvent) -> void:
	if not $BuildControls/Content.visible or $BuildMenuIdleTimer.is_stopped():
		return
	if event is InputEventMouseButton and $BuildControls.get_global_rect().has_point(event.position):
		$BuildMenuIdleTimer.start()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and $BuildControls/Content.is_ancestor_of(focused):
			$BuildMenuIdleTimer.start()


func set_construction_mode_active(active: bool) -> void:
	_construction_mode_active = active
	if active:
		$BuildMenuIdleTimer.stop()
	elif $BuildControls/Content.visible:
		$BuildMenuIdleTimer.start()


func _open_build_menu() -> void:
	var had_focus: bool = $BuildControls/ConstructionButton.has_focus()
	_set_build_menu_expanded(true)
	if not _construction_mode_active:
		$BuildMenuIdleTimer.start()
	if had_focus:
		%BuildTabs.get_tab_bar().grab_focus()


func _collapse_build_menu() -> void:
	$BuildMenuIdleTimer.stop()
	var focused := get_viewport().gui_get_focus_owner()
	var had_focus: bool = focused != null and $BuildControls/Content.is_ancestor_of(focused)
	_set_build_menu_expanded(false)
	if had_focus:
		$BuildControls/ConstructionButton.grab_focus()


func _set_build_menu_expanded(expanded: bool) -> void:
	var panel: PanelContainer = $BuildControls
	var content: Control = $BuildControls/Content
	var button: Button = $BuildControls/ConstructionButton
	var previous_size := panel.size * panel.scale
	var changed := content.visible != expanded
	if _build_menu_tween != null:
		_build_menu_tween.kill()
	panel.scale = Vector2.ONE
	content.modulate.a = 1.0
	button.modulate.a = 1.0
	if not changed:
		return

	content.visible = expanded
	button.visible = not expanded
	panel.reset_size()

	var incoming: Control = content if expanded else button
	panel.pivot_offset = Vector2(panel.size.x * 0.5, panel.size.y)
	panel.scale = previous_size / panel.size
	incoming.modulate.a = 0.0
	_build_menu_tween = create_tween().set_parallel().set_ignore_time_scale(true)
	_build_menu_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_build_menu_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_build_menu_tween.tween_property(panel, "scale", Vector2.ONE, BUILD_MENU_TRANSITION_SECONDS)
	_build_menu_tween.tween_property(incoming, "modulate:a", 1.0, BUILD_MENU_TRANSITION_SECONDS * 0.5) \
		.set_delay(BUILD_MENU_TRANSITION_SECONDS * 0.5)


func _on_build_tab_changed(tab: int) -> void:
	if not $BuildMenuIdleTimer.is_stopped():
		$BuildMenuIdleTimer.start()
	build_tab_changed.emit(tab)

func _request_build(kind_index: int) -> void:
	build_requested.emit(kind_index as Building.Kind)


func _request_park() -> void:
	park_requested.emit()


func set_build_cost_preview(pointer: Vector2, cost: int) -> void:
	var panel: PanelContainer = $BuildCostPreview
	panel.visible = cost >= 0
	if not panel.visible:
		return
	var label: Label = $BuildCostPreview/Total
	var message := "Coste total · %s" % Currency.format_amount(cost)
	if label.text != message:
		label.text = message
		panel.reset_size()
	var viewport_size := get_viewport().get_visible_rect().size
	var offset := Vector2(18, 18)
	if pointer.x + offset.x + panel.size.x > viewport_size.x:
		offset.x = -panel.size.x - offset.x
	if pointer.y + offset.y + panel.size.y > viewport_size.y:
		offset.y = -panel.size.y - offset.y
	panel.position = (pointer + offset).clamp(Vector2.ZERO, (viewport_size - panel.size).max(Vector2.ZERO))


func set_build_capacity_hint(placing: bool, kind: Building.Kind) -> void:
	var hint: Label = %BuildCapacityHint
	var message := ""
	if placing:
		match kind:
			Building.Kind.RESIDENTIAL:
				message = "Cada módulo de vivienda admite %d familias." % Residential.CAPACITY
			Building.Kind.INDUSTRIAL:
				message = "Cada módulo de industria ofrece %d puestos de trabajo." % Industry.JOB_CAPACITY
			Building.Kind.COMMERCIAL:
				message = "Cada módulo de comercio admite %d clientes y ofrece %d puestos de trabajo." % [
					Commerce.CUSTOMER_CAPACITY, Commerce.JOB_CAPACITY,
				]
			Building.Kind.CEMETERY:
				message = "Cada módulo admite %d cuerpos y ofrece %d puestos por turno." % [
					Cemetery.BODIES_PER_MODULE, Cemetery.WORKERS_PER_SHIFT,
				]
	if hint.text == message:
		return
	hint.text = message
	hint.visible = not message.is_empty()
	$BuildControls.reset_size.call_deferred()


func set_tram_active(active: bool) -> void:
	%TramTool.set_pressed_no_signal(active)
	set_tram_prompt("Elige el origen" if active else "Tranvía")


func set_tram_prompt(prompt: String) -> void:
	%TramTool.text = prompt


func _on_tram_toggled(enabled: bool) -> void:
	tram_toggled.emit(enabled)


func set_street_active(active: bool) -> void:
	%StreetTool.set_pressed_no_signal(active)
	set_street_prompt("Elige el origen" if active else "Calle peatonal")


func set_street_prompt(prompt: String) -> void:
	%StreetTool.text = prompt


func _on_street_toggled(enabled: bool) -> void:
	street_toggled.emit(enabled)


func set_bulldozer_active(active: bool) -> void:
	%BulldozerTool.set_pressed_no_signal(active)


func _on_bulldozer_toggled(enabled: bool) -> void:
	bulldozer_toggled.emit(enabled)

func show_save_result(error: Error) -> void:
	if error == OK:
		show_session_message("Partida guardada.")
	else:
		show_session_message("No se pudo guardar la partida.")


func show_session_message(message: String) -> void:
	%SessionMessage.text = message
	%SessionMessage.show()


func _open_session_menu() -> void:
	%SessionOverlay.show()
	_show_leave_confirmation(false)
	session_menu_changed.emit(true)


func _close_session_menu() -> void:
	%SessionOverlay.hide()
	%SessionButton.grab_focus()
	session_menu_changed.emit(false)


func _show_leave_confirmation(confirming: bool) -> void:
	var actions: Array[Button] = [%SaveCity, %LeaveCity, %ResumeCity]
	var choices: Array[Button] = [%SaveAndLeave, %DiscardCity, %CancelLeave]
	%SessionTitle.text = "¿Volver al menú principal?" if confirming else SaveGames.active_name
	if %SessionTitle.text.is_empty():
		%SessionTitle.text = "Partida"
	%SessionMessage.hide()
	for button in actions:
		button.visible = not confirming
	for button in choices:
		button.visible = confirming
	var visible_buttons := choices if confirming else actions
	for index in visible_buttons.size():
		var button := visible_buttons[index]
		var next := button.get_path_to(visible_buttons[(index + 1) % visible_buttons.size()])
		var previous := button.get_path_to(visible_buttons[posmod(index - 1, visible_buttons.size())])
		button.focus_next = next
		button.focus_previous = previous
		button.focus_neighbor_bottom = next
		button.focus_neighbor_top = previous
		button.focus_neighbor_left = previous
		button.focus_neighbor_right = next
	visible_buttons[0].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_F12 and event.pressed and not event.echo:
		if not %SessionOverlay.visible:
			$DevelopmentMode.visible = not $DevelopmentMode.visible
			if $DevelopmentMode.visible:
				$DevelopmentMode/Content/Close.grab_focus()
			get_viewport().set_input_as_handled()
		return
	if not event.is_action_pressed("ui_cancel"):
		return
	if not %SessionOverlay.visible:
		if _close_wiki():
			get_viewport().set_input_as_handled()
			return
		if _security_button != null and _security_button.button_pressed:
			_close_security()
			get_viewport().set_input_as_handled()
			return
		for index in _hud_popovers.size():
			if _hud_popovers[index].visible:
				_set_hud_popover(index, false)
				_hud_buttons[index].grab_focus()
				get_viewport().set_input_as_handled()
				return
		_open_session_menu()
	elif %CancelLeave.visible:
		_show_leave_confirmation(false)
	else:
		_close_session_menu()
	get_viewport().set_input_as_handled()
