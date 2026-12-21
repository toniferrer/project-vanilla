extends "res://buildings/building.gd"

const CUSTOMER_CAPACITY := 10
const JOB_CAPACITY := 2
const STOCK_PER_MODULE := 150
const IMPORT_PRICE := 90
const ACTIVITY := {"sold": 0, "revenue": 0, "cost": 0}
const CLOSING := {"sold": 0, "revenue": 0, "cost": 0, "local": 0, "imported": 0}

var balance := 0
var inventory := 0
var stock_value := 0
var ran_out_today := false
var today := ACTIVITY.duplicate()
var yesterday: Dictionary = {}

var _employment: ServiceQueue


func kind() -> Kind:
	return Kind.COMMERCIAL


func module_capacity() -> int:
	return CUSTOMER_CAPACITY


func module_job_capacity() -> int:
	return JOB_CAPACITY


func daily_rent(rate: int) -> int:
	return rate * (group_capacity() / CUSTOMER_CAPACITY)


func employment_service() -> ServiceQueue:
	return _employment


func complete_shift(wage: int) -> void:
	balance -= wage


func set_group_capacity(capacity: int, residents: int, jobs: int) -> void:
	super.set_group_capacity(capacity, residents, jobs)
	if jobs == 0:
		_employment = null
	elif _employment == null:
		_employment = ServiceQueue.new(jobs, employment_shift_count(), jobs_per_shift())
	else:
		_employment.set_capacity(jobs, jobs_per_shift())


func stock_target() -> int:
	return (group_capacity() / CUSTOMER_CAPACITY) * STOCK_PER_MODULE


func order_size() -> int:
	return maxi(0, stock_target() - inventory)


func available_food() -> int:
	return inventory - service.reserved_food_units


func try_sell_food(units: int, price: int, resident_id: int) -> bool:
	if units <= 0 or available_food() + service.food_reserved_by(resident_id) < units:
		return false
	service.release_food(resident_id)
	# Keep the remaining value in cents so rounding never creates or loses stock value.
	var cost := roundi(float(stock_value) * units / inventory)
	stock_value -= cost
	inventory -= units
	if inventory == 0:
		ran_out_today = true
	balance += price
	today.sold += units
	today.revenue += price
	today.cost += cost
	return true


func settle_day(local_units: int, local_price: int, import_price := IMPORT_PRICE) -> void:
	var imported := order_size() - local_units
	var purchase_cost := local_units * local_price + imported * import_price
	inventory += local_units + imported
	stock_value += purchase_cost
	balance -= purchase_cost
	yesterday = today
	yesterday["local"] = local_units
	yesterday["imported"] = imported
	today = ACTIVITY.duplicate()
	ran_out_today = false


func absorb_business(other: Node) -> void:
	balance += other.balance
	inventory += other.inventory
	stock_value += other.stock_value
	ran_out_today = ran_out_today or other.ran_out_today
	_merge_business_stats(today, other.today)
	if not other.yesterday.is_empty():
		if yesterday.is_empty():
			yesterday = CLOSING.duplicate()
		_merge_business_stats(yesterday, other.yesterday)
	other.balance = 0
	other.inventory = 0
	other.stock_value = 0
	other.ran_out_today = false
	other.today = ACTIVITY.duplicate()
	other.yesterday = {}


func save_state(indices: Dictionary, resident_keys: Dictionary, family_ids: Dictionary, route_ids: Dictionary) -> Dictionary:
	var state := super.save_state(indices, resident_keys, family_ids, route_ids)
	if _entrance == self:
		state["business"] = {
			"balance": balance, "inventory": inventory, "stock_value": stock_value,
			"ran_out_today": ran_out_today,
			"today": today.duplicate(), "yesterday": yesterday.duplicate(),
		}
	return state


func restore_business(state: Dictionary) -> void:
	balance = int(state.get("balance", 0))
	inventory = int(state.get("inventory", 0))
	stock_value = int(state.get("stock_value", 0))
	today = _read_business_stats(ACTIVITY, state.get("today", {}))
	ran_out_today = state.get("ran_out_today", inventory == 0 and int(today.sold) > 0)
	var closing: Dictionary = state.get("yesterday", {})
	yesterday = {} if closing.is_empty() else _read_business_stats(CLOSING, closing)
