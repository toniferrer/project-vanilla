extends "res://buildings/building.gd"

signal roof_activity_changed

const MORNING_JOBS := 4
const OTHER_SHIFT_JOBS := 3
const JOB_CAPACITY := MORNING_JOBS + 2 * OTHER_SHIFT_JOBS
const PRODUCTS_PER_SHIFT := 20
const PRODUCT_PRICE := 60
const EXIT_PHASE_COUNT := 5
const EXIT_PHASE_MINUTES := 0.2
const ACTIVITY := {"produced": 0, "wages": 0}
const CLOSING := {"local": 0, "exported": 0, "revenue": 0, "wages": 0, "rent": 0, "environmental_tax": 0}

var inventory := 0
var today := ACTIVITY.duplicate()
var yesterday: Dictionary = {}


func kind() -> Kind:
	return Kind.INDUSTRIAL


func shift_exit_delay_minutes() -> float:
	# Cada acceso conserva su fase al guardar y volver a cargar la ciudad.
	return posmod(hash(Vector2i(position)), EXIT_PHASE_COUNT) * EXIT_PHASE_MINUTES


func module_capacity() -> int:
	return module_job_capacity()


func module_job_capacity() -> int:
	return JOB_CAPACITY


static func shift_job_capacity(total_jobs: int, shift: int) -> int:
	var jobs_per_module := MORNING_JOBS if shift == 0 else OTHER_SHIFT_JOBS
	return (total_jobs / JOB_CAPACITY) * jobs_per_module


func jobs_per_shift(shift: int) -> int:
	return shift_job_capacity(group_job_capacity(), shift)


func employment_service() -> ServiceQueue:
	return service


func _update_occupancy(used: int) -> void:
	var was_active := group_occupancy() > 0
	super._update_occupancy(used)
	if was_active != (used > 0):
		roof_activity_changed.emit()


func complete_shift(wage: int, worked := true) -> void:
	balance -= wage
	today.wages += wage
	if worked:
		inventory += PRODUCTS_PER_SHIFT
		today.produced += PRODUCTS_PER_SHIFT


func daily_rent(rate: int) -> int:
	return rate * (group_job_capacity() / JOB_CAPACITY)


func settle_day(rent: int, local_units: int, price := PRODUCT_PRICE, environmental_tax := 0) -> void:
	var revenue := inventory * price
	yesterday = {
		"local": local_units, "exported": inventory - local_units, "revenue": revenue,
		"wages": today.wages, "rent": rent, "environmental_tax": environmental_tax,
	}
	balance += revenue - rent - environmental_tax
	inventory = 0
	today = ACTIVITY.duplicate()


func absorb_business(other: Node) -> void:
	_absorb_business_account(other)
	inventory += other.inventory
	_merge_business_stats(today, other.today)
	if not other.yesterday.is_empty():
		if yesterday.is_empty():
			yesterday = CLOSING.duplicate()
		_merge_business_stats(yesterday, other.yesterday)
	other.today = ACTIVITY.duplicate()
	other.yesterday = {}
	other.inventory = 0


func save_state(indices: Dictionary, resident_keys: Dictionary, family_ids: Dictionary, route_ids: Dictionary) -> Dictionary:
	var state := super.save_state(indices, resident_keys, family_ids, route_ids)
	if _entrance == self:
		state["business"] = {
			"owner": _saved_business_owner(), "balance": _unowned_balance, "inventory": inventory,
			"today": today.duplicate(), "yesterday": yesterday.duplicate(),
		}
	return state


func restore_business(state: Dictionary) -> void:
	_unowned_balance = int(state.balance)
	inventory = int(state.get("inventory", 0))
	today = _read_business_stats(ACTIVITY, state.get("today", {}))
	var closing: Dictionary = state.get("yesterday", {})
	yesterday = {} if closing.is_empty() else _read_business_stats(CLOSING, closing)
