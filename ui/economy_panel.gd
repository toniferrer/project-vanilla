extends PanelContainer

signal close_requested

const CityEconomy := preload("res://world/economy/city_economy.gd")
const Currency := preload("res://world/economy/currency.gd")
const COMPACT_WINDOW_WIDTH := 1100
const WIDE_PANEL_WIDTH := 1160.0
const COMPACT_PANEL_WIDTH := 900.0

var _economy: CityEconomy


func _ready() -> void:
	%CloseEconomy.pressed.connect(close_requested.emit)
	%ReserveAsset.item_selected.connect(_on_asset_selected)
	%ReserveInput.text_changed.connect(_refresh_trade.unbind(1))
	%IssueInput.text_changed.connect(_refresh_issue.unbind(1))
	%BuyReserve.pressed.connect(_trade.bind(true))
	%SellReserve.pressed.connect(_trade.bind(false))
	%ConfirmIssue.pressed.connect(_issue)
	get_window().size_changed.connect(_layout_cards)
	_layout_cards()


func bind_economy(economy: CityEconomy) -> void:
	_economy = economy
	_economy.money_changed.connect(refresh.unbind(1))


func open() -> void:
	show()
	refresh()
	%ReserveAsset.grab_focus()


func _layout_cards() -> void:
	var compact := get_window().size.x < COMPACT_WINDOW_WIDTH
	%Operations.vertical = compact
	var panel_width := COMPACT_PANEL_WIDTH if compact else WIDE_PANEL_WIDTH
	offset_left = -panel_width / 2.0
	offset_right = panel_width / 2.0
	anchor_top = 0.0 if compact else 0.5
	anchor_bottom = 1.0 if compact else 0.5
	offset_top = 115.0 if compact else -286.0
	offset_bottom = -130.0 if compact else 286.0


func refresh() -> void:
	if not visible or _economy == null:
		return
	var gdp := "Pendiente" if _economy.gdp_history.is_empty() else _signed_amount(roundi(_economy.annual_gdp))
	%GdpValue.text = gdp
	%InflationValue.text = _percent(_economy.annual_inflation)
	%ExchangeValue.text = Currency.format_exchange_rate(_economy.euros_per_crown)
	%EuroBalance.text = _euro_balance()
	%GoldBalance.text = _color_balance(_fixed_units(_economy.gold_grams, 1000, 3) + " kg", _economy.gold_grams)
	%GoldPrice.text = "%s por kg" % _format_euros(CityEconomy.GOLD_EUROS_PER_KG * Currency.UNIT)
	_refresh_trade()
	_refresh_issue()


func _refresh_trade() -> void:
	var asset := _asset()
	var amount := _reserve_quantity()
	var buy_quote := _economy.reserve_quote(asset, amount, true)
	var sell_quote := _economy.reserve_quote(asset, amount, false)
	%BuyReserve.disabled = not _economy.can_trade(asset, amount, true)
	%SellReserve.disabled = not _economy.can_trade(asset, amount, false)
	%BuyQuote.text = _signed_amount(-buy_quote) if buy_quote > 0 else "—"
	%SellQuote.text = _signed_amount(sell_quote) if sell_quote > 0 else "—"
	%BuyReserve.tooltip_text = "Comprueba la cantidad y el saldo disponible" if %BuyReserve.disabled else ""
	%SellReserve.tooltip_text = "Comprueba la cantidad y las reservas disponibles" if %SellReserve.disabled else ""


func _refresh_issue() -> void:
	var amount := _parse_quantity(%IssueInput.text, 2)
	var has_gdp := _economy.annual_gdp > 0.0
	%IssueInput.editable = has_gdp
	%ConfirmIssue.disabled = not _economy.can_issue(amount)
	%IssueUnavailable.visible = not has_gdp
	%ForecastCard.visible = has_gdp
	if not has_gdp:
		return
	var baseline := _economy.forecast_inflation()
	%ForecastBaseline.text = _percent(baseline)
	%ForecastWithIssue.text = "—"
	%ForecastImpact.hide()
	if not %ConfirmIssue.disabled:
		var forecast := _economy.forecast_inflation(amount)
		%ForecastWithIssue.text = _percent(forecast)
		var impact := maxf(0.0, forecast - baseline)
		var impact_text := ("%.2f" % impact).replace(".", ",")
		if impact > 0.0 and impact < 0.01:
			impact_text = "< 0,01"
		elif impact > 0.0:
			impact_text = "+" + impact_text
		%ForecastImpact.text = "%s puntos porcentuales" % impact_text
		%ForecastImpact.show()


func _on_asset_selected(_index: int) -> void:
	%ReserveInput.clear()
	%ReserveInput.placeholder_text = "Cantidad en €" if _asset() == CityEconomy.Reserve.EURO else "Cantidad en kg"
	_refresh_trade()


func _trade(buying: bool) -> void:
	if _economy.trade(_asset(), _reserve_quantity(), buying):
		%ReserveInput.clear()
		%ReserveInput.grab_focus()
	refresh()


func _issue() -> void:
	if _economy.issue(_parse_quantity(%IssueInput.text, 2)):
		%IssueInput.clear()
		%IssueInput.grab_focus()
	refresh()


func _asset() -> CityEconomy.Reserve:
	return %ReserveAsset.selected as CityEconomy.Reserve


func _reserve_quantity() -> int:
	return _parse_quantity(%ReserveInput.text, 2 if _asset() == CityEconomy.Reserve.EURO else 3)


func _parse_quantity(value: String, decimals: int) -> int:
	var parts := value.strip_edges().replace(",", ".").split(".")
	if parts.size() > 2:
		return 0
	var whole := parts[0]
	var fraction := parts[1] if parts.size() == 2 else ""
	if not whole.is_empty() and not whole.is_valid_int():
		return 0
	if whole.begins_with("+") or whole.begins_with("-") or fraction.length() > decimals:
		return 0
	if not fraction.is_empty() and (not fraction.is_valid_int() or fraction.begins_with("+") or fraction.begins_with("-")):
		return 0
	var units := (whole + fraction.rpad(decimals, "0")).lstrip("0")
	if units.length() > str(CityEconomy.MAX_AMOUNT).length():
		return 0
	var amount := units.to_int()
	return amount if amount <= CityEconomy.MAX_AMOUNT else 0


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


func _signed_amount(amount: int) -> String:
	return _color_balance(Currency.format_amount(amount, true), amount)


func _color_balance(value: String, amount: int) -> String:
	if amount == 0:
		return value
	var key := &"positive_balance" if amount > 0 else &"negative_balance"
	return "[color=#%s]%s[/color]" % [get_theme_color(key, &"BalanceText").to_html(false), value]
