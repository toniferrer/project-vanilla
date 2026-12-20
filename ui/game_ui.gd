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
const PedestrianStreet := preload("res://world/transport/pedestrian_street.gd")
var _build_button_titles: Array[String] = []
var _economy: CityEconomy
var _displayed_minute := -1
var _has_central_bank := false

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


func update_negative_balances_yesterday(total: int) -> void:
	var count_text := str(total) if total >= 0 else "—"
	%NegativeBalancesYesterday.text = count_text


func _toggle_population_ages(expanded: bool) -> void:
	%PopulationAgeToggle.text = "▾ Ver por edades" if expanded else "▸ Ver por edades"
	%AgeDetails.visible = expanded


func update_money(amount: int) -> void:
	%MoneyValue.text = BalanceText.format_balance(_hud, amount, true)
	for button in _build_buttons:
		button.disabled = amount < _economy.indexed_price(Building.CONSTRUCTION_COST)
	%ParkTool.disabled = amount < _economy.indexed_price(Park.CONSTRUCTION_COST)
	%CentralBankTool.disabled = _has_central_bank or amount < _central_bank_cost()
	if _has_central_bank:
		%CentralBankTool.tooltip_text = "Ya hay un Banco Central en la ciudad."
	elif %CentralBankTool.disabled:
		%CentralBankTool.tooltip_text = "Saldo insuficiente para construir el Banco Central."
	else:
		%CentralBankTool.tooltip_text = "Desbloquea Economía. Pulsa R para girar el módulo."


func _central_bank_cost() -> int:
	return _economy.indexed_price(Building.construction_cost(Building.Kind.CENTRAL_BANK))


func update_day(day: int, month: int, year: int) -> void:
	_day_count.text = "%d/%d/%d" % [day, month, year]


func update_clock(minute_of_day: int) -> void:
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


func open_building_panel() -> void:
	close_tram_panel()
	_building_panel.open()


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
		or $RightHUD/SessionPanel.get_global_rect().has_point(viewport_position)
		or $PolicyButtons.get_global_rect().has_point(viewport_position)
		or (_economy_panel.visible and _economy_panel.get_global_rect().has_point(viewport_position))
		or (_laws_panel.visible and _laws_panel.get_global_rect().has_point(viewport_position))
		or (_wiki_panel.visible and _wiki_panel.get_global_rect().has_point(viewport_position))
		or (_tram_panel.visible and _tram_panel.get_global_rect().has_point(viewport_position))
		or (_building_panel.visible and _building_panel.get_global_rect().has_point(viewport_position))
		or (_citizen_panel.visible and _citizen_panel.get_global_rect().has_point(viewport_position))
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


func _on_build_tab_changed(tab: int) -> void:
	build_tab_changed.emit(tab)

func _request_build(kind_index: int) -> void:
	build_requested.emit(kind_index as Building.Kind)


func _request_park() -> void:
	park_requested.emit()


func set_build_capacity_hint(placing: bool, kind: Building.Kind) -> void:
	var hint: Label = %BuildCapacityHint
	var message := ""
	if placing:
		match kind:
			Building.Kind.RESIDENTIAL:
				message = "En cada módulo de vivienda caben %d personas." % Residential.CAPACITY
			Building.Kind.INDUSTRIAL:
				message = "Cada módulo de industria ofrece %d puestos de trabajo." % Industry.JOB_CAPACITY
			Building.Kind.COMMERCIAL:
				message = "Cada módulo de comercio admite %d clientes y ofrece %d puestos de trabajo." % [
					Commerce.CUSTOMER_CAPACITY, Commerce.JOB_CAPACITY,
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
