extends RefCounted

signal prison_occupancy_changed(prison: Building, delta: int)

const Building := preload("res://buildings/building.gd")
const Resident := Building.Inhabitant
const Profile := Resident.CriminalProfile
const CityLaws := preload("res://laws/city_laws.gd")
const SecurityManager := preload("res://crime/security_manager.gd")
const Crime := preload("res://crime/crime.gd")
const Routes := preload("res://world/transport/navigation/resident_routes.gd")
const Park := preload("res://buildings/park.gd")
const PoliceStation := preload("res://buildings/police_station.gd")
const Currency := preload("res://world/economy/currency.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")
const MAX_ACTIVE_CRIMINALS := 5
const OCCASIONAL_MIN_DAYS := 15
const OCCASIONAL_MAX_DAYS := 30
const TARGET_RADIUS := 20.0 * 48.0
const HISTORY_LIMIT := 50
const COUP_TRAVEL_MINUTES := 1440
const COUP_ROUTE_RETRY_MINUTES := 30
const PERSONAL_SECURITY := 20.0
const PATROL_PROTECTION := 40.0
const CRIME_NAMES := ["Robo en vivienda", "Robo en comercio", "Robo en industria",
	"Atraco al Banco Central", "Agresión", "Asesinato", "Vandalismo"]
const WEIGHTS := [45, 25, 12, 2, 5, 1, 10]

var security := SecurityManager.new()
var average_criminal_index := 0.0
var active: Dictionary[Resident, Dictionary] = {}
var executions: Dictionary[Resident, Resident] = {}
var coup_officers: Array[Resident] = []
var coup_detainees: Array[Resident] = []
var coup_arrival_deadline := 0
var _resume_coup_routes := false
# Una sentencia pendiente de limpiar puede referirse a un habitante ya destruido.
var imprisoned: Dictionary[Variant, Dictionary] = {}
var rehabilitating: Dictionary[Resident, int] = {}
var arresting_officers: Dictionary[Resident, Array] = {}
var recent_attempts: Dictionary[Building, int] = {}
var damaged_parks: Dictionary[Park, int] = {}
var history: Array[Dictionary] = []
var counts_today := PackedInt32Array([0, 0, 0, 0, 0, 0, 0])
var successful_today := PackedInt32Array([0, 0, 0, 0, 0, 0, 0])
var scheduled: Array[Resident] = []
var _next_occasional_day := 0
var _current_day := 1
var _last_minute := -1


func save_state(buildings: Dictionary, parks: Dictionary, residents: Dictionary) -> Dictionary:
	var journeys := []
	for resident: Resident in active:
		var key := _resident_key(resident, residents)
		if key.is_empty():
			continue
		var event := active[resident]
		journeys.append({"resident": key, "type": int(event.crime.type),
			"destination": SaveGames.vector_data(resident.security_destination()),
			"building": buildings.get(event.get("building"), -1), "park": parks.get(event.get("park"), -1),
			"victim": _resident_key(event.get("victim"), residents),
			"deadline": event.get("deadline", -1), "loot": event.crime.loot_amount, "success": event.crime.success,
			"occasional": event.get("occasional", false),
			"responders": _resident_keys(event.get("responders", []), residents)})
	var sentences := []
	for resident: Resident in imprisoned:
		var key := _resident_key(resident, residents)
		var entry := imprisoned[resident]
		if not key.is_empty() and buildings.has(entry.prison):
			sentences.append({"resident": key, "prison": buildings[entry.prison], "until": entry.until,
				"last_meal": entry.last_meal})
	var rehabilitation := {}
	for resident: Resident in rehabilitating:
		var key := _resident_key(resident, residents)
		if not key.is_empty():
			rehabilitation[key] = rehabilitating[resident]
	var arrests := {}
	for resident: Resident in arresting_officers:
		var key := _resident_key(resident, residents)
		if not key.is_empty():
			arrests[key] = _resident_keys(arresting_officers[resident], residents)
	var attempts := []
	for building: Building in recent_attempts:
		if buildings.has(building):
			attempts.append({"building": buildings[building], "day": recent_attempts[building]})
	var damage := []
	for park: Park in damaged_parks:
		if parks.has(park):
			damage.append({"park": parks[park], "until": damaged_parks[park]})
	return {"history": history.duplicate(true), "today": Array(counts_today), "successful_today": Array(successful_today),
		"scheduled": _resident_keys(scheduled, residents), "journeys": journeys, "sentences": sentences,
		"executions": _resident_keys(executions.keys(), residents),
		"coup_officers": _resident_keys(coup_officers, residents),
		"coup_detainees": _resident_keys(coup_detainees, residents),
		"coup_arrival_deadline": coup_arrival_deadline,
		"rehabilitation": rehabilitation, "arrests": arrests, "attempts": attempts, "damage": damage,
		"average_index": average_criminal_index, "next_occasional_day": _next_occasional_day}


func _resident_key(resident: Variant, keys: Dictionary) -> String:
	return keys.get(resident.get_instance_id(), "") if is_instance_valid(resident) else ""


func _resident_keys(people: Array, keys: Dictionary) -> Array:
	var saved := []
	for resident: Resident in people:
		var key := _resident_key(resident, keys)
		if not key.is_empty():
			saved.append(key)
	return saved


func restore_state(state: Dictionary, buildings: Array, parks: Array, residents: Dictionary, map) -> void:
	_current_day = int(map._day)
	if state.is_empty():
		return
	history.assign(state.history)
	counts_today = PackedInt32Array(state.today)
	successful_today = PackedInt32Array(state.successful_today)
	average_criminal_index = float(state.average_index)
	_next_occasional_day = int(state.get("next_occasional_day", 0))
	for key: String in state.scheduled:
		scheduled.append(residents[key])
	for key: String in state.get("executions", []):
		executions[residents[key]] = null
	for key: String in state.coup_officers:
		coup_officers.append(residents[key])
	for key: String in state.coup_detainees:
		var detainee: Resident = residents[key]
		coup_detainees.append(detainee)
		detainee.confine_for_crime()
	coup_arrival_deadline = int(state.coup_arrival_deadline)
	_resume_coup_routes = coup_arrival_deadline > 0
	for key: String in state.arrests:
		var officers := []
		for officer_key: String in state.arrests[key]:
			officers.append(residents[officer_key])
		arresting_officers[residents[key]] = officers
	for entry: Dictionary in state.attempts:
		recent_attempts[buildings[int(entry.building)]] = int(entry.day)
	for entry: Dictionary in state.damage:
		var park: Park = parks[int(entry.park)]
		damaged_parks[park] = int(entry.until)
		park.set_vandalized(true)
	for record: Dictionary in state.sentences:
		var resident: Resident = residents[record.resident]
		_set_prison_sentence(resident, {"prison": buildings[int(record.prison)], "until": int(record.until),
			"last_meal": int(record.last_meal)})
		resident.confine_for_crime()
	for key: String in state.rehabilitation:
		rehabilitating[residents[key]] = int(state.rehabilitation[key])
	for record: Dictionary in state.journeys:
		var resident: Resident = residents[record.resident]
		var event := {}
		if record.get("occasional", false):
			event.occasional = true
		if record.building >= 0:
			event.building = buildings[int(record.building)]
		if record.park >= 0:
			event.park = parks[int(record.park)]
		if not record.victim.is_empty():
			event.victim = residents[record.victim]
		if record.deadline >= 0:
			event.deadline = int(record.deadline)
			event.responders = []
			for key: String in record.responders:
				event.responders.append(residents[key])
		var crime := Crime.new()
		crime.type = int(record.type) as Crime.Type
		crime.perpetrator_id = resident.get_instance_id()
		crime.loot_amount = int(record.loot)
		crime.success = record.success
		event.crime = crime
		active[resident] = event
		resident.criminal_profile.current_crime = crime
		_set_target_ids(resident, event)
		var destination := SaveGames.read_vector(record.destination)
		resident.start_security_trip(destination, map._routes.find_path(resident.security_trip_origin(), destination))
	for resident: Resident in residents.values():
		var profile := resident.criminal_profile
		if profile != null and profile.state in [Profile.State.ACTIVE, Profile.State.FLEEING] and not active.has(resident):
			resident.end_security_trip()
			profile.state = Profile.State.POTENTIAL
	map._police.update_staffing(map._modules_by_entrance, map._laws.police_patrol_quota())
	security.invalidate()


func schedule(resident: Resident) -> void:
	scheduled.append(resident)


func begin_day(day: int) -> void:
	_current_day = day
	counts_today.fill(0)
	successful_today.fill(0)
	for building: Building in recent_attempts.keys():
		if not is_instance_valid(building) or day - recent_attempts[building] > 30:
			recent_attempts.erase(building)
	for park: Park in damaged_parks.keys():
		if not is_instance_valid(park):
			damaged_parks.erase(park)
		elif int(damaged_parks[park]) <= day:
			park.set_vandalized(false)
			damaged_parks.erase(park)


func tick(map) -> void:
	var minute := floori(map._current_hour() * 60.0)
	var day := _current_day
	var now := (day - 1) * 1440 + minute
	if now == _last_minute:
		return
	_last_minute = now
	if _next_occasional_day == 0:
		_restart_occasional_interval(day)
	if map._police.update_staffing(map._modules_by_entrance, map._laws.police_patrol_quota()):
		security.invalidate()
	_update_sentences(map, now)
	if minute >= 720 and not scheduled.is_empty():
		for resident: Resident in scheduled:
			if active.size() >= MAX_ACTIVE_CRIMINALS:
				break
			if is_instance_valid(resident) and resident.criminal_profile.state == Profile.State.POTENTIAL:
				plan_crime(resident, map)
		scheduled.clear()
	if minute >= 720 and day >= _next_occasional_day:
		_next_occasional_day = day + 1
		_plan_occasional_crime(map)
	for resident: Resident in active.keys():
		if not is_instance_valid(resident) or resident.is_queued_for_deletion():
			_finish_crime(resident)
			continue
		var event := active[resident]
		if resident.criminal_profile.state == Profile.State.FLEEING:
			_handle_pursuit(resident, event, map, now)
		else:
			_handle_approach(resident, event, map, now)
	_update_executions(map)
	_update_coup(map, now)
	map._police.continue_patrols(_responding_officers())


func _update_coup(map, now: int) -> void:
	var crisis = map._political_stability
	if crisis.crisis_deadline > 0 and _current_day >= crisis.crisis_deadline:
		_start_coup(map, now)
	if coup_arrival_deadline == 0:
		return
	var governor: Resident = map._get_governor()
	if not is_instance_valid(governor) or governor.is_queued_for_deletion():
		_finish_coup(map)
		return
	var house: Building = governor.home_building
	var entrance := Routes.access_point(house)
	var busy := _responding_officers(false)
	var arrived: Array[Resident] = []
	var elapsed := now - (coup_arrival_deadline - COUP_TRAVEL_MINUTES)
	var can_retry_route := now < coup_arrival_deadline \
		and (_resume_coup_routes or elapsed % COUP_ROUTE_RETRY_MINUTES == 0)
	_resume_coup_routes = false
	for officer: Resident in coup_officers.duplicate():
		if not _is_coup_officer(officer):
			_release_coup_officer(officer, busy)
			continue
		if busy.has(officer) or not officer.is_available_for_security_trip():
			continue
		if officer.visible and officer.global_position.distance_squared_to(entrance) <= 1.0:
			arrived.append(officer)
		elif not officer.security_destination().is_equal_approx(entrance) or officer.security_trip_blocked():
			if can_retry_route:
				map._police.dispatch(officer, entrance, false)
	if coup_officers.is_empty():
		_fail_coup(map, now)
	elif arrived.size() == coup_officers.size() or now >= coup_arrival_deadline:
		var shooter: Resident = arrived.front() if not arrived.is_empty() else null
		var security_level := security.building_security(house,
			map._modules_by_entrance.get(house, {}), map._police.covers(house.global_position))
		if shooter != null and randf() <= _coup_success_chance(security_level):
			_finish_coup(map)
			map._show_coup_defeat(governor, shooter.global_position, entrance)
		else:
			_fail_coup(map, now)


func _start_coup(map, now: int) -> void:
	var crisis = map._political_stability
	var support: int = crisis.support()
	crisis.crisis_deadline = 0
	if support >= 0 and support < 100 and is_instance_valid(map._get_governor()):
		var candidates: Array[Resident] = []
		for officer: Resident in map.get_tree().get_nodes_in_group(Resident.MAP_GROUP):
			if _is_coup_officer(officer):
				candidates.append(officer)
		if not candidates.is_empty():
			candidates.shuffle()
			var count := maxi(1, roundi(candidates.size() * (100 - support) / 100.0))
			coup_officers.assign(candidates.slice(0, count))
			coup_arrival_deadline = now + COUP_TRAVEL_MINUTES
	map._refresh_political_indicators()
	if coup_arrival_deadline == 0:
		map._ui.show_failed_coup(now)


func _is_coup_officer(officer: Resident) -> bool:
	return is_instance_valid(officer) and not officer.is_queued_for_deletion() \
		and officer._workplace is PoliceStation and not officer.is_in_prison() and not officer.is_leaving_city()


func _coup_success_chance(security_level: float) -> float:
	return lerpf(1.0, 0.1, clampf(security_level / 300.0, 0.0, 1.0))


func _release_coup_officer(officer: Resident, busy: Dictionary) -> void:
	coup_officers.erase(officer)
	if is_instance_valid(officer) and not busy.has(officer) and officer.security_destination().is_finite():
		officer.end_security_trip()


func _finish_coup(map) -> void:
	var busy := _responding_officers(false)
	for officer: Resident in coup_officers.duplicate():
		_release_coup_officer(officer, busy)
	coup_arrival_deadline = 0
	_resume_coup_routes = false
	map._refresh_political_indicators()


func _fail_coup(map, now: int) -> void:
	var participants := coup_officers.duplicate()
	_finish_coup(map)
	for officer: Resident in participants:
		if not is_instance_valid(officer) or officer.is_queued_for_deletion() \
				or officer.is_leaving_city() or officer.is_in_prison():
			continue
		if active.has(officer):
			_finish_crime(officer)
		if executions.has(officer):
			_finish_execution(officer)
		scheduled.erase(officer)
		rehabilitating.erase(officer)
		if officer.criminal_profile == null:
			officer.criminal_profile = Profile.new()
		officer.criminal_profile.times_arrested += 1
		officer.criminal_profile.crimes_committed += 1
		officer.criminal_profile.have_committed_crimes = true
		var prison := _find_prison(officer, map)
		if prison != null:
			_confine_resident(officer, prison, Profile.LIFE_SENTENCE, now)
		else:
			officer.criminal_profile.state = Profile.State.ARRESTED
			officer.criminal_profile.days_in_prison_remaining = 0
			officer.confine_for_crime()
			coup_detainees.append(officer)
	map._refresh_political_indicators()
	map._ui.show_failed_coup(now)


func execution_status(target: Resident, map) -> String:
	if executions.has(target):
		return "Policía en camino" if is_instance_valid(executions[target]) else "Ejecución pendiente"
	if target.is_leaving_city() or target.is_queued_for_deletion():
		return "El habitante está abandonando la ciudad"
	if target in coup_detainees:
		return "Decide qué hacer con los detenidos en Indicadores"
	if map._police.available_officers(target, _responding_officers()).is_empty():
		return "No hay policías de turno disponibles"
	return ""


func request_execution(target: Resident, map) -> void:
	if execution_status(target, map).is_empty():
		executions[target] = null
		_update_execution(target, map)


func _update_executions(map) -> void:
	for target: Resident in executions.keys():
		if executions.has(target):
			_update_execution(target, map)


func _update_execution(target: Resident, map) -> void:
	if not is_instance_valid(target) or target.is_queued_for_deletion() or target.is_leaving_city():
		_finish_execution(target)
		return
	var officer: Resident = executions[target]
	if officer != null and not map._police.can_respond(officer):
		_release_execution_officer(target)
		officer = null
	if target.is_in_prison() or target._movement == Resident.Movement.RIDING_TRAM:
		_release_execution_officer(target)
		return
	var destination := target.global_position if target.visible else target.security_trip_origin()
	if officer == null:
		var candidates: Array[Resident] = map._police.available_officers(target, _responding_officers())
		candidates.sort_custom(func(a: Resident, b: Resident) -> bool:
			return a.global_position.distance_squared_to(destination) < b.global_position.distance_squared_to(destination))
		for candidate: Resident in candidates:
			if map._police.dispatch(candidate, destination):
				executions[target] = candidate
				officer = candidate
				break
		if officer == null:
			return
	if not target.visible:
		target.come_out_for_execution(destination)
	var contact_distance := 2.0 * Resident.RADIUS + 0.5
	if target.visible and officer.visible \
			and officer.global_position.distance_squared_to(destination) <= contact_distance ** 2 \
			and map._police.routes.pedestrian_detour_is_clear(officer.global_position, destination, destination):
		map._show_execution_shot(officer.global_position, destination)
		_finish_execution(target)
		map._record_death(target, map.DeathCause.EXECUTION, true, destination)
	elif officer.security_trip_blocked() \
			or officer.security_destination().distance_squared_to(destination) > Resident.RADIUS ** 2:
		if not map._police.dispatch(officer, destination):
			_release_execution_officer(target)


func _release_execution_officer(target: Resident) -> void:
	var officer: Resident = executions[target]
	if is_instance_valid(officer):
		officer.end_security_trip()
	executions[target] = null


func _finish_execution(target: Resident) -> void:
	_release_execution_officer(target)
	executions.erase(target)


func _restart_occasional_interval(day: int) -> void:
	_next_occasional_day = day + randi_range(OCCASIONAL_MIN_DAYS, OCCASIONAL_MAX_DAYS)


func _plan_occasional_crime(map) -> void:
	if active.size() >= MAX_ACTIVE_CRIMINALS:
		return
	for event: Dictionary in active.values():
		if event.get("occasional", false):
			return
	var residents: Array[Node] = map.get_tree().get_nodes_in_group(Resident.MAP_GROUP)
	residents.shuffle()
	for resident: Resident in residents:
		var profile := resident.criminal_profile
		if resident.age < Resident.ADULT_AGE or resident.family == null or profile == null \
				or profile.state not in [Profile.State.NONE, Profile.State.POTENTIAL]:
			continue
		plan_crime(resident, map, true)
		if active.has(resident):
			return


func _handle_approach(resident: Resident, event: Dictionary, map, now: int) -> void:
	var crime: Crime = event.crime
	if not _valid_target(resident, crime.type, event, map):
		_finish_crime(resident)
		return
	var location := _target_position(event)
	if resident.visible and resident.global_position.distance_squared_to(location) <= Resident.DOOR_ARRIVAL_RADIUS ** 2:
		_execute_crime(resident, event, map, now)
	elif resident.security_trip_arrived() or resident.security_trip_blocked() \
			or resident.security_destination().distance_squared_to(location) > 48.0 ** 2:
		var origin := resident.security_trip_origin()
		var path := map._routes.find_path(origin, location) as PackedVector2Array
		if path.is_empty() and not origin.is_equal_approx(location):
			_finish_crime(resident)
		else:
			resident.start_security_trip(location, path)


func _execute_crime(resident: Resident, event: Dictionary, map, now: int) -> void:
	var crime: Crime = event.crime
	var location := _target_position(event)
	var target_security := _target_security(event, map)
	var building := event.get("building") as Building
	var victim := event.get("victim") as Resident
	crime.day = map._day
	crime.hour = now % 1440 / 60
	crime.building_id = building.get_instance_id() if building != null else -1
	crime.victim_id = victim.get_instance_id() if victim != null else -1
	crime.success = randf() < clampf((resident.criminal_profile.skill - target_security) / 100.0 + 0.5, 0.05, 0.95)
	var global_alarm := crime.type == Crime.Type.BANK_ROBBERY and crime.success
	crime.alerted = security.is_detected(location) or (building != null and building.security_upgrades.alarm_connected) \
		or global_alarm
	var responders: Array = map._police.responders(location, _responding_officers(), crime.alerted,
		global_alarm)
	if global_alarm:
		responders = responders.filter(func(officer: Resident) -> bool:
			return not executions.has(officer) and officer not in executions.values())
		for other: Dictionary in active.values():
			if other.has("responders"):
				other.responders.clear()
	for officer: Resident in responders:
		if officer.visible and officer.global_position.distance_squared_to(location) <= (3.0 * 48.0) ** 2:
			crime.witnessed = true
			break
	if building != null:
		recent_attempts[building] = map._day
	event.resolved = true
	if event.erase("occasional"):
		_restart_occasional_interval(crime.day)
	if crime.success:
		_apply_success(resident, event, map)
		responders = responders.filter(func(officer: Resident) -> bool: return not officer.is_queued_for_deletion())
		resident.criminal_profile.have_committed_crimes = true
		resident.criminal_profile.crimes_committed += 1
		resident.criminal_profile.skill = minf(200.0, resident.criminal_profile.skill + 5.0)
		successful_today[crime.type] += 1
	counts_today[crime.type] += 1
	var entry := {"type": int(crime.type), "day": crime.day, "minute": now % 1440,
		"success": crime.success, "loot": crime.loot_amount, "witnessed": crime.witnessed,
		"alerted": crime.alerted, "location": [location.x, location.y]}
	history.append(entry)
	if history.size() > HISTORY_LIMIT:
		history.pop_front()
	if crime.success or crime.alerted or crime.witnessed:
		map._ui.show_crime_alert(entry)
	if responders.is_empty():
		_finish_crime(resident)
		return
	event.responders = responders
	event.deadline = now + 30
	resident.criminal_profile.state = Profile.State.FLEEING
	var origin := resident.security_trip_origin()
	resident.start_security_trip(resident.city_exit, map._routes.find_path(origin, resident.city_exit))


func _apply_success(resident: Resident, event: Dictionary, map) -> void:
	var crime: Crime = event.crime
	var victim := event.get("victim") as Resident
	var building := event.get("building") as Building
	match crime.type:
		Crime.Type.THEFT_HOME:
			crime.loot_amount = floori(victim.money * randf_range(0.3, 0.5))
			victim.money -= crime.loot_amount
			_apply_wellbeing_loss(victim, 20.0, map._day)
		Crime.Type.THEFT_SHOP, Crime.Type.THEFT_INDUSTRY:
			var available: float = building.balance * (0.7 if building.security_upgrades.safe_box else 1.0)
			crime.loot_amount = floori(available * randf_range(0.20, 0.35))
			building.balance -= crime.loot_amount
		Crime.Type.BANK_ROBBERY:
			crime.loot_amount = map._economy.remove_stolen_reserves(building.security_upgrades.safe_box)
		Crime.Type.ASSAULT:
			_apply_wellbeing_loss(victim, 30.0, map._day)
		Crime.Type.MURDER:
			for member: Resident in map._family_members().get(victim.family, []):
				if member != victim:
					_apply_wellbeing_loss(member, 50.0, map._day)
			map._record_death(victim, map.DeathCause.MURDER)
		Crime.Type.VANDALISM:
			var park: Park = event.park
			damaged_parks[park] = int(map._day) + 3
			park.set_vandalized(true)
			map._courtyards.queue_redraw()
			var bounds := Park.footprint(park.global_position)
			for member: Resident in map.get_tree().get_nodes_in_group(Resident.MAP_GROUP):
				if member.visible and bounds.has_point(member.global_position):
					_apply_wellbeing_loss(member, 10.0, map._day)
	resident.money += crime.loot_amount


func _apply_wellbeing_loss(victim: Resident, amount: float, day: int) -> void:
	victim.crime_wellbeing_loss = minf(100.0, victim.crime_wellbeing_loss + amount)
	victim.last_crime_impact_day = day


func _handle_pursuit(resident: Resident, event: Dictionary, map, now: int) -> void:
	if resident.security_trip_arrived():
		resident.money -= int(event.crime.loot_amount)
		_finish_crime(resident)
		# Alcanzar la frontera es una salida de la ciudad, no una ejecución.
		resident.remove_from_city()
		map._close_orphaned_families()
		return
	if now >= int(event.deadline):
		_finish_crime(resident)
		return
	for officer: Resident in event.responders:
		if not map._police.can_respond(officer):
			if is_instance_valid(officer):
				officer.end_security_trip()
			continue
		if officer.visible and resident.visible \
				and officer.global_position.distance_squared_to(resident.global_position) <= 48.0 ** 2:
			_arrest(resident, officer, event.crime, map, now)
			return
		if officer.security_trip_blocked() or not officer.security_destination().is_finite() \
				or officer.security_destination().distance_squared_to(resident.global_position) > 16.0 ** 2:
			map._police.travel(officer, resident.global_position)


func _responding_officers(include_coup := true) -> Dictionary:
	var responding := {}
	for event: Dictionary in active.values():
		for officer in event.get("responders", []):
			responding[officer] = true
	for target: Resident in executions:
		responding[target] = true
		var officer: Resident = executions[target]
		if is_instance_valid(officer):
			responding[officer] = true
	if include_coup:
		for officer: Resident in coup_officers:
			responding[officer] = true
	return responding


func _finish_crime(resident: Resident) -> void:
	var event: Dictionary = active.get(resident, {})
	active.erase(resident)
	if event.get("occasional", false):
		_next_occasional_day = _current_day + 1
	for officer: Resident in event.get("responders", []):
		if is_instance_valid(officer):
			officer.end_security_trip()
	if is_instance_valid(resident):
		resident.end_security_trip()
		resident.criminal_profile.current_crime = null
		resident.criminal_profile.state = Profile.State.POTENTIAL
		resident.criminal_profile.target_building_id = -1
		resident.criminal_profile.target_inhabitant_id = -1


func remove_resident(resident: Resident) -> void:
	coup_officers.erase(resident)
	coup_detainees.erase(resident)
	if executions.has(resident):
		_finish_execution(resident)
	for target: Resident in executions:
		if executions[target] == resident:
			executions[target] = null
	if active.has(resident):
		_finish_crime(resident)
	for suspect: Resident in active.keys():
		var event := active[suspect]
		if event.get("victim") == resident:
			if not event.get("resolved", false) and suspect.criminal_profile.state == Profile.State.ACTIVE:
				_finish_crime(suspect)
				continue
			event.erase("victim")
			suspect.criminal_profile.target_inhabitant_id = -1
		if event.has("responders"):
			event.responders.erase(resident)
	scheduled.erase(resident)
	rehabilitating.erase(resident)
	_set_prison_sentence(resident, {})
	arresting_officers.erase(resident)
	for officers: Array in arresting_officers.values():
		officers.erase(resident)


func remove_target(target: Polygon2D) -> void:
	for resident: Resident in active.keys():
		if not is_instance_valid(resident) or resident.criminal_profile.state != Profile.State.ACTIVE:
			continue
		var event := active[resident]
		if event.get("building") == target or event.get("park") == target:
			_finish_crime(resident)
	if target is Building:
		recent_attempts.erase(target)
	elif target is Park:
		damaged_parks.erase(target)


func _arrest(resident: Resident, officer: Resident, crime: Crime, map, now: int) -> void:
	_finish_crime(resident)
	resident.criminal_profile.times_arrested += 1
	if not arresting_officers.has(resident):
		arresting_officers[resident] = []
	if officer not in arresting_officers[resident]:
		arresting_officers[resident].append(officer)
	if crime.type == Crime.Type.MURDER and crime.success and map._laws.active_value(CityLaws.DEATH_PENALTY) != null:
		map._record_death(resident, map.DeathCause.EXECUTION)
		return
	var sentence: Variant = 0
	if crime.type in [Crime.Type.ASSAULT, Crime.Type.MURDER]:
		sentence = map._laws.active_value(CityLaws.ASSAULT_PENALTY)
	elif crime.type != Crime.Type.VANDALISM:
		sentence = map._laws.active_value(CityLaws.THEFT_PENALTY)
	if sentence == null:
		return
	if int(sentence) > 0:
		var prison := _find_prison(resident, map)
		if prison != null:
			_confine_resident(resident, prison, int(sentence), now)
			return
	var fine := mini(maxi(0, resident.money), map._economy.indexed_price(20 * Currency.UNIT))
	resident.money -= fine
	map._economy.change_money(fine)


func _confine_resident(resident: Resident, prison: Building, duration: int, now: int) -> void:
	var until := Profile.LIFE_SENTENCE if duration == Profile.LIFE_SENTENCE else now + duration * 1440
	_set_prison_sentence(resident, {"prison": prison, "until": until, "last_meal": now})
	resident.criminal_profile.state = Profile.State.IN_PRISON
	resident.criminal_profile.days_in_prison_remaining = maxi(0, duration)
	resident.confine_for_crime()


func _find_prison(resident: Resident, map) -> Building:
	var origin := resident.security_trip_origin()
	var nearest: Building
	var best := INF
	for building: Building in map._modules_by_entrance:
		if building.kind() != Building.Kind.PRISON or prison_occupancy(building) >= building.group_capacity():
			continue
		var access := Routes.access_point(building)
		var distance := origin.distance_squared_to(access)
		if distance < best and (origin.is_equal_approx(access) or not map._routes.find_path(origin, access).is_empty()):
			best = distance
			nearest = building
	return nearest


func prison_occupancy(prison: Building) -> int:
	var count := 0
	for entry: Dictionary in imprisoned.values():
		if entry.prison == prison:
			count += 1
	return count


func transfer_inmates(previous: Building, replacement: Building) -> void:
	var transferred := 0
	for entry: Dictionary in imprisoned.values():
		if entry.prison == previous:
			entry.prison = replacement
			transferred += 1
	if transferred > 0 and previous != replacement:
		prison_occupancy_changed.emit(previous, -transferred)
		prison_occupancy_changed.emit(replacement, transferred)


func _set_prison_sentence(resident: Variant, sentence: Dictionary) -> void:
	var previous: Building = imprisoned.get(resident, {}).get("prison")
	if sentence.is_empty():
		imprisoned.erase(resident)
	else:
		imprisoned[resident] = sentence
	var next: Building = sentence.get("prison")
	if previous != next:
		if is_instance_valid(previous):
			prison_occupancy_changed.emit(previous, -1)
		if is_instance_valid(next):
			prison_occupancy_changed.emit(next, 1)


func transfer_building_security(previous: Building, replacement: Building) -> void:
	if recent_attempts.has(previous):
		recent_attempts[replacement] = maxi(recent_attempts[replacement] if recent_attempts.has(replacement) else 0,
			recent_attempts[previous])
		recent_attempts.erase(previous)
	for id in Building.SecurityUpgrades.IDS:
		if previous.security_upgrades.has_upgrade(id):
			replacement.security_upgrades.add_upgrade(id)
	previous.security_upgrades = Building.SecurityUpgrades.new()
	security.invalidate()


func _update_sentences(map, now: int) -> void:
	for resident: Variant in imprisoned.keys():
		if not is_instance_valid(resident) or resident.is_queued_for_deletion():
			_set_prison_sentence(resident, {})
			continue
		var entry := imprisoned[resident]
		if now - int(entry.last_meal) >= 1440:
			entry.last_meal += 1440
			map._economy.change_money(-map._economy.indexed_price(Resident.FOOD_PRICE))
		if int(entry.until) == Profile.LIFE_SENTENCE:
			continue
		resident.criminal_profile.days_in_prison_remaining = maxi(0, ceili((int(entry.until) - now) / 1440.0))
		if now >= int(entry.until):
			_set_prison_sentence(resident, {})
			rehabilitating[resident] = now + 7 * 1440
			resident.criminal_profile.state = Profile.State.REHABILITATED
			resident.release_from_prison()
	for resident: Resident in rehabilitating.keys():
		if not is_instance_valid(resident) or resident.is_queued_for_deletion():
			rehabilitating.erase(resident)
		elif now >= rehabilitating[resident]:
			rehabilitating.erase(resident)
			resident.criminal_profile.state = Profile.State.NONE


func _wealth_wellbeing(balance: int, daily_cost: int) -> float:
	var coverage := float(maxi(0, balance)) / maxi(1, daily_cost)
	if coverage <= 1.0:
		return coverage * 10.0
	return 10.0 + clampf((coverage - 1.0) / 6.0, 0.0, 1.0) * 10.0


func _household_wealth_wellbeing(residents: Array, economy: CityEconomy) -> Dictionary:
	var food_price := economy.indexed_price(Resident.FOOD_PRICE)
	var daily_costs: Dictionary[Resident.Family, int] = {}
	var wealth_scores := {}
	for resident: Resident in residents:
		if resident.is_queued_for_deletion():
			continue
		var rent := 0 if resident.is_in_prison() else economy.housing_rent_for(resident)
		var daily_cost := food_price + rent
		if resident.family == null:
			wealth_scores[resident] = _wealth_wellbeing(resident.money, daily_cost)
		else:
			daily_costs[resident.family] = daily_costs.get(resident.family, 0) + daily_cost
	for family: Resident.Family in daily_costs:
		wealth_scores[family] = _wealth_wellbeing(family.balance, daily_costs[family])
	return wealth_scores


func close_day(residents: Array, day: int, hour: float, economy: CityEconomy, laws: CityLaws,
		police_covers: Callable, plan: Callable) -> Dictionary:
	var inequality := _inequality(residents)
	var index_sum := 0.0
	var adults := 0
	var wellbeing_sum := 0.0
	var counted_residents := 0
	var residents_in_distress := 0
	var household_wellbeing: Dictionary[Resident.Family, Vector2] = {}
	var police_households: Dictionary[Resident.Family, bool] = {}
	var home_adjustments: Dictionary[Polygon2D, float] = {}
	var theft_law_repealed := laws.active_value(CityLaws.THEFT_PENALTY) == null
	var wealth_scores := _household_wealth_wellbeing(residents, economy)
	for resident: Resident in residents:
		if resident.is_queued_for_deletion():
			continue
		if resident.crime_wellbeing_loss > 0.0 and resident.last_crime_impact_day < day:
			resident.crime_wellbeing_loss = maxf(0.0, resident.crime_wellbeing_loss - 5.0)
		var food_score := 45.0 if resident.has_eaten_today() else 0.0
		var home := resident.home_building
		var housing_score := 0.0
		if is_instance_valid(home):
			housing_score = 10.0 if home.kind() == Building.Kind.INFORMAL_HOME else 35.0
		var household: Object = resident.family if resident.family != null else resident
		var wealth_score: float = wealth_scores[household]
		var wellbeing := maxf(0.0, food_score + housing_score + wealth_score - resident.crime_wellbeing_loss)
		if resident.has_completed_full_day():
			wellbeing_sum += wellbeing
			counted_residents += 1
			if wellbeing < 40.0:
				residents_in_distress += 1
			if resident.family != null and not resident.is_leaving_city():
				household_wellbeing[resident.family] = household_wellbeing.get(
					resident.family, Vector2.ZERO) + Vector2(wellbeing, 1)
				if resident._workplace is PoliceStation and not resident.is_in_prison():
					police_households[resident.family] = true
		if resident.age < Resident.ADULT_AGE or resident.family == null or resident.is_leaving_city():
			continue
		if not is_instance_valid(home):
			continue
		if not home_adjustments.has(home):
			var position := home.global_position
			var adjustment := 0.0 if police_covers.call(position) else 10.0
			if security.is_lit(position, hour):
				adjustment -= 10.0
			home_adjustments[home] = adjustment
		_evaluate(resident, day, wellbeing, inequality, theft_law_repealed, home_adjustments[home], plan)
		index_sum += resident.criminal_profile.criminal_index
		adults += 1
	average_criminal_index = index_sum / adults if adults > 0 else 0.0
	var police_wellbeing := 0.0
	for family: Resident.Family in police_households:
		var household_score: Vector2 = household_wellbeing[family]
		police_wellbeing += household_score.x / household_score.y
	return {
		"wellbeing": floori(wellbeing_sum / counted_residents + 1.0e-9) if counted_residents > 0 else 100,
		"distress_share": float(residents_in_distress) / counted_residents if counted_residents > 0 else 0.0,
		"police_support": police_wellbeing / police_households.size() if not police_households.is_empty() else -1.0,
	}


func _evaluate(resident: Resident, day: int, wellbeing: float, inequality: float,
		theft_law_repealed: bool, home_adjustment: float, plan: Callable) -> void:
	var profile := resident.criminal_profile
	if profile == null:
		profile = Profile.new()
		profile.skill = randf_range(10.0, 80.0)
		resident.criminal_profile = profile
	if profile.last_evaluation_day == day:
		return
	profile.last_evaluation_day = day
	if resident.is_working_age() and not resident.has_job() and profile.state != Profile.State.IN_PRISON:
		profile.days_unemployed += 1
	else:
		profile.days_unemployed = 0
	var balance := resident.family.balance
	var index := minf(30.0, maxf(0.0, -float(balance) / Currency.UNIT))
	index += minf(25.0, profile.days_unemployed * 2.0)
	if resident.family.food_stock <= 0:
		index += 20.0
	if inequality > 0.5 and balance < 0:
		index += 15.0
	index += home_adjustment
	if theft_law_repealed:
		index += 10.0
	index += minf(15.0, 5.0 * profile.times_arrested)
	if wellbeing < 30.0:
		index += 10.0
	profile.criminal_index = clampf(index, 0.0, 100.0)
	if profile.state == Profile.State.NONE and profile.criminal_index >= 70.0:
		profile.state = Profile.State.POTENTIAL
	elif profile.state == Profile.State.POTENTIAL:
		if profile.criminal_index < 50.0:
			profile.state = Profile.State.NONE
		elif profile.criminal_index >= 70.0 and active.size() < MAX_ACTIVE_CRIMINALS \
				and randf() < (profile.criminal_index - 60.0) / 100.0:
			plan.call(resident)


func plan_crime(resident: Resident, map, occasional := false) -> void:
	if not resident.is_available_for_security_trip() or executions.has(resident) or resident in executions.values():
		return
	var origin := resident.security_trip_origin()
	var options := {}
	var families_checked := {}
	for building: Building in map._modules_by_entrance:
		var kind := building.kind()
		if kind != Building.Kind.CENTRAL_BANK and origin.distance_squared_to(building.global_position) > TARGET_RADIUS ** 2:
			continue
		if Building.is_residential(kind):
			for victim: Resident in map._residents_at_home(building):
				if victim.family == null or families_checked.has(victim.family):
					continue
				families_checked[victim.family] = true
				var home := {"building": building, "victim": victim}
				if _valid_target(resident, Crime.Type.THEFT_HOME, home, map):
					_add_target(options, Crime.Type.THEFT_HOME, home, origin, map)
		match kind:
			Building.Kind.COMMERCIAL, Building.Kind.INDUSTRIAL, Building.Kind.CENTRAL_BANK:
				if occasional and kind == Building.Kind.CENTRAL_BANK:
					continue
				var crime_type := Crime.Type.BANK_ROBBERY
				if kind == Building.Kind.COMMERCIAL:
					crime_type = Crime.Type.THEFT_SHOP
				elif kind == Building.Kind.INDUSTRIAL:
					crime_type = Crime.Type.THEFT_INDUSTRY
				var target := {"building": building}
				if _valid_target(resident, crime_type, target, map):
					_add_target(options, crime_type, target, origin, map)
	for park: Park in map._parks.get_children():
		if origin.distance_squared_to(park.global_position) <= TARGET_RADIUS ** 2:
			_add_target(options, Crime.Type.VANDALISM, {"park": park}, origin, map)
	if not occasional and resident.criminal_profile.criminal_index >= 85.0:
		for victim: Resident in map.get_tree().get_nodes_in_group(Resident.MAP_GROUP):
			if victim.global_position.distance_squared_to(origin) > TARGET_RADIUS ** 2:
				continue
			var target := {"victim": victim}
			if _valid_target(resident, Crime.Type.ASSAULT, target, map):
				_add_target(options, Crime.Type.ASSAULT, target, origin, map)
			if _valid_target(resident, Crime.Type.MURDER, target, map):
				_add_target(options, Crime.Type.MURDER, {"victim": victim}, origin, map)
	var weight := 0
	for crime_type: int in options:
		weight += WEIGHTS[crime_type]
	if weight == 0:
		return
	var roll := randi_range(1, weight)
	for crime_type: int in options:
		roll -= WEIGHTS[crime_type]
		if roll > 0:
			continue
		var targets: Array = options[crime_type]
		targets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a.distance < b.distance if a.security == b.security else a.security < b.security)
		for index in mini(3, targets.size()):
			var target: Dictionary = targets[index]
			var destination := _target_position(target)
			var path := map._routes.find_path(origin, destination) as PackedVector2Array
			if path.is_empty() and not origin.is_equal_approx(destination):
				continue
			var crime := Crime.new()
			crime.type = crime_type as Crime.Type
			crime.perpetrator_id = resident.get_instance_id()
			target.crime = crime
			if occasional:
				target.occasional = true
			active[resident] = target
			resident.criminal_profile.current_crime = crime
			resident.criminal_profile.state = Profile.State.ACTIVE
			_set_target_ids(resident, target)
			resident.start_security_trip(destination, path)
			map._ui.show_crime_approach(crime_type, floori(map._current_hour() * 60.0), destination)
			break
		break


func _set_target_ids(resident: Resident, target: Dictionary) -> void:
	var building: Variant = target.get("building")
	var victim: Variant = target.get("victim")
	resident.criminal_profile.target_building_id = building.get_instance_id() if is_instance_valid(building) else -1
	resident.criminal_profile.target_inhabitant_id = victim.get_instance_id() if is_instance_valid(victim) else -1
	resident.criminal_profile.current_crime.building_id = resident.criminal_profile.target_building_id
	resident.criminal_profile.current_crime.victim_id = resident.criminal_profile.target_inhabitant_id


func _add_target(options: Dictionary, crime_type: Crime.Type, target: Dictionary, origin: Vector2, map) -> void:
	var position := _target_position(target)
	target.distance = origin.distance_squared_to(position)
	target.security = _target_security(target, map)
	if not options.has(crime_type):
		options[crime_type] = []
	options[crime_type].append(target)


func _target_position(target: Dictionary) -> Vector2:
	if is_instance_valid(target.get("building")):
		return Routes.access_point(target.building)
	if is_instance_valid(target.get("park")):
		return target.park.global_position
	return target.victim.global_position


func _target_security(target: Dictionary, map) -> float:
	var building := target.get("building") as Building
	if is_instance_valid(building):
		return security.building_security(building, map._modules_by_entrance.get(building, {}),
			map._police.covers(building.global_position))
	return PERSONAL_SECURITY + (PATROL_PROTECTION if map._police.covers(_target_position(target)) else 0.0)


func _valid_target(resident: Resident, crime_type: Crime.Type, target: Dictionary, map) -> bool:
	var building := target.get("building") as Building
	var victim := target.get("victim") as Resident
	if building != null and not map._modules_by_entrance.has(building):
		return false
	match crime_type:
		Crime.Type.THEFT_HOME:
			if not is_instance_valid(building) or not is_instance_valid(victim) or victim.is_queued_for_deletion() \
					or victim.family == null or victim.family == resident.family or victim.money <= 0 \
					or victim.home_building != building:
				return false
			for member: Resident in map._residents_at_home(building):
				if member.is_inside_building(building):
					return false
			return true
		Crime.Type.THEFT_SHOP, Crime.Type.THEFT_INDUSTRY:
			if not is_instance_valid(building) or building.balance <= 0:
				return false
			var minute := float(map._current_hour()) * 60.0
			return crime_type == Crime.Type.THEFT_INDUSTRY or minute >= building.work_shift_start(0)
		Crime.Type.BANK_ROBBERY:
			return is_instance_valid(building) and resident.criminal_profile.skill >= 100.0 \
				and (map._economy.euro_cents > 0 or map._economy.gold_grams > 0)
		Crime.Type.VANDALISM:
			return is_instance_valid(target.get("park"))
		Crime.Type.ASSAULT, Crime.Type.MURDER:
			if not is_instance_valid(victim) or victim.is_queued_for_deletion() or not victim.visible \
					or victim.is_governor or victim.family == resident.family or victim == resident:
				return false
			if crime_type == Crime.Type.ASSAULT:
				return victim.age >= Resident.ADULT_AGE and resident.criminal_profile.criminal_index >= 85.0
			return resident.criminal_profile.criminal_index >= 95.0 and resident.criminal_profile.skill >= 120.0 \
				and victim in arresting_officers.get(resident, [])
	return false


func _inequality(residents: Array) -> float:
	var families := {}
	for resident: Resident in residents:
		if resident.family != null and not resident.is_queued_for_deletion():
			families[resident.family] = maxi(0, resident.family.balance)
	var balances := families.values()
	balances.sort()
	var sum := 0.0
	var weighted := 0.0
	for index in balances.size():
		sum += balances[index]
		weighted += (index + 1.0) * balances[index]
	if sum == 0.0:
		return 0.0
	return (2.0 * weighted / sum - balances.size() - 1.0) / balances.size()
