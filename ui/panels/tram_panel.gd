extends PanelContainer

const BalanceText := preload("res://ui/balance_text.gd")
const TramLine := preload("res://world/transport/tram_line.gd")
const Currency := preload("res://world/economy/currency.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")

var economy: CityEconomy
var _selected_tram: TramLine
var build_controls: Control


func _ready() -> void:
	%FareSlider.max_value = TramLine.MAX_FARE
	%WagonSlider.max_value = TramLine.MAX_WAGONS
	%TramSprite.texture = preload("res://world/transport/tram_wagon.png")
	%TrainLess.pressed.connect(_step_slider.bind(%TrainSlider, -1))
	%TrainMore.pressed.connect(_step_slider.bind(%TrainSlider, 1))
	%WagonLess.pressed.connect(_step_slider.bind(%WagonSlider, -1))
	%WagonMore.pressed.connect(_step_slider.bind(%WagonSlider, 1))
	get_viewport().size_changed.connect(_fit_panel)
	%Body.minimum_size_changed.connect(_fit_panel)


func open(line: TramLine) -> void:
	if _selected_tram != line:
		close()
		_selected_tram = line
		line.set_selected(true)
		line.details_changed.connect(refresh)
	show()
	%Scroll.scroll_vertical = 0
	refresh()
	%FareSlider.grab_focus()


func selected_tram() -> TramLine:
	return _selected_tram


func close(line: TramLine = null) -> bool:
	if _selected_tram == null or (line != null and line != _selected_tram):
		return false
	_selected_tram.details_changed.disconnect(refresh)
	_selected_tram.set_selected(false)
	_selected_tram = null
	hide()
	return true


func refresh() -> void:
	if _selected_tram == null:
		return
	%TramTitle.text = "Línea %d de tranvía" % _selected_tram.line_number
	%TramToday.text = str(_selected_tram.transported_today())
	%TramDetails.text = "%d paradas · %d plazas" % [_selected_tram.stop_count(), _selected_tram.capacity()]
	var expected_cost := _selected_tram.maintenance_cost(
		economy.indexed_price(TramLine.STOP_MAINTENANCE), economy.indexed_price(TramLine.WAGON_MAINTENANCE)
	)
	var revenue := _selected_tram.ticket_revenue_yesterday
	%TramProfitability.text = "Ayer · %d personas transportadas\nRentabilidad · %s\nCobrado ayer · %s\nMantenimiento previsto · %s" % [
		_selected_tram.transported_yesterday,
		BalanceText.format_balance(self, revenue - expected_cost),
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
	%TrainLess.disabled = train_slider.value <= train_slider.min_value
	%TrainMore.disabled = train_slider.value >= train_slider.max_value
	%WagonLess.disabled = %WagonSlider.value <= %WagonSlider.min_value
	%WagonMore.disabled = %WagonSlider.value >= %WagonSlider.max_value
	_fit_panel.call_deferred()


func _step_slider(slider: HSlider, delta: int) -> void:
	slider.value += delta


func _fit_panel() -> void:
	if not visible:
		return
	var bottom := get_viewport().get_visible_rect().end.y
	if is_instance_valid(build_controls):
		var tools := build_controls.get_global_rect()
		if tools.end.x > get_global_rect().position.x:
			bottom = minf(bottom, tools.position.y)
	var padding := get_theme_stylebox("panel").get_minimum_size().y
	var fixed: float = padding + $Settings/Header.get_combined_minimum_size().y + $Settings.get_theme_constant("separation")
	var height := minf(%Body.get_combined_minimum_size().y, maxf(0, bottom - get_global_rect().position.y - fixed - 16))
	if %Scroll.custom_minimum_size.y != height:
		%Scroll.custom_minimum_size.y = height
		reset_size.call_deferred()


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
		%TrainSlider.set_value_no_signal(_selected_tram.train_count())
