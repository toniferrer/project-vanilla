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
const CONFIDENCE_NEUTRAL := 50
const CONFIDENCE_GRACE := 7
const COMMITMENT_DAYS := 30
const COMMITMENT_COOLDOWN := 7
const SCARCE_RESERVES := 0.01
const COMMITTED_RESERVES := 0.03
const RECOVERY_RESERVES := 0.05
const RESERVE_PERCENT_SCALE := 10_000
const AUTO_EURO_DEFAULTS := {
	"enabled": false, "minimum": 150, "target": 200,
	"daily_limit": 2000 * Currency.UNIT, "cash_floor": 10000 * Currency.UNIT,
}
const CONFIDENCE_DEFAULTS := {
	"score": CONFIDENCE_NEUTRAL, "grace": CONFIDENCE_GRACE,
	"scarce_days": 0, "adequate_days": 0, "stable_days": 0, "issue_streak": 0,
	"opening_euros": 0, "net_euros_sold": 0,
	"commitment_euros": 0, "commitment_days": 0, "cooldown": 0,
	"last_delta": 0, "last_reason": "",
}

enum Reserve { EURO, GOLD }
enum AutoEuroStatus { DISABLED, NO_BANK, NO_GDP, COVERED, NO_BUDGET, BUY }

var money := STARTING_MONEY
var annual_inflation := 0.0
var base_euros_per_crown := INITIAL_EUROS_PER_CROWN
var euros_per_crown: float:
	get:
		return _exchange_with_confidence(base_euros_per_crown, confidence.score)
var bank_available := false
var confidence := CONFIDENCE_DEFAULTS.duplicate()
var auto_euro := AUTO_EURO_DEFAULTS.duplicate()
var replenishing_euros := false
var euro_cents := 0
var gold_grams := 0
var issued_today := 0
var demolished_output_today := 0
var price_index := 1.0
var gdp_history: Array[int] = []
var annual_gdp := 0.0
var rent_income_today := 0
var private_rent_today := 0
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


func forecast_inflation(additional_issue := 0, euro_change := 0, gold_change := 0) -> float:
	var pressure := 0.0
	if annual_gdp > 0.0:
		var reserves_in_euros := float(euro_cents + euro_change) / Currency.UNIT \
			+ float(gold_grams + gold_change) / 1000.0 * GOLD_EUROS_PER_KG
		var reserve_coverage := reserves_in_euros / base_euros_per_crown * Currency.UNIT / annual_gdp
		pressure = 100.0 * (issued_today + additional_issue) / annual_gdp - minf(2.0, 2.0 * reserve_coverage)
	return maxf(lerpf(annual_inflation, pressure, 0.1), MIN_INFLATION)


func reserve_threshold(share: float) -> int:
	return ceili(clampf(annual_gdp * base_euros_per_crown * share, 0.0, float(MAX_AMOUNT)))


func reserve_coverage_percent(cents: int) -> float:
	return 100.0 * cents / (annual_gdp * base_euros_per_crown) if annual_gdp > 0.0 else 0.0


func can_announce_commitment() -> bool:
	var minimum := reserve_threshold(COMMITTED_RESERVES)
	return bank_available and confidence.commitment_euros == 0 and confidence.cooldown == 0 \
		and minimum > 0 and euro_cents >= minimum


func announce_commitment() -> void:
	if not can_announce_commitment():
		return
	confidence.commitment_euros = reserve_threshold(COMMITTED_RESERVES)
	confidence.commitment_days = COMMITMENT_DAYS
	monetary_state_changed.emit()


func cancel_commitment() -> void:
	if confidence.commitment_days == 0:
		return
	confidence.commitment_days = 0
	monetary_state_changed.emit()


func set_auto_euro(settings: Dictionary) -> void:
	if not valid_auto_euro_limits(settings.minimum, settings.target, settings.daily_limit, settings.cash_floor):
		return
	if auto_euro != settings:
		replenishing_euros = false
	auto_euro = settings.duplicate()
	monetary_state_changed.emit()


static func valid_auto_euro_limits(minimum: int, target: int, daily_limit: int, cash_floor: int) -> bool:
	return minimum > 0 and minimum <= target and target <= RESERVE_PERCENT_SCALE \
		and daily_limit > 0 and daily_limit <= MAX_AMOUNT and cash_floor >= 0 and cash_floor <= MAX_AMOUNT


func automatic_euro_forecast(settings: Dictionary, euro_change := 0, cash_change := 0) -> Dictionary:
	var result := {"amount": 0, "cost": 0, "replenishing": false, "status": AutoEuroStatus.DISABLED}
	if not settings.enabled:
		return result
	if not bank_available:
		result.status = AutoEuroStatus.NO_BANK
		result.replenishing = replenishing_euros
		return result
	if annual_gdp <= 0.0:
		result.status = AutoEuroStatus.NO_GDP
		result.replenishing = replenishing_euros
		return result
	var euros := euro_cents + euro_change
	var minimum := reserve_threshold(float(settings.minimum) / RESERVE_PERCENT_SCALE)
	var target := reserve_threshold(float(settings.target) / RESERVE_PERCENT_SCALE)
	var continuing := settings == auto_euro and replenishing_euros
	if euros >= target or (euros >= minimum and not continuing):
		result.status = AutoEuroStatus.COVERED
		return result
	var budget := mini(int(settings.daily_limit), money + cash_change - int(settings.cash_floor))
	var amount := _affordable_euro_purchase(target - euros, budget)
	result.amount = amount
	result.cost = reserve_quote(Reserve.EURO, amount, true)
	result.replenishing = euros + amount < target
	result.status = AutoEuroStatus.BUY if amount > 0 else AutoEuroStatus.NO_BUDGET
	return result


func _affordable_euro_purchase(wanted: int, budget: int) -> int:
	if budget <= 0:
		return 0
	var full_cost := reserve_quote(Reserve.EURO, wanted, true)
	if full_cost > 0 and full_cost <= budget:
		return wanted
	# Find the largest purchase whose rounded quote fits both spending limits.
	var lower := 0
	var upper := wanted
	while lower < upper:
		var amount := lower + (upper - lower + 1) / 2
		var cost := reserve_quote(Reserve.EURO, amount, true)
		if cost > 0 and cost <= budget:
			lower = amount
		else:
			upper = amount - 1
	return lower


func monetary_forecast(additional_issue := 0, euro_change := 0, gold_change := 0, cancel := false,
		trade_cash_change := 0) -> Dictionary:
	var purchase := automatic_euro_forecast(auto_euro, euro_change, trade_cash_change + additional_issue)
	euro_change += int(purchase.amount)
	var next := confidence.duplicate()
	var euros := euro_cents + euro_change
	var reasons := PackedStringArray()
	var points := _commitment_points(next, euros, cancel, reasons)
	if bank_available and annual_gdp > 0.0:
		points += _reserve_confidence_points(next, euros, euro_change, additional_issue, points, reasons)
	next.score = clampi(int(confidence.score) + clampi(points, -10, 3), 0, 100)
	next.last_delta = int(next.score) - int(confidence.score)
	next.last_reason = " · ".join(reasons)
	next.opening_euros = euros
	next.net_euros_sold = 0
	var inflation := forecast_inflation(additional_issue, euro_change, gold_change)
	var base := clampf(base_euros_per_crown / pow(1.0 + inflation / 100.0, 1.0 / DAYS_PER_YEAR), MIN_FACTOR, MAX_FACTOR)
	return {"confidence": next, "inflation": inflation, "base": base, "automatic_purchase": purchase,
		"exchange": _exchange_with_confidence(base, next.score)}


func _commitment_points(next: Dictionary, euros: int, cancel: bool, reasons: PackedStringArray) -> int:
	next.cooldown = maxi(int(next.cooldown) - 1, 0)
	if next.commitment_euros == 0:
		return 0
	if cancel or not bank_available or next.commitment_days == 0 or euros < next.commitment_euros:
		next.commitment_euros = 0
		next.commitment_days = 0
		next.cooldown = COMMITMENT_COOLDOWN
		reasons.append("Compromiso incumplido −8")
		return -8
	next.commitment_days -= 1
	if next.commitment_days == 0:
		next.commitment_euros = 0
		reasons.append("Compromiso completado +3")
		return 3
	reasons.append("Compromiso cumplido +1")
	return 1


func _reserve_confidence_points(next: Dictionary, euros: int, euro_change: int,
		additional_issue: int, commitment_points: int, reasons: PackedStringArray) -> int:
	var points := 0
	var large_sale: bool = next.net_euros_sold - euro_change > next.opening_euros * 0.20
	var large_issue := issued_today + additional_issue > annual_gdp * 0.01
	next.issue_streak = mini(int(next.issue_streak) + 1, 3) if large_issue else 0
	if large_sale:
		points -= 3
		reasons.append("Venta neta superior al 20 % −3")
	if next.issue_streak >= 3:
		points -= 2
		reasons.append("Emisión elevada durante tres días o más −2")
	if euros >= reserve_threshold(SCARCE_RESERVES):
		next.adequate_days = mini(int(next.adequate_days) + 1, 3)
		if next.adequate_days == 3:
			next.scarce_days = 0
	else:
		next.adequate_days = 0
		if next.grace == 0 and next.scarce_days < 3:
			next.scarce_days += 1
			points -= 2
			reasons.append("Escasez de euros −2")
	next.grace = maxi(int(next.grace) - 1, 0)
	if euros >= reserve_threshold(RECOVERY_RESERVES) and not large_sale and not large_issue and commitment_points >= 0:
		next.stable_days = mini(int(next.stable_days) + 1, 3)
		if next.stable_days == 3 and int(next.score) + commitment_points < CONFIDENCE_NEUTRAL:
			points += 1
			reasons.append("Recuperación tras cierres estables +1")
	else:
		next.stable_days = 0
	return points


static func _exchange_with_confidence(base: float, score: int) -> float:
	var adjustment := (score - CONFIDENCE_NEUTRAL) * (0.004 if score < CONFIDENCE_NEUTRAL else 0.002)
	return clampf(base * (1.0 + adjustment), MIN_FACTOR, MAX_FACTOR)


func close_monetary_day(output: int, starts_year: bool) -> void:
	gdp_history.append(output + demolished_output_today)
	demolished_output_today = 0
	if gdp_history.size() > GDP_WINDOW:
		gdp_history.pop_front()
	_update_gdp()
	var closing := monetary_forecast()
	var purchase: Dictionary = closing.automatic_purchase
	replenishing_euros = purchase.replenishing
	euro_cents += int(purchase.amount)
	money -= int(purchase.cost)
	confidence = closing.confidence
	annual_inflation = closing.inflation
	issued_today = 0
	var annual_factor := 1.0 + annual_inflation / 100.0
	base_euros_per_crown = closing.base
	if starts_year:
		price_index = clampf(price_index * annual_factor, MIN_FACTOR, MAX_FACTOR)
	if purchase.cost > 0:
		money_changed.emit(money)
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
		confidence.net_euros_sold -= change
	else:
		gold_grams += change
	var quote := reserve_quote(asset, amount, buying)
	change_money(-quote if buying else quote)
	monetary_state_changed.emit()
	return true


func save_monetary_state() -> Dictionary:
	return {
		"annual_inflation": annual_inflation, "euros_per_crown": base_euros_per_crown,
		"euro_cents": euro_cents, "gold_grams": gold_grams, "issued_today": issued_today,
		"price_index": price_index, "gdp_history": gdp_history.duplicate(),
		"demolished_output_today": demolished_output_today,
		"confidence": confidence.duplicate(),
		"auto_euro": auto_euro.duplicate(), "replenishing_euros": replenishing_euros,
	}


func restore_monetary_state(state: Dictionary) -> void:
	if state.is_empty():
		return
	annual_inflation = float(state.annual_inflation)
	base_euros_per_crown = float(state.euros_per_crown)
	euro_cents = int(state.euro_cents)
	gold_grams = int(state.gold_grams)
	issued_today = int(state.issued_today)
	price_index = float(state.price_index)
	demolished_output_today = int(state.get("demolished_output_today", 0))
	confidence = CONFIDENCE_DEFAULTS.duplicate()
	confidence.opening_euros = euro_cents
	var saved_confidence: Dictionary = state.get("confidence", {})
	for key in CONFIDENCE_DEFAULTS:
		if CONFIDENCE_DEFAULTS[key] is int:
			confidence[key] = int(saved_confidence.get(key, confidence[key]))
	confidence.last_reason = str(saved_confidence.get("last_reason", ""))
	var saved_auto_euro: Dictionary = state.get("auto_euro", AUTO_EURO_DEFAULTS)
	auto_euro = {
		"enabled": bool(saved_auto_euro.enabled),
		"minimum": int(saved_auto_euro.minimum), "target": int(saved_auto_euro.target),
		"daily_limit": int(saved_auto_euro.daily_limit), "cash_floor": int(saved_auto_euro.cash_floor),
	}
	replenishing_euros = bool(state.get("replenishing_euros", false)) and auto_euro.enabled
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
	private_rent_today = 0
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
	var home := resident.home_building as Building
	if not is_instance_valid(home) or _is_rent_free_home(home) or _owns_home(resident, home):
		resident.record_rent_payment(true)
		return
	var exemption := _housing_rent_exemption_for(resident)
	var rent := housing_rent()
	if not exemption.is_empty():
		if not home.private_property:
			_record_law_balance(exemption, -rent)
		rent = 0
	resident.record_rent_payment(resident.money >= rent or rent == 0)
	resident.money -= rent
	if home.private_property:
		collect_private_rent(home, rent)
	else:
		collect_rent(rent, CityLaws.HOUSING_RENT)


func collect_rent(amount: int, law_id := "") -> void:
	rent_income_today += amount
	if not law_id.is_empty() and amount != 0:
		_record_law_balance(law_id, amount)
	change_money(amount)
	daily_income_changed.emit()


func collect_private_rent(building: Building, amount: int) -> void:
	building.credit_property_owner(amount)
	private_rent_today += amount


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


func housing_rent_for(resident: Building.Inhabitant, home: Building = null) -> int:
	var residence := home if home != null else resident.home_building as Building
	return 0 if _is_rent_free_home(residence) or _owns_home(resident, residence) else formal_housing_rent_for(resident)


func _owns_home(resident: Building.Inhabitant, home: Building) -> bool:
	return is_instance_valid(home) and is_instance_valid(home.property_owner) \
		and home.property_owner.family == resident.family


func formal_housing_rent_for(resident: Building.Inhabitant) -> int:
	return housing_rent() if _housing_rent_exemption_for(resident).is_empty() else 0


func _is_rent_free_home(home: Polygon2D) -> bool:
	return is_instance_valid(home) and home.kind() in [Building.Kind.INFORMAL_HOME, Building.Kind.SOCIAL_HOUSING]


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
