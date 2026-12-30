extends RefCounted

const Building := preload("res://buildings/building.gd")
const Residential := preload("res://buildings/residential.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const KIND := Building.Kind.INFORMAL_HOME
const DEBT_LIMIT := -30 * Building.Currency.UNIT
const SOCIAL_HOUSING_EXIT_BALANCE := 30 * Building.Currency.UNIT
const DAYS_IN_DEBT := 3
const DIRECTIONS := [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]
const NEIGHBORS := [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP,
	Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]


var _has_blocked_moves := false


func close_day(city) -> void:
	_has_blocked_moves = false
	var vacancies := _vacancies(city)
	var changed := false
	var families: Dictionary = city._family_members()
	for family: Building.Inhabitant.Family in families:
		var members: Array = families[family]
		var home := members[0].home_building as Residential
		if home == null:
			continue
		if home.kind() == Building.Kind.SOCIAL_HOUSING:
			if family.balance > SOCIAL_HOUSING_EXIT_BALANCE:
				changed = _try_return(city, family, members, home) or changed
			continue
		if home.kind() == KIND:
			family.settlement_debt_days = 0
			if _try_return(city, family, members, home):
				if city._building_entrances.has(home):
					vacancies[home] = int(vacancies.get(home, 0)) + 1
				else:
					vacancies.erase(home)
				changed = true
			continue
		var rent := _family_rent(city, members, home)
		if family.balance >= DEBT_LIMIT or rent == 0:
			family.settlement_debt_days = 0
			continue
		family.settlement_debt_days = mini(family.settlement_debt_days + 1, DAYS_IN_DEBT)
		if family.settlement_debt_days == DAYS_IN_DEBT:
			changed = _try_move(city, family, members, home, rent, vacancies) or changed
	if changed:
		city._refresh_street_crossings()
		city._ui.refresh_building_residents()


func retry_blocked_moves(city) -> void:
	if not _has_blocked_moves:
		return
	_has_blocked_moves = false
	var vacancies := _vacancies(city)
	var changed := false
	var families: Dictionary = city._family_members()
	for family: Building.Inhabitant.Family in families:
		if family.settlement_debt_days < DAYS_IN_DEBT or family.balance >= DEBT_LIMIT:
			continue
		var members: Array = families[family]
		var home := members[0].home_building as Residential
		if home == null or home.kind() == KIND:
			continue
		var rent := _family_rent(city, members, home)
		if rent > 0:
			changed = _try_move(city, family, members, home, rent, vacancies) or changed
	if changed:
		city._refresh_street_crossings()
		city._ui.refresh_building_residents()


func _remove_empty_plot(city, plot: Building) -> void:
	if not is_instance_valid(plot) or not city._building_entrances.has(plot) or plot.resident_count() > 0:
		return
	city._demolish_module(plot)
	city._refresh_street_crossings()


func _vacancies(city) -> Dictionary:
	var vacancies := {}
	for building: Building in city._building_entrances:
		if building.kind() == KIND:
			var slots: int = building.group_capacity() - city._family_count(building)
			if slots > 0:
				vacancies[building] = slots
	return vacancies


func _try_move(city, family: Building.Inhabitant.Family, members: Array, home: Residential,
		rent: int, vacancies: Dictionary) -> bool:
	if not _can_move(members, home):
		_has_blocked_moves = true
		return false
	city._flush_walking_batches(city._walking_tick)
	if _try_move_to_social_housing(city, family, members, home, city._housing_vacancies()):
		return true
	var origin := Routes.access_point(home)
	var nearest: Residential
	var distance := INF
	for plot: Residential in vacancies:
		var candidate_distance := origin.distance_squared_to(Routes.access_point(plot))
		if vacancies[plot] > 0 and candidate_distance < distance \
				and candidate_distance <= pow(16.0 * Building.MODULE_SIZE, 2) \
				and not city._routes.find_path(origin, Routes.access_point(plot)).is_empty():
			nearest = plot
			distance = candidate_distance
	if nearest == null:
		nearest = _create_plot(city, home)
		if nearest == null:
			return false
		vacancies[nearest] = nearest.group_capacity()
	_move_into_settlement(city, family, members, nearest, rent)
	vacancies[nearest] -= 1
	return true


func _move_into_settlement(city, family: Building.Inhabitant.Family, members: Array,
		plot: Residential, rent: int) -> void:
	family.settlement_previous_rent = rent
	family.settlement_debt_days = 0
	_move_family(city, members, plot)
	city._refresh_building_details()


func can_pay_housing_rent(city, family: Building.Inhabitant.Family, members: Array,
		home: Building = null) -> bool:
	var rent := _family_rent(city, members, home)
	return rent == 0 or family.balance >= rent * DAYS_IN_DEBT


func _family_rent(city, members: Array, home: Building) -> int:
	var rent := 0
	for resident: Building.Inhabitant in members:
		if not resident.is_leaving_city() and not resident.is_in_prison():
			rent += city._economy.formal_housing_rent_for(resident) if home == null \
				else city._economy.housing_rent_for(resident, home)
	return rent


func _can_move(members: Array, home: Building) -> bool:
	for resident: Building.Inhabitant in members:
		if resident.home_building != home or not resident.can_change_family_home():
			return false
	return true


func _try_return(city, family: Building.Inhabitant.Family, members: Array, home: Building) -> bool:
	if not _can_move(members, home):
		return false
	var vacancies: Dictionary = city._housing_vacancies()
	if home.kind() == KIND and _try_move_to_social_housing(city, family, members, home, vacancies):
		return true
	for destination: Residential in vacancies:
		if destination.kind() == Building.Kind.SOCIAL_HOUSING \
				or not can_pay_housing_rent(city, family, members, destination):
			continue
		if _try_move_to_vacancy(city, family, members, home, destination):
			return true
	return false


func _try_move_to_social_housing(city, family: Building.Inhabitant.Family, members: Array,
		home: Building, vacancies: Dictionary) -> bool:
	for destination: Residential in vacancies:
		if destination.kind() == Building.Kind.SOCIAL_HOUSING \
				and _try_move_to_vacancy(city, family, members, home, destination):
			return true
	return false


func _try_move_to_vacancy(city, family: Building.Inhabitant.Family, members: Array,
		home: Building, destination: Residential) -> bool:
	if city._routes.find_path(Routes.access_point(home), Routes.access_point(destination)).is_empty():
		return false
	family.settlement_debt_days = 0
	family.settlement_previous_rent = 0
	_move_family(city, members, destination)
	if home.kind() == KIND and home.resident_count() == 0:
		_remove_empty_plot(city, home)
	return true


func _move_family(city, members: Array, destination: Residential) -> void:
	for resident: Building.Inhabitant in members:
		destination.move_resident_here(resident)
	city._invalidate_housing_caches()


func _create_plot(city, home: Residential) -> Residential:
	var tiles: Array = city._building_entrances.keys()
	var origin := home.position.snapped(Vector2.ONE * Building.MODULE_SIZE)
	var candidates: Array[Vector2] = []
	var seen := {}
	for tile: Building in tiles:
		if tile.kind() != KIND or tile.position.distance_to(origin) > 16.0 * Building.MODULE_SIZE:
			continue
		for direction: Vector2 in NEIGHBORS:
			_add_candidate(candidates, seen, tile.position + direction * Building.MODULE_SIZE)
	var nearby: Array = tiles.filter(func(tile: Building) -> bool:
		return tile.kind() != KIND and tile.position.distance_to(origin) <= 16.0 * Building.MODULE_SIZE)
	for ring in range(4, 17):
		for direction: Vector2 in NEIGHBORS:
			var candidate := origin + direction * ring * Building.MODULE_SIZE
			# Busca suelo abierto junto al tejido urbano, evitando solares interiores.
			var nearest := INF
			for tile: Building in nearby:
				nearest = minf(nearest, candidate.distance_squared_to(tile.position))
			if nearest >= pow(2.0 * Building.MODULE_SIZE, 2) and nearest <= pow(6.0 * Building.MODULE_SIZE, 2):
				_add_candidate(candidates, seen, candidate)
	for candidate in candidates:
		var location: Vector2 = city._buildings.to_global(candidate)
		var facing := (home.global_position - location).angle()
		var first_turn := roundi(facing / (PI / 2.0))
		for offset in [0, -1, 1, 2]:
			var turns := posmod(first_turn + offset, 4)
			if not city._construction.can_place_informal_home(candidate, turns):
				continue
			var access: Vector2 = location + DIRECTIONS[turns] * Routes.ACCESS_OFFSET.x
			if city._routes.find_path(Routes.access_point(home), access).is_empty():
				continue
			var plot: Residential = city._instantiate_building(KIND, candidate, turns)
			city._register_building(plot)
			return plot
	return null


func _add_candidate(candidates: Array[Vector2], seen: Dictionary, position: Vector2) -> void:
	if not seen.has(position):
		seen[position] = true
		candidates.append(position)

