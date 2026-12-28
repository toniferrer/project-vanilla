extends RefCounted

signal money_changed(balance: int)
signal population_changed(total: int)
signal average_wealth_changed(average: float)
signal available_jobs_changed(total: int)
signal daily_income_changed
signal monetary_state_changed

const Building := preload("res://buildings/building.gd")
const Currency := preload("res://world/economy/currency.gd")
const CityLaws := preload("res://laws/city_laws.gd")
const STARTING_MONEY := 500 * Currency.UNIT
const DAYS_PER_YEAR := 360
const GDP_WINDOW := 30
const INITIAL_EUROS_PER_CROWN := 0.10
const GOLD_EUROS_PER_KG := 100_000
const MIN_INFLATION := -2.0
const MIN_FACTOR := 1.0e-12
const MAX_FACTOR := 1.0e12
const MAX_AMOUNT := 9_007_199_254_740_991

enum Reserve { EURO, GOLD }

var money := STARTING_MONEY
var annual_inflation := 0.0
var euros_per_crown := INITIAL_EUROS_PER_CROWN
var euro_cents := 0
var gold_grams := 0
var issued_today := 0
var demolished_output_today := 0
var price_index := 1.0
var gdp_history: Array[int] = []
var annual_gdp := 0.0
var rent_income_today := 0
var ticket_income_today := 0
var rent_income_yesterday := 0
var law_balance_today := {}
var law_balance_yesterday := {}
var transport_balance_yesterday := 0
var average_wealth := 0.0:
	set(value):
		average_wealth = value
		average_wealth_changed.emit(value)
var _laws: CityLaws
var _population := 0
var _working_age_population := 0
var _jobs := 0


func can_afford(cost: int) -> bool:
	return money >= cost


func change_money(change: int) -> void:
	money += change
	money_changed.emit(money)


func _init(laws: CityLaws) -> void:
	_laws = laws


func indexed_price(base_price: int) -> int:
	return maxi(1, roundi(base_price * price_index)) if base_price > 0 else 0


func food_import_duty(indexed_import_price: int) -> int:
	return _law_share(CityLaws.FOOD_IMPORT_DUTY, indexed_import_price)


func wage_tax(gross_wage: int) -> int:
	return _law_share(CityLaws.WAGE_TAX, gross_wage)


func commercial_sales_tax(gross_revenue: int) -> int:
	return _law_share(CityLaws.COMMERCIAL_SALES_TAX, gross_revenue)


func industrial_environmental_tax(units: int) -> int:
	var rate: Variant = _laws.active_value(CityLaws.INDUSTRIAL_ENVIRONMENTAL_TAX)
	return 0 if rate == null else maxi(0, units) * int(rate)


func food_subsidy_per_unit(indexed_food_price: int) -> int:
	return _law_share(CityLaws.FOOD_SUBSIDY, indexed_food_price)


func _law_share(id: String, amount: int) -> int:
	var rate: Variant = _laws.active_value(id)
	return 0 if rate == null else roundi(amount * (float(rate) / 100.0))


func _update_gdp() -> void:
	var total := 0.0
	for output in gdp_history:
		total += output
	annual_gdp = total * DAYS_PER_YEAR / gdp_history.size() if not gdp_history.is_empty() else 0.0


func annual_gdp_per_capita() -> float:
	return annual_gdp / _population if _population > 0 else NAN


func forecast_inflation(additional_issue := 0) -> float:
	var pressure := 0.0
	if annual_gdp > 0.0:
		var reserves_in_euros := float(euro_cents) / Currency.UNIT + float(gold_grams) / 1000.0 * GOLD_EUROS_PER_KG
		var reserve_coverage := reserves_in_euros / euros_per_crown * Currency.UNIT / annual_gdp
		pressure = 100.0 * (issued_today + additional_issue) / annual_gdp - minf(2.0, 2.0 * reserve_coverage)
	return maxf(lerpf(annual_inflation, pressure, 0.1), MIN_INFLATION)


func close_monetary_day(output: int, starts_year: bool) -> void:
	gdp_history.append(output + demolished_output_today)
	demolished_output_today = 0
	if gdp_history.size() > GDP_WINDOW:
		gdp_history.pop_front()
	_update_gdp()
	annual_inflation = forecast_inflation()
	issued_today = 0
	var annual_factor := 1.0 + annual_inflation / 100.0
	euros_per_crown = clampf(euros_per_crown / pow(annual_factor, 1.0 / DAYS_PER_YEAR), MIN_FACTOR, MAX_FACTOR)
	if starts_year:
		price_index = clampf(price_index * annual_factor, MIN_FACTOR, MAX_FACTOR)
	monetary_state_changed.emit()


func can_issue(amount: int) -> bool:
	return annual_gdp > 0.0 and amount > 0 and amount <= MAX_AMOUNT - issued_today and amount <= MAX_AMOUNT - money


func issue(amount: int) -> bool:
	if not can_issue(amount):
		return false
	issued_today += amount
	change_money(amount)
	monetary_state_changed.emit()
	return true


func reserve_amount(asset: Reserve) -> int:
	return euro_cents if asset == Reserve.EURO else gold_grams


func remove_stolen_reserves(protected: bool) -> int:
	var percent := 14 if protected else 20
	var stolen_euros := euro_cents * percent / 100
	var stolen_gold := gold_grams * percent / 100
	var loot := reserve_quote(Reserve.EURO, stolen_euros, false) + reserve_quote(Reserve.GOLD, stolen_gold, false)
	euro_cents -= stolen_euros
	gold_grams -= stolen_gold
	monetary_state_changed.emit()
	return loot


# The input is in euro cents or grams. The quote is in city cents.
func reserve_quote(asset: Reserve, amount: int, buying: bool) -> int:
	if amount <= 0 or amount > MAX_AMOUNT:
		return 0
	var euro_cents_per_unit := 1 if asset == Reserve.EURO else GOLD_EUROS_PER_KG * Currency.UNIT / 1000
	var raw := float(amount) * euro_cents_per_unit / euros_per_crown
	if not is_finite(raw) or raw > MAX_AMOUNT:
		return 0
	# Snap floating-point noise around whole cents before directional rounding.
	var nearest := roundf(raw)
	if absf(raw - nearest) <= 1.0e-9 and nearest > 0:
		raw = nearest
	return ceili(raw) if buying else floori(raw)


func can_trade(asset: Reserve, amount: int, buying: bool) -> bool:
	var quote := reserve_quote(asset, amount, buying)
	if quote <= 0:
		return false
	if buying:
		return can_afford(quote) and amount <= MAX_AMOUNT - reserve_amount(asset)
	return amount <= reserve_amount(asset) and quote <= MAX_AMOUNT - money


func trade(asset: Reserve, amount: int, buying: bool) -> bool:
	if not can_trade(asset, amount, buying):
		return false
	var change := amount if buying else -amount
	if asset == Reserve.EURO:
		euro_cents += change
	else:
		gold_grams += change
	var quote := reserve_quote(asset, amount, buying)
	change_money(-quote if buying else quote)
	monetary_state_changed.emit()
	return true


func save_monetary_state() -> Dictionary:
	return {
		"annual_inflation": annual_inflation, "euros_per_crown": euros_per_crown,
		"euro_cents": euro_cents, "gold_grams": gold_grams, "issued_today": issued_today,
		"price_index": price_index, "gdp_history": gdp_history.duplicate(),
		"demolished_output_today": demolished_output_today,
	}


func restore_monetary_state(state: Dictionary) -> void:
	if state.is_empty():
		return
	annual_inflation = float(state.annual_inflation)
	euros_per_crown = float(state.euros_per_crown)
	euro_cents = int(state.euro_cents)
	gold_grams = int(state.gold_grams)
	issued_today = int(state.issued_today)
	price_index = float(state.price_index)
	demolished_output_today = int(state.get("demolished_output_today", 0))
	gdp_history.clear()
	for output: Variant in state.gdp_history:
		gdp_history.append(int(output))
	_update_gdp()


func collect_ticket(amount: int) -> void:
	ticket_income_today += amount
	change_money(amount)
	daily_income_changed.emit()


func close_day(tram_maintenance: int) -> void:
	rent_income_yesterday = rent_income_today
	law_balance_yesterday = law_balance_today
	law_balance_today = {}
	transport_balance_yesterday = ticket_income_today - tram_maintenance
	if tram_maintenance > 0:
		change_money(-tram_maintenance)
	rent_income_today = 0
	ticket_income_today = 0
	daily_income_changed.emit()


func employment_balance_sign() -> int:
	return signi(_jobs - _working_age_population)


func change_jobs(change: int) -> void:
	_jobs += change
	available_jobs_changed.emit(_jobs - _working_age_population)


func add_working_age_resident() -> void:
	set_working_age_population(_working_age_population + 1)


func set_working_age_population(total: int) -> void:
	_working_age_population = total
	available_jobs_changed.emit(_jobs - _working_age_population)


func add_resident(resident: Building.Inhabitant) -> void:
	resident.rent_due.connect(_collect_rent.bind(resident))
	_population += 1
	if resident.can_work():
		add_working_age_resident()
	population_changed.emit(_population)


func remove_resident(resident: Building.Inhabitant) -> void:
	resident.rent_due.disconnect(_collect_rent.bind(resident))
	_population -= 1
	if resident.can_work():
		_working_age_population -= 1
		available_jobs_changed.emit(_jobs - _working_age_population)
	population_changed.emit(_population)


func _collect_rent(resident: Building.Inhabitant) -> void:
	if resident.is_in_prison():
		return
	var exemption := _housing_rent_exemption_for(resident)
	var rent := housing_rent()
	if not exemption.is_empty():
		_record_law_balance(exemption, -rent)
		rent = 0
	resident.record_rent_payment(resident.money >= rent or rent == 0)
	resident.money -= rent
	collect_rent(rent, CityLaws.HOUSING_RENT)


func collect_rent(amount: int, law_id := "") -> void:
	rent_income_today += amount
	if not law_id.is_empty() and amount != 0:
		_record_law_balance(law_id, amount)
	change_money(amount)
	daily_income_changed.emit()


func apply_law_balance(id: String, amount: int) -> void:
	_record_law_balance(id, amount)
	change_money(amount)
	daily_income_changed.emit()


func pay_governor_house(amount: int) -> void:
	apply_law_balance(CityLaws.GOVERNOR_HOUSE_BALANCE, -amount)


func _record_law_balance(id: String, amount: int) -> void:
	law_balance_today[id] = int(law_balance_today.get(id, 0)) + amount


func restore_law_balances(today: Dictionary, yesterday: Dictionary) -> void:
	law_balance_today = _read_law_balances(today)
	law_balance_yesterday = _read_law_balances(yesterday)


func _read_law_balances(saved: Dictionary) -> Dictionary:
	var balances := {}
	for id in saved:
		balances[id] = int(saved[id])
	return balances


func sample_average_wealth(resident_wealth: int) -> void:
	average_wealth = float(resident_wealth) / (_population * Currency.UNIT) if _population > 0 else 0.0


func housing_rent() -> int:
	var amount: Variant = _laws.active_value(CityLaws.HOUSING_RENT)
	return 0 if amount == null else int(amount)


func housing_rent_for(resident: Building.Inhabitant) -> int:
	if not _housing_rent_exemption_for(resident).is_empty():
		return 0
	return housing_rent()


func _housing_rent_exemption_for(resident: Building.Inhabitant) -> String:
	if housing_rent() == 0:
		return ""
	if resident.age < Building.Inhabitant.ADULT_AGE and _laws.active_value(CityLaws.MINOR_RENT_EXEMPTION) != null:
		return CityLaws.MINOR_RENT_EXEMPTION
	if resident.is_retired() and _laws.active_value(CityLaws.RETIRED_RENT_EXEMPTION) != null:
		return CityLaws.RETIRED_RENT_EXEMPTION
	if _laws.active_value(CityLaws.UNEMPLOYED_RENT_EXEMPTION) != null \
			and resident.is_working_age() and not resident.has_job() \
			and not resident.is_in_prison() and not resident.is_leaving_city():
		return CityLaws.UNEMPLOYED_RENT_EXEMPTION
	if resident.money < 0 and _laws.active_value(CityLaws.SOCIAL_RENT_EXEMPTION) != null:
		return CityLaws.SOCIAL_RENT_EXEMPTION
	return ""
