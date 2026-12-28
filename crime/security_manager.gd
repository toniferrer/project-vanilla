extends RefCounted

const Building := preload("res://buildings/building.gd")
const Camera := preload("res://buildings/security_camera.gd")
const Fence := preload("res://buildings/security_fence.gd")
const Light := preload("res://buildings/security_light.gd")
const Currency := preload("res://world/economy/currency.gd")
const CELL_SIZE := 48.0
const UPGRADE_COSTS := {"reinforced_door": 50 * Currency.UNIT, "alarm_connected": 75 * Currency.UNIT,
	"safe_box": 100 * Currency.UNIT, "underground_vault": 200 * Currency.UNIT}
const UPGRADE_TITLES := {"reinforced_door": "Puerta reforzada", "alarm_connected": "Alarma conectada",
	"safe_box": "Caja fuerte", "underground_vault": "Bóveda subterránea"}
const UPGRADE_RISKS := {"reinforced_door": 0.30, "safe_box": 0.40, "alarm_connected": 0.50}

var _footprints: Dictionary[Building, Rect2] = {}
var _module_cells := {}
var _cameras: Dictionary[Building, Vector2] = {}
var _lights: Dictionary[Building, Vector2] = {}
var _security_cache: Dictionary[Building, float] = {}
var revision := 0


func register_module(module: Building, footprint: Rect2) -> void:
	_footprints[module] = footprint
	if Building.is_security_module(module.kind()):
		var cell := _cell(footprint.get_center())
		if not _module_cells.has(cell):
			_module_cells[cell] = []
		_module_cells[cell].append(module)
	if module.kind() == Building.Kind.SECURITY_CAMERA:
		_cameras[module] = footprint.get_center()
	elif module.kind() == Building.Kind.SECURITY_LIGHT:
		_lights[module] = footprint.get_center()
	invalidate()


func unregister_module(module: Building) -> void:
	if Building.is_security_module(module.kind()):
		var cell := _cell(_footprints[module].get_center())
		_module_cells[cell].erase(module)
		if _module_cells[cell].is_empty():
			_module_cells.erase(cell)
	_footprints.erase(module)
	_cameras.erase(module)
	_lights.erase(module)
	invalidate()


func invalidate() -> void:
	_security_cache.clear()
	revision += 1


func cached_building_security(entrance: Building) -> float:
	return _security_cache.get(entrance, -1.0)


func building_security(entrance: Building, modules: Dictionary, police_covered: bool) -> float:
	if _security_cache.has(entrance):
		return _security_cache[entrance]
	var base := 10.0
	match entrance.kind():
		Building.Kind.CENTRAL_BANK:
			base += 20.0
		Building.Kind.INDUSTRIAL, Building.Kind.COMMERCIAL:
			base += 5.0
	var neighbors := {}
	for module: Building in modules:
		var footprint := _footprints.get(module, Rect2()) as Rect2
		for security_module: Building in _nearby_modules(footprint.get_center(), 1):
			if security_module != module and Building.shares_edge(footprint, _footprints[security_module]):
				neighbors[security_module] = true
	for neighbor: Building in neighbors:
		match neighbor.kind():
			Building.Kind.SECURITY_CAMERA:
				base += Camera.SECURITY_BONUS
			Building.Kind.SECURITY_FENCE:
				base += Fence.SECURITY_BONUS
			Building.Kind.SECURITY_LIGHT:
				base += Light.SECURITY_BONUS
	base += entrance.security_upgrades.get_total_bonus()
	if police_covered:
		base += 25.0
	_security_cache[entrance] = clampf(base, 0.0, 300.0)
	return _security_cache[entrance]


func is_lit(position: Vector2, hour: float) -> bool:
	return (hour >= 20.0 or hour <= 6.0) and _in_module_radius(position, _lights, Light.LIGHT_RADIUS)


func is_detected(position: Vector2) -> bool:
	return _in_module_radius(position, _cameras, Camera.DETECTION_RADIUS)


static func allowed_upgrades(kind: Building.Kind) -> Array[String]:
	var allowed: Array[String] = ["reinforced_door", "alarm_connected"]
	if Building.is_business(kind) or kind == Building.Kind.CENTRAL_BANK:
		allowed.append("safe_box")
	if kind == Building.Kind.CENTRAL_BANK:
		allowed.append("underground_vault")
	if kind >= Building.Kind.SECURITY_CAMERA and kind != Building.Kind.GOVERNMENT_HOUSE:
		allowed.clear()
	return allowed


static func municipal(kind: Building.Kind) -> bool:
	return kind in [Building.Kind.CENTRAL_BANK, Building.Kind.POLICE_STATION, Building.Kind.PRISON,
		Building.Kind.GOVERNMENT_HOUSE]


func buy_municipal(building: Building, upgrade: String, economy) -> void:
	if not is_instance_valid(building) or not municipal(building.kind()) \
			or building.security_upgrades.has_upgrade(upgrade) or upgrade not in allowed_upgrades(building.kind()):
		return
	var price: int = economy.indexed_price(UPGRADE_COSTS[upgrade])
	if economy.can_afford(price):
		if building.kind() == Building.Kind.GOVERNMENT_HOUSE:
			economy.pay_governor_house(price)
		else:
			economy.change_money(-price)
		building.security_upgrades.add_upgrade(upgrade)
		invalidate()


func evaluate_private(map, residents: Array, recent_attempts: Dictionary) -> void:
	var district_size := 10.0 * CELL_SIZE
	var districts := {}
	for resident: Building.Inhabitant in residents:
		if resident.criminal_profile == null or not is_instance_valid(resident.home_building):
			continue
		var cell := Vector2i((resident.home_building.global_position / district_size).floor())
		if not districts.has(cell):
			districts[cell] = []
		districts[cell].append(resident)
	for building: Building in map._modules_by_entrance:
		var kind := building.kind()
		var residential := Building.is_residential(kind)
		if not residential and not Building.is_business(kind):
			continue
		var risk := _risk(building, map._police.covers(building.global_position), districts, district_size, recent_attempts)
		var family: Building.Inhabitant.Family
		var balance := 0
		var priorities: Array[String] = ["safe_box", "reinforced_door", "alarm_connected"]
		if residential:
			priorities.pop_front()
			for member: Building.Inhabitant in map._residents_at_home(building):
				if member.family != null and member.money > balance:
					family = member.family
					balance = member.money
		else:
			balance = building.balance
		for upgrade in priorities:
			if building.security_upgrades.has_upgrade(upgrade) or risk + 1.0e-9 < UPGRADE_RISKS[upgrade]:
				continue
			if upgrade == "safe_box" and balance <= map._economy.indexed_price(500 * Currency.UNIT):
				continue
			var cost: int = map._economy.indexed_price(UPGRADE_COSTS[upgrade])
			if balance < cost:
				continue
			if family != null:
				family.balance -= cost
			else:
				building.balance -= cost
			building.security_upgrades.add_upgrade(upgrade)
			invalidate()
			break


func _risk(building: Building, covered: bool, districts: Dictionary, radius: float, attempts: Dictionary) -> float:
	var risk := 0.3 if attempts.has(building) else 0.0
	var position := building.global_position
	for neighbor: Building in attempts:
		if is_instance_valid(neighbor) and neighbor != building \
				and neighbor.global_position.distance_squared_to(position) <= radius ** 2:
			risk += 0.2
			break
	var count := 0
	var sum := 0.0
	var center := Vector2i((position / radius).floor())
	for y in range(-1, 2):
		for x in range(-1, 2):
			for member: Building.Inhabitant in districts.get(center + Vector2i(x, y), []):
				if member.home_building.global_position.distance_squared_to(position) <= radius ** 2:
					count += 1
					sum += member.criminal_profile.criminal_index
	if count > 0 and sum / count >= 60.0:
		risk += 0.1
	return clampf(risk - (0.1 if covered else 0.0), 0.0, 1.0)


func _in_module_radius(position: Vector2, modules: Dictionary, cells: int) -> bool:
	var radius_squared := (cells * CELL_SIZE) ** 2
	if modules.size() <= (cells * 2 + 1) ** 2:
		for center: Vector2 in modules.values():
			if center.distance_squared_to(position) <= radius_squared:
				return true
		return false
	for module: Building in _nearby_modules(position, cells):
		if modules.has(module) and module.global_position.distance_squared_to(position) <= radius_squared:
			return true
	return false


func _nearby_modules(position: Vector2, radius: int) -> Array:
	if _module_cells.is_empty():
		return []
	var center := _cell(position)
	var result := []
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var cell := center + Vector2i(dx, dy)
			if _module_cells.has(cell):
				result.append_array(_module_cells[cell])
	return result


func _cell(position: Vector2) -> Vector2i:
	return Vector2i((position / CELL_SIZE).floor())
