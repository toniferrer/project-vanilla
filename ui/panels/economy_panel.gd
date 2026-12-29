extends PanelContainer

signal close_requested

const CityEconomy := preload("res://world/economy/city_economy.gd")
const Currency := preload("res://world/economy/currency.gd")

enum Operation { BUY, SELL, ISSUE }

var _economy: CityEconomy


func _ready() -> void:
	%CloseEconomy.pressed.connect(close_requested.emit)
	%OperationMode.add_item("Comprar reservas", Operation.BUY)
	%OperationMode.add_item("Vender reservas", Operation.SELL)
	%OperationMode.add_item("Emitir dinero", Operation.ISSUE)
	%ReserveAsset.add_item("Euros", CityEconomy.Reserve.EURO)
	%ReserveAsset.add_item("Oro", CityEconomy.Reserve.GOLD)
	%OperationMode.select(Operation.BUY)
	%ReserveAsset.select(CityEconomy.Reserve.EURO)
	%OperationMode.item_selected.connect(_on_operation_selected)
	%ReserveAsset.item_selected.connect(_on_asset_selected)
	%OperationAmount.text_changed.connect(_refresh_operation.unbind(1))
	%ConfirmOperation.pressed.connect(_confirm_operation)
	%CommitmentAction.pressed.connect(_change_commitment)
	%RulesToggle.toggled.connect(_toggle_rules)
	%AutoPurchaseToggle.toggled.connect(_toggle_auto_purchase)
	%AutoPurchaseEnabled.toggled.connect(_refresh_auto_draft.unbind(1))
	%ApplyAutoPurchase.pressed.connect(_save_auto_purchase)
	for field: LineEdit in [%AutoReserveMinimum, %AutoReserveTarget, %AutoDailyLimit, %AutoCashFloor]:
		field.text_changed.connect(_refresh_auto_draft.unbind(1))
	var scarcity_mark: ColorRect = %ScarcityMark
	var marker_position := CityEconomy.SCARCE_RESERVES / CityEconomy.COMMITTED_RESERVES
	scarcity_mark.anchor_left = marker_position
	scarcity_mark.anchor_right = marker_position
	%CoverageMeter.max_value = CityEconomy.COMMITTED_RESERVES * 100.0
	%ScarcityLimit.text = "Escasez · %d %%" % roundi(CityEconomy.SCARCE_RESERVES * 100.0)
	%CommitmentLimit.text = "Compromiso · %d %%" % roundi(CityEconomy.COMMITTED_RESERVES * 100.0)
	%CommitmentTitle.text = "Compromiso de %d días" % CityEconomy.COMMITMENT_DAYS
	%ConfidenceRules.text = (
		"Tras %d cierres de preparación, tener menos del %d %% del PIB en euros resta 2 puntos por cierre, hasta 6 por episodio. "
		+ "Tres cierres con el mínimo cubierto permiten que una escasez posterior vuelva a penalizar.\n"
		+ "Vender más del 20 %% de los euros del inicio del día resta 3 puntos. Emitir más del 1 %% del PIB resta 2 desde el tercer día seguido.\n"
		+ "Con el %d %% del PIB en euros y tres cierres estables, recuperas 1 punto al día hasta 50 %%. "
		+ "Cada punto por debajo de 50 reduce el cambio base un 0,4 %% y cada punto por encima lo mejora un 0,2 %%."
	) % [
		CityEconomy.CONFIDENCE_GRACE, roundi(CityEconomy.SCARCE_RESERVES * 100.0),
		roundi(CityEconomy.RECOVERY_RESERVES * 100.0),
	]


func bind_economy(economy: CityEconomy) -> void:
	_economy = economy
	_economy.money_changed.connect(refresh.unbind(1))
	_economy.population_changed.connect(_refresh_gdp.unbind(1))


func open() -> void:
	show()
	_load_auto_fields()
	refresh()
	%OperationMode.grab_focus()


func refresh() -> void:
	if not visible or _economy == null:
		return
	var baseline := _economy.monetary_forecast()
	_refresh_gdp()
	_refresh_summary(baseline)
	_refresh_reserves()
	_refresh_commitment(baseline)
	_refresh_auto_purchase(baseline.automatic_purchase)
	_refresh_operation()


func _refresh_gdp() -> void:
	if not visible or _economy == null:
		return
	var pending := _economy.gdp_history.is_empty()
	var per_capita := _economy.annual_gdp_per_capita()
	%GdpValue.text = "PIB estimado · %s" % (
		"Pendiente" if pending else _signed_amount(roundi(_economy.annual_gdp))
	)
	%GdpPerCapitaValue.text = "Por habitante · %s" % (
		"Pendiente" if pending or is_nan(per_capita) else _signed_amount(roundi(per_capita))
	)


func _refresh_summary(baseline: Dictionary) -> void:
	var state := _economy.confidence
	var score := int(state.score)
	var base := _economy.base_euros_per_crown
	var exchange := _economy.euros_per_crown
	var adjustment := (exchange / base - 1.0) * 100.0
	%ConfidenceValue.text = "%d %%" % score
	%ConfidenceValue.tooltip_text = "Último cierre · %+d puntos" % state.last_delta
	if not state.last_reason.is_empty():
		%ConfidenceValue.tooltip_text += "\n" + state.last_reason
	%ConfidenceStatus.text = "Neutral · sin ajuste al cambio" if is_zero_approx(adjustment) \
		else "%s%s sobre el cambio base" % ["+" if adjustment > 0 else "", _percent(adjustment)]
	%ExchangeValue.text = Currency.format_exchange_rate(exchange)
	%ExchangeBase.text = "Cambio base · %s" % Currency.format_exchange_rate(base)
	%InflationValue.text = _percent(_economy.annual_inflation)
	%ConfidenceForecast.text = "Próximo cierre · %s" % _confidence_impact(baseline)
	if not baseline.confidence.last_reason.is_empty():
		%ConfidenceForecast.text += "\n" + baseline.confidence.last_reason
	%ConfidenceForecast.tooltip_text = "Previsión con el PIB actual y las operaciones ya realizadas."


func _refresh_reserves() -> void:
	var euros := _economy.euro_cents
	var state := _economy.confidence
	%EuroBalance.text = _euro_balance()
	%GoldBalance.text = "Oro · %s" % _color_balance(
		_fixed_units(_economy.gold_grams, 1000, 3) + " kg", _economy.gold_grams
	)
	%GoldPrice.text = "%s/kg" % _format_euros(CityEconomy.GOLD_EUROS_PER_KG * Currency.UNIT)
	var has_gdp := _economy.annual_gdp > 0.0
	%CoverageMeter.visible = has_gdp
	%ReserveStatus.visible = has_gdp
	if not has_gdp:
		%ReserveCoverage.text = "Cobertura pendiente del primer PIB positivo."
		return
	var coverage := _economy.reserve_coverage_percent(euros)
	var scarce := _economy.reserve_threshold(CityEconomy.SCARCE_RESERVES)
	%CoverageMeter.value = coverage
	%ReserveCoverage.text = "Los euros cubren el %s del PIB" % _percent(coverage)
	if euros >= scarce:
		%ReserveStatus.text = "Mínimo cubierto · %s" % _format_euros(scarce)
	else:
		%ReserveStatus.text = "Faltan %s para el mínimo de %s" % [_format_euros(scarce - euros), _format_euros(scarce)]
		if state.scarce_days == 3:
			%ReserveStatus.text += " · penalización agotada"
	if state.grace > 0:
		%ReserveStatus.text += "\nPreparación · %d cierres sin penalización por escasez" % state.grace


func _refresh_commitment(baseline: Dictionary) -> void:
	var state := _economy.confidence
	var button: Button = %CommitmentAction
	var status: Label = %CommitmentStatus
	var active := int(state.commitment_euros) > 0
	var target := int(state.commitment_euros) if active else _economy.reserve_threshold(CityEconomy.COMMITTED_RESERVES)
	%CommitmentMinimum.text = _format_euros(target) if target > 0 else "—"
	%CommitmentImpact.text = "+1 por cierre cumplido y +2 al completar. Incumplir o cancelar cuesta 8 puntos."
	button.tooltip_text = ""
	if active:
		var days := int(state.commitment_days)
		%CommitmentState.text = "Activo · %d cierres restantes" % days if days > 0 else "Cancelación pendiente"
		button.text = "Cancelar (−8 puntos)"
		button.disabled = days == 0
		if days == 0:
			status.text = "La cancelación se aplica en el próximo cierre."
			%CommitmentImpact.text = _confidence_impact(baseline)
		elif _economy.euro_cents < target:
			status.text = "Repón %s antes del cierre para cumplir el mínimo." % _format_euros(target - _economy.euro_cents)
		else:
			status.text = "Mínimo fijo cubierto con tus reservas actuales."
		if days > 0:
			button.tooltip_text = "Si cancelas · %s\nPodrás anunciar otro tras siete cierres." \
				% _confidence_impact(_economy.monetary_forecast(0, 0, 0, true))
		return
	%CommitmentState.text = "Sin compromiso activo"
	button.text = "Anunciar compromiso"
	button.disabled = not _economy.can_announce_commitment()
	if state.cooldown > 0:
		status.text = "Podrás anunciar otro en %d cierres." % state.cooldown
	elif target == 0:
		status.text = "Disponible cuando se estime un PIB positivo."
	elif _economy.euro_cents < target:
		status.text = "Te faltan %s para anunciarlo." % _format_euros(target - _economy.euro_cents)
	else:
		status.text = "Puedes fijar este importe como mínimo durante %d cierres." % CityEconomy.COMMITMENT_DAYS


func _change_commitment() -> void:
	if _economy.confidence.commitment_days > 0:
		_economy.cancel_commitment()
	else:
		_economy.announce_commitment()


func _toggle_auto_purchase(expanded: bool) -> void:
	%AutoPurchaseForm.visible = expanded
	%AutoPurchaseToggle.text = "Ocultar ajustes" if expanded else "Configurar"
	if expanded:
		_load_auto_fields()
		_refresh_auto_draft()
		$Content/Scroll.ensure_control_visible.call_deferred(%AutoPurchaseForm)


func _load_auto_fields() -> void:
	var settings := _economy.auto_euro
	%AutoPurchaseEnabled.set_pressed_no_signal(settings.enabled)
	%AutoReserveMinimum.text = _fixed_units(settings.minimum, 100, 2)
	%AutoReserveTarget.text = _fixed_units(settings.target, 100, 2)
	%AutoDailyLimit.text = _fixed_units(settings.daily_limit, Currency.UNIT, 2)
	%AutoCashFloor.text = _fixed_units(settings.cash_floor, Currency.UNIT, 2)


func _auto_purchase_settings() -> Dictionary:
	return {
		"enabled": %AutoPurchaseEnabled.button_pressed,
		"minimum": _parse_quantity(%AutoReserveMinimum.text, 2),
		"target": _parse_quantity(%AutoReserveTarget.text, 2),
		"daily_limit": _parse_quantity(%AutoDailyLimit.text, 2),
		"cash_floor": _parse_quantity(%AutoCashFloor.text, 2, -1),
	}


func _valid_auto_settings(settings: Dictionary) -> bool:
	return CityEconomy.valid_auto_euro_limits(settings.minimum, settings.target,
		settings.daily_limit, settings.cash_floor)


func _save_auto_purchase() -> void:
	var settings := _auto_purchase_settings()
	if _valid_auto_settings(settings):
		_economy.set_auto_euro(settings)


func _refresh_auto_purchase(purchase: Dictionary) -> void:
	%AutoPurchaseStatus.text = _auto_purchase_summary(purchase)
	if _economy.auto_euro.enabled and purchase.amount == 0:
		%AutoPurchaseStatus.text = "Próximo cierre · " + %AutoPurchaseStatus.text
	_refresh_auto_draft()


func _refresh_auto_draft() -> void:
	if not %AutoPurchaseForm.visible or _economy == null:
		return
	var settings := _auto_purchase_settings()
	var valid := _valid_auto_settings(settings)
	%ApplyAutoPurchase.disabled = not valid or settings == _economy.auto_euro
	if not valid:
		%AutoPurchasePreview.text = "Indica un mínimo mayor que 0, un objetivo entre el mínimo y el 100 %, " \
			+ "un gasto diario mayor que 0 y una tesorería mínima de 0 ç o más."
		return
	var minimum := _economy.reserve_threshold(float(settings.minimum) / CityEconomy.RESERVE_PERCENT_SCALE)
	var target := _economy.reserve_threshold(float(settings.target) / CityEconomy.RESERVE_PERCENT_SCALE)
	var thresholds := ""
	if target > 0:
		thresholds = "Mínimo · %s    |    Objetivo · %s\n" % [_format_euros(minimum), _format_euros(target)]
	var purchase := _economy.automatic_euro_forecast(settings)
	var prefix := "Con estos ajustes · " if settings != _economy.auto_euro else ""
	%AutoPurchasePreview.text = thresholds + prefix + _auto_purchase_summary(purchase) \
		+ "\nEstimación con el PIB, el cambio y la tesorería actuales."
	if purchase.amount > 0:
		var cash_after := _economy.money - int(purchase.cost)
		var euros_after := _economy.euro_cents + int(purchase.amount)
		%AutoPurchasePreview.text += "\nTras la compra · %s en reservas y %s en tesorería." % [
			_color_balance(_format_euros(euros_after), euros_after), _signed_amount(cash_after),
		]


func _auto_purchase_summary(purchase: Dictionary) -> String:
	match purchase.status:
		CityEconomy.AutoEuroStatus.BUY:
			return "Próximo cierre · Comprar %s · %s" % [
				_format_euros(purchase.amount), _signed_amount(-int(purchase.cost)),
			]
		CityEconomy.AutoEuroStatus.COVERED:
			return "Sin compra prevista. Las reservas cubren el mínimo."
		CityEconomy.AutoEuroStatus.NO_BUDGET:
			return "Sin compra prevista. El límite diario o la tesorería mínima dejan presupuesto insuficiente."
		CityEconomy.AutoEuroStatus.NO_GDP:
			return "En espera de un PIB positivo."
		CityEconomy.AutoEuroStatus.NO_BANK:
			return "En pausa hasta que haya un Banco Central."
	return "Desactivada."


func _refresh_operation() -> void:
	if not visible or _economy == null:
		return
	var mode := _operation()
	var issuing := mode == Operation.ISSUE
	var buying := mode == Operation.BUY
	var asset := _asset()
	var gold := not issuing and asset == CityEconomy.Reserve.GOLD
	var amount := _parse_quantity(%OperationAmount.text, 3 if gold else 2)
	var baseline := _economy.monetary_forecast()
	%AssetField.visible = not issuing
	%AmountCaption.text = "Cantidad en %s" % ("ç" if issuing else "kg" if gold else "€")
	%OperationAmount.placeholder_text = "0,000" if gold else "0,00"
	%OperationAmount.editable = not issuing or _economy.annual_gdp > 0.0
	%ConfirmOperation.text = ["Confirmar compra", "Confirmar venta", "Confirmar emisión"][mode]
	%ConfirmOperation.disabled = not (_economy.can_issue(amount) if issuing else _economy.can_trade(asset, amount, buying))
	%OperationCash.text = "—"
	%OperationResult.text = "Introduce una cantidad para ver el efecto."
	%OperationForecast.text = _operation_forecast(baseline)
	%OperationWarning.hide()
	if not %OperationAmount.editable:
		%OperationResult.text = "Podrás emitir cuando se estime un PIB positivo."
	if amount <= 0 or not %OperationAmount.editable:
		return
	var quote := amount if issuing else _economy.reserve_quote(asset, amount, buying)
	if quote <= 0:
		%OperationResult.text = "La cantidad no tiene una cotización válida."
		return
	%OperationCash.text = _signed_amount(-quote if buying else quote, true)
	if %ConfirmOperation.disabled:
		if issuing:
			%OperationResult.text = "La emisión excede el límite disponible."
		elif buying:
			%OperationResult.text = "Comprueba la tesorería y el límite de reservas."
		else:
			%OperationResult.text = "Comprueba las reservas disponibles y el límite de tesorería."
		return
	var change := amount if buying else -amount
	var euro_change := change if not issuing and not gold else 0
	var gold_change := change if gold else 0
	var trade_cash_change := 0 if issuing else -quote if buying else quote
	var forecast := _economy.monetary_forecast(amount if issuing else 0, euro_change, gold_change, false, trade_cash_change)
	%OperationForecast.text = _operation_forecast(forecast)
	var result: RichTextLabel = %OperationResult
	if issuing:
		result.text = "Inflación sin emitir · %s" % _percent(baseline.inflation)
	elif gold:
		var grams := _economy.gold_grams + gold_change
		result.text = "Oro tras operar · %s" % _color_balance(_fixed_units(grams, 1000, 3) + " kg", grams)
	else:
		var euros := _economy.euro_cents + euro_change
		result.text = "Euros tras operar · %s" % _color_balance(_format_euros(euros), euros)
	var reasons: String = forecast.confidence.last_reason
	if not reasons.is_empty():
		%OperationWarning.text = reasons
		%OperationWarning.show()


func _operation_forecast(forecast: Dictionary) -> String:
	var summary := "%s\nInflación anual · %s" % [_confidence_impact(forecast), _percent(forecast.inflation)]
	if forecast.automatic_purchase.amount > 0:
		summary += "\nIncluye una compra automática de %s." % _format_euros(forecast.automatic_purchase.amount)
	return summary


func _confidence_impact(forecast: Dictionary) -> String:
	return "Confianza %d %% (%+d puntos) · %s" % [
		forecast.confidence.score, forecast.confidence.last_delta, Currency.format_exchange_rate(forecast.exchange),
	]


func _on_operation_selected(_index: int) -> void:
	%OperationAmount.clear()
	_refresh_operation()


func _on_asset_selected(_index: int) -> void:
	%OperationAmount.clear()
	_refresh_operation()


func _confirm_operation() -> void:
	var mode := _operation()
	var asset := _asset()
	var amount := _parse_quantity(%OperationAmount.text, 3 if mode != Operation.ISSUE and asset == CityEconomy.Reserve.GOLD else 2)
	var applied := _economy.issue(amount) if mode == Operation.ISSUE \
		else _economy.trade(asset, amount, mode == Operation.BUY)
	if applied:
		%OperationAmount.clear()
		%OperationAmount.grab_focus()
	refresh()


func _toggle_rules(expanded: bool) -> void:
	%ConfidenceRules.visible = expanded
	%RulesToggle.text = "Ocultar reglas de confianza" if expanded else "Ver reglas de confianza"


func _operation() -> Operation:
	return %OperationMode.selected as Operation


func _asset() -> CityEconomy.Reserve:
	return %ReserveAsset.selected as CityEconomy.Reserve


func _parse_quantity(value: String, decimals: int, invalid := 0) -> int:
	var parts := value.strip_edges().replace(",", ".").split(".")
	if parts.size() > 2:
		return invalid
	var whole := parts[0]
	var fraction := parts[1] if parts.size() == 2 else ""
	if not whole.is_empty() and not whole.is_valid_int():
		return invalid
	if whole.begins_with("+") or whole.begins_with("-") or fraction.length() > decimals:
		return invalid
	if not fraction.is_empty() and (not fraction.is_valid_int() or fraction.begins_with("+") or fraction.begins_with("-")):
		return invalid
	if whole.is_empty() and fraction.is_empty():
		return invalid
	var units := (whole + fraction.rpad(decimals, "0")).lstrip("0")
	if units.length() > str(CityEconomy.MAX_AMOUNT).length():
		return invalid
	var amount := units.to_int()
	return amount if amount <= CityEconomy.MAX_AMOUNT else invalid


func _percent(value: float) -> String:
	return ("%.2f" % value).replace(".", ",") + " %"


func _fixed_units(amount: int, scale: int, decimals: int) -> String:
	return "%d,%s" % [amount / scale, str(amount % scale).lpad(decimals, "0")]


func _euro_balance() -> String:
	var formatted := _format_euros(_economy.euro_cents).trim_suffix(" €")
	if _economy.euro_cents % Currency.UNIT == 0:
		formatted += ",00"
	return _color_balance(formatted + " €", _economy.euro_cents)


func _format_euros(cents: int) -> String:
	return Currency.format_amount(cents, true).trim_suffix(" ç") + " €"


func _signed_amount(amount: int, show_plus := false) -> String:
	var sign_prefix := "+" if show_plus and amount > 0 else ""
	return _color_balance(sign_prefix + Currency.format_amount(amount, true), amount)


func _color_balance(value: String, amount: int) -> String:
	if amount == 0:
		return value
	var key := &"positive_balance" if amount > 0 else &"negative_balance"
	return "[color=#%s]%s[/color]" % [get_theme_color(key, &"BalanceText").to_html(false), value]
