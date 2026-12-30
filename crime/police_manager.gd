extends RefCounted

const Building := preload("res://buildings/building.gd")
const PoliceStation := preload("res://buildings/police_station.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const Resident := Building.Inhabitant
const COVERAGE_RADIUS := PoliceStation.COVERAGE_RADIUS * 48.0
const WITNESS_RADIUS := 3.0 * 48.0
const PATROL_OFFSETS := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]

class PatrolCircuit:
	var revision := -1
	var segments: Array[PackedVector2Array] = []


var _staffed_stations: Dictionary[Building, Array] = {}
var _station_modules: Dictionary[Building, bool] = {}
var _on_duty: Dictionary[Resident, bool] = {}
var _patrol_points: Dictionary[Resident, int] = {}
var _custom_patrols: Dictionary[Resident, bool] = {}
var _circuits: Dictionary[PoliceStation, PatrolCircuit] = {}
var routes := Routes.new(Resident.RADIUS, 0.1, 192.0)


func add_module(building: Building, footprint: Rect2) -> void:
	if building.kind() == Building.Kind.POLICE_STATION:
		_station_modules[building] = true
	if building.kind() != Building.Kind.SECURITY_FENCE:
		routes.add_building(building, footprint, false)


func remove_module(building: Building) -> void:
	_station_modules.erase(building)
	_staffed_stations.erase(building)
	if building is PoliceStation:
		_circuits.erase(building)
	if building.kind() != Building.Kind.SECURITY_FENCE:
		routes.remove_building(building)


func remove_resident(resident: Resident) -> void:
	_patrol_points.erase(resident)
	_custom_patrols.erase(resident)
	if _on_duty.erase(resident):
		for patrol: Array in _staffed_stations.values():
			patrol.erase(resident)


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
			if is_instance_valid(resident) and not resident.is_queued_for_deletion() \
					and resident.duty_workplace() == station:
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
			_custom_patrols.erase(officer)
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


func dispatch(officer: Resident, destination: Vector2, keep_shift := true) -> bool:
	if not travel(officer, destination, keep_shift):
		return false
	_patrol_points.erase(officer)
	_custom_patrols.erase(officer)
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


func patrol_segment(origin: Vector2, destination: Vector2) -> PackedVector2Array:
	if not routes.bounds.has_point(origin) or not routes.bounds.has_point(destination) \
			or not routes.is_walkable(origin) or not routes.is_walkable(destination):
		return PackedVector2Array()
	return routes.find_path(origin, destination)


func patrol_circuit(station: PoliceStation) -> Array[PackedVector2Array]:
	if station.patrol_points.is_empty():
		return []
	var circuit: PatrolCircuit = _circuits.get(station)
	if circuit == null or circuit.revision != routes.revision:
		circuit = PatrolCircuit.new()
		circuit.revision = routes.revision
		for index in station.patrol_points.size():
			var next := (index + 1) % station.patrol_points.size()
			circuit.segments.append(patrol_segment(station.patrol_points[index], station.patrol_points[next]))
		_circuits[station] = circuit
	return circuit.segments


func set_patrol_circuit(station: PoliceStation, points: PackedVector2Array) -> void:
	station.patrol_points = points.duplicate()
	_circuits.erase(station)
	for officer: Resident in _staffed_stations.get(station, []):
		if _patrol_points.erase(officer):
			officer.end_security_trip()
		_custom_patrols.erase(officer)


func continue_patrols(busy: Dictionary) -> void:
	for building: Building in _staffed_stations:
		var station := building as PoliceStation
		var segments := patrol_circuit(station)
		var custom := not segments.is_empty()
		for segment in segments:
			if segment.is_empty():
				custom = false
				break
		var officers: Array = _staffed_stations[building]
		for slot in officers.size():
			var officer: Resident = officers[slot]
			if busy.has(officer) or not officer.is_available_for_security_trip():
				continue
			if _patrol_points.has(officer) and _custom_patrols.has(officer) != custom:
				officer.end_security_trip()
				_patrol_points.erase(officer)
				_custom_patrols.erase(officer)
			if officer.security_destination().is_finite() and not officer.security_trip_arrived() \
					and not officer.security_trip_blocked():
				continue
			if custom:
				_continue_circuit(station, officer, slot, officers.size())
				continue
			var index := int(_patrol_points.get(officer, officer.get_instance_id() % PATROL_OFFSETS.size()))
			for attempt in PATROL_OFFSETS.size():
				var destination: Vector2 = station.global_position + PATROL_OFFSETS[index] * 96.0
				index = (index + 1) % PATROL_OFFSETS.size()
				if travel(officer, destination):
					break
			_patrol_points[officer] = index


func _continue_circuit(station: PoliceStation, officer: Resident, slot: int, count: int) -> void:
	var points := station.patrol_points
	if _custom_patrols.has(officer) and officer.security_trip_arrived():
		var next := (int(_patrol_points[officer]) + 1) % points.size()
		if travel(officer, points[next]):
			_patrol_points[officer] = next
			return
	var origin := officer.security_trip_origin()
	var candidates := range(points.size())
	if officer.visible:
		candidates.sort_custom(func(a: int, b: int) -> bool:
			return origin.distance_squared_to(points[a]) < origin.distance_squared_to(points[b]))
	else:
		var first := floori(float(slot) * points.size() / count)
		candidates = range(first, points.size()) + range(first)
	for index: int in candidates:
		if travel(officer, points[index]):
			_patrol_points[officer] = index
			_custom_patrols[officer] = true
			return


func travel(officer: Resident, destination: Vector2, keep_shift := true) -> bool:
	var origin := officer.security_trip_origin()
	var path := routes.find_path(origin, destination)
	if path.is_empty() and not origin.is_equal_approx(destination):
		return false
	officer.start_security_trip(destination, path, keep_shift, routes)
	return true
