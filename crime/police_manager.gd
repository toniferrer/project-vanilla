extends RefCounted

const Building := preload("res://buildings/building.gd")
const PoliceStation := preload("res://buildings/police_station.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const Resident := Building.Inhabitant
const COVERAGE_RADIUS := PoliceStation.COVERAGE_RADIUS * 48.0
const WITNESS_RADIUS := 3.0 * 48.0
const PATROL_OFFSETS := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]

var _staffed_stations: Dictionary[Building, Array] = {}
var _station_modules: Dictionary[Building, bool] = {}
var _on_duty: Dictionary[Resident, bool] = {}
var _patrol_points: Dictionary[Resident, int] = {}
var routes := Routes.new(Resident.RADIUS, 0.1, 192.0)


func add_module(building: Building, footprint: Rect2) -> void:
	if building.kind() == Building.Kind.POLICE_STATION:
		_station_modules[building] = true
	if building.kind() != Building.Kind.SECURITY_FENCE:
		routes.add_building(building, footprint, false)


func remove_module(building: Building) -> void:
	_station_modules.erase(building)
	_staffed_stations.erase(building)
	if building.kind() != Building.Kind.SECURITY_FENCE:
		routes.remove_building(building)


func update_staffing(entrances: Dictionary, patrols_per_module: int) -> bool:
	var staffed: Dictionary[Building, Array] = {}
	_on_duty.clear()
	for station: Building in _station_modules:
		if not entrances.has(station) or station.service == null:
			continue
		var limit: int = entrances[station].size() * patrols_per_module
		var patrol := []
		for id in station.service.serving_ids():
			var resident := instance_from_id(id) as Resident
			if is_instance_valid(resident) and resident.duty_workplace() == station:
				_on_duty[resident] = true
				if patrol.size() < limit:
					patrol.append(resident)
		if not patrol.is_empty():
			staffed[station] = patrol
	var coverage_changed := _staffed_stations.keys() != staffed.keys()
	_staffed_stations = staffed
	for officer: Resident in _patrol_points.keys():
		if not on_patrol(officer):
			_patrol_points.erase(officer)
			if is_instance_valid(officer):
				officer.end_security_trip()
	return coverage_changed


func covers(position: Vector2) -> bool:
	for station: Building in _staffed_stations:
		if is_instance_valid(station) and station.global_position.distance_squared_to(position) <= COVERAGE_RADIUS ** 2:
			return true
	return false


func has_coverage(station: Building) -> bool:
	return _staffed_stations.has(station)


func on_patrol(officer: Resident) -> bool:
	return is_instance_valid(officer) and officer in _staffed_stations.get(officer.duty_workplace(), [])


func is_patrolling(officer: Resident) -> bool:
	return _patrol_points.has(officer) and on_patrol(officer) \
		and officer.security_destination().is_finite() and not officer.security_trip_blocked()


func can_respond(officer: Resident) -> bool:
	return is_instance_valid(officer) and _on_duty.has(officer) and officer.duty_workplace() != null


func available_officers(target: Resident, busy: Dictionary) -> Array[Resident]:
	var officers: Array[Resident] = []
	for officer: Resident in _on_duty:
		if officer != target and not busy.has(officer) and can_respond(officer) \
				and officer.is_available_for_security_trip():
			officers.append(officer)
	return officers


func dispatch(officer: Resident, destination: Vector2) -> bool:
	if not travel(officer, destination):
		return false
	_patrol_points.erase(officer)
	return true


func responders(position: Vector2, excluded: Dictionary, alarm: bool, global_alarm: bool) -> Array:
	if global_alarm:
		return _on_duty.keys()
	var witnesses := []
	var nearest: Resident
	var nearest_distance := COVERAGE_RADIUS ** 2
	for officer: Resident in _on_duty:
		if excluded.has(officer):
			continue
		var distance := officer.global_position.distance_squared_to(position)
		if officer.visible and distance <= WITNESS_RADIUS ** 2:
			witnesses.append(officer)
		elif alarm and distance <= nearest_distance:
			nearest = officer
			nearest_distance = distance
	if witnesses.is_empty() and nearest != null:
		witnesses.append(nearest)
	return witnesses


func continue_patrols(busy: Dictionary) -> void:
	for station: Building in _staffed_stations:
		for officer: Resident in _staffed_stations[station]:
			if busy.has(officer) or not officer.is_available_for_security_trip():
				continue
			if officer.security_destination().is_finite() and not officer.security_trip_arrived() and not officer.security_trip_blocked():
				continue
			var index := int(_patrol_points.get(officer, officer.get_instance_id() % PATROL_OFFSETS.size()))
			for attempt in PATROL_OFFSETS.size():
				var destination: Vector2 = station.global_position + PATROL_OFFSETS[index] * 96.0
				index = (index + 1) % PATROL_OFFSETS.size()
				if travel(officer, destination):
					break
			_patrol_points[officer] = index


func travel(officer: Resident, destination: Vector2) -> bool:
	var origin := officer.security_trip_origin()
	var path := routes.find_path(origin, destination)
	if path.is_empty() and not origin.is_equal_approx(destination):
		return false
	officer.start_security_trip(destination, path, true, routes)
	return true
