extends Node

const DIRECTORY := "user://saves"
const VERSION := 1
const DAY_DURATION := 240.0
const MAP_SCENE := "res://world/map.tscn"
const MENU_SCENE := "res://ui/main_menu.tscn"
const Tram := preload("res://world/transport/tram_line.gd")
const Resident := preload("res://inhabitants/inhabitant.gd")
const Building := preload("res://buildings/building.gd")
const Industry := preload("res://buildings/industrial.gd")
const Commerce := preload("res://buildings/commercial.gd")
const WalkingTrails := preload("res://world/transport/walking_trails.gd")
const CityLaws := preload("res://laws/city_laws.gd")
const CityEconomy := preload("res://world/economy/city_economy.gd")

var active_id := ""
var active_name := ""
var pending_city: Dictionary = {}


func start_city(city_name: String, slot_id := "", city: Dictionary = {}) -> Error:
	var error := get_tree().change_scene_to_file(MAP_SCENE)
	if error == OK:
		active_id = Crypto.new().generate_random_bytes(16).hex_encode() if slot_id.is_empty() else slot_id
		active_name = city_name
		pending_city = city
		get_tree().paused = false
	return error


func take_pending_city() -> Dictionary:
	var city := pending_city
	pending_city = {}
	return city


func save_city(city: Dictionary) -> Error:
	if active_id.is_empty():
		active_id = Crypto.new().generate_random_bytes(16).hex_encode()
		active_name = "Mi ciudad"
	var folder_error := DirAccess.make_dir_recursive_absolute(DIRECTORY)
	if folder_error != OK:
		return folder_error
	var path := _path(active_id)
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var record := {
		"version": VERSION, "id": active_id, "name": active_name,
		"saved_at": Time.get_unix_time_from_system(), "city": city,
	}
	file.store_string(JSON.stringify(record, "", true, true))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		return write_error
	return DirAccess.rename_absolute(temporary, path)


func list_slots() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(DIRECTORY):
		return result
	for filename in DirAccess.get_files_at(DIRECTORY):
		if filename.get_extension() != "json":
			continue
		var slot_id := filename.get_basename()
		var path := _path(slot_id)
		var record := _read(path)
		var city: Variant = record.get("city")
		var day: Variant = city.get("day") if city is Dictionary else null
		var saved_at: Variant = record.get("saved_at")
		var city_name: Variant = record.get("name")
		result.append({
			"id": slot_id,
			"name": city_name if _valid_name(city_name) else "Partida sin identificar (%s)" % slot_id,
			"day": int(day) if _integer(day, 1) else 0,
			"saved_at": float(saved_at) if _timestamp(saved_at) else float(FileAccess.get_modified_time(path)),
		})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.saved_at > b.saved_at)
	return result


func load_slot(slot_id: String) -> String:
	if slot_id.get_file() != slot_id or slot_id.is_empty():
		return "No se pudo leer la partida."
	var record := _read(_path(slot_id))
	if _integer(record.get("version"), 0) and int(record.version) != VERSION:
		return "La partida pertenece a una versión incompatible."
	var city: Variant = record.get("city")
	if record.get("version") != VERSION or record.get("id") != slot_id \
			or not _valid_name(record.get("name")) or not _timestamp(record.get("saved_at")) \
			or not _valid_city(city):
		return "El archivo de la partida está dañado o no se pudo leer."
	if start_city(record.name, slot_id, city) != OK:
		return "No se pudo abrir el mapa."
	return ""


func _path(slot_id: String) -> String:
	return DIRECTORY.path_join(slot_id + ".json")


func _read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {}
	return json.data if json.data is Dictionary else {}


func _valid_name(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty() and value.length() <= 48


func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


func _timestamp(value: Variant) -> bool:
	return _number(value) and value >= 0 and value < 253402300800.0


func _integer(value: Variant, minimum := -9007199254740991, maximum := 9007199254740991) -> bool:
	return _number(value) and value == floorf(float(value)) and value >= minimum and value <= maximum


func vector_data(value: Vector2) -> Array:
	return [value.x, value.y]


func read_vector(value: Array) -> Vector2:
	return Vector2(value[0], value[1])


func points_data(points: PackedVector2Array) -> Array:
	var result: Array = []
	for point in points:
		result.append(vector_data(point))
	return result


func read_points(points: Array) -> PackedVector2Array:
	var result := PackedVector2Array()
	for point in points:
		result.append(read_vector(point))
	return result


func _vector(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _number(value[0]) and _number(value[1]) \
		and absf(value[0]) <= 6144.0 and absf(value[1]) <= 6144.0


func _points(value: Variant) -> bool:
	if not value is Array or value.size() < 2:
		return false
	for index in value.size():
		if not _vector(value[index]):
			return false
		if index > 0 and read_vector(value[index]).is_equal_approx(read_vector(value[index - 1])):
			return false
	return true


func _valid_walking_marks(marks: Variant) -> bool:
	if not marks is Array:
		return false
	var cells := {}
	for mark: Variant in marks:
		if not mark is Array or mark.size() != 4 \
				or not _integer(mark[0], -2147483648, 2147483647) \
				or not _integer(mark[1], -2147483648, 2147483647) \
				or not _number(mark[2]) or mark[2] <= 0.0 or mark[2] > WalkingTrails.MARK_SECONDS \
				or not _number(mark[3]) or mark[3] < 0.0 or mark[3] > DAY_DURATION * WalkingTrails.LIFETIME_DAYS:
			return false
		if (mark[2] == WalkingTrails.MARK_SECONDS) != (mark[3] > 0.0):
			return false
		var cell := Vector2i(int(mark[0]), int(mark[1]))
		if cells.has(cell):
			return false
		cells[cell] = true
	return true


func _valid_city(city: Variant) -> bool:
	if not city is Dictionary or not _integer(city.get("day"), 1) \
			or not _number(city.get("elapsed")) or city.elapsed < 0 or city.elapsed >= DAY_DURATION \
			or not _integer(city.get("game_speed", 1), 1, 4) \
			or not _integer(city.get("balance")) \
			or not _vector(city.get("camera")) or not _number(city.get("zoom")) \
			or city.zoom < 0.25 or city.zoom > 4.0 or not _integer(city.get("next_line"), 1):
		return false
	if city.has("monetary") and not _valid_monetary_state(city.monetary):
		return false
	if city.has("laws"):
		if not CityLaws.valid_state(city.laws):
			return false
	elif not _integer(city.get("rent"), 0, CityLaws.MAX_RENT):
		return false
	if city.has("average_wealth") and not _number(city.average_wealth):
		return false
	if not _integer(city.get("wellbeing", 100), 0, 100):
		return false
	for key in ["rent_income_today", "ticket_income_today", "rent_income_yesterday"]:
		if not _integer(city.get(key, 0), 0):
			return false
	var minimum_negative_count := -1 if city.has("families") else 0
	if not _integer(city.get("negative_balances_yesterday", 0), minimum_negative_count):
		return false
	if not _integer(city.get("transport_balance_yesterday", 0)):
		return false
	var trails: Variant = city.get("walked_trails", [])
	if not trails is Array or trails.size() > 4356:
		return false
	for trail in trails:
		if not _points(trail) or trail.size() != 2:
			return false
	if not _valid_walking_marks(city.get("walking_marks", [])):
		return false
	for key in ["buildings", "streets", "trams"]:
		if not city.get(key) is Array:
			return false
	var family_balances: Variant = city.get("families")
	var has_families: bool = city.has("families")
	if has_families:
		if not family_balances is Array:
			return false
		for balance in family_balances:
			if not _integer(balance):
				return false
	var families := {}
	var working_age := CityLaws.saved_working_age(city.get("laws", {}))
	var resident_keys := {}
	var assigned_jobs := {}
	var job_capacities := {}
	var prepaid_lines := []
	var positions := {}
	for index in city.buildings.size():
		var building: Variant = city.buildings[index]
		if not building is Dictionary or not _vector(building.get("position")) \
				or not _integer(building.get("kind"), 0, 2) \
				or not _integer(building.get("entrance_turns", 0), 0, 3) \
				or not _integer(building.get("entrance"), 0, city.buildings.size() - 1) \
				or not building.get("residents") is Array:
			return false
		var position := read_vector(building.position)
		if positions.has(position) or (building.kind != 0 and not building.residents.is_empty()):
			return false
		if building.has("business"):
			if building.kind == Building.Kind.RESIDENTIAL or building.entrance != index \
					or not _valid_business(building.business, int(building.kind)):
				return false
		if building.has("opening_minute"):
			var hours: Vector2i = Building.OPENING_RANGES[int(building.kind)]
			if building.kind == Building.Kind.RESIDENTIAL or building.entrance != index \
					or not _integer(building.opening_minute, hours.x, hours.y):
				return false
		positions[position] = true
		if building.kind != Building.Kind.RESIDENTIAL:
			var entrance_index := int(building.entrance)
			var capacity := Industry.JOB_CAPACITY if building.kind == Building.Kind.INDUSTRIAL else Commerce.JOB_CAPACITY
			job_capacities[entrance_index] = int(job_capacities.get(entrance_index, 0)) + capacity
		for resident in building.residents:
			if not _valid_resident(resident, int(city.day)):
				return false
			if has_families:
				if not _valid_family_member(resident, int(building.entrance), family_balances.size(), families):
					return false
			elif not _integer(resident.get("money")):
				return false
			var workplace: Variant = resident.get("workplace", -1)
			if not _integer(workplace, -1, city.buildings.size() - 1):
				return false
			if int(workplace) >= 0 and int(resident.get("age", working_age)) >= working_age:
				var workplace_index := int(workplace)
				assigned_jobs[workplace_index] = int(assigned_jobs.get(workplace_index, 0)) + 1
			var key := "%d/%d" % [index, int(resident.slot)]
			if resident_keys.has(key):
				return false
			resident_keys[key] = true
			if resident.prepaid_line != 0:
				prepaid_lines.append(int(resident.prepaid_line))
	if has_families:
		if families.size() != family_balances.size():
			return false
		for family: Dictionary in families.values():
			if family.has_staying_member and not family.has_staying_adult:
				return false
	for building in city.buildings:
		var entrance: Dictionary = city.buildings[int(building.entrance)]
		if entrance.entrance != building.entrance or entrance.kind != building.kind:
			return false
	for workplace_index: int in assigned_jobs:
		if assigned_jobs[workplace_index] > int(job_capacities.get(workplace_index, 0)):
			return false
	if not _valid_arrivals(city.get("arrivals", []), city.buildings, resident_keys):
		return false
	for street in city.streets:
		if not _points(street):
			return false
	var numbers := {}
	for tram in city.trams:
		if not _valid_tram(tram, int(city.next_line), resident_keys) or numbers.has(int(tram.number)):
			return false
		numbers[int(tram.number)] = tram
	for prepaid_line in prepaid_lines:
		if not numbers.has(prepaid_line):
			return false
	var passengers_by_train := {}
	for building in city.buildings:
		for resident in building.residents:
			if not resident.has("motion"):
				continue
			if not _valid_motion(resident.motion, city.buildings, numbers, int(city.day)):
				return false
			if int(resident.motion.movement) == Resident.Movement.RIDING_TRAM:
				var ride: Dictionary = resident.motion.ride
				var train := Vector2i(int(ride.line), int(ride.get("train", 0)))
				var passengers := int(passengers_by_train.get(train, 0)) + 1
				if passengers > Tram.MAX_WAGONS * Tram.SEATS_PER_WAGON:
					return false
				passengers_by_train[train] = passengers
	return true


func _valid_monetary_state(state: Variant) -> bool:
	if not state is Dictionary:
		return false
	var inflation: Variant = state.get("annual_inflation")
	if not _number(inflation) or inflation < CityEconomy.MIN_INFLATION:
		return false
	for key in ["euros_per_crown", "price_index"]:
		var factor: Variant = state.get(key)
		if not _number(factor) or factor < CityEconomy.MIN_FACTOR or factor > CityEconomy.MAX_FACTOR:
			return false
	for key in ["euro_cents", "gold_grams", "issued_today"]:
		if not _integer(state.get(key), 0):
			return false
	if not _integer(state.get("demolished_output_today", 0)):
		return false
	var history: Variant = state.get("gdp_history")
	if not history is Array or history.size() > CityEconomy.GDP_WINDOW:
		return false
	for output: Variant in history:
		if not _integer(output):
			return false
	return true


func _valid_business(business: Variant, kind: int) -> bool:
	if not business is Dictionary or not _integer(business.get("balance")) \
			or not _integer(business.get("inventory"), 0):
		return false
	if kind == Building.Kind.COMMERCIAL:
		var value: Variant = business.get("stock_value", 0)
		if not _integer(value, 0) or (business.inventory == 0 and value != 0):
			return false
	var activity := Industry.ACTIVITY if kind == Building.Kind.INDUSTRIAL else Commerce.ACTIVITY
	var closing := Industry.CLOSING if kind == Building.Kind.INDUSTRIAL else Commerce.CLOSING
	return _valid_business_stats(business.get("today", {}), activity) \
		and _valid_business_stats(business.get("yesterday", {}), closing)


func _valid_business_stats(stats: Variant, defaults: Dictionary) -> bool:
	if not stats is Dictionary:
		return false
	for key in defaults:
		if not _integer(stats.get(key, 0), 0):
			return false
	return true


func _valid_motion(motion: Variant, buildings: Array, trams: Dictionary, day: int) -> bool:
	if not motion is Dictionary or not _vector(motion.get("position")) \
			or not motion.get("visible") is bool or not motion.get("service") is bool \
			or not motion.get("route_current") is bool \
			or not _integer(motion.get("movement"), Resident.Movement.EXITING, Resident.Movement.RIDING_TRAM) \
			or not _integer(motion.get("door"), 0, buildings.size() - 1) \
			or not _integer(motion.get("arrival_activity"), Resident.Activity.WORK, Resident.Activity.REST_HOME) \
			or not _integer(motion.get("trip_day"), 0, day):
		return false
	for key in ["wait", "retry"]:
		if not _number(motion.get(key)) or motion[key] < 0.0:
			return false
	var waiting: bool = motion.movement == Resident.Movement.WAITING_FOR_TRAM
	var destination := int(motion.door)
	if motion.has("visit"):
		var visit: Variant = motion.visit
		if not visit is Dictionary or not _integer(visit.get("destination"), 0, buildings.size() - 1) \
				or not _valid_route_points(visit.get("points")) \
				or int(motion.movement) not in [Resident.Movement.TRAVELING, Resident.Movement.WAITING_FOR_TRAM, Resident.Movement.RIDING_TRAM]:
			return false
		destination = int(visit.destination)
		if visit.has("line"):
			if not _integer(visit.line, 1) or not trams.has(int(visit.line)):
				return false
			var last_stop: int = trams[int(visit.line)].stops.size() - 1
			if not _integer(visit.get("boarding"), 0, last_stop) \
					or not _integer(visit.get("alighting"), 0, last_stop) \
					or visit.boarding == visit.alighting or not _valid_route_points(visit.get("after_tram")):
				return false
		elif waiting:
			return false
	elif waiting:
		return false
	if motion.movement == Resident.Movement.RIDING_TRAM:
		var ride: Variant = motion.get("ride")
		if not ride is Dictionary or not _integer(ride.get("line"), 1) or not trams.has(int(ride.line)):
			return false
		var tram: Dictionary = trams[int(ride.line)]
		if not _integer(ride.get("alighting"), 0, tram.stops.size() - 1) \
				or not _integer(ride.get("train", 0), 0, tram.get("train_phases", [0.0]).size() - 1):
			return false
		if motion.has("visit") and (motion.visit.get("line") != ride.line or motion.visit.get("alighting") != ride.alighting):
			return false
	if motion.service:
		var building: Dictionary = buildings[destination]
		if int(building.entrance) != destination:
			return false
		if motion.arrival_activity == Resident.Activity.WORK:
			return int(building.kind) in [Building.Kind.INDUSTRIAL, Building.Kind.COMMERCIAL]
		return motion.arrival_activity == Resident.Activity.BUY_FOOD and building.kind == Building.Kind.COMMERCIAL
	return true


func _valid_route_points(value: Variant) -> bool:
	if not value is Array:
		return false
	for point in value:
		if not _vector(point):
			return false
	return true


func _valid_arrivals(arrivals: Variant, buildings: Array, resident_keys: Dictionary) -> bool:
	if not arrivals is Array:
		return false
	var reserved := {}
	for arrival in arrivals:
		if not arrival is Dictionary or not _integer(arrival.get("home"), 0, buildings.size() - 1) \
				or not _integer(arrival.get("age", 0), 0) \
				or (arrival.has("full_name") and not _valid_name(arrival.full_name)) \
				or not _integer(arrival.get("slot"), 0, 2) or not _vector(arrival.get("position")):
			return false
		var home := int(arrival.home)
		var key := "%d/%d" % [home, int(arrival.slot)]
		if buildings[home].kind != Building.Kind.RESIDENTIAL or resident_keys.has(key) or reserved.has(key):
			return false
		reserved[key] = true
	return true


func _valid_family_member(resident: Dictionary, entrance: int, family_count: int, families: Dictionary) -> bool:
	if not _integer(resident.get("family"), -1, family_count - 1):
		return false
	var leaving := int(resident.get("days_without_food", 0)) == Resident.MAX_DAYS_WITHOUT_FOOD
	var id := int(resident.family)
	if id == -1:
		return leaving
	if not families.has(id):
		families[id] = {
			"entrance": entrance, "size": 0,
			"has_staying_member": false, "has_staying_adult": false,
		}
	var family: Dictionary = families[id]
	if family.entrance != entrance or family.size >= Resident.MAX_FAMILY_SIZE:
		return false
	family.size += 1
	if not leaving:
		family.has_staying_member = true
		if int(resident.get("age", 0)) >= Resident.ADULT_AGE:
			family.has_staying_adult = true
	return true


func _valid_resident(resident: Variant, day: int) -> bool:
	if not resident is Dictionary or not _integer(resident.get("slot"), 0, 2) \
			or not _integer(resident.get("age", 0), 0) \
			or (resident.has("full_name") and not _valid_name(resident.full_name)) \
			or not _integer(resident.get("prepaid_line"), 0) or not _integer(resident.get("walking"), 1, 50) \
			or not _integer(resident.get("tram"), 1, 50) or not _integer(resident.get("birth"), 1, day) \
			or not _integer(resident.get("activity"), Resident.Activity.WORK, Resident.Activity.LEGACY_STROLL) \
			or not _integer(resident.get("days_without_food", 0), 0, Resident.MAX_DAYS_WITHOUT_FOOD) \
			or not _integer(resident.get("last_job_review_day", 0), 0, day) \
			or not _integer(resident.get("sleep_day", 0), 0, day):
		return false
	var sleep_remaining: Variant = resident.get("sleep_remaining", 0.0)
	if not _number(sleep_remaining) or sleep_remaining < 0.0:
		return false
	var night_stroll_at: Variant = resident.get("night_stroll_at", 0.0)
	var sleep_after_stroll: Variant = resident.get("sleep_after_stroll", 0.0)
	if not _number(night_stroll_at) or night_stroll_at < 0.0 \
			or night_stroll_at > minf(float(sleep_remaining), Resident.HOME_DURATION) \
			or not _number(sleep_after_stroll) or sleep_after_stroll < 0.0 \
			or sleep_after_stroll > Resident.HOME_DURATION \
			or (sleep_after_stroll > 0.0 and sleep_remaining > 0.0):
		return false
	var bedtime: Variant = resident.get("bedtime", Resident.EARLIEST_BEDTIME)
	if not _number(bedtime) or bedtime < Resident.EARLIEST_BEDTIME or bedtime > Resident.LATEST_BEDTIME:
		return false
	for key in ["ate", "worked", "visited"]:
		if not resident.get(key) is bool:
			return false
	if not _integer(resident.get("neighbor_visit_decision", Resident.NeighborVisitDecision.PENDING),
			Resident.NeighborVisitDecision.PENDING, Resident.NeighborVisitDecision.VISIT):
		return false
	var afforded_rent: Variant = resident.get("afforded_rent", true)
	if (afforded_rent != null and not afforded_rent is bool) or not resident.get("afforded_transport", true) is bool:
		return false
	return true


func _valid_tram(tram: Variant, next_line: int, resident_keys: Dictionary) -> bool:
	if not tram is Dictionary or not _points(tram.get("points")) \
			or not _integer(tram.get("number"), 1, next_line - 1) \
			or not _integer(tram.get("fare"), 0, Tram.MAX_FARE) \
			or not _integer(tram.get("wagons"), 1, Tram.MAX_WAGONS) \
			or not _number(tram.get("time")) or tram.time < 0 \
			or not tram.get("stops") is Array or tram.stops.size() < 2 \
			or not tram.get("riders") is Array:
		return false
	var previous := -1
	for stop in tram.stops:
		if not _integer(stop, previous + 1, tram.points.size() - 1):
			return false
		previous = int(stop)
	if tram.stops[0] != 0 or previous != tram.points.size() - 1:
		return false
	var phases: Variant = tram.get("train_phases", [0.0])
	if not phases is Array or phases.is_empty() or phases.size() > tram.stops.size():
		return false
	for phase in phases:
		if not _number(phase) or phase < 0.0:
			return false
	for key in ["past_riders", "yesterday_riders", "today_revenue", "yesterday_revenue"]:
		if not _integer(tram.get(key), 0):
			return false
	var counted := {}
	for rider in tram.riders:
		if not rider is String or not resident_keys.has(rider) or counted.has(rider):
			return false
		counted[rider] = true
	return true

