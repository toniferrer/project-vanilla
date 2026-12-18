extends CanvasLayer

signal build_requested(kind: Building.Kind)
signal tram_toggled(enabled: bool)
signal street_toggled(enabled: bool)
signal bulldozer_toggled(enabled: bool)
signal build_tab_changed(tab: int)
signal session_menu_changed(open: bool)
signal game_speed_changed(multiplier: int)
signal save_requested
signal leave_requested(save_first: bool)
signal building_panel_closed
signal building_residents_requested

const Routes := preload("res://inhabitants/resident_routes.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const Currency := preload("res://world/economy/currency.gd")
const Building := preload("res://buildings/building.gd")
const CityLaws := preload("res://laws/city_laws.gd")
const LawsPanel := preload("res://laws/laws_panel.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const EconomyPanel := preload("res://ui/economy_panel.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const Residential := preload("res://buildings/residential.gd")
const PedestrianStreet := preload("res://world/transport/pedestrian_street.gd")
const BUILDING_TITLES := ["Vivienda", "Industria", "Comercio"]
const BUILDING_CAPTIONS := ["Ocupación", "Capacidad", "En atención"]
var _building_icons: Array[Texture2D] = []
var _build_button_titles: Array[String] = []
var _economy: CityEconomy
var _selected_tram: TramLine
var _displayed_minute := -1
var _building_residents_loaded := false

@onready var _hud: HBoxContainer = $HUD
@onready var _wealth_stat: RichTextLabel = %WealthStat
@onready var _unemployment_stat: Label = %UnemploymentStat
@onready var _hud_buttons: Array[Button] = [%MoneyCount, %PopulationCount, %GdpCount]
@onready var _hud_popovers: Array[PanelContainer] = [$BalancesPanel, $PopulationDetails, $GdpDetails]
@onready var _hud_chevrons: Array[Label] = [%MoneyChevron, %PopulationChevron, %GdpChevron]
@onready var _laws_panel: LawsPanel = $LawsPanel
@onready var _economy_panel: EconomyPanel = $EconomyPanel
@onready var _day_count: Label = %DayCount
@onready var _clock: Label = %Clock
@onready var _game_speed: OptionButton = %GameSpeed
@onready var _build_buttons: Array[Button] = [%Red, %Green, %Blue]
@onready var _tram_panel: PanelContainer = $TramPanel
@onready var _building_panel: PanelContainer = $BuildingPanel


func _ready() -> void:
	var icon_sheet := preload("res://ui/building_inspector_icons.svg")
	for index in BUILDING_TITLES.size():
		var icon := AtlasTexture.new()
		icon.atlas = icon_sheet
		icon.region = Rect2(index * 24, 0, 24, 24)
		_building_icons.append(icon)
	%SessionButton.pressed.connect(_open_session_menu)
	_game_speed.item_selected.connect(_on_game_speed_selected)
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
	%LawsButton.pressed.connect(_toggle_laws)
	%EconomyButton.pressed.connect(_toggle_economy)
	%OpenEconomy.pressed.connect(_open_economy)
	_economy_panel.close_requested.connect(close_economy)
	%ResidentsToggle.toggled.connect(_on_residents_toggled)
	%PopulationAgeToggle.toggled.connect(_toggle_population_ages)
	_laws_panel.close_requested.connect(close_laws)
	update_population_age_counts(PackedInt32Array([0, 0, 0, 0, 0]))
	update_average_wealth(0.0)
	for index in _hud_buttons.size():
		_hud_buttons[index].toggled.connect(_toggle_hud_popover.bind(index))
		_hud_popovers[index].minimum_size_changed.connect(_position_hud_popover.bind(index), CONNECT_DEFERRED)
	_hud.resized.connect(_position_hud_popovers)
	get_viewport().size_changed.connect(_position_hud_popovers)
	%FareSlider.max_value = TramLine.MAX_FARE
	%WagonSlider.max_value = TramLine.MAX_WAGONS


func set_game_speed(multiplier: int) -> void:
	_game_speed.select(_game_speed.get_item_index(multiplier))


func _on_game_speed_selected(index: int) -> void:
	game_speed_changed.emit(_game_speed.get_item_id(index))


func _make_swatch(color: Color) -> ImageTexture:
	var image := Image.create_empty(12, 12, false, Image.FORMAT_RGBA8)
	image.fill_rect(Rect2i(1, 0, 10, 12), color)
	image.fill_rect(Rect2i(0, 1, 12, 10), color)
	return ImageTexture.create_from_image(image)


func update_population(total: int) -> void:
	%PopulationValue.text = Currency.format_whole(total)


func update_population_age_counts(counts: PackedInt32Array) -> void:
	%PopulationAges.text = (
		"Menores de 5 años  %d\n"
		+ "Niños de 5 a 13 años  %d\n"
		+ "Adolescentes de 14 a 17 años  %d\n"
		+ "Adultos de 18 a 67 años  %d\n"
		+ "Mayores de 67 años  %d"
	) % Array(counts)


func update_average_wealth(average_wealth: float) -> void:
	var amount := ("%.2f" % average_wealth).replace(".", ",")
	_wealth_stat.text = _color_balance(amount + " ç", average_wealth)


func update_wellbeing(percent: int) -> void:
	%Wellbeing.text = "%d %%" % percent
	%WellbeingMeter.value = percent


func update_unemployment(total: int) -> void:
	_unemployment_stat.text = str(total)


func update_negative_balances_yesterday(total: int) -> void:
	var count_text := str(total) if total >= 0 else "—"
	%NegativeBalancesYesterday.text = count_text


func _toggle_population_ages(expanded: bool) -> void:
	%PopulationAgeToggle.text = "▾ Ver por edades" if expanded else "▸ Ver por edades"
	%AgeDetails.visible = expanded


func _balance_color(amount: float) -> Color:
	var color_name := &"positive_balance" if amount > 0 else &"negative_balance"
	return _hud.get_theme_color(color_name, &"BalanceText")


func _color_balance(value: String, amount: float) -> String:
	if amount == 0:
		return value
	return "[color=#%s]%s[/color]" % [_balance_color(amount).to_html(false), value]


func _format_balance(amount: int, group_thousands := false, show_plus := false) -> String:
	var prefix := "+" if show_plus and amount > 0 else ""
	return _color_balance(prefix + Currency.format_amount(amount, group_thousands), amount)


func update_money(amount: int) -> void:
	%MoneyValue.text = _format_balance(amount, true)
	for button in _build_buttons:
		button.disabled = amount < _economy.indexed_price(Building.CONSTRUCTION_COST)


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
		close_laws()
		close_economy()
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


func _toggle_laws() -> void:
	if not close_laws():
		close_economy()
		_close_hud_popovers()
		_laws_panel.open()
		%LawsButton.set_pressed_no_signal(true)


func close_laws() -> bool:
	if not _laws_panel.visible:
		return false
	_laws_panel.hide()
	%LawsButton.set_pressed_no_signal(false)
	%LawsButton.grab_focus()
	return true


func bind_economy(economy: CityEconomy) -> void:
	_economy = economy
	_economy_panel.bind_economy(economy)
	economy.monetary_state_changed.connect(refresh_economy)


func refresh_economy() -> void:
	var gdp := "Pendiente"
	var detailed_gdp := gdp
	if not _economy.gdp_history.is_empty():
		var whole_crowns := roundi(_economy.annual_gdp / Currency.UNIT)
		gdp = _color_balance(Currency.format_whole(whole_crowns) + "ç", whole_crowns)
		detailed_gdp = _format_balance(roundi(_economy.annual_gdp), true)
	var forecast := ("%.2f" % snappedf(_economy.forecast_inflation(), 0.01)).replace(".", ",")
	%GdpStat.text = gdp
	%GdpForecast.text = "%s %% inflación esperada" % forecast
	%GdpDetailValue.text = detailed_gdp
	%GdpDetailInflation.text = ("%.2f %%" % _economy.annual_inflation).replace(".", ",")
	%GdpDetailForecast.text = "%s %%" % forecast
	%GdpDetailExchange.text = Currency.format_exchange_rate(_economy.euros_per_crown)
	var cost := _economy.indexed_price(Building.CONSTRUCTION_COST)
	for index in _build_buttons.size():
		_build_buttons[index].text = "%s  %s" % [_build_button_titles[index], Currency.format_amount(cost)]
	update_money(_economy.money)
	_economy_panel.refresh()
	if _selected_tram != null:
		_refresh_tram_panel()


func _toggle_economy() -> void:
	if not close_economy():
		_open_economy()


func _open_economy() -> void:
	close_laws()
	_close_hud_popovers()
	_economy_panel.open()
	%EconomyButton.set_pressed_no_signal(true)


func close_economy() -> bool:
	if not _economy_panel.visible:
		return false
	_economy_panel.hide()
	%EconomyButton.set_pressed_no_signal(false)
	%EconomyButton.grab_focus()
	return true


func update_daily_balances(transport: int, rent: int, transport_yesterday: int, rent_yesterday: int) -> void:
	%TransportToday.text = _format_balance(transport, true, true)
	%TransportYesterday.text = _format_balance(transport_yesterday, true, true)
	%RentToday.text = _format_balance(rent, true, true)
	%RentYesterday.text = _format_balance(rent_yesterday, true, true)


func open_tram_panel(line: TramLine) -> void:
	close_building_panel()
	if _selected_tram != line:
		close_tram_panel()
		_selected_tram = line
		line.set_selected(true)
		line.details_changed.connect(_refresh_tram_panel)
	_refresh_tram_panel()
	_tram_panel.show()
	%FareSlider.grab_focus()


func selected_tram() -> TramLine:
	return _selected_tram


func close_tram_panel(line: TramLine = null) -> bool:
	if _selected_tram == null or (line != null and line != _selected_tram):
		return false
	_selected_tram.details_changed.disconnect(_refresh_tram_panel)
	_selected_tram.set_selected(false)
	_selected_tram = null
	_tram_panel.hide()
	return true


func _refresh_tram_panel() -> void:
	%TramTitle.text = "Línea %d de tranvía" % _selected_tram.line_number
	%TramDetails.text = "%d paradas · %d plazas\nHabitantes transportados\nHoy %d · Ayer %d" % [
		_selected_tram.stop_count(), _selected_tram.capacity(),
		_selected_tram.transported_today(), _selected_tram.transported_yesterday,
	]
	var expected_cost := _selected_tram.maintenance_cost(
		_economy.indexed_price(TramLine.STOP_MAINTENANCE), _economy.indexed_price(TramLine.WAGON_MAINTENANCE)
	)
	var revenue := _selected_tram.ticket_revenue_yesterday
	%TramProfitability.text = "Rentabilidad · %s\nCobrado ayer · %s\nMantenimiento previsto · %s" % [
		_format_balance(revenue - expected_cost),
		Currency.format_amount(revenue),
		Currency.format_amount(expected_cost),
	]
	%FareAmount.text = "Billete · %s" % Currency.format_amount(_selected_tram.fare)
	%FareSlider.set_value_no_signal(_selected_tram.fare)
	%TrainAmount.text = "Tranvías · %d / %d" % [_selected_tram.train_count(), _selected_tram.stop_count()]
	var train_slider: HSlider = %TrainSlider
	if train_slider.max_value != _selected_tram.stop_count():
		train_slider.set_block_signals(true)
		train_slider.max_value = _selected_tram.stop_count()
		train_slider.set_block_signals(false)
	train_slider.set_value_no_signal(_selected_tram.train_count())
	%WagonAmount.text = "Vagones por tranvía · %d" % _selected_tram.wagon_count
	%WagonSlider.set_value_no_signal(_selected_tram.wagon_count)


func _on_fare_changed(value: float) -> void:
	if _selected_tram != null:
		_selected_tram.set_fare(roundi(value))


func _on_wagon_count_changed(value: float) -> void:
	if _selected_tram != null:
		_selected_tram.set_wagon_count(roundi(value))
		%WagonSlider.set_value_no_signal(_selected_tram.wagon_count)


func _on_train_count_changed(value: float) -> void:
	if _selected_tram != null:
		_selected_tram.set_train_count(roundi(value))


func open_building_panel() -> void:
	close_tram_panel()
	_building_residents_loaded = false
	%ResidentList.text = ""
	%ResidentsToggle.set_pressed_no_signal(false)
	_on_residents_toggled(false)
	_building_panel.show()
	%Scroll.scroll_vertical = 0


func close_building_panel() -> bool:
	if not _building_panel.visible:
		return false
	_building_panel.hide()
	building_panel_closed.emit()
	return true


func _on_residents_toggled(expanded: bool) -> void:
	if expanded and not _building_residents_loaded:
		building_residents_requested.emit()
	%ResidentList.visible = expanded
	%ResidentsToggle.text = "▾ Habitantes" if expanded else "▸ Habitantes"
	_fit_building_panel.call_deferred()


func refresh_building_residents() -> void:
	_building_residents_loaded = false
	if _building_panel.visible and %ResidentList.visible:
		building_residents_requested.emit()
		_fit_building_panel.call_deferred()


func update_building_residents(residents: Array[Building.Inhabitant]) -> void:
	var rows := PackedStringArray()
	if residents.is_empty():
		rows.append("Sin habitantes")
	var families := {}
	var leaving := PackedStringArray()
	for resident in residents:
		var age_text := "1 año" if resident.age == 1 else "%d años" % resident.age
		var row := "•  %s · %s" % [resident.full_name.replace("[", "[lb]"), age_text]
		if resident.family == null:
			leaving.append(row)
		else:
			if not families.has(resident.family):
				families[resident.family] = []
			families[resident.family].append(row)
	for family: Building.Inhabitant.Family in families:
		rows.append("Familia · Saldo %s" % _format_balance(family.balance, true))
		rows.append_array(PackedStringArray(families[family]))
	if not leaving.is_empty():
		rows.append("De salida de la ciudad")
		rows.append_array(leaving)
	%ResidentList.text = "\n".join(rows)
	_building_residents_loaded = true


func update_building_details(building: Building, rent_rate: int, wage: int) -> void:
	var kind := building.kind()
	var capacity := building.group_capacity()
	var used := building.group_occupancy()
	%BuildingTitle.text = BUILDING_TITLES[kind]
	%BuildingIcon.texture = _building_icons[kind]
	%BuildingCapacityCaption.text = BUILDING_CAPTIONS[kind]
	%BuildingCapacityCard.visible = kind != Building.Kind.INDUSTRIAL
	%BuildingCapacity.text = "%d / %d" % [used, capacity]
	var is_residential := kind == Building.Kind.RESIDENTIAL
	%BuildingJobsCard.visible = not is_residential
	%ResidentsToggle.visible = is_residential
	%ResidentList.visible = is_residential and %ResidentsToggle.button_pressed
	var employment := building.employment_service()
	if employment != null:
		%BuildingJobs.text = "%d / %d" % [employment.assigned_jobs(), building.group_job_capacity()]
	%BusinessToday.visible = employment != null
	%BusinessYesterday.visible = employment != null
	%BusinessOpening.visible = employment != null
	if employment != null:
		var minute := building.opening_minute
		%BusinessOpening.text = "Abre a las %02d:%02d" % [minute / 60, minute % 60]
	if building is Industry:
		_update_industry_details(building, rent_rate, wage)
	elif building is Commerce:
		_update_commerce_details(building, rent_rate, wage)
	_fit_building_panel.call_deferred()


func _update_industry_details(industry: Industry, rent_rate: int, wage: int) -> void:
	%BusinessToday.text = ("Existencias · %d\nProducción hoy · %d\nSaldo · %s\n\n" +
		"Producción por turno · %d\nSalario por unidad · %s\nVenta local y exportación · %s/u\nAlquiler diario · %s") % [
		industry.inventory, industry.today.produced, _format_balance(industry.balance, true),
		Industry.PRODUCTS_PER_SHIFT, Currency.format_amount(roundi(float(wage) / Industry.PRODUCTS_PER_SHIFT)),
		Currency.format_amount(_economy.indexed_price(Industry.PRODUCT_PRICE)),
		Currency.format_amount(industry.daily_rent(rent_rate), true),
	]
	var close := industry.yesterday
	%BusinessYesterday.text = "Ayer\nSin datos" if close.is_empty() else (
		"Ayer\nVendidas a tiendas · %d\nExportadas · %d\nIngresos · %s\nSalarios · %s\nAlquiler · %s\nResultado · %s"
	) % [
		close.local, close.exported, Currency.format_amount(close.revenue, true),
		Currency.format_amount(close.wages, true), Currency.format_amount(close.rent, true),
		_format_balance(close.revenue - close.wages - close.rent, true),
	]


func _update_commerce_details(shop: Commerce, rent_rate: int, wage: int) -> void:
	var price := _economy.indexed_price(Building.Inhabitant.FOOD_PRICE)
	var local_price := _economy.indexed_price(Industry.PRODUCT_PRICE)
	var import_price := _economy.indexed_price(Commerce.IMPORT_PRICE)
	%BusinessToday.text = ("Existencias · %d / %d de objetivo\nVendidas hoy · %d\nSaldo · %s\n\n" +
		"Precio al habitante · %s/u\nCompra local · %s/u · Margen %s/u\nImportación · %s/u · Margen %s/u\nSalario por turno · %s\nAlquiler diario · %s") % [
		shop.inventory, shop.stock_target(), shop.today.sold, _format_balance(shop.balance, true),
		Currency.format_amount(price), Currency.format_amount(local_price),
		_format_balance(price - local_price), Currency.format_amount(import_price),
		_format_balance(price - import_price), Currency.format_amount(wage),
		Currency.format_amount(shop.daily_rent(rent_rate), true),
	]
	var close := shop.yesterday
	%BusinessYesterday.text = "Ayer\nSin datos" if close.is_empty() else (
		"Ayer\nRecibidas de fábricas · %d\nImportadas · %d\nVendidas · %d\nIngresos · %s\nMargen bruto · %s"
	) % [
		close.local, close.imported, close.sold, Currency.format_amount(close.revenue, true),
		_format_balance(close.revenue - close.cost, true),
	]


func _fit_building_panel() -> void:
	var body: VBoxContainer = %Body
	var scroll: ScrollContainer = %Scroll
	var details: VBoxContainer = $BuildingPanel/Details
	var header: Control = $BuildingPanel/Details/Header
	var panel_style := _building_panel.get_theme_stylebox("panel")
	var bottom := get_viewport().get_visible_rect().end.y
	var tools_rect: Rect2 = $BuildControls.get_global_rect()
	if tools_rect.end.x > _building_panel.get_global_rect().position.x:
		bottom = minf(bottom, tools_rect.position.y)
	var available := bottom - _building_panel.offset_top - 16.0
	available -= header.size.y + details.get_theme_constant("separation") + panel_style.get_minimum_size().y
	var height := minf(body.get_combined_minimum_size().y, maxf(0.0, available))
	if scroll.custom_minimum_size.y != height:
		scroll.custom_minimum_size.y = height
		_building_panel.reset_size.call_deferred()


func covers_pointer(viewport_position: Vector2) -> bool:
	for index in _hud_buttons.size():
		if _hud_card_rect(index).has_point(viewport_position):
			return true
		var panel := _hud_popovers[index]
		if panel.visible and panel.get_global_rect().has_point(viewport_position):
			return true
	return (
		%SessionOverlay.visible
		or _game_speed.get_popup().visible
		or $RightHUD/SessionPanel.get_global_rect().has_point(viewport_position)
		or $PolicyButtons.get_global_rect().has_point(viewport_position)
		or (_economy_panel.visible and _economy_panel.get_global_rect().has_point(viewport_position))
		or (_laws_panel.visible and _laws_panel.get_global_rect().has_point(viewport_position))
		or (_tram_panel.visible and _tram_panel.get_global_rect().has_point(viewport_position))
		or (_building_panel.visible and _building_panel.get_global_rect().has_point(viewport_position))
		or $RightHUD/DayPanel.get_global_rect().has_point(viewport_position)
		or $BuildControls.get_global_rect().has_point(viewport_position)
	)


func _on_build_tab_changed(tab: int) -> void:
	build_tab_changed.emit(tab)

func _request_build(kind_index: int) -> void:
	build_requested.emit(kind_index as Building.Kind)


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
	if not event.is_action_pressed("ui_cancel"):
		return
	if not %SessionOverlay.visible:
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
