extends "res://buildings/building.gd"

signal roof_activity_changed

const JOB_CAPACITY := 6
const PRODUCTS_PER_SHIFT := 20
const PRODUCT_PRICE := 60
const ACTIVITY := {"produced": 0, "wages": 0}
const CLOSING := {"local": 0, "exported": 0, "revenue": 0, "wages": 0, "rent": 0}

var balance := 0
var inventory := 0
var today := ACTIVITY.duplicate()
var yesterday: Dictionary = {}


func kind() -> Kind:
	return Kind.INDUSTRIAL


func module_capacity() -> int:
	return module_job_capacity()


func module_job_capacity() -> int:
	return JOB_CAPACITY


func employment_service() -> ServiceQueue:
	return service


func _update_occupancy(used: int) -> void:
	var was_active := group_occupancy() > 0
	super._update_occupancy(used)
	if was_active != (used > 0):
		roof_activity_changed.emit()


func complete_shift(wage: int) -> void:
	balance -= wage
	inventory += PRODUCTS_PER_SHIFT
	today.produced += PRODUCTS_PER_SHIFT
	today.wages += wage


func daily_rent(rate: int) -> int:
	return rate * (group_job_capacity() / JOB_CAPACITY)


func settle_day(rent: int, local_units: int, price := PRODUCT_PRICE) -> void:
	var revenue := inventory * price
	yesterday = {
		"local": local_units, "exported": inventory - local_units, "revenue": revenue,
		"wages": today.wages, "rent": rent,
	}
	balance += revenue - rent
	inventory = 0
	today = ACTIVITY.duplicate()


func absorb_business(other: Node) -> void:
	balance += other.balance
	inventory += other.inventory
	_merge_business_stats(today, other.today)
	if not other.yesterday.is_empty():
		if yesterday.is_empty():
			yesterday = CLOSING.duplicate()
		_merge_business_stats(yesterday, other.yesterday)
	other.today = ACTIVITY.duplicate()
	other.yesterday = {}
	other.balance = 0
	other.inventory = 0


func save_state(indices: Dictionary, resident_keys: Dictionary, family_ids: Dictionary, route_ids: Dictionary) -> Dictionary:
	var state := super.save_state(indices, resident_keys, family_ids, route_ids)
	if _entrance == self:
		state["business"] = {"balance": balance, "inventory": inventory, "today": today.duplicate(), "yesterday": yesterday.duplicate()}
	return state


func restore_business(state: Dictionary) -> void:
	balance = int(state.get("balance", 0))
	inventory = int(state.get("inventory", 0))
	today = _read_business_stats(ACTIVITY, state.get("today", {}))
	var closing: Dictionary = state.get("yesterday", {})
	yesterday = {} if closing.is_empty() else _read_business_stats(CLOSING, closing)
