extends Polygon2D

signal inhabitant_spawned(inhabitant: Inhabitant)

const Inhabitant := preload("res://inhabitants/inhabitant.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const ServiceQueue := preload("res://buildings/service_queue.gd")
const Currency := preload("res://world/economy/currency.gd")
const CONSTRUCTION_COST := 50 * Currency.UNIT
const HIGH_DENSITY_CONSTRUCTION_COST := 250 * Currency.UNIT
const MEDIUM_DENSITY_MIN_POPULATION := 200
const HIGH_DENSITY_MIN_POPULATION := 500
const ZONING_MIN_POPULATION := 200
const MODULE_SIZE := 48.0
const PRISON_MODULE_SIZE := 3.0 * MODULE_SIZE
const SECURITY_MODULE_SIZE := 12.0

# Los valores coinciden con los identificadores de las partidas guardadas.
enum Kind { RESIDENTIAL = 0, INDUSTRIAL = 1, COMMERCIAL = 2, CENTRAL_BANK = 3,
	POLICE_STATION = 4, PRISON = 5, SECURITY_CAMERA = 6, SECURITY_FENCE = 7, SECURITY_LIGHT = 8, CEMETERY = 9,
	LOW_DENSITY_RESIDENTIAL = 10, GOVERNMENT_HOUSE = 11, HIGH_DENSITY_RESIDENTIAL = 12, INFORMAL_HOME = 13,
	SOCIAL_HOUSING = 14 }

const COLORS := [Color.RED, Routes.WORK_COLOR, Routes.FOOD_COLOR, Color("#b99b62"),
	Color("#6495bf"), Color("#7d768b"), Color("#8ab2ab"), Color("#9ca5af"), Color("#b3a873"), Color("#739c88"),
	Color("#c86f64"), Color("#C85A17"), Color("#7A2E0E"), Color("#8C7354"), Color("#6F8F4E")]
const ZONING_COLORS := {
	Kind.LOW_DENSITY_RESIDENTIAL: Color("#6F8F4E"),
	Kind.RESIDENTIAL: Color("#A3BD65"),
	Kind.HIGH_DENSITY_RESIDENTIAL: Color("#3C805C"),
	Kind.COMMERCIAL: Color("#6495BF"),
	Kind.INDUSTRIAL: Color("#E5A93C"),
}
const HOUSING_MIN_POPULATION := {
	Kind.RESIDENTIAL: MEDIUM_DENSITY_MIN_POPULATION,
	Kind.HIGH_DENSITY_RESIDENTIAL: HIGH_DENSITY_MIN_POPULATION,
}
const SECURITY_CONSTRUCTION_COSTS := [150, 200, 30, 10, 15]
const SecurityUpgrades := preload("res://crime/security_upgrades.gd")

var entrance_turns := 0
var variant := 0
var construction_day := 1
var health := 100:
	set(value):
		health = clampi(value, 0, 100)
var routes: Routes
var service: ServiceQueue
var security_upgrades := SecurityUpgrades.new()
var _entrance: Polygon2D
var _group_capacity := 0
var _group_job_capacity := 0
var _group_occupancy := 0
var business_owner: Inhabitant
var private_property := false
var property_owner: Inhabitant
var estate_balance := 0
var _unowned_balance := 0
var balance: int:
	get:
		return business_owner.family.balance if is_instance_valid(business_owner) else _unowned_balance
	set(amount):
		if is_instance_valid(business_owner):
			business_owner.family.balance = amount
		else:
			_unowned_balance = amount


func credit_property_owner(amount: int) -> void:
	if is_instance_valid(property_owner):
		property_owner.money += amount
	else:
		estate_balance += amount


func assign_business_owner(resident: Inhabitant) -> void:
	business_owner = resident
	if resident != null:
		resident.family.balance += _unowned_balance
	_unowned_balance = 0


func _absorb_business_account(other: Node) -> void:
	if business_owner == null and other.business_owner != null:
		assign_business_owner(other.business_owner)
	balance += other._unowned_balance
	other.assign_business_owner(null)


func _saved_business_owner() -> String:
	return business_owner.save_id if is_instance_valid(business_owner) else ""

func kind() -> Kind:
	return Kind.RESIDENTIAL


static func construction_cost(building_kind: Kind) -> int:
	if building_kind == Kind.GOVERNMENT_HOUSE:
		return 0
	if building_kind == Kind.LOW_DENSITY_RESIDENTIAL:
		return 20 * Currency.UNIT
	if building_kind == Kind.HIGH_DENSITY_RESIDENTIAL:
		return HIGH_DENSITY_CONSTRUCTION_COST
	if building_kind == Kind.SOCIAL_HOUSING:
		return 200 * Currency.UNIT
	if building_kind == Kind.CEMETERY:
		return 50 * Currency.UNIT
	if building_kind >= Kind.POLICE_STATION and building_kind <= Kind.SECURITY_LIGHT:
		return SECURITY_CONSTRUCTION_COSTS[building_kind - Kind.POLICE_STATION] * Currency.UNIT
	return 2000 * Currency.UNIT if building_kind == Kind.CENTRAL_BANK else CONSTRUCTION_COST


func can_player_demolish() -> bool:
	return kind() not in [Kind.GOVERNMENT_HOUSE, Kind.INFORMAL_HOME]


static func is_business(building_kind: Kind) -> bool:
	return building_kind == Kind.INDUSTRIAL or building_kind == Kind.COMMERCIAL


static func is_residential(building_kind: Kind) -> bool:
	return building_kind in [Kind.RESIDENTIAL, Kind.LOW_DENSITY_RESIDENTIAL, Kind.HIGH_DENSITY_RESIDENTIAL, Kind.INFORMAL_HOME, Kind.SOCIAL_HOUSING]


static func is_independent_module(building_kind: Kind) -> bool:
	return is_residential(building_kind) or building_kind == Kind.INDUSTRIAL


static func is_security_module(building_kind: Kind) -> bool:
	return building_kind in [Kind.SECURITY_CAMERA, Kind.SECURITY_FENCE, Kind.SECURITY_LIGHT]


static func module_size(building_kind: Kind) -> float:
	if building_kind == Kind.PRISON:
		return PRISON_MODULE_SIZE
	return SECURITY_MODULE_SIZE if is_security_module(building_kind) else MODULE_SIZE


static func module_footprint(center: Vector2, building_kind: Kind) -> Rect2:
	var size := Vector2.ONE * module_size(building_kind)
	return Rect2(center - size * 0.5, size)


func _enable_service(capacity: int) -> void:
	service = ServiceQueue.new(capacity, shift_job_capacities())
	service.occupancy_changed.connect(_update_occupancy)
	_update_occupancy(0)


func module_capacity() -> int:
	return 0


func module_job_capacity() -> int:
	return 0


func employment_service() -> ServiceQueue:
	return null


const COMMERCIAL_SHIFTS: Array[int] = [480, 960]
const CONTINUOUS_SHIFTS: Array[int] = [360, 840, 1320]


static func employment_schedule(building_kind: Kind) -> Array[int]:
	match building_kind:
		Kind.COMMERCIAL:
			return COMMERCIAL_SHIFTS
		Kind.INDUSTRIAL, Kind.POLICE_STATION, Kind.CEMETERY:
			return CONTINUOUS_SHIFTS
		Kind.GOVERNMENT_HOUSE, Kind.PRISON:
			return [480]
	return []


func employment_shift_count() -> int:
	return maxi(1, employment_schedule(kind()).size())


func has_scheduled_work() -> bool:
	return not employment_schedule(kind()).is_empty()


func work_shift_start(shift: int) -> int:
	return employment_schedule(kind())[shift]


func shift_exit_delay_minutes() -> float:
	return 0.0


func jobs_per_shift(_shift: int) -> int:
	return group_job_capacity() / employment_shift_count()


func shift_job_capacities() -> PackedInt32Array:
	var capacities := PackedInt32Array()
	for shift in employment_shift_count():
		capacities.append(jobs_per_shift(shift))
	return capacities


func resident_count() -> int:
	return 0


static func shares_edge(first: Rect2, second: Rect2) -> bool:
	var overlap := first.end.min(second.end) - first.position.max(second.position)
	var vertical_edge := (is_equal_approx(first.end.x, second.position.x)
		or is_equal_approx(second.end.x, first.position.x))
	var horizontal_edge := (is_equal_approx(first.end.y, second.position.y)
		or is_equal_approx(second.end.y, first.position.y))
	return (vertical_edge and overlap.y > 0.0) or (horizontal_edge and overlap.x > 0.0)


func group_capacity() -> int:
	return _group_capacity


func group_occupancy() -> int:
	return _group_occupancy


func set_entrance_turns(turns: int) -> void:
	entrance_turns = turns
	$Entrance.rotation = turns * PI / 2.0
	if kind() == Kind.PRISON:
		var ratio := PRISON_MODULE_SIZE / MODULE_SIZE
		$Entrance.scale = Vector2.ONE / ratio
		$Entrance.position = Vector2.RIGHT.rotated($Entrance.rotation) * (PRISON_MODULE_SIZE - MODULE_SIZE) / (2.0 * ratio)


func set_entrance(entrance: Polygon2D) -> void:
	_entrance = entrance
	for resident in get_children():
		if resident is Inhabitant:
			resident.home_building = entrance


func group_job_capacity() -> int:
	return _group_job_capacity


func set_group_capacity(capacity: int, residents: int, jobs: int) -> void:
	_group_capacity = capacity
	_group_job_capacity = jobs
	var direction := Vector2.ZERO
	if capacity > 0:
		direction = $Entrance.transform.x.normalized()
	set_instance_shader_parameter(&"entrance_direction", direction)
	if capacity == 0:
		_group_occupancy = 0
		if service != null:
			service.occupancy_changed.disconnect(_update_occupancy)
		service = null
	elif is_residential(kind()):
		_update_occupancy(residents)
	elif service == null:
		_enable_service(capacity)
	else:
		service.set_capacity(capacity, shift_job_capacities())


func _update_occupancy(used: int) -> void:
	_group_occupancy = used


func save_state(indices: Dictionary, resident_keys: Dictionary, family_ids: Dictionary, route_ids: Dictionary) -> Dictionary:
	var residents: Array = []
	for child in get_children():
		if child is Inhabitant and not child.is_queued_for_deletion():
			var state: Dictionary = child.save_progress(indices, route_ids)
			if child.family != null and not family_ids.has(child.family):
				family_ids[child.family] = family_ids.size()
			state["family"] = family_ids.get(child.family, -1)
			state["family_id"] = child.family.save_id if child.family != null else ""
			resident_keys[child.get_instance_id()] = child.save_id
			residents.append(state)
	var state := {
		"position": [position.x, position.y], "kind": kind(),
		"entrance": indices[_entrance], "entrance_turns": entrance_turns, "variant": variant,
		"residents": residents,
		"construction_day": construction_day,
		"health": health,
		"private_property": private_property,
		"property_owner": property_owner.save_id if is_instance_valid(property_owner) else "",
		"estate_balance": estate_balance,
	}
	var upgrades := security_upgrades.save_state()
	if not upgrades.is_empty():
		state["security_upgrades"] = upgrades
	return state


func _merge_business_stats(target: Dictionary, source: Dictionary) -> void:
	for key in target:
		target[key] += source[key]


func _read_business_stats(defaults: Dictionary, saved: Dictionary) -> Dictionary:
	var result := defaults.duplicate()
	for key in defaults:
		result[key] = int(saved.get(key, defaults[key]))
	return result


func restore_resident(_state: Dictionary, _day: int, _working_age: int, _retirement_age := -1,
		_work_bans := 0) -> Inhabitant:
	return null
