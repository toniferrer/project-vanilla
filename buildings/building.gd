extends Polygon2D

signal inhabitant_spawned(inhabitant: Inhabitant)

const Inhabitant := preload("res://inhabitants/inhabitant.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const ServiceQueue := preload("res://buildings/service_queue.gd")
const Currency := preload("res://world/economy/currency.gd")
const CONSTRUCTION_COST := 10 * Currency.UNIT

# Los valores coinciden con los identificadores de las partidas guardadas.
enum Kind { RESIDENTIAL = 0, INDUSTRIAL = 1, COMMERCIAL = 2, CENTRAL_BANK = 3,
	POLICE_STATION = 4, PRISON = 5, SECURITY_CAMERA = 6, SECURITY_FENCE = 7, SECURITY_LIGHT = 8 }

const COLORS := [Color.RED, Routes.WORK_COLOR, Routes.FOOD_COLOR, Color("#b99b62"),
	Color("#6495bf"), Color("#7d768b"), Color("#8ab2ab"), Color("#9ca5af"), Color("#b3a873")]
const SECURITY_CONSTRUCTION_COSTS := [150, 200, 30, 10, 15]
const SecurityUpgrades := preload("res://crime/security_upgrades.gd")
const OPENING_RANGES := {
	Kind.INDUSTRIAL: Vector2i(420, 540),
	Kind.COMMERCIAL: Vector2i(540, 660),
	Kind.POLICE_STATION: Vector2i(420, 540),
}

var entrance_turns := 0
var opening_minute := 0
var routes: Routes
var service: ServiceQueue
var security_upgrades := SecurityUpgrades.new()
var _entrance: Polygon2D
var _group_capacity := 0
var _group_job_capacity := 0
var _group_occupancy := 0

func kind() -> Kind:
	return Kind.RESIDENTIAL


static func construction_cost(building_kind: Kind) -> int:
	if building_kind >= Kind.POLICE_STATION:
		return SECURITY_CONSTRUCTION_COSTS[building_kind - Kind.POLICE_STATION] * Currency.UNIT
	return 200 * Currency.UNIT if building_kind == Kind.CENTRAL_BANK else CONSTRUCTION_COST


static func is_business(building_kind: Kind) -> bool:
	return building_kind == Kind.INDUSTRIAL or building_kind == Kind.COMMERCIAL


func _enable_service(capacity: int) -> void:
	service = ServiceQueue.new(capacity)
	service.occupancy_changed.connect(_update_occupancy)
	_update_occupancy(0)


func module_capacity() -> int:
	return 0


func module_job_capacity() -> int:
	return 0


func employment_service() -> ServiceQueue:
	return null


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
	elif kind() == Kind.RESIDENTIAL:
		_update_occupancy(residents)
	elif service == null:
		_enable_service(capacity)
	else:
		service.set_capacity(capacity)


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
			resident_keys[child.get_instance_id()] = "%d/%d" % [indices[self], state.slot]
			residents.append(state)
	var state := {
		"position": [position.x, position.y], "kind": kind(),
		"entrance": indices[_entrance], "entrance_turns": entrance_turns, "residents": residents,
	}
	if _entrance == self and OPENING_RANGES.has(kind()):
		state["opening_minute"] = opening_minute
	var upgrades := security_upgrades.save_state()
	if not upgrades.is_empty():
		state["security_upgrades"] = upgrades
	return state


func restore_opening_minute(state: Dictionary) -> void:
	if not OPENING_RANGES.has(kind()):
		return
	if state.has("opening_minute"):
		opening_minute = int(state.opening_minute)
	else:
		var hours: Vector2i = OPENING_RANGES[kind()]
		opening_minute = randi_range(hours.x, hours.y)


func _merge_business_stats(target: Dictionary, source: Dictionary) -> void:
	for key in target:
		target[key] += source[key]


func _read_business_stats(defaults: Dictionary, saved: Dictionary) -> Dictionary:
	var result := defaults.duplicate()
	for key in defaults:
		result[key] = int(saved.get(key, defaults[key]))
	return result


func restore_resident(_state: Dictionary, _day: int, _working_age: int, _retirement_age := -1) -> Inhabitant:
	return null
